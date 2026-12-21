-- READ ONLY check, safe to run twice: changes nothing.
-- Andrew 21 Dec 2026: mark Hamilton completed and shipped, and PIT Pihonsky complete.
-- Find every place those two orders show: dealer portal orders, Access order
-- copy, the shop screens (cut_orders, finish marks, pallets).
select jsonb_pretty(jsonb_build_object(
  'portal', (select jsonb_agg(to_jsonb(o) - 'form' || jsonb_build_object('rows', jsonb_array_length(coalesce(o.form->'rows','[]'::jsonb)),
                 'dealer', (select to_jsonb(d) ->> 'name' from dealers d where d.id = o.dealer_id),
                 'dealer_code', (select coalesce(to_jsonb(d) ->> 'code', to_jsonb(d) ->> 'dealer_code') from dealers d where d.id = o.dealer_id)))
               from dealer_orders o where o.customer_name ~* '(hamilton|pihonsky)' or coalesce(o.order_ref,'') ~* '(hamilton|pihonsky)'),
  'access_dealer_orders', (select jsonb_agg(to_jsonb(a)) from access_dealer_orders a
               where a.order_id in (select (to_jsonb(o)->>'access_order_id')::int from dealer_orders o
                                     where o.customer_name ~* '(hamilton|pihonsky)' and to_jsonb(o)->>'access_order_id' ~ '^\d+$')),
  'cut_orders', (select jsonb_agg(to_jsonb(c) - 'lines' || jsonb_build_object('lines', (select jsonb_agg(jsonb_build_object('line', l->>'id', 'type', l->>'type', 'gdl', l->>'gdl', 'status', l->>'status', 'panels', jsonb_array_length(coalesce(l->'panels','[]'::jsonb)))) from jsonb_array_elements(c.lines) l)))
               from cut_orders c where c.client ~* '(hamilton|pihonsky)'),
  'finish_marks', (select jsonb_agg(jsonb_build_object('order', access_order_id, 'step', step, 'state', state, 'n', n)) from
               (select m.access_order_id, m.step, m.state, count(*) n from finish_marks m
                 where m.access_order_id in (select access_order_id from cut_orders where client ~* '(hamilton|pihonsky)')
                 group by 1,2,3) x),
  'measurement_jobs', (select jsonb_agg(jsonb_build_object('id', j.id, 'customer', to_jsonb(j)->>'customer_name', 'status', to_jsonb(j)->>'status',
                 'access_status', to_jsonb(j)->>'access_status', 'access_order_no', to_jsonb(j)->>'access_order_no'))
               from jobs j where to_jsonb(j)::text ~* '(hamilton|pihonsky)' limit 20)
)) as found;
