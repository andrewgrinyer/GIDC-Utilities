-- SAFE TO RUN TWICE. Security review 25 Dec 2026, finding 1 (Andrew said yes 26 Dec).
-- Removes the two old September rules on public.jobs that let ANY signed in
-- login (dealers, installers, shop, suppliers) read and change every
-- Quotation Utility job. What stays: jobs_read / jobs_update / jobs_insert
-- (is_staff(): admin, user, sales, manufacturing, the same list the
-- Quotation Utility signs in with), jobs_final_measure_read (Final Measure),
-- create own jobs, admin delete, and the measure tech limits.
--
-- UNDO (only if a page breaks), paste into the SQL editor:
--   create policy "read all jobs" on public.jobs for select to authenticated using (true);
--   create policy "update any job" on public.jobs for update to authenticated using (true) with check (true);

drop policy if exists "read all jobs" on public.jobs;
drop policy if exists "update any job" on public.jobs;

select jsonb_build_object(
  'jobs_policies_now', (select jsonb_agg(policyname || ' ' || cmd || ' ' || permissive order by policyname)
                        from pg_policies where schemaname = 'public' and tablename = 'jobs'),
  'still_open', (select count(*) from pg_policies where schemaname = 'public' and tablename = 'jobs'
                  and coalesce(qual, 'true') = 'true' and coalesce(with_check, 'true') = 'true'),
  'staff_logins', (select count(*) from public.profiles where role in ('admin','user','sales','manufacturing')),
  'staff_logins_inactive', (select count(*) from public.profiles where role in ('admin','user','sales','manufacturing') and active = false),
  'verification_switch_on', public.verification_required(),
  'staff_logins_unverified', (select count(*) from public.profiles where role in ('admin','user','sales','manufacturing') and email_verified_at is null)
) as jobs_fix;
