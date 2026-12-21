-- READ ONLY check (safe to run twice, changes nothing): one sold job's data and
-- its Access customer, to work out a QuickBooks retail sample. Change the id.
-- Compact text, in parts, so it fits the Action's output.
select substr(x, 1, 40000) as p1 from (select json_build_object('id', j.id, 'data', j.data, 'access', to_jsonb(a))::text as x
  from jobs j left join access_customers a on a.estimate_id = j.access_estimate_id where j.id = 'mx9bn10648c42') s;
