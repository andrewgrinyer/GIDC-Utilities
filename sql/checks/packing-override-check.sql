-- READ ONLY CHECK, safe to run twice: changes nothing.
-- Tools 3.116 Packing admin override (23 Dec 2026): the functions exist,
-- the shop cannot call pack_mark_do, and the tick kind allows override.
select p.proname,
       has_function_privilege('authenticated', p.oid, 'execute') as authenticated_can_run,
       has_function_privilege('anon', p.oid, 'execute') as anon_can_run
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('can_override_pack','pack_override','pack_mark_do','pack_mark')
 order by 1;
select pg_get_constraintdef(oid) as how_rule from pg_constraint where conname = 'pack_marks_how_ok';
select position('Only an admin can tick' in prosrc) > 0 as pack_mark_refuses_hand_sticker
  from pg_proc where proname = 'pack_mark' and pronamespace = 'public'::regnamespace;
select count(*) as override_ticks_so_far from public.pack_marks where how = 'override';
