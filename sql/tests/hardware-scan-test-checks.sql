-- TEST ONLY. Run by hardware-scan-test.sh against the throwaway database.
\set ON_ERROR_STOP 0
\pset footer off
insert into auth.users(id,email) values (md5('shop')::uuid,'shop@x.ca'), (md5('inst')::uuid,'inst@x.ca'), (md5('stranger')::uuid,'stranger@x.ca');
update profiles set name='Kevin', role='manufacturing' where id=md5('shop')::uuid;
update profiles set name='Installer', role='installer' where id=md5('inst')::uuid;

\echo -- shop teaches a code (want 1 row, learned_name Kevin, pack Box Pack)
set role authenticated;
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
insert into hw_scan_learned(code, raw, handle_style, function_name, finish, learned_name)
  values ('G:00036000291452', '036000291452', 'R - Bowery Upland', 'Privacy', 'Matte Black', 'Somebody Else');
select code, learned_name, pack from hw_scan_learned;
\echo -- a pack that is not Box Pack or Visual Pack is refused (want error)
update hw_scan_learned set pack = 'Bulk' where code = 'G:00036000291452';
\echo -- installer and stranger see nothing and cannot teach (want 0, error, 0, error)
select set_config('request.jwt.claim.sub', md5('inst')::uuid::text, false);
select count(*) as installer_sees from hw_scan_learned;
insert into hw_scan_learned(code, raw, handle_style, function_name, finish) values ('T:X', 'x', 'a', 'b', 'c');
select set_config('request.jwt.claim.sub', md5('stranger')::uuid::text, false);
select count(*) as stranger_sees from hw_scan_learned;
insert into hw_scan_learned(code, raw, handle_style, function_name, finish) values ('T:Y', 'y', 'a', 'b', 'c');
\echo -- shop removes it (want 0)
select set_config('request.jwt.claim.sub', md5('shop')::uuid::text, false);
delete from hw_scan_learned;
select count(*) as left_after_remove from hw_scan_learned;
reset role;
