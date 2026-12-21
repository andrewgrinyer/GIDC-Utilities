-- =====================================================================
--  GIDC  ·  Access status map and portal statuses (21 Dec 2026)
--  READ ONLY. Safe to run twice. Changes nothing.
-- =====================================================================
select 'map' as what, m.order_status_id::text as id, m.access_name as name, m.portal_status::text as portal
  from public.access_status_map m
union all
select 'enum', e.enumsortorder::text, e.enumlabel, null
  from pg_enum e where e.enumtypid = 'public.order_status'::regtype
union all
select 'staging ids', a.order_status_id::text, count(*)::text, null
  from public.access_dealer_orders a group by a.order_status_id
union all
select 'staging newest', max(a.order_id)::text, count(*)::text, null from public.access_dealer_orders a
order by 1, 2;
