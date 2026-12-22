-- READ ONLY, safe to run twice. Exact stock (22 Dec 2026): the Order Supplies lists as the page reads them (no names), to compare old and new stock numbers.
select jsonb_build_object(
  'cats', (select jsonb_agg(c) from supply_categories c),
  'suppliers', (select jsonb_agg(jsonb_build_object('id', id, 'name', name)) from supply_suppliers),
  'items', (select jsonb_agg(i) from supply_items i),
  'counts', (select jsonb_agg(jsonb_build_object('id', id, 'item_id', item_id, 'qty', qty, 'counted_on', counted_on, 'created_at', created_at)) from supply_counts),
  'orders', (select jsonb_agg(jsonb_build_object('id', o.id, 'category', o.category, 'po_no', o.po_no, 'supplier_id', o.supplier_id, 'status', o.status,
       'requested_at', o.requested_at, 'received_on', o.received_on,
       'supply_order_lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'item_id', l.item_id, 'shop_name', l.shop_name, 'unit', l.unit, 'qty', l.qty,
            'supply_receipts', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'qty', r.qty, 'received_on', r.received_on)), '[]') from supply_receipts r where r.line_id = l.id))), '[]')
          from supply_order_lines l where l.order_id = o.id)))
     from supply_orders o where o.requested_at > now() - interval '200 days')
)::text as dump;
