-- One time import (Andrew 10 Dec 2026): every Quotation Utility job Access
-- marked sold in the last 14 days goes into the dealer portal as a Grinyer
-- order, the same way the hourly link makes them (gidc_make_portal_order,
-- 'sold'). Door numbers are kept as measured. Safe to run twice: a job that
-- already has an order, or whose order was deleted in the portal, is skipped.
-- Needs sold-jobs-to-portal.sql first.
-- v2 (10 Dec): the answer is a table, one line per job, with the reason
-- if a job could not be made (v1 only said it in the Messages area).
-- v3: stops at once if file 1 was not rerun with the 10 Dec copy.
drop table if exists pg_temp.gidc_import_result;
create temp table gidc_import_result (n serial, job text, customer text, sold date, result text);
do $$
declare r record; got jsonb;
begin
  -- file 1 must be the 10 Dec copy (makes the order as a login, marker gidc-as-login)
  if not exists (select 1 from pg_proc where proname = 'gidc_make_portal_order' and prosrc like '%gidc-as-login%') then
    insert into gidc_import_result(job, customer, sold, result)
      values ('', 'STOP', null, 'File 1 is an older copy. Download file 1 again, run it, then run this file again.');
    return;
  end if;
  for r in
    select j.id, coalesce(j.customer, j.data ->> 'customer') as who, c.sold_on
      from public.jobs j
      join public.access_customers c on c.estimate_id = j.access_estimate_id
     where c.sold_on is not null
       and c.sold_on >= (now() at time zone 'America/Toronto')::date - 14
       and not exists (select 1 from public.measurement_portal_orders m where m.job_id = j.id)
     order by c.sold_on, j.id
  loop
    begin
      got := public.gidc_make_portal_order(r.id, 'sold');
      insert into gidc_import_result(job, customer, sold, result)
        values (r.id, r.who, r.sold_on, case when got ? 'made' then 'MADE, ' || coalesce(got ->> 'doors', '?') || ' doors'
                                             else 'skipped: ' || got::text end);
    exception when others then
      insert into gidc_import_result(job, customer, sold, result) values (r.id, r.who, r.sold_on, 'FAILED: ' || sqlerrm);
    end;
  end loop;
end $$;
select customer, sold, result from gidc_import_result
union all
select '(nothing to import: every sold job already has an order)', null, '' where not exists (select 1 from gidc_import_result)
order by sold nulls first, customer;
