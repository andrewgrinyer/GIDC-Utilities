-- Read only check: web lead count on the dashboard (22 Dec 2026). Safe to run twice; changes nothing.
select json_build_object(
  'tracker_dec_calendar', (select count(*) from web_lead_tracker where lead_day between '2026-12-01' and '2026-12-31'),
  'tracker_dec_from_7', (select count(*) from web_lead_tracker where lead_day between '2026-12-07' and '2026-12-31'),
  'kpi_dec_calendar', (select sum(value) from kpi_daily where metric='web_leads' and dim='' and on_date between '2026-12-01' and '2026-12-31'),
  'kpi_dec_from_7', (select sum(value) from kpi_daily where metric='web_leads' and dim='' and on_date between '2026-12-07' and '2026-12-31'),
  'tracker_no_day', (select count(*) from web_lead_tracker where lead_day is null),
  'tracker_rows', (select json_build_object('n', count(*), 'max_row', max(sheet_row), 'distinct_rows', count(distinct sheet_row), 'last_seen_old', count(*) filter (where last_seen < now() - interval '1 day')) from web_lead_tracker),
  'dec_rows', (select json_agg(x order by x.sheet_row) from (select sheet_row, lead_day, to_char(received_at at time zone 'America/Toronto','YYYY-MM-DD HH24:MI') toronto, left(coalesce(name, first_name||' '||last_name, ''),1) initial, last_seen from web_lead_tracker where lead_day >= '2026-11-28' or sheet_row >= (select min(sheet_row) from web_lead_tracker where lead_day >= '2026-12-01')) x),
  'month_periods', (select json_agg(p) from (select distinct name, bucket_start, bucket_end from kpi_values where grain='month' and bucket_start >= '2026-10-01' and metric='web_leads') p)
) as result;
