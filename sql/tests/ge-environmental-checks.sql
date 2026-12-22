-- TEST ONLY. Who sees what in the Grinyer Environmental section.
\set ON_ERROR_STOP 0
create or replace function pg_temp.as_user(n text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', md5(n)::text, false) $$;
-- what each login may do
create temp table res(who text, can boolean, docs int, forms int, names int) ;
grant all on res to authenticated;
do $$ declare n text; begin
  foreach n in array array['andrew','ashley','kevin','admin','user','sales','installer','dealer','dadmin','stranger'] loop
    perform set_config('request.jwt.claim.sub', md5(n)::text, false);
    set local role authenticated;
    insert into res select n, public.can_use_ge(),
      (select count(*) from public.ge_documents), (select count(*) from public.ge_form_submissions),
      (select count(*) from public.ge_crew_names);
    reset role;
  end loop; end $$;
select * from res order by can desc, who;
-- Andrew submits a permit with a bad H2S reading, then a DHA
select pg_temp.as_user('andrew');
set role authenticated;
insert into ge_form_submissions(id, form_type, form_date, payload, photo_path, submitted_at, submitted_by)
  values ('11111111-1111-4111-8111-111111111111','csp','2026-12-01',
          '{"gas":[{"o":"20.9","l":"0","c":"0","h":"12"}]}', '2026/12/11111111-1111-4111-8111-111111111111.png',
          '2020-01-01', md5('kevin')::uuid);
insert into ge_form_submissions(form_type, payload) values ('dha','{"gas":"x"}');
insert into ge_form_submissions(form_type, payload) values ('csp','{"gas":[{"o":"19.4"}]}');
insert into ge_form_submissions(form_type, payload) values ('csp','{"gas":[{"o":"20.9","l":"9.9","c":"24","h":"9","t":"abc"},{"o":""}]}');
select form_type, gas_out_of_range, submitted_at > now() - interval '1 minute' as server_time,
       submitted_by_name from ge_form_submissions order by gas_out_of_range desc, form_type;
\echo -- expect refusals: update, delete, bad photo path, truncate
update ge_form_submissions set site = 'x';
delete from ge_form_submissions;
insert into ge_form_submissions(form_type, payload, photo_path) values ('dha','{}','2026/12/other.png');
reset role;
truncate ge_form_submissions;
select pg_temp.as_user('stranger');
set role authenticated;
insert into ge_form_submissions(form_type, payload) values ('dha','{}');
insert into ge_crew_names(name) values ('Not Allowed');
insert into storage.objects(bucket_id, name) values ('ge-documents','cb_shield/x.pdf');
reset role;
\echo -- Kevin adds a name and a document; photos cannot be removed
select pg_temp.as_user('kevin');
set role authenticated;
insert into ge_crew_names(name) values ('  New   Person ');
insert into storage.objects(bucket_id, name) values ('ge-documents','cb_shield/a.pdf');
insert into storage.objects(bucket_id, name) values ('ge-documents','elsewhere/a.pdf');
insert into ge_documents(folder, title, file_name, path) values ('hydroguard','Manual','m.pdf','hydroguard/m.pdf');
insert into ge_documents(folder, title, file_name, path) values ('hydroguard','Wrong','m.pdf','cb_shield/w.pdf');
insert into storage.objects(bucket_id, name) values ('ge-form-photos','2026/12/11111111-1111-4111-8111-111111111111.png');
with d as (delete from storage.objects where bucket_id='ge-form-photos' returning 1) select count(*) as photos_removed from d;
select name, added_by_name from ge_crew_names order by name;
select folder, uploaded_by_name from ge_documents;
reset role;
select bucket_id, name from storage.objects order by 1,2;
\echo -- training: Kevin adds a certificate and logs a share; a stranger cannot
select pg_temp.as_user('kevin');
set role authenticated;
insert into ge_training(person, course, file_name, path, expires_on) values ('Scott Astley','whmis','w.pdf','whmis/a/w.pdf','2027-01-01');
insert into ge_training(person, course, file_name, path) values ('Nobody Here','whmis','w.pdf','whmis/b/w.pdf');
insert into ge_training(person, course, file_name, path) values ('Scott Astley','heights','w.pdf','whmis/c/w.pdf');
insert into storage.objects(bucket_id, name) values ('ge-training','heights/x/cert.pdf');
insert into ge_training_shares(person, email, files) values ('Scott Astley','x@y.ca',1);
select person, course, uploaded_by_name from ge_training;
select person, email, sent_by_name from ge_training_shares;
reset role;
select pg_temp.as_user('admin');
set role authenticated;
select count(*) as admin_sees_training from ge_training;
insert into storage.objects(bucket_id, name) values ('ge-training','whmis/x/cert.pdf');
reset role;
select name, phone from ge_crew_names order by 1;
select pg_temp.as_user('kevin');
set role authenticated;
insert into ge_email_shares(kind, ref, title, email) values ('document', gen_random_uuid(), 'Manual', 'x@y.ca');
select kind, title, sent_by_name from ge_email_shares;
reset role;
