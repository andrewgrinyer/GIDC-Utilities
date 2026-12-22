-- READ ONLY, safe to run twice. Exact stock (22 Dec 2026): scans and marks (Cutting, Finishing, Packing), pallets as the Packaging list reads them, and paint (no names).
select set_config('request.jwt.claim.sub', (select id::text from profiles where role = 'admin' and active order by email limit 1), false) is not null as who;
select jsonb_build_object(
  'cut', (select jsonb_agg(jsonb_build_array(access_order_id, door_order_id, kind, part, state, (scanned_at at time zone 'America/Toronto')::date)) from cut_scans),
  'fin', (select jsonb_agg(jsonb_build_array(access_order_id, step, state, (made_at at time zone 'America/Toronto')::date)) from finish_marks),
  'pack', (select jsonb_agg(jsonb_build_array(pid, d)) from (select pallet_id as pid, min((made_at at time zone 'America/Toronto')::date) as d from pack_marks where state = 'ok' group by pallet_id) x),
  'pallet_use', supply_pallet_use((current_date - 400)),
  'pallet_ahead', supply_pallet_ahead((current_date + 27)),
  'paint_colours', (select jsonb_agg(c) from paint_colours c),
  'paint_counts', (select jsonb_agg(jsonb_build_object('id', id, 'colour', colour, 'gallons', gallons, 'counted_on', counted_on, 'created_at', created_at)) from paint_counts),
  'paint_orders', (select jsonb_agg(jsonb_build_object('id', o.id, 'colour', o.colour, 'stock_colour', o.stock_colour, 'custom', o.custom, 'status', o.status,
        'pails_5', o.pails_5, 'pails_1', o.pails_1, 'gallons', o.gallons, 'received_on', o.received_on, 'requested_at', o.requested_at,
        'paint_receipts', (select coalesce(jsonb_agg(jsonb_build_object('pails_5', r.pails_5, 'pails_1', r.pails_1, 'gallons', r.gallons, 'received_on', r.received_on)), '[]') from paint_receipts r where r.order_id = o.id)))
      from paint_orders o where o.requested_at > now() - interval '200 days'),
  'paint_lines', (select jsonb_agg(to_jsonb(l) - 'job' - 'order_no') from paint_schedule_lines l)
)::text as dump;
