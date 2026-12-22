-- Read only check after calendar months install (22 Dec 2026). Safe to run twice; changes nothing.
select json_agg(x) as result from (select name, bucket_start, bucket_end, metric, total, target_weekly, target_monthly from kpi_values where grain='month' and metric in ('web_leads','sold_orders','installs') and bucket_start >= '2026-10-01' order by bucket_start, metric) x;
