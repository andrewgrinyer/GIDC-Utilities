-- TEST ONLY. Run by activity-log.sh against the throwaway database.
\pset footer off
insert into auth.users(id,email) values (md5('andrew')::uuid,'a@x') on conflict do nothing;
insert into profiles(id,name,role) values (md5('andrew')::uuid,'Andrew','admin') on conflict (id) do update set role='admin', name='Andrew';
insert into dealer_orders(id, order_ref, access_order_id, status) values (md5('o1')::uuid, 'SFD SMITH 12', 4955, 'submitted');
\echo -- Sam (office) moves the portal order on; the server marks it shipped
select set_config('request.jwt.claim.sub', md5('sam')::text, false);
update dealer_orders set status = 'in_production' where id = md5('o1')::uuid;
update dealer_orders set status = 'in_production' where id = md5('o1')::uuid;   -- same status: no row
select set_config('request.jwt.claim.sub', '', false);
update dealer_orders set status = 'shipped' where id = md5('o1')::uuid;
insert into access_write_jobs(order_id, kind, status, requested_by) values (md5('o1')::uuid, 'new', 'written', md5('andrew')::uuid);
insert into recv_slips(order_no, client, supplier, slip_no, received, backordered, received_by_name) values ('4953','Test, A','Elmira','S1',3,1,'Pat');
insert into change_orders(customer, sent_by_name, status, decided_by_name, decided_at) values ('Jones','Kevin','approved','Andrew', now());
update pallets set cleared_at = now(), cleared_by = 'Andrew' where id = (select id from pallets limit 1);
select order_ref, status_from, status_to, by_name from order_status_log order by id;

\echo -- Andrew (admin) reads the log
select set_config('request.jwt.claim.sub', md5('andrew')::text, false);
set role authenticated;
select gidc_activity_log(current_date - 1, current_date)->'people' as people;
select e->>'kind' kind, e->>'who' who, e->>'what' what, e->>'order' ord, e->>'door' door
  from jsonb_array_elements(gidc_activity_log(current_date - 1, current_date)->'rows') e;
\echo -- filtered to Kevin
select e->>'who' who, e->>'what' what, e->>'door' door from jsonb_array_elements(gidc_activity_log(current_date, current_date, 'Kevin')->'rows') e;
\echo -- filtered to order updates
select count(*) order_updates from jsonb_array_elements(gidc_activity_log(current_date, current_date, null, 'Order Update')->'rows') e;
\echo -- people list stays whole when filtered
select jsonb_array_length(gidc_activity_log(current_date, current_date, 'Kevin')->'people') people;
\echo -- Sam (office, not admin) is refused; reading the table gives nothing
reset role;
select set_config('request.jwt.claim.sub', md5('sam')::text, false);
set role authenticated;
select count(*) sam_rows from order_status_log;
\set ON_ERROR_STOP 0
select gidc_activity_log(current_date, current_date);
