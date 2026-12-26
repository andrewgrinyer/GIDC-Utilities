-- Read only check: which commit and branch is live for every Supabase function
-- and SQL file installed through the Action. Safe to run twice. Changes nothing.
select kind, name, commit_hash, branch, at
from (
  select l.*, row_number() over (partition by kind, name order by at desc) rn
  from gidc_ops.install_log l
) x
where rn = 1
order by kind, name;
