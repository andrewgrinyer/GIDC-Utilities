-- TEST ONLY. Run by door-status.sh against the throwaway database.
\set ON_ERROR_STOP 1
\pset footer off
set role service_role;
select cut_load('[{"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-18","lines":[
  {"id":8598,"opening":"6","type_id":4,"qty":2,"panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]},
  {"id":8599,"opening":"7","type_id":1,"qty":1,"panels":[{"id":15374,"position":"A"}]}]}]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
\echo -- nothing marked: no targets (want [])
select door_status_targets();
\echo -- one of two doors primed: line 8598 no target yet; line 8599 sanded
insert into finish_marks(step, access_order_id, door_order_id, panel_id) values ('prime',4955,8598,15372), ('sand',4955,8599,15374);
select jsonb_pretty(door_status_targets());
\echo -- second door sanded: line 8598 = lowest = Initial Sanded
insert into finish_marks(step, access_order_id, door_order_id, panel_id) values ('sand',4955,8598,15373);
select x->>'line' as line, x->>'target' as target, x->'marks' as marks from jsonb_array_elements(door_status_targets()) x;
\echo -- server reports it wrote both
select door_status_report('[{"line":8598,"order_id":4955,"state":"written","status_id":7,"old_status":6,"source":"finishing","marks":[1,3]},
                           {"line":8599,"order_id":4955,"state":"written","status_id":7,"old_status":6,"source":"finishing","marks":[2]}]');
select id, step, state from finish_marks order by id;
select * from door_status_writes order by 1;
\echo -- QC hold on one door: line 8598 Quality Hold, last written 7
insert into finish_marks(step, access_order_id, door_order_id, panel_id) values ('qc_hold',4955,8598,15372);
select x->>'line' as line, x->>'target' as target, x->>'last_written' as last from jsonb_array_elements(door_status_targets()) x;
\echo -- 8599 sand undone: no marks left, target empty, server will put it back (old 6)
update finish_marks set state = 'undone' where id = 2;
select x->>'line' as line, x->>'target' as target, x->>'old_status' as old from jsonb_array_elements(door_status_targets()) x where x->>'line' = '8599';
select door_status_report('[{"line":8599,"order_id":4955,"state":"reverted","marks":[]}]');
select count(*) as writes_left from door_status_writes;
\echo -- the pallet is packed: both lines Ready for Install
insert into dealer_orders(id, access_order_id) values (md5('d1')::uuid, 4955);
insert into pallets(id, name, packed_at) values (md5('p1')::uuid, 'SFD 1', now());
insert into pallet_orders(order_id, pallet_id) values (md5('d1')::uuid, md5('p1')::uuid);
select x->>'line' as line, x->>'target' as target, x->>'source' as source from jsonb_array_elements(door_status_targets()) x;
\echo -- not for the screens (want permission denied)
\set ON_ERROR_STOP 0
set role authenticated;
select door_status_targets();
