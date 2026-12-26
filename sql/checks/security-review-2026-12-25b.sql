-- Security review 25 Dec 2026, part 2: READ ONLY check, safe to run twice.
-- Changes nothing. Rule text and function headers only, no customer data.
select jsonb_build_object(
  'jobs_policies', (select jsonb_agg(jsonb_build_object('name', policyname, 'cmd', cmd, 'permissive', permissive,
                      'roles', roles, 'using', qual, 'check', with_check) order by policyname)
                    from pg_policies where schemaname = 'public' and tablename = 'jobs'),
  'jobs_rows', (select count(*) from public.jobs),
  'jobs_grants_authenticated', (select jsonb_build_object('select', has_table_privilege('authenticated', 'public.jobs', 'select'),
                      'update', has_table_privilege('authenticated', 'public.jobs', 'update'),
                      'delete', has_table_privilege('authenticated', 'public.jobs', 'delete'))),
  'jobs_triggers', (select jsonb_agg(t.tgname order by t.tgname) from pg_trigger t where t.tgrelid = 'public.jobs'::regclass and not t.tgisinternal),
  'dealer_orders_policies', (select jsonb_agg(jsonb_build_object('name', policyname, 'cmd', cmd, 'permissive', permissive,
                      'roles', roles, 'using', qual, 'check', with_check) order by policyname)
                    from pg_policies where schemaname = 'public' and tablename = 'dealer_orders'),
  'anon_functions', (select jsonb_agg(jsonb_build_object('name', p.proname, 'args', pg_get_function_identity_arguments(p.oid),
                      'body_start', left(regexp_replace(p.prosrc, '\s+', ' ', 'g'), 400)) order by p.proname)
                    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                    where n.nspname = 'public' and p.prosecdef and has_function_privilege('anon', p.oid, 'execute')
                      and p.proname in ('active_installers','gidc_access_link','gidc_find_access_order','gidc_link_access','gidc_new_pallet',
                                        'gidc_person_name','gidc_sync_dealer_orders','gidc_unlink_access','kpi_refresh_leads','kpi_refresh_portal','kpi_may_read'))
) as security_review_2;
