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

-- ---- final-measure.sql: admins and Measure Tech logins only ----
insert into auth.users(id, email) values (md5('tech')::uuid, 'tech@x.ca');
select o.id as oid, o.form -> 'rows' -> 1 ->> 'id' as rid from dealer_orders o join measurement_portal_orders m on m.order_id = o.id where m.job_id = 'j-signed' \gset
update profiles set name = 'Kevin Tech', role = null, measure_tech = true where id = md5('tech')::uuid;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('tech')::text::uuid::text, false);
select case when jsonb_array_length(gidc_fm_orders()) = 3 then 'PASS the tech lists the three measurement orders' else 'FAIL tech list ' || gidc_fm_orders()::text end;
select case when (select count(*) from dealer_orders) > 0 and (select count(*) from dealer_orders o join dealers d on d.id = o.dealer_id where lower(d.slug) <> 'grinyer') = 0 then 'PASS the tech reads Grinyer orders in the portal, no other dealer''s' else 'FAIL tech reads dealer_orders' end;
select case when (select count(*) from jobs where id = 'j-signed') = 1 and (select count(*) from jobs where id = 'j-open') = 0
  then 'PASS the tech reads only the jobs behind those orders' else 'FAIL tech job read' end;
do $$ declare n int; begin update jobs set customer = 'changed' where id = 'j-signed'; get diagnostics n = row_count;
  if n > 0 then raise exception 'FAIL the tech changed a measurement job'; end if; raise notice 'PASS the tech cannot change a measurement job';
exception when insufficient_privilege then raise notice 'PASS the tech cannot change a measurement job'; end $$;
select gidc_fm_save(:'oid'::uuid,
  jsonb_build_object(:'rid',
    jsonb_build_object('final', jsonb_build_object('openW', '30.375', 'swing', 'RI'), 'set', jsonb_build_object('width', 30.375, 'hQty', '3', 'opening', '99', 'doorType', 'Barn'))),
  '{"confirmedBy":"Kevin Tech"}'::jsonb) is not null as saved;
reset role;
select case when r ->> 'opening' = '3' and r ->> 'doorType' = 'Single Swing' and (r ->> 'width') = '30.375' and r ->> 'hQty' = '3'
            and r -> 'final' ->> 'swing' = 'RI' and (r -> 'sold' ->> 'swing') = 'LI' and o.form -> 'finalMeasure' ->> 'confirmedBy' = 'Kevin Tech'
  then 'PASS save sets width and hinges, keeps door number, type and the sold record' else 'FAIL save ' || r::text end
  from dealer_orders o join measurement_portal_orders m on m.order_id = o.id, jsonb_array_elements(o.form -> 'rows') r
 where m.job_id = 'j-signed' and r ->> 'opening' = '3';
select case when (select data -> 'portalLines' -> 'lines' -> 1 ->> 'width' from jobs where id = 'j-signed') = '30.25'
  then 'PASS the measurement job still has its original 30.25' else 'FAIL job changed' end;
set role authenticated;
select set_config('request.jwt.claim.sub', (select id::text from profiles where name = 'Nick Matsias'), false);
do $$ begin perform gidc_fm_orders(); raise exception 'FAIL a sales login used final measure'; exception when others then
  if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS a sales login is refused: %', sqlerrm; end $$;
reset role;
-- Andrew 10 Dec: Measure Tech is a tick on top of any role (some sell AND measure)
create policy profiles_self_test on profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
set role authenticated;
select set_config('request.jwt.claim.sub', (select id::text from profiles where name = 'Nick Matsias'), false);
do $$ begin update profiles set measure_tech = true where id = auth.uid(); raise exception 'FAIL a rep ticked himself'; exception when others then
  if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS a rep cannot tick Measure Tech on himself: %', sqlerrm; end $$;
select set_config('request.jwt.claim.sub', (select id::text from profiles where role = 'admin' limit 1), false);
update profiles set measure_tech = true where name = 'Nick Matsias';
select case when (select measure_tech from portal_users where name = 'Nick Matsias') then 'PASS an admin ticks Measure Tech and People sees it' else 'FAIL tick' end;
select set_config('request.jwt.claim.sub', (select id::text from profiles where name = 'Nick Matsias'), false);
select case when (select role from profiles where name = 'Nick Matsias') = 'sales' and jsonb_array_length(gidc_fm_orders()) = 3
  then 'PASS Sales plus the tick opens Final Measure and stays Sales' else 'FAIL sales tech' end;
do $$ declare n int; begin update jobs set customer = customer where id = 'j-open'; get diagnostics n = row_count;
  if n = 0 then raise exception 'FAIL the tick took a rep''s measurement app saves away'; end if;
  raise notice 'PASS a rep with the tick still saves his measurement jobs'; end $$;
