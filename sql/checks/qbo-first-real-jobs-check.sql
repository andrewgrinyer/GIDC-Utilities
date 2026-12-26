-- READ ONLY check (safe to run twice, changes nothing): sold retail jobs not
-- yet invoiced by the tool in the real books, with whether QuickBooks already
-- has a customer of that name or email (a sign the office invoiced it by hand),
-- the deal type, deposit and whether the invoice was worked out at signing.
with s as (select result::jsonb as r from qbo_scan where env = 'production' order by scanned_at desc limit 1),
qc as (select lower(c->>'name') as name, lower(coalesce(c->>'email','')) as email, (c->>'balance') as bal
       from s, jsonb_array_elements(s.r->'customers') c),
qp as (select lower(p->>'name') as name, lower(p->'parent'->>'name') as parent from s, jsonb_array_elements(s.r->'projects') p)
select a.sold_on, j.access_order_no as job, trim(coalesce(a.first_name,'') || ' ' || coalesce(a.last_name,'')) as customer,
       a.address, j.data->>'docType' as deal, j.data->'signed'->>'at' as signed_at,
       (j.data ? 'qboInvoice') as worked_out, j.data->'qboInvoice'->>'grand' as total, j.data->'qboInvoice'->>'deposit' as deposit,
       j.data->'qboInvoice'->>'saveTax' as save_tax,
       exists(select 1 from qc where qc.name = lower(trim(coalesce(a.first_name,'') || ' ' || coalesce(a.last_name,'')))) as qbo_customer_by_name,
       exists(select 1 from qc where a.email is not null and qc.email <> '' and qc.email = lower(a.email)) as qbo_customer_by_email,
       (select count(*) from qp where qp.parent = lower(trim(coalesce(a.first_name,'') || ' ' || coalesce(a.last_name,'')))) as qbo_projects
from access_customers a join jobs j on j.access_estimate_id = a.estimate_id
where a.sold_on >= date '2026-11-15' and j.data->'signed'->>'at' is not null
  and not exists (select 1 from qbo_retail_invoices q where q.env = 'production' and q.job_id = j.id)
order by a.sold_on desc limit 40;
