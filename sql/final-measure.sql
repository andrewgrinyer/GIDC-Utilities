-- ====================================================================
--  FINAL MEASURE APP (finalmeasure.gidc.ca, Final Measure 1.3)
--  Run this in the Supabase SQL editor AFTER sold-jobs-to-portal.sql.
--  SAFE TO RUN TWICE: it only replaces its own functions and policies.
--  No order, job or login is changed by running it.
-- ====================================================================
--
--  Andrew, 10 December 2026: the final measure is a separate app
--  altogether, designed only for the measurement tech, and only
--  administrators and measurement techs can use it.
--
--  Andrew, 10 Dec: some people sell AND measure, so Measure Tech is a
--  TICK (profiles.measure_tech), not a team role. It sits on top of
--  whatever team access the person has (Sales, Staff, ...) and is ticked
--  on the People screen of the tools site, column "Measure Tech". A login
--  with the tick and no team access opens the Final Measure app and
--  nothing else: not the measurement app, not the dealer portal, not the
--  tools. Only an administrator can tick or untick it. The tick may:
--    * list and open the Grinyer orders made from sold measurement jobs
--      (measurement_portal_orders), and no other order,
--    * save its own final measure fields onto those orders, merged in by
--      the database so whatever the office typed on the order meanwhile
--      is kept,
--    * read the measurement job behind such an order, so CompanyCam can
--      find the job's project for its photos.
--  All through the functions below. Who may is one helper, an allowlist.
-- ====================================================================

do $$
begin
  if to_regclass('public.measurement_portal_orders') is null then
    raise exception 'Run sold-jobs-to-portal.sql first.';
  end if;
end $$;

-- the tick
alter table public.profiles add column if not exists measure_tech boolean not null default false;
-- 1.1 offered a team role 'measure_tech'; the live database refused it
-- (profiles_guard allows only the five team roles), but in case any login
-- carries it, it becomes the tick with no team access.
update public.profiles set measure_tech = true, role = null where role = 'measure_tech';

-- only an administrator ticks or unticks it (the SQL editor and the
-- create-dealer-user function have no auth.uid() and may)
create or replace function public.profiles_measure_tech_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if ((tg_op = 'INSERT' and new.measure_tech)
      or (tg_op = 'UPDATE' and new.measure_tech is distinct from old.measure_tech))
     and auth.uid() is not null and not public.is_admin() then
    raise exception 'Only an administrator can change Measure Tech';
  end if;
  return new;
end $$;
drop trigger if exists profiles_measure_tech_guard_trg on public.profiles;
create trigger profiles_measure_tech_guard_trg
  before insert or update on public.profiles
  for each row execute function public.profiles_measure_tech_guard();

-- the People screen reads portal_users, so the tick goes into it. Rebuilt
-- with whatever columns the earlier files gave profiles (two-sided-access
-- and email-verification add some), so the order these files run in, and
-- how often, does not matter.
do $$
declare cols text := 'p.id, p.name, p.email, p.role';
        has text[];
begin
  select array_agg(column_name::text) into has from information_schema.columns
   where table_schema = 'public' and table_name = 'profiles';
  if 'dealer_role' = any(has) then cols := cols || ', p.dealer_role'; end if;
  cols := cols || ', p.dealer_id';
  if 'created_at' = any(has) then cols := cols || ', p.created_at'; end if;
  if 'active' = any(has) then cols := cols || ', coalesce(p.active, true) as active'; end if;
  if 'email_verified_at' = any(has) then
    cols := cols || ', p.email_verified_at, (p.email_verified_at is not null) as email_verified';
  end if;
  cols := cols || ', p.measure_tech';
  -- added by later files (change-orders.sql, supplier-logins.sql); kept if there
  if 'change_order' = any(has) then cols := cols || ', p.change_order'; end if;
  if 'supplier_name' = any(has) then cols := cols || ', p.supplier_name'; end if;
  -- installer.sql (Tools 3.124) adds this; kept if it is there
  if 'install_manager' = any(has) then cols := cols || ', p.install_manager'; end if;
  cols := cols || ', d.name as dealer_name';
  execute 'drop view if exists public.portal_users';
  execute format('create view public.portal_users as select %s from public.profiles p '
              || 'left join public.dealers d on d.id = p.dealer_id', cols);
  execute 'grant select on public.portal_users to authenticated';
end $$;

