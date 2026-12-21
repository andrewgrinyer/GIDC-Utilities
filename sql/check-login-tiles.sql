-- Read only check: why does a login not see a tools tile. Safe to run twice.
-- Prints access ticks only: no name, address or id (this repo is public).
-- Run with the workflow's read-only mode. Tools checks 21 Dec 2026.
select (select string_agg(column_name, ', ' order by column_name) from information_schema.columns
         where table_schema = 'public' and table_name = 'profiles') as columns_live,
       (select count(*) from public.profiles where measure_tech and role is distinct from 'admin') as ticked_not_admin,
       row_number() over (order by p.id) as login, p.role, p.measure_tech, p.active,
       p.dealer_role, p.dealer_id is not null as has_dealer,
       u.last_sign_in_at::date as last_sign_in, u.id is not null as has_auth
  from public.profiles p left join auth.users u on u.id = p.id
 where p.name ilike 'nick%' or u.email ilike 'nick%'
 order by 1;
