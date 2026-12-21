create or replace function pg_temp.owes(u uuid, extra text) returns text language plpgsql as $$
begin perform set_config('request.jwt.claims', (jsonb_build_object('sub', u, 'role', 'authenticated') || extra::jsonb)::text, true);
  perform set_config('request.jwt.claim.sub', u::text, true); perform set_config('request.path', '/jobs', true);
  begin perform public.gidc_request_check(); return 'in'; exception when sqlstate 'PT401' then return 'refused'; end; end $$;
create or replace function pg_temp.t(n text, ok boolean) returns text language sql as $$ select case when ok then 'PASS ' else 'FAIL ' end || n $$;
select id as boss from profiles where role = 'admin' order by id limit 1 \gset
select id as rep from profiles where role = 'sales' limit 1 \gset
select id as shop from profiles where role = 'manufacturing' limit 1 \gset
select id as deal from profiles where dealer_role = 'dealer' limit 1 \gset
select pg_temp.t('no code set up: everybody still in', (select bool_and(pg_temp.owes(id, '{"aal":"aal1","amr":[{"method":"password"}]}') = 'in') from profiles));
insert into auth.mfa_factors(id, user_id, status) values (gen_random_uuid(), :'rep', 'unverified'), (gen_random_uuid(), :'boss', 'verified');
select pg_temp.t('half finished code does not lock out', pg_temp.owes(:'rep', '{"aal":"aal1","amr":[{"method":"password"}]}') = 'in');
select pg_temp.t('password only, code owed: refused', pg_temp.owes(:'boss', '{"aal":"aal1","amr":[{"method":"password"}]}') = 'refused');
select pg_temp.t('no amr at all: refused', pg_temp.owes(:'boss', '{}') = 'refused');
select pg_temp.t('odd amr: refused', pg_temp.owes(:'boss', '{"aal":"aal1","amr":"passkey"}') = 'refused');
select pg_temp.t('with the code: in', pg_temp.owes(:'boss', '{"aal":"aal2"}') = 'in');
select pg_temp.t('Face ID: in', pg_temp.owes(:'boss', '{"aal":"aal1","amr":[{"method":"passkey","timestamp":1}]}') = 'in');
update signin_settings set require_admin_code = true;
select pg_temp.t('required: admin without a code refused, rep fine',
  (select bool_and(pg_temp.owes(id, '{"aal":"aal1"}') = case when role = 'admin' then 'refused' else 'in' end) from profiles));
update signin_settings set require_admin_code = false;
delete from auth.sessions;
insert into auth.sessions(id, user_id, created_at, refreshed_at) values
 (md5('a1')::uuid, :'boss', now() - interval '13 hours', null),
 (md5('a2')::uuid, :'boss', now() - interval '2 days', (now() - interval '1 hour') at time zone 'UTC'),
 (md5('a3')::uuid, :'boss', now() - interval '8 days', now() at time zone 'UTC'),
 (md5('o1')::uuid, :'rep',  now() - interval '9 days', (now() - interval '2 days') at time zone 'UTC'),
 (md5('o2')::uuid, :'rep',  now() - interval '9 days', (now() - interval '4 days') at time zone 'UTC'),
 (md5('s1')::uuid, :'shop', timestamptz '2026-12-21 14:00-05', timestamp '2026-12-22 03:00'),
 (md5('d1')::uuid, :'deal', now() - interval '10 days', null),
 (md5('d2')::uuid, :'deal', now() - interval '31 days', now() at time zone 'UTC');
select pg_temp.t('the right sessions end', (select array_agg(session_id order by session_id) from gidc_ended_sessions() where grp <> 'shop')
  = (select array_agg(x order by x) from unnest(array[md5('a1')::uuid, md5('a3')::uuid, md5('o2')::uuid, md5('d2')::uuid]) x));
select pg_temp.t('shop kept at 11 pm the same day', not exists (select 1 from gidc_ended_sessions('2026-12-21 23:00-05') where session_id = md5('s1')::uuid));
select pg_temp.t('shop kept at 2:59 am', not exists (select 1 from gidc_ended_sessions('2026-12-22 02:59-05') where session_id = md5('s1')::uuid));
select pg_temp.t('shop ended at 3:01 am', exists (select 1 from gidc_ended_sessions('2026-12-22 03:01-05') where session_id = md5('s1')::uuid));
insert into signin_exempt values (:'shop', 'TV');
select pg_temp.t('the TV is never signed out', not exists (select 1 from gidc_ended_sessions('2027-06-01') where session_id = md5('s1')::uuid));
set role authenticated;
select pg_temp.t('settings are not readable by logins', not has_table_privilege('signin_settings', 'select'));
select pg_temp.t('a login cannot sign others out', not has_function_privilege('gidc_sign_out_old()', 'execute'));
reset role;
select set_config('request.jwt.claims', json_build_object('sub', :'rep', 'role', 'authenticated')::text, false), set_config('request.jwt.claim.sub', :'rep', false) \g /dev/null
do $$ begin perform gidc_reset_signin((select id from profiles where role='admin' order by id limit 1)); raise notice 'FAIL a rep reset an administrator'; exception when others then raise notice 'PASS only an administrator resets a login'; end $$;
