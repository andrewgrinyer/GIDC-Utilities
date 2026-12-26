-- TEST ONLY. Run by finishing-size-check.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('sander')::uuid,'sander@x.ca');
update profiles set name='Sam', role='sanding' where id=md5('sander')::uuid;
insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca');
update profiles set name='Kevin', role='manufacturing' where id=md5('manufacturing')::uuid;
insert into auth.users(id,email) values (md5('stranger')::uuid,'stranger@x.ca');
insert into auth.users(id,email) values (md5('boss')::uuid,'boss@x.ca');
update profiles set name='Andrew', role='admin' where id=md5('boss')::uuid;

set role service_role;
select cut_load('[
 {"order_id":4955,"order_no":"4953","client":"Smith, A","cut_date":"2026-12-18","lines":[
   {"id":8598,"opening":"6","type_id":4,"qty":2,"bump_stops":true,"bump_l":79.75,"bump_r":79.75,"valance":48,"status":"Order Pending",
    "panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]},
   {"id":8599,"opening":"7","type_id":1,"qty":1,"status":"Order Pending","panels":[{"id":15374,"position":"A"}]}]}
]'::jsonb, '2026-12-14', '2027-01-08');
reset role;

set role authenticated;
\echo -- a stranger cannot read checks or make one (want 0, refusal)
select set_config('request.jwt.claim.sub', md5('stranger')::uuid::text, false);
select count(*) from finish_size_checks;
select finish_size_check(15372, '{}', 'pass');

select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select cut_scan('15372')->>'message' m;
select cut_scan('15373')->>'message' m;
select cut_scan('15374')->>'message' m;
select cut_scan('8598V')->>'message' m;
select cut_scan('8598L')->>'message' m;

select set_config('request.jwt.claim.sub', md5('sander')::uuid::text, false);
\echo -- a sand scan now asks for the check (want check true)
select finish_mark('sand', '15372')->>'check' c, finish_mark('sand', '15372')->>'message' m;
\echo -- door A passes the check (want ok, stage 2), again (want already)
select finish_size_check(15372, '{"w":{"want":36,"got":[36]}}', 'pass')->>'message' m;
select finish_stage(15372) a;
select finish_size_check(15372, '{}', 'pass')->>'message' m;
\echo -- door B held (want held, stage 7, note), prime skips it (want 1 door + 1 trim? no trim sanded yet -> 1 door)
select finish_size_check(15373, '{"w":{"want":36,"got":[35.75,35.75]}}', 'hold', 'Width 35 3/4 measured twice, drawing 36')->>'message' m;
select finish_stage(15373) b, (select note from finish_marks where panel_id = 15373 order by id desc limit 1) note;
\echo -- only an admin clears the hold (Andrew 26 Dec): sanding refused, manufacturing refused, QC pass refused, admin Off hold, stage 1
select finish_hold_clear(15373);
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select finish_hold_clear(15373);
select finish_mark('qc_pass', '15373')->>'message' m;
select finish_undo((select max(id) from finish_marks where panel_id = 15373 and step = 'size_hold'))->>'message' m;
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false);
select finish_hold_clear(15373)->>'message' m;
select finish_stage(15373) b;
select set_config('request.jwt.claim.sub', md5('sander')::uuid::text, false);
\echo -- trim: find 8598V (want stage 1), 8598F (want has no floor strip), 8598R not cut (want stage 1: bare scans none, but L/V scanned; R not)
select finish_trim_find('8598V')->>'stage' v, finish_trim_find('8598F')->>'message' f, finish_trim_find('8598R')->>'stage' r;
\echo -- trim check: V passes, L remake (want sanded, remake, L stage -1)
select finish_trim_check(8598, 'V', '{"want":48,"answer":"yes"}', 'pass', '8598V')->>'message' m;
select finish_trim_check(8598, 'L', '{"want":79.75,"answer":["no","no"]}', 'remake', '8598L')->>'message' m;
select finish_trim_stage(8598, 'L', 'Order Pending') l;
\echo -- Cutting cuts L again (want stage 1)
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select pg_sleep(0.01); select cut_scan('8598L')->>'message' m;
select finish_trim_stage(8598, 'L', 'Order Pending') l;
\echo -- prime moves door A and valance (want 1 door and 1 trim piece)
select finish_order(4955, 'prime')->>'message' m;
\echo -- trim final sand by mark, QC before paint refused, paint, QC pass
select finish_trim_mark('final_sand', 8598, 'V', '8598V')->>'message' m;
select finish_trim_mark('qc_pass', 8598, 'V')->>'message' m;
select finish_mark('final_sand', '15372')->>'message' m;
select finish_order(4955, 'paint')->>'message' m;
select finish_trim_mark('qc_pass', 8598, 'V')->>'message' m;
\echo -- undo the paint order move takes the trim back too (want V stage back to 4 after undoing qc first)
select finish_trim_undo((select max(id) from finish_trim_marks where step='qc_pass'))->>'message' m;
select finish_undo((select max(id) from finish_marks where step='paint'))->>'message' m;
select finish_trim_stage(8598, 'V', 'Order Pending') v;
\echo -- QC hold on door A: manufacturing holds, cannot pass or undo it (want 2 refusals); admin passes (want passed QC)
select finish_order(4955, 'paint')->>'message' m;
select finish_mark('qc_hold', null, 15372, 'chip')->>'message' m;
select finish_mark('qc_pass', '15372')->>'message' m;
select finish_undo((select max(id) from finish_marks where panel_id = 15372 and step = 'qc_hold'))->>'message' m;
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false);
select finish_mark('qc_pass', null, 15372)->>'message' m;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
\echo -- door status target: B on hold earlier now cleared; mark hold again for status (want Quality Hold on line 8598)
select set_config('request.jwt.claim.sub', md5('sander')::uuid::text, false);
select finish_size_check(15373, '{}', 'hold', 'Bore not there')->>'held' h;
reset role;
select x->>'target' from jsonb_array_elements(door_status_targets()) x where (x->>'line')::int = 8598;
\echo -- the checks kept (want 3 door + 2 trim)
select kind, result, label, problem from finish_size_checks order by id;
