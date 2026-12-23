-- TEST ONLY. Run by receiving.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
grant select on all tables in schema public to service_role;  -- as on Supabase
insert into auth.users(id,email) values (md5('shop')::uuid,'shop@x.ca'), (md5('office')::uuid,'office@x.ca'), (md5('stranger')::uuid,'stranger@x.ca');
update profiles set name='Kevin', role='manufacturing' where id=md5('shop')::uuid;
update profiles set name='Office', role='user' where id=md5('office')::uuid;

\echo -- server loads one order: line 10 single (panel 101), line 11 double (102, 103), line 12 single (104)
set role service_role;
select recv_load('[{"order_id":5288,"order_no":"5288","last_name":"CDC Mukhopadhyaya","first_name":"1110","client":"CDC Mukhopadhyaya, 1110","order_status":"Ordered","lines":[
 {"id":10,"opening":"1","status":"Ordered","panels":[{"id":101}]},
 {"id":11,"opening":"2","status":"Ordered","panels":[{"id":102},{"id":103}]},
 {"id":12,"opening":"3","status":"Ordered","panels":[{"id":104}]}]}]'::jsonb);
reset role;

\echo -- office user and stranger: refused, see nothing (want 2 errors, 0 0)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('office')::uuid::text, false);
select recv_receive(5288, '{}'::jsonb, array[101]);
select count(*) as office_sees from recv_orders;
select set_config('request.jwt.claim.sub', md5('stranger')::uuid::text, false);
select count(*) as stranger_sees from recv_orders;

\echo -- shop: receives 101 and 102, 103 back ordered, a door from nowhere refused
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select count(*) as shop_sees from recv_orders;
select recv_receive(5288, '{"po":"CDC MUKHOPADHYAYA 1110","supplier":"Elmira"}'::jsonb, array[999]);
select recv_receive(5288, '{"po":"CDC MUKHOPADHYAYA 1110","supplier":"Elmira","slip_no":"32161"}'::jsonb, array[101,102], '[{"panel":103,"description":"30 x 96"}]'::jsonb);
reset role;
\echo -- pending: line 10 Received, line 11 waiting (want lines [10], waiting [11])
set role service_role;
select jsonb_pretty(recv_pending());
select recv_report(('[{"slip":' || (select min(id) from recv_slips) || ',"order_id":5288,"state":"written","note":"ok","lines":[{"line":10,"status_id":3,"old_status":2}],"order":{"status_id":9,"old_status":8}}]')::jsonb);
reset role;
\echo -- written slip cannot be undone (want error)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select recv_undo((select min(id) from recv_slips));
\echo -- second slip: 103 and 101 again (101 already), line 11 now Received
select recv_receive(5288, '{"slip_no":"32200"}'::jsonb, array[101,103]);
select panel_id, slip_id from recv_panels order by 1;
select b.panel_id, exists(select 1 from recv_panels p where p.panel_id=b.panel_id) as arrived from recv_backorders b;
reset role;
set role service_role;
select jsonb_pretty(recv_pending());
reset role;
\echo -- undo the new slip: 103 back off
set role authenticated;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select recv_undo((select max(id) from recv_slips));
select panel_id from recv_panels order by 1;
select id, state, received, backordered, received_by_name from recv_slips order by id;
reset role;
\echo -- authenticated cannot call server functions (want 2 errors)
set role authenticated;
select recv_pending();
select recv_load(null);
reset role;
\echo -- damaged (Andrew 20 Dec): 103 damaged on a new slip -> line 11 QC Failed; a door from nowhere refused
set role authenticated;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select recv_receive(5288, '{"slip_no":"32300"}'::jsonb, '{}'::int[], '[]'::jsonb, '[{"panel":999}]'::jsonb);
select recv_receive(5288, '{"slip_no":"32300"}'::jsonb, '{}'::int[], '[]'::jsonb, '[{"panel":103,"door":"Door 11B","description":"30 x 96","note":"corner crushed"}]'::jsonb);
select slip_id, panel_id, door_order_id, door, note from recv_damaged;
select id, state, received, damaged from recv_slips order by id desc limit 1;
reset role;
set role service_role;
select jsonb_pretty(recv_pending());
reset role;
\echo -- undo the damaged slip: recv_damaged empty
set role authenticated;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select recv_undo((select max(id) from recv_slips));
select count(*) as damaged_left from recv_damaged;
