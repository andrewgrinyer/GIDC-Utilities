-- Checks for sql/schedule-edit.sql, run by schedule-edit.sh on a local
-- stand in. Read the PASS / FAIL lines. m() = a Monday two weeks ahead.
\pset footer off
\pset tuples_only on
create or replace function public.m(n int default 0) returns date language sql as $$ select date_trunc('week', current_date)::date + 14 + n $$;
grant execute on function public.m(int) to authenticated;
delete from production_board_lines;
-- 5300: cut Mon, prime Tue, paint Wed, package Thu (two colours on cut), install booked the next Tuesday
insert into production_board_lines (line_key, step, day, access_order_id, order_no, client, colour, panels, doors, doors_done, install_date, pulled_at) values
 ('cut|5302|White',   'cut',     m(0), 5302, '5300', 'Smith, Ann', 'White', 4, 2, 0, m(8), now() - interval '1 hour'),
 ('cut|5302|Black',   'cut',     m(0), 5302, '5300', 'Smith, Ann', 'Black', 2, 1, 0, m(8), now() - interval '1 hour'),
 ('prime|5302|White', 'prime',   m(1), 5302, '5300', 'Smith, Ann', 'White', 6, 3, 0, m(8), now() - interval '1 hour'),
 ('paint|5302|White', 'paint',   m(2), 5302, '5300', 'Smith, Ann', 'White', 6, 3, 0, m(8), now() - interval '1 hour'),
 ('package|5302|White','package',m(3), 5302, '5300', 'Smith, Ann', 'White', 6, 3, 0, m(8), now() - interval '1 hour'),
-- 7000: cut finished, prime part done
 ('cut|7002|W',   'cut',   m(0), 7002, '7000', 'Done, Di', 'W', 4, 2, 2, null, now()),
 ('prime|7002|W', 'prime', m(1), 7002, '7000', 'Done, Di', 'W', 4, 2, 1, null, now());

set role authenticated;
\echo -- who may move
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
do $$ begin perform sched_move(5302, 'cut', m(0), m(-3)); raise notice 'FAIL manufacturing moved the schedule';
exception when others then raise notice 'PASS manufacturing refused: %', sqlerrm; end $$;
select set_config('request.jwt.claim.sub', md5('office')::uuid::text, false);
do $$ begin perform sched_move(5302, 'cut', m(0), m(-3)); raise notice 'FAIL office moved the schedule';
exception when others then raise notice 'PASS office (user) refused: %', sqlerrm; end $$;
select case when sched_moves_recent() = '[]'::jsonb then 'PASS office sees no moves' else 'FAIL office sees moves' end;
do $$ begin perform sched_order_days(5302); raise notice 'FAIL sched_order_days callable';
exception when others then raise notice 'PASS sched_order_days is server only'; end $$;

select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
\echo -- refusals
do $$ begin perform sched_move(5302, 'paint', m(2), m(0)); raise notice 'FAIL paint before prime';
exception when others then raise notice 'PASS paint before prime refused: %', sqlerrm; end $$;
do $$ begin perform sched_move(5302, 'prime', m(0), m(1)); raise notice 'FAIL wrong from day accepted';
exception when others then raise notice 'PASS a stale from day refused: %', sqlerrm; end $$;
do $$ begin perform sched_move(5302, 'sand', m(0), m(1)); raise notice 'FAIL unknown step';
exception when others then raise notice 'PASS unknown step refused'; end $$;
do $$ begin perform sched_move(5302, 'cut', m(0), current_date + 500); raise notice 'FAIL far day';
exception when others then raise notice 'PASS a day over 400 ahead refused'; end $$;
do $$ begin perform sched_move(7002, 'cut', m(0), m(1)); raise notice 'FAIL finished cut moved';
exception when others then raise notice 'PASS finished cut refused: %', sqlerrm; end $$;

\echo -- a drag takes every later step along, keeping the spacing in working days
-- cut Mon to Tue: prime Wed, paint Thu, package the next Monday (Friday closed), the day before the install
select case when (sched_move(5302, 'cut', m(0), m(1))->'dates') = jsonb_build_object('cut', m(1)::text, 'prime', m(2)::text, 'paint', m(3)::text, 'pack', m(7)::text)
  then 'PASS cut a day later: prime, paint, package follow, Friday skipped' else 'FAIL shift ' || (select dates::text from sup_moves order by id desc limit 1) end;
reset role;
select case when (select count(*) from sup_moves where source = 'schedule' and order_no = '5300' and status = 'queued' and kind = 'doors' and date_id is null and requested_name = 'Andrew') = 1
  then 'PASS one move queued for the supplier writer' else 'FAIL queue' end;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
\echo -- the waiting move counts: package is now on m(7); one more day lands on the install day
do $$ begin perform sched_move(5302, 'paint', m(3), m(7)); raise notice 'FAIL late not warned';
exception when others then raise notice 'PASS late package warned: %', sqlerrm; end $$;
select case when (sched_move(5302, 'paint', m(3), m(7), true)->'dates') = jsonb_build_object('paint', m(7)::text, 'pack', m(8)::text)
  then 'PASS paint moved with package after the admin says yes; cut and prime stay' else 'FAIL late ok' end;
