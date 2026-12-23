-- =====================================================================
--  GIDC · Grinyer orders: a GDL set's quantity is its doors (20 Dec 2026)
--
--  SAFE TO RUN TWICE. It only changes a GDL row whose quantity is still the
--  1 it arrived with, and only to the count the sold job gives; once set it
--  is no longer 1 (or already right), so a second run changes nothing.
--
--  Andrew 20 Dec: Access holds a GDL line's Quantity of Doors like any
--  bypass or bifold: ByPass = panels in the set (2, 3, 4), BiFold = leaves
--  (1 or 2). The Quotation Utility sent 1 (it prices a GDL set as one), so
--  Grinyer orders made from sold jobs say 1. Quotation Utility 2.99.22 and
--  sold-jobs-to-portal.sql now send the real count; this fixes the orders
--  already made. Run sold-jobs-to-portal.sql first (it adds the helper).
--  Only dealer_orders rows with fromJob = true and Product Type GDL.
-- =====================================================================
with fixed as (
  select o.id,
         jsonb_set(o.form, '{rows}', (
           select jsonb_agg(
                    case when (r ->> 'fromJob') = 'true'
                          and r ->> 'productType' = 'GDL'
                          and (r ->> 'qty') = '1'
                          and q.g ? (r ->> 'opening')
                          and (q.g ->> (r ->> 'opening')) <> '1'
                         then jsonb_set(r, '{qty}', q.g -> (r ->> 'opening'))
                         else r end
                    order by k)
             from jsonb_array_elements(o.form -> 'rows') with ordinality as x(r, k))) as form
    from public.dealer_orders o
    join public.measurement_portal_orders m on m.order_id = o.id
    join public.jobs j on j.id::text = m.job_id
    cross join lateral (select public.gidc_job_gdl_qty(j.data) as g) q
   where jsonb_typeof(o.form -> 'rows') = 'array'
     and exists (select 1 from jsonb_array_elements(o.form -> 'rows') r
                  where (r ->> 'fromJob') = 'true' and r ->> 'productType' = 'GDL')
)
update public.dealer_orders o set form = f.form
  from fixed f
 where f.id = o.id and f.form is distinct from o.form
returning o.id, o.order_ref;
