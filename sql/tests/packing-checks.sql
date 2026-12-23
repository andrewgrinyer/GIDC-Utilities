-- TEST ONLY. Run by packing.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off

insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca');
update profiles set name='Kevin', role='manufacturing' where id=md5('manufacturing')::uuid;
insert into auth.users(id,email) values (md5('installer2')::uuid,'installer2@x.ca');
update profiles set name='installer2', role='installer' where id=md5('installer2')::uuid;

\echo -- one dealer order on pallet SFD 1, linked to Access order 4955 (bypass op 6, swing op 7), one shipped pallet
insert into dealer_orders(id, dealer_id, order_ref, customer_name, status, access_order_id, form)
  select md5('o1')::uuid, id, 'SFD - Benech', 'Benech', 'ready_to_ship', 4955,
         '{"rows":[{"opening":"6","doorType":"Bypass","qty":2,"width":60,"height":82},{"opening":"7","doorType":"Single Swing","qty":1,"width":30,"height":80}],"xml":"big"}'::jsonb
    from dealers where slug='SOUTHFLORIDA';
insert into pallet_orders(order_id, pallet_id, position) values (md5('o1')::uuid, md5('p1')::uuid, 1);
insert into dealer_orders(id, dealer_id, order_ref, status) select md5('o2')::uuid, id, 'SFD - Gone', 'shipped' from dealers where slug='SOUTHFLORIDA';
insert into pallets(id, dealer_id, name) select md5('p2')::uuid, id, 'SFD 2' from dealers where slug='SOUTHFLORIDA';
insert into pallet_orders(order_id, pallet_id, position) values (md5('o2')::uuid, md5('p2')::uuid, 1);
set role service_role;
select cut_load('[
 {"order_id":4955,"order_no":"4953","client":"Benech, A","cut_date":"2026-12-18","lines":[
   {"id":8598,"opening":"6","type_id":4,"qty":2,"status":"Painted","panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]},
   {"id":8599,"opening":"7","type_id":1,"qty":1,"status":"Painted","panels":[{"id":15374,"position":"A"}]}]}
]'::jsonb, '2026-12-14', '2027-01-08');
reset role;

\echo -- a stranger and an installer: refused (want 3 errors, 0 rows)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('stranger')::uuid::text, false);
select pack_pallets();
select count(*) as stranger_sees_marks from pack_marks;
select set_config('request.jwt.claim.sub', md5('installer2')::uuid::text, false);
select pack_pallets();
select pack_mark(md5('p1')::uuid, 'on', 'x');
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
\echo -- open pallets: SFD 1 only (shipped SFD 2 drops off), form trimmed to rows, Access stickers attached
select p->>'name' as pallet, jsonb_array_length(p->'orders') as orders,
       p->'orders'->0->'form' ? 'xml' as has_xml, jsonb_array_length(p->'orders'->0->'access'->'lines') as access_lines,
       p->'orders'->0->'access'->'lines'->0->'panels'->1->>'id' as second_sticker
  from jsonb_array_elements(pack_pallets()->'pallets') p;
