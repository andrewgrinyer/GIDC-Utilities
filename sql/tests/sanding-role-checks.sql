-- TEST ONLY. Run by sanding-role.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
create or replace function pg_temp.as_who(n text) returns void language sql as
$$ select set_config('request.jwt.claim.sub', md5(n)::text, false); $$;

insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca') on conflict do nothing;
update profiles set name='Kevin', role='manufacturing' where id=md5('manufacturing')::uuid;
insert into auth.users(id,email) values (md5('installer2')::uuid,'installer2@x.ca') on conflict do nothing;
update profiles set name='installer2', role='installer' where id=md5('installer2')::uuid;
insert into auth.users(id,email) values (md5('sanding')::uuid,'sanding@shop.gidc.ca') on conflict do nothing;

\echo -- the guard: sanding is a team role, a made up one is not (want UPDATE 1, then Unknown team role: sander)
update profiles set name='Sam Sander', role='sanding' where id=md5('sanding')::uuid;
update profiles set role='sander' where id=md5('sanding')::uuid;
select name, role from profiles where id=md5('sanding')::uuid;

\echo -- the cutting server loads one order, the Cutting screen scans both doors
set role service_role;
select cut_load('[
 {"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-18","lines":[
   {"id":8598,"opening":"6","type_id":4,"qty":2,"bump_stops":true,"valance":48,"status":"Order Pending",
    "panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]}]}
]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
set role authenticated; select pg_temp.as_who('manufacturing');
select cut_scan('15372')->>'message' m;
select cut_scan('15373')->>'message' m;
reset role;

set role authenticated; select pg_temp.as_who('sanding');
\echo -- sanding reads the Finishing screen (want 1 order, 2 cut scans, state row 1)
select count(*) as orders from cut_orders;
select count(*) as cut_scans from cut_scans;
select count(*) as finish_state from finish_state;
\echo -- sanding may not use the Cutting screen itself (want refusal)
select cut_scan('15372')->>'message' m;
\echo -- initial sand both doors (want initial sanded x2)
select finish_mark('sand', '15372')->>'message' m;
select finish_mark('sand', null, 15373)->>'message' m;
\echo -- take back B, sand it again (want Taken back, initial sanded)
select finish_undo((select max(id) from finish_marks where panel_id = 15373))->>'message' m;
select finish_mark('sand', null, 15373)->>'message' m;
\echo -- Prime is not theirs (want Not allowed)
select finish_order(4955, 'prime')->>'message' m;
reset role;

set role authenticated; select pg_temp.as_who('manufacturing');
\echo -- the shop primes (want 2 doors primed)
select finish_order(4955, 'prime')->>'message' m;
reset role;

set role authenticated; select pg_temp.as_who('sanding');
\echo -- sanding may not take back the prime (want Not allowed)
select finish_undo((select max(id) from finish_marks where step = 'prime'))->>'message' m;
\echo -- final sand both (want final sanded x2)
select finish_mark('final_sand', '15372')->>'message' m;
select finish_mark('final_sand', null, 15373)->>'message' m;
\echo -- Paint and QC are not theirs (want Not allowed x4)
select finish_order(4955, 'paint')->>'message' m;
select finish_mark('qc_pass', '15372')->>'message' m;
select finish_mark('qc_repaint', null, 15373, 'x')->>'message' m;
select finish_mark('qc_hold', null, 15373)->>'message' m;
\echo -- a direct insert is refused
insert into finish_marks(step, access_order_id, door_order_id, panel_id) values ('sand', 4955, 8598, 15372);
reset role;

\echo -- an installer still sees nothing on Finishing and cannot sand (want 0, Not allowed)
set role authenticated; select pg_temp.as_who('installer2');
select count(*) as installer_orders from cut_orders;
select finish_mark('sand', '15372')->>'message' m;
reset role;

\echo -- marks so far, by whom
select step, how, panel_id, state, by_name from finish_marks order by id;

\echo -- SUPPLIES: who sees which items (want admin and manufacturing all lists, sanding only sanding, installer 0)
do $$ declare n text; c int; s int; begin
  foreach n in array array['admin','manufacturing','sanding','installer2','user','stranger'] loop
    perform set_config('request.jwt.claim.sub', md5(n)::text, false);
    set local role authenticated;
    select count(*), count(*) filter (where category = 'sanding') into c, s from supply_items;
    reset role;
    raise notice '% sees % items, % of them sanding', n, c, s;
  end loop; end $$;

select id as shop_item from supply_items where category = 'shop' order by sort limit 1 \gset
set role authenticated; select pg_temp.as_who('sanding');
\echo -- sanding sees one list, its suppliers and the schedule (want sanding only; suppliers of sanding items)
select code from supply_categories;
select name from supply_suppliers order by name;
\echo -- count a sanding item (want counted 40), count a shop item (want row level security refusal)
insert into supply_counts(item_id, qty) select id, 40 from supply_items where category = 'sanding' order by sort limit 1 returning qty as counted;
insert into supply_counts(item_id, qty) values (:'shop_item', 40);
\echo -- may not add or change an item, or a supplier, or who is copied (want refusal, 0, refusal, 0)
insert into supply_items(category, shop_name, unit) values ('sanding', 'Sneaky', 'piece');
with x as (update supply_items set shop_name = 'Changed' where category = 'sanding' returning 1) select count(*) as items_changed from x;
insert into supply_suppliers(name) values ('Sneaky supplier');
with x as (update supply_categories set copy_to = 'me@x.ca' where code = 'sanding' returning 1) select count(*) as copy_changed from x;
reset role;

\echo -- the 240 disc and Bondo (one with a supplier, one without) ordered by sanding
set role authenticated; select pg_temp.as_who('sanding');
select po_no, category, supplier_name, requested_by from supply_place_order('sanding',
  (select supplier_id from supply_items where category = 'sanding' and shop_name ilike '%240%' and shop_name not ilike '%square%' limit 1),
  (select jsonb_agg(jsonb_build_object('item_id', id, 'qty', 2)) from supply_items
    where category = 'sanding' and shop_name ilike '%240%' and shop_name not ilike '%square%'));
\echo -- a shop order is refused (want Only the shop and administrators)
select supply_place_order('shop', null, '[{"item_id":"00000000-0000-0000-0000-000000000000","qty":1}]'::jsonb);
\echo -- sanding sees its order and line, and takes one delivery (want 1 order, 1 line, INSERT 0 1, received)
select count(*) as orders from supply_orders;
select count(*) as lines from supply_order_lines;
insert into supply_receipts(line_id, qty) select id, 2 from supply_order_lines limit 1;
select status from supply_orders;
reset role;

\echo -- the shop places a shop order; sanding cannot see it (want manufacturing 2 orders, sanding 1)
set role authenticated; select pg_temp.as_who('manufacturing');
select po_no from supply_place_order('shop', (select supplier_id from supply_items where category = 'shop' limit 1),
  (select jsonb_agg(jsonb_build_object('item_id', id, 'qty', 1)) from (select id from supply_items where category = 'shop'
    and supplier_id is not distinct from (select supplier_id from supply_items where category = 'shop' limit 1) limit 1) x));
select count(*) as manufacturing_orders from supply_orders;
select pg_temp.as_who('sanding');
select count(*) as sanding_orders from supply_orders;
\echo -- and cannot cancel it (want 0)
with x as (update supply_orders set status = 'cancelled' where category = 'shop' returning 1) select count(*) as shop_cancelled from x;
reset role;

\echo -- production board prime and paint days: want sanding 1 (prime only), installer 2 (the whole board, as before), stranger 0
insert into production_board_lines(line_key, step, day, access_order_id) values
  ('prime|4955|x', 'prime', current_date, 4955), ('cut|4955|x', 'cut', current_date, 4955);
do $$ declare n text; c int; begin
  foreach n in array array['sanding','installer2','stranger'] loop
    perform set_config('request.jwt.claim.sub', md5(n)::text, false);
    set local role authenticated;
    select count(*) into c from production_board_lines;
    reset role;
    raise notice '% sees % board lines', n, c;
  end loop; end $$;
