-- READ ONLY check, safe to run twice: changes nothing.
-- Andrew 21 Dec 2026: "Cichon and Camacho to Painted". Where is every door now?
select jsonb_pretty(jsonb_build_object(
 'orders', (select jsonb_agg(jsonb_build_object('id', o.access_order_id, 'no', o.order_no, 'which', substring(lower(o.client) from '(cichon|camacho)'), 'cut', o.cut_date, 'status', o.order_status)) from cut_orders o where o.client ~* '(cichon|camacho)'),
 'doors', (select jsonb_agg(jsonb_build_object('id', o.access_order_id, 'line', l->>'id', 'op', l->>'opening', 'type', l->>'type', 'gdl', l->>'gdl', 'access', l->>'status',
     'panel', p->>'id', 'stage', finish_stage((p->>'id')::int),
     'marks', (select string_agg(m.step || ':' || m.state || ':' || to_char(m.made_at at time zone 'America/Toronto','DD HH24:MI') || ':' || coalesce(m.by_name,''), ' | ' order by m.made_at) from finish_marks m where m.panel_id = (p->>'id')::int)) order by (l->>'id')::int)
   from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p where o.client ~* '(cichon|camacho)'),
 'writes', (select jsonb_agg(jsonb_build_object('line', w.door_order_id, 'status', w.status_id, 'old', w.old_status, 'at', w.written_at)) from door_status_writes w where w.access_order_id in (select access_order_id from cut_orders where client ~* '(cichon|camacho)'))
)) as found;
