-- Read only check, safe to run twice: changes nothing.
-- Dealer orders with a 22 inch 6/8 mirror line (21 Dec 2026), whether
-- invoiced, and the saved total. Run before and after the install.
with lines as (
  select o.id, o.order_ref, o.customer_name, o.status, o.order_total, r
    from public.dealer_orders o, jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
   where coalesce(r ->> 'doorStyle', '') ilike '%mirror%'
     and coalesce(nullif(r ->> 'height', '')::numeric, 0) between 1 and 81.05
     and abs(coalesce(nullif(r ->> 'stdW', '')::numeric,
              case when coalesce(r ->> 'doorType', '') ilike '%swing%'
                     or lower(trim(coalesce(r ->> 'doorType', ''))) in ('bypass', 'barn')
                   then nullif(r ->> 'width', '')::numeric
                   else nullif(r ->> 'width', '')::numeric
                        / greatest(1, coalesce(nullif(r ->> 'qty', '')::numeric, 1)::int) end, 0) - 22) < 0.5)
select o.order_ref, o.customer_name, o.status, o.order_total, public.gidc_order_total(o.form) as now_total,
       count(*) as mirror22_lines,
       string_agg(l.r ->> 'doorStyle' || ' ' || coalesce(l.r ->> 'doorType', '') || ' w' || coalesce(l.r ->> 'width', '') ||
                  ' std' || coalesce(l.r ->> 'stdW', '') || ' h' || coalesce(l.r ->> 'height', ''), '; ') as lines,
       (select count(*) from public.dealer_invoices i where i.order_id = l.id and i.voided_at is null) as invoices
  from lines l join public.dealer_orders o on o.id = l.id
 group by o.order_ref, o.customer_name, o.status, o.order_total, o.form, l.id
 order by o.status, o.order_ref;
