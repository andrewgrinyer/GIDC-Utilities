-- READ ONLY CHECK, safe to run twice: changes nothing.
-- Tools 3.116 Packing admin override (23 Dec 2026): the functions exist,
-- the shop cannot call pack_mark_do, and the tick kind allows override.
select
  (select json_agg(json_build_object('fn', p.proname,
            'authenticated', has_function_privilege('authenticated', p.oid, 'execute'),
            'anon', has_function_privilege('anon', p.oid, 'execute')) order by p.proname)
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('can_override_pack','pack_override','pack_mark_do','pack_mark')) as functions,
  (select pg_get_constraintdef(oid) from pg_constraint where conname = 'pack_marks_how_ok') as how_rule,
  (select position('Only an admin can tick' in prosrc) > 0 from pg_proc
    where proname = 'pack_mark' and pronamespace = 'public'::regnamespace) as pack_mark_refuses_hand_sticker,
  (select count(*) from public.pack_marks where how = 'override') as override_ticks_so_far;
