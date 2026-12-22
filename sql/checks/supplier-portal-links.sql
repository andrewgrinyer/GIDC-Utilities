-- READ ONLY: how many open Access door orders have a dealer portal order. Safe to run twice: it only reads.
select jsonb_build_object(
  'open_orders', (select count(*) from public.sup_access where not received),
  'with_portal', (select count(*) from public.sup_access a where not received and public.sup_portal_links() ? a.order_no),
  'without_portal', (select jsonb_agg(po order by po) from public.sup_access a where not received and not (public.sup_portal_links() ? a.order_no))
) as result;
