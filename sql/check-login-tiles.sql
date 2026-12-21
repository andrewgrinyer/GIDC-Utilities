-- Read only check: why does a login not see a tools tile. Safe to run twice.
-- Prints access ticks only: no name, address or id (this repo is public).
-- Run with the workflow's read-only mode. Tools checks 21 Dec 2026.
select row_number() over (order by p.id) as login, p.role, p.measure_tech, p.active,
       p.dealer_role, p.dealer_id is not null as has_dealer,
       p.email_verified_at is not null as verified,
       u.last_sign_in_at::date as last_sign_in, u.id is not null as has_auth
  from public.profiles p left join auth.users u on u.id = p.id
 where p.name ilike 'nick%' or u.email ilike 'nick%'
 order by 1;
