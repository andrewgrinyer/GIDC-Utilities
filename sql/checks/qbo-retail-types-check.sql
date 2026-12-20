-- READ ONLY check (safe to run twice, changes nothing): recent signed jobs with
-- pivot, premium bifold or barn doors, for the QuickBooks retail lines.
select json_build_object('id', j.id, 'order', j.access_order_no, 'types', (
  select json_agg(distinct (l->>'doorType') || ' | ' || coalesce(l->>'productType','') || ' | ' || coalesce(l->>'doorStyle',''))
    from jsonb_array_elements(j.data->'portalLines'->'lines') l)) as job
  from jobs j
 where j.data->'signed'->>'at' is not null
   and exists (select 1 from jsonb_array_elements(j.data->'portalLines'->'lines') l
               where l->>'doorType' ~* 'pivot|barn|premium' or l->>'productType' ~* 'premium|barn|pivot')
 order by j.updated desc limit 15;
