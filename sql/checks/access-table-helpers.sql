-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Who has access to what (26 Dec 2026): the live access helper functions
-- (anything returning boolean that reads profiles) and the profiles role constraint.
select coalesce(jsonb_agg(jsonb_build_object('fn', p.proname, 'args', pg_get_function_identity_arguments(p.oid),
         'body', regexp_replace(p.prosrc, '\s+', ' ', 'g')) order by p.proname), '[]') as helpers,
       (select jsonb_agg(pg_get_constraintdef(oid)) from pg_constraint
         where conrelid = 'public.profiles'::regclass and contype = 'c') as profile_checks
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prokind = 'f'
   and p.prorettype = 'boolean'::regtype and p.prosrc ~* 'profiles';
