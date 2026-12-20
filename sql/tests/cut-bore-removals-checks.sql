-- TEST ONLY. Run by cut-bore-removals.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('manufacturing')::uuid,'m@x.ca'), (md5('installer2')::uuid,'i@x.ca');
update profiles set name='Shop Guy', role='manufacturing' where id=md5('manufacturing')::uuid;
update profiles set name='installer2', role='installer' where id=md5('installer2')::uuid;
set role service_role;
select cut_load('[{"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-18","lines":[
  {"id":8598,"opening":"6","type_id":1,"type":"Single Swing","qty":1,"panels":[{"id":15372,"position":"A"}]},
  {"id":8599,"opening":"7","type_id":4,"type":"ByPass","qty":0}]}]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
select revision as rev_before from cut_state;

\echo -- installer: refused (want error), reads nothing
set role authenticated;
select set_config('request.jwt.claim.sub', md5('installer2')::uuid::text, false);
select cut_bore_request(15372, 'Customer wants no handle');
select count(*) as installer_sees from cut_bore_removals;
reset role;

\echo -- shop: no reason, unknown door, good, twice
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select cut_bore_request(15372, '  ')->>'message' as m;
select cut_bore_request(99, 'x')->>'message' as m;
select cut_bore_request(15372, 'Pocket door, no handle bore')->>'message' as m;
select cut_bore_request(15372, 'again')->>'message' as m;
select order_no, opening, position, reason, asked_name, state, door->>'type' as type, door->'panel'->>'position' as panel from cut_bore_removals;
select cut_bore_emailed(1, 'sent') as first, cut_bore_emailed(1) as second;
reset role;
select revision as rev_after from cut_state;

\echo -- received clears it, then a new request is allowed, then take back
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select cut_bore_received(1)->>'message' as m, cut_bore_received(1)->>'message' as again;
select cut_bore_request(15372, 'second time')->>'message' as m;
select cut_bore_cancel(2)->>'message' as m, cut_bore_cancel(2)->>'message' as again;
select id, state, received_name, received_at is not null as got, cancelled_at is not null as cancelled from cut_bore_removals order by id;
\echo -- direct writes refused (want error)
insert into cut_bore_removals(access_order_id, door_order_id, panel_id, reason) values (1,1,1,'x');
reset role;
