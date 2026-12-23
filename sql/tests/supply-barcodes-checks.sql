-- TEST ONLY. Checks for sql/supply-barcodes.sql (run by supply-barcodes.sh).
\set ON_ERROR_STOP 1
insert into auth.users(id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'shop@x'), ('00000000-0000-0000-0000-00000000000c', 'sales@x'),
  ('00000000-0000-0000-0000-00000000000d', 'sand@x');
update public.profiles set role = 'manufacturing', name = 'Shop Person' where email = 'shop@x';
update public.profiles set role = 'sales' where email = 'sales@x';
update public.profiles set role = 'sanding' where email = 'sand@x';
grant usage on schema public to authenticated;
create or replace function pg_temp.ok(b boolean, what text) returns void language plpgsql as $$
begin if b then raise notice 'PASS %', what; else raise exception 'FAIL %', what; end if; end $$;
insert into public.hw_lookups (code, found, title, photo_url) values ('062703282329', true, 'Onward Hinge 3 In Matte Black 2 Pack', 'https://x/h.jpg');
create temp table ids as select shop_name, id from public.supply_items;
grant select on ids to authenticated;

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok((public.supply_pick_of((select id from ids where shop_name = 'Bypass track 72"'))->>'item') = 'Bypass Track 72"', 'track maps to pick row');
select pg_temp.ok((public.supply_pick_of((select id from ids where shop_name = 'Finger pull round Black'))->>'colour') = 'Matte Black', 'black finger pull is Matte Black');
select pg_temp.ok((public.supply_pick_of((select id from ids where shop_name = 'Finger pull round Aged Bronze'))->>'colour') = 'Aged Bronze', 'aged bronze pull stays aged bronze');
select pg_temp.ok((public.supply_pick_of((select id from ids where shop_name = 'Flush bolt 6" radius bottom Black'))->>'item') = 'Flush Bolt · 6" Radius Bottom', 'flush bolt maps');
select pg_temp.ok((public.supply_pick_of((select id from ids where shop_name = 'Hinge 3" 5/8 radius Black'))->>'item') = '3" Hinge · 5/8" Radius', 'hinge maps');
select pg_temp.ok(jsonb_array_length(public.supply_codes_list('hardware')) = (select count(*) from ids i join public.supply_items s on s.id = i.id where s.category = 'hardware'), 'list has every hardware item');
select pg_temp.ok((select (x->>'pack')::numeric from jsonb_array_elements(public.supply_codes_list('hardware')) x where (x->>'item_id')::uuid = (select id from ids where shop_name = 'Hinge 3" 5/8 radius Black')) = 2, 'hinge pack defaults to 2');

-- hinge: saved, pick list knows it, photo from the lookup
select pg_temp.ok((public.supply_code_add((select id from ids where shop_name = 'Hinge 3" 5/8 radius Black'), '062703282329', 2)->>'ok')::boolean, 'add hinge code');
select pg_temp.ok((select item || '|' || colour || '|' || pack_qty from public.hw_codes where code = 'G:00062703282329') = '3" Hinge · 5/8" Radius|Matte Black|2', 'hinge code on pick hardware');
select pg_temp.ok((select photo_url from public.supply_codes where code = 'G:00062703282329') = 'https://x/h.jpg', 'photo copied');
select pg_temp.ok((public.supply_code_add((select id from ids where shop_name = 'Hinge 3" 5/8 radius Black'), '062703282329')->>'already')::boolean, 'same code again = already');
select pg_temp.ok(not (public.supply_code_add((select id from ids where shop_name = 'Hinge 3" square Black'), '062703282329')->>'ok')::boolean, 'code on another item refused');
select pg_temp.ok(not (public.supply_code_add((select id from ids where shop_name = 'Bypass track 72"'), 'ABC12')->>'ok')::boolean, 'not a bar code refused');

-- track pack 1, round pull fills a Round (Back) row
select pg_temp.ok((public.supply_code_add((select id from ids where shop_name = 'Bypass track 96"'), '012345678905', 1)->>'pick')::boolean, 'track code goes to pick hardware');
select pg_temp.ok((public.supply_code_add((select id from ids where shop_name = 'Finger pull round Aged Bronze'), '00012345678912', 1)->>'ok')::boolean, 'pull code saved');

