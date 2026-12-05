-- Places that can't have a happy hour (supermarkets, bottle shops, caterers, event halls, offices) never go in the call
-- queue. Nothing is deleted: set exclude_from_calls back to false to undo one.
--   exclude_from_calls  true = never offered to the call agent, whatever call_eligible says
--   exclude_reason      why (shown to whoever reviews it)
alter table establishments add column if not exists exclude_from_calls boolean not null default false;
alter table establishments add column if not exists exclude_reason text;

-- what the queue looks like before (shows in the deploy log)
do $$ declare n int; begin
  select count(*) into n from private.due_calls();
  raise notice 'Due for a call before: %', n;
end $$;

-- the 49 the call agent flagged on 2026-12-05
with x(id, reason) as (values
  ('736acb72-f790-4128-ae65-a7ee5a266825'::uuid, 'Deli/bodega (5087 Cho''s Market), not a bar or restaurant.'),
  ('f18a5e5b-faae-4891-acbc-3c27f78eba26'::uuid, 'Supermarket (ACME Markets, South St), not a bar or restaurant.'),
  ('725547d5-8d11-4283-bd28-a40c1bd6a4d8'::uuid, 'Supermarket (ACME Markets, Johnston St), not a bar or restaurant.'),
  ('124c1dd7-17cc-4e35-998d-19780a41ebfa'::uuid, 'Supermarket (ACME Markets, Cottman Ave), not a bar or restaurant.'),
  ('95170953-702d-4d65-b3a3-a60c809927ce'::uuid, 'Supermarket (ACME Markets), not a bar or restaurant.'),
  ('cba671c3-7c24-4ffc-ab4b-272945bf98da'::uuid, 'Supermarket (ACME Markets, Roosevelt Blvd), not a bar or restaurant.'),
  ('59d5a356-67be-49d3-b07e-be6f45e4e199'::uuid, 'Supermarket (ACME Markets, Red Lion Rd), not a bar or restaurant.'),
  ('d0945336-5d0f-4444-8841-54ca9c6497f4'::uuid, 'Bottle/beer shop with a tasting counter (BeerLOVE), not a bar or restaurant.'),
  ('b166b70c-5b05-4515-a51f-3507581d4c61'::uuid, 'Grocery store (Carolina Market), not a bar or restaurant.'),
  ('a755364e-648f-480f-8ed2-03a7e8bdec19'::uuid, 'Caterer / event company (Catering By Design), not a public bar or restaurant.'),
  ('112bb94b-2e28-40a2-ad7a-15d5eb036aae'::uuid, 'Private event venue / catering (Knowlton Mansion), not a public bar or restaurant.'),
  ('6b89207f-7a24-46c5-ba62-d750ae717282'::uuid, 'Bottle/beer shop (Foodery, 10th St), not a bar or restaurant.'),
  ('bc9e85c8-94b4-4f17-8cbc-bd2835773739'::uuid, 'Bottle/beer shop (Foodery Chestnut Hill). Previously flagged as wrongly queued.'),
  ('e7912f10-0042-4df1-8e95-b626f4a376aa'::uuid, 'Bottle/beer shop (Foodery Northern Liberties), not a bar or restaurant.'),
  ('9dbf4d1d-e33f-40bc-9db5-06b151381120'::uuid, 'Bottle/beer shop (Foodery, Ridge Ave), not a bar or restaurant.'),
  ('db49cc1c-82c6-4139-a189-4ae39b93cb1e'::uuid, 'Beer shop (G-Town Beer), not a bar or restaurant.'),
  ('9aaf3e0a-1a76-49e1-856d-9592d44205d7'::uuid, 'Supermarket (H Mart), not a bar or restaurant.'),
  ('b6fc7e2c-b333-4b8f-982f-3ef28117ea28'::uuid, 'Not a bar or restaurant. Hopkinson House is a condominium; this number is the management office.'),
  ('fa4f8264-98c9-47f0-bafc-74292568a6e1'::uuid, 'Supermarket (Juniata Supermarket), not a bar or restaurant.'),
  ('aea9d9d5-840e-4e05-9fc9-bcbd3d0519ab'::uuid, 'Grocery store (Mom''s Organic Market), not a bar or restaurant.'),
  ('5a717d24-ec9e-4fe0-8854-197882d6ab90'::uuid, 'Food market (Mulberry Market). Previously flagged as wrongly queued.'),
  ('b9599993-9a37-4ede-a0fb-493943a42b79'::uuid, 'Sandwich shop / food market (Old Nelson, 1833 JFK Blvd), not a bar.'),
  ('947b5254-718e-4047-ace1-ead266b7e570'::uuid, 'Sandwich shop / food market (Old Nelson, 3020 Market St), not a bar.'),
  ('aad397f0-a9bf-435c-a407-499808f6e4db'::uuid, 'Sandwich shop / food market (Old Nelson, 1500 Spring Garden St), not a bar.'),
  ('3413ca9d-d55d-4ea0-846c-956a6601673c'::uuid, 'Catering / private event hall (now Milillo Event Group), not a public bar or restaurant.'),
  ('73d6527c-3d56-4db6-a16b-d2c7d3d86f38'::uuid, 'Grocery store (PJP Marketplace, Aramingo), not a bar or restaurant.'),
  ('a69230ac-791d-4745-af73-f4673ded07c0'::uuid, 'Grocery store (PJP Marketplace, Adams), not a bar or restaurant.'),
  ('551708bd-b0e3-4c99-9f1d-3dbefe47f631'::uuid, 'Grocery store (PJP Marketplace, Frankford), not a bar or restaurant.'),
  ('c4d1e271-c8f8-4ada-8ba4-88900ea77231'::uuid, 'Convenience store (Royal Farms), not a bar or restaurant.'),
  ('2303d7ce-57d5-40a1-81da-0873d0c1752f'::uuid, 'Bottle/liquor store (S. La 5701 at 5701 Elmwood Ave), not a bar or restaurant.'),
  ('e8ba96ea-fea9-4818-a1cc-df6e8a41448a'::uuid, 'Supermarket (ShopRite, Oregon Ave), not a bar or restaurant.'),
  ('cf4425fe-eae9-4229-9023-6ae074af87ce'::uuid, 'Supermarket (ShopRite of Aramingo), not a bar or restaurant.'),
  ('4ebf9c07-ea65-4bfd-a73f-ce169cf6dd6e'::uuid, 'Supermarket (ShopRite of Morrell Plaza), not a bar or restaurant.'),
  ('74d95730-e7b6-4cb2-b1cb-f94c4733f06e'::uuid, 'Supermarket (ShopRite of Oxford & Levick), not a bar or restaurant.'),
  ('01a366bd-b4c2-403d-8d88-c69380d6f410'::uuid, 'Supermarket (ShopRite of Roxborough), not a bar or restaurant.'),
  ('c7a5b9c8-cfe4-45cd-972f-8fe8160efd2b'::uuid, 'Grocery store (T & J Susquehanna). Previously flagged as wrongly queued.'),
  ('4c855e59-ba3d-4b8a-92f8-dbcbf7613b57'::uuid, 'Beer shop (TD Beer & Chinese Food), not a bar or restaurant.'),
  ('4deb4a8c-a674-4759-a13d-5b614202fb14'::uuid, 'Event venue / catering (The Arts Ballroom), not a public bar or restaurant.'),
  ('7c752817-bbbe-44fc-bd8c-7cd8a7a7d276'::uuid, 'Bottle shop (beer, wine, and cider at 1616 E Passyunk), not a bar or restaurant.'),
  ('9e98692e-cfa2-41b9-878f-e405ed53a091'::uuid, 'Supermarket (The Giant Company, 1004 N 2nd St), not a bar or restaurant.'),
  ('c158805c-84f6-4284-8be4-d41a94e2efef'::uuid, 'Supermarket (The Giant Company, Cottman Ave), not a bar or restaurant.'),
  ('4fa5498b-a97a-438d-a58f-7daad5e0bc65'::uuid, 'Supermarket (The Giant Company, Bainbridge St), not a bar or restaurant.'),
  ('6192767d-2f80-41d3-bb5b-51a9b83a1bc7'::uuid, 'Supermarket (The Giant Company, 3401 Chestnut St), not a bar or restaurant.'),
  ('69717c8c-1c20-4d2f-b396-4e0e2ddc0d47'::uuid, 'Supermarket (The Giant Company, 23rd St), not a bar or restaurant.'),
  ('fba81432-f6d4-40c5-b40e-9d6dacefd15e'::uuid, 'Not a bar or restaurant. Address is Franklin Field; the number is the Penn Athletics ticket office.'),
  ('86c028dd-86af-43d1-93e3-6701b36c6161'::uuid, 'Banquet hall / caterer (Cottage Green Events), not a public bar or restaurant. The hotel ask_for note on this row is incorrect.'),
  ('49b69c00-dc42-4ebf-b32a-1a693bd4ea38'::uuid, 'Supermarket (Whole Foods, Pennsylvania Ave), not a bar or restaurant.'),
  ('25af7d22-8f03-4167-b1bc-092e52e59e47'::uuid, 'Supermarket (Whole Foods, South St), not a bar or restaurant.'),
  ('982fd46a-8308-4025-9993-bbb9cde8c6d4'::uuid, 'Grocery and meat market (Yellow Front Market), not a bar or restaurant.'))
