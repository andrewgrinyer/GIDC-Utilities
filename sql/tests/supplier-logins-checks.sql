-- Checks for sql/supplier-logins.sql, run by supplier-logins.sh on a local
-- stand in after change-orders.sh. Read the PASS / FAIL lines.
select case when exists (select 1 from information_schema.columns where table_name = 'portal_users' and column_name = 'supplier_name')
             and exists (select 1 from information_schema.columns where table_name = 'portal_users' and column_name = 'change_order')
             and exists (select 1 from information_schema.columns where table_name = 'portal_users' and column_name = 'measure_tech')
  then 'PASS portal_users has the supplier name and keeps the ticks' else 'FAIL view columns' end;
insert into auth.users(id, email) values (md5('elmira')::uuid, 'elmira@supplier.ca');
-- live, a new login starts with no access; the stand in gives 'user', so take it off
update profiles set role = null where id = md5('elmira')::uuid;
-- a login cannot make itself a supplier
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elmira')::uuid::text, false);
do $$ declare n int; begin update profiles set supplier_name = 'Masonite' where id = md5('elmira')::uuid; get diagnostics n = row_count;
  if n > 0 then raise exception 'FAIL a login marked itself a supplier'; end if; raise notice 'PASS a login cannot mark itself (no row changed)';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS a login cannot mark itself: %', sqlerrm; end $$;
-- an administrator can, and blanks are tidied
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
update profiles set supplier_name = '  Masonite  ' where id = md5('elmira')::uuid;
reset role;
select case when supplier_name = 'Masonite' and role is null
  then 'PASS administrator marks a supplier, no team or dealer access' else 'FAIL mark ' || coalesce(supplier_name, 'null') end
  from profiles where id = md5('elmira')::uuid;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select case when (select supplier_name from portal_users where id = md5('elmira')::uuid) = 'Masonite'
  then 'PASS the People screen reads the supplier' else 'FAIL view read' end;
update profiles set supplier_name = '   ' where id = md5('elmira')::uuid;
reset role;
select case when supplier_name is null then 'PASS an empty supplier name means not a supplier' else 'FAIL blank kept' end
  from profiles where id = md5('elmira')::uuid;
update profiles set supplier_name = 'Masonite' where id = md5('elmira')::uuid;
-- a supplier sees no orders, jobs or dealers
set role authenticated;
select set_config('request.jwt.claim.sub', md5('elmira')::uuid::text, false);
select case when (select count(*) from dealer_orders) = 0
  then 'PASS a supplier sees no dealer orders' else 'FAIL supplier sees orders' end;
select case when not public.is_admin() then 'PASS a supplier is not an administrator' else 'FAIL admin' end;
reset role;
