-- SAFE TO RUN TWICE: marks already taken back, and doors that already have a
-- Paint mark or any later one, are skipped, so a second run adds nothing.
--
-- Andrew 21 Dec 2026: "Need to move leslaw to painted. Camacho to painted."
-- Targeted by ACCESS ORDER ID and checked against the client name, so a wrong
-- id marks nothing:
--   5071 Cichon (no 5069)   5078 Camacho (no 5076)
-- Cichon was moved to QC passed this morning (qc-tab-to-passed.sql). Those
-- office marks are taken back, the same as Undo on the screen, and the server
-- puts each line back to what Access had before: Painted. Door 4 (Order
-- Pending, no marks) gets a Paint mark. Camacho (4 doors at Cut) gets a Paint
-- mark on every door. The server then moves the lines to Painted in Access.
-- This morning's QC pass kept no door history, so its take back keeps none.
update finish_marks m set state = 'undone', undone_at = now()
  from cut_orders o
 where m.access_order_id = 5071 and o.access_order_id = 5071 and o.client ~* 'cichon'
   and m.step = 'qc_pass' and m.state <> 'undone'
   and m.note = 'Office: QC tab moved to passed (Andrew 21 Dec)';

delete from door_history where src = 'finish_marks'
   and src_id in (select id::text from finish_marks where access_order_id = 5071
                     and note = 'Office: QC tab moved to passed (Andrew 21 Dec)');

with want(id, name) as (values (5071, 'cichon'), (5078, 'camacho')),
doors as (
  select o.access_order_id, (l->>'id')::int as line, (p->>'id')::int as panel, l->>'status' as access
    from want w join cut_orders o on o.access_order_id = w.id and o.client ~* w.name,
         jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
   where coalesce(l->>'gdl', 'false') <> 'true'
)
insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, note, by_id, by_name)
select 'paint', 'hand', access_order_id, line, panel, 'Office: moved to painted (Andrew 21 Dec)', null, 'Office (Andrew)'
  from doors d
 where finish_access_stage(d.access) < 5
   and not exists (select 1 from finish_marks m where m.panel_id = d.panel and m.state <> 'undone'
                      and m.step in ('paint','qc_pass','qc_repaint','qc_hold'));

update finish_state set revision = revision + 1, changed_at = now() where id = 1;
select public.door_history_kpi((now() at time zone 'America/Toronto')::date, (now() at time zone 'America/Toronto')::date);

select access_order_id, step, state, count(*) as doors from finish_marks
 where access_order_id in (5071, 5078) group by 1, 2, 3 order by 1, 2, 3;
