-- READ ONLY check, safe to run twice: changes nothing. Did CIN Hamilton and
-- PIT Pihonsky reach QC Passed on every door, and did Access follow (21 Dec 2026)?
select jsonb_pretty(jsonb_build_object(
  'doors_without_qc_pass', (select jsonb_agg(jsonb_build_object('order', o.access_order_id, 'line', l->>'id', 'panel', p->>'id'))
      from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels','[]'::jsonb)) p
     where o.access_order_id in (5159, 4966)
       and not exists (select 1 from finish_marks m where m.panel_id = (p->>'id')::int and m.state <> 'undone' and m.step = 'qc_pass')),
  'new_marks', (select jsonb_agg(jsonb_build_object('order', access_order_id, 'state', state, 'n', n)) from
      (select access_order_id, state, count(*) n from finish_marks where note = 'Office: Andrew asked 21 Dec, order done' group by 1, 2) x),
  'writes', (select jsonb_agg(jsonb_build_object('order', access_order_id, 'line', door_order_id, 'status', status_id, 'old', old_status, 'at', written_at))
      from door_status_writes where access_order_id in (5159, 4966) and written_at > now() - interval '1 hour'),
  'sync_sees', (select jsonb_agg(jsonb_build_object('order', o.access_order_id, 'line', l->>'id', 'status', l->>'status', 'panels', jsonb_array_length(coalesce(l->'panels','[]'::jsonb))))
      from cut_orders o, jsonb_array_elements(o.lines) l where o.access_order_id in (5159, 4966))
)) as found;
