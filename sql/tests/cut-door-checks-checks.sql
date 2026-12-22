-- TEST ONLY. Run by cut-door-checks.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('manufacturing')::uuid,'m@x.ca'), (md5('installer2')::uuid,'i@x.ca'), (md5('boss')::uuid,'b@x.ca');
update profiles set name='Shop Guy', role='manufacturing' where id=md5('manufacturing')::uuid;
update profiles set name='installer2', role='installer' where id=md5('installer2')::uuid;
update profiles set name='Andrew', role='admin' where id=md5('boss')::uuid;
set role service_role;
select cut_load(jsonb_build_array(jsonb_build_object('order_id',4955,'order_no','4953','client','Test, A','cut_date','2026-12-18','lines',
  jsonb_build_array(jsonb_build_object('id',8598,'opening','6','type_id',1,'type','Single Swing','qty',20,
    'panels',(select jsonb_agg(jsonb_build_object('id',15000+g,'position','A')) from generate_series(1,20) g))))), '2026-12-14', '2027-01-08');
reset role;

\echo -- installer: refused (want error)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('installer2')::uuid::text, false);
select cut_check_count(15001);
reset role;

\echo -- shop: door 1 opens a check, the same door again does not count, doors 2..15 none, 16 opens a check
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select cut_check_count(15001) - 'check' as d1, (cut_check_count(15001))->>'counted' as again;
select count(*) filter (where (cut_check_count(15000+g))->>'check' is not null) as checks_2_to_15 from generate_series(2,15) g;
select (cut_check_count(15016))->>'seq' as seq16, (select count(*) from cut_door_checks) as checks;
select cut_check_count(99)->>'message' as unknown;
select seq, opening, position, state, door->>'type' as type from cut_door_checks order by seq;

\echo -- pass the first, problem on the second, where, emailed
select cut_check_pass(1, '{"w_top":true}')->>'message' as pass, cut_check_pass(1, '{}')->>'ok' as pass_again;
select cut_check_problem(2)->>'message' as problem;
select cut_check_where(2, '[]')->>'message' as where_empty, cut_check_where(2, '["Handle Hole"]')->>'message' as where_ok;
select cut_check_emailed(2, '["Handle Hole"]', 'to andrew') as emailed;
select id, state, ticks, problems, checked_name, problem_at is not null as has_problem_at, emailed_problems from cut_door_checks order by id;

\echo -- shop cannot clear, admin can
select cut_check_clear(2)->>'message' as shop_clear;
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false);
select can_clear_cut_check() as admin_can, cut_check_clear(2)->>'message' as admin_clear, cut_check_clear(2)->>'ok' as again;
select id, state, cleared_name from cut_door_checks order by id;
reset role;
select revision > 0 as bumped from cut_state;
