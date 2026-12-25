-- TEST ONLY: checks for sql/job-files.sql on the local stand in.
\set QUIET on
create or replace function pg_temp.ok(c boolean, m text) returns text language sql as $$ select case when c then 'PASS ' else 'FAIL ' end || m $$;
-- a job signed by email, and one signed with an older contract on file
update public.jobs set data = data || jsonb_build_object('signed', jsonb_build_object('at', '2026-12-20T15:00:00.000Z', 'path', 'remote/j-signed/a.pdf', 'rev', 1, 'name', 'Pat'),
  'contracts', jsonb_build_array(jsonb_build_object('at', '2026-12-10T15:00:00.000Z', 'path', 'in-person/j-signed/b.pdf', 'rev', 0))) where id = 'j-signed';
select pg_temp.ok((select count(*) from public.job_files where job_id = 'j-signed') = 2, 'signed contract and the older one recorded by the trigger');
select pg_temp.ok((select title from public.job_files where job_id = 'j-signed' and doc_at = '2026-12-20T15:00:00Z') = 'Change Order 001', 'rev 1 is Change Order 001');
select pg_temp.ok((select title from public.job_files where job_id = 'j-signed' and doc_at = '2026-12-10T15:00:00Z') = 'Signed Contract', 'rev 0 is Signed Contract');
select pg_temp.ok((select bool_and(not hold and bucket = 'signed-contracts' and grp = 'contract' and folder = 'order') from public.job_files where job_id = 'j-signed'), 'live ones not on hold, from signed-contracts');
-- saving again does not record twice
update public.jobs set data = data || '{"note":"x"}' where id = 'j-signed';
select pg_temp.ok((select count(*) from public.job_files where job_id = 'j-signed') = 2, 'a later save records nothing new');

set role authenticated;
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select pg_temp.ok((select (public.gidc_job_file_add('j-open', 'initial', 'initial', 'initial', 'quote', 'Initial Measurement', 'j-open/initial-1.pdf'))->>'new')::boolean, 'admin records an initial measurement');
select pg_temp.ok(not ((public.gidc_job_file_add('j-open', 'initial', 'initial', 'initial', 'quote', 'Initial Measurement', 'j-open/initial-2.pdf'))->>'new')::boolean, 'the same key twice keeps the first');
select pg_temp.ok((public.gidc_job_file_add('j-open', 'estimate:A:1', 'estimate', 'estimate:A', 'quote', 'Estimate Rev 1', 'j-open/e.pdf', null, '{}', true))->>'ok' = 'true', 'admin records a past one on hold');
select pg_temp.ok((select hold from public.job_files where job_id = 'j-open' and key = 'estimate:A:1'), 'it is on hold');
select pg_temp.ok((public.gidc_job_files_status())->>'on_hold' is not null, 'admin sees the status');
do $$ begin perform public.gidc_job_file_add('j-open', 'x', 'initial', 'initial', 'quote', 'x', 'j-other/x.pdf'); raise exception 'took a path outside the job'; exception when others then if sqlerrm like 'took%' then raise; end if; end $$;
select 'PASS a path outside the job is refused';
-- sales may record, not on hold, and not release
select set_config('request.jwt.claim.sub', md5('michael')::uuid::text, false);
select pg_temp.ok(public.can_file_job_pdfs(), 'sales may file');
do $$ begin perform public.gidc_job_file_add('j-open', 'estimate:A:2', 'estimate', 'estimate:A', 'quote', 'Estimate Rev 2', 'j-open/e2.pdf', null, '{}', true); raise exception 'sales filed on hold'; exception when others then if sqlerrm like 'sales%' then raise; end if; end $$;
select 'PASS sales cannot file past jobs';
do $$ begin perform public.gidc_job_files_release(); raise exception 'sales released'; exception when others then if sqlerrm like 'sales%' then raise; end if; end $$;
select 'PASS sales cannot release';
select pg_temp.ok((select count(*) from public.job_files) > 0, 'sales can read the list');
-- the tech tick may file (Final Measure)
select set_config('request.jwt.claim.sub', md5('tech')::uuid::text, false);
select pg_temp.ok(public.can_file_job_pdfs(), 'measure tech may file');
-- installers, dealers and a sign in with no profile get nothing
select set_config('request.jwt.claim.sub', md5('installer')::uuid::text, false);
select pg_temp.ok(not public.can_file_job_pdfs() and (select count(*) from public.job_files) = 0, 'installer: nothing');
select set_config('request.jwt.claim.sub', md5('dealer')::uuid::text, false);
select pg_temp.ok(not public.can_file_job_pdfs() and (select count(*) from public.job_files) = 0, 'dealer: nothing');
select set_config('request.jwt.claim.sub', md5('stranger')::uuid::text, false);
select pg_temp.ok(not public.can_file_job_pdfs() and (select count(*) from public.job_files) = 0, 'stranger: nothing');
do $$ begin perform public.gidc_job_file_add('j-open', 'z', 'initial', 'initial', 'quote', 'z', 'j-open/z.pdf'); raise exception 'stranger filed'; exception when others then if sqlerrm like 'stranger%' then raise; end if; end $$;
select 'PASS a stranger cannot file';
select set_config('request.jwt.claim.sub', md5('admin')::uuid::text, false);
select pg_temp.ok(public.gidc_job_files_release() >= 1, 'admin releases the held ones');
select pg_temp.ok((select count(*) from public.job_files where hold) = 0, 'nothing on hold after release');
reset role;
