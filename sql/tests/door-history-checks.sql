-- TEST ONLY. Run by door-history.sh against the throwaway database.
\set ON_ERROR_STOP 1
\pset footer off
insert into auth.users(id,email) values (md5('kev')::uuid,'k@x'),(md5('pat')::uuid,'p@x'),(md5('sam')::uuid,'s@x'),(md5('dee')::uuid,'d@x');
insert into profiles(id,name,role) values (md5('kev')::uuid,'Kevin','manufacturing'),(md5('pat')::uuid,'Pat','manufacturing'),
  (md5('sam')::uuid,'Sam','user'),(md5('dee')::uuid,'Dee','dealer') on conflict (id) do update set name = excluded.name, role = excluded.role;
set role service_role;
select cut_load('[{"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-21","lines":[
  {"id":8598,"opening":"6","type_id":4,"qty":2,"status_id":1,"panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]},
  {"id":8599,"opening":"7","type_id":1,"qty":1,"status_id":1,"panels":[{"id":15374,"position":"A"}]}]}]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
\echo -- Kevin cuts all three, takes one back, cuts it again
select set_config('request.jwt.claim.sub', md5('kev')::text, false);
select cut_scan('15372')->>'message' as m; select cut_scan('15373')->>'message' as m; select cut_scan('15374')->>'message' as m;
select cut_scan_undo((select id from cut_scans where panel_id = 15374))->>'message' as m;
select cut_scan('15374')->>'message' as m;
\echo -- Kevin reports 15373 as a mis cut, then Sam reports 15372 and cancels it
select cut_miscut(15373, 'Wrong Size')->>'message' as m;
select set_config('request.jwt.claim.sub', md5('sam')::text, false);
select cut_miscut(15372, 'Damaged')->>'message' as m;
select cut_miscut_cancel((select id from cut_miscuts where panel_id = 15372));
\echo -- Pat sands, paints (by order button), QC passes two, sends 15372 to repaint
select set_config('request.jwt.claim.sub', md5('pat')::text, false);
insert into finish_marks(step, how, access_order_id, door_order_id, panel_id, by_id, by_name) values
  ('paint','order',4955,8598,15372, md5('pat')::uuid,'Pat'), ('paint','order',4955,8598,15373, md5('pat')::uuid,'Pat'),
  ('paint','order',4955,8599,15374, md5('pat')::uuid,'Pat');
select set_config('request.jwt.claim.sub', md5('sam')::text, false);
insert into finish_marks(step, access_order_id, door_order_id, panel_id, by_id, by_name) values
  ('qc_pass',4955,8598,15373, md5('sam')::uuid,'Sam'), ('qc_pass',4955,8599,15374, md5('sam')::uuid,'Sam'),
  ('qc_repaint',4955,8598,15372, md5('sam')::uuid,'Sam');
\echo -- Sam takes back one QC pass
update finish_marks set state = 'undone', undone_at = now() where step = 'qc_pass' and panel_id = 15374;
\echo -- the server writes Painted on 8599, and the office moves 8598 to Quality Hold by hand
set role service_role;
select door_status_report('[{"line":8599,"order_id":4955,"state":"written","status_id":10,"old_status":1,"source":"finishing","marks":[]}]');
select cut_load('[{"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-21","lines":[
  {"id":8598,"opening":"6","type_id":4,"qty":2,"status_id":12,"status":"Quality Hold","panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]},
  {"id":8599,"opening":"7","type_id":1,"qty":1,"status_id":10,"panels":[{"id":15374,"position":"A"}]}]}]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
\echo -- packing check scans by Sam on a pallet, one taken back
insert into pallets(id, name) values (md5('p1')::uuid, 'GIDC 1');
insert into pack_marks(pallet_id, pass, row_key, panel_id, by_id, by_name) values
  (md5('p1')::uuid,'check','a:1:A',15373, md5('sam')::uuid,'Sam'), (md5('p1')::uuid,'check','a:2:A',15374, md5('sam')::uuid,'Sam'),
  (md5('p1')::uuid,'on','a:2:A',15374, md5('sam')::uuid,'Sam');
update pack_marks set state = 'undone', undone_at = now() where pass = 'check' and panel_id = 15374;
update pallets set packed_at = now(), packed_by = 'Sam' where id = md5('p1')::uuid;
\echo
\echo == the history (who, what, undo)
select station, action, undo, coalesce(by_name,'-') as who, panel_id, door_order_id as line, status_from, status_to, coalesce(note,'') as note
  from door_history order by id;
\echo
\echo == dashboard rows (want: cut Kevin 3; painted Pat 3; qc Sam 1; packed Sam 1;
\echo ==   remakes_cut Kevin 1 (Sam cancelled his); remakes_paint Pat 1; remakes Kevin 1 + Pat 1;
\echo ==   typed 18 Dec kept, all rows for the test day are "door history")
update door_history set at = at;  -- no-op
select metric, on_date = (now() at time zone 'America/Toronto')::date as today, dim, value, source from kpi_daily order by metric, on_date, dim;
\echo
\echo == run the file again (twice safe): same rows, no duplicates
\i sql/door-history.sql
select count(*) as history_rows from door_history;
select metric, dim, value from kpi_daily where source = 'door history' order by 1,2;
\echo
\echo == who may read the history: Kevin yes, Sam yes, Dee (dealer) none
set role authenticated;
select set_config('request.jwt.claim.sub', md5('kev')::text, false); select count(*) as kevin_sees from door_history;
select set_config('request.jwt.claim.sub', md5('dee')::text, false); select count(*) as dealer_sees from door_history;
\set ON_ERROR_STOP 0
select door_history_kpi('2026-12-01','2026-12-31');
insert into door_history(station, action, src, src_id) values ('x','x','x','x');
reset role;