reset role;
drop policy profiles_self_test on profiles;
-- Andrew 10 Dec: in the portal a Measure Tech sees Grinyer's side only, an admin everything
insert into dealers(slug, name) select 'sfd', 'South Florida' where not exists (select 1 from dealers where slug = 'sfd');
insert into orders(dealer_id) select id from dealers where lower(slug) in ('sfd', 'grinyer');
set role authenticated;
select set_config('request.jwt.claim.sub', md5('tech')::text::uuid::text, false);
select case when my_dealer() = (select id from dealers where lower(slug) = 'grinyer') then 'PASS a Measure Tech is on Grinyer''s side of the portal' else 'FAIL tech dealer ' || coalesce(my_dealer()::text, 'none') end;
select case when (select count(*) from orders) = (select count(*) from orders o join dealers d on d.id = o.dealer_id where lower(d.slug) = 'grinyer')
  and (select count(*) from orders) >= 1 then 'PASS a Measure Tech reads only Grinyer orders' else 'FAIL tech reads other dealers' end;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select case when my_dealer() is null and public.is_admin() then 'PASS an administrator still sees every dealer' else 'FAIL admin' end;
reset role;

-- ---- 6a: a door style picked after the order was made fills only the blank ----
reset role;
update dealer_orders set form = jsonb_set(form, '{rows,0,doorStyle}', '""')
 where id = (select order_id from measurement_portal_orders where job_id = 'j-signed');
update dealer_orders set form = jsonb_set(form, '{rows,1,doorStyle}', '"Lopez"')
 where id = (select order_id from measurement_portal_orders where job_id = 'j-signed');
select case when gidc_fill_portal_styles((select order_id from measurement_portal_orders where job_id = 'j-signed')) = 1
  then 'PASS one blank style filled' else 'FAIL fill count' end;
select case when string_agg((r ->> 'opening') || ':' || (r ->> 'doorStyle'), ',' order by n) = '1:Kingston,3:Lopez'
  then 'PASS blank filled from the job, a typed style kept, numbers kept' else 'FAIL ' || string_agg(r::text, ' | ') end
  from dealer_orders o join measurement_portal_orders m on m.order_id = o.id, jsonb_array_elements(o.form -> 'rows') with ordinality t(r, n)
 where m.job_id = 'j-signed';
select case when gidc_fill_portal_styles((select order_id from measurement_portal_orders where job_id = 'j-signed')) = 0
  then 'PASS second fill changes nothing' else 'FAIL refill' end;
-- an unsigned job whose style was picked after the order was made
update jobs set data = jsonb_set(data, '{openings,1,options,0,v,doorStyle}', '"Benton"') where id = 'j-plain';
update dealer_orders set form = jsonb_set(form, '{rows,1,doorStyle}', '""')
 where id = (select order_id from measurement_portal_orders where job_id = 'j-plain');
select case when (gidc_sold_jobs_to_portal() ->> 'styles_filled')::int >= 1 then 'PASS the hourly run reports a style filled' else 'FAIL hourly count' end;
select case when (select o.form -> 'rows' -> 1 ->> 'doorStyle' from dealer_orders o join measurement_portal_orders m on m.order_id = o.id where m.job_id = 'j-plain') = 'Benton'
  then 'PASS the hourly run fills a style picked later' else 'FAIL hourly fill' end;

-- ---- final-measure.sql 1.11: Custom Colour at the sign off sets the order's custom colour ----
select set_config('request.jwt.claim.sub', (select id::text from profiles where role = 'admin' limit 1), false);
set role authenticated;
select gidc_fm_save((select order_id from measurement_portal_orders where job_id = 'j-signed'),
  jsonb_build_object((select o.form -> 'rows' -> 0 ->> 'id' from dealer_orders o join measurement_portal_orders m on m.order_id = o.id where m.job_id = 'j-signed'),
    '{"final":{"paintColour":"Custom"},"set":{"paintColour":"Custom"}}'::jsonb),
  '{"colourSignOff":{"name":"Mary Smith","custom":{"code":"SW 7005","name":"Pure White"}}}'::jsonb) is not null as saved;
reset role;
select case when o.form -> 'rows' -> 0 ->> 'paintColour' = 'Custom' and o.form -> 'custom' ->> 'code' = 'SW 7005' and o.form -> 'custom' ->> 'name' = 'Pure White'
  then 'PASS custom colour lands on the line and the order' else 'FAIL custom ' || coalesce(o.form -> 'custom', 'null')::text end
  from dealer_orders o join measurement_portal_orders m on m.order_id = o.id where m.job_id = 'j-signed';