-- Andrew, 10 Dec: in the dealer portal an administrator sees everything,
-- and a Measure Tech sees only Grinyer's side (Grinyer orders), the same as
-- office staff. Every portal rule compares dealer_id with my_dealer(), so
-- this one helper decides it. Rebuilt the way two-sided-access.sql and
-- email-verification.sql build it, with the tick added (both files now
-- carry the same clause, so running either again keeps it).
do $$
declare act text := ''; ev text := ''; dr text := ''; ord text := 'd.slug';
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public'
              and table_name = 'profiles' and column_name = 'dealer_role') then
    dr := 'when p.dealer_role is not null and p.dealer_id is not null then p.dealer_id';
  else   -- before two-sided-access.sql a dealer login had no team role
    dr := 'when p.role in (''dealer'', ''dealer_admin'') then p.dealer_id';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public'
              and table_name = 'profiles' and column_name = 'active') then
    act := 'and coalesce(p.active, true)';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public'
              and table_name = 'dealers' and column_name = 'active') then
    ord := 'd.active desc nulls last, d.slug';
  end if;
  if exists (select 1 from pg_proc f join pg_namespace n on n.oid = f.pronamespace
              where n.nspname = 'public' and f.proname = 'email_ok') then
    ev := 'when not public.email_ok() then null';
  end if;
  execute format($f$
    create or replace function public.my_dealer()
    returns uuid language sql stable security definer set search_path = public as $b$
      select case
               %s
               %s
               when p.role = 'user' or (coalesce(p.measure_tech, false) and p.role is distinct from 'admin')
                 then (select d.id from public.dealers d
                        where lower(regexp_replace(d.slug, '[^a-zA-Z0-9]', '', 'g')) = 'grinyer'
                        order by %s
                        limit 1)
               else null
             end
        from public.profiles p
       where p.id = auth.uid() %s;
    $b$ $f$, ev, dr, ord, act);
end $$;

create or replace function public.can_final_measure()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and (p.role = 'admin' or p.measure_tech))
$$;
revoke all on function public.can_final_measure() from public, anon;
grant execute on function public.can_final_measure() to authenticated;

-- the measurement job behind an order the final measure may open
create or replace function public.can_final_measure_job(p_job text)
returns boolean language sql stable security definer set search_path = public as $$
  select public.can_final_measure()
     and exists (select 1 from public.measurement_portal_orders m
                  where m.job_id = p_job and m.order_id is not null)
$$;
revoke all on function public.can_final_measure_job(text) from public, anon;
grant execute on function public.can_final_measure_job(text) to authenticated;

-- Andrew, 10 Dec: the final measure WILL NOT CHANGE anything that was
-- originally measured. A measurement tech may read the job behind one of
-- these orders (CompanyCam needs it) and nothing else, and may never write
-- a job at all, whatever any other policy on jobs allows. Restrictive
-- policies are ANDed with every other one, so this holds on their own.
-- Only a login that is a Measure Tech and NOTHING else on the team side.
-- Somebody who sells as well keeps their normal measurement app access to
-- their own jobs; the Final Measure app itself still never writes a job.
create or replace function public.is_measure_tech()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and p.measure_tech and p.role is null)
$$;
revoke all on function public.is_measure_tech() from public, anon;
grant execute on function public.is_measure_tech() to authenticated;

drop policy if exists jobs_final_measure_read on public.jobs;
create policy jobs_final_measure_read on public.jobs
  for select to authenticated using (public.can_final_measure_job(id));
drop policy if exists jobs_measure_tech_read_only_theirs on public.jobs;
create policy jobs_measure_tech_read_only_theirs on public.jobs as restrictive
  for select to authenticated using (not public.is_measure_tech() or public.can_final_measure_job(id));
drop policy if exists jobs_measure_tech_no_insert on public.jobs;
create policy jobs_measure_tech_no_insert on public.jobs as restrictive
  for insert to authenticated with check (not public.is_measure_tech());
drop policy if exists jobs_measure_tech_no_update on public.jobs;
create policy jobs_measure_tech_no_update on public.jobs as restrictive
  for update to authenticated using (not public.is_measure_tech());
drop policy if exists jobs_measure_tech_no_delete on public.jobs;
create policy jobs_measure_tech_no_delete on public.jobs as restrictive
  for delete to authenticated using (not public.is_measure_tech());

