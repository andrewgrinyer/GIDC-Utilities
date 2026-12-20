-- TEST ONLY. Checks for sql/change-orders.sql (change-orders.sh), run after
-- sold-to-portal.sh has made the orders (j-signed: door 1 bifold Extra White,
-- Bifold Knob Matte Black; door 3 single swing Extra White).
\set ON_ERROR_STOP 1
select o.id as oid from dealer_orders o join measurement_portal_orders m on m.order_id = o.id where m.job_id = 'j-signed' \gset
select set_config('t.oid', :'oid', false) is not null as kept;
select o.form -> 'rows' -> 0 ->> 'id' as r1, o.form -> 'rows' -> 1 ->> 'id' as r3 from dealer_orders o where o.id = :'oid' \gset
-- the tick: in the view, only an administrator changes it
select case when exists (select 1 from information_schema.columns where table_name = 'portal_users' and column_name = 'change_order')
             and exists (select 1 from information_schema.columns where table_name = 'portal_users' and column_name = 'measure_tech')
  then 'PASS portal_users has the Change Order and Measure Tech ticks' else 'FAIL view columns' end;
insert into auth.users(id, email) values (md5('ashley')::uuid, 'ashley@x.ca');
update profiles set name = 'Ashley Office', role = 'user' where id = md5('ashley')::uuid;
set role authenticated;
select set_config('request.jwt.claim.sub', md5('ashley')::uuid::text, false);
do $$ declare n int; begin update profiles set change_order = true where id = md5('ashley')::uuid; get diagnostics n = row_count;
  if n > 0 then raise exception 'FAIL staff ticked themselves'; end if; raise notice 'PASS staff cannot tick Change Order (no row changed)';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS staff cannot tick Change Order: %', sqlerrm; end $$;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
update profiles set change_order = true where id = md5('ashley')::uuid;
reset role;
select case when change_order then 'PASS an administrator ticks Change Order' else 'FAIL admin tick' end from profiles where id = md5('ashley')::uuid;

-- the tech changes door 3 to Chantilly Lace and door 1's handle finish, no signature yet
set role authenticated;
select set_config('request.jwt.claim.sub', md5('tech')::uuid::text, false);
select gidc_fm_save(:'oid'::uuid, jsonb_build_object(
  :'r1', jsonb_build_object('final', jsonb_build_object('handle', 'changed', 'newHandle', jsonb_build_object('hwColour', 'Satin Nickel')), 'set', '{}'::jsonb),
  :'r3', jsonb_build_object('final', jsonb_build_object('paintColour', 'Chantilly Lace'), 'set', jsonb_build_object('paintColour', 'Chantilly Lace'))),
  '{"confirmedBy":"Kevin Tech"}'::jsonb) is not null as saved;
do $$ begin perform gidc_fm_change_order(current_setting('t.oid')::uuid);
  raise exception 'FAIL filed without a signature';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS no signature, no request: %', sqlerrm; end $$;
-- signed for the colour only
select gidc_fm_save(:'oid'::uuid, '{}'::jsonb, '{"confirmedBy":"Kevin Tech","colourSignOff":{"name":"Mary Smith","sig":"data:image/png;base64,AAAA","at":"2026-12-19T15:00:00Z",
  "colours":[{"colour":"Extra White","doors":["1","3"],"ok":false,"to":"Chantilly Lace"}]}}'::jsonb) is not null as saved;
do $$ begin perform gidc_fm_change_order(current_setting('t.oid')::uuid);
  raise exception 'FAIL filed with the hardware unsigned';
exception when others then if sqlerrm like 'FAIL%' then raise; end if;
  if sqlerrm like '%Door 1 hardware%' and sqlerrm not like '%Door 3%' then raise notice 'PASS hardware needs the signature too: %', sqlerrm;
  else raise exception 'FAIL wrong message %', sqlerrm; end if; end $$;
