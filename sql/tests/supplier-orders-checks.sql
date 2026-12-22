-- Checks for sql/supplier-orders.sql, run by supplier-orders.sh on a local
-- stand in. Read the PASS / FAIL lines.
\pset footer off
\pset tuples_only on
grant select on all tables in schema public to service_role, authenticated;   -- as on Supabase
grant usage on schema storage to authenticated;
grant select, insert on storage.objects to authenticated;
insert into auth.users(id, email) values (md5('shop')::uuid, 'shop@x.ca'), (md5('office')::uuid, 'office@x.ca'),
  (md5('elm')::uuid, 'orders@elmira.ca'), (md5('mas')::uuid, 'orders@masonite.ca'), (md5('elmstaff')::uuid, 'staff@x.ca'), (md5('part')::uuid, 'part@x.ca')
  on conflict do nothing;
update profiles set name = 'Kevin', role = 'manufacturing' where id = md5('shop')::uuid;
update profiles set name = 'Office', role = 'user' where id = md5('office')::uuid;
update profiles set name = 'Andrew', role = 'admin' where id = md5('admin')::uuid;
update profiles set name = 'Elmira Orders', role = null, supplier_name = '  ELMIRA door AND  Trim ' where id = md5('elm')::uuid;
update profiles set name = 'Part', role = null, supplier_name = 'Elmira' where id = md5('part')::uuid;
update profiles set name = 'Masonite', role = null, supplier_name = 'Masonite' where id = md5('mas')::uuid;
-- a staff login that also carries a supplier name is staff, never a supplier
update profiles set name = 'Mixed', role = 'manufacturing', supplier_name = 'Elmira' where id = md5('elmstaff')::uuid;

-- an Order Supplies P.O. to Elmira (SHP) and one to someone else
insert into supply_orders (category, po_no, supplier_name, needed_by, status, requested_by) values
  ('shop', 'SHP00001', 'Elmira Door + Trim', current_date + 5, 'requested', 'Ashley'),
  ('shop', 'SHP00002', 'Uline', current_date + 5, 'requested', 'Ashley');
insert into supply_order_lines (order_id, shop_name, supplier_item, unit, qty)
  select id, 'Door Stop 11mm', 'DS11', 'piece', 40 from supply_orders where po_no = 'SHP00001';

\echo -- server loads three Access orders: Bigus sent, Moretta not sent, Kendall received
set role service_role;
select sup_access_load('[
 {"order_no":"5288","order_id":5288,"po":"CDC BIGUS 1850","order_status":"Order Sent","sent":true,"received":false,"arrival":"2027-01-14","cut":"2027-01-18","prime":"2027-01-19","paint":"2027-01-19","pack":"2027-01-20","doors":18,
  "lines":[{"opening":"1","type":"Single Swing","style":"Rosario","w":28,"h":80,"thick":"1 3/8","core":"HC","qty":2}]},
 {"order_no":"5247","order_id":5247,"po":"MORETTA 1905","order_status":"To Be Ordered","sent":false,"received":false,"doors":11,"lines":[]},
 {"order_no":"4717","order_id":4717,"po":"KENDALL 15","order_status":"In Production","sent":true,"received":true,"arrival":"2026-12-17","cut":"2026-12-21","doors":12,"lines":[]}]'::jsonb);
reset role;
select case when (select count(*) from sup_access) = 3 and (select cut from sup_initial where order_no = '5288') = '2027-01-18'
  then 'PASS server load keeps the original plan' else 'FAIL load' end;

set role authenticated;
\echo -- who may open what
select set_config('request.jwt.claim.sub', md5('office')::uuid::text, false);
do $$ begin perform sup_staff_list(); raise notice 'FAIL office opened the staff list';
exception when others then raise notice 'PASS office (role user) refused: %', sqlerrm; end $$;
select case when (select count(*) from sup_access) = 0 and (select count(*) from sup_dates) = 0 then 'PASS office reads no tables' else 'FAIL office reads' end;

select set_config('request.jwt.claim.sub', md5('mas')::uuid::text, false);
do $$ begin perform sup_supplier_list(); raise notice 'FAIL Masonite (no vendor set up) opened a list';
exception when others then raise notice 'PASS a supplier with no vendor set up is refused: %', sqlerrm; end $$;

