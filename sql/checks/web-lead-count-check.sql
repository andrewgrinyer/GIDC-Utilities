-- Read only check: kpi_periods / kpi_targets constraints and triggers (22 Dec 2026). Safe to run twice; changes nothing.
select json_build_object(
  'constraints', (select json_agg(conrelid::regclass||' '||conname||': '||pg_get_constraintdef(oid)) from pg_constraint where conrelid in ('public.kpi_periods'::regclass,'public.kpi_targets'::regclass)),
  'triggers', (select json_agg(tgrelid::regclass||' '||tgname||': '||pg_get_triggerdef(oid)) from pg_trigger where not tgisinternal and tgrelid in ('public.kpi_periods'::regclass,'public.kpi_targets'::regclass)),
  'target_cols', (select json_agg(column_name||' '||data_type) from information_schema.columns where table_schema='public' and table_name='kpi_targets'),
  'view_opts', (select json_agg(relname||' '||coalesce(array_to_string(reloptions,','),'')||' acl '||coalesce(relacl::text,'')) from pg_class where relname in ('kpi_values','kpi_split','kpi_periods','kpi_targets'))
) as result;
