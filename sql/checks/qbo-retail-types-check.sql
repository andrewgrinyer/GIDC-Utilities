-- READ ONLY check (safe to run twice, changes nothing): recent signed jobs with
-- pivot, premium bifold or barn doors, for the QuickBooks retail lines.
select json_build_object('id', j.id, 'order', j.access_order_no, 'signed', j.data->'signed'->>'at', 'types', (
  select json_agg(distinct (o->'v'->>'doorType'))
    from jsonb_array_elements(j.data->'openings') op, jsonb_array_elements(op->'options') o where (o->>'include')::boolean)) as job
  from jobs j
 where exists (select 1 from jsonb_array_elements(j.data->'openings') op, jsonb_array_elements(op->'options') o
               where (o->>'include')::boolean and o->'v'->>'doorType' ~* 'pivot|barn|premium')
 order by (j.data->'signed'->>'at' is not null) desc, j.updated desc limit 20;