select set_config('request.jwt.claim.sub', md5('part')::uuid::text, false);
select case when my_supplier() is null then 'PASS part of the company name (Elmira) opens nothing' else 'FAIL partial name matched' end;
select set_config('request.jwt.claim.sub', md5('elmstaff')::uuid::text, false);
select case when my_supplier() is null and sup_role() = 'staff' then 'PASS a staff login with a supplier name is staff, not a supplier' else 'FAIL mixed login' end;

\echo -- Elmira: own list only
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select case when my_supplier() = 'Elmira' then 'PASS Elmira Door + Trim login works for Elmira' else 'FAIL my_supplier ' || coalesce(my_supplier(), 'null') end;
select case when (sup_supplier_list()->'rows') @> '[{"po":"CDC BIGUS 1850"}]'
             and not (sup_supplier_list()->'rows') @> '[{"po":"MORETTA 1905"}]'
             and not (sup_supplier_list()->'rows') @> '[{"po":"KENDALL 15"}]'
  then 'PASS Elmira sees the sent order, not the unsent or received ones' else 'FAIL supplier rows ' || (sup_supplier_list()->'rows')::text end;
select case when sup_supplier_list()::text !~* '"cut"|"prime"|"paint"|"pack"|order_no|"5288"|install|price'
  then 'PASS no Grinyer schedule, order number or price in what Elmira gets' else 'FAIL leak ' || sup_supplier_list()::text end;
select case when (sup_supplier_list()->'supplies') @> '[{"po":"SHP00001"}]' and not (sup_supplier_list()->'supplies') @> '[{"po":"SHP00002"}]'
  then 'PASS Supplies tab: Elmira sees its SHP order with lines, not Uline''s' else 'FAIL supplies ' || (sup_supplier_list()->'supplies')::text end;
select case when (select count(*) from sup_access) + (select count(*) from sup_orders) + (select count(*) from sup_dates) = 0
  then 'PASS Elmira reads no table directly' else 'FAIL Elmira reads tables' end;
do $$ begin perform sup_staff_list(); raise notice 'FAIL Elmira opened the staff list';
exception when others then raise notice 'PASS Elmira refused the staff list: %', sqlerrm; end $$;
do $$ begin perform sup_enter_date('MORETTA 1905', '99999', current_date + 10); raise notice 'FAIL Elmira dated an unsent order';
exception when others then raise notice 'PASS Elmira cannot touch an order not sent to them: %', sqlerrm; end $$;
select sup_enter_date('CDC BIGUS 1850', '35796', '2027-01-27', null, 'Glass back ordered', 'Delayed') is not null as elmira_date;
select sup_enter_date('SHP00001', '35411', current_date + 3) is not null as elmira_supply_date;
do $$ begin perform sup_decide((select max(id) from sup_dates), true, null, null); raise notice 'FAIL Elmira approved';
exception when others then raise notice 'PASS Elmira cannot approve: %', sqlerrm; end $$;
select case when (sup_supplier_list()->'rows'->0->'dates'->0->>'status') = 'pending' then 'PASS Elmira sees her date waiting' else 'FAIL pending view' end;
insert into storage.objects (bucket_id, name) values ('supplier-confirmations', 'elmira/a.pdf');
do $$ begin insert into storage.objects (bucket_id, name) values ('supplier-confirmations', 'masonite/a.pdf'); raise notice 'FAIL Elmira wrote outside her folder';
exception when others then raise notice 'PASS Elmira stores files only in her own folder: %', sqlerrm; end $$;
select sup_add_confirmation('CDC BIGUS 1850', '35796', 'elmira/a.pdf', 'SalesOrd_35796.pdf',
  '{"confirmation_date":"2026-12-15","lines":[]}'::jsonb, '{"found":18,"of":18}'::jsonb) is not null as elmira_conf;

