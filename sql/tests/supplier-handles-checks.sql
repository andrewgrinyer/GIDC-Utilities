-- Checks for the handle orders and the several supplier base in
-- sql/supplier-orders.sql (22 Dec 2026). Run by supplier-orders.sh after
-- supplier-orders-checks.sql, on a local stand in. Read the PASS / FAIL lines.
\pset footer off
\pset tuples_only on
insert into auth.users(id, email) values (md5('cedar')::uuid, 'orders@cedar.ca') on conflict do nothing;
update profiles set name = 'Cedar Orders', role = null, supplier_name = 'Cedar  Shoppe' where id = md5('cedar')::uuid;

\echo -- the server loads four handle orders (Hardware Ordered Yes, one No)
set role service_role;
select sup_access_load('[
 {"order_no":"5294","order_id":5294,"po":"TENNANT 13","order_status":"Order Sent","sent":true,"hw":"Yes","sales_date":"2026-12-11","doors":2,
  "lines":[{"opening":"3","type":"Privacy","handle":"Andover","finish":"Matte Black","qty":1},{"opening":"1","type":"Passage","handle":"Andover","finish":"Matte Black","qty":1}]},
 {"order_no":"5260","order_id":5260,"po":"JOOSUB 3366","order_status":"Order Sent","sent":true,"hw":"Yes","doors":2,"lines":[{"opening":"11","type":"Dummy","handle":"Latitude","finish":"Matte Black","qty":2}]},
 {"order_no":"5247","order_id":5247,"po":"MORETTA 1905","order_status":"To Be Ordered","sent":false,"hw":"","doors":1,"lines":[{"opening":"2","type":"Passage","handle":"Latitude","finish":"Aged Bronze","qty":1}]},
 {"order_no":"5288","order_id":5288,"po":"CDC BIGUS 1850","order_status":"Order Sent","sent":true,"hw":"Yes","cut":"2027-01-18","pack":"2027-01-20","doors":1,"lines":[{"opening":"1","type":"Passage","handle":"Latitude","finish":"Satin Nickel","qty":1}]}]'::jsonb, 'handles')->>'loaded' as loaded;
reset role;
select case when (select count(*) from sup_access where kind = 'handles') = 4 and (select count(*) from sup_access where kind = 'doors') >= 2
  then 'PASS the handle rows build from Ordered Items, door rows untouched' else 'FAIL handle rows ' || (select count(*) from sup_access where kind = 'handles') end;
select case when (select hw from sup_access where kind = 'handles' and order_no = '5294') = 'Yes' and (select sent from sup_access where kind = 'handles' and order_no = '5247') = false
  then 'PASS Hardware Ordered kept, No is not sent' else 'FAIL hw' end;
select case when (select count(*) from sup_access where kind = 'handles' and vendor is not null) = 0 then 'PASS no handle order has a vendor until chosen' else 'FAIL vendor set' end;

set role authenticated;
\echo -- nobody sees a handle order before it is chosen
select set_config('request.jwt.claim.sub', md5('cedar')::uuid::text, false);
select case when my_supplier() = 'Cedar Shoppe' and my_supplier_kinds() = '{handles}' then 'PASS Cedar Shoppe login works for handles only' else 'FAIL cedar ' || coalesce(my_supplier(), 'null') end;
select case when jsonb_array_length(sup_supplier_list('handles')->'rows') = 0 then 'PASS Cedar Shoppe sees no handle order before it is chosen' else 'FAIL cedar early' end;
select case when jsonb_array_length(sup_supplier_list()->'rows') = 0 and jsonb_array_length(sup_supplier_list('doors')->'rows') = 0
  then 'PASS Cedar Shoppe never sees Elmira''s door orders' else 'FAIL cedar sees doors ' || (sup_supplier_list()->'rows')::text end;
