-- Safe to run twice. Run AFTER file 1 (sold-jobs-to-portal.sql, which holds
-- gidc_fill_portal_styles). Andrew 10 Dec 2026: the door style from the sales
-- contract did not come over to the portal order.
-- Fills ONLY a blank door style on orders made from the Quotation Utility,
-- from the job's line with the same door number. Never changes a style that
-- is there, never renumbers, never adds or removes a door. Shipped orders
-- are left alone. The hourly sync now does the same by itself.
with before as (
  select m.order_id, o.order_ref,
         (select count(*) from jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
           where coalesce(r ->> 'doorStyle', '') = '') as blank_before
    from public.measurement_portal_orders m
    join public.dealer_orders o on o.id = m.order_id
   where o.status::text <> 'shipped'
), done as (
  select b.*, public.gidc_fill_portal_styles(b.order_id) as filled from before b
)
select order_ref as "order",
       blank_before as "doors with no style",
       filled as "styles filled now",
       case when blank_before = 0 then 'already had every style'
            when filled = blank_before then 'every style filled'
            when filled = 0 then 'the job has no style for these doors either (pick it in the Quotation Utility)'
            else 'some filled, the rest have no style on the job either' end as "result"
  from done
 order by order_ref;
