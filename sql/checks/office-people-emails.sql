-- SAFE TO RUN TWICE. Read only: People screen name, role and email for the office people who get the Phase 1 jamb how to (Andrew, Ashley, Sanchita).
select p.name, p.role, coalesce(p.email, u.email) as email, p.install_manager
  from profiles p left join auth.users u on u.id = p.id
 where p.name ilike 'andrew%' or p.name ilike 'ashley%' or p.name ilike 'sanchita%'
 order by p.name;
