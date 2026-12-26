-- TEST ONLY. Run by finishing.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off

insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca');
update profiles set name='Kevin', role='manufacturing' where id=md5('manufacturing')::uuid;
insert into auth.users(id,email) values (md5('installer2')::uuid,'installer2@x.ca');
update profiles set name='installer2', role='installer' where id=md5('installer2')::uuid;
insert into auth.users(id,email) values (md5('boss')::uuid,'boss@x.ca');
update profiles set name='Andrew', role='admin' where id=md5('boss')::uuid;

\echo -- the cutting server loads one order: bypass op 6 (doors 15372, 15373, trim sticker 8598), swing op 7 (15374, Access says Painted)
set role service_role;
select cut_load('[
 {"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-18","lines":[
   {"id":8598,"opening":"6","type_id":4,"qty":2,"bump_stops":true,"valance":48,"status":"Order Pending",
    "panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]},
   {"id":8599,"opening":"7","type_id":1,"qty":1,"bump_stops":false,"valance":0,"status":"Painted",
    "panels":[{"id":15374,"position":"A"}]}]}
]'::jsonb, '2026-12-14', '2027-01-08');
reset role;

\echo -- a stranger and an installer see nothing and cannot mark (want 0, refusal, 0, refusal)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('stranger')::uuid::text, false);
select count(*) as stranger_sees from finish_marks;
select finish_mark('sand', '15372');
select set_config('request.jwt.claim.sub', md5('installer2')::uuid::text, false);
select count(*) as installer_sees_orders from cut_orders;
select finish_order(4955, 'prime');
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
\echo -- stages at the start (want 0 0 5)
select finish_stage(15372) a, finish_stage(15373) b, finish_stage(15374) c;
\echo -- not cut yet: initial sand refused (want not marked cut)
select finish_mark('sand', '15372')->>'message' m;
\echo -- the Cutting screen scans both doors
select cut_scan('15372')->>'message' m;
select cut_scan(null, 4955, 8598, 15373)->>'message' m;
\echo -- initial sand: scan A, again, trim sticker, garbage, unknown, tap B (want sanded, already, trim refusal, not a sticker, not on, sanded)
select finish_mark('sand', '15372')->>'message' m;
select finish_mark('sand', ' 15372 ')->>'message' m;
select finish_mark('sand', '8598')->>'message' m;
select finish_mark('sand', 'hello')->>'message' m;
select finish_mark('sand', '99999')->>'message' m;
select finish_mark('sand', null, 15373)->>'message' m;
\echo -- final sand and QC before prime are refused (want not primed yet, not painted yet)
select finish_mark('final_sand', '15372')->>'message' m;
select finish_mark('qc_pass', '15372')->>'message' m;
\echo -- a direct insert is refused
insert into finish_marks(step, access_order_id, door_order_id, panel_id) values ('sand', 4955, 8598, 15372);
\echo -- prime (want 2 primed), prime again (want none ready), paint before final sand (want none ready)
select finish_order(4955, 'prime')->>'message' m;
select finish_order(4955, 'prime')->>'message' m;
select finish_order(4955, 'paint')->>'message' m;
\echo -- final sand A by scan, B by tap, A again (want final sanded x2, already)
select finish_mark('final_sand', '15372')->>'message' m;
select finish_mark('final_sand', null, 15373)->>'message' m;
select finish_mark('final_sand', '15372')->>'message' m;
\echo -- paint (want 2 painted), stages (want 5 5 5)
select finish_order(4955, 'paint')->>'message' m;
select finish_stage(15372) a, finish_stage(15373) b, finish_stage(15374) c;
\echo -- undo the prime while later steps are on top (want refusal), undo paint (want 2, stages 4 4), paint again
select finish_undo((select min(id) from finish_marks where step = 'prime'))->>'message' m;
select finish_undo((select min(id) from finish_marks where step = 'paint' and state <> 'undone'))->>'count' n;
select finish_stage(15372) a, finish_stage(15373) b;
select finish_order(4955, 'paint')->>'message' m;
\echo -- QC: pass A by scan, fail B to repaint with a note, hold C, pass A again (want passed, repaint, hold, already)
select finish_mark('qc_pass', '15372')->>'message' m;
select finish_mark('qc_repaint', null, 15373, 'run on edge')->>'message' m;
select finish_mark('qc_hold', null, 15374)->>'message' m;
select finish_mark('qc_pass', '15372')->>'message' m;
\echo -- stages now (want 6 3 7); the repaint door is final sanded then painted again (want final sanded, 1 painted)
select finish_stage(15372) a, finish_stage(15373) b, finish_stage(15374) c;
select finish_mark('final_sand', '15373')->>'message' m;
select finish_order(4955, 'paint')->>'message' m;
\echo -- the held door: manufacturing cannot pass it (Andrew 26 Dec: admins only, want refusal); an admin passes it (want passed, stage 6)
select finish_mark('qc_pass', null, 15374)->>'message' m;
select set_config('request.jwt.claim.sub', md5('boss')::uuid::text, false) \g /dev/null
select finish_mark('qc_pass', null, 15374)->>'message' m;
select finish_stage(15374) c;
reset role;
select step, how, panel_id, state, by_name, note, batch is not null as in_batch from finish_marks order by id;
