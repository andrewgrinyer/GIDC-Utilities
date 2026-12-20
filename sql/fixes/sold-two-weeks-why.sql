-- Read only, changes nothing. Safe to run twice.
-- Why the two week import made no orders: one table of counts and, below
-- them, every customer Access marked sold in the last 14 days and what
-- happened to it. Andrew 10 Dec 2026.
with s as (
  select c.estimate_id, c.order_no, c.sold_on,
         trim(coalesce(c.first_name,'') || ' ' || coalesce(c.last_name,'')) as who,
         j.id as job, j.customer as job_customer,
         m.order_id, m.how,
         (select count(*) from public.jobs j2 where j2.access_estimate_id is null
            and lower(coalesce(j2.data ->> 'customer', j2.customer, '')) like '%' || lower(coalesce(c.last_name,'~')) || '%') as unlinked_namesakes
    from public.access_customers c
    left join public.jobs j on j.access_estimate_id = c.estimate_id
    left join public.measurement_portal_orders m on m.job_id = j.id
   where c.sold_on >= (now() at time zone 'America/Toronto')::date - 14
)
select 0 as n, 'Access customers sold in the last 14 days' as what, count(distinct estimate_id)::text as answer from s
union all select 1, 'newest sold date anywhere in access_customers', (select max(sold_on)::text from public.access_customers)
union all select 2, 'last time the hourly sync wrote access_customers', (select max(pulled_at)::text from public.access_customers)
union all select 3, 'of those sold, linked to a Quotation Utility job', count(job)::text from s
union all select 4, 'of those linked, already have a portal order', count(order_id)::text from s
union all select 5, 'orders Final Measure can list (not shipped)', (select count(*)::text from public.measurement_portal_orders m
                    join public.dealer_orders o on o.id = m.order_id where o.status::text <> 'shipped')
union all select 6, 'portal link switched on', (select enabled::text || ', sends sold from ' || send_from from public.portal_link_settings where id = 1)
union all
select 10 + row_number() over (order by sold_on, estimate_id),
       'sold ' || sold_on || '  estimate ' || estimate_id || coalesce('  order ' || order_no, '') || '  ' || who,
       case when order_id is not null then 'in the portal'
            when job is null then 'NO LINKED JOB' || case when unlinked_namesakes > 0 then ' (' || unlinked_namesakes || ' unlinked job with that name)' else '' end
            else 'linked to job ' || coalesce(job_customer, job) || ', no order yet' end
  from s
order by 1;
