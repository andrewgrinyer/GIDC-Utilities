-- Read only check: web lead count on the dashboard (22 Dec 2026). Safe to run twice; changes nothing.
select json_build_object(
  'newest_leads', (select json_agg(x) from (select received_at, lead_day, first_seen from web_lead_tracker order by received_at desc nulls last limit 12) x),
  'incoming_vs_parts', (select json_agg(y order by y.on_date desc) from (
      select d.on_date, max(d.value) filter (where d.metric='incoming_leads') incoming,
             max(d.value) filter (where d.metric='phone_leads_new') phone,
             max(d.value) filter (where d.metric='web_leads') web
        from kpi_daily d where d.metric in ('incoming_leads','phone_leads_new','web_leads') and d.dim='' and d.on_date >= current_date - 21
       group by d.on_date) y),
  'kpi_values_week', (select json_agg(v) from (select * from kpi_values where metric in ('web_leads','incoming_leads') and grain in ('week','month') order by bucket_start desc limit 6) v)
) as result;
