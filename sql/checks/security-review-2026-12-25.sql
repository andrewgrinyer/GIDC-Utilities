-- Security review 25 Dec 2026: READ ONLY check, safe to run twice.
-- Changes nothing. Returns one row of JSON: counts and rule settings only,
-- no names, emails or customer data.
select jsonb_build_object(
  'portal_users_options', (select c.reloptions from pg_class c join pg_namespace n on n.oid = c.relnamespace
                            where n.nspname = 'public' and c.relname = 'portal_users'),
  'views_without_invoker', (select coalesce(jsonb_agg(c.relname order by c.relname), '[]') from pg_class c join pg_namespace n on n.oid = c.relnamespace
                            where n.nspname = 'public' and c.relkind = 'v'
                              and not coalesce(c.reloptions::text ~ 'security_invoker=(true|on)', false)
                              and (has_table_privilege('anon', c.oid, 'select') or has_table_privilege('authenticated', c.oid, 'select'))),
  'tables_rls_off', (select coalesce(jsonb_agg(c.relname order by c.relname), '[]') from pg_class c join pg_namespace n on n.oid = c.relnamespace
                     where n.nspname = 'public' and c.relkind in ('r','p') and not c.relrowsecurity),
  'anon_table_writes', (select coalesce(jsonb_agg(c.relname order by c.relname), '[]') from pg_class c join pg_namespace n on n.oid = c.relnamespace
                        where n.nspname = 'public' and c.relkind in ('r','p')
                          and (has_table_privilege('anon', c.oid, 'insert') or has_table_privilege('anon', c.oid, 'update') or has_table_privilege('anon', c.oid, 'delete'))),
  'policies_for_anon_or_public', (select coalesce(jsonb_agg(tablename || ':' || policyname || ':' || cmd order by tablename), '[]') from pg_policies
                                  where schemaname = 'public' and (roles && array['anon','public']::name[])),
  'policies_always_true', (select coalesce(jsonb_agg(tablename || ':' || policyname || ':' || cmd || ':' || array_to_string(roles, '/') order by tablename), '[]') from pg_policies
                           where schemaname in ('public','storage') and (coalesce(qual, 'true') = 'true' and coalesce(with_check, 'true') = 'true')),
  'definer_functions_anon_can_run', (select coalesce(jsonb_agg(p.proname order by p.proname), '[]') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                                     where n.nspname = 'public' and p.prosecdef and p.prorettype <> 'trigger'::regtype
                                       and has_function_privilege('anon', p.oid, 'execute')),
  'definer_functions_signed_in_can_run', (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                                          where n.nspname = 'public' and p.prosecdef and has_function_privilege('authenticated', p.oid, 'execute')),
  'new_login_trigger_role', (select substring(pg_get_functiondef(p.oid) from $re$role[^,;]*$re$) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                             where n.nspname = 'public' and p.proname = 'handle_new_user' limit 1),
  'profiles_policies', (select coalesce(jsonb_agg(policyname || ':' || cmd || ':' || coalesce(qual, '') || ' / ' || coalesce(with_check, '') order by policyname), '[]')
                        from pg_policies where schemaname = 'public' and tablename = 'profiles'),
  'profiles_signed_in_can_update_cols', (select coalesce(jsonb_agg(a.attname order by a.attname), '[]') from pg_attribute a
                                         where a.attrelid = 'public.profiles'::regclass and a.attnum > 0 and not a.attisdropped
                                           and has_column_privilege('authenticated', a.attrelid, a.attnum, 'update')),
  'profiles_guard_triggers', (select coalesce(jsonb_agg(t.tgname order by t.tgname), '[]') from pg_trigger t
                              where t.tgrelid = 'public.profiles'::regclass and not t.tgisinternal),
  'buckets', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'public', public) order by id), '[]') from storage.buckets),
  'roles_bypass_rls', (select coalesce(jsonb_agg(rolname order by rolname), '[]') from pg_roles where rolbypassrls and rolname !~ '^(postgres|supabase_|service_role)'),
  'logins_by_role', (select jsonb_object_agg(r, n) from (select coalesce(role, '(none)') || case when email like '%@shop.gidc.ca' then ' shop' else '' end as r, count(*) n
                      from public.profiles group by 1) x),
  'admins_active', (select count(*) from public.profiles where role = 'admin' and coalesce(active, true)),
  'shop_admin_logins', (select count(*) from public.profiles where role = 'admin' and email like '%@shop.gidc.ca'),
  'users_mfa_factors', (select count(*) from auth.mfa_factors where status = 'verified'),
  'users_never_signed_in', (select count(*) from auth.users where last_sign_in_at is null),
  'users_banned', (select count(*) from auth.users where banned_until > now())
) as security_review;
