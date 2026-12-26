-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Who has access to what (26 Dec 2026): helpers the first check missed
-- (they do not read profiles directly) and who is on the Grinyer Environmental list.
select jsonb_build_object(
  'helpers', (select jsonb_agg(jsonb_build_object('fn', p.proname, 'body', regexp_replace(p.prosrc, '\s+', ' ', 'g')) order by p.proname)
                from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.proname in ('my_dealer','my_supplier','can_write_access','can_invoice','can_void_customs',
                     'can_send_jobs_to_portal','can_final_measure_job','can_file_goback','is_dealer','gidc_role')),
  'ge_access', (select jsonb_agg(coalesce(p.name, a.user_id::text) order by p.name) from public.ge_access a left join public.profiles p on p.id = a.user_id),
  'no_profile_logins', (select jsonb_agg(jsonb_build_object('email', u.email, 'created', u.created_at::date, 'last_sign_in', u.last_sign_in_at))
                          from auth.users u where not exists (select 1 from public.profiles p where p.id = u.id))
) as more;
