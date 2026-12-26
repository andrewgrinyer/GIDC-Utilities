-- READ ONLY check. SAFE TO RUN TWICE (changes nothing).
-- Who has access to what (26 Dec 2026): Every dealer company, with how many logins belong to it.
select coalesce(jsonb_agg(jsonb_build_object('name', d.name, 'active', d.active, 'tag', d.access_tag,
         'logins', (select count(*) from public.profiles p where p.dealer_id = d.id)) order by d.name), '[]') as dealers
  from public.dealers d;
