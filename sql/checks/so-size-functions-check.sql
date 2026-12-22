-- Read only check, safe to run twice: changes nothing.
-- Live definitions before the 22 inch mirror S/O change (21 Dec 2026).
select p.proname as name, pg_get_functiondef(p.oid) as def
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prokind = 'f'
   and p.proname in ('gidc_order_total', 'gidc_unit_price', 'gidc_height_key', 'gidc_core_key', 'gidc_pnorm')
union all
select 'mirror rows', string_agg(style || ' ' || size_key || '=' || coalesce(price::text,'null'), '; ')
  from public.wholesale_prices where style ilike '%mirror%';
