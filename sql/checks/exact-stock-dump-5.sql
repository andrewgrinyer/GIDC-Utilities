-- READ ONLY, safe to run twice. Exact stock (22 Dec 2026): paint colours, counts, orders and the paint schedule (no names).
select jsonb_build_object(
  'paint_colours', (select jsonb_agg(c) from paint_colours c),
  'paint_counts', (select jsonb_agg(jsonb_build_object('id', id, 'colour', colour, 'gallons', gallons, 'counted_on', counted_on, 'created_at', created_at)) from paint_counts),
  'paint_orders', (select jsonb_agg(jsonb_build_object('id', o.id, 'colour', o.colour, 'stock_colour', o.stock_colour, 'custom', o.custom, 'status', o.status,
        'pails_5', o.pails_5, 'pails_1', o.pails_1, 'gallons', o.gallons, 'received_on', o.received_on, 'requested_at', o.requested_at,
        'paint_receipts', (select coalesce(jsonb_agg(jsonb_build_object('pails_5', r.pails_5, 'pails_1', r.pails_1, 'gallons', r.gallons, 'received_on', r.received_on)), '[]') from paint_receipts r where r.order_id = o.id)))
      from paint_orders o where o.requested_at > now() - interval '200 days'),
  'paint_lines', (select jsonb_agg(jsonb_build_array(access_order_id, colour, kind, doors, prime_on, paint_on)) from paint_schedule_lines l)
)::text as dump;
