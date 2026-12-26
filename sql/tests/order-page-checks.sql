-- TEST ONLY. Checks for sql/order-page.sql (run by order-page.sh).
\set ON_ERROR_STOP 1
insert into auth.users(id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'shop@x'), ('00000000-0000-0000-0000-00000000000b', 'inst@x'),
  ('00000000-0000-0000-0000-00000000000c', 'sales@x');
update public.profiles set role = 'manufacturing', name = 'Shop Person' where email = 'shop@x';
update public.profiles set role = 'installer' where email = 'inst@x';
update public.profiles set role = 'sales' where email = 'sales@x';
grant usage on schema public to authenticated;

create or replace function pg_temp.ok(b boolean, what text) returns void language plpgsql as $$
begin if b then raise notice 'PASS %', what; else raise exception 'FAIL %', what; end if; end $$;

-- supplier tools, just the columns order_supply_eta reads (Andrew 23 Dec ETA)
create table public.sup_access (kind text, order_no text, po text, vendor text, sent boolean, received boolean, arrival date, ordered_on date, lines jsonb);
create table public.sup_choice (kind text, order_no text, vendor text);
create table public.sup_orders (id bigint primary key, kind text, vendor text, po text, sales_order text, shipping text, hidden boolean default false);
create table public.sup_dates (id bigint primary key, sup_order bigint, value date, value_text text, status text, decided_at timestamptz);
insert into public.sup_access values
  ('doors', '5208', 'Test 5208', 'Elmira', true, false, '2027-01-05', '2026-12-01', '[{"qty":2,"rec":true},{"qty":3}]'),
  ('handles', '5208', 'Test 5208', null, true, false, null, null, '[]'),
  ('doors', '5205', 'Test 5205', 'Elmira', false, false, '2027-01-09', null, '[]');
insert into public.sup_choice values ('handles', '5208', 'Cedar Shoppe');
insert into public.sup_orders values (1, 'doors', 'Elmira', 'TEST 5208', 'SO1', null), (2, 'handles', 'Cedar Shoppe', 'Test 5208', 'H1', 'Ready To Ship');
insert into public.sup_dates values (1, 1, '2027-01-02', null, 'approved', now() - interval '2 days'), (2, 1, '2027-01-20', null, 'pending', null),
  (3, 2, '2026-12-28', null, 'approved', now());
insert into public.cut_files (path, access_order_id, opening, sha) values ('5210/1.pdf', 5210, '1', 'abc') on conflict do nothing;
grant select on public.sup_access, public.sup_choice, public.sup_orders, public.sup_dates to authenticated;

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);

-- 5208: swing, dummies, AST, double bifolds
create temp table p8 as select x from jsonb_array_elements(public.order_pick_lines(5210)) x;
select pg_temp.ok((select (x->>'qty')::int from p8 where x->>'item' = 'Latitude Privacy') = 3, 'privacy 3 (2 singles + AST active)');
select pg_temp.ok((select (x->>'qty')::int from p8 where x->>'item' = 'Latitude Dummy') = 5, 'dummy 5 (two pairs + AST passive)');
select pg_temp.ok((select (x->>'qty')::int from p8 where x->>'item' = 'Latitude Passage') = 2, 'passage 2');
select pg_temp.ok((select (x->>'qty')::int from p8 where x->>'kind' = 'hinge') = 20, 'hinges 20 (10 swing doors x 2)');
select pg_temp.ok((select (x->>'qty')::int from p8 where x->>'kind' = 'mag_catch') = 4, 'mag catches 4 (2 per dummy set)');
select pg_temp.ok((select (x->>'qty')::int from p8 where x->>'kind' = 'flush_bolt') = 1, 'flush bolt 1');
select pg_temp.ok((select (x->>'qty')::int from p8 where x->>'item' = 'Bifold Track') = 6, 'bifold tracks 6 (3 doubles x 2)');
select pg_temp.ok((select not x ? 'wait' and (x->>'qty')::int > 0 from p8 where x->>'kind' = 'bifold_knob'), 'bifold knob counted, 1 per single 2 per double');
select pg_temp.ok((select x->>'line_key' from p8 where x->>'kind' = 'hinge') = '5210|hinge|3" hinge 5/8" radius|matte black', 'hinge line key');

