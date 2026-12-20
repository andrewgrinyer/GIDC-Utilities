-- ====================================================================
--  CHECK: WHICH LOGIN EMAIL EACH SALESPERSON SENDS ESTIMATES FROM
--  SAFE TO RUN TWICE: it only reads, and changes nothing.
--  20 Dec 2026, Quotation Utility estimates from the salesperson.
--  Shows each team login that may send estimates (admin, user, sales),
--  the domain of its sign in email, and when it last sent one.
-- ====================================================================
select p.name, p.role,
       split_part(lower(u.email), '@', 2) as email_domain,
       (select max(q->>'at')
          from public.jobs j, jsonb_array_elements(coalesce(j.data->'quotes','[]'::jsonb)) q
         where (q->'to') ? lower(u.email) or (q->'to') ? u.email) as last_estimate_sent
  from public.profiles p
  join auth.users u on u.id = p.id
 where p.role in ('admin','user','sales')
 order by last_estimate_sent desc nulls last, p.name;
