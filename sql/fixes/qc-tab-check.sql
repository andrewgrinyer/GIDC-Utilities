-- READ ONLY check, safe to run twice: changes nothing.
-- Andrew 21 Dec 2026: the doors sitting on the QC tab (Painted or Quality Hold) on the Finishing screen, with Access status.
with d as (
  select o.access_order_id, o.order_no, o.client, o.cut_date, o.order_status, l->>'id' as line, l->>'opening' as op,
         l->>'type' as type, l->>'status' as access, (p->>'id')::int as panel, p->>'position' as pos,
         finish_stage((p->>'id')::int) as stage,
         exists (select 1 from cut_scans s where s.kind = 'door' and s.panel_id = (p->>'id')::int and s.state not in ('undone','undo','error')) as scanned,
         (select m.step || ' ' || m.state || ' ' || to_char(m.made_at at time zone 'America/Toronto', 'Mon DD HH24:MI') || ' ' || coalesce(m.by_name,'')
            from finish_marks m where m.panel_id = (p->>'id')::int and m.state <> 'undone' order by m.made_at desc, m.id desc limit 1) as last_mark
    from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
   where o.order_status !~* 'cancel'
), v as (
  select * from d where access_order_id in (select access_order_id from d group by 1 having bool_or(stage >= 1) and bool_or(stage <> 6))
)
select jsonb_pretty(coalesce(jsonb_agg(to_jsonb(v) order by client, line::int, pos), '[]'::jsonb)) as found
  from v where stage in (5, 7);