do $$ begin perform sched_move(5302, 'paint', m(3), m(4)); raise notice 'FAIL old paint day accepted while moved';
exception when others then raise notice 'PASS the moved step must be dragged from its new day'; end $$;
\echo -- back: package alone back to Thu
select case when (sched_move(5302, 'package', m(8), m(7))->'dates') = jsonb_build_object('pack', m(7)::text)
  then 'PASS package back a day, nothing else moves' else 'FAIL package back' end;
select case when (sched_move(5302, 'package', m(7), m(7))->>'same') = 'true' then 'PASS a drop on the same day queues nothing' else 'FAIL same day drop' end;
select case when (select count(*) from jsonb_array_elements(sched_moves_recent()) x where x->>'source' = 'schedule' and x->>'status' = 'queued') = 3
  then 'PASS admin sees the three waiting moves' else 'FAIL recent ' || sched_moves_recent()::text end;
\echo -- a Friday with work on it counts as a working day
reset role;
insert into production_board_lines (line_key, step, day, access_order_id, order_no, client, colour, panels, doors, doors_done, pulled_at) values
 ('cut|8002|W', 'cut', m(4), 8002, '8000', 'Friday, Fr', 'W', 1, 1, 0, now()),
 ('cut|9002|W', 'cut', m(2), 9002, '9000', 'Fri, Two', 'W', 1, 1, 0, now()),
 ('prime|9002|W', 'prime', m(3), 9002, '9000', 'Fri, Two', 'W', 1, 1, 0, now());
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select case when (sched_move(9002, 'cut', m(2), m(3))->'dates') = jsonb_build_object('cut', m(3)::text, 'prime', m(4)::text)
  then 'PASS prime lands on the Friday that has work' else 'FAIL friday ' || (select dates::text from sup_moves order by id desc limit 1) end;
\echo -- an install on a truck, even with no booked date on the order, and a same day package
reset role;
insert into production_board_installs (appt_id, truck, kind, starts_at, access_order_id, order_no, client)
values (1, 'GMC 1', 'Install', m(4) + time '09:00', 9002, '9000', 'Fri, Two'),
       (2, 'Ford', 'Revisit', m(3) + time '09:00', 9002, '9000', 'Fri, Two')
on conflict (appt_id) do nothing;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
do $$ begin perform sched_move(9002, 'prime', m(4), m(4)); raise notice 'PASS same day drop is no change';
exception when others then raise notice 'FAIL %', sqlerrm; end $$;
do $$ declare j jsonb; begin perform sched_move(9002, 'cut', m(3), m(4)); raise notice 'FAIL install day not warned';
exception when others then
  if sqlerrm like 'INSTALL:%' then j := substr(sqlerrm, 9)::jsonb;
    if j->>'truck' = 'GMC 1' and j->>'install' = m(4)::text and j->>'client' = 'Fri, Two' then raise notice 'PASS truck install warned, revisit ignored: %', sqlerrm;
    else raise notice 'FAIL details %', sqlerrm; end if;
  else raise notice 'FAIL other error %', sqlerrm; end if; end $$;
\echo -- an install already past is no warning
reset role;
update production_board_installs set starts_at = current_date - 2 + time '09:00' where appt_id = 1;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select case when (sched_move(9002, 'prime', m(4), m(7))->>'ok') = 'true' then 'PASS a past install does not warn' else 'FAIL past install' end;
\echo -- part done prime can move
select case when (sched_move(7002, 'prime', m(1), m(2))->>'ok') = 'true' then 'PASS a part done prime can still move' else 'FAIL part done' end;

\echo -- written by the server but not yet read back from Access still counts
reset role;
select sup_move_done((select min(id) from sup_moves where source = 'schedule'), true, '{}'::jsonb, null) is not null;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
do $$ begin perform sched_move(5302, 'cut', m(0), m(-3)); raise notice 'FAIL written move ignored';
exception when others then raise notice 'PASS written but not yet read back still counts: %', sqlerrm; end $$;

\echo -- undo
select case when (sched_move_cancel((select max(id) from sup_moves where source = 'schedule' and status = 'queued'))->>'ok') = 'true'
  then 'PASS a waiting move can be undone' else 'FAIL undo' end;
do $$ begin perform sched_move_cancel((select min(id) from sup_moves where source = 'schedule')); raise notice 'FAIL undid a written move';
exception when others then raise notice 'PASS a written move cannot be undone: %', sqlerrm; end $$;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
do $$ begin perform sched_move_cancel((select max(id) from sup_moves)); raise notice 'FAIL manufacturing undid';
exception when others then raise notice 'PASS manufacturing cannot undo'; end $$;

\echo -- two different cut days for one order
reset role;
update production_board_lines set day = m(-1), pulled_at = now() + interval '1 minute' where line_key = 'cut|5302|Black';
update production_board_lines set pulled_at = now() + interval '1 minute' where access_order_id = 5302;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
do $$ begin perform sched_move(5302, 'cut', m(1), m(-3)); raise notice 'FAIL two cut days accepted';
exception when others then raise notice 'PASS two cut days refused: %', sqlerrm; end $$;
reset role;
