-- TEST ONLY. Run by cut-miscuts.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('manufacturing')::uuid,'m@x.ca'), (md5('installer2')::uuid,'i@x.ca');
update profiles set name='Shop Guy', role='manufacturing' where id=md5('manufacturing')::uuid;
update profiles set name='installer2', role='installer' where id=md5('installer2')::uuid;
set role service_role;
select cut_load('[{"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-18","lines":[
  {"id":8598,"opening":"6","type_id":4,"type":"ByPass","qty":2,"panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]}]}]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
insert into production_board_installs(appt_id, truck, kind, starts_at, access_order_id, order_no, client)
values (1, 'GMC 1', 'Install', now() + interval '3 days', 4955, '4953', 'Test, A');

\echo -- installer: refused (want error)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('installer2')::uuid::text, false);
select cut_miscut(15372, 'Wrong size');
reset role;

\echo -- shop: no reason, unknown door, good, twice
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select cut_miscut(15372, ' ')->>'message' as m;
select cut_miscut(99, 'Damaged')->>'message' as m;
select cut_miscut(15372, 'Wrong size', 'cut 1/2 short')->>'message' as m;
select cut_miscut(15372, 'Wrong size')->>'message' as m;
select order_no, opening, position, reason, note, reported_name, install_truck, install_at is not null as has_install, door->>'type' as type, door->'panel'->>'position' as panel from cut_miscuts;
select cut_miscut_emailed(1, 'sent') as first, cut_miscut_emailed(1) as second;
reset role;
select (select revision from production_board_state) as board_rev, (select revision from cut_state) as cut_rev;

\echo -- installer reads nothing unless the board helper lets them (role list)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('installer2')::uuid::text, false);
select count(*) as installer_sees from cut_miscuts;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select cut_miscut_done(1)->>'message' as m, cut_miscut_done(1)->>'message' as again;
select cut_miscut_cancel(1)->>'message' as m;
select state, done_at is not null as done from cut_miscuts;
reset role;