do $$ begin perform sup_enter_date('CDC BIGUS 1850', '1', current_date + 5); raise notice 'FAIL Cedar dated an Elmira door order';
exception when others then raise notice 'PASS Cedar Shoppe cannot touch a door order: %', sqlerrm; end $$;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select case when jsonb_array_length(sup_supplier_list('handles')->'rows') = 0 and my_supplier_kinds() = '{doors,handles}'
  then 'PASS Elmira sees no handle order before it is chosen, has both tabs' else 'FAIL elmira early' end;

\echo -- only an admin chooses
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
do $$ begin perform sup_choose_vendor('handles', '[{"order_no":"5294","vendor":"Cedar Shoppe"}]'); raise notice 'FAIL shop chose';
exception when others then raise notice 'PASS staff who are not admins cannot choose: %', sqlerrm; end $$;
select case when jsonb_array_length(sup_staff_list('handles')->'access') = 4 and jsonb_array_length(sup_staff_list()->'access') >= 2
             and not (sup_staff_list()->'access')::text ~ '"kind": "handles"'
  then 'PASS staff list per kind (doors page unchanged)' else 'FAIL staff kinds' end;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
do $$ begin perform sup_choose_vendor('handles', '[{"order_no":"5294","vendor":"JRD"}]'); raise notice 'FAIL JRD chosen';
exception when others then raise notice 'PASS only a vendor set up for handles can be chosen: %', sqlerrm; end $$;
select sup_choose_vendor('handles', '[{"order_no":"5294","vendor":"Cedar Shoppe"},{"order_no":"5260","vendor":"Elmira"},{"order_no":"5288","vendor":"Elmira"},{"order_no":"5247","vendor":"Cedar Shoppe"}]')->>'chosen' as chosen;
select case when jsonb_array_length(sup_staff_list('handles')->'choices') = 4 then 'PASS choices saved with who' else 'FAIL choices' end;

\echo -- each vendor sees only its own
select set_config('request.jwt.claim.sub', md5('cedar')::uuid::text, false);
select case when (sup_supplier_list('handles')->'rows') @> '[{"po":"TENNANT 13"}]' and not (sup_supplier_list('handles')->'rows') @> '[{"po":"JOOSUB 3366"}]'
             and not (sup_supplier_list('handles')->'rows') @> '[{"po":"MORETTA 1905"}]'
  then 'PASS Cedar sees Tennant, not Elmira''s Joosub nor unsent Moretta' else 'FAIL cedar rows ' || (sup_supplier_list('handles')->'rows')::text end;
select case when sup_supplier_list('handles')::text !~* '"cut"|"pack"|order_no|"5294"|install|price|Tennant, John|"status": "ordered"'
  then 'PASS no schedule, order number, customer name or line status in what Cedar gets' else 'FAIL cedar leak ' || sup_supplier_list('handles')::text end;
select sup_enter_date('TENNANT 13', 'CS-100', current_date + 7, null, null, null, 'handles') is not null as cedar_date;
do $$ begin perform sup_enter_date('JOOSUB 3366', 'CS-101', current_date + 7, null, null, null, 'handles'); raise notice 'FAIL Cedar dated Elmira''s handles';
exception when others then raise notice 'PASS Cedar cannot touch Elmira''s handle order: %', sqlerrm; end $$;
select sup_ship('TENNANT 13', 'CS-100', null, null, 'handles')->>'doors' as cedar_shipped_handles;
insert into storage.objects (bucket_id, name) values ('supplier-confirmations', 'cedar shoppe/a.pdf');
select sup_add_confirmation('TENNANT 13', 'CS-100', 'cedar shoppe/a.pdf', 'a.pdf', '{}'::jsonb, '{}'::jsonb, 'handles') is not null as cedar_conf;
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select case when (sup_supplier_list('handles')->'rows') @> '[{"po":"JOOSUB 3366"}]' and (sup_supplier_list('handles')->'rows') @> '[{"po":"CDC BIGUS 1850"}]'
             and not (sup_supplier_list('handles')->'rows') @> '[{"po":"TENNANT 13"}]'
  then 'PASS Elmira handles tab: her own two, not Cedar''s' else 'FAIL elmira handles' end;
