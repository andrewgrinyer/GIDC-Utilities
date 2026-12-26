-- =====================================================================
--  GIDC · Scan and Order Log for Management (Tools 3.65, 21 Dec 2026)
--
--  SAFE TO RUN TWICE. The table and index use "if not exists", functions
--  are "create or replace", the trigger and policy are dropped first.
--  Needs sql/door-history.sql first (door_history). Reads the receiving,
--  Write To Access, change order and pallet tables only where they exist.
--
--  Andrew, 21 Dec 2026: "a management tab tile ... a list of the barcode
--  scans and order updates filterable by person".
--
--  WHAT IS HERE
--    can_see_activity_log()   who may read it: administrators only (an
--                             allowlist, in a helper, per CLAUDE.md).
--    order_status_log         NEW: one row each time a portal order's
--                             status changes, with who and when. The
--                             portal never kept this, so it starts empty
--                             and fills from the day this file is run.
--    gidc_activity_log(from, to, person, kind)
--                             one list, newest first, of:
--                               Scan / Tap / Whole Order  door_history from
--                                 Cutting, Finishing and Packing
--                               Access Update  the server writing a status
--                                 into Access, and changes the office made
--                                 in Access by hand
--                               Order Update  portal order status changes,
--                                 Accept the Order (Write To Access), pallets
--                                 cleared and packed, packing slips received,
--                                 change orders filed and decided
--                             plus the people in the range for the filter.
--
--  Nothing here writes Access, and nothing changes the screens.
-- =====================================================================

-- ---------- 1. who may read it ----------------------------------------
create or replace function public.can_see_activity_log()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles p
                  where p.id = auth.uid() and coalesce(p.active, true)
                    and p.role in ('admin'));
$$;
revoke all on function public.can_see_activity_log() from public, anon;
grant execute on function public.can_see_activity_log() to authenticated;

-- ---------- 2. portal order status changes, who and when --------------
create table if not exists public.order_status_log (
  id           bigserial primary key,
  at           timestamptz not null default now(),
  order_id     uuid not null,
  order_ref    text,
  status_from  text,
  status_to    text,
  by_id        uuid,
  by_name      text
);
create index if not exists order_status_log_at on public.order_status_log (at);
create index if not exists order_status_log_order on public.order_status_log (order_id);
alter table public.order_status_log enable row level security;
revoke all on public.order_status_log from anon, authenticated;
grant select on public.order_status_log to authenticated;
drop policy if exists order_status_log_read on public.order_status_log;
create policy order_status_log_read on public.order_status_log for select to authenticated
  using (public.can_see_activity_log());

create or replace function public.order_status_log_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status::text is distinct from old.status::text then
    insert into order_status_log (order_id, order_ref, status_from, status_to, by_id, by_name)
    values (new.id, new.order_ref, old.status::text, new.status::text, auth.uid(),
            coalesce((select nullif(btrim(name), '') from profiles where id = auth.uid()),
                     case when auth.uid() is null then 'Server' end));
  end if;
  return null;
end $$;
drop trigger if exists order_status_log on public.dealer_orders;
create trigger order_status_log after update of status on public.dealer_orders
  for each row execute function public.order_status_log_trg();

-- ---------- 3. the log ------------------------------------------------
create or replace function public.gidc_activity_label(p_action text)
returns text language sql immutable as $$
  select case p_action
    when 'cut'           then 'Cut'
    when 'trim_cut'      then 'Cut Valance Or Bump Stop'
    when 'sand'          then 'Initial Sand'
    when 'prime'         then 'Primed'
    when 'final_sand'    then 'Final Sand'
    when 'paint'         then 'Painted'
    when 'qc_pass'       then 'QC Passed'
    when 'qc_repaint'    then 'QC Failed, Repaint'
    when 'qc_hold'       then 'Quality Hold'
    when 'qc_back'       then 'Sent Back To QC'
    when 'size_hold'     then 'Size Check Quality Hold'
    when 'pack_on'       then 'On The Pallet'
    when 'pack_check'    then 'Pallet Check Scan'
    when 'pallet_packed' then 'Pallet Packed'
    when 'miscut'        then 'Mis Cut Reported'
    when 'remade'        then 'Mis Cut Remade'
    when 'access_write'  then 'Status Written To Access'
    when 'office_change' then 'Status Changed In Access By The Office'
    else initcap(replace(coalesce(p_action, ''), '_', ' ')) end
