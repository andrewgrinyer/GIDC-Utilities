-- TEST ONLY. Run by board-role.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('board')::uuid,'shoptv@shop.gidc.ca') on conflict do nothing;
\echo -- board passes the guard and the role list (want board)
update profiles set name='Shop TV', role='board' where id=md5('board')::uuid;
select role from profiles where id = md5('board')::uuid;
\echo -- an unknown role is still refused (want ERROR)
update profiles set role='tv' where id=md5('board')::uuid;
\echo -- what the board login may do (want board true, everything else false)
do $$ declare r record; begin
  perform set_config('request.jwt.claim.sub', md5('board')::text, false);
  set local role authenticated;
  select public.can_see_production_board() board, public.can_use_finishing() fin, public.can_see_finishing() fin_read,
         public.can_use_supplies() sup, public.can_use_paint() paint, public.can_see_inventory() inv,
         public.kpi_may_read() dash, public.can_use_cutting() cut, public.can_use_packing() pack,
         public.is_staff() staff, public.can_see_prices() prices
    into r;
  reset role;
  raise notice 'board %', r;
end $$;
