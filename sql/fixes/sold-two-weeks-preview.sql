-- Preview only, changes nothing. Safe to run twice.
-- Jobs in the Quotation Utility that Access marked sold in the last 14 days
-- and that have no dealer portal order yet (Andrew 10 Dec 2026).
select j.id as job, j.data ->> 'customer' as customer, c.sold_on,
       (public.gidc_job_portal_lines(j.data) ->> 'from') as lines_from,
       jsonb_array_length(public.gidc_job_portal_lines(j.data) -> 'lines') as doors
  from public.jobs j
  join public.access_customers c on c.estimate_id = j.access_estimate_id
 where c.sold_on is not null
   and c.sold_on >= (now() at time zone 'America/Toronto')::date - 14
   and not exists (select 1 from public.measurement_portal_orders m where m.job_id = j.id)
 order by c.sold_on, j.id;