\echo -- Tools 3.39: not cleared yet, so the shop is refused (waiting true) and the pallet shows cleared_at empty
select pack_mark(md5('p1')::uuid, 'on', 'k:0:A', md5('o1')::uuid, 15372, '15372')->>'waiting' w1;
select (pack_pallets()->'pallets'->0->>'cleared_at') is null as not_cleared;
\echo -- the shop cannot clear it (want an error)
select pallet_clear(md5('p1')::uuid, true);
reset role;
\echo -- an admin clears it; then an order added to the pallet takes the clearance off; cleared again
insert into auth.users(id,email) values (md5('admin3')::uuid,'admin3@x.ca');
update profiles set name='Andrew', role='admin' where id=md5('admin3')::uuid;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin3')::uuid::text, false);
select pallet_clear(md5('p2')::uuid, true)->>'ok' as clear_shipped_ok;
select pallet_clear(md5('p1')::uuid, true)->>'ok' as cleared;
reset role;
select name, cleared_at is not null as cleared, cleared_by from pallets where name = 'SFD 1';
insert into dealer_orders(id, dealer_id, order_ref, status) select md5('o3')::uuid, id, 'SFD - Late', 'ready_to_ship' from dealers where slug='SOUTHFLORIDA';
insert into pallet_orders(order_id, pallet_id, position) values (md5('o3')::uuid, md5('p1')::uuid, 2);
select name, cleared_at is not null as cleared_after_add from pallets where name = 'SFD 1';
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin3')::uuid::text, false);
select pallet_clear(md5('p1')::uuid, true)->>'ok' as cleared_again;
reset role;
delete from pallet_orders where order_id = md5('o3')::uuid;
select name, cleared_at is not null as cleared_after_take_off from pallets where name = 'SFD 1';
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin3')::uuid::text, false);
select pallet_clear(md5('p1')::uuid, false)->>'cleared' as taken_off;
select pallet_clear(md5('p1')::uuid, true)->>'ok' as cleared_third;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
\echo -- Tools 3.40: weighing before it is packed is refused
select pack_weight(md5('p1')::uuid, 400)->>'message' wt0;
\echo -- tick on: 15372, again (already), a check before on (refused), an order not on the pallet (refused)
select pack_mark(md5('p1')::uuid, 'on', 'k:0:A', md5('o1')::uuid, 15372, '15372')->>'ok' a;
select pack_mark(md5('p1')::uuid, 'on', 'k:0:A', md5('o1')::uuid, 15372, '15372')->>'message' b;
select pack_mark(md5('p1')::uuid, 'check', 'k:1:', md5('o1')::uuid, 15374, '15374')->>'message' c;
select pack_mark(md5('p1')::uuid, 'on', 'k:9:', md5('o2')::uuid, null, null)->>'message' d;
\echo -- on: B out of order, 7 by hand; check A; packed refused with 1 of 3, then all checked and packed
select pack_mark(md5('p1')::uuid, 'on', 'k:0:B', md5('o1')::uuid, 15373, '15373', true)->>'ok' e;
select pack_mark(md5('p1')::uuid, 'on', 'k:1:', md5('o1')::uuid, null, null)->>'ok' f;
select pack_mark(md5('p1')::uuid, 'check', 'k:0:A', md5('o1')::uuid, 15372, '15372')->>'ok' g;
select pack_done(md5('p1')::uuid, 3)->>'message' h;
select pack_mark(md5('p1')::uuid, 'check', 'k:0:B', md5('o1')::uuid, 15373, '15373')->>'ok' i;
select pack_mark(md5('p1')::uuid, 'check', 'k:1:', md5('o1')::uuid, null, '15374')->>'ok' j;
select pack_done(md5('p1')::uuid, 3)->>'message' k;
\echo -- Tools 3.40: weight after packing: too small refused, 412.25 kept as 412.3 by Kevin
select pack_weight(md5('p1')::uuid, 5)->>'message' wt1;
select pack_weight(md5('p1')::uuid, 412.25)->>'lbs' wt2;
reset role;
select name, packed_at is not null as packed, packed_by, weight_lbs, weight_by from pallets where name = 'SFD 1';
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
\echo -- a packed pallet refuses more ticks; taking an on back while checked is refused; undoing a check opens it again
select pack_mark(md5('p1')::uuid, 'on', 'k:2:', md5('o1')::uuid, null, null)->>'message' l;
select pack_undo((select id from pack_marks where row_key = 'k:0:A' and pass = 'on'))->>'message' m;
select pack_undo((select max(id) from pack_marks where pass = 'check'))->>'message' n;
\echo -- a direct insert is refused
insert into pack_marks(pallet_id, pass, row_key) values (md5('p1')::uuid, 'on', 'z');
reset role;
select name, packed_at is not null as packed from pallets where name = 'SFD 1';
select pass, row_key, panel_id, how, out_of_order, by_name, state from pack_marks order by id;

\echo -- Tools 3.116 admin override (Andrew 23 Dec): the shop cannot hand tick a sticker (refused message), cannot override (error), cannot call pack_mark_do (error)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select pack_mark(md5('p1')::uuid, 'check', 'k:1:', md5('o1')::uuid, 15374, null)->>'message' o;
select pack_override(md5('p1')::uuid, 'check', 'k:1:', md5('o1')::uuid, 15374);
select pack_mark_do(md5('p1')::uuid, 'check', 'k:1:', md5('o1')::uuid, 15374, null, false, 'override');
select can_override_pack() as shop_can_override;
\echo -- an admin can: checks 15374 by override (ok, then already), and the pallet can be packed again
select set_config('request.jwt.claim.sub', md5('admin3')::uuid::text, false);
select can_override_pack() as admin_can_override;
select pack_override(md5('p1')::uuid, 'check', 'k:1:', md5('o1')::uuid, 15374)->>'ok' p;
select pack_override(md5('p1')::uuid, 'check', 'k:1:', md5('o1')::uuid, 15374)->>'message' q;
select pack_done(md5('p1')::uuid, 3)->>'message' r;
\echo -- an override needs the door On first, like a scan
select pack_undo((select max(id) from pack_marks where pass = 'check' and state = 'ok'))->>'ok' s;
select pack_undo((select id from pack_marks where row_key = 'k:1:' and pass = 'on' and state = 'ok'))->>'ok' t;
select pack_override(md5('p1')::uuid, 'check', 'k:1:', md5('o1')::uuid, 15374)->>'message' u;
reset role;
select pass, row_key, panel_id, how, code, by_name, state from pack_marks where how = 'override' order by id;
