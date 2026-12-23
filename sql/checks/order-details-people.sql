-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Andrew 23 Dec 2026: who of Cameron McConnell, Sanchita, Nick, Jason,
-- Michael, Nathan and Brendan has a tools sign in, and with what role.
select (select coalesce(json_agg(x order by x->>'name'), '[]') from (
  select to_jsonb(p) - 'avatar_url' as x from public.profiles p
   where coalesce(p.name, '') || ' ' || coalesce(p.email, '') ~* '(cameron|mcconnell|sanchita|nick|jason|michael|mike|nathan|nate|brendan)'
) s)::text as people;
select (select coalesce(json_agg(json_build_object('role', role, 'n', n)), '[]') from (select role, count(*) n from public.profiles group by role) r)::text as roles;
