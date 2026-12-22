-- Read only check: company periods vs calendar months, Oct to Dec 2026 (22 Dec 2026). Safe to run twice; changes nothing.
with p as (select * from kpi_periods where period_start >= '2026-09-01' and period_start < '2027-01-01'),
flows as (select key from kpi_metrics where active and kind='flow'),
cal as (select generate_series('2026-10-01'::date,'2026-12-01'::date,'1 month')::date ms)
select json_build_object(
  'periods_2026', (select json_agg(x order by x.period_start) from (select period_start, period_end, name, weeks from kpi_periods where extract(year from period_start) in (2026, 2027)) x),
  'compare', (select json_agg(r order by r.metric, r.month) from (
     select f.key metric, to_char(c.ms,'Mon') as month,
       (select sum(value) from kpi_daily d, p where d.metric=f.key and d.dim='' and to_char(p.period_start,'Mon')=to_char(c.ms,'Mon') and d.on_date between p.period_start and p.period_end) as company_dimless,
       (select sum(value) from kpi_daily d, p where d.metric=f.key and to_char(p.period_start,'Mon')=to_char(c.ms,'Mon') and d.on_date between p.period_start and p.period_end) as company_all,
       (select sum(value) from kpi_daily d where d.metric=f.key and d.on_date >= c.ms and d.on_date < (c.ms + interval '1 month')::date) as calendar_all
     from flows f cross join cal c) r)
) as result;