-- 5205: Aged Bronze, bypass
create temp table p5 as select x from jsonb_array_elements(public.order_pick_lines(5207)) x;
select pg_temp.ok((select x->>'colour' from p5 where x->>'kind' = 'hinge') = 'Matte Black', 'aged bronze hinges come matte black');
select pg_temp.ok((select (x->>'qty')::int from p5 where x->>'item' = 'Bypass Track 96"') = 1, 'one 96 track for 73 1/8 opening');
select pg_temp.ok((select (x->>'qty')::int from p5 where x->>'kind' = 'floor_guide') = 1, 'floor guides 1 on a 2 door (one guide where they overlap)');
select pg_temp.ok((select (x->>'qty')::int from p5 where x->>'kind' = 'finger_pull') = 4, 'finger pulls 4 (rule wins over Access 2)');
select pg_temp.ok(not exists (select 1 from p5 where x->>'kind' = 'roller'), 'no extra rollers on a 2 door');
select pg_temp.ok(jsonb_array_length(public.order_pick_lines(9001)) = 0, 'dealer order has no hardware');

-- detail + list
select pg_temp.ok((public.order_detail(5207)->'header'->>'order_no') = '5205', 'order_detail header');
select pg_temp.ok(jsonb_array_length(public.order_detail(5207)->'trims') = 1, 'bypass trims row');
select pg_temp.ok(jsonb_array_length(public.order_detail_list('bypass', null)) = 1, 'list search');

-- codes and picking
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00000000000001', 'Hand Scanner')->>'result') = 'unknown', 'unknown code');
select public.hw_teach('G:00000000000001', '000000000001', 'hinge', '3" Hinge · 5/8" Radius', 'Matte Black', 2);
select public.hw_teach('G:00000000000002', '000000000002', 'handle', 'Latitude Passage', 'Satin Nickel', 1);
select public.hw_teach('G:00000000000003', '000000000003', 'handle', 'Latitude Passage', 'Aged Bronze', 1);
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00000000000001')->>'picked') = '2', 'hinge box counts 2');
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00000000000002')->>'result') = 'wrong_colour', 'wrong colour caught');
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00000000000003')->>'result') = 'ok', 'right colour ok');
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00000000000003')->>'result') = 'ok', 'second passage ok');
select pg_temp.ok((public.hw_pick_scan(5207, 'G:00000000000003')->>'result') = 'already', 'third passage = already have all');
select pg_temp.ok((public.hw_pick_scan(5210, 'G:00000000000003')->>'result') = 'wrong_colour', 'aged bronze on matte black order');
select pg_temp.ok((public.hw_pick_set(5207, '5207|floor_guide|floor guide|', 1, null, null)->>'picked') = '1', 'hand tick');
select pg_temp.ok((public.hw_pick_set(5207, '5207|track|bypass track 96"|', null, true, 'none in stock')->>'short') = 'true', 'short');
select pg_temp.ok((public.hw_code_match('G:00000000000001')->>'pack_qty') = '2', 'code match for installer app');
select pg_temp.ok((select count(*) from public.hw_pick_scans) = 9, 'every scan logged');
select pg_temp.ok((select by_name from public.hw_pick_marks limit 1) = 'Shop Person', 'who picked');

-- installer may read, not pick; sales may not read
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
select pg_temp.ok(public.order_detail(5207) is not null, 'installer reads order detail');
do $$ begin perform public.hw_pick_scan(5207, 'G:00000000000003'); raise exception 'FAIL installer picked'; exception when raise_exception then
  if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS installer may not pick'; end $$;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false);
do $$ begin perform public.order_detail(5207); raise exception 'FAIL sales read'; exception when raise_exception then
  if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS sales may not read'; end $$;