$$;

create or replace function public.gidc_activity_log(p_from date, p_to date,
                                                    p_person text default null, p_kind text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  t0 timestamptz;
  t1 timestamptz;
  ev jsonb := '[]'::jsonb;
  part jsonb;
  cap int := 3000;
  capped boolean := false;
  dh_people jsonb;
begin
  if not public.can_see_activity_log() then
    raise exception 'The Scan and Order Log is for administrators.';
  end if;
  -- whole Toronto days
  t0 := (coalesce(p_from, current_date)::timestamp at time zone 'America/Toronto');
  t1 := ((coalesce(p_to, current_date) + 1)::timestamp at time zone 'America/Toronto');

  -- door_history: the screens, and Access status updates
  select coalesce(jsonb_agg(x), '[]'::jsonb) into part from (
    select jsonb_build_object(
      'at', h.at,
      'who', coalesce(nullif(btrim(h.by_name), ''), 'Unknown'),
      'kind', case when h.station = 'access' then 'Access Update'
                   when h.how = 'scan' then 'Scan'
                   when h.how = 'hand' then 'Tap'
                   when h.how = 'order' then 'Whole Order'
                   else 'Screen Button' end,
      'station', initcap(h.station),
      'what', case when h.undo then 'Taken Back: ' else '' end || gidc_activity_label(h.action),
      'undo', h.undo,
      'order', coalesce(nullif(concat_ws(' ', co.order_no, co.client), ''),
                        (select d.order_ref from dealer_orders d where d.access_order_id = h.access_order_id limit 1),
                        case when h.access_order_id is not null then 'Access order ' || h.access_order_id end,
                        (select 'Pallet ' || pa.name from pallets pa where pa.id = h.pallet_id)),
      'door', coalesce(
                (select 'Door ' || (l->>'opening') ||
                        coalesce(' ' || nullif((select p->>'position' from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) p
                                                  where (p->>'id')::int = h.panel_id limit 1), ''), '')
                   from jsonb_array_elements(coalesce(co.lines, '[]'::jsonb)) l
                  where (l->>'id')::int = h.door_order_id limit 1),
                case when h.panel_id is not null then 'Sticker ' || h.panel_id end),
      'note', h.note) as x
    from door_history h
    left join cut_orders co on co.access_order_id = h.access_order_id
   where h.at >= t0 and h.at < t1
     and (p_person is null or p_person = '' or coalesce(nullif(btrim(h.by_name), ''), 'Unknown') = p_person)
   order by h.at desc
   limit cap) s;
  capped := jsonb_array_length(part) >= cap;
  ev := ev || part;
  -- everybody on the screens in the range, for the person filter
  select coalesce(jsonb_agg(distinct coalesce(nullif(btrim(h.by_name), ''), 'Unknown')), '[]'::jsonb) into dh_people
    from door_history h where h.at >= t0 and h.at < t1;

  -- portal order status changes
  select coalesce(jsonb_agg(jsonb_build_object(
      'at', o.at, 'who', coalesce(nullif(btrim(o.by_name), ''), 'Unknown'), 'kind', 'Order Update',
      'station', 'Portal', 'what', 'Status ' || initcap(replace(coalesce(o.status_from, '?'), '_', ' '))
                                    || ' To ' || initcap(replace(coalesce(o.status_to, '?'), '_', ' ')),
      'order', coalesce(o.order_ref, d.order_ref))), '[]'::jsonb) into part
    from order_status_log o left join dealer_orders d on d.id = o.order_id
   where o.at >= t0 and o.at < t1;
  ev := ev || part;

  -- Accept the Order / Write To Access
  if to_regclass('public.access_write_jobs') is not null then
    select coalesce(jsonb_agg(jsonb_build_object(
        'at', j.requested_at,
        'who', coalesce((select nullif(btrim(p.name), '') from profiles p where p.id = j.requested_by), 'Unknown'),
        'kind', 'Order Update', 'station', 'Portal',
        'what', case j.kind when 'new' then 'Accept The Order, Write To Access'
                            when 'split' then 'Write Split Part To Access'
                            when 'replace' then 'Accept The Changes, Rewrite In Access'
                            else 'Write Doors To Access' end || ' (' || initcap(j.status) || ')',
        'order', d.order_ref, 'note', left(j.message, 300))), '[]'::jsonb) into part
      from access_write_jobs j left join dealer_orders d on d.id = j.order_id
     where j.requested_at >= t0 and j.requested_at < t1;
    ev := ev || part;
  end if;

  -- pallets cleared for packing and packed
  if to_regclass('public.pallets') is not null then
    begin
      execute $q$
        select coalesce(jsonb_agg(e), '[]'::jsonb) from (
          select jsonb_build_object('at', pa.cleared_at, 'who', coalesce(nullif(btrim(pa.cleared_by), ''), 'Unknown'),
                   'kind', 'Order Update', 'station', 'Packing', 'what', 'Pallet Cleared For Packing',
                   'order', 'Pallet ' || coalesce(pa.name, '')) e
            from pallets pa where pa.cleared_at >= $1 and pa.cleared_at < $2
        ) s $q$ into part using t0, t1;
      ev := ev || part;
    exception when undefined_column then null;   -- no Cleared for Packing yet
    end;
  end if;

  -- packing slips received
  if to_regclass('public.recv_slips') is not null then
    select coalesce(jsonb_agg(jsonb_build_object(
        'at', r.received_at,
        'who', coalesce(nullif(btrim(r.received_by_name), ''),
                        (select nullif(btrim(p.name), '') from profiles p where p.id = r.received_by), 'Unknown'),
        'kind', 'Order Update', 'station', 'Receiving',
        'what', case when r.state = 'undone' then 'Taken Back: ' else '' end || 'Packing Slip Received'
                || ' (' || r.received || ' in' || case when r.backordered > 0 then ', ' || r.backordered || ' back ordered' else '' end || ')',
        'undo', r.state = 'undone',
        'order', nullif(concat_ws(' ', r.order_no, r.client), ''),
        'note', nullif(concat_ws(' ', r.supplier, case when r.slip_no is not null then 'slip ' || r.slip_no end), ''))), '[]'::jsonb)
      into part
      from recv_slips r
     where r.received_at >= t0 and r.received_at < t1;
    ev := ev || part;
  end if;

  -- change orders filed and decided
  if to_regclass('public.change_orders') is not null then
    select coalesce(jsonb_agg(e), '[]'::jsonb) into part from (
      select jsonb_build_object('at', c.created_at, 'who', coalesce(nullif(btrim(c.sent_by_name), ''), 'Unknown'),
               'kind', 'Order Update', 'station', 'Final Measure', 'what', 'Change Order Filed',
               'order', coalesce(c.customer, c.job_id)) e
        from change_orders c where c.created_at >= t0 and c.created_at < t1
      union all
      select jsonb_build_object('at', c.decided_at, 'who', coalesce(nullif(btrim(c.decided_by_name), ''), 'Unknown'),
               'kind', 'Order Update', 'station', 'Quotation Utility',
               'what', 'Change Order ' || initcap(replace(c.status, '_', ' ')),
               'order', coalesce(c.customer, c.job_id), 'note', c.reason)
        from change_orders c where c.decided_at >= t0 and c.decided_at < t1 and c.status <> 'replaced'
    ) s;
    ev := ev || part;
  end if;

  return jsonb_build_object(
    'people', coalesce((select jsonb_agg(w order by w) from (
                  select e->>'who' w from jsonb_array_elements(ev) e
                  union select x from jsonb_array_elements_text(dh_people) x) s), '[]'::jsonb),
    'capped', capped,
    'rows', coalesce((select jsonb_agg(e order by (e->>'at')::timestamptz desc)
                        from jsonb_array_elements(ev) e
                       where (p_person is null or p_person = '' or e->>'who' = p_person)
                         and (p_kind is null or p_kind = '' or e->>'kind' = p_kind)), '[]'::jsonb));
end $$;
revoke all on function public.gidc_activity_log(date, date, text, text) from public, anon;
grant execute on function public.gidc_activity_log(date, date, text, text) to authenticated;

notify pgrst, 'reload schema';
select 'Scan and Order Log is in: Management tile on the tools site' as done;
