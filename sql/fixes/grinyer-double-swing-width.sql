-- =====================================================================
--  GIDC · Grinyer orders: double swing width is each door's (19 Dec 2026)
--
--  SAFE TO RUN TWICE. It only halves a double swing row's width while it
--  still equals the whole opening it came with (the sold opening, or Final
--  Measure's opening); once halved it no longer matches, so a second run
--  changes nothing.
--
--  Andrew 19 Dec: on Grinyer orders made from sold Quotation Utility jobs, a
--  double swing showed 48 in the portal where it should be 24 (each door).
--  The portal row holds each door's width and doubles it on the order form;
--  sold jobs brought in the whole opening. sold-jobs-to-portal.sql now halves
--  it for new orders; this fixes the orders already made.
--  Only dealer_orders rows with fromJob = true and a Double Swing door type.
-- =====================================================================
with fixed as (
  select o.id,
         jsonb_set(o.form, '{rows}', (
           select jsonb_agg(
                    case when (r ->> 'fromJob') = 'true'
                          and coalesce(r ->> 'doorType', '') ~* 'double\s*swing|french'
                          and jsonb_typeof(r -> 'width') = 'number'
                          and (r ->> 'width')::numeric > 0
                          and (r ->> 'width')::numeric in (
                                coalesce(case when (r -> 'final' ->> 'openW') ~ '^\s*\d+(\.\d+)?\s*$' then (r -> 'final' ->> 'openW')::numeric end, -1),
                                coalesce(case when (r -> 'sold' ->> 'openW') ~ '^\s*\d+(\.\d+)?\s*$' then (r -> 'sold' ->> 'openW')::numeric end, -1),
                                coalesce(case when (r -> 'sold' ->> 'width') ~ '^\s*\d+(\.\d+)?\s*$' then (r -> 'sold' ->> 'width')::numeric end, -1))
                         then jsonb_set(r, '{width}', to_jsonb(trim_scale(round((r ->> 'width')::numeric / 2, 4))))
                         else r end
                    order by k)
             from jsonb_array_elements(o.form -> 'rows') with ordinality as x(r, k))) as form
    from public.dealer_orders o
   where jsonb_typeof(o.form -> 'rows') = 'array'
     and exists (select 1 from jsonb_array_elements(o.form -> 'rows') r
                  where (r ->> 'fromJob') = 'true' and coalesce(r ->> 'doorType', '') ~* 'double\s*swing|french')
)
update public.dealer_orders o set form = f.form
  from fixed f
 where f.id = o.id and f.form is distinct from o.form
returning o.id, o.order_ref;
