-- Read only. Safe to run twice. What job_files holds, by kind and hold, plus the latest errors.
select jsonb_build_object(
  'by_kind', (select jsonb_agg(x) from (select kind, folder, hold, count(*) as files, count(filed_at) as filed, count(last_error) as with_error
                                          from public.job_files group by 1,2,3 order by 1,2,3) x),
  'errors', (select jsonb_agg(e) from (select kind, title, tries, left(last_error, 160) as error, error_at from public.job_files
                                        where last_error is not null and filed_at is null order by error_at desc limit 12) e),
  'filed_sample', (select jsonb_agg(s) from (select kind, filed_path, archived_path from public.job_files where filed_at is not null order by filed_at desc limit 6) s));