\echo -- shop (manufacturing): enters a date, cannot approve
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select sup_enter_date('CDC BIGUS 1850', '35796', '2027-01-29', null, 'phoned') is not null as shop_date;
do $$ begin perform sup_decide((select max(id) from sup_dates), true, null, null); raise notice 'FAIL shop approved';
exception when others then raise notice 'PASS staff who are not admins cannot approve: %', sqlerrm; end $$;
select case when (select count(*) from sup_dates where status = 'pending') = 3 then 'PASS every new date waits (3 pending)' else 'FAIL pending count' end;
select case when sup_waiting_count() = 3 then 'PASS tile count 3' else 'FAIL tile count' end;

\echo -- admin
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
do $$ begin perform sup_decide((select min(id) from sup_dates where status = 'pending'), false, '', null); raise notice 'FAIL turned down with no reason';
exception when others then raise notice 'PASS turning down needs a reason: %', sqlerrm; end $$;
select sup_decide((select max(id) from sup_dates where status = 'pending'), false, 'Elmira already gave us 1/27', null) is not null as turned_down;
select sup_decide((select min(id) from sup_dates where status = 'pending' and value = '2027-01-27'), true, null,
  '{"arrival":"2027-01-27","cut":"2027-01-29","prime":"2027-02-01","paint":"2027-02-01","pack":"2027-02-02"}'::jsonb)->>'move' is not null as approved_move;
select sup_enter_date('CDC BIGUS 1850', '35796', '2027-01-28') is not null as admin_date;
do $$ begin perform sup_decide((select max(id) from sup_dates where status = 'pending'), true, null, '{"arrival":"2027-01-28"}'::jsonb);
  raise notice 'FAIL second move queued on the same order';
exception when others then raise notice 'PASS one waiting move per order: %', sqlerrm; end $$;
do $$ begin perform sup_decide((select min(id) from sup_dates where status = 'approved'), true, null, null); raise notice 'FAIL approved twice';
exception when others then raise notice 'PASS a decided date cannot be decided again: %', sqlerrm; end $$;
do $$ begin perform sup_decide((select min(id) from sup_dates where status = 'pending'), true, null, '{"install":"2027-02-05"}'::jsonb);
  raise notice 'FAIL install date moved';
exception when others then raise notice 'PASS the install date is never moved: %', sqlerrm; end $$;
select case when (sup_staff_list()->'moves'->0->'dates') = '{"arrival":"2027-01-27","cut":"2027-01-29","prime":"2027-02-01","paint":"2027-02-01","pack":"2027-02-02"}'::jsonb
  then 'PASS the move waits with only the ticked dates' else 'FAIL move ' || (sup_staff_list()->'moves')::text end;
select sup_load_sheet('[{"sales_order":"35351","date_ordered":"2026-11-26","po":"OZDEMIR 17","confirmed":"2027-01-14","want":"2027-01-04"},
                        {"sales_order":"35360","date_ordered":"2026-11-26","po":"STEFFAN 410","confirmed":"In Stock","shipping":"Ready To Ship"}]'::jsonb)->>'added' as sheet_added;
select case when (sup_load_sheet('[{"sales_order":"35351","po":"OZDEMIR 17"}]'::jsonb)->>'skipped') = '1' then 'PASS loading the sheet twice adds nothing' else 'FAIL sheet twice' end;
select case when (select count(*) from sup_dates where entered_as = 'sheet' and status = 'approved') = 2 then 'PASS sheet dates load as already approved' else 'FAIL sheet dates' end;
do $$ begin perform sup_enter_date('X', null, current_date + 900); raise notice 'FAIL silly date';
exception when others then raise notice 'PASS a date years away is refused: %', sqlerrm; end $$;
reset role;

\echo -- server writes the move
set role service_role;
select jsonb_array_length(sup_moves_queued()) as queued;
reset role;
select sup_move_done((select min(id) from sup_moves), true, '{"arrival":"2027-01-14","cut":"2027-01-18"}'::jsonb, null)->>'ok' as done;
select case when (select cut from sup_access where order_no = '5288') = '2027-01-29' and (select cut from sup_initial where order_no = '5288') = '2027-01-18'
  then 'PASS Access dates move, the initial plan stays' else 'FAIL after write' end;
