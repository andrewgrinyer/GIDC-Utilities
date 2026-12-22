-- TEST ONLY. Run by supply-exact-stock.sh against the throwaway database.
\set ON_ERROR_STOP 1
\pset footer off
create or replace function pg_temp.as_who(n text) returns void language sql as
$$ select set_config('request.jwt.claim.sub', md5(n)::text, false); $$;

\echo -- an old style row (no line, no part) still loads, and the new rows keep line, part and install day
set role service_role;
select supply_schedule_load('[
 {"order_id":7001,"order_no":"7001","job":"Old","uses":"pine","need_on":"2026-12-01","amount":10,"cuts":[10]},
 {"order_id":7002,"order_no":"7002","job":"Aris","uses":"pine","need_on":"2026-12-20","amount":40,"cuts":[40],"line":501,"part":"L"},
 {"order_id":7002,"order_no":"7002","job":"Aris","uses":"pine","need_on":"2026-12-20","amount":41,"cuts":[41],"line":501,"part":"R"},
 {"order_id":7002,"order_no":"7002","job":"Aris","uses":"pine","need_on":"2026-12-20","amount":60,"cuts":[60],"line":501,"part":"V"},
 {"order_id":7002,"order_no":"7002","job":"Aris","uses":"valance_small","need_on":"2026-12-20","amount":60,"cuts":[60],"line":501,"part":"V"},
 {"order_id":7002,"order_no":"7002","job":"Aris","uses":"rerail","need_on":"2026-12-20","amount":30,"cuts":[30],"line":502,"part":"door"},
 {"order_id":7002,"order_no":"7002","job":"Aris","uses":"doors","need_on":"2026-12-20","amount":3,"line":0,"part":"finish"},
 {"order_id":7002,"order_no":"7002","job":"Aris","uses":"hinge","spec":"size=3.5; corner=1/4 radius; finish=Aged Bronze","need_on":"2026-12-20","amount":6,"line":0,"part":"install","install_on":"2027-01-05"},
 {"order_id":7002,"order_no":"7002","job":"Aris","uses":"hinge","spec":"size=3.5; corner=1/4 radius; finish=Aged Bronze","need_on":"2026-12-20","amount":3,"line":0,"part":"install","install_on":"2027-01-05"}
]'::jsonb, '2026-12-08');
reset role;
\echo -- want: Old pine 10 line 0 part empty; Aris 7 rows, hinge Black 9 with install 2027-01-05
select job, uses, spec, line_id, part, amount, cuts, install_on from supply_schedule order by job, uses, line_id, part;

\echo -- loading again changes nothing (want the same 8 rows)
select supply_schedule_load((select jsonb_agg(jsonb_build_object('order_id', access_order_id, 'order_no', order_no, 'job', job, 'uses', uses,
  'spec', spec, 'need_on', need_on, 'amount', amount, 'cuts', to_jsonb(cuts), 'line', line_id, 'part', part, 'install_on', install_on))
  from supply_schedule where job = 'Aris'), '2026-12-08');
select count(*) as rows from supply_schedule;

\echo -- shop scans: bump stop L scanned 21 Dec, an old letterless trim sticker on the line 22 Dec, a door of 502 cut 19 Dec
insert into cut_scans(code, kind, how, access_order_id, door_order_id, panel_id, scanned_at, state, part) values
 ('501L', 'trim', 'scan', 7002, 501, null, '2026-12-21 15:00+00', 'written', 'L'),
 ('501',  'trim', 'scan', 7002, 501, null, '2026-12-22 15:00+00', 'written', null),
 ('9001', 'door', 'scan', 7002, 502, 9001, '2026-12-20 03:00+00', 'written', null),
 ('9002', 'door', 'scan', 7002, 502, 9002, '2026-12-18 15:00+00', 'undone', null);
insert into finish_marks(step, how, access_order_id, door_order_id, panel_id, made_at, state) values
 ('sand', 'scan', 7002, 502, 9001, '2026-12-21 14:00+00', 'written'),
 ('final_sand', 'hand', 7002, 502, 9001, '2026-12-22 14:00+00', 'undone'),
 ('prime', 'order', 7002, 502, 9001, '2026-12-22 14:00+00', 'written');

insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca') on conflict do nothing;
update profiles set name='manufacturing', role='manufacturing' where id=md5('manufacturing')::uuid;
set role authenticated; select pg_temp.as_who('manufacturing');
\echo -- want: L 2026-12-21; R 2026-12-22 (letterless); V 2026-12-22; door 2026-12-19 (Toronto day, the undone scan left out); finish sand 2026-12-21, final none; Old: none, no scans
select x->>'u' u, x->>'ln' ln, x->>'pt' pt, x->>'scan_on' scan_on, x->>'cut_order' cut_order, x->>'sand_on' sand_on, x->>'final_on' final_on, x->>'fin_order' fin_order
  from jsonb_array_elements(supply_taken('2026-11-01')) x order by 1, 2, 3;
\echo -- paint: want 7002 primed 2026-12-22, no paint
select paint_taken('2026-11-01');
\echo -- the sanding discs know their step (want 240 sand, 320 final_sand)
select shop_name, taken_step from supply_items where uses = 'doors' order by shop_name;
reset role;

\echo -- a stranger is refused (want ERROR not allowed)
\set ON_ERROR_STOP 0
insert into auth.users(id,email) values (md5('stranger')::uuid,'stranger@x.ca') on conflict do nothing;
set role authenticated; select pg_temp.as_who('stranger');
select supply_taken('2026-11-01');
reset role;
\set ON_ERROR_STOP 1

\echo -- pallets: one scanned on Packing on 21 Dec takes that day; one never scanned keeps its old day (made on)
insert into pallets(id, name, built_on) values (md5('p2')::uuid, 'CDC 2', '2026-12-01');
insert into pallet_orders(order_id, pallet_id) select id, md5('p1')::uuid from dealer_orders limit 1;
insert into pallet_orders(order_id, pallet_id) select id, md5('p2')::uuid from dealer_orders offset 1 limit 1;
insert into pack_marks(pallet_id, pass, row_key, made_at) values (md5('p2')::uuid, 'on', 'x:1:A', '2026-12-21 16:00+00');
set role authenticated; select pg_temp.as_who('manufacturing');
select x->>'name' name, x->>'day' as on_day from jsonb_array_elements(supply_pallet_use('2026-01-01')) x order by 1;
reset role;