select case when (select r->>'sales_order' from jsonb_array_elements(sup_supplier_list()->'rows') r where r->>'po' = 'CDC BIGUS 1850' limit 1) = '35796'
             and not exists (select 1 from jsonb_array_elements(sup_supplier_list('handles')->'rows') r where r->>'sales_order' = '35796')
  then 'PASS same P.O. at Elmira: door sales order and handle order kept apart' else 'FAIL kinds mixed' end;
select sup_enter_date('CDC BIGUS 1850', 'H-1', current_date + 4, null, null, null, 'handles') is not null as elm_handle_date;
reset role;
select case when (select count(*) from sup_orders where vendor = 'Elmira' and po = 'CDC BIGUS 1850' and kind = 'doors') >= 1
             and (select count(*) from sup_orders where vendor = 'Elmira' and po = 'CDC BIGUS 1850' and kind = 'handles') = 1
  then 'PASS a handle date makes a handle order row, door row untouched' else 'FAIL rows' end;
set role authenticated;

\echo -- admin: handle dates never go into Access
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
do $$ begin perform sup_decide((select d.id from sup_dates d join sup_orders o on o.id = d.sup_order where o.kind = 'handles' and d.status = 'pending' order by d.id limit 1), true, null, '{"cut":"2027-01-29"}'::jsonb);
  raise notice 'FAIL a handle date moved an Access date';
exception when others then raise notice 'PASS a handle date never moves an Access date: %', sqlerrm; end $$;
select sup_decide((select d.id from sup_dates d join sup_orders o on o.id = d.sup_order where o.kind = 'handles' and d.status = 'pending' order by d.id limit 1), true, null, null)->>'ok' as handle_approved;
select case when jsonb_array_length(sup_staff_list('handles')->'dates') = 2 and jsonb_array_length(sup_staff_list('handles')->'shipments') = 1
             and not exists (select 1 from jsonb_array_elements(sup_staff_list()->'dates') d where d->>'note' is not distinct from null and (d->>'sup_order')::bigint in (select id from sup_orders where kind = 'handles'))
  then 'PASS handle dates and shipments show on the handles list only' else 'FAIL staff handle dates' end;
\echo -- a door reload leaves handles alone, a handle reload keeps the choices
set role service_role;
select sup_access_load('[{"order_no":"5288","order_id":5288,"po":"CDC BIGUS 1850","order_status":"Order Sent","sent":true,"doors":18,"lines":[]}]'::jsonb)->>'loaded' as doors_reloaded;
select sup_access_load('[{"order_no":"5260","order_id":5260,"po":"JOOSUB 3366","sent":true,"hw":"Yes","doors":2,"lines":[]}]'::jsonb, 'handles')->>'loaded' as handles_reloaded;
reset role;
select case when (select vendor from sup_access where kind = 'handles' and order_no = '5260') = 'Elmira' and (select count(*) from sup_access where kind = 'doors') = 1
  then 'PASS each kind reloads on its own and the vendor choice stays' else 'FAIL reload' end;
set role service_role;
select sup_access_load('[
 {"order_no":"5294","order_id":5294,"po":"TENNANT 13","sent":true,"hw":"Yes","doors":2,"lines":[]},
 {"order_no":"5260","order_id":5260,"po":"JOOSUB 3366","sent":true,"hw":"Yes","doors":2,"lines":[]},
 {"order_no":"5288","order_id":5288,"po":"CDC BIGUS 1850","sent":true,"hw":"Yes","doors":1,"lines":[]}]'::jsonb, 'handles')->>'loaded' as handles_back;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
\echo -- switching an order away hides it from the old vendor
select sup_choose_vendor('handles', '[{"order_no":"5294","vendor":""}]')->>'chosen' as unchosen;
select set_config('request.jwt.claim.sub', md5('cedar')::uuid::text, false);
select case when not (sup_supplier_list('handles')->'rows') @> '[{"po":"TENNANT 13"}]' then 'PASS an unchosen order disappears for Cedar' else 'FAIL still seen' end;
reset role;
