-- Checks for sql/supplier-gdl.sql (Concept SGA, GDL), run by supplier-gdl.sh
-- after supplier-orders.sh on the local stand in. Read the PASS / FAIL lines.
\pset footer off
\pset tuples_only on
insert into auth.users(id, email) values (md5('sga')::uuid, 'orders@conceptsga.ca') on conflict do nothing;
update profiles set name = 'SGA Orders', role = null, supplier_name = 'concept  sga' where id = md5('sga')::uuid;

\echo -- server loads GDL orders: Steffan sent (mixed), Guma sent, Nigro not sent, MacDonald received
set role service_role;
select sup_access_load('[
 {"vendor":"Concept SGA","order_no":"5176","order_id":5176,"po":"STEFFAN 410","order_status":"Order Sent","sent":true,"received":false,"arrival":"2026-12-15","paint":"2027-01-07","doors":4,"sga_order":"610277","ordered_on":"2026-11-26",
  "lines":[{"opening":"1","type":"ByPass","style":"Glissade Square 9","w":60,"h":80,"qty":2,"pt":3},{"opening":"6","type":"ByPass","style":"Glissade Square 9","w":48,"h":80,"qty":2,"pt":3}]},
 {"vendor":"Concept SGA","order_no":"5196","order_id":5196,"po":"GUMA 36","order_status":"Order Sent","sent":true,"received":false,"arrival":"2027-01-13","doors":2,"sga_order":"610803","ordered_on":"2026-12-10",
  "lines":[{"opening":"1","type":"ByPass","style":"Glissade Square 9","w":60,"h":80,"qty":2,"pt":3}]},
 {"vendor":"Concept SGA","order_no":"5233","order_id":5233,"po":"NIGRO 4","order_status":"To Be Ordered","sent":false,"received":false,"doors":2,"lines":[{"opening":"1","type":"ByPass","style":"Economy","w":60,"h":80,"qty":2,"pt":3}]},
 {"vendor":"Concept SGA","order_no":"5152","order_id":5152,"po":"MACDONALD 364","order_status":"In Production","sent":true,"received":true,"arrival":"2026-11-24","doors":4,"sga_order":"609846","lines":[]}]'::jsonb, 'gdl');
select sup_gdl_link('[
 {"po":"STEFFAN 410","sent":true,"received":false,"arrival":"2026-12-15","sga_order":"610277","ordered_on":"2026-11-26"},
 {"po":"GUMA 36","sent":true,"received":false,"arrival":"2027-01-13","sga_order":"610803","ordered_on":"2026-12-10"},
 {"po":"NIGRO 4","sent":false,"received":false},
 {"po":"MACDONALD 364","sent":true,"received":true,"arrival":"2026-11-24","sga_order":"609846"}]'::jsonb);
-- twice: nothing doubles
select sup_gdl_link('[{"po":"STEFFAN 410","sent":true,"received":false,"arrival":"2026-12-20","sga_order":"610277","ordered_on":"2026-11-26"}]'::jsonb);
reset role;
select case when (select count(*) from sup_access where kind = 'gdl') = 4 and (select count(*) from sup_access where kind = 'doors') > 0
  then 'PASS GDL load keeps the door list' else 'FAIL gdl load ' || (select count(*) from sup_access where kind = 'gdl') end;
select case when (select count(*) from sup_orders where vendor = 'Concept SGA' and kind = 'gdl') = 2
             and (select sales_order from sup_orders where vendor = 'Concept SGA' and po = 'STEFFAN 410') = '610277'
             and (select date_ordered from sup_orders where vendor = 'Concept SGA' and po = 'STEFFAN 410') = '2026-11-26'
  then 'PASS sent, open GDL orders get a Concept SGA row with the SGA order number and date ordered' else 'FAIL sga rows' end;
select case when (select count(*) from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'STEFFAN 410' and o.kind = 'gdl') = 1
             and (select value from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'STEFFAN 410' and o.kind = 'gdl') = '2026-12-15'
             and (select status from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'STEFFAN 410' and o.kind = 'gdl') = 'approved'
  then 'PASS the first Access Delivery Date is saved once, approved; a later load adds nothing' else 'FAIL first date' end;

set role authenticated;
\echo -- Concept SGA sees its GDL orders only
select set_config('request.jwt.claim.sub', md5('sga')::uuid::text, false);
select case when my_supplier() = 'Concept SGA' then 'PASS Concept SGA login' else 'FAIL my_supplier ' || coalesce(my_supplier(), 'null') end;
select case when (sup_supplier_list('gdl')->'rows') @> '[{"po":"STEFFAN 410","sales_order":"610277"}]'
             and (sup_supplier_list('gdl')->'rows') @> '[{"po":"GUMA 36"}]'
             and not (sup_supplier_list('gdl')->'rows') @> '[{"po":"NIGRO 4"}]'
             and not (sup_supplier_list('gdl')->'rows') @> '[{"po":"MACDONALD 364"}]'
  then 'PASS SGA sees sent open GDL orders, not unsent or received' else 'FAIL sga rows ' || (sup_supplier_list('gdl')->'rows')::text end;