-- signed for both
select gidc_fm_save(:'oid'::uuid, '{}'::jsonb, '{"confirmedBy":"Kevin Tech","colourSignOff":{"name":"Mary Smith","sig":"data:image/png;base64,AAAA","at":"2026-12-19T15:00:00Z",
  "colours":[{"colour":"Extra White","doors":["1","3"],"ok":false,"to":"Chantilly Lace"}],
  "hardware":[{"opening":"1","handleType":"","handleStyle":"","hwColour":"Satin Nickel"}]}}'::jsonb) is not null as saved;
select (gidc_fm_change_order(:'oid'::uuid)) ->> 'id' as coid \gset
select set_config('t.coid', :'coid', false) is not null as kept;
reset role;
select case when c.status = 'waiting' and jsonb_array_length(c.changes) = 2
             and c.changes -> 0 ->> 'kind' = 'hardware' and c.changes -> 0 ->> 'was' = 'Bifold Knob, Matte Black' and c.changes -> 0 ->> 'now' = 'Bifold Knob, Satin Nickel'
             and c.changes -> 1 ->> 'kind' = 'colour' and c.changes -> 1 ->> 'was' = 'Extra White' and c.changes -> 1 ->> 'now' = 'Chantilly Lace'
             and c.rep_name = 'Michael Sparaco' and c.customer = 'Mary Smith' and c.sign_off ->> 'sig' like 'data:image/png%' and c.sent_by_name = 'Kevin Tech'
  then 'PASS request filed: door 1 hardware and door 3 colour, against the signed contract' else 'FAIL request ' || row_to_json(c)::text end
  from change_orders c where id = :'coid';
select case when form -> 'changeOrder' ->> 'status' = 'waiting' then 'PASS the portal order shows it waiting' else 'FAIL order flag' end from dealer_orders where id = :'oid';
set role authenticated;
select set_config('request.jwt.claim.sub', md5('tech')::uuid::text, false);
select case when (gidc_fm_change_order(:'oid'::uuid)) ->> 'same' = 'true' then 'PASS confirming again files nothing new' else 'FAIL twice' end;
select case when (gidc_fm_co_status(:'oid'::uuid)) ->> 'status' = 'waiting' and (gidc_fm_co_status(:'oid'::uuid)) -> 'sign_off' ->> 'sig' is null
  then 'PASS the tech sees it waiting (no signature sent back)' else 'FAIL fm status' end;
do $$ begin perform gidc_co_decide(current_setting('t.coid')::uuid, 'approved', null, 1, 1, 1); raise exception 'FAIL the tech decided';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS the tech cannot decide: %', sqlerrm; end $$;
do $$ begin perform gidc_co_list('j-signed'); raise exception 'FAIL the tech listed'; exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS a tech only login cannot list them in the Quotation Utility'; end $$;
-- a rep sees it, cannot decide
select set_config('request.jwt.claim.sub', md5('michael')::uuid::text, false);
select case when (gidc_co_list('j-signed') ->> 'may_decide') = 'false' and jsonb_array_length(gidc_co_list('j-signed') -> 'items') = 1
  then 'PASS the rep sees the request, may not decide' else 'FAIL rep list ' || gidc_co_list('j-signed')::text end;
do $$ begin perform gidc_co_decide((select (gidc_co_list('j-signed') -> 'items' -> 0 ->> 'id')::uuid), 'approved', null, 1, 1, 1); raise exception 'FAIL the rep decided';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS the rep cannot decide: %', sqlerrm; end $$;
-- dealers and strangers see nothing
select set_config('request.jwt.claim.sub', md5('dealer')::uuid::text, false);
do $$ begin perform gidc_co_list('j-signed'); raise exception 'FAIL a dealer listed'; exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS a dealer cannot list them'; end $$;
do $$ begin perform count(*) from change_orders; raise exception 'FAIL a dealer read the table'; exception when insufficient_privilege then raise notice 'PASS the table is closed to logins'; end $$;
-- the change order group decides; declining needs a reason
select set_config('request.jwt.claim.sub', md5('ashley')::uuid::text, false);
select case when (gidc_co_list(null, :'coid'::uuid) ->> 'may_decide') = 'true' and gidc_co_list(null, :'coid'::uuid) -> 'items' -> 0 ->> 'job_id' = 'j-signed'
  then 'PASS the link finds the job, the group may decide' else 'FAIL link' end;
