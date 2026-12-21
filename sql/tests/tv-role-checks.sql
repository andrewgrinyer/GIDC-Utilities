create or replace function pg_temp.t(n text, ok boolean) returns text language sql as $$ select case when ok then 'PASS ' else 'FAIL ' end || n $$;
create or replace function pg_temp.ask(u uuid, m text, p text) returns text language plpgsql as $$
begin perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true); perform set_config('request.jwt.claim.sub', u::text, true);
  perform set_config('request.path', p, true); perform set_config('request.method', m, true);
  begin perform public.gidc_request_check(); return 'ok'; exception when sqlstate 'PT403' then return 'refused'; end; end $$;
insert into auth.users(id,email) values (md5('tv')::uuid,'tv@shop.gidc.ca') on conflict do nothing;
insert into profiles(id,name,role) values (md5('tv')::uuid,'Shop TV','tv') on conflict (id) do update set role = 'tv', name = 'Shop TV';
select pg_temp.t('a TV login can be made', exists (select 1 from profiles where role = 'tv'));
do $$ begin update profiles set role = 'nonsense' where role = 'tv'; raise notice 'FAIL unknown role'; exception when others then raise notice 'PASS an unknown role is still refused'; end $$;
select id as rep from profiles where role = 'sales' limit 1 \gset
select md5('tv')::uuid as tv \gset
select pg_temp.t('it may read the board', (select bool_and(pg_temp.ask(:'tv','GET',p) = 'ok') from unnest(array['/production_board_state','/production_board_lines','/production_board_installs','/cut_miscuts','/profiles','/rpc/gidc_signin_state']) p));
select pg_temp.t('and nothing else', (select bool_and(pg_temp.ask(:'tv','GET',p) = 'refused') from unnest(array['/jobs','/dealer_orders','/portal_users','/wholesale_prices','/rpc/is_admin','/cut_orders','']) p));
select pg_temp.t('and writes nothing', (select bool_and(pg_temp.ask(:'tv',m,'/profiles') = 'refused') from unnest(array['POST','PATCH','DELETE','PUT']) m));
select pg_temp.t('everybody else is untouched', (select bool_and(pg_temp.ask(id,'POST','/jobs') = 'ok') from profiles where role is distinct from 'tv'));
insert into auth.sessions(id,user_id,created_at) values (md5('tvs')::uuid, :'tv', now() - interval '400 days') on conflict do nothing;
select pg_temp.t('it is never signed out', not exists (select 1 from gidc_ended_sessions() where session_id = md5('tvs')::uuid));
begin; select set_config('request.jwt.claims', json_build_object('sub', :'tv','role','authenticated')::text, true), set_config('request.jwt.claim.sub', :'tv', true) \g /dev/null
set local role authenticated;
select pg_temp.t('the rules let it see the board', can_see_production_board());
select pg_temp.t('it sees only its own login', (select count(*) from profiles) = 1);
select pg_temp.t('no other access', not (is_team() or is_staff() or is_admin() or can_order() or can_see_prices() or can_use_cutting()) and my_dealer() is null);
select pg_temp.t('no jobs, no orders', (select count(*) from dealer_orders) = 0);
commit;
