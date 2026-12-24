-- Dashboard months become calendar months, 1st to the last day (Andrew, 22 Dec 2026, Tools 3.104).
-- Safe to run twice: the second run finds calendar months already there and changes nothing.
--
-- Before this, a dashboard month (kpi_periods) ran from the first Monday of the month to the day
-- before the next first Monday, so "Dec 2026" was 7 Dec to 3 Jan. Every dashboard figure is stored
-- per day in kpi_daily, so nothing is recounted or imported again: the views (kpi_values,
-- kpi_split, kpi_period_values, kpi_period_split) group the same days into the new months.
--
-- What it does, in one transaction:
--   1. keeps a copy of the old months and targets (kpi_periods_gidc_weeks, kpi_targets_gidc_weeks),
--      once, so sql/dashboard-calendar-months-undo.sql can put them back;
--   2. writes a calendar month for every month the table covered;
--   3. moves each target onto the calendar month its old month started in
--      (targets set from 5 Oct 2026 now start 1 Oct 2026);
--   4. removes the old first Monday months.
-- weeks stays a whole number (days / 7 rounded) for the views; the dashboard works out the real
-- days itself.

begin;

create table if not exists public.kpi_periods_gidc_weeks as
  select * from public.kpi_periods where false;
create table if not exists public.kpi_targets_gidc_weeks as
  select * from public.kpi_targets where false;
alter table public.kpi_periods_gidc_weeks enable row level security;
alter table public.kpi_targets_gidc_weeks enable row level security;
revoke all on public.kpi_periods_gidc_weeks from anon, authenticated;
revoke all on public.kpi_targets_gidc_weeks from anon, authenticated;

-- the copy is taken only while the old months are still there and only once
insert into public.kpi_periods_gidc_weeks
  select * from public.kpi_periods
   where exists (select 1 from public.kpi_periods where extract(day from period_start) <> 1)
     and not exists (select 1 from public.kpi_periods_gidc_weeks);
insert into public.kpi_targets_gidc_weeks
  select * from public.kpi_targets
   where exists (select 1 from public.kpi_periods where extract(day from period_start) <> 1)
     and not exists (select 1 from public.kpi_targets_gidc_weeks);

-- 2. a calendar month for every month the table covered
insert into public.kpi_periods (period_start, period_end, name, weeks)
select m::date,
       (m + interval '1 month' - interval '1 day')::date,
       to_char(m, 'Mon YYYY'),
       round(extract(day from (m + interval '1 month' - interval '1 day')) / 7.0)::int
  from generate_series(
         (select date_trunc('month', min(period_start)) from public.kpi_periods),
         (select date_trunc('month', max(period_start)) from public.kpi_periods),
         interval '1 month') g(m)
on conflict (period_start) do update
   set period_end = excluded.period_end, name = excluded.name, weeks = excluded.weeks;

-- 3. targets onto the calendar month their old month started in
update public.kpi_targets t
   set period_start = date_trunc('month', t.period_start)::date
 where extract(day from t.period_start) <> 1
   and not exists (select 1 from public.kpi_targets x
                    where x.metric = t.metric
                      and x.period_start = date_trunc('month', t.period_start)::date);

-- 4. the old months go (nothing points at them any more)
delete from public.kpi_periods p
 where extract(day from p.period_start) <> 1
   and not exists (select 1 from public.kpi_targets t where t.period_start = p.period_start);

commit;

select json_build_object(
  'months', (select count(*) from public.kpi_periods),
  'not_calendar', (select count(*) from public.kpi_periods where extract(day from period_start) <> 1),
  'dec_2026', (select row_to_json(p) from public.kpi_periods p where period_start = '2026-12-01'),
  'targets_moved', (select count(*) from public.kpi_targets where period_start in ('2026-01-01','2026-10-01'))
) as result;
