-- TEST ONLY. Checks for sql/paint-signoff.sql (paint-signoff.sh), run after
-- sold-to-portal.sh has made the orders (j-signed: door 1 bifold Extra White,
-- door 3 single swing Extra White).
\set ON_ERROR_STOP 1
select o.id as oid from dealer_orders o join measurement_portal_orders m on m.order_id = o.id where m.job_id = 'j-signed' \gset
select set_config('t.oid', :'oid', false) is not null as kept;
select o.form -> 'rows' -> 0 ->> 'id' as r1, o.form -> 'rows' -> 1 ->> 'id' as r3 from dealer_orders o where o.id = :'oid' \gset
update dealer_orders set form = jsonb_set(form, '{fromJob,order_no}', '"5300"') where id = :'oid';
delete from access_paint_writes;

-- closed to everybody but the function
set role authenticated;
do $$ begin perform 1 from paint_signoffs; raise exception 'FAIL a login read paint_signoffs';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS paint_signoffs closed to logins'; end $$;
do $$ begin perform gidc_paint_remote_apply(gen_random_uuid()); raise exception 'FAIL a login ran apply';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS apply closed to logins'; end $$;
do $$ begin perform paint_access_pending(); raise exception 'FAIL a login read the Access queue';
exception when others then if sqlerrm like 'FAIL%' then raise; end if; raise notice 'PASS Access queue closed to logins'; end $$;
reset role;

-- 1. on site: the tech's sign off (Final Measure 1.31) picks Pure White for both doors
set role authenticated;
select set_config('request.jwt.claim.sub', md5('tech')::uuid::text, false);
select gidc_fm_save(:'oid'::uuid, jsonb_build_object(
  :'r1', jsonb_build_object('final', jsonb_build_object('paintChosen', 'Pure White'), 'set', jsonb_build_object('paintColour', 'Pure White')),
  :'r3', jsonb_build_object('final', jsonb_build_object('paintChosen', 'Pure White'), 'set', jsonb_build_object('paintColour', 'Pure White'))),
  '{"colourSignOff":{"name":"Mary Smith","sig":"data:image/png;base64,AAAA","at":"2026-12-20T15:00:00.000Z",
  "colours":[{"colour":"Extra White","doors":["1","3"],"ok":false,"to":"Pure White"}]}}'::jsonb) is not null as saved;
select gidc_fm_save(:'oid'::uuid, '{}'::jsonb, (select form -> 'finalMeasure' from dealer_orders where id = :'oid') || '{"confirmedBy":"Kevin Tech","confirmedAt":"2026-12-20T15:05:00Z"}'::jsonb) is not null as confirmed;
select case when gidc_fm_change_order(:'oid'::uuid) ->> 'none' = 'true' then 'PASS picking the colour on site is not a change order' else 'FAIL on site filed a change order' end;
reset role;
select case when r1 ->> 'paintColour' = 'Pure White' and r3 ->> 'paintColour' = 'Pure White'
  then 'PASS on site: the colour is on the portal lines' else 'FAIL on site lines ' || r1::text end
  from (select form -> 'rows' -> 0 r1, form -> 'rows' -> 1 r3 from dealer_orders where id = :'oid') x;
select case when count(*) = 1 and min(order_no) = '5300' and (array_agg(lines))[1] = '[{"colour":"Pure White","opening":"1"},{"colour":"Pure White","opening":"3"}]'::jsonb
  then 'PASS on site: the colours wait for Access' else 'FAIL Access queue ' || coalesce(json_agg(lines)::text, 'none') end
  from access_paint_writes where status = 'pending';
-- confirming again (the same sign off) does not queue Access again
update dealer_orders set form = form || '{"note":"x"}'::jsonb where id = :'oid';
select case when count(*) = 1 then 'PASS an ordinary save queues nothing' else 'FAIL queued again' end from access_paint_writes;

-- 2. sent by email for a later change: the homeowner picks Alabaster for door 3 only
insert into paint_signoffs(id, token_hash, order_id, kind, colours, sent_to, sent_by, sent_by_name, status, signer_name, sig, picks, signed_at, signer_ip)
values ('00000000-0000-0000-0000-0000000000a1', 'h1', :'oid', 'change', '[]', 'mary@x.ca', md5('tech')::uuid, 'Kevin Tech', 'signed', 'Mary Smith',
        'data:image/png;base64,BBBB', '[{"colour":"Pure White","doors":["1"],"to":"Pure White"},{"colour":"Pure White","doors":["3"],"to":"Alabaster"}]',
        '2026-12-21 10:00:00+00', '1.2.3.4');
select gidc_paint_remote_apply('00000000-0000-0000-0000-0000000000a1') ->> 'co_id' as coid \gset
select case when c.status = 'waiting' and jsonb_array_length(c.changes) = 1 and c.changes -> 0 ->> 'opening' = '3'
             and c.changes -> 0 ->> 'was' = 'Pure White' and c.changes -> 0 ->> 'now' = 'Alabaster' and c.sign_off ->> 'by' = 'Signed by email'
  then 'PASS a later change by email files a change order: door 3 Pure White to Alabaster' else 'FAIL change order ' || coalesce(c.changes::text, 'none') end
  from change_orders c where c.id = :'coid';
