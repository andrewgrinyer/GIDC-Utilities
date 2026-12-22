-- Read only check: web lead count on the dashboard (22 Dec 2026). Safe to run twice; changes nothing.
select json_build_object(
  'metrics', (select json_agg(m) from (select key, label, section, active from kpi_metrics where key ilike '%lead%') m),
  'web_leads_last_60_days', (select json_agg(d order by d.on_date desc) from (select on_date, dim, value, source, entered_at from kpi_daily where metric='web_leads' and on_date >= current_date - 60) d),
  'tracker_run', (select row_to_json(r) from web_lead_tracker_runs r),
  'lead_metrics_latest', (select json_agg(x) from (select metric, max(on_date) last_day, max(entered_at) last_write, count(*) n from kpi_daily where metric ilike '%lead%' group by metric) x),
  'tracker_by_day', (select json_agg(t order by t.d desc) from (select lead_day d, count(*) n from web_lead_tracker where lead_day >= current_date - 40 group by 1) t),
  'tracker_cols', (select json_agg(column_name) from information_schema.columns where table_name='web_lead_tracker'),
  'kpi_daily_cols', (select json_agg(column_name) from information_schema.columns where table_name='kpi_daily')
) as result;
