-- READ ONLY check, safe to run twice: changes nothing. Which SFD Benech order is in the shop (Andrew 21 Dec 2026).
select jsonb_pretty(jsonb_build_object(
  'portal', (select jsonb_agg(to_jsonb(d) - 'form' - 'files') from dealer_orders d where to_jsonb(d)::text ~* 'benech'),
  'cut', (select jsonb_agg(jsonb_build_object('order', access_order_id, 'no', order_no, 'client', client, 'cut', cut_date, 'status', order_status, 'lines', jsonb_array_length(lines))) from cut_orders where client ~* 'benech')
)) as found;
