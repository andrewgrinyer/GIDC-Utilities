-- TEST ONLY. Run by installer.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('inst')::uuid,'i@x.ca'), (md5('shop')::uuid,'s@x.ca'), (md5('boss')::uuid,'b@x.ca'), (md5('dealer')::uuid,'d@x.ca') on conflict do nothing;
insert into profiles(id) select id from auth.users where id in (md5('inst')::uuid, md5('shop')::uuid, md5('boss')::uuid, md5('dealer')::uuid) on conflict do nothing;
update profiles set name='Mike Sample', role='installer' where id=md5('inst')::uuid;
update profiles set name='Shop Guy', role='manufacturing' where id=md5('shop')::uuid;
update profiles set name='Andrew', role='admin' where id=md5('boss')::uuid;
update profiles set name='Dealer', role='dealer' where id=md5('dealer')::uuid;
set role service_role;
select install_jobs_load(jsonb_build_array(
  jsonb_build_object('appt_id',1,'starts_at',current_date||'T08:30:00','minutes',150,'truck','GMC 2','kind','Install','order_id',5210,'order_no','25123','client','Thompson, J','address','14 Sample Cres','city','Waterloo','email','j@example.com','team','Mike, Dan'),
  jsonb_build_object('appt_id',2,'starts_at',current_date||'T11:45:00','minutes',180,'truck','GMC 2','kind','Install','order_id',5211,'client','Patel, R','team','Mike'),
  jsonb_build_object('appt_id',3,'starts_at',current_date||'T09:00:00','minutes',60,'truck','Ford','kind','Revisit','client','Chen, M','team','Sam')),
  current_date, current_date + 13);
select install_jobs_load(null, null, null) as heartbeat;
reset role;

\echo -- shop and dealer: refused (want 2 errors)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
select installer_day(current_date);
select set_config('request.jwt.claim.sub', md5('dealer')::uuid::text, false);
select install_office(current_date);
reset role;

\echo -- installer: truck suggested from the team (want GMC 2, 2 jobs)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select r->>'truck' as truck, jsonb_array_length(r->'jobs') as jobs, r->'jobs'->0->>'email' as email
  from installer_day(current_date) r;
\echo -- installer changes to Ford, then confirms the checklist
select truck, confirmed_at is null as not_confirmed from jsonb_populate_record(null::install_days, installer_set_day(current_date, 'Ford'));
select truck, confirmed_at is not null as confirmed from jsonb_populate_record(null::install_days, installer_set_day(current_date, 'Ford', '{"schedule1":{},"toolbox":{"crew":[{"name":"Mike Sample"}]}}', 84512, null, true));
select r->>'truck' as now_truck, jsonb_array_length(r->'jobs') as jobs from installer_day(current_date) r;
\echo -- back to GMC 2: a new truck needs a new check (want not confirmed)
select truck, confirmed_at is null as not_confirmed from jsonb_populate_record(null::install_days, installer_set_day(current_date, 'GMC 2'));
\echo -- a truck that is not one of the four (want error)
select installer_set_day(current_date, 'Bike');
\echo -- scan, undo, events
select (install_load_scan(1, '5210|hinge|3.5 sq|satin nickel', 2, '0123'))->>'qty' as scanned;
select jsonb_array_length((installer_day(current_date, 'GMC 2'))->'loads') as loads;
select install_load_undo(((installer_day(current_date, 'GMC 2'))->'loads'->0->>'id')::bigint);
select jsonb_array_length((installer_day(current_date, 'GMC 2'))->'loads') as loads_after_undo;
\echo -- late is only from the edge function (want error)
select install_event(1, 'late', '{}');
reset role;
insert into install_tracking(token, appt_id, truck, expires_at) values ('tok', 1, 'GMC 2', now() + interval '4 hours');
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select (install_event(1, 'arrived'))->>'kind' as arrived;
reset role;
select ended_at is not null as tracking_ended from install_tracking where token = 'tok';

\echo -- installer cannot read the tables straight (want 0 rows or error)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select count(*) from install_jobs;
reset role;

