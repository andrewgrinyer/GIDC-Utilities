-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Every function and policy in the live database that names a team role,
-- so a new role (Painting, 20 Dec 2026) can be added where it belongs.
select 'function' as kind, p.proname as name, pg_get_functiondef(p.oid) as def
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prokind = 'f'
   and pg_get_functiondef(p.oid) ~ '''(manufacturing|installer|sanding)'''
union all
select 'policy', tablename || '.' || policyname, coalesce(qual, '') || ' | ' || coalesce(with_check, '')
  from pg_policies
 where schemaname = 'public' and (coalesce(qual, '') || coalesce(with_check, '')) ~ '(manufacturing|installer|sanding)'
order by 1, 2;
