-- ====================================================================
--  MEASUREMENT SYNC, CHANGES ONLY (every minute)
--  Run in the Supabase SQL editor, or by the Install Supabase Action.
--  SAFE TO RUN TWICE: it only adds or replaces one function of its own.
--  It changes no job, no order and no row of the Access list.
--  Needs measurement-access-link.sql first.
-- ====================================================================
--
--  Andrew, 15 December 2026: the measurement sync should run about every
--  minute and send only what changed, instead of the whole Access list
--  once an hour.
--
--  The hourly SEND still works exactly as before: it empties
--  access_customers and writes every row again. This adds a second way
--  in, used by gidc-measurement-sync.ps1 -Changes:
--
--    gidc_access_customers_merge(p_rows, p_gone, p_all)
--      p_rows  the customers that are new or changed since the last run,
--              written over their old row (or added)
--      p_gone  estimate ids that are no longer in the Access list
--      p_all   true when p_rows is the WHOLE list: every row not in it
--              is removed. Used for the first run and once an hour to
--              stay exactly in step, without the table ever being empty.
--
--  All of it happens in one transaction, so nobody ever sees a half list.
--
--  SOLD JOBS TO THE PORTAL STILL FIRE. The trigger access_customers_to_portal
--  (sold-jobs-to-portal.sql) is a statement trigger AFTER INSERT. An
--  INSERT ... ON CONFLICT DO UPDATE fires the statement INSERT trigger
--  even when every row was an update, so a customer whose SalesDate
--  appears in Access is sent to the portal on the next minute, the same
--  as when the whole list is rewritten.
--
--  After a merge the edge function runs gidc_sync_measurement_jobs(true),
--  the same rules as the hourly run (measurement-access-link.sql).
-- ====================================================================

do $$
begin
  if to_regclass('public.access_customers') is null then
    raise exception 'Run measurement-access-link.sql first: the Access customer list is not here.';
  end if;
end $$;

create or replace function public.gidc_access_customers_merge(
  p_rows jsonb, p_gone integer[] default '{}', p_all boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  n_rows   integer := 0;
  n_gone   integer := 0;
  n_rest   integer := 0;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'p_rows must be a list of customers';
  end if;
  if p_all and jsonb_array_length(p_rows) = 0 then
    raise exception 'A whole list with nobody in it was refused, so nothing was removed.';
  end if;

  if jsonb_array_length(p_rows) > 0 then
    insert into public.access_customers as a (
      estimate_id, order_id, order_no, first_name, last_name, address, city,
      phone, phone2, email, rep, created_on, measure_on, sold_on, completed_on,
      estimate_status_id, estimate_status, estimate_status_sort,
      order_status_id, order_status, order_status_sort, sale_type_id, pulled_at)
    select r.estimate_id, r.order_id, r.order_no, r.first_name, r.last_name, r.address, r.city,
           r.phone, r.phone2, r.email, r.rep, r.created_on, r.measure_on, r.sold_on, r.completed_on,
           r.estimate_status_id, r.estimate_status, r.estimate_status_sort,
           r.order_status_id, r.order_status, r.order_status_sort, r.sale_type_id,
           coalesce(r.pulled_at, now())
      from jsonb_populate_recordset(null::public.access_customers, p_rows) r
     where r.estimate_id is not null
    on conflict (estimate_id) do update set
      order_id = excluded.order_id, order_no = excluded.order_no,
      first_name = excluded.first_name, last_name = excluded.last_name,
      address = excluded.address, city = excluded.city,
      phone = excluded.phone, phone2 = excluded.phone2, email = excluded.email,
      rep = excluded.rep, created_on = excluded.created_on, measure_on = excluded.measure_on,
      sold_on = excluded.sold_on, completed_on = excluded.completed_on,
      estimate_status_id = excluded.estimate_status_id, estimate_status = excluded.estimate_status,
      estimate_status_sort = excluded.estimate_status_sort,
      order_status_id = excluded.order_status_id, order_status = excluded.order_status,
      order_status_sort = excluded.order_status_sort, sale_type_id = excluded.sale_type_id,
      pulled_at = excluded.pulled_at;
    get diagnostics n_rows = row_count;
  end if;

  if coalesce(cardinality(p_gone), 0) > 0 then
    delete from public.access_customers where estimate_id = any(p_gone);
    get diagnostics n_gone = row_count;
  end if;

  if p_all then
    delete from public.access_customers
     where estimate_id not in (select (x ->> 'estimate_id')::integer
                                 from jsonb_array_elements(p_rows) x
                                where x ->> 'estimate_id' is not null);
    get diagnostics n_rest = row_count;
  end if;

  return jsonb_build_object('written', n_rows, 'removed', n_gone + n_rest,
                            'access_customers', (select count(*) from public.access_customers));
end $$;
revoke all on function public.gidc_access_customers_merge(jsonb, integer[], boolean) from public, anon, authenticated;
grant execute on function public.gidc_access_customers_merge(jsonb, integer[], boolean) to service_role;

notify pgrst, 'reload schema';
select 'measurement sync changes only is in' as done;
