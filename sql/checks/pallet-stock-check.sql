-- Read only check, safe to run twice: changes nothing.
-- Why does Packaging stock not drop when skids ship (Andrew, 17 Dec 2026)?
select jsonb_build_object(
  'today', current_date,
  'items', (select jsonb_agg(jsonb_build_object('id', i.id, 'name', i.shop_name, 'uses', i.uses, 'per_unit', i.per_unit,
      'counts', (select jsonb_agg(jsonb_build_object('qty', c.qty, 'on', c.counted_on, 'at', c.created_at, 'note', c.note) order by c.counted_on desc, c.created_at desc)
                   from (select * from supply_counts c where c.item_id = i.id order by counted_on desc, created_at desc limit 4) c),
      'receipts', (select jsonb_agg(jsonb_build_object('qty', r.qty, 'on', r.received_on)) from supply_receipts r
                     join supply_order_lines l on l.id = r.line_id where l.item_id = i.id)))
      from supply_items i where i.category = 'packaging'),
  'pallets', (select jsonb_agg(x order by x->>'built_on', x->>'name') from (
      select to_jsonb(p) || jsonb_build_object(
             'orders', (select count(*) from pallet_orders po where po.pallet_id = p.id),
             'statuses', (select jsonb_agg(o.status) from pallet_orders po join dealer_orders o on o.id::text = po.order_id::text where po.pallet_id = p.id),
             'ship', (select jsonb_agg((select jsonb_object_agg(k, v) from jsonb_each(to_jsonb(o)) e(k, v) where k ilike '%ship%' or k ilike '%status%' or k = 'updated_at')) from pallet_orders po join dealer_orders o on o.id::text = po.order_id::text where po.pallet_id = p.id)) x
        from pallets p where p.built_on >= current_date - 40 or p.closed_at >= now() - interval '40 days') q)
);
