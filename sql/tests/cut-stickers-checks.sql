-- TEST ONLY. Run by cut-stickers.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca');
update profiles set name='manufacturing', role='manufacturing' where id=md5('manufacturing')::uuid;
insert into auth.users(id,email) values (md5('installer2')::uuid,'installer2@x.ca');
update profiles set name='installer2', role='installer' where id=md5('installer2')::uuid;

\echo -- bypass 8598 has valance, bump stops and a floor strip (4 pieces); 8600 valance only
set role service_role;
select cut_load('[
 {"order_id":4955,"order_no":"4953","client":"HULL, 1534","cut_date":"2026-12-18","order_status":"In Production","folder_found":true,
  "lines":[{"id":8598,"opening":"6","type_id":4,"qty":2,"bump_stops":true,"valance":48.5,"floor_strip":true,
            "panels":[{"id":15372,"position":"A"},{"id":15373,"position":"B"}]},
           {"id":8600,"opening":"8","type_id":4,"qty":2,"bump_stops":false,"valance":40,
            "panels":[{"id":15380,"position":"A"},{"id":15381,"position":"B"}]}]}
]'::jsonb, '2026-12-14', '2027-01-08');
reset role;

set role authenticated;
select set_config('request.jwt.claim.sub', md5('manufacturing')::uuid::text, false);
\echo -- want: door ok; L ok; L again refused; lower case r with stars ok; V ok; old bare sticker ok (4 of 4); F refused all cut
select cut_scan('15372')->>'message' m;
select cut_scan('8598L')->>'message' m;
select cut_scan('8598L')->>'message' m;
select cut_scan('*8598r*')->>'message' m;
select cut_scan('8598V')->>'message' m;
select cut_scan('8598')->>'message' m;
select cut_scan('8598F')->>'message' m;
\echo -- want: a door number with a letter is refused; a piece the line lacks is refused; garbage refused
select cut_scan('15380V')->>'message' m;
select cut_scan('8600L')->>'message' m;
select cut_scan('85x98')->>'message' m;
\echo -- want: a hand tick of the valance on 8600 with the piece; then the old 4 argument call still works
select cut_scan(null, 4955, 8600, null, 'V')->>'message' m;
select cut_scan(null, 4955, 8598, 15373)->>'message' m;
\echo -- prints: recorded (want printed 3), direct insert refused
select cut_stickers_printed(4955, array['15372','8598L','8598R']);
insert into cut_sticker_prints(access_order_id, code) values (1,'x');
select count(*) as prints_seen from cut_sticker_prints;
\echo -- installer: cannot scan or print, sees no prints
select set_config('request.jwt.claim.sub', md5('installer2')::uuid::text, false);
select cut_scan('8598R');
select cut_stickers_printed(4955, array['1']);
select count(*) as installer_sees from cut_sticker_prints;
reset role;
select id, code, kind, part, how, door_order_id, panel_id from cut_scans order by id;
\echo -- the server load keeps info (want sold 2026-08-05), and an order without info gets {}
set role service_role;
select cut_load('[{"order_id":4955,"order_no":"4953","client":"HULL, 1534","cut_date":"2026-12-18","lines":[],"info":{"sold":"2026-08-05","phone":"312","address":"1630 Oakton St."}},
                  {"order_id":4956,"order_no":"4954","client":"X","cut_date":"2026-12-18","lines":[]}]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
select access_order_id, info from cut_orders order by 1;
\echo -- a logged in user cannot call cut_load
set role authenticated;
select cut_load(null, null, null);
reset role;
