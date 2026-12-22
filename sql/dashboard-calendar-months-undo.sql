-- Undo sql/dashboard-calendar-months.sql: puts the first Monday months and the old target dates back.
-- Safe to run twice: once the old months are back it changes nothing. Needs the copy the first file kept.
begin;
do $$ begin
  if not exists (select 1 from public.kpi_periods_gidc_weeks) then
    raise exception 'No copy of the old months, nothing to put back';
  end if;
end $$;
insert into public.kpi_periods select * from public.kpi_periods_gidc_weeks
on conflict (period_start) do update
   set period_end = excluded.period_end, name = excluded.name, weeks = excluded.weeks;
update public.kpi_targets t
   set period_start = o.period_start
  from public.kpi_targets_gidc_weeks o
 where o.metric = t.metric
   and t.period_start = date_trunc('month', o.period_start)::date
   and o.period_start <> t.period_start;
delete from public.kpi_periods p
 where not exists (select 1 from public.kpi_periods_gidc_weeks o where o.period_start = p.period_start)
   and not exists (select 1 from public.kpi_targets t where t.period_start = p.period_start);
commit;
select count(*) as months from public.kpi_periods;
