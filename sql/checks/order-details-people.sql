-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Andrew 23 Dec 2026: who of Cameron McConnell, Sanchita, Nick, Jason,
-- Michael, Nathan and Brendan has a tools sign in, and with what role.
-- Lists every team profile (role set) so first names can be matched.
select (select coalesce(json_agg(x order by x->>'name'), '[]') from (
  select to_jsonb(p) - 'avatar_url' as x from public.profiles p
   where p.role is not null
      or coalesce(p.name, '') || ' ' || coalesce(p.email, '') ~* '(cameron|mcconnell|sanchita|nick|jason|michael|mike|nathan|nate|brendan)'
) s)::text as people;
