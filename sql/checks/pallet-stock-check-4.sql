-- Read only check, safe to run twice: changes nothing.
-- When were the orders put on the pallets made 26 Nov (Andrew 17 Dec: pallets are never reused)?
select jsonb_agg(jsonb_build_object('pallet', p.name, 'made', p.created_at, 'link', to_jsonb(po), 'order', to_jsonb(o)->>'access_order_no', 'status', o.status::text, 'packed_on', s.packed_on, 'shipped_at', o.shipped_at, 'order_updated', o.updated_at) order by p.name, s.packed_on)
  from pallets p join pallet_orders po on po.pallet_id = p.id join dealer_orders o on o.id::text = po.order_id::text
  left join access_dealer_orders s on s.order_id = o.access_order_id
 where p.name in ('CDC 1126-1', 'SFD 1126-1', 'CIN 1126-1', 'PIT 1125-1');