select case when jsonb_array_length(sup_supplier_list('doors')->'rows') = 0 then 'PASS SGA sees no Elmira door orders' else 'FAIL SGA sees doors' end;
do $$ begin perform sup_enter_date('CDC BIGUS 1850', null, current_date + 10, null, null, null, 'doors'); raise notice 'FAIL SGA entered a date on an Elmira order';
exception when others then raise notice 'PASS SGA refused on an Elmira order: %', sqlerrm; end $$;
select case when (sup_enter_date('STEFFAN 410', '610277', current_date + 10, null, 'Glass late', null, 'gdl')->>'ok')::boolean then 'PASS SGA enters a new date on its order' else 'FAIL enter' end;
reset role;
select case when (select status from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'STEFFAN 410' and o.kind = 'gdl' order by d.id desc limit 1) = 'pending'
  then 'PASS the new SGA date waits for an admin' else 'FAIL new date not pending' end;

set role authenticated;
\echo -- Elmira never sees GDL
select set_config('request.jwt.claim.sub', md5('elm')::uuid::text, false);
select case when not (sup_supplier_list('doors')->'rows') @> '[{"po":"STEFFAN 410"}]' then 'PASS Elmira does not see Concept SGA orders' else 'FAIL Elmira sees GDL' end;
do $$ begin perform sup_supplier_list('gdl'); if jsonb_array_length(sup_supplier_list('gdl')->'rows') = 0 then raise notice 'PASS Elmira gets no GDL rows'; else raise notice 'FAIL Elmira GDL rows'; end if;
exception when others then raise notice 'PASS Elmira refused the GDL list: %', sqlerrm; end $$;
\echo -- staff list for gdl
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select case when jsonb_array_length(sup_staff_list('gdl')->'access') = 4 then 'PASS staff list for GDL has the four GDL orders' else 'FAIL staff gdl ' || (sup_staff_list('gdl')->'access')::text end;
reset role;

\echo -- typed Need By (GDL only order, no install)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('sga')::uuid::text, false);
do $$ begin perform sup_set_need_by('5196', current_date + 20); raise notice 'FAIL a supplier set a Need By';
exception when others then raise notice 'PASS a supplier cannot set a Need By: %', sqlerrm; end $$;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select sup_set_need_by('5196', current_date + 20);
select case when (sup_gdl_extra()->'need_by'->'5196'->>'date')::date = current_date + 20
  then 'PASS staff type a Need By and the page reads it' else 'FAIL need by' end;
select sup_set_need_by('5196', null);
select case when sup_gdl_extra()->'need_by' = '{}'::jsonb then 'PASS staff clear it' else 'FAIL clear' end;

\echo -- admin approves the SGA date: only the GDL Delivery Date goes to Access
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
do $$ declare did bigint; begin
  select d.id into did from sup_dates d join sup_orders o on o.id = d.sup_order where o.po = 'STEFFAN 410' and o.kind = 'gdl' and d.status = 'pending';
  begin perform sup_decide(did, true, null, jsonb_build_object('arrival', (current_date + 10)::text, 'cut', (current_date + 12)::text));
        raise notice 'FAIL a GDL cut date was queued';
  exception when others then raise notice 'PASS a GDL approval refuses to move the cut: %', sqlerrm; end;
  perform sup_decide(did, true, null, jsonb_build_object('arrival', (current_date + 10)::text));
end $$;
reset role;
select case when (select kind from sup_moves order by id desc limit 1) = 'gdl' and (select order_no from sup_moves order by id desc limit 1) = '5176'
             and (select dates from sup_moves order by id desc limit 1) = jsonb_build_object('arrival', (current_date + 10)::text)
  then 'PASS the move is queued as GDL, Delivery Date only, for Access order 5176' else 'FAIL gdl move' end;
set role service_role;
select case when (sup_moves_queued()->-1->>'kind') = 'gdl' then 'PASS the server sees the move kind' else 'FAIL queued kind' end;
select sup_move_done((select max(id) from sup_moves), true, '{"arrival":"2026-12-15"}'::jsonb, null);
reset role;
select case when (select arrival from sup_access where kind = 'gdl' and order_no = '5176') = current_date + 10
             and (select arrival from sup_access where kind = 'doors' and order_no = '5176') is distinct from current_date + 10
  then 'PASS written: the GDL row shows the new date, a door row of the same order number is untouched' else 'FAIL move done' end;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select sup_enter_date('GUMA 36', '610803', current_date + 25, null, null, null, 'gdl');
select case when sup_gdl_waiting_count() = 1 then 'PASS the GDL tile counts GDL dates waiting' else 'FAIL gdl count ' || sup_gdl_waiting_count() end;
reset role;
