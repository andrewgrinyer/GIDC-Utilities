-- TEST ONLY. Checks for sql/sold-jobs-to-portal.sql (sold-to-portal.sh).
\set ON_ERROR_STOP 1
-- a job signed in 2.99 (portalLines), one only measured, one sold before the start day, one not sold
insert into jobs(id, owner, owner_name, customer, data, access_estimate_id) values
 ('j-signed', md5('michael')::uuid, 'Michael Sparaco', 'Mary Smith', '{"customer":"Mary Smith","address":"12 Elm St","city":"Barrie","salesRep":"Michael Sparaco",
   "signed":{"at":1765300000000},"portalLines":{"opt":"A","lines":[
    {"opening":"1","location":"Master Clst 1","qty":2,"productType":"1.375 Hollow","doorType":"Bifold","doorStyle":"Kingston","width":47.5,"height":80,"reRail":"NO","reStile":"NO","paintColour":"Extra White","install":"YES","openW":"47.5","openH":"80.25","handleType":"Bifold Knob","hwColour":"Matte Black"},
    {"opening":"3","location":"Bed 1","qty":1,"productType":"1.375 Solid","doorType":"Single Swing","doorStyle":"Kingston","width":30.25,"height":80,"paintColour":"Extra White","install":"YES","swing":"LI","slabW":30,"slabH":80}]},
   "openings":[{"number":1},{"number":3}]}', 101),
 ('j-plain', md5('michael')::uuid, 'Michael Sparaco', 'Bob Jones', '{"customer":"Bob Jones","openings":[
    {"number":1,"location":"Foyer 1","qty":1,"openW":"36","openH":"80.5","swingDir":"RO","options":[
       {"include":false,"v":{"doorType":"Bifold"}},{"include":true,"v":{"doorType":"Single Swing","doorStyle":"Lopez","productType":"1.375 Solid","paintColour":"Pure White"}}]},
    {"number":2,"location":"Pantry","qty":1,"openW":"","width":"24","height":"80","options":[{"include":true,"v":{"doorType":"Single Swing","doorStyle":"Lopez"}}]}]}', 102),
 ('j-old', md5('michael')::uuid, 'Michael Sparaco', 'Old Sale', '{"customer":"Old Sale","openings":[{"number":1,"qty":1,"options":[{"include":true,"v":{"doorType":"Bypass"}}]}]}', 103),
 ('j-open', md5('michael')::uuid, 'Michael Sparaco', 'Not Yet', '{"customer":"Not Yet","openings":[{"number":1,"qty":1,"options":[{"include":true,"v":{"doorType":"Bypass"}}]}]}', 104);
-- the sync writes the Access list: this fires the trigger
insert into access_customers(estimate_id, order_id, order_no, last_name, sold_on) values
 (101, 9001, '8999', 'Smith', current_date), (102, 9002, '9000', 'Jones', current_date),
 (103, 9003, '9001', 'Sale', current_date - 30), (104, null, null, 'Yet', null);

select case when count(*) = 2 then 'PASS two sold jobs made orders' else 'FAIL orders made: ' || count(*) end from measurement_portal_orders;
select case when (select o.dealer_id from dealer_orders o join measurement_portal_orders m on m.order_id = o.id where m.job_id = 'j-signed') = gidc_house_dealer()
  then 'PASS order is Grinyer''s' else 'FAIL dealer' end;
select case when o.status = 'draft' and o.order_ref = 'Mary Smith' and o.customer_name = 'GRINYER' and o.customer_city = 'Barrie'
            and o.access_order_id = 9001 and o.door_count = 3 and o.paint_colour = 'Extra White'
  then 'PASS signed order header' else 'FAIL header ' || row(o.status, o.order_ref, o.customer_name, o.access_order_id, o.door_count)::text end
  from dealer_orders o join measurement_portal_orders m on m.order_id = o.id where m.job_id = 'j-signed';
select case when string_agg(r ->> 'opening', ',' order by n) = '1,3' and (o.form ->> 'lastDoorNo') = '3'
            and (o.form -> 'rows' -> 1 -> 'sold' ->> 'swing') = 'LI' and (o.form -> 'rows' -> 0 ->> 'width') = '47.5'
            and (o.form -> 'fromJob' ->> 'lines_from') = 'signed'
  then 'PASS signed lines keep their door numbers (1, 3) and sold details' else 'FAIL signed rows ' || o.form::text end
  from dealer_orders o join measurement_portal_orders m on m.order_id = o.id, jsonb_array_elements(o.form -> 'rows') with ordinality t(r, n)
 where m.job_id = 'j-signed' group by o.form;
select case when string_agg((r ->> 'opening') || ':' || (r ->> 'doorType') || ':' || (r ->> 'width'), ',' order by n) = '1:Single Swing:36,2:Single Swing:24'
            and (o.form -> 'fromJob' ->> 'lines_from') = 'openings'
  then 'PASS unsigned job uses the ticked door type and the measured opening' else 'FAIL plain rows ' || string_agg(r::text, ' | ') end
  from dealer_orders o join measurement_portal_orders m on m.order_id = o.id, jsonb_array_elements(o.form -> 'rows') with ordinality t(r, n)
 where m.job_id = 'j-plain' group by o.form;
-- the sync runs again: nothing new
delete from access_customers where estimate_id > 0;
insert into access_customers(estimate_id, order_id, order_no, last_name, sold_on) values
 (101, 9001, '8999', 'Smith', current_date), (102, 9002, '9000', 'Jones', current_date), (103, 9003, '9001', 'Sale', current_date - 30);
select case when count(*) = 2 then 'PASS second sync makes no more orders' else 'FAIL ' || count(*) end from dealer_orders where order_ref in ('Mary Smith','Bob Jones');
-- an order deleted in the portal is not made again by the sync
delete from dealer_orders where order_ref = 'Bob Jones';
insert into access_customers(estimate_id, last_name, sold_on) values (105, 'X', null);
select case when count(*) = 0 then 'PASS deleted order not remade by the sync' else 'FAIL remade' end from dealer_orders where order_ref = 'Bob Jones';
-- the button: a rep may not, an admin may (and the older sale goes too)
set role authenticated;
select set_config('request.jwt.claim.sub', (select id::text from profiles where name = 'Nick Matsias'), false);
do $$ begin perform gidc_send_job_to_portal('j-old'); raise exception 'FAIL rep sent a job'; exception when others then
  if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS a rep cannot send: %', sqlerrm; end $$;
select set_config('request.jwt.claim.sub', (select id::text from profiles where role = 'admin' limit 1), false);
select case when (gidc_send_job_to_portal('j-old') ->> 'made') = 'true' then 'PASS admin sends an older sold job' else 'FAIL button' end;
select case when (gidc_send_job_to_portal('j-old') ->> 'already') = 'true' then 'PASS pressing again says it is there' else 'FAIL twice' end;
select case when (gidc_send_job_to_portal('j-plain') ->> 'made') = 'true' then 'PASS admin can remake a deleted one' else 'FAIL remake' end;
reset role;
select case when count(*) = 0 then 'PASS the unsold job never went' else 'FAIL unsold sent' end from measurement_portal_orders where job_id = 'j-open';
