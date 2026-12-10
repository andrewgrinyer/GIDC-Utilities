-- One time import (Andrew 10 Dec 2026): every Quotation Utility job Access
-- marked sold in the last 14 days goes into the dealer portal as a Grinyer
-- order, the same way the hourly link makes them (gidc_make_portal_order,
-- 'sold'). Door numbers are kept as measured. Safe to run twice: a job that
-- already has an order, or whose order was deleted in the portal, is skipped.
-- Needs sold-jobs-to-portal.sql first.
do $$
declare r record; made int := 0; bad text := '';
begin
  for r in
    select j.id
      from public.jobs j
      join public.access_customers c on c.estimate_id = j.access_estimate_id
     where c.sold_on is not null
       and c.sold_on >= (now() at time zone 'America/Toronto')::date - 14
       and not exists (select 1 from public.measurement_portal_orders m where m.job_id = j.id)
     order by c.sold_on, j.id
  loop
    begin
      perform public.gidc_make_portal_order(r.id, 'sold');
      made := made + 1;
    exception when others then
      bad := bad || r.id || ': ' || sqlerrm || E'\n';
    end;
  end loop;
  raise notice 'made % orders. %', made, coalesce(nullif(bad, ''), 'no failures');
end $$;

select m.job_id as job, d.order_ref, m.lines_from, m.doors, m.made_at
  from public.measurement_portal_orders m
  join public.dealer_orders d on d.id = m.order_id
 order by m.made_at desc
 limit 50;