\echo -- office: admin sees all trucks
set role authenticated;
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false);
select jsonb_array_length(r->'jobs') as jobs, jsonb_array_length(r->'trucks') as trucks, jsonb_array_length(r->'events') as events from install_office(current_date) r;
select install_truck_unit('GMC 1', 'Unit 1001');
reset role;
select truck, titan_unit from install_trucks order by sort;

-- invited matching (Andrew 23 Dec: the truck follows who was invited); want t f f t t
-- then: two Mikes in People = first name alone no longer enough (want f), whole name still (want t), Mike twice in a list (want f)
select install_invited('Mike, Dan', 'Dan Sample') as dan,
       install_invited('Mike, Daniel', 'Dan Sample') as not_daniel,
       install_invited('Jordan', 'Dan Sample') as not_jordan,
       install_invited('Mike Sample; Sam Other', 'Mike Sample') as whole_name,
       install_invited('MIKE', 'mike') as any_case;

\echo -- TRUCK SWITCH (Andrew 23 Dec): the jobs never change, only the truck driven
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
\echo -- start of day on GMC 2 (want GMC 2, jobs 1,2)
select installer_set_day(current_date, 'GMC 2', '{"vehicle":{},"toolbox":{"crew":[{"name":"Mike Sample"}]}}', 84512, null, true) is not null as set;
select r->>'truck' as driving, (select string_agg(x->>'appt_id', ',' order by (x->>'appt_id')::int) from jsonb_array_elements(r->'jobs') x) as jobs, r->>'calendar' as calendar from installer_day(current_date) r;
\echo -- partway through: job 1 arrived above, now switch to Ford (want Ford, jobs 1,2, switched from GMC 2, Ford position, not confirmed)
select (installer_set_day(current_date, 'Ford'))->>'switched_from' as switched_from;
select r->>'truck' as driving, (select string_agg(x->>'appt_id', ',' order by (x->>'appt_id')::int) from jsonb_array_elements(r->'jobs') x) as jobs,
       r->'myday'->>'confirmed_at' is null as needs_new_check, jsonb_array_length(r->'events') as events_kept from installer_day(current_date) r;
\echo -- a scan after the switch is logged on the Ford (want Ford)
select (install_load_scan(2, 'test item', 1))->>'truck' as scan_truck;
\echo -- and back to GMC 2 (want GMC 2, jobs 1,2, switched from Ford)
select (installer_set_day(current_date, 'GMC 2'))->>'switched_from' as switched_from;
select r->>'truck' as driving, (select string_agg(x->>'appt_id', ',' order by (x->>'appt_id')::int) from jsonb_array_elements(r->'jobs') x) as jobs from installer_day(current_date) r;
\echo -- Sam is invited only to the Ford revisit; never sees the GMC 2 jobs (want 3)
reset role;
insert into auth.users(id,email) values (md5('sam')::uuid,'sam@x.ca') on conflict do nothing;
insert into profiles(id) values (md5('sam')::uuid) on conflict do nothing;
update profiles set name='Sam Other', role='installer' where id=md5('sam')::uuid;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('sam')::uuid::text, false);
select (installer_set_day(current_date, 'Muffin'))->>'truck' as sam_drives;
select r->>'truck' as driving, (select string_agg(x->>'appt_id', ',') from jsonb_array_elements(r->'jobs') x) as jobs from installer_day(current_date) r;
\echo -- office sees who switched
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false);
select x->>'installer' as who, x->>'truck' as driving, x->>'switched_from' as from_truck, x->'jobs' as jobs from jsonb_array_elements((install_office(current_date))->'days') x order by 1;
reset role;
reset role;
insert into auth.users(id,email) values (md5('mike2')::uuid,'m2@x.ca') on conflict do nothing;
insert into profiles(id) values (md5('mike2')::uuid) on conflict do nothing;
update profiles set name='Mike Other', role='installer' where id=md5('mike2')::uuid;
select install_invited('Mike, Dan', 'Mike Sample') as two_mikes_first_only,
       install_invited('Mike Sample, Dan', 'Mike Sample') as two_mikes_whole,
       install_invited('Mike, Mike', 'Zed Sample') as twice;
