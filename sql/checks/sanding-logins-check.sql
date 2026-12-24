-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Which team access the sanding logins carry (Tools 3.48, 20 Dec 2026):
-- every login named like Zack or set to sanding, with role, active and
-- whether the sanding helpers are live.
select jsonb_build_object(
  'logins', (select coalesce(jsonb_agg(jsonb_build_object(
      'name', p.name, 'email', p.email, 'role', p.role, 'dealer_role', p.dealer_role,
      'active', p.active, 'measure_tech', p.measure_tech)), '[]')
     from public.profiles p
    where p.role = 'sanding' or p.name ilike '%zack%' or p.name ilike '%simpson%' or p.email ilike '%zack%'),
  'helpers', (select jsonb_agg(proname order by proname) from pg_proc
               where proname in ('can_see_finishing','can_finish_step','can_use_supply_list')),
  'guard_has_sanding', (select pg_get_functiondef('public.profiles_guard()'::regprocedure) like '%''sanding''%')
) as result;
