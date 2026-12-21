-- READ ONLY check, safe to run twice: changes nothing. Did the server write Final Sanded into Access (Andrew 21 Dec 2026)?
select jsonb_pretty(jsonb_build_object(
  'marks', (select jsonb_agg(jsonb_build_object('order', access_order_id, 'state', state, 'n', n)) from
            (select access_order_id, state, count(*) n from finish_marks where note = 'Office: Andrew asked 21 Dec' group by 1, 2) x),
  'writes', (select jsonb_agg(jsonb_build_object('order', access_order_id, 'line', door_order_id, 'status', status_id, 'old', old_status, 'at', written_at))
               from door_status_writes where access_order_id in (5167, 5218, 5189, 5124, 5196, 5232)),
  'sync_sees', (select jsonb_agg(jsonb_build_object('order', o.access_order_id, 'line', l->>'id', 'status', l->>'status'))
               from cut_orders o, jsonb_array_elements(o.lines) l where o.access_order_id in (5167, 5218, 5189, 5124, 5196, 5232))
)) as found;
