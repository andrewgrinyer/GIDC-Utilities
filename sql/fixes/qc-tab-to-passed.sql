-- SAFE TO RUN TWICE: a door that already has a QC pass mark is skipped, so a
-- second run adds nothing.
--
-- Andrew 21 Dec 2026: "they should all be moved to qc passed": every door on
-- the Finishing QC tab (all at Painted in Access) goes to Final QC Completed.
-- Targeted by ACCESS ORDER ID and checked against the client name, so a wrong
-- id marks nothing:
--   5071 Cichon (no 5069)        5182 CIN Byers (no 5180)   5275 CIN Junker (no 5273)
--   5160 CIN Miller (no 5158)    5241 CIN Scherzinger (5239) 5242 CIN Sims (5240)
--   5171 CIN Wendland (no 5169)
-- Office clean up: no door history kept, nobody gets QC credit.
with want(id, name) as (values (5071, 'cichon'), (5182, 'byers'), (5275, 'junker'), (5160, 'miller'),
                               (5241, 'scherzinger'), (5242, 'sims'), (5171, 'wendland')),
doors as (
  select o.access_order_id, (l->>'id')::int as line, (p->>'id')::int as panel
    from want w join cut_orders o on o.access_order_id = w.id and o.client ~* w.name,
         jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
   where coalesce(l->>'gdl', 'false') <> 'true'
     and finish_stage((p->>'id')::int) = 5
), todo as (
  select d.* from doors d
   where not exists (select 1 from finish_marks m where m.panel_id = d.panel and m.state <> 'undone' and m.step = 'qc_pass')
)
insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, note, by_id, by_name)
select 'qc_pass', 'hand', access_order_id, line, panel, 'Office: QC tab moved to passed (Andrew 21 Dec)', null, 'Office (Andrew)'
  from todo;

update finish_state set revision = revision + 1, changed_at = now() where id = 1;
delete from door_history where src = 'finish_marks'
   and src_id in (select id::text from finish_marks where note = 'Office: QC tab moved to passed (Andrew 21 Dec)');
select public.door_history_kpi((now() at time zone 'America/Toronto')::date, (now() at time zone 'America/Toronto')::date);

select m.access_order_id, o.client, m.state, count(*) as doors
  from finish_marks m join cut_orders o using (access_order_id)
 where m.note = 'Office: QC tab moved to passed (Andrew 21 Dec)' group by 1, 2, 3 order by 1;