\echo -- Mike now invited to nothing by first name: no jobs, no fallback (want 0, by_invite false)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select jsonb_array_length(r->'jobs') as jobs, r->>'by_invite' as by_invite, r->>'day_jobs' as day_jobs from installer_day(current_date, 'GMC 2') r;
reset role;

\echo -- MANAGER VIEW (Andrew 23 Dec)
\echo -- installer cannot use the manager view or turn a mode on (want 2 errors)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('sam')::uuid::text, false);
select install_truck_view(current_date, 'GMC 2');
select install_mode_set('view');
\echo -- Sam saves progress (want t)
select install_progress_save(current_date, '{"3:arrive":true}'::jsonb);
reset role;
select (progress->>'3:arrive')::boolean as saved from install_days where day = current_date and installer = md5('sam')::uuid;
set role authenticated;
\echo -- admin views Ford: team Sam (driving Muffin, scheduled Ford), his job 3 and progress
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false);
select x->>'name' as name, x->>'scheduled' as scheduled, x->>'driving' as driving,
       (select string_agg(j->>'appt_id', ',') from jsonb_array_elements(x->'app'->'jobs') j) as jobs, x->'app'->'progress' as progress
  from jsonb_array_elements((install_truck_view(current_date, 'Ford'))->'team') x;
\echo -- admin views Muffin: Sam shows (driving it)
select x->>'name' as name from jsonb_array_elements((install_truck_view(current_date, 'Muffin'))->'team') x;
\echo -- admin turns View on: every write refused (want 4 errors), mode shows in installer_day
select install_mode_set('view');
select installer_set_day(current_date, 'GMC 1');
select install_event(1, 'note', '{}'::jsonb);
select install_load_scan(1, 'x', 1, null);
select install_progress_save(current_date, '{}'::jsonb);
select r->>'mode' as mode from installer_day(current_date) r;
\echo -- off again: write works (want GMC 1)
select install_mode_set(null);
select (installer_set_day(current_date, 'GMC 1'))->>'truck' as truck;
reset role;
\echo -- not callable from outside: installer_day_for (want error)
set role authenticated;
select installer_day_for(current_date, null, md5('sam')::uuid);
reset role;

\echo -- no skipping on a real day: skipped, no odometer, no vehicle check (want 4 errors: skipped, no odometer, no vehicle check, no meeting this week)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('sam')::uuid::text, false);
select installer_set_day(current_date, 'GMC 1', '{"skipped":true,"vehicle":{},"toolbox":{}}', 1, null, true);
select installer_set_day(current_date, 'GMC 1', '{"vehicle":{},"toolbox":{}}', null, null, true);
select installer_set_day(current_date, 'GMC 1', '{"toolbox":{}}', 1, null, true);
select installer_set_day(current_date, 'GMC 1', '{"vehicle":{},"toolbox":{"crew":[]}}', 1, null, true);
reset role;
\echo -- Titan odometer reaches the app (want 132818)
update install_trucks set odometer_km = 132817.87, odometer_at = now() where truck = 'Ford';
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select round((r->'position'->>'odometer_km')::numeric) as odo from installer_day(current_date, 'Ford') r;
reset role;

\echo -- weekly meeting: held on an earlier day this week, so today locks without names (want t t)
update install_days set day = current_date - 1, confirmed_at = now(), checklist = '{"toolbox":{"crew":[{"name":"Sam Other"}]}}' where installer = md5('sam')::uuid;
select install_toolbox_week(current_date, md5('sam')::uuid) is not null = (extract(isodow from current_date) > 1) as week_rule;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('sam')::uuid::text, false);
select (r->'toolbox_week' is not null and r->'toolbox_week' <> 'null'::jsonb) = (extract(isodow from current_date) > 1) as app_sees_it from installer_day(current_date) r;
reset role;

\echo -- pick an installer: the list and one person day (installer refused)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false);
select x->>'name' as name, x->>'jobs' as jobs, x->>'trucks' as trucks from jsonb_array_elements(install_installers(current_date)) x order by 1;
select jsonb_array_length(r->'jobs') as jobs, r->>'me' as me from install_person_view(current_date, md5('inst')::uuid) r;
select set_config('request.jwt.claim.sub', md5('sam')::uuid::text, false);
select install_installers(current_date);
reset role;

