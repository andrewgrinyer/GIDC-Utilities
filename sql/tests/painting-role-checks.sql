-- TEST ONLY. Run by painting-role.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('painting')::uuid,'painter@shop.gidc.ca') on conflict do nothing;
insert into auth.users(id,email) values (md5('sanding')::uuid,'sander@shop.gidc.ca') on conflict do nothing;
insert into auth.users(id,email) values (md5('manufacturing')::uuid,'manufacturing@x.ca') on conflict do nothing;
update profiles set name='Kevin', role='manufacturing' where id=md5('manufacturing')::uuid;

\echo -- painting and sanding pass the guard and the old list (want painting, sanding)
update profiles set name='Pat Painter', role='painting' where id=md5('painting')::uuid;
update profiles set name='Sam Sander', role='sanding' where id=md5('sanding')::uuid;
select role from profiles where id in (md5('painting')::uuid, md5('sanding')::uuid) order by role;

\echo -- what each login may do (want painting true for finishing, supplies, paint, inventory see and change, dashboard; false for the rest)
do $$ declare n text; r record; begin
  foreach n in array array['painting','sanding','manufacturing','installer','stranger'] loop
    perform set_config('request.jwt.claim.sub', md5(n)::text, false);
    set local role authenticated;
    select public.can_use_finishing() fin, public.can_see_finishing() fin_read, public.can_use_supplies() sup,
           public.can_use_supply_list('shop') shop_list, public.can_use_paint() paint,
           public.can_see_inventory() inv, public.can_change_inventory() inv_change, public.kpi_may_read() dash,
           public.can_use_cutting() cut, public.can_use_packing() pack, public.is_staff() staff,
           public.can_see_production_board() board, public.can_see_prices() prices
      into r;
    reset role;
    raise notice '% %', rpad(n, 14), r;
  end loop; end $$;

\echo -- the painter marks every Finishing step through the screen (cut, sand, prime, final sand, paint, QC)
set role service_role;
select cut_load('[{"order_id":4955,"order_no":"4953","client":"Test, A","cut_date":"2026-12-18","lines":[
   {"id":8599,"opening":"7","type_id":1,"qty":1,"bump_stops":false,"valance":0,"status":"Order Pending",
    "panels":[{"id":15374,"position":"A"}]}]}]'::jsonb, '2026-12-14', '2027-01-08');
reset role;
set role authenticated; select set_config('request.jwt.claim.sub', md5('manufacturing')::text, false) \g /dev/null
select cut_scan('15374')->>'message' m;
select set_config('request.jwt.claim.sub', md5('painting')::text, false) \g /dev/null
select cut_scan('15374')->>'message' as painter_cut_refused;
select finish_mark('sand', '15374')->>'message' m;
select finish_order(4955, 'prime')->>'message' m;
select finish_mark('final_sand', '15374')->>'message' m;
select finish_order(4955, 'paint')->>'message' m;
select finish_mark('qc_pass', '15374')->>'message' m;
\echo -- supplies: the painter sees every list
select count(*) as items, count(distinct category) as lists from supply_items;
reset role;
