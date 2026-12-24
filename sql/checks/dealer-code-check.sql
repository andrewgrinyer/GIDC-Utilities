-- Read only check, safe to run twice: changes nothing.
-- Orders whose Dealer ID box is not their dealer's code (Andrew 20 Dec 2026, order "Marni").
select jsonb_build_object(
  'dealers', (select jsonb_agg(jsonb_build_object('slug', d.slug, 'name', d.name) order by d.slug) from public.dealers d),
  'details', (select jsonb_agg(a.dealer_code order by a.dealer_code) from public.access_dealer_details a),
  'odd_orders', (select jsonb_agg(jsonb_build_object('order', o.id, 'ref', regexp_replace(coalesce(o.order_ref, ''), '[a-z]', 'x', 'g'),
                   'box', o.customer_name, 'dealer', d.slug, 'status', o.status, 'created', o.created_at) order by o.created_at desc)
                 from public.dealer_orders o join public.dealers d on d.id = o.dealer_id
                 where upper(coalesce(o.customer_name, '')) <> upper(coalesce(d.slug, '')) and o.created_at > now() - interval '60 days')
) as result;