set role service_role;
select sup_access_load('[{"order_no":"5288","order_id":5288,"po":"CDC BIGUS 1850","sent":true,"arrival":"2027-01-27","cut":"2027-01-29","doors":18,"lines":[]}]'::jsonb)->>'loaded' as reload;
reset role;
select case when (select cut from sup_initial where order_no = '5288') = '2027-01-18' then 'PASS a later load never changes the initial plan' else 'FAIL initial changed' end;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select case when sup_supplier_list()::text like '%Elmira already gave us 1/27%' then 'PASS Elmira sees why a date was turned down' else 'FAIL turned down note' end;
reset role;

\echo -- the staff list links an Access order to its dealer portal order by the Access link, never by name
insert into dealer_orders (id, order_ref, customer_name, access_order_id, created_by)
  values (md5('portal5288')::uuid, 'Someone Else', 'CDC BIGUS 1850', 5288, md5('admin')::uuid),
         (md5('portalname')::uuid, 'MORETTA 1905', 'MORETTA 1905', null, md5('admin')::uuid) on conflict do nothing;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select case when sup_staff_list()->'portal'->>'5288' = md5('portal5288')::uuid::text and sup_staff_list()->'portal'->>'5247' is null
  then 'PASS portal link by Access order id only' else 'FAIL portal link ' || (sup_staff_list()->'portal')::text end;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select case when sup_supplier_list()::text not like '%' || md5('portal5288')::uuid::text || '%' then 'PASS Elmira never gets the portal link' else 'FAIL Elmira sees portal link' end;
do $$ begin perform sup_portal_links(); raise notice 'FAIL anyone can call sup_portal_links';
exception when insufficient_privilege then raise notice 'PASS sup_portal_links is not callable directly'; end $$;
reset role;

\echo -- GDL (Andrew 22 Dec): an order with only GDL doors never appears; a mixed order shows only its regular doors
set role service_role;
select sup_access_load('[
 {"order_no":"5288","order_id":5288,"po":"CDC BIGUS 1850","sent":true,"arrival":"2027-01-27","cut":"2027-01-29","doors":18,"lines":[]},
 {"order_no":"5267","order_id":5267,"po":"DERRY 2120","sent":true,"cut":"2027-01-25","doors":11,"lines":[
   {"opening":"1","type":"Single Swing","style":"Mercer","w":30,"h":80,"core":"HC","qty":8,"pt":1},
   {"opening":"2","type":"ByPass","style":"Select","w":36,"h":80,"core":"","qty":3,"pt":2}]},
 {"order_no":"5300","order_id":5300,"po":"GDLONLY 1","sent":true,"cut":"2027-01-25","doors":2,"lines":[
   {"opening":"1","type":"ByPass","style":"Glissade Swept","w":60,"h":80,"qty":2,"pt":3}]}]'::jsonb)->>'loaded' as gdl_load;
reset role;
select case when not exists (select 1 from sup_access where po = 'GDLONLY 1') then 'PASS an order with only GDL doors never appears' else 'FAIL GDL only order shows' end;
select case when (select doors from sup_access where po = 'DERRY 2120') = 8 and (select jsonb_array_length(lines) from sup_access where po = 'DERRY 2120') = 1
            and (select lines::text from sup_access where po = 'DERRY 2120') not like '%Select%'
  then 'PASS a mixed order shows only its regular doors (8, not 11)' else 'FAIL mixed order ' || (select doors || ' ' || lines::text from sup_access where po = 'DERRY 2120') end;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select case when sup_supplier_list()::text not like '%GDLONLY%' and sup_supplier_list()::text not like '%Select%' then 'PASS Elmira never sees GDL doors' else 'FAIL Elmira sees GDL' end;
reset role;