update establishments e set exclude_from_calls = true, exclude_reason = x.reason
from x where e.id = x.id;

do $$ declare r record; begin
  -- why the automatic rules let them through, for the log
  for r in select e.name, e.type, e.status, e.call_eligible from establishments e
           where e.exclude_from_calls and e.exclude_reason is not null order by e.name loop
    raise notice 'Excluded: % | type=% | status=% | call_eligible=%', r.name, r.type, r.status, r.call_eligible;
  end loop;
end $$;

-- the queue skips excluded places (same columns and order as before)
create or replace view call_queue as
select e.id, e.name, e.address, e.neighborhood, e.phone,
       case when exists (select 1 from happy_hours h where h.establishment_id = e.id and h.review_status = 'live') then 'verify' else 'new' end as call_type,
       (select max(c.called_at) from calls c where c.establishment_id = e.id) as last_called,
       (select max(h.verified_on) from happy_hours h where h.establishment_id = e.id and h.review_status = 'live') as last_verified,
       e.specials_change_frequency
from establishments e
where e.phone is not null and e.phone <> '' and not e.do_not_call and not e.exclude_from_calls
  and e.status not in ('closed', 'private', 'inactive')
  and coalesce(e.call_eligible, e.status = 'listed' or public.auto_call_eligible(e.name, e.type))
order by
  (select max(c.called_at) from calls c where c.establishment_id = e.id) nulls first,
  (select max(h.verified_on) from happy_hours h where h.establishment_id = e.id and h.review_status = 'live') nulls first;
alter view call_queue set (security_invoker = true);
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then execute 'revoke all on call_queue from anon, authenticated'; end if;
end $$;

do $$ declare n int; r record; begin
  select count(*) into n from private.due_calls();
  raise notice 'Due for a call after: %', n;
  select count(*) into n from private.due_calls() d join establishments e on e.id = d.establishment_id where e.exclude_from_calls;
  raise notice 'Excluded places still due (should be 0): %', n;
  -- look-alikes still in the queue, for a human to check (not excluded automatically)
  for r in select d.bar_name, d.address from private.due_calls() d
           where d.bar_name ~* '\m(markets?|marketplace|supermarket|grocery|shoprite|giant company|whole foods|h mart|pjp|royal farms|caterers?|catering|banquet|ballroom|event (hall|center|venue)s?|condominiums?|bottle shop|food company)\M'
              or d.bar_name ~* '\mbeer$'
           order by 1 loop
    raise notice 'Check by hand: % (%)', r.bar_name, r.address;
  end loop;
end $$;
notify pgrst, 'reload schema';
