-- SAFE TO RUN TWICE. Security review 25 Dec 2026, round 1 fixes.
-- 1. Database helpers nobody should run without signing in: taken away from
--    the public key (anon). Signed in pages and the server keep them.
-- 2. The old September "create own jobs" rule: any login could add a job.
--    Staff still add jobs through jobs_insert (is_staff).
-- 3. A shop login (no email, @shop.gidc.ca) may only hold production access.
-- 4. install_appt_ok: is this install job one the caller is invited to
--    (the installer app's own rule), or are they an Install Manager.
-- UNDO notes at the bottom.

-- 1 ---------------------------------------------------------------------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public'
              and p.proname in ('gidc_sync_dealer_orders','kpi_refresh_leads','kpi_refresh_portal','gidc_person_name',
                                'gidc_find_access_order','gidc_access_link','gidc_link_access','gidc_unlink_access',
                                'gidc_new_pallet','active_installers','supply_pick_of')
  loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated, service_role', f.sig);
  end loop;
end $$;

-- 2 ---------------------------------------------------------------------
drop policy if exists "create own jobs" on public.jobs;

-- 3 ---------------------------------------------------------------------
create or replace function public.profiles_shop_role_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if lower(coalesce(new.email, '')) like '%@shop.gidc.ca'
     and new.role is not null and new.role not in ('manufacturing','sanding','painting','board') then
    raise exception 'A login with no email can only have Production access (manufacturing, sanding, painting or board)';
  end if;
  if lower(coalesce(new.email, '')) like '%@shop.gidc.ca' and new.dealer_role is not null then
    raise exception 'A login with no email cannot have dealer access';
  end if;
  return new;
end $$;
drop trigger if exists profiles_shop_role_guard_trg on public.profiles;
create trigger profiles_shop_role_guard_trg
  before insert or update of role, dealer_role, email on public.profiles
  for each row execute function public.profiles_shop_role_guard();

-- 4 ---------------------------------------------------------------------
create or replace function public.install_appt_ok(p_appt integer)
returns boolean language sql stable security definer set search_path = public as $$
  select p_appt is not null and (public.can_manage_installs()
    or exists (select 1 from public.install_jobs j
                where j.appt_id = p_appt
                  and j.day between current_date - 7 and current_date + 14
                  and public.install_invited(j.team, (select name from public.profiles where id = auth.uid()))))
$$;
revoke all on function public.install_appt_ok(integer) from public, anon;
grant execute on function public.install_appt_ok(integer) to authenticated;

notify pgrst, 'reload schema';

select jsonb_build_object(
  'anon_can_still_run', (select coalesce(jsonb_agg(p.proname order by p.proname), '[]') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                         where n.nspname = 'public' and p.prosecdef and p.prorettype <> 'trigger'::regtype
                           and has_function_privilege('anon', p.oid, 'execute')),
  'jobs_insert_rules', (select jsonb_agg(policyname order by policyname) from pg_policies
                        where schemaname = 'public' and tablename = 'jobs' and cmd = 'INSERT'),
  'shop_logins_outside_production', (select count(*) from public.profiles where lower(email) like '%@shop.gidc.ca'
                                     and role not in ('manufacturing','sanding','painting','board'))
) as round_1;

-- UNDO
--   1: grant execute on function public.<name>(<args>) to anon;
--   2: create policy "create own jobs" on public.jobs for insert to authenticated with check (owner = auth.uid());
--   3: drop trigger profiles_shop_role_guard_trg on public.profiles;
--   4: drop function public.install_appt_ok(integer);  (deploy the old installer function first)
