-- Read only check, safe to run twice: changes nothing.
-- The new supply_pallet_use (Tools 3.23) worked out inline against live data, plus the counts.
with lines as (
  select po.pallet_id::text as pid, r from pallet_orders po join dealer_orders o on o.id::text = po.order_id::text
  left join lateral jsonb_array_elements(case when jsonb_typeof(o.form::jsonb -> 'rows') = 'array' then o.form::jsonb -> 'rows' else '[]'::jsonb end) r on true
), doors as (
  select pid, sum(case when r is null then 0 else greatest(1, coalesce(substring(r->>'qty' from '^\s*(\d+)')::int, 1)) end) as doors,
         sum(case when r is null then 0 else greatest(1, coalesce(substring(r->>'qty' from '^\s*(\d+)')::int, 1))
             * (coalesce(substring(r->>'height' from '^\s*(\d+(?:\.\d+)?)')::numeric, 80) + 12) end) as foam
    from lines group by pid
), packs as (
  select po.pallet_id::text as pid, min(s.packed_on) filter (where s.packed_on <= current_date) as first_packed,
         bool_and(s.packed_on > current_date) as waiting
    from pallet_orders po join dealer_orders o on o.id::text = po.order_id::text
    left join access_dealer_orders s on s.order_id = o.access_order_id group by po.pallet_id::text
), days as (
  select p.id::text as pid, p.name, p.built_on,
         case when k.first_packed is not null then greatest(p.built_on, k.first_packed) when k.waiting then null else p.built_on end as day
    from pallets p left join packs k on k.pid = p.id::text
)
select jsonb_build_object('today', current_date,
  'pallets', (select jsonb_agg(jsonb_build_object('name', y.name, 'built_on', y.built_on, 'day', y.day, 'doors', d.doors, 'foam_in', d.foam) order by y.day, y.name)
                from days y join doors d on d.pid = y.pid where y.day is not null),
  'counts', (select jsonb_agg(jsonb_build_object('item', i.shop_name, 'uses', i.uses, 'per_unit', i.per_unit, 'waste', i.waste_pct, 'qty', c.qty, 'on', c.counted_on))
               from supply_items i join lateral (select * from supply_counts c where c.item_id = i.id order by counted_on desc, created_at desc limit 1) c on true
              where i.category = 'packaging'));
