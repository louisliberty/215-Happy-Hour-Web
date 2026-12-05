-- Read-only ways for the call agent to see the whole call list:
--   next_calls(token, how_many, skip)  pages past the first 100 (skip = how many to skip, default 0)
--   all_call_targets(token)            every bar that's due a call right now, in queue order
-- Neither one records anything or changes the queue: a bar only leaves the list when record_call reports a call.

-- One place for "who is due a call", in a fixed order so paging is stable.
create or replace function private.due_calls()
returns table (queue_position bigint, establishment_id uuid, bar_name text, address text, neighborhood text, phone text,
               call_type text, listed_info text, ask_for text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  recall int := coalesce((select value::int from private.settings where key = 'recall_after_days'), 180);
  retry int := coalesce((select value::int from private.settings where key = 'retry_after_days'), 2);
begin
  return query
  select row_number() over (order by q.last_called nulls first, q.last_verified nulls first, q.name, q.id),
         q.id, q.name, q.address, q.neighborhood, q.phone, q.call_type, listed_summary(q.id),
         coalesce(e.ask_for, case when lower(e.type) = 'hotel bar'
                                  then 'This is a hotel: ask for the hotel''s bar or restaurant, and report its name as public_name' end)
  from call_queue q join establishments e on e.id = q.id
  where not exists (select 1 from calls c where c.establishment_id = q.id and c.info_complete
                    and c.called_at > now() - recall * interval '1 day')
    and not exists (select 1 from calls c where c.establishment_id = q.id
                    and c.called_at > now() - retry * interval '1 day')
  order by 1;
end $$;
revoke all on function private.due_calls() from public;

-- next_calls gains "skip" (same results as before when it's left out)
drop function if exists public.next_calls(text, int);
drop function if exists public.next_calls(text, int, int);
create function public.next_calls(token text, how_many int default 10, skip int default 0)
returns table (establishment_id uuid, bar_name text, address text, neighborhood text, phone text, call_type text,
               listed_info text, ask_for text, queue_position bigint)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform private.check_token(token);
  return query
  select d.establishment_id, d.bar_name, d.address, d.neighborhood, d.phone, d.call_type, d.listed_info, d.ask_for, d.queue_position
  from private.due_calls() d
  order by d.queue_position
  offset greatest(coalesce(skip, 0), 0)
  limit least(greatest(coalesce(how_many, 10), 1), 100);
end $$;

create or replace function public.all_call_targets(token text)
returns table (queue_position bigint, establishment_id uuid, bar_name text, address text, neighborhood text, phone text,
               call_type text, listed_info text, ask_for text, total bigint)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform private.check_token(token);
  return query
  select d.queue_position, d.establishment_id, d.bar_name, d.address, d.neighborhood, d.phone, d.call_type, d.listed_info, d.ask_for,
         count(*) over ()
  from private.due_calls() d
  order by d.queue_position;
end $$;

revoke all on function public.next_calls(text, int, int) from public;
revoke all on function public.all_call_targets(text) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'grant execute on function public.next_calls(text, int, int) to anon, authenticated';
    execute 'grant execute on function public.all_call_targets(text) to anon, authenticated';
  end if;
end $$;
notify pgrst, 'reload schema';
