-- Read only check, safe to run twice: changes nothing.
-- Counts only, no names (Andrew 25 Dec 2026, job PDFs into customer folders):
-- how many past Quotation Utility jobs are linked to an Access estimate, how many
-- of those are sold, and how many PDFs filing them all would make.
with j as (
  select x.id, x.access_estimate_id, x.data,
         a.sold_on, a.estimate_id is not null as in_access
    from public.jobs x
    left join public.access_customers a on a.estimate_id = x.access_estimate_id
)
select jsonb_build_object(
  'jobs',                 (select count(*) from j),
  'linked',               (select count(*) from j where access_estimate_id is not null),
  'linked_sold',          (select count(*) from j where access_estimate_id is not null and sold_on is not null),
  'linked_not_in_list',   (select count(*) from j where access_estimate_id is not null and not in_access),
  'not_linked',           (select count(*) from j where access_estimate_id is null),
  'not_linked_signed',    (select count(*) from j where access_estimate_id is null and data->'signed'->>'at' is not null),
  'with_openings_or_closets', (select count(*) from j where jsonb_array_length(coalesce(data->'openings','[]')) > 0
                                                         or jsonb_array_length(coalesce(data->'closets','[]')) > 0),
  'with_original_lock',   (select count(*) from j where data ? 'orig'),
  'estimate_revisions',   (select coalesce(sum(jsonb_array_length(coalesce(o.value->'revs','[]'))), 0)
                             from j, jsonb_each(coalesce(data->'qt'->'opts','{}')) o),
  'signed_now',           (select count(*) from j where data->'signed'->>'at' is not null),
  'signed_remote',        (select count(*) from j where data->'signed'->>'path' is not null),
  'older_contracts',      (select coalesce(sum(jsonb_array_length(coalesce(data->'contracts','[]'))), 0) from j),
  'closet_designs_signed',(select count(*) from j where data->'closetFile' is not null and data->'signed'->>'at' is not null),
  'jobs_by_year',         (select jsonb_object_agg(y, n) from (select coalesce(left(data->>'date', 4), 'none') y, count(*) n from j group by 1) t),
  'final_measures_confirmed', (select count(*) from public.dealer_orders o
                                where o.form->'finalMeasure'->>'confirmedAt' is not null)
) as result;
