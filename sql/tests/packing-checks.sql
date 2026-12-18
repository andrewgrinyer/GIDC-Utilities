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
reset role;
select name, packed_at is not null as packed, packed_by from pallets where name = 'SFD 1';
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