-- a non hardware item: saved, nothing on pick hardware
select pg_temp.ok((public.supply_code_add((select i.id from ids i join public.supply_items s on s.id = i.id where s.category = 'shop' limit 1), '98765432', 30)->>'pick')::boolean = false, 'shop item saved, not a pick item');
select pg_temp.ok((select pack_qty from public.supply_codes where code = 'G:00000098765432') = 30, 'pack size kept');
select pg_temp.ok(not exists (select 1 from public.hw_codes where code = 'G:00000098765432'), 'shop code not on pick hardware');

-- picking ticks by scan: hinge and track on 5205 (Access 5207)
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00012345678912')->>'picked') = '1', 'round pull box ticks on pick hardware');
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00012345678905')->>'picked') = '1', 'track box ticks on pick hardware');
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00062703282329')->>'picked') = '2', 'hinge box ticks 2');

-- who can see
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false);
select pg_temp.ok(public.supply_codes_list('hardware') is null, 'sales cannot list');
select pg_temp.ok((select count(*) from public.supply_codes) = 0, 'sales reads no codes');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', false);
select pg_temp.ok(public.supply_codes_list('sanding') is not null and public.supply_codes_list('hardware') is null, 'sanding role: sanding list only');

-- remove
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok((public.supply_code_remove('G:00062703282329')->>'ok')::boolean, 'remove');
select pg_temp.ok(not exists (select 1 from public.supply_codes where code = 'G:00062703282329'), 'removed from the item');
reset role;
select pg_temp.ok(not exists (select 1 from public.hw_codes where code = 'G:00062703282329'), 'removed from pick hardware too');
reset role;
select pg_temp.ok(not has_table_privilege('authenticated', 'public.supply_codes', 'insert'), 'no direct insert');

-- SCAN IN STOCK: corner protectors 30 a box, PO for 40 open
insert into public.supply_orders (id, category, po_no, status) values ('aaaaaaaa-0000-0000-0000-000000000001', 'packaging', 'PKG-T1', 'requested');
insert into public.supply_order_lines (id, order_id, item_id, shop_name, unit, qty)
  values ('bbbbbbbb-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', (select id from ids where shop_name = 'Corner protectors'), 'Corner protectors', 'piece', 40);
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok((public.supply_code_add((select id from ids where shop_name = 'Corner protectors'), '061045191894', 30)->>'ok')::boolean, 'corner protector code');
create temp table sc as select public.supply_stock_scan('061045191894') r;
select pg_temp.ok((select (r->>'qty')::numeric = 30 and (r->>'loose')::numeric = 0 and r->'pos' = '["PKG-T1"]' from sc), 'first box received against the PO');
insert into sc select public.supply_stock_scan('061045191894');
select pg_temp.ok((select (r->>'loose')::numeric from sc offset 1) = 20, 'second box: 10 finish the PO, 20 loose');
reset role;
select pg_temp.ok((select status from public.supply_orders where po_no = 'PKG-T1') = 'received', 'PO received when all in');
select pg_temp.ok((select sum(qty) from public.supply_receipts where line_id = 'bbbbbbbb-0000-0000-0000-000000000001') = 40, 'never more than the PO');
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok((public.supply_stock_scan_undo((select (r->>'id')::uuid from sc offset 1))->>'ok')::boolean, 'undo second box');
reset role;
select pg_temp.ok((select sum(qty) from public.supply_receipts where line_id = 'bbbbbbbb-0000-0000-0000-000000000001') = 30
  and (select status from public.supply_orders where po_no = 'PKG-T1') = 'requested', 'undo takes the receipt back and reopens the PO');
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok((public.supply_stock_scan('99999999')->>'unknown')::boolean, 'unknown code says add it first');
select pg_temp.ok(not (public.supply_stock_scan('hello')->>'ok')::boolean, 'not a bar code');
select pg_temp.ok((public.supply_stock_scan('98765432')->>'loose')::numeric = 30, 'no PO: all loose');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false);
select pg_temp.ok((select count(*) from public.supply_stock_scans) = 0, 'sales sees no scans');
reset role;
select pg_temp.ok(not has_table_privilege('authenticated', 'public.supply_stock_scans', 'insert'), 'no direct scan insert');
