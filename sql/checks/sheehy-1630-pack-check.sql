-- READ ONLY check (safe to run twice, changes nothing): find Sheehy 1630,
-- the open pallet(s) it is on, its Access sticker lines and the ticks made,
-- so opening 2 can be put on its pallet through pack_mark (Andrew 23 Dec 2026).
select jsonb_build_object(
  'orders', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', d.id, 'order_ref', d.order_ref, 'customer_name', d.customer_name, 'status', d.status::text,
      'access_order_id', d.access_order_id,
      'form', jsonb_build_object('rows', coalesce(d.form->'rows', '[]'::jsonb), 'custom', d.form->'custom'),
      'access', (select jsonb_build_object('order_no', c.order_no, 'lines', c.lines) from cut_orders c where c.access_order_id = d.access_order_id),
      'pallets', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'position', po.position,
                     'closed', p.closed_at is not null, 'cleared', p.cleared_at is not null, 'packed', p.packed_at is not null,
                     'orders_on_pallet', (select count(*) from pallet_orders x where x.pallet_id = p.id),
                     'marks', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'pass', m.pass, 'row_key', m.row_key,
                                  'panel_id', m.panel_id, 'how', m.how, 'by', m.by_name, 'at', m.made_at, 'state', m.state)), '[]'::jsonb)
                                from pack_marks m where m.pallet_id = p.id and m.order_id = d.id))), '[]'::jsonb)
                   from pallet_orders po join pallets p on p.id = po.pallet_id where po.order_id = d.id)
    )), '[]'::jsonb)
    from dealer_orders d
   where (d.customer_name ilike '%sheehy%' or d.order_ref ilike '%sheehy%')),
  'andrew', (select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'role', role)) from profiles where name ilike 'andrew%')
) as result;
