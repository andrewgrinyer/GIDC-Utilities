-- SAFE TO RUN TWICE: undone marks stay undone, and a door that already has a
-- QC pass mark is skipped, so a second run changes nothing.
--
-- Andrew 21 Dec 2026, correcting completed-orders-off-initial-sand.sql, which
-- used ORDER NUMBERS where Access order ids belong:
--  1. Take back the two QC pass marks put on Access order 5184 (PIT Monfort
--     Remake, never asked for). The server then puts its two lines back to
--     what Access had before (Order Pending), because it wrote them.
--  2. Mark the right orders, by Access order id: 5186 CIN Moots,
--     4397 Fadak, 4948 Whitney (Completed, door lines still at Cut).
--     5159 CIN Hamilton is left to the thread closing out that order.
-- No door history is kept for these office clean ups (nobody gets QC credit).
update finish_marks set state = 'undone', undone_at = now()
 where note = 'Office clean up: order Completed (Andrew 21 Dec)' and access_order_id = 5184 and state <> 'undone';

with doors as (
  select o.access_order_id, (l->>'id')::int as line, (p->>'id')::int as panel
    from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
   where o.access_order_id in (5186, 4397, 4948)
     and o.order_status ~* 'completed'
     and coalesce(l->>'gdl', 'false') <> 'true'
), todo as (
  select d.* from doors d
   where not exists (select 1 from finish_marks m where m.panel_id = d.panel and m.state <> 'undone' and m.step = 'qc_pass')
)
insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, note, by_id, by_name)
select 'qc_pass', 'hand', access_order_id, line, panel, 'Office clean up: order Completed (Andrew 21 Dec)', null, 'Office (Andrew)'
  from todo;

update finish_state set revision = revision + 1, changed_at = now() where id = 1;
delete from door_history where src = 'finish_marks'
   and src_id in (select id::text from finish_marks where note = 'Office clean up: order Completed (Andrew 21 Dec)');
select public.door_history_kpi((now() at time zone 'America/Toronto')::date, (now() at time zone 'America/Toronto')::date);

select access_order_id, state, count(*) as doors from finish_marks
 where note = 'Office clean up: order Completed (Andrew 21 Dec)' group by 1, 2 order by 1;