-- the orders, newest first
create or replace function public.gidc_fm_orders()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_final_measure() then
    raise exception 'This app is for administrators and measurement techs.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', o.id, 'order_ref', o.order_ref, 'customer_addr', o.customer_addr,
             'customer_city', o.customer_city, 'status', o.status::text,
             'created_at', o.created_at, 'form', o.form) order by o.created_at desc)
      from public.dealer_orders o
      join public.measurement_portal_orders m on m.order_id = o.id
     where o.status::text <> 'shipped'), '[]'::jsonb);
end $$;
revoke all on function public.gidc_fm_orders() from public, anon;
grant execute on function public.gidc_fm_orders() to authenticated;

create or replace function public.gidc_fm_order(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o jsonb;
begin
  if not public.can_final_measure() then
    raise exception 'This app is for administrators and measurement techs.';
  end if;
  select jsonb_build_object('id', d.id, 'order_ref', d.order_ref, 'customer_addr', d.customer_addr,
           'customer_city', d.customer_city, 'status', d.status::text, 'created_at', d.created_at, 'form', d.form)
    into o
    from public.dealer_orders d join public.measurement_portal_orders m on m.order_id = d.id
   where d.id = p_id;
  if o is null then raise exception 'That order is no longer in the portal.'; end if;
  return o;
end $$;
revoke all on function public.gidc_fm_order(uuid) from public, anon;
grant execute on function public.gidc_fm_order(uuid) to authenticated;

-- Save. p_rows: {"<line id>": {"final": {...}, "set": {"width":..,"height":..,"hQty":..,"hSize":..}}}
-- Only those five line fields can be set (paintColour from 1.7), and only on lines that exist.
-- p_fm: the order's finalMeasure (progress and confirmation), or null.
create or replace function public.gidc_fm_save(p_id uuid, p_rows jsonb, p_fm jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  d      public.dealer_orders%rowtype;
  rows_  jsonb;
  allowed text[] := array['width', 'height', 'hQty', 'hSize', 'paintColour'];   -- 1.7: a colour changed at the customer sign off
begin
  if not public.can_final_measure() then
    raise exception 'This app is for administrators and measurement techs.';
  end if;
  select d0.* into d from public.dealer_orders d0
    join public.measurement_portal_orders m on m.order_id = d0.id
   where d0.id = p_id for update of d0;
  if not found then raise exception 'That order is no longer in the portal.'; end if;
  if d.status::text = 'shipped' then raise exception 'That order has shipped.'; end if;

  select coalesce(jsonb_agg(
           case when coalesce(p_rows, '{}'::jsonb) ? (r ->> 'id')
                then r
                     || jsonb_build_object('final', p_rows -> (r ->> 'id') -> 'final')
                     || coalesce((select jsonb_object_agg(e.key, e.value)
                                    from jsonb_each(coalesce(p_rows -> (r ->> 'id') -> 'set', '{}'::jsonb)) e
                                   where e.key = any(allowed)), '{}'::jsonb)
                else r end order by n), '[]'::jsonb)
    into rows_
    from jsonb_array_elements(coalesce(d.form -> 'rows', '[]'::jsonb)) with ordinality t(r, n);

  update public.dealer_orders
     set form = jsonb_set(coalesce(form, '{}'::jsonb), '{rows}', rows_)
                || case when p_fm is null then '{}'::jsonb else jsonb_build_object('finalMeasure', p_fm) end
                -- 1.11: a door changed to Custom at the sign off brings the order its custom colour,
                -- the one Sherwin Williams code and name the portal keeps per order
                || case when jsonb_typeof(p_fm #> '{colourSignOff,custom}') = 'object'
                         and exists (select 1 from jsonb_each(coalesce(p_rows, '{}'::jsonb)) e
                                      where lower(e.value -> 'set' ->> 'paintColour') = 'custom')
                        then jsonb_build_object('custom', coalesce(form -> 'custom', '{}'::jsonb)
                               || jsonb_strip_nulls(jsonb_build_object(
                                    'code', nullif(trim(p_fm #>> '{colourSignOff,custom,code}'), ''),
                                    'name', nullif(trim(p_fm #>> '{colourSignOff,custom,name}'), ''))))
                        else '{}'::jsonb end
   where id = p_id;
  return jsonb_build_object('saved', true, 'status', d.status::text);
end $$;
revoke all on function public.gidc_fm_save(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.gidc_fm_save(uuid, jsonb, jsonb) to authenticated;

notify pgrst, 'reload schema';
select 'final measure is in: administrators and Measure Tech logins can use finalmeasure.gidc.ca' as done;