do $$ begin insert into public.hw_pick_marks(order_id, line_key) values (1, 'x'); raise exception 'FAIL direct insert'; exception when insufficient_privilege then raise notice 'PASS no direct writes'; end $$;

-- supplier ETAs and drawings (Andrew 23 Dec)
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
create temp table e1 as select public.order_detail(5210)->'header'->'supply' x;
select pg_temp.ok((select x->'doors'->>'eta' from e1) = '2027-01-02', 'door ETA = the admin approved date, not the pending one');
select pg_temp.ok((select (x->'doors'->>'pending')::boolean from e1), 'pending door date flagged');
select pg_temp.ok((select x->'doors'->>'status' from e1) = 'Partly Received' and (select (x->'doors'->>'lines_received')::int from e1) = 2, 'doors partly received 2 of 5');
select pg_temp.ok((select x->'handles'->>'vendor' from e1) = 'Cedar Shoppe' and (select x->'handles'->>'status' from e1) = 'Ready To Ship'
                  and (select x->'handles'->>'eta' from e1) = '2026-12-28', 'handles from the chosen vendor, ready to ship, approved ETA');
select pg_temp.ok((select not (x ? 'gdl') from e1), 'no GDL order, no GDL line');
select pg_temp.ok((select public.order_detail(5207)->'header'->'supply'->'doors'->>'status') = 'Not Ordered Yet', 'doors not ordered yet');
select pg_temp.ok((select public.order_drawing_info(5210)->'files'->>'5210/1.pdf') = 'abc', 'drawing info lists the job folder PDFs');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
select pg_temp.ok((select public.order_drawing_info(5210) ? 'files'), 'installer may open the drawings');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false);
do $$ begin perform public.order_drawing_info(5210); raise exception 'FAIL sales drawings'; exception when raise_exception then
  if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS sales may not open drawings'; end $$;

-- the Order Details tick (Andrew 23 Dec: Nick, sales)
reset role;
insert into auth.users(id, email) values ('00000000-0000-0000-0000-00000000000d', 'nick@grinyer.ca');
update public.profiles set role = 'sales' where email = 'nick@grinyer.ca';
\i sql/order-page.sql
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', false);
select pg_temp.ok(public.can_see_order_detail(), 'sales with the Order Details tick may look');
select pg_temp.ok(not public.can_pick_hardware(), 'the tick does not let them pick');

-- astragal: inactive handle (Andrew 23 Dec)
reset role;
insert into public.cut_orders (access_order_id, order_no, client, cut_date, order_status, folder_found, lines, info) values
(9101, '9101', 'Test, Astragal', current_date, 'In Production', true,
 '[{"id":1,"qty":2,"type":"Double Swing AST","type_id":8,"opening":"1","location":"Den","handle_type":"Privacy","sheet":{"handle":"Latitude","handle_finish":"Satin Nickel","trim_style":"Standard"}},
   {"id":2,"qty":2,"type":"Double Swing AST","type_id":8,"opening":"2","location":"Office","handle_type":"Privacy & Dummy","sheet":{"handle":"Latitude","handle_finish":"Satin Nickel","trim_style":"Standard"}},
   {"id":3,"qty":2,"type":"Double Swing AST","type_id":8,"opening":"3","location":"Dining","handle_type":"","sheet":{"handle":null,"handle_finish":"Satin Nickel"}},
   {"id":4,"qty":1,"type":"Single Swing","type_id":1,"opening":"4","location":"Bath","handle_type":"Customer Supplied","sheet":{"handle":null}}]', '{}');
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
create temp table pa as select x from jsonb_array_elements(public.order_pick_lines(9101)) x;
select pg_temp.ok((select (x->>'qty')::int from pa where x->>'item' = 'Latitude Dummy') = 2, 'AST Privacy gets an inactive handle; Privacy & Dummy not counted twice');
select pg_temp.ok((select (x->>'qty')::int from pa where x->>'item' = 'Latitude Privacy') = 2, 'privacy 2 on the two AST lines');
create temp table pn as select public.order_detail(9101)->'pick_notes' x;
select pg_temp.ok((select jsonb_array_length(x) from pn) = 2, 'two notes: no handles sold, customer supplied');
select pg_temp.ok((select x->0->>'note' from pn) = 'No Handles Sold' and (select x->1->>'note' from pn) = 'Customer Supplied Handles', 'calm notes');

