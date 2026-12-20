-- TEST ONLY. Run by cutting.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off

insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca');
update profiles set name='manufacturing', role='manufacturing' where id=md5('manufacturing')::uuid;
insert into auth.users(id,email) values (md5('installer2')::uuid,'installer2@x.ca');
update profiles set name='installer2', role='installer' where id=md5('installer2')::uuid;

\echo -- the server loads two orders (bypass 4953 op 6, the stickers Andrew scanned: 15372 and 8598)
set role service_role;
select cut_load('[
 {"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-18","order_status":"In Production","folder_found":true,
  "lines":[{"id":8598,"opening":"6","type_id":4,"qty":2,"bump_stops":true,"valance":48,
            "panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]},
           {"id":8599,"opening":"7","type_id":1,"qty":1,"bump_stops":false,"valance":0,
            "panels":[{"id":15374,"position":"A"}]}]},
 {"order_id":5048,"order_no":"5046","client":"NEWman, 4235","cut_date":"2026-12-19","lines":[]}
]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
select access_order_id, order_no, cut_date, jsonb_array_length(lines) as lines from cut_orders order by 1;

\echo -- a stranger and an installer see nothing and cannot scan (want 0 rows, then two refusals)
set role authenticated;
set request.jwt.claim.sub = 'b2f6e1b8-6ac2-c1a1-4f1c-1a3d1b1e1f00';
select set_config('request.jwt.claim.sub', md5('stranger')::uuid::text, false);
select count(*) as stranger_sees from cut_orders;
select cut_scan('15372');
select set_config('request.jwt.claim.sub', md5('installer2')::uuid::text, false);
select count(*) as installer_sees from cut_orders;
select cut_scan('15372');
reset role;

\echo -- the shop scans: door A, door A again, garbage, unknown, valance x3 then a 4th
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select count(*) as shop_sees from cut_orders;
select cut_scan('15372')->>'message' as m;
select cut_scan(' 15372 ')->>'message' as m;
select cut_scan('hello')->>'message' as m;
select cut_scan('99999')->>'message' as m;
select cut_scan('8598')->>'message' as m;
select cut_scan('8598')->>'message' as m;
select cut_scan('8598')->>'message' as m;
select cut_scan('8598')->>'message' as m;
\echo -- a tick by hand on door B, and a direct insert is refused
select cut_scan(null, 4955, 8598, 15373)->>'message' as m;
insert into cut_scans(code, kind, access_order_id, door_order_id) values ('x','door',4955,8598);
reset role;

\echo -- the server sees 5 new scans; line 8598 has both doors cut (want line_cut 2 of line_panels 2)
set role service_role;
select x->>'id' id, x->>'kind' kind, x->>'line_cut' line_cut, x->>'line_panels' line_panels from jsonb_array_elements(cut_pending()) x;
select cut_report('[{"id":1,"state":"nothing","note":"B still to cut"},{"id":5,"state":"written","note":"Cut","old_status":1}]'::jsonb);
reset role;
select id, kind, how, state, old_status from cut_scans order by id;

\echo -- undo: a new one is just undone, a written one waits for the server (want id 2 undone, id 5 undo)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select cut_scan_undo(2)->>'message';
select cut_scan_undo(5)->>'message';
reset role;
select id, state from cut_scans where id in (2,5) order by id;
\echo -- door B can be scanned again after its undo was not needed; trim after undo: one more allowed
set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
select cut_scan('8598')->>'message' as m;
reset role;

\echo -- storage: only the shop reads the bucket
select id, public from storage.buckets where id = 'cut-drawings';
