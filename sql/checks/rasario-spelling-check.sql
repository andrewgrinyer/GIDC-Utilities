-- ====================================================================
--  CHECK: WHERE THE DOOR STYLE IS SPELLED "RASARIO" OR "ROSARIO"
--  SAFE TO RUN TWICE: it only reads, and changes nothing.
-- ====================================================================
--  Andrew, 20 Dec 2026: "we should update this spelling everywhere".
--  Lists every table in the public schema with rows that mention
--  either spelling, and how many rows, so nothing is missed.
-- ====================================================================
do $$
declare t record; n_ra bigint; n_ro bigint;
begin
  create temporary table if not exists spelling_hits (tbl text, rasario bigint, rosario bigint);
  truncate spelling_hits;
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE' loop
    execute format('select count(*) filter (where to_jsonb(x)::text ilike %L),
                           count(*) filter (where to_jsonb(x)::text ilike %L) from public.%I x',
                   '%rasario%', '%rosario%', t.table_name) into n_ra, n_ro;
    if n_ra > 0 or n_ro > 0 then insert into spelling_hits values (t.table_name, n_ra, n_ro); end if;
  end loop;
end $$;
select * from spelling_hits order by tbl;

select 'wholesale_prices' as tbl, style, count(*) from public.wholesale_prices
 where style ilike '%r_sario%' group by style
union all
select 'wholesale_style_alias', order_style || ' -> ' || price_style, count(*) from public.wholesale_style_alias
 where order_style ilike '%r_sario%' or price_style ilike '%r_sario%' group by 2
union all
select 'door_inventory', style, count(*) from public.door_inventory
 where style ilike '%r_sario%' group by style;
