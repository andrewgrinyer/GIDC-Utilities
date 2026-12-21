-- READ ONLY check, safe to run twice: changes nothing. Which SFD Benech order is in the shop (Andrew 21 Dec 2026).
select jsonb_pretty(jsonb_build_object(
  'portal', (select jsonb_agg(jsonb_build_object('id', id, 'access', access_order_id, 'status', status, 'po', po_number, 'name', customer_name, 'created', created_at)) from dealer_orders where (coalesce(customer_name,'') || ' ' || coalesce(po_number,'')) ~* 'benech'),
  'cut', (select jsonb_agg(jsonb_build_object('order', access_order_id, 'no', order_no, 'client', client, 'cut', cut_date, 'status', order_status, 'lines', jsonb_array_length(lines))) from cut_orders where client ~* 'benech')
)) as found;
