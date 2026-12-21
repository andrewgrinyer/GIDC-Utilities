-- READ ONLY check (safe to run any number of times, changes nothing):
-- do the production board's order numbers match the Quotation Utility jobs'
-- Access order numbers, so the invoice due date can follow the install day?
select 'installs' as what, count(*) as n, min(order_no) as lo, max(order_no) as hi from public.production_board_installs where kind = 'Install'
union all
select 'board lines with install date', count(*), min(order_no), max(order_no) from public.production_board_lines where install_date is not null
union all
select 'jobs matched to an install', count(distinct j.access_order_no), min(j.access_order_no), max(j.access_order_no)
  from public.jobs j join public.production_board_installs i on i.order_no = j.access_order_no and i.kind = 'Install'
union all
select 'retail invoices', count(*), min(order_no), max(order_no) from public.qbo_retail_invoices;
