-- Report only (changes nothing): places with a phone that the automatic call rules leave out of the queue
-- (call_eligible / auto_call_eligible / do_not_call / status), so they can be checked by hand.
do $$ declare r record; n int := 0; begin
  for r in select e.name, e.address, e.type, e.status, e.call_eligible, e.do_not_call
           from establishments e
           where e.phone is not null and e.phone <> '' and not e.exclude_from_calls
             and e.status not in ('closed', 'private', 'inactive')
             and not (not e.do_not_call and coalesce(e.call_eligible, e.status = 'listed' or public.auto_call_eligible(e.name, e.type)))
           order by e.type, e.name loop
    n := n + 1;
    raise notice 'Auto-left-out: % | % | type=% | call_eligible=% | do_not_call=%', r.name, r.address, r.type, r.call_eligible, r.do_not_call;
  end loop;
  raise notice 'Auto-left-out total: %', n;
end $$;
