-- TEST ONLY. Checks for sql/order-page.sql (6b) (run by order-list.sh).
\set ON_ERROR_STOP 1
insert into auth.users(id, email) values ('00000000-0000-0000-0000-00000000000a', 'shop@x'), ('00000000-0000-0000-0000-00000000000b', 'inst@x');
update public.profiles set role = 'manufacturing' where email = 'shop@x';
update public.profiles set role = null, dealer_role = 'owner' where email = 'inst@x';
grant usage on schema public to authenticated;
create or replace function pg_temp.ok(b boolean, what text) returns void language plpgsql as $$
begin if b then raise notice 'PASS %', what; else raise exception 'FAIL %', what; end if; end $$;
create table if not exists public.sup_access (kind text, order_no text, po text, vendor text, sent boolean, received boolean, arrival date, ordered_on date, lines jsonb);
create table if not exists public.sup_choice (kind text, order_no text, vendor text);
create table if not exists public.sup_orders (id bigint primary key, kind text, vendor text, po text, sales_order text, shipping text, hidden boolean default false);
create table if not exists public.sup_dates (id bigint primary key, sup_order bigint, value date, value_text text, status text, decided_at timestamptz);
grant select on public.sup_access, public.sup_choice, public.sup_orders, public.sup_dates to authenticated;

-- before the first load: the list is the Cutting one, dealer by name pattern
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok(not exists (select 1 from jsonb_array_elements(public.order_detail_list()) x where (x->>'order_id')::int = 9001), 'dealer hidden before the first load');
select pg_temp.ok(jsonb_array_length(public.order_detail_list()) >= 1, 'Cutting orders still listed before the first load');
reset role;

-- refuses an empty load, keeps nothing new
do $$ begin perform public.order_list_load('[]'::jsonb); raise exception 'FAIL empty load accepted'; exception when raise_exception then
  if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS empty load refused'; end $$;
select public.order_list_load('[
 {"order_id":5210,"dealer":false,"order_no":"5208","client":"Test, Swing And Bifold","address":"1 Test St, Burlington","status":"In Production","status_id":6,"sold":"2026-11-07","install":"2027-01-10","sale_type":1,"kinds":["doors"],"doors":14,"gdl_doors":0},
 {"order_id":7001,"dealer":false,"order_no":"7001","client":"Gdlonly, Pat","address":"5 Glass Rd, Oakville","status":"Order Sent","status_id":5,"sold":"2026-12-01","sale_type":2,"kinds":["gdl"],"doors":0,"gdl_doors":3},
 {"order_id":7002,"dealer":false,"order_no":"7002","client":"Closetonly, Sam","address":"9 Shelf St, Milton","status":"To Be Ordered","status_id":4,"sold":"2026-12-02","sale_type":1,"kinds":["closets"],"doors":0,"gdl_doors":0},
 {"order_id":7003,"dealer":false,"order_no":"7003","client":"Finished, Lee","address":"3 Old Rd, Hamilton","status":"Completed","status_id":10,"sold":"2025-06-02","completed":"2025-08-01","sale_type":1,"kinds":["doors","closets"],"doors":6,"gdl_doors":0},
 {"order_id":9001,"dealer":true},
 {"order_id":7004,"dealer":true,"client":"SHOULD NOT KEEP"}
]'::jsonb);
select pg_temp.ok((select client from public.order_list where order_id = 7004) is null, 'a dealer order keeps no name');
select pg_temp.ok((select count(*) from public.order_list) = 6, 'six orders loaded');
select public.order_list_load('[{"order_id":5210,"dealer":false,"order_no":"5208","client":"Test, Swing And Bifold","status":"In Production","kinds":["doors"]},{"order_id":7001,"dealer":false,"order_no":"7001","client":"Gdlonly, Pat","status":"Order Sent","kinds":["gdl"],"gdl_doors":3},{"order_id":7002,"dealer":false,"order_no":"7002","client":"Closetonly, Sam","status":"To Be Ordered","kinds":["closets"]},{"order_id":7003,"dealer":false,"order_no":"7003","client":"Finished, Lee","status":"Completed","kinds":["doors","closets"],"doors":6},{"order_id":9001,"dealer":true},{"order_id":7004,"dealer":true}]'::jsonb);
select pg_temp.ok((select count(*) from public.order_list) = 6, 'loading twice keeps one row each');

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
create temp table l as select x from jsonb_array_elements(public.order_detail_list()) x;
select pg_temp.ok(exists (select 1 from l where (x->>'order_id')::int = 7001 and x->'kinds' ? 'gdl' and not (x->>'has_lines')::boolean), 'GDL only order listed');
select pg_temp.ok(exists (select 1 from l where (x->>'order_id')::int = 7002 and x->'kinds' ? 'closets'), 'closet only order listed');
select pg_temp.ok(not exists (select 1 from l where (x->>'order_id')::int in (9001, 7004)), 'dealer orders not listed');
select pg_temp.ok(not exists (select 1 from l where (x->>'order_id')::int = 7003), 'finished order left off the open list');
select pg_temp.ok(exists (select 1 from l where (x->>'order_id')::int = 5210 and (x->>'has_lines')::boolean and (x->>'openings')::int = 10), 'Cutting order keeps its openings');
select pg_temp.ok(jsonb_array_length(public.order_detail_list('finished')) = 1, 'search finds a finished order');
select pg_temp.ok(jsonb_array_length(public.order_detail_list('closets')) = 2, 'search by kind word');
select pg_temp.ok(jsonb_array_length(public.order_detail_list('sfd')) = 0, 'search never finds a dealer order');
select pg_temp.ok(public.order_detail(7001) is null and (public.order_detail_lite(7001)->'header'->>'lite')::boolean, 'GDL only order opens the short page');
select pg_temp.ok(public.order_detail_lite(9001) is null, 'no short page for a dealer order');
select pg_temp.ok(public.order_detail(9001) is not null, 'dealer order on Cutting still opens by its number (not listed)');
select pg_temp.ok(public.order_is_dealer(9001) and not public.order_is_dealer(7001), 'order_is_dealer helper');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
do $$ begin perform public.order_detail_list(); raise exception 'FAIL dealer login saw the list'; exception when raise_exception then
  if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS dealer login refused'; end $$;
do $$ begin perform public.order_list_load(null); raise exception 'FAIL page can load'; exception when insufficient_privilege then raise notice 'PASS page cannot load the list'; end $$;
reset role;
