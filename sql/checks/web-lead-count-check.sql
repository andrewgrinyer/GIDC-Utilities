-- Read only check: period table, targets, odd figures (22 Dec 2026). Safe to run twice; changes nothing.
select json_build_object(
  'period_cols', (select json_agg(json_build_object('c',column_name,'t',data_type,'d',column_default)) from information_schema.columns where table_schema='public' and table_name='kpi_periods'),
  'period_count', (select json_build_object('n',count(*),'min',min(period_start),'max',max(period_end)) from kpi_periods),
  'period_deps', (select json_agg(distinct dependent_view.relname) from pg_depend d join pg_rewrite r on r.oid=d.objid join pg_class dependent_view on dependent_view.oid=r.ev_class join pg_class src on src.oid=d.refobjid where src.relname='kpi_periods'),
  'fks', (select json_agg(conname||' '||conrelid::regclass) from pg_constraint where confrelid='public.kpi_periods'::regclass),
  'funcs_using', (select json_agg(proname) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and prosrc ilike '%kpi_periods%'),
  'policies', (select json_agg(policyname||': '||cmd||' '||coalesce(qual,'')) from pg_policies where tablename in ('kpi_periods','kpi_targets')),
  'targets', (select json_agg(t order by t.metric, t.period_start) from (select metric, period_start, weekly, monthly, floor_value, ceiling_value from kpi_targets) t),
  'cut_paint_days', (select json_agg(x order by x.on_date) from (select on_date, metric, sum(value) v, string_agg(distinct coalesce(entered_by,''),',') who from kpi_daily where metric in ('doors_cut','doors_painted') and on_date >= '2026-09-25' group by 1,2) x),
  'installs_edge', (select json_agg(x order by x.on_date) from (select on_date, metric, value from kpi_daily where metric in ('installs','installed_value') and on_date between '2026-09-24' and '2026-10-12') x),
  'installs_sep_by_period', (select json_agg(x) from (select p.name, sum(d.value) v from kpi_daily d join kpi_periods p on d.on_date between p.period_start and p.period_end where d.metric='installs' and p.period_start between '2026-05-01' and '2026-12-31' group by p.name, p.period_start order by p.period_start) x)
) as result;
