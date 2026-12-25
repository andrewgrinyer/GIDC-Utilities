-- Read only. Safe to run twice. What job_files holds, by kind and hold.
select kind, folder, hold, count(*) as files, count(filed_at) as filed, count(last_error) as with_error
from public.job_files group by 1,2,3 order by 1,2,3;