\echo -- a date sets the shipping update by itself (Andrew 22 Dec)
create or replace function pg_temp.ship() returns text language sql security definer as $f$ select shipping from public.sup_orders where po = 'DERRY 2120' and sales_order = '40001' $f$;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select sup_enter_date('DERRY 2120', '40001', '2027-01-20', null, null, null)->>'ok' as d1;
reset role; select case when pg_temp.ship() = 'On Track' then 'PASS first date sets On Track' else 'FAIL first ' || coalesce(pg_temp.ship(), 'null') end; set role authenticated;
select sup_enter_date('DERRY 2120', '40001', '2027-01-24', null, null, null)->>'ok' as d2;
reset role; select case when pg_temp.ship() = 'Delayed' then 'PASS a later date sets Delayed' else 'FAIL later' end; set role authenticated;
select sup_enter_date('DERRY 2120', '40001', '2027-01-22', null, null, null)->>'ok' as d3;
reset role; select case when pg_temp.ship() = 'On Track' then 'PASS an earlier date sets On Track again' else 'FAIL earlier' end;

\echo -- Ready To Ship button
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select sup_ready_to_ship('DERRY 2120', '40001', true)->>'ok' as r1;
reset role; select case when pg_temp.ship() = 'Ready To Ship' and (select ready_name from sup_orders where po = 'DERRY 2120') is not null then 'PASS Ready To Ship marks with who and when' else 'FAIL ready' end; set role authenticated;
select sup_ready_to_ship('DERRY 2120', '40001', false)->>'ok' as r2;
reset role; select case when pg_temp.ship() = 'On Track' and (select ready_at from sup_orders where po = 'DERRY 2120') is null then 'PASS Undo puts the date status back' else 'FAIL undo ' || coalesce(pg_temp.ship(), 'null') end; set role authenticated;
select sup_ready_to_ship('DERRY 2120', '40001', true)->>'ok' as r3;
select sup_enter_date('DERRY 2120', '40001', '2027-01-29', null, null, null)->>'ok' as d5;
reset role; select case when pg_temp.ship() = 'Delayed' then 'PASS a new date replaces Ready To Ship' else 'FAIL new date after ready' end; set role authenticated;
do $$ begin perform sup_ready_to_ship('GDLONLY 1', null, true); raise notice 'FAIL Elmira marked an order that is not hers';
exception when others then raise notice 'PASS Ready To Ship only on her own sent orders'; end $$;
reset role;

\echo -- a date for some doors only (Andrew 22 Dec: "one door might be late")
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select sup_enter_date('DERRY 2120', '40001', '2027-02-10', null, 'One door late', null, 'doors', '["30|80|HC|MERCER|13/8"]'::jsonb)->>'ok' as door_date;
select sup_enter_date('DERRY 2120', '40001', '2027-01-25', null, null, null, 'doors', '[]'::jsonb)->>'ok' as all_doors_date;
select sup_ready_to_ship('DERRY 2120', '40001', true, 'doors', '["30|80|HC|MERCER|13/8"]'::jsonb)->>'ok' as ready_some;
reset role;
select case when (select doors from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'DERRY 2120' and d.value = '2027-02-10') = '["30|80|HC|MERCER|13/8"]'::jsonb
  then 'PASS a date keeps the doors it covers' else 'FAIL door date' end;
select case when (select doors from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'DERRY 2120' and d.value = '2027-01-25') is null
  then 'PASS an empty door list means every door' else 'FAIL all doors' end;
select case when (select ready_doors from sup_orders where po = 'DERRY 2120' and sales_order = '40001') = '["30|80|HC|MERCER|13/8"]'::jsonb
  then 'PASS Ready To Ship can name its doors' else 'FAIL ready doors' end;
set role authenticated;
select sup_ready_to_ship('DERRY 2120', '40001', false)->>'ok' as unready;
reset role;
select case when (select ready_doors from sup_orders where po = 'DERRY 2120' and sales_order = '40001') is null then 'PASS Undo clears the Ready To Ship doors' else 'FAIL unready doors' end;
\echo -- every door its own date, several doors in one save (Andrew 22 Dec)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select sup_enter_date('DERRY 2120', '40001', null, null, 'Two doors late', null, 'doors', null, '{"D3-1":"2027-02-12","D5-2":"2027-02-19"}'::jsonb)->>'ok' as per_door;
select sup_enter_date('DERRY 2120', '40001', null, null, null, null, 'doors', null, '{"D6-1":"TBD","D7-1":"2027-02-01"}'::jsonb)->>'ok' as per_door_tbd;
reset role;
select case when (select d.value from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'DERRY 2120' and d.note = 'Two doors late') = '2027-02-19'
             and (select d.doors @> '["D3-1","D5-2"]'::jsonb and d.door_dates->>'D3-1' = '2027-02-12' and d.status = 'pending' from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'DERRY 2120' and d.note = 'Two doors late')
  then 'PASS one save keeps each door''s own date, one entry to approve, its date the latest' else 'FAIL per door dates' end;
