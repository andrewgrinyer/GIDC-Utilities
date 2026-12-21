-- READ ONLY check, safe to run twice: changes nothing. Order 5184 was marked by mistake (order number used as id), 21 Dec 2026.
select jsonb_pretty(jsonb_build_object(
  'orders', (select jsonb_agg(jsonb_build_object('id', access_order_id, 'no', order_no, 'client', client, 'status', order_status))
               from cut_orders where access_order_id in (5184, 4395, 4946, 5157) or client ~* 'hamilton'),
  'writes', (select jsonb_agg(to_jsonb(w)) from door_status_writes w where access_order_id = 5184)
)) as found;
