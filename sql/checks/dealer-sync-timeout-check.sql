-- =====================================================================
--  GIDC  ·  Why does the full dealer sync time out? (21 Dec 2026)
--  READ ONLY. Safe to run twice. Changes nothing.
--  Shows the live sync function text, the authenticator settings and the
--  search trigger function.
-- =====================================================================
select 'authenticator' as what, array_to_string(r.rolconfig, ' | ') as def
  from pg_roles r where r.rolname = 'authenticator'
union all
select p.proname, pg_get_functiondef(p.oid)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in ('gidc_sync_dealer_orders', 'dealer_orders_search_sync', 'dealer_orders_guard', 'dealer_orders_split_guard', 'pallet_name_lock');
