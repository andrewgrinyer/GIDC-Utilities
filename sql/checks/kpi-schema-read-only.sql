-- READ ONLY. Safe to run twice. Shows the dashboard tables' columns,
-- constraints and the metric list, so door status metrics can be added.
select json_build_object(
 'cols', (select json_agg(json_build_object('t',table_name,'c',column_name,'type',data_type,'null',is_nullable,'def',column_default) order by table_name, ordinal_position)
          from information_schema.columns where table_schema='public' and table_name in ('kpi_metrics','kpi_daily','kpi_targets')),
 'cons', (select json_agg(json_build_object('t',conrelid::regclass::text,'n',conname,'d',pg_get_constraintdef(oid)))
          from pg_constraint where conrelid::regclass::text in ('kpi_metrics','kpi_daily','public.kpi_metrics','public.kpi_daily')),
 'views', (select json_agg(json_build_object('v',viewname,'def',left(definition,3000))) from pg_views where schemaname='public' and viewname in ('kpi_values','kpi_split','kpi_feed_health')),
 'metrics', (select json_agg(m order by section, sort) from kpi_metrics m),
 'trig', (select json_agg(json_build_object('t',event_object_table,'n',trigger_name)) from information_schema.triggers where event_object_table in ('kpi_daily','kpi_metrics')),
 'may_read', (select pg_get_functiondef('public.kpi_may_read'::regproc)),
 'cut_scans_n', (select count(*) from cut_scans), 'finish_n', (select count(*) from finish_marks), 'pack_n', (select count(*) from pack_marks), 'miscut_n', (select count(*) from cut_miscuts),
 'profile_cols', (select json_agg(column_name) from information_schema.columns where table_schema='public' and table_name='profiles')
) as result;