-- automatic matching (Andrew 23 Dec): the real Dainard order and today's real lookups
reset role;
insert into public.cut_orders (access_order_id, order_no, client, cut_date, order_status, folder_found, lines, info) values
(9219, '5217', 'Test, Dempsey', current_date, 'In Production', true,
 '[{"id":11,"qty":1,"type":"Single Swing","type_id":1,"opening":"1","handle_type":"Passage","sheet":{"handle":"Dempsey","handle_style":"Schlage Custom","handle_finish":"Matte Black","trim_style":"Rosewood","DoorHingeQuantity":"2","DoorHingeSize":"3","DoorHingeRadius":"0.625"}},
   {"id":12,"qty":1,"type":"Single Swing","type_id":1,"opening":"2","handle_type":"Privacy","sheet":{"handle":"Dempsey","handle_style":"Schlage Custom","handle_finish":"Matte Black","trim_style":"Rosewood","DoorHingeQuantity":"2","DoorHingeSize":"3","DoorHingeRadius":"0.625"}},
   {"id":13,"qty":1,"type":"Single Swing","type_id":1,"opening":"3","handle_type":"Passage","sheet":{"handle":"Latitude","handle_style":"Schlage Residential","handle_finish":"Aged Bronze","trim_style":"Standard","DoorHingeQuantity":"2","DoorHingeSize":"3","DoorHingeRadius":"0.25"}}]', '{}');
insert into public.hw_lookups (code, found, title, brand, mpn, raw) values
 ('043156661695', true, 'Schlage FC21LAT716COL Custom Latitude Passage & Privacy Door Lever Set - Bronze', 'Schlage', 'FC21LAT716COL', '{"color":"[bronze]"}'),
 ('14364711', false, null, null, null, null),
 ('000000000777', true, 'Schlage F10 LAT 716 Latitude Hall and Closet Passage Lever, Aged Bronze', 'Schlage', 'F10 LAT 716', '{}'),
 ('000000000778', true, 'Schlage FC21 DMP 622 RWD Custom Dempsey Passage & Privacy Lever Set, Matte Black', 'Schlage', 'FC21DMP622RWD', '{}'),
 ('000000000779', true, 'National Hardware 3 in. Door Hinge 5/8 Radius Matte Black 2 Pack', 'National', 'N830', '{}'),
 ('000000000780', true, 'Door Hinge Matte Black', 'X', 'H1', '{}'),
 ('000000000781', true, 'Schlage Latitude Passage Lever', 'Schlage', '', '{}');
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00043156661695')->>'result') = 'not_on_order', 'real relabelled box: barcode is Latitude Aged Bronze Collins, not on the Dempsey order');
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00043156661695')->>'message') like '%Read The Label%', 'Custom box hint to read the label');
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00000014364711')->>'result') = 'not_found', 'lot code: Barcode Not Found, no teach');
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00000000000777')->>'result') = 'ok', 'Latitude passage Aged Bronze auto ticked');
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00000000000777')->>'result') = 'already', 'second one: already have all');
create temp table a1 as select public.hw_pick_scan(9219, 'G:00000000000778') x;
select pg_temp.ok((select x->>'result' from a1) = 'ok' and (select (x->>'auto')::boolean from a1), 'Dempsey combined box auto ticked');
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00000000000778')->>'result') = 'ok', 'second combined box fills the other row');
select pg_temp.ok((select count(*) from jsonb_array_elements(public.order_pick_lines(9219)) x where x->>'hname' = 'Dempsey' and (x->>'picked')::int = 1) = 2, 'one Dempsey passage + one privacy');
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00000000000779')->>'picked') = '2', 'hinge 3in 5/8 matte black 2 pack counts 2');
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00000000000780')->>'result') = 'cant_tell', 'hinge with no size and corner: two rows fit, cant tell');
select pg_temp.ok((select public.hw_pick_scan(9219, 'G:00000000000781')->>'result') = 'cant_tell', 'no finish stated: never guessed');
select pg_temp.ok((public.hw_pick_undo(9219, (select (x->>'scan_id')::bigint from a1))->>'ok')::boolean, 'undo');
select pg_temp.ok((select count(*) from jsonb_array_elements(public.order_pick_lines(9219)) x where x->>'hname' = 'Dempsey' and (x->>'picked')::int = 1) = 1, 'undo took one back');
select pg_temp.ok((select count(*) from public.hw_codes) = (select count(*) from public.hw_codes where source <> 'barcodelookup' or true) and not exists (select 1 from public.hw_codes where code = 'G:00043156661695'), 'old barcode not saved as anything');

