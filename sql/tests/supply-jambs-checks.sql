-- TEST ONLY. Checks for sql/supply-jambs.sql (run by supply-jambs.sh).
\set ON_ERROR_STOP 1
insert into auth.users(id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'shop@x'), ('00000000-0000-0000-0000-00000000000c', 'sales@x');
update public.profiles set role = 'manufacturing', name = 'Shop Person' where email = 'shop@x';
update public.profiles set role = 'sales' where email = 'sales@x';
grant usage on schema public to authenticated;
create or replace function pg_temp.ok(b boolean, what text) returns void language plpgsql as $$
begin if b then raise notice 'PASS %', what; else raise exception 'FAIL %', what; end if; end $$;

-- the takeoff itself belongs to installer.sql; a stand in here so only this file is tested:
-- order 100 = one single 4 5/8 at 80 (hinge, strike, header 7 ft), order 200 = a 6 5/8 double at 84 (2 legs 8 ft, header 7 ft) + a flagged row
create or replace function public.jamb_takeoff(p_order_no text)
returns table (opening text, location text, door_type text, piece text, jamb_w numeric, length_in numeric, qty integer, stock_item uuid, flag text)
language sql stable security definer set search_path = public as $$
  select opening, location, door_type, piece, jamb_w, length_in, qty, stock_item, flag from (values
    ('100', '1', 'Bath', 'Swing', 'hinge',  4.625, 84::numeric, 1, 'cf26320c-a5b0-4c2c-8a3e-e8d4bb70d8cd'::uuid, null::text),
    ('100', '1', 'Bath', 'Swing', 'strike', 4.625, 84, 1, 'cf26320c-a5b0-4c2c-8a3e-e8d4bb70d8cd'::uuid, null),
    ('100', '1', 'Bath', 'Swing', 'header', 4.625, 84, 1, 'cf26320c-a5b0-4c2c-8a3e-e8d4bb70d8cd'::uuid, null),
    ('200', '1', 'Den', 'Double', 'hinge',  6.625, 96, 2, '880ff27a-fb86-45ab-8c08-eeb0c3f98662'::uuid, null),
    ('200', '1', 'Den', 'Double', 'header', 6.625, 84, 1, '39e8485c-fa28-4349-bcd4-d48bb7ac507a'::uuid, null),
    ('200', '2', 'Hall', 'Swing', 'hinge',  null, null, 1, null::uuid, 'Jamb width not on the jamb sheet'),
    ('100', '1', 'Bath', 'Swing', 'shims',  null, null, 1, '6ccb0f74-3196-4035-a169-e8b0430b6f2b'::uuid, null),
    ('200', '1', 'Den', 'Double', 'shims',  null, null, 1, '6ccb0f74-3196-4035-a169-e8b0430b6f2b'::uuid, null),
    ('200', '2', 'Hall', 'Swing', 'shims',  null, null, 1, '6ccb0f74-3196-4035-a169-e8b0430b6f2b'::uuid, null)
  ) v(o, opening, location, door_type, piece, jamb_w, length_in, qty, stock_item, flag) where v.o = p_order_no
$$;

select pg_temp.ok((select count(*) from public.supply_items where uses = 'jamb' and per_unit = 1) = 4, 'four jamb items use jamb');
select pg_temp.ok((select category || '|' || unit || '|' || per_unit::int from public.supply_items where id = '6ccb0f74-3196-4035-a169-e8b0430b6f2b') = 'install|bundle|6', 'shims item in Install Supplies, 6 openings a bundle');
select pg_temp.ok((select spec from public.supply_items where id = '880ff27a-fb86-45ab-8c08-eeb0c3f98662') = 'width=6 5/8; length=8 ft', 'spec names width and length');

-- appointments: 100 yesterday (jambs), 200 in 3 days (jambs), 300 today but a normal install
insert into public.install_jobs (appt_id, day, starts_at, truck, access_order_id, order_no, client, notes) values
  (1, (now() at time zone 'America/Toronto')::date - 1, now(), 'GMC 1', 100, '100', 'Ann Lee', '[Phase 1 Jambs] Bath'),
  (2, (now() at time zone 'America/Toronto')::date + 3, now(), 'GMC 2', 200, '200', 'Bob Roy', '[phase 1 jambs]'),
  (3, (now() at time zone 'America/Toronto')::date, now(), 'GMC 2', 100, '100', 'Ann Lee', 'Install doors');

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false);
do $$ begin perform public.supply_jamb_use(current_date - 30, current_date + 27); raise exception 'FAIL sales allowed';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS sales refused'; end $$;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
create temp table r1 as select public.supply_jamb_use(current_date - 30, current_date + 27) as j;
select pg_temp.ok((select count(*) from r1, jsonb_array_elements(j) x where not (x->>'ahead')::boolean) = 2, 'order 100: jamb item + shims');
select pg_temp.ok((select (x->>'qty')::int from r1, jsonb_array_elements(j) x where not (x->>'ahead')::boolean and x->>'spec' <> 'shims') = 3, 'single takes 3 pieces of 4 5/8 7 ft');
select pg_temp.ok((select count(*) from r1, jsonb_array_elements(j) x where (x->>'ahead')::boolean) = 3, 'order 200 booked ahead: two jamb items + shims, flagged piece left out');
select pg_temp.ok((select (x->>'qty')::int from r1, jsonb_array_elements(j) x where (x->>'ahead')::boolean and x->>'spec' = 'width=6 5/8; length=8 ft') = 2, 'double: two 8 ft legs');
select pg_temp.ok((select (x->>'qty')::int from r1, jsonb_array_elements(j) x where (x->>'ahead')::boolean and x->>'spec' = 'shims') = 2, 'order 200: shims for 2 openings, double once');
select pg_temp.ok(not exists (select 1 from r1, jsonb_array_elements(j) x where (x->>'appt_id')::int = 3), 'normal install takes no jambs');
reset role;
select pg_temp.ok((select count(*) from public.supply_jamb_taken) = 2, 'written once');

-- the appointment drops out of install_jobs (30 days on): taken stays, no double take on a second call
delete from public.install_jobs where appt_id = 1;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
create temp table r2 as select public.supply_jamb_use(current_date - 30, current_date + 27) as j;
select pg_temp.ok((select count(*) from r2, jsonb_array_elements(j) x where not (x->>'ahead')::boolean) = 2, 'taken kept after the booking is gone');
select pg_temp.ok((select sum((x->>'qty')::int) from r2, jsonb_array_elements(j) x where not (x->>'ahead')::boolean) = 4, 'not taken twice');
do $$ begin perform 1 from public.supply_jamb_taken; raise exception 'FAIL table readable';
exception when insufficient_privilege then raise notice 'PASS taken table not readable directly'; end $$;
reset role;

-- order 200's day comes: written then
update public.install_jobs set day = (now() at time zone 'America/Toronto')::date where appt_id = 2;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select public.supply_jamb_use(current_date - 30, current_date + 27) is not null;
reset role;
select pg_temp.ok((select count(*) from public.supply_jamb_taken) = 5, 'order 200 taken on its day');