select case when exists (select 1 from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'DERRY 2120' and d.door_dates->>'D6-1' = 'TBD' and d.value is null and d.value_text = 'TBD')
  then 'PASS a TBD door makes the entry TBD' else 'FAIL per door TBD' end;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
do $$ begin perform sup_enter_date('DERRY 2120', '40001', null, null, null, null, 'doors', null, '{"D3-1":"soon"}'::jsonb); raise notice 'FAIL a bad door date was taken';
exception when others then raise notice 'PASS a bad door date is refused'; end $$;
select sup_ship('DERRY 2120', '40001', '[{"key":"D1-1","label":"Door 1","qty":1}]'::jsonb, null, 'doors', null, '{"D2-1":"2027-02-05","D3-1":"2027-02-09"}'::jsonb)->>'ok' as part_per_door;
reset role;
select case when exists (select 1 from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'DERRY 2120' and d.note = 'Back ordered doors' and d.value = '2027-02-09' and d.door_dates->>'D2-1' = '2027-02-05')
  then 'PASS back ordered doors each keep their own date' else 'FAIL back ordered per door' end;

\echo -- Shipped and Partial Shipped (Andrew 22 Dec)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select sup_ship('DERRY 2120', '40001', '[{"key":"30|80|HC|MERCER|13/8","label":"Mercer 30 x 80","qty":5}]'::jsonb, '2027-02-03', 'doors', '["30|80|HC|MERCER|13/8"]'::jsonb)->>'doors' as partial_doors;
reset role;
select case when pg_temp.ship() = 'Partial Shipped' then 'PASS partial shipment marks Partial Shipped' else 'FAIL partial ' || coalesce(pg_temp.ship(), 'null') end;
select case when exists (select 1 from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'DERRY 2120' and d.value = '2027-02-03' and d.status = 'pending' and d.note = 'Back ordered doors' and d.doors = '["30|80|HC|MERCER|13/8"]'::jsonb)
  then 'PASS the back ordered date waits for an admin' else 'FAIL back order date' end;
select case when (select doors from sup_shipments where not full_order order by id desc limit 1) = 5 then 'PASS 5 doors shipped recorded' else 'FAIL shipped count' end;
set role authenticated;
select sup_ship('DERRY 2120', '40001', null, null)->>'doors' as full_doors;
reset role;
select case when pg_temp.ship() = 'Shipped' and (select doors from sup_shipments where full_order order by id desc limit 1) = 8 then 'PASS the rest shipped marks Shipped (8 doors, GDL left out)' else 'FAIL full ' || coalesce(pg_temp.ship(), 'null') end;
create or replace function pg_temp.last_ship() returns bigint language sql security definer as $f$ select max(id) from public.sup_shipments where undone_at is null $f$;
set role authenticated;
select sup_ship_undo(pg_temp.last_ship())->>'ok' as undo;
reset role;
select case when pg_temp.ship() = 'Partial Shipped' then 'PASS Undo goes back to the shipment before' else 'FAIL undo ship ' || coalesce(pg_temp.ship(), 'null') end;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select case when (sup_supplier_list()->'rows') @> '[{"po":"DERRY 2120"}]' and (select jsonb_array_length(r->'shipments') from jsonb_array_elements(sup_supplier_list()->'rows') r where r->>'po' = 'DERRY 2120' and r->>'sales_order' = '40001') = 2
  then 'PASS Elmira sees her shipment' else 'FAIL Elmira shipments' end;
select set_config('request.jwt.claim.sub', md5('mas')::uuid::text, false);
do $$ begin perform sup_ship_undo(pg_temp.last_ship()); raise notice 'FAIL Masonite undid Elmira''s shipment';
exception when others then raise notice 'PASS another supplier cannot undo it'; end $$;
reset role;
