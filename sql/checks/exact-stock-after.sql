-- READ ONLY, safe to run twice. Exact stock (22 Dec 2026): after the new sync ran, the schedule lines by what takes them off, and when it last loaded.
select jsonb_build_object(
  'by_part', (select jsonb_agg(x) from (select part, count(*) n, count(install_on) with_install, max(pulled_at) last_pull from supply_schedule group by part order by part) x),
  'hardware_dealer_check', (select count(*) from supply_schedule where part = 'install' and install_on is null)
)::text as after;
