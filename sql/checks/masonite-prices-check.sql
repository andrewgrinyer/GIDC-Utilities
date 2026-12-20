-- Read only check, safe to run twice: changes nothing.
-- Masonite dealer prices (Andrew 20 Dec 2026): what the price list holds,
-- and how the database works out an order total. One result set, since the
-- workflow prints only the last statement.
select 'columns' as what, null as name,
       (select string_agg(column_name || ' ' || data_type, ', ' order by ordinal_position)
          from information_schema.columns where table_schema = 'public' and table_name = 'wholesale_prices') as detail
union all
select 'style', style, count(*)::text || ' cells: ' ||
       string_agg(size_key || '=' || coalesce(price::text, 'null'), '; ' order by size_key)
  from wholesale_prices group by style
union all
select 'alias', order_style, price_style from wholesale_style_alias
union all
select 'fn', p.proname, pg_get_functiondef(p.oid)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prokind = 'f'
   and p.proname in ('gidc_order_total', 'gidc_unit_price', 'gidc_priced_solid_only')
union all
select 'trigger', event_object_table || ' ' || trigger_name, action_statement
  from information_schema.triggers where action_statement ilike '%total%' or action_statement ilike '%price%';
