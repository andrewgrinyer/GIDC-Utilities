-- SAFE TO RUN TWICE: a door that already has a QC pass mark is skipped, so a
-- second run adds nothing.
--
-- Andrew 21 Dec 2026: these orders are Completed in Access but their door
-- lines were never moved past Cut, so they sat on the Finishing screen's
-- Initial Sand tab. Move them off:  5184 CIN Moots, 4395 Fadak, 4946 Whitney.
-- (5157 CIN Hamilton is left to the thread closing out that order.)
-- A QC pass mark on every door makes the server move each line to
-- Final QC Completed (forward only). These are office clean ups, not shop
-- work, so their door history rows are taken out again and the dashboard
-- day rebuilt: nobody is credited with QC on these doors.
with doors as (
  select o.access_order_id, (l->>'id')::int as line, (p->>'id')::int as panel
    from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
   where o.access_order_id in (5184, 4395, 4946)
     and o.order_status ~* 'completed'
     and coalesce(l->>'gdl', 'false') <> 'true'
), todo as (
  select d.* from doors d
   where not exists (select 1 from finish_marks m where m.panel_id = d.panel and m.state <> 'undone' and m.step = 'qc_pass')
), ins as (
  insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, note, by_id, by_name)
  select 'qc_pass', 'hand', access_order_id, line, panel, 'Office clean up: order Completed (Andrew 21 Dec)', null, 'Office (Andrew)'
    from todo
  returning id, access_order_id
), bump as (
  update finish_state set revision = revision + 1, changed_at = now() where id = 1 and exists (select 1 from ins)
  returning 1
)
select access_order_id, count(*) as doors_marked from ins group by access_order_id order by 1;

delete from door_history where src = 'finish_marks'
   and src_id in (select id::text from finish_marks where note = 'Office clean up: order Completed (Andrew 21 Dec)');
select public.door_history_kpi((now() at time zone 'America/Toronto')::date, (now() at time zone 'America/Toronto')::date);

select access_order_id, count(*) as doors_marked from finish_marks
 where note = 'Office clean up: order Completed (Andrew 21 Dec)' group by 1 order by 1;
