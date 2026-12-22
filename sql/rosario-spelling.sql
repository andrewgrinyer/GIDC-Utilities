-- ====================================================================
--  RASARIO -> ROSARIO IN SUPABASE
--  SAFE TO RUN TWICE: a second run finds nothing left to change.
-- ====================================================================
--  Andrew, 20 Dec 2026: Rosario is the right spelling, Rasario was a
--  typo; fix it everywhere.
--    wholesale_prices       the dealer price list rows
--    wholesale_style_alias  "Rosario -> Rasario" becomes
--                           "Rasario -> Rosario", so an old order file
--                           that still says Rasario still finds its price
--    door_inventory         the shelf doors
--  cut_orders and recv_orders copy Access; they change by themselves on
--  the next sync once Access says Rosario.
-- ====================================================================
begin;
update public.wholesale_prices set style = 'Rosario' where style = 'Rasario';
update public.wholesale_style_alias set order_style = 'Rasario', price_style = 'Rosario'
 where order_style = 'Rosario' and price_style = 'Rasario';
update public.wholesale_style_alias set price_style = 'Rosario' where price_style = 'Rasario';
update public.door_inventory set style = 'Rosario' where style = 'Rasario';
commit;

select 'wholesale_prices' as tbl, style, count(*) from public.wholesale_prices where style ilike '%r_sario%' group by style
union all
select 'wholesale_style_alias', order_style || ' -> ' || price_style, count(*) from public.wholesale_style_alias
 where order_style ilike '%r_sario%' or price_style ilike '%r_sario%' group by 2
union all
select 'door_inventory', style, count(*) from public.door_inventory where style ilike '%r_sario%' group by style;
