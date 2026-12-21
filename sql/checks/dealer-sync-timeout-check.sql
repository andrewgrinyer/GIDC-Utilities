-- =====================================================================
--  GIDC  ·  Why does the full dealer sync time out? (21 Dec 2026)
--  READ ONLY. Safe to run twice. Changes nothing.
--  Lists the triggers on dealer_orders, the role time limits, and the
--  live sync function's text.
-- =====================================================================
select 'trigger' as what, t.tgname as name, p.proname as detail,
       pg_get_triggerdef(t.oid) as def
  from pg_trigger t join pg_proc p on p.oid = t.tgfoid
 where t.tgrelid = 'public.dealer_orders'::regclass and not t.tgisinternal
union all
select 'role timeout', r.rolname, array_to_string(r.rolconfig, ', '), null
  from pg_roles r where r.rolname in ('service_role', 'authenticator', 'authenticated', 'postgres')
union all
select 'function', p.proname, array_to_string(p.proconfig, ', '), left(pg_get_functiondef(p.oid), 6000)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname = 'gidc_sync_dealer_orders'
union all
select 'status log rows', 'order_status_log', count(*)::text, max(at)::text
  from public.order_status_log
union all
select 'orders', 'dealer_orders', count(*)::text, max(updated_at)::text from public.dealer_orders;
