-- SAFE TO RUN TWICE: a door that already has a Final Sand mark (or any later
-- Finishing mark) is skipped, so a second run adds nothing.
--
-- Andrew 21 Dec 2026: move these orders to Final Sanded; never touch GDL doors.
--   5167 Brussaart, Gerry   5218 Caruso, Angela   5189 Coulson, Brian
--   5124 Dalton, Mike       5196 King, Doug       5232 Quinn Remake, Darryl
-- (SFD Benech left out until Andrew says which order.)
-- This adds a Final Sand mark on every door of each non GDL line, the same as
-- the Finishing screen would. The server program then moves each line to
-- Final Sanded in Access, forward only (it never moves a line back).
with doors as (
  select o.access_order_id, (l->>'id')::int as line, (p->>'id')::int as panel
    from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
   where o.access_order_id in (5167, 5218, 5189, 5124, 5196, 5232)
     and coalesce(l->>'gdl', 'false') <> 'true'
), todo as (
  select d.* from doors d
   where not exists (select 1 from finish_marks m
                      where m.panel_id = d.panel and m.state <> 'undone'
                        and m.step in ('final_sand','paint','qc_pass','qc_repaint','qc_hold'))
), ins as (
  insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, note, by_id, by_name)
  select 'final_sand', 'hand', access_order_id, line, panel, 'Office: Andrew asked 21 Dec', null, 'Office (Andrew)'
    from todo
  returning access_order_id
), bump as (
  update finish_state set revision = revision + 1, changed_at = now() where id = 1 and exists (select 1 from ins)
  returning 1
)
select access_order_id, count(*) as doors_marked from ins group by access_order_id order by 1;
