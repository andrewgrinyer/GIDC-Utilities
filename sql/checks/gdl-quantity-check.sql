-- Read only check, safe to run twice: changes nothing.
-- Andrew 20 Dec: every GDL row on a Grinyer portal order, its quantity now,
-- and the quantity the sold job gives (ByPass = panels, BiFold = leaves).
-- Prints door numbers, types, styles and counts only: no names or prices.
with g as (
  select o.id as order_id, o.status, o.split_of is not null as split_part, o.access_order_id,
         r ->> 'opening' as opening, r ->> 'doorType' as door_type, r ->> 'doorStyle' as style,
         r ->> 'qty' as qty_now, m.job_id
    from public.dealer_orders o
    cross join lateral jsonb_array_elements(case when jsonb_typeof(o.form -> 'rows') = 'array' then o.form -> 'rows' else '[]'::jsonb end) r
    left join public.measurement_portal_orders m on m.order_id = o.id
   where (r ->> 'fromJob') = 'true' and r ->> 'productType' = 'GDL'
)
select g.*, (
  select case when o2 -> 'v' ->> 'doorType' <> 'GDL BiFold' then op ->> 'qty'
              when coalesce((op ->> 'qtyOverride')::boolean, false) and (op ->> 'qty')::int <= 2 then op ->> 'qty'
              else greatest(round((op ->> 'qty')::int / 2.0)::int, 1)::text end
    from public.jobs j,
         jsonb_array_elements(coalesce(j.data -> 'openings', '[]'::jsonb)) op,
         jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) o2
   where j.id::text = g.job_id and op ->> 'number' = g.opening
     and coalesce((o2 ->> 'include')::boolean, false) and o2 -> 'v' ->> 'productType' = 'GDL'
   limit 1) as qty_from_job
  from g
 order by g.order_id, g.opening;
