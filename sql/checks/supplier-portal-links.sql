-- READ ONLY: how many open Access door orders have a dealer portal order (by Access link). Safe to run twice: it only reads.
with l as (
  select a.order_no, a.po, a.received, exists (select 1 from public.dealer_orders d
     where (d.access_order_id is not null and d.access_order_id::text = a.order_id::text)
        or (coalesce(d.access_order_no, '') <> '' and btrim(d.access_order_no) = a.order_no)) as linked
  from public.sup_access a)
select jsonb_build_object(
  'open_orders', (select count(*) from l where not received),
  'with_portal', (select count(*) from l where not received and linked),
  'without_portal', (select jsonb_agg(po order by po) from l where not received and not linked)
) as result;
