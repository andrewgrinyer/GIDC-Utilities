-- SAFE TO RUN TWICE: a door that already has a QC Passed mark is skipped,
-- so a second run adds nothing.
--
-- Andrew 21 Dec 2026: "mark CIN Hamilton as completed and shipped, it can be
-- marked as done, I was using it to test the process. PIT Pihonsky can also
-- be marked complete."
--   5157 CIN Hamilton (access order id 5159)   4964 PIT Pihonsky (4966)
-- Both are already Shipped on the dealer portal and Completed in Access, but
-- their door lines stopped part way (Primed, Order Pending...), so they still
-- show on the Finishing screen. This adds a QC Passed mark on every door, the
-- same as the QC tab would. The server program then moves each line to Final
-- QC Completed in Access, forward only, and both orders drop off Finishing.
-- Neither order has a GDL line.
with doors as (
  select o.access_order_id, (l->>'id')::int as line, (p->>'id')::int as panel
    from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
   where o.access_order_id in (5159, 4966)
     and coalesce(l->>'gdl', 'false') <> 'true'
), todo as (
  select d.* from doors d
   where not exists (select 1 from finish_marks m
                      where m.panel_id = d.panel and m.state <> 'undone' and m.step = 'qc_pass')
), ins as (
  insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, note, by_id, by_name)
  select 'qc_pass', 'hand', access_order_id, line, panel, 'Office: Andrew asked 21 Dec, order done', null, 'Office (Andrew)'
    from todo
  returning access_order_id
), bump as (
  update finish_state set revision = revision + 1, changed_at = now() where id = 1 and exists (select 1 from ins)
  returning 1
)
select access_order_id, count(*) as doors_marked from ins group by access_order_id order by 1;
