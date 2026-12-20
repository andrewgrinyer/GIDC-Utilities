-- READ ONLY check (safe to run twice, changes nothing): one sold job's data and
-- its Access customer, to work out a QuickBooks retail sample. Change the id.
select json_build_object('id', j.id, 'data', j.data, 'access', to_jsonb(a)) as job
  from jobs j left join access_customers a on a.estimate_id = j.access_estimate_id
 where j.id = 'axa77969f846';
