-- Read only check: how dashboard periods and targets are built (22 Dec 2026). Safe to run twice; changes nothing.
select json_build_object(
  'views', (select json_agg(json_build_object('name', c.relname, 'kind', c.relkind, 'def', case when c.relkind in ('v','m') then pg_get_viewdef(c.oid) end)) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname like 'kpi%'),
  'funcs', (select json_agg(json_build_object('name', p.proname, 'def', left(pg_get_functiondef(p.oid), 6000))) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and (p.proname like 'kpi%' or p.proname like '%period%')),
  'metrics', (select json_agg(m) from (select * from kpi_metrics where active order by section, sort) m),
  'targets_sample', (select json_agg(t) from (select * from kpi_targets order by period_start desc limit 8) t),
  'daily_sources', (select json_agg(s) from (select metric, source, entered_by, count(*) n, min(on_date) first, max(on_date) last from kpi_daily group by 1,2,3 order by 1) s)
) as result;
