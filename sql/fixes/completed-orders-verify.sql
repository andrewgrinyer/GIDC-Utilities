-- READ ONLY check, safe to run twice: changes nothing. Where the doors of the Completed clean up orders are now (Andrew 21 Dec 2026).
select jsonb_pretty(jsonb_agg(jsonb_build_object('order', o.access_order_id, 'status', o.order_status, 'line', l->>'id', 'op', l->>'opening',
  'access', l->>'status', 'panel', p->>'id', 'stage', finish_stage((p->>'id')::int),
  'marks', (select jsonb_agg(m.step || ' ' || m.state || ' ' || coalesce(m.by_name,'')) from finish_marks m where m.panel_id = (p->>'id')::int))
  order by o.access_order_id, (l->>'id')::int)) as found
  from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
 where o.access_order_id in (5184, 4395, 4946, 5157);
