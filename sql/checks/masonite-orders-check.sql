-- Read only check, safe to run twice: changes nothing.
-- Masonite S/O (portal 2.44): dealer orders that carry a Masonite line, with
-- the total stored on them and the total the database works out now.
-- Before the install the two agree; after it, now_total leaves Masonite out.
with m(st) as (values ('lincolnpark'),('logan'),('winslow'),('berkley'),('melrose'),('2panel'),
                      ('riverside'),('cheyenne'),('2panelromansmooth'),('livingston'),('2panelarchtop'))
select o.order_ref, o.customer_name, o.status, o.order_total as stored_total,
       public.gidc_order_total(o.form) as now_total,
       (select count(*) from jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
         where public.gidc_pnorm(r ->> 'doorStyle') in (select st from m)) as masonite_lines,
       (select count(*) from public.dealer_invoices i where i.order_id = o.id and i.voided_at is null) as invoices,
       (select public.gidc_unit_price('Lincoln Park', '1.375 Hollow', 'Single Swing', 80)) as lincoln_park_hollow_unit,
       (select public.gidc_unit_price('Kingston', '1.375 Hollow', 'Single Swing', 80)) as kingston_hollow_unit
  from public.dealer_orders o
 where exists (select 1 from jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
                where public.gidc_pnorm(r ->> 'doorStyle') in (select st from m))
 order by o.created_at desc;
