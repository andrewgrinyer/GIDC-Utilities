-- READ ONLY check (safe to run twice, changes nothing): which commit the
-- create-dealer-user function was last installed from, before Tools 3.41.
select name, commit_hash, branch, at
  from gidc_ops.install_log
 where kind = 'function' and name = 'create-dealer-user'
 order by at desc limit 5;
