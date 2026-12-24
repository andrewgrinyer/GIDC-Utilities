-- =====================================================================
--  GIDC · Ordered Items dashboard (Tools 3.55, 20 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, policy and function is created with
--  "if not exists", "create or replace" or drop and create.
--  Needs profiles (login files), paint.sql, supplies.sql and the dealer
--  portal tables (dealer_orders) first. All are live.
--
--  Andrew, 20 Dec 2026: one screen of everything on order for jobs not yet
--  Shipped or Installed. First level Doors, Hardware, GDL, Paint, Supplies;
--  second level the vendor; third level the status.
--    Doors: all from Elmira, listed by PO (the maker does not matter).
--      Received when the line says so or the order is In Production or later.
--    GDL (Concept SGA): Received when the line says Received or Ready for
--      Install, or its door order status is Complete.
--    Hardware (handles, JRD): Ordered by the order's Hardware Ordered tick,
--      Received when the line's door order status is Complete. Plus the
--      Hardware POs from Order Supplies.
--    Paint: only the Paint ordering tool. Supplies: only Order Supplies.
--
--  Access is never touched from here. The server program
--  (powershell/gidc-ordered-sync.ps1) reads Access read only and sends the
--  open lines, already sorted into a status, through the ordered-sync edge
--  function to ordered_load().
--
--  WHAT IS HERE
--    can_use_ordered()  who may: admin and manufacturing. An allowlist.
--    ordered_lines      the open Access lines (doors, GDL, hardware).
--    ordered_state      when the server last sent.
--    ordered_load()     server only, all or nothing.
--    ordered_po_info    per PO: the supplier's order confirmation and the
--                       arrival date (Andrew 20 Dec: the suppliers will
--                       enter these themselves later; staff enter them now).
--    ordered_po_dates   every arrival date ever set for a PO: the first is
--                       the initial confirmation date, later ones revisions
--                       (Andrew 20 Dec: placed, want, initial confirmation
--                       and revised dates must all be available).
--    ordered_first_seen when the server first saw an Access line Ordered
--                       (Access has no ordered date). Lines already ordered
--                       on the first load are marked backfill, date unknown.
--    ordered_po_save()  save one PO's confirmation, want and arrival date.
--    ordered_items()    the page: Access lines + Paint POs + supply POs.
-- =====================================================================

create or replace function public.can_use_ordered()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid()
                    and coalesce(p.active, true)
                    and p.role in ('admin','manufacturing'));
$$;
comment on function public.can_use_ordered is
  'Who may open Ordered Items: admin and manufacturing (like Receiving). An allowlist.';

create table if not exists public.ordered_state (
  id         integer primary key default 1 check (id = 1),
  loaded_at  timestamptz,
  lines      integer not null default 0,
  last_seen  timestamptz
);
insert into public.ordered_state (id) values (1) on conflict (id) do nothing;

create table if not exists public.ordered_lines (
  kind            text not null check (kind in ('doors','gdl','hardware')),
  line_id         integer not null,              -- DoorOrders.DoorOrderID
  access_order_id integer not null,
  order_no        text,
  po              text,                          -- dealer code + last name + house number
  client          text,
  order_status    text,
  sales_date      date,
  install_date    date,
  vendor          text not null,
  item            text,
  qty             numeric(9,2) not null default 0,
  status          text not null check (status in ('to_order','ordered','received','reordered')),
  line_status     text,                          -- Access production status name
  primary key (kind, line_id)
);
create index if not exists ordered_lines_order on public.ordered_lines (access_order_id);

alter table public.ordered_lines enable row level security;
alter table public.ordered_state enable row level security;
drop policy if exists ordered_lines_read on public.ordered_lines;
create policy ordered_lines_read on public.ordered_lines for select to authenticated using (public.can_use_ordered());
drop policy if exists ordered_state_read on public.ordered_state;
create policy ordered_state_read on public.ordered_state for select to authenticated using (public.can_use_ordered());

