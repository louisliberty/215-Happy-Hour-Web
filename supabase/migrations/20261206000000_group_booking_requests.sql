-- Group happy hour booking requests from /group-bookings/.
-- The website's form handler (api/group-booking.php on HostGator) inserts with the publishable (anon) key.
-- Anonymous visitors can insert only; nobody can read through the API. Read and update in the Supabase
-- table editor (status, admin_notes).

create table if not exists group_booking_requests (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  status text not null default 'new'
    check (status in ('new', 'contacted', 'matched', 'booked', 'closed', 'spam')),
  name text not null check (char_length(name) between 1 and 120),
  company text not null check (char_length(company) between 1 and 160),
  email text not null check (char_length(email) <= 254 and email ~* '^[^@\s]+@[^@\s]+\.[a-z]{2,}$'),
  phone text check (char_length(phone) <= 40),
  event_type text not null
    check (event_type in ('Team outing', 'Farewell/celebration', 'Client event', 'Holiday party', 'Other')),
  preferred_date date not null,
  backup_date date,
  start_time time not null,
  group_size int not null check (group_size between 8 and 200),
  budget text not null check (budget in ('Under $25', '$25-40', '$40-60', '$60+', 'Not sure')),
  neighborhoods text[] not null check (cardinality(neighborhoods) between 1 and 8 and neighborhoods <@ array[
    'Center City', 'Old City', 'Fishtown', 'Northern Liberties', 'University City', 'South Philly', 'Manayunk', 'Other']),
  needs text[] not null default '{}' check (needs <@ array[
    'Reserved/private area', 'Food package', 'Outdoor space', 'A/V or screen', 'Accessible venue', 'Non-alcoholic options']),
  details text check (char_length(details) <= 3000),
  consent boolean not null check (consent),
  source_url text check (char_length(source_url) <= 1000),
  utm_source text check (char_length(utm_source) <= 200),
  utm_medium text check (char_length(utm_medium) <= 200),
  utm_campaign text check (char_length(utm_campaign) <= 200),
  ip_hash text check (char_length(ip_hash) <= 128),     -- salted hash of the visitor's IP, only for rate limiting
  admin_notes text
);
create index if not exists group_booking_requests_created_idx on group_booking_requests (created_at desc);
create index if not exists group_booking_requests_ip_idx on group_booking_requests (ip_hash, created_at desc);

-- Checks that need today's date, and a rate limit: 3 per visitor per hour, 30 per hour overall.
create or replace function private.group_booking_guard() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.preferred_date < (now() at time zone 'America/New_York')::date + 3 then
    raise exception 'preferred_date must be at least 3 days from today' using errcode = '22023';
  end if;
  if new.backup_date is not null and new.backup_date < (now() at time zone 'America/New_York')::date then
    raise exception 'backup_date is in the past' using errcode = '22023';
  end if;
  if new.ip_hash is not null and (select count(*) from group_booking_requests
       where ip_hash = new.ip_hash and created_at > now() - interval '1 hour') >= 3 then
    raise exception 'rate_limited' using errcode = 'P0429';
  end if;
  if (select count(*) from group_booking_requests where created_at > now() - interval '1 hour') >= 30 then
    raise exception 'rate_limited' using errcode = 'P0429';
  end if;
  -- whatever the form sends, a new request starts clean
  new.status := 'new';
  new.admin_notes := null;
  new.created_at := now();
  return new;
end $$;
drop trigger if exists group_booking_guard on group_booking_requests;
create trigger group_booking_guard before insert on group_booking_requests
  for each row execute function private.group_booking_guard();

alter table group_booking_requests enable row level security;
drop policy if exists "anon can submit" on group_booking_requests;
create policy "anon can submit" on group_booking_requests for insert to anon with check (true);
-- no select/update/delete policies: the API can't read or change requests

do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'revoke all on group_booking_requests from anon, authenticated';
    execute 'grant insert on group_booking_requests to anon';
  end if;
end $$;
notify pgrst, 'reload schema';
