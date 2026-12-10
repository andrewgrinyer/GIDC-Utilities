-- ====================================================================
--  FINAL MEASURE APP (finalmeasure.gidc.ca, Final Measure 1.1)
--  Run this in the Supabase SQL editor AFTER sold-jobs-to-portal.sql.
--  SAFE TO RUN TWICE: it only replaces its own functions and policies.
--  No order, job or login is changed by running it.
-- ====================================================================
--
--  Andrew, 10 December 2026: the final measure is a separate app
--  altogether, designed only for the measurement tech, and only
--  administrators and measurement techs can use it.
--
--  A measurement tech is a login whose role is 'measure_tech' (picked as
--  "Measure Tech" on the People screen of the tools site). That role gets
--  nothing anywhere else: not the measurement app, not the dealer portal,
--  not the tools. Here it may:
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

create or replace function public.can_final_measure()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and p.role in ('admin', 'measure_tech'))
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
create or replace function public.is_measure_tech()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'measure_tech')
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
-- Only those four line fields can be set, and only on lines that exist.
-- p_fm: the order's finalMeasure (progress and confirmation), or null.
create or replace function public.gidc_fm_save(p_id uuid, p_rows jsonb, p_fm jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  d      public.dealer_orders%rowtype;
  rows_  jsonb;
  allowed text[] := array['width', 'height', 'hQty', 'hSize'];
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
   where id = p_id;
  return jsonb_build_object('saved', true, 'status', d.status::text);
end $$;
revoke all on function public.gidc_fm_save(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.gidc_fm_save(uuid, jsonb, jsonb) to authenticated;

notify pgrst, 'reload schema';
select 'final measure is in: administrators and Measure Tech logins can use finalmeasure.gidc.ca' as done;