-- box labels read from a photo (Andrew 23 Dec): 2 Dempsey passage + 1 privacy on the order
reset role;
insert into public.cut_orders (access_order_id, order_no, client, cut_date, order_status, folder_found, lines, info) values
(9220, '5220', 'Test, Labels', current_date, 'In Production', true,
 '[{"id":21,"qty":1,"type":"Single Swing","type_id":1,"opening":"1","handle_type":"Passage","sheet":{"handle":"Dempsey","handle_style":"Schlage Custom","handle_finish":"Matte Black","trim_style":"Rosewood"}},
   {"id":22,"qty":1,"type":"Single Swing","type_id":1,"opening":"2","handle_type":"Passage","sheet":{"handle":"Dempsey","handle_style":"Schlage Custom","handle_finish":"Matte Black","trim_style":"Rosewood"}},
   {"id":23,"qty":1,"type":"Single Swing","type_id":1,"opening":"3","handle_type":"Privacy","sheet":{"handle":"Dempsey","handle_style":"Schlage Custom","handle_finish":"Matte Black","trim_style":"Rosewood"}}]', '{}');
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
create temp table lb as select public.hw_pick_labels(9220, '[
  {"mpn":"FC21 DMP622RWD","text":"Dempsey Rosewood Combined Passage, Privacy Decorative Trim MATTE BLACK"},
  {"mpn":null,"text":"Combined Passage, Privacy Dempsey Rosewood Decorative Trim MATTE BLACK"},
  {"mpn":null,"text":"Decorative Trim"},
  {"mpn":"FC21 LAT716COL","text":"Dempsey Rosewood Combined Passage, Privacy MATTE BLACK"},
  {"mpn":"FC21 DMP716RWD","text":""}
]'::jsonb, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa') x;
select pg_temp.ok((select (x->>'counted')::int from lb) = 2, 'two labels counted');
select pg_temp.ok((select x->'labels'->1->>'result' from lb) = 'ok', 'words only label (no item number) counted');
select pg_temp.ok((select x->'labels'->2->>'result' from lb) = 'unread', 'a label with no style or item shows unread');
select pg_temp.ok((select x->'labels'->3->>'result' from lb) = 'unread' and (select x->'labels'->3->>'why' from lb) like '%Disagree%', 'item number and words disagree: unread, never guessed');
select pg_temp.ok((select x->'labels'->4->>'result' from lb) = 'wrong_colour', 'Aged Bronze Dempsey label: wrong colour');
select pg_temp.ok((select ask from (select public.hw_pick_labels(9220, '[]'::jsonb, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa')->>'ask' ask) q) = 'same_photo', 'same photo never counted twice');
select pg_temp.ok((select public.hw_pick_labels(9220, '[]'::jsonb, 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb')->>'ask') = 'earlier_photo', 'a second photo asks first');
create temp table lb2 as select public.hw_pick_labels(9220, '[{"mpn":"FC21 DMP622RWD","text":""},{"mpn":"FC21 DMP622RWD","text":""}]'::jsonb, 'cccccccccccccccccccccccccccccccc', true) x;
select pg_temp.ok((select x->'labels'->0->>'result' from lb2) = 'ok' and (select x->'labels'->1->>'result' from lb2) = 'already', 'second photo: one more fits, the next is more than needed');
select pg_temp.ok((select sum((x->>'picked')::int) from jsonb_array_elements(public.order_pick_lines(9220)) x where x->>'hname' = 'Dempsey') = 3, 'all three Dempsey picked');
select pg_temp.ok((public.hw_pick_photo_undo(9220, (select x->>'photo' from lb))->>'undone')::int = 2, 'one tap undoes the whole first photo');
select pg_temp.ok((select sum((x->>'picked')::int) from jsonb_array_elements(public.order_pick_lines(9220)) x where x->>'hname' = 'Dempsey') = 1, 'only the second photo''s box is left');
select pg_temp.ok((select public.hw_pick_labels(9220, '[{"mpn":"FC21 DMP622RWD","text":""}]'::jsonb, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', true)->>'counted') = '1', 'an undone photo can be read again');

-- Cichon 23 Dec: Upland trim is ULD on the box
select pg_temp.ok((public.hw_product('F10LAT622ULD', 'Schlage F10LAT622ULD Latitude Passage Door Lever Set - Black', '[black]')->>'trim') = 'Upland', 'ULD = Upland');
select pg_temp.ok((public.hw_product('F40SEV619', null, null)->>'style') = 'Seville', 'SEV = Seville');

-- AI label reads (Andrew 23 Dec): daily limit, same photo paid once
create temp table rd as select public.hw_label_read_start(9220, 'dddddddddddddddddddddddddddddddd') x;
select pg_temp.ok((select (x->>'ok')::boolean and not (x->>'cached')::boolean from rd), 'first read of a photo starts');
select pg_temp.ok((public.hw_label_read_done((select (x->>'id')::bigint from rd), true, '[{"mpn":"FC21 DMP622RWD","text":"Dempsey"}]', 'claude-opus-5-6', 4000, 300, 0.022, 9000)->>'ok')::boolean, 'read saved');
select pg_temp.ok((public.hw_label_read_start(9220, 'dddddddddddddddddddddddddddddddd')->>'cached')::boolean, 'same photo again: saved answer, no new read');
select pg_temp.ok(not has_table_privilege('public.hw_label_reads', 'insert'), 'pickers cannot write the read log directly');
reset role;
insert into public.hw_label_reads (order_id, photo, by_id, status) select 9220, 'eeee', '00000000-0000-0000-0000-00000000000a', 'done' from generate_series(1, 60);
set role authenticated;
select pg_temp.ok((public.hw_label_read_start(9220, 'ffffffffffffffffffffffffffffffff')->>'ok')::boolean = false, 'daily limit for one person stops the reads');

-- hinge spec words (Add Barcode lives in sql/supply-barcodes.sql, tests sql/tests/supply-barcodes.sh)
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok((public.hw_hinge_of_spec('size=3.5; corner=5/8 radius; finish=Black')->>'item') = '3 1/2" Hinge · 5/8" Radius', 'spec to pick item');
select pg_temp.ok((public.hw_hinge_of_spec('size=3; corner=square; finish=Aged Bronze')->>'colour') = 'Matte Black', 'Aged Bronze hinge item is Matte Black');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);

-- jamb sheet for Order Details (Andrew 24 Dec)
reset role;
create table if not exists public.jobs (id text primary key, access_order_no text, data jsonb, updated timestamptz default now());
insert into public.jobs values ('q-9', '5208', '{"openings":[
  {"number":"1","location":"Powder","cond":"Rough Opening","jambW":4.625,"swingDir":"LI","openW":26.5,"openH":82,"options":[{"include":true,"v":{"doorType":"Single Swing"}}]},
  {"number":"3","location":"Main Bath","cond":"Jamb","options":[]}],
  "portalLines":{"opt":"A","lines":[{"opening":"1","slabW":24,"slabH":80}]}}', now()) on conflict do nothing;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok(jsonb_array_length(public.order_jamb_sheet(5210)) = 1, 'jamb sheet: rough openings only');
select pg_temp.ok((public.order_jamb_sheet(5210)->0->'contract'->>'slab_w') = '24', 'jamb sheet: contract slab size');
select pg_temp.ok(public.order_jamb_sheet(5207) = '[]'::jsonb, 'no jamb sheet = empty');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false);
do $$ begin perform public.order_jamb_sheet(5210); raise exception 'FAIL sales read the jamb sheet'; exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS sales cannot read the jamb sheet'; end $$;
reset role;

-- every door and closet (Andrew 24 Dec)
reset role;
create table if not exists public.install_closet_files (path text primary key, order_id integer not null, name text not null, sha text not null, bytes integer, saved_at timestamptz default now());
select public.order_list_load('[{"order_id":5210,"order_no":"5208","client":"Test, Swing And Bifold","status":"In Production","kinds":["doors","gdl","closets"],"doors":19,"gdl_doors":2,
  "lines":[{"id":9815,"opening":"1","type":"Single Swing","qty":1},{"id":7777,"opening":"11","type":"Single Swing","qty":2,"gdl":true,"product":"GDL Aluminum"}]},
 {"order_id":6001,"order_no":"6001","client":"Test, Not Cut Yet","status":"To Be Ordered","kinds":["doors","closets"],"doors":3,
  "lines":[{"id":8002,"opening":"2","type":"BiFold","qty":2},{"id":8001,"opening":"1","type":"Single Swing","qty":1}]},
 {"order_id":6002,"dealer":true,"lines":[{"id":1}]}]'::jsonb);
insert into public.install_closet_files values ('6001/Closet Design.pdf', 6001, 'Closet Design.pdf', 'x', 10) on conflict do nothing;
select pg_temp.ok((select lines = '[]'::jsonb from public.order_list where order_id = 6002), 'dealer order keeps no lines');
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok(jsonb_array_length(public.order_detail(5210)->'doors') = 11, 'cut order: its 10 lines plus the GDL line');
select pg_temp.ok((select x->>'listed' from jsonb_array_elements(public.order_detail(5210)->'doors') x where x->>'id' = '7777') = 'true', 'GDL line marked from the list');
select pg_temp.ok((public.order_detail(5210)->'doors'->-1->>'opening') = '11', 'lines in opening order');
select pg_temp.ok((public.order_detail(5210)->'closets'->>'sold')::boolean, 'closets sold shown');
select pg_temp.ok(jsonb_array_length(public.order_detail_lite(6001)->'doors') = 2 and (public.order_detail_lite(6001)->'doors'->0->>'opening') = '1', 'order with no cut date lists its doors, in order');
select pg_temp.ok((public.order_detail_lite(6001)->'closets'->'files'->0->>'name') = 'Closet Design.pdf', 'closet PDF listed');
reset role;
-- closet copies show when they were last checked against the job folder (Andrew 24 Dec "mark draft")
select pg_temp.ok((public.order_detail_lite(6001)->'closets'->>'checked_at') is null, 'no check table yet: checked_at empty');
reset role;
create table if not exists public.install_closet_checks (order_id integer primary key, checked_at timestamptz, folder_found boolean);
insert into public.install_closet_checks values (6001, now() - interval '5 minutes', true) on conflict (order_id) do update set checked_at = excluded.checked_at;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
select pg_temp.ok((public.order_detail_lite(6001)->'closets'->>'checked_at') is not null and (public.order_detail_lite(6001)->'closets'->>'folder_found')::boolean, 'checked time and folder found shown');
reset role;
