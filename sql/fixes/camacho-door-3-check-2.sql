-- READ ONLY check, safe to run twice: changes nothing.
-- Andrew 22 Dec 2026, Camacho door 3: is there any other Camacho order anywhere
-- (portal orders, Access order copies, measurement jobs, change orders)?
select jsonb_pretty(jsonb_build_object(
  'portal', (select jsonb_agg(jsonb_build_object('id', d.id, 'customer', d.customer_name, 'access_order_id', to_jsonb(d)->>'access_order_id',
               'access_order_no', to_jsonb(d)->>'access_order_no', 'status', to_jsonb(d)->>'status', 'rows', jsonb_array_length(coalesce(d.form->'rows','[]'::jsonb))))
             from dealer_orders d where to_jsonb(d)::text ~* 'camacho'),
  'access_dealer_orders', (select jsonb_agg(to_jsonb(a) - 'lines') from access_dealer_orders a where to_jsonb(a)::text ~* 'camacho'),
  'jobs', (select jsonb_agg(jsonb_build_object('id', j.id, 'customer', to_jsonb(j)->>'customer_name', 'status', to_jsonb(j)->>'status',
             'access_order_no', to_jsonb(j)->>'access_order_no')) from jobs j where to_jsonb(j)::text ~* 'camacho'),
  'cut_orders_any', (select jsonb_agg(jsonb_build_object('id', access_order_id, 'no', order_no, 'client', client)) from cut_orders where to_jsonb(cut_orders)::text ~* 'camacho')
)) as found;