-- server only (the edge function calls it with the service key). p_lines null = heartbeat.
create or replace function public.ordered_load(p_lines jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  update ordered_state set last_seen = now() where id = 1;
  if p_lines is null then return jsonb_build_object('ok', true); end if;
  if jsonb_typeof(p_lines) <> 'array' then raise exception 'lines must be a list'; end if;
  delete from ordered_lines where true;
  insert into ordered_lines (kind, line_id, access_order_id, order_no, po, client, order_status, sales_date, install_date,
                             vendor, item, qty, status, line_status)
  select l->>'kind', (l->>'line_id')::int, (l->>'order_id')::int, l->>'order_no', l->>'po', l->>'client', l->>'order_status',
         nullif(l->>'sales_date', '')::date, nullif(l->>'install_date', '')::date,
         coalesce(nullif(l->>'vendor', ''), 'Unknown'), l->>'item', coalesce((l->>'qty')::numeric, 0), l->>'status', l->>'line_status'
    from jsonb_array_elements(p_lines) l
   where (l->>'line_id') is not null and (l->>'order_id') is not null
  on conflict (kind, line_id) do nothing;
  get diagnostics n = row_count;
  -- first time a line is seen Ordered (or further): the placed date. On the very
  -- first load nothing is known, so those lines get no date (backfill).
  insert into ordered_first_seen (kind, line_id, ordered_at)
  select l.kind, l.line_id, case when (select loaded_at from ordered_state where id = 1) is null then null else now() end
    from ordered_lines l where l.status in ('ordered','received','reordered')
  on conflict (kind, line_id) do nothing;
  update ordered_state set loaded_at = now(), lines = n where id = 1;
  return jsonb_build_object('loaded', n);
end $$;
revoke all on function public.ordered_load(jsonb) from public, anon, authenticated;

-- the supplier's order confirmation and arrival date, one row per PO.
-- Key = kind + vendor + PO, so the same PO text at two vendors stays apart.
-- Who may change it goes through can_edit_ordered_po(), so supplier logins
-- (next step, Andrew 20 Dec) are one line there.
create table if not exists public.ordered_po_info (
  kind          text not null,
  vendor        text not null,
  po            text not null,
  confirmation  text,
  arrival_date  date,
  note          text,
  want_date     date,
  updated_at    timestamptz not null default now(),
  updated_by    text,
  primary key (kind, vendor, po)
);
alter table public.ordered_po_info enable row level security;
drop policy if exists ordered_po_info_read on public.ordered_po_info;
create policy ordered_po_info_read on public.ordered_po_info for select to authenticated using (public.can_use_ordered());

alter table public.ordered_po_info add column if not exists want_date date;

create table if not exists public.ordered_po_dates (
  id            bigserial primary key,
  kind          text not null,
  vendor        text not null,
  po            text not null,
  arrival_date  date,
  confirmation  text,
  set_at        timestamptz not null default now(),
  set_by        text
);
create index if not exists ordered_po_dates_po on public.ordered_po_dates (kind, vendor, po, set_at);
alter table public.ordered_po_dates enable row level security;
drop policy if exists ordered_po_dates_read on public.ordered_po_dates;
create policy ordered_po_dates_read on public.ordered_po_dates for select to authenticated using (public.can_use_ordered());

create table if not exists public.ordered_first_seen (
  kind       text not null,
  line_id    integer not null,
  ordered_at timestamptz,               -- null = already ordered on the first load (date unknown)
  primary key (kind, line_id)
);
alter table public.ordered_first_seen enable row level security;

create or replace function public.can_edit_ordered_po(p_kind text, p_vendor text)
returns boolean language sql stable security definer set search_path = public as $$
  select public.can_use_ordered();
$$;

drop function if exists public.ordered_po_save(text, text, text, text, date, text);
create or replace function public.ordered_po_save(p_kind text, p_vendor text, p_po text, p_confirmation text, p_arrival date,
                                                  p_want date default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare who text; prev date;
begin
  if not public.can_edit_ordered_po(p_kind, p_vendor) then raise exception 'Not allowed'; end if;
  if coalesce(btrim(p_po), '') = '' or coalesce(btrim(p_vendor), '') = '' then raise exception 'A PO and vendor are needed'; end if;
  select coalesce(nullif(name, ''), email) into who from profiles where id = auth.uid();
  select arrival_date into prev from ordered_po_dates where kind = p_kind and vendor = p_vendor and po = p_po order by set_at desc, id desc limit 1;
  if p_arrival is not null and (prev is null or prev <> p_arrival) then
    insert into ordered_po_dates (kind, vendor, po, arrival_date, confirmation, set_by)
    values (p_kind, p_vendor, p_po, p_arrival, nullif(btrim(coalesce(p_confirmation, '')), ''), who);
  end if;
  insert into ordered_po_info (kind, vendor, po, confirmation, arrival_date, want_date, note, updated_at, updated_by)
  values (p_kind, p_vendor, p_po, nullif(btrim(coalesce(p_confirmation, '')), ''), p_arrival, p_want, nullif(btrim(coalesce(p_note, '')), ''), now(), who)
  on conflict (kind, vendor, po) do update
     set confirmation = excluded.confirmation, arrival_date = excluded.arrival_date, want_date = excluded.want_date, note = excluded.note,
         updated_at = now(), updated_by = excluded.updated_by;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.ordered_po_save(text, text, text, text, date, date, text) from public, anon;
grant execute on function public.ordered_po_save(text, text, text, text, date, date, text) to authenticated;

-- the page. Access lines (less dealer orders already Shipped in the portal),
-- Paint POs and supply POs: open ones, and received in the last 30 days.
create or replace function public.ordered_items()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb;
begin
  if not public.can_use_ordered() then raise exception 'Not allowed'; end if;
  with shipped as (
    select distinct nullif(ltrim(regexp_replace(coalesce(d.access_order_no, ''), '\D', '', 'g'), '0'), '') as no
      from dealer_orders d where d.status::text = 'shipped'
  ),
  acc as (
    select jsonb_build_object('kind', l.kind, 'vendor', l.vendor, 'status', l.status, 'po', l.po, 'order_no', l.order_no,
             'order_id', l.access_order_id, 'client', l.client, 'order_status', l.order_status, 'since', l.sales_date,
             'install', l.install_date, 'item', l.item, 'qty', l.qty, 'line_status', l.line_status,
             'placed', (f.ordered_at at time zone 'America/Toronto')::date) as j
      from ordered_lines l left join ordered_first_seen f on f.kind = l.kind and f.line_id = l.line_id
     where nullif(ltrim(regexp_replace(coalesce(l.order_no, ''), '\D', '', 'g'), '0'), '') is null
        or nullif(ltrim(regexp_replace(coalesce(l.order_no, ''), '\D', '', 'g'), '0'), '') not in (select no from shipped where no is not null)
  ),
  paint as (
    select jsonb_build_object('kind', 'paint', 'vendor', 'Paint Orders', 'status', case when p.status = 'received' then 'received' else 'ordered' end,
             'po', coalesce(p.po_no, 'Request'), 'client', p.for_job, 'since', (p.requested_at at time zone 'America/Toronto')::date,
             'placed', (p.requested_at at time zone 'America/Toronto')::date,
             'needed', p.needed_by, 'received_on', p.received_on,
             'item', p.colour || case when p.custom then ' (Custom)' else '' end, 'qty', p.gallons, 'unit', 'gal') as j
      from paint_orders p
     where p.status = 'requested' or (p.status = 'received' and p.received_on >= current_date - 30)
  ),
  supp as (
    select jsonb_build_object('kind', case when c.code = 'hardware' or c.po_prefix = 'HDW' then 'hardware' else 'supplies' end,
             'vendor', coalesce(nullif(s.name, ''), nullif(o.supplier_name, ''), 'No Supplier'),
             'status', case when o.status = 'received' then 'received' else 'ordered' end,
             'po', o.po_no, 'client', c.name, 'since', (o.requested_at at time zone 'America/Toronto')::date,
             'placed', (o.requested_at at time zone 'America/Toronto')::date,
             'needed', o.needed_by, 'received_on', o.received_on,
             'item', l.shop_name, 'qty', l.qty, 'unit', l.unit) as j
      from supply_orders o
      join supply_categories c on c.code = o.category
      left join supply_suppliers s on s.id = o.supplier_id
      join supply_order_lines l on l.order_id = o.id
     where o.status = 'requested' or (o.status = 'received' and o.received_on >= current_date - 30)
  )
  select jsonb_build_object(
           'loaded_at', (select loaded_at from ordered_state where id = 1),
           'last_seen', (select last_seen from ordered_state where id = 1),
           'rows', coalesce((select jsonb_agg(j) from (select j from acc union all select j from paint union all select j from supp) x), '[]'::jsonb),
           'po_info', coalesce((select jsonb_agg(jsonb_build_object('kind', i.kind, 'vendor', i.vendor, 'po', i.po, 'confirmation', i.confirmation,
                                  'arrival', i.arrival_date, 'want', i.want_date, 'note', i.note, 'by', i.updated_by, 'at', i.updated_at,
                                  'dates', (select jsonb_agg(jsonb_build_object('arrival', d.arrival_date, 'at', d.set_at, 'by', d.set_by) order by d.set_at, d.id)
                                              from ordered_po_dates d where d.kind = i.kind and d.vendor = i.vendor and d.po = i.po)))
                                from ordered_po_info i), '[]'::jsonb))
    into out;
  return out;
end $$;
revoke all on function public.ordered_items() from public, anon;
grant execute on function public.ordered_items() to authenticated;