do $$ begin perform gidc_co_decide((select (gidc_co_list('j-signed') -> 'items' -> 0 ->> 'id')::uuid), 'declined', '  ', null, null, null); raise exception 'FAIL declined with no reason';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS a decline needs a reason'; end $$;
select gidc_co_decide(:'coid'::uuid, 'approved', null, 4860, 4860, 1) ->> 'status' as decided;
do $$ begin perform gidc_co_decide((select (gidc_co_list('j-signed') -> 'items' -> 0 ->> 'id')::uuid), 'declined', 'x', null, null, null); raise exception 'FAIL decided twice';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS decided once only: %', sqlerrm; end $$;
reset role;
select case when r1 ->> 'hwColour' = 'Satin Nickel' and r1 ->> 'handleType' = 'Bifold Knob' and r3 ->> 'paintColour' = 'Chantilly Lace'
             and f -> 'changeOrder' ->> 'status' = 'approved' and f -> 'changeOrder' ->> 'by' = 'Ashley Office'
  then 'PASS approved: the new hardware is on the portal line, the colour stays' else 'FAIL approved order ' || f::text end
  from (select form f, form -> 'rows' -> 0 r1, form -> 'rows' -> 1 r3 from dealer_orders where id = :'oid') x;
select case when decided_by_name = 'Ashley Office' and price_was = 4860 and contract_rev = 1 then 'PASS the decision is recorded with who and the prices' else 'FAIL record' end
  from change_orders where id = :'coid';

-- a second change, declined: the contract colour goes back on the order
set role authenticated;
select set_config('request.jwt.claim.sub', md5('tech')::uuid::text, false);
select gidc_fm_save(:'oid'::uuid, jsonb_build_object(
  :'r3', jsonb_build_object('final', jsonb_build_object('paintColour', 'Alabaster'), 'set', jsonb_build_object('paintColour', 'Alabaster'))),
  '{"confirmedBy":"Kevin Tech","colourSignOff":{"name":"Mary Smith","sig":"data:image/png;base64,AAAA","at":"2026-12-19T16:00:00Z",
  "colours":[{"colour":"Chantilly Lace","doors":["3"],"ok":false,"to":"Alabaster"}],
  "hardware":[{"opening":"1","handleType":"","handleStyle":"","hwColour":"Satin Nickel"}]}}'::jsonb) is not null as saved;
select (gidc_fm_change_order(:'oid'::uuid)) ->> 'id' as co2 \gset
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select gidc_co_decide(:'co2'::uuid, 'declined', 'Alabaster is not in stock', null, null, null) ->> 'status' as decided;
reset role;
select case when form -> 'rows' -> 1 ->> 'paintColour' = 'Extra White' and form -> 'changeOrder' ->> 'reason' = 'Alabaster is not in stock'
  then 'PASS declined: the contract colour is back on the portal line, with the reason' else 'FAIL declined ' || (form -> 'rows' -> 1)::text end
  from dealer_orders where id = :'oid';
select case when count(*) filter (where status = 'replaced') = 0 and count(*) = 2 then 'PASS two requests kept, nothing replaced' else 'FAIL count' end from change_orders;
-- the tech puts everything back to the contract: nothing new is filed
set role authenticated;
select set_config('request.jwt.claim.sub', md5('tech')::uuid::text, false);
select gidc_fm_save(:'oid'::uuid, jsonb_build_object(
  :'r1', jsonb_build_object('final', jsonb_build_object('handle', 'ok'), 'set', '{}'::jsonb),
  :'r3', jsonb_build_object('final', '{}'::jsonb, 'set', '{}'::jsonb)), null) is not null as saved;
select case when (gidc_fm_change_order(:'oid'::uuid)) ->> 'none' = 'true' then 'PASS no change, no request' else 'FAIL none' end;
reset role;
