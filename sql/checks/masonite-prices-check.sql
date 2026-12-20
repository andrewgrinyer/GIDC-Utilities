-- Read only check, safe to run twice: changes nothing.
-- Masonite dealer prices (Andrew 20 Dec 2026): what the price list holds,
-- and how the database works out an order total.
select 'columns' as what, string_agg(column_name || ' ' || data_type, ', ' order by ordinal_position) as detail
  from information_schema.columns where table_schema = 'public' and table_name = 'wholesale_prices';
select 'style' as what, style, count(*) as cells, min(price) as lo, max(price) as hi,
       string_agg(size_key || '=' || coalesce(price::text, 'null'), '; ' order by size_key) as prices
  from wholesale_prices group by style order by style;
select 'alias' as what, order_style, price_style from wholesale_style_alias order by 2, 1;
select 'fn' as what, p.proname, pg_get_functiondef(p.oid) as def
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and (p.proname ilike '%order_total%' or pg_get_functiondef(p.oid) ilike '%wholesale_prices%')
   and p.prokind = 'f';
select 'trigger' as what, event_object_table, trigger_name, action_statement
  from information_schema.triggers where action_statement ilike '%total%';
