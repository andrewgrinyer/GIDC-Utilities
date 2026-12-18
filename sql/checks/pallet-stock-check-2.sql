-- Read only check, safe to run twice: changes nothing.
-- Dealer orders packed or shipped since the 27 Nov count, and whether each is on a portal pallet.
select coalesce(jsonb_agg(x order by x->>'packed_on', x->>'dealer'), '[]'::jsonb) from (
  select jsonb_build_object(
    'dealer', (select d.name from dealers d where d.id = o.dealer_id),
    'order', coalesce(to_jsonb(o)->>'ref', to_jsonb(o)->>'po', o.id::text),
    'access_no', to_jsonb(o)->>'access_order_no',
    'status', o.status::text,
    'packed_on', s.packed_on,
    'shipped_at', o.shipped_at,
    'pallet', (select p.name from pallet_orders po join pallets p on p.id = po.pallet_id where po.order_id::text = o.id::text limit 1),
    'rows', jsonb_array_length(case when jsonb_typeof(o.form::jsonb -> 'rows') = 'array' then o.form::jsonb -> 'rows' else '[]'::jsonb end)) x
  from dealer_orders o
  left join access_dealer_orders s on s.order_id = o.access_order_id
  where s.packed_on >= date '2026-11-27' or o.shipped_at >= timestamptz '2026-11-27'
) q;
