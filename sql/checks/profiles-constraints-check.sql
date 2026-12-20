-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Every check constraint on profiles, as the database holds it.
select conname, pg_get_constraintdef(oid) as def
  from pg_constraint where conrelid = 'public.profiles'::regclass and contype = 'c';