select case when r3 ->> 'paintColour' = 'Alabaster' and r3 -> 'final' ->> 'paintChosen' = 'Alabaster' and r1 ->> 'paintColour' = 'Pure White'
             and so ->> 'where' = 'remote' and so ->> 'ip' = '1.2.3.4' and f #>> '{finalMeasure,paintRemote,status}' = 'signed'
             and f #>> '{changeOrder,status}' = 'waiting'
  then 'PASS signed by email: the lines, the sign off and the change order are on the order' else 'FAIL order after email ' || f::text end
  from (select form f, form -> 'rows' -> 0 r1, form -> 'rows' -> 1 r3, form #> '{finalMeasure,colourSignOff}' so from dealer_orders where id = :'oid') x;
select case when count(*) filter (where status = 'pending') = 1 and count(*) filter (where status = 'replaced') = 1
             and (select lines from access_paint_writes where status = 'pending') -> 1 ->> 'colour' = 'Alabaster'
  then 'PASS the new colours replace the ones still waiting for Access' else 'FAIL queue after email' end from access_paint_writes;

-- 3. a phone that still had the old copy saves over the top
set role authenticated;
select set_config('request.jwt.claim.sub', md5('tech')::uuid::text, false);
select gidc_fm_save(:'oid'::uuid, jsonb_build_object(
  :'r3', jsonb_build_object('final', jsonb_build_object('paintChosen', 'Pure White'), 'set', jsonb_build_object('paintColour', 'Pure White'))),
  '{"confirmedBy":"Kevin Tech","confirmedAt":"2026-12-20T15:05:00Z","colourSignOff":{"name":"Mary Smith","sig":"data:image/png;base64,AAAA","at":"2026-12-20T15:00:00.000Z",
  "colours":[{"colour":"Extra White","doors":["1","3"],"ok":false,"to":"Pure White"}]}}'::jsonb) is not null as stale_save;
reset role;
select case when r3 ->> 'paintColour' = 'Alabaster' and r3 -> 'final' ->> 'paintChosen' = 'Alabaster' and so ->> 'where' = 'remote'
             and f #>> '{finalMeasure,paintRemote,status}' = 'signed'
  then 'PASS an older copy from a phone does not undo the sign off by email' else 'FAIL stale save won ' || f::text end
  from (select form f, form -> 'rows' -> 1 r3, form #> '{finalMeasure,colourSignOff}' so from dealer_orders where id = :'oid') x;

-- 4. the server takes and reports
select case when jsonb_array_length(paint_access_pending()) = 1 and paint_access_pending() -> 0 ->> 'order_no' = '5300'
  then 'PASS the server gets the waiting colours' else 'FAIL pending ' || paint_access_pending()::text end;
select paint_access_report(jsonb_build_array(jsonb_build_object('id', (paint_access_pending() -> 0 ->> 'id')::bigint, 'state', 'done',
  'note', 'Access: door 3 Pure White to Alabaster', 'lines', '[{"opening":"3","state":"written"}]'::jsonb))) ->> 'reported' as rep;
select case when jsonb_array_length(paint_access_pending()) = 0 and f #>> '{finalMeasure,paintAccess,state}' = 'done'
             and f #>> '{finalMeasure,colourSignOff,where}' = 'remote'
  then 'PASS reported: nothing waiting, the order says Access has it' else 'FAIL report' end
  from (select form f from dealer_orders where id = :'oid') x;

-- 5. the change order is declined: the colour goes back, and back into Access
set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select gidc_co_decide(:'coid'::uuid, 'declined', 'Customer called back', null, null, null) ->> 'status' as decided;
reset role;
select case when r3 ->> 'paintColour' = 'Pure White' then 'PASS declined: door 3 is Pure White again on the portal line' else 'FAIL decline ' || r3::text end
  from (select form -> 'rows' -> 1 r3 from dealer_orders where id = :'oid') x;
select case when count(*) = 1 and min(why) = 'change order declined' and (array_agg(lines))[1] -> 1 ->> 'colour' = 'Pure White'
  then 'PASS declined: Pure White goes back into Access' else 'FAIL decline queue' end from access_paint_writes where status = 'pending';

-- 6. a first choice by email (the homeowner could not choose at the house): no change order
alter table dealer_orders disable trigger dealer_orders_paint_signoff_trg;
update dealer_orders set form = form #- '{finalMeasure,colourSignOff}' where id = :'oid';
alter table dealer_orders enable trigger dealer_orders_paint_signoff_trg;
insert into paint_signoffs(id, token_hash, order_id, kind, colours, sent_to, status, signer_name, sig, picks, signed_at)
values ('00000000-0000-0000-0000-0000000000a2', 'h2', :'oid', 'first', '[]', 'mary@x.ca', 'signed', 'Mary Smith',
        'data:image/png;base64,CCCC', '[{"colour":"Pure White","doors":["1","3"],"to":"Chantilly Lace"}]', '2026-12-22 10:00:00+00');
select coalesce(gidc_paint_remote_apply('00000000-0000-0000-0000-0000000000a2') ->> 'co_id', 'none') as co3 \gset
select case when :'co3' = 'none'
             and (select count(*) from change_orders where order_id = :'oid' and status = 'waiting') = 0
             and (select form -> 'rows' -> 0 ->> 'paintColour' from dealer_orders where id = :'oid') = 'Chantilly Lace'
  then 'PASS a first choice by email updates the order with no change order' else 'FAIL first choice' end;