\echo -- invoices (Andrew 24 Dec): none before order_invoices exists, then the newest per order, path only for people on the job
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select r->'invoices' as no_table_yet from installer_day(current_date) r;
reset role;
create table if not exists public.order_invoices (qbo_id text primary key, access_order_id integer, order_no text, qbo_number text,
  total numeric, balance numeric, file_name text, storage_path text, saved_at timestamptz);
insert into order_invoices values ('q1', 5210, '25123', '1290', 1500, 500, 'Invoice 1290 - 5210 Thompson.pdf', '5210/q1.pdf', now() - interval '1 day'),
  ('q2', 5210, '25123', '1291', 1500, 300, 'Invoice 1291 - 5210 Thompson.pdf', '5210/q2.pdf', now()),
  ('q3', 9999, '1', '1', 1, 1, 'x.pdf', '9999/q3.pdf', now()) on conflict do nothing;
update install_jobs set team = 'Mike Sample, Dan' where appt_id = 1;   -- full name: other Mikes exist by now
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select x->>'number' as newest_number, x->>'balance' as balance from installer_day(current_date) r, jsonb_array_elements(r->'invoices') x;
select install_invoice_path('q2') as on_my_job, install_invoice_path('q3') as not_my_job_null;
select set_config('request.jwt.claim.sub', md5('sam')::uuid::text, false);
select install_invoice_path('q2') as sam_not_on_job_null;
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false);
select install_invoice_path('q3') as manager_sees_any;
reset role;
drop table public.order_invoices;

\echo -- Phase 1 jambs (Andrew 24 Dec): marker in the note, jamb sheet from the Quotation Utility, takeoff 3 pieces (double: 2 hinge + header)
create table if not exists public.jobs (id text primary key, access_order_no text, data jsonb, updated timestamptz default now());
insert into jobs values ('q-1', '25123', '{"openings":[
  {"number":"1","location":"Main Bath","cond":"Rough Opening","jambW":4.625,"swingDir":"LI","openW":32.5,"openH":82,"height":80,"options":[{"include":true,"v":{"doorType":"Single Swing","productType":"1.375 Hollow"}}]},
  {"number":"2","location":"Office","cond":"Rough Opening","jambW":6.625,"swingDir":"RO","hingeMatch":true,"height":84,"openW":90,"options":[{"include":true,"v":{"doorType":"Double Swing Dummy"}}]},
  {"number":"4","location":"Den","cond":"Rough Opening","jambW":5.5,"height":96,"options":[{"include":true,"v":{"doorType":"Single Swing"}}]},
  {"number":"3","location":"Closet","cond":"Jamb","options":[]}],
  "portalLines":{"opt":"A","lines":[{"opening":"1","doorStyle":"1 Panel True Shaker","doorType":"Single Swing","slabW":30,"slabH":80,"width":32.5,"height":80},
                                   {"opening":"2","doorStyle":"Flush","doorType":"Double Swing Dummy","slabW":28,"slabH":84}]}}', now()) on conflict do nothing;
update install_jobs set notes = '[ phase 1 JAMBS ] two openings' where appt_id = 1;
select appt_id, phase from install_jobs order by 1;
select opening, piece, qty, jamb_w, length_in, stock_item is not null as has_stock, flag from jamb_takeoff('25123');
\echo -- the sales contract rides on each opening (want 1: 30 / 1 Panel True Shaker, 2: 28 / Flush, 4: none)
select o->>'n' as n, o->'contract'->>'slab_w' as slab_w, o->'contract'->>'style' as style
  from jsonb_array_elements((select install_jamb_sheets_for(array[1]))->0->'openings') o;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select jsonb_array_length(x->'openings') as sheet_openings, jsonb_array_length(x->'takeoff') as pieces from installer_day(current_date) r, jsonb_array_elements(r->'jamb_sheets') x;
select jamb_takeoff('25123');
reset role;
update install_jobs set notes = 'Side door' where appt_id = 1;
drop table public.jobs;
