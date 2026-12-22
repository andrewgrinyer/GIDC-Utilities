-- =====================================================================
--  GIDC · Supplier Door Orders (Tools 3.83, 22 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, index, policy and function is created
--  with "if not exists", "create or replace" or drop and create. Running it
--  again changes no saved order, date or confirmation.
--  Needs supplier-logins.sql (profiles.supplier_name) and ordered-items.sql
--  first. Both are live.
--
--  Andrew, 22 Dec 2026 (thread "Build supplier door order tracker"):
--    Doors only (GDL gets its own window later). One list of every door
--    order with Elmira: the supplier's Sales Order #, our P.O., Initial Want
--    Date, Cut Date, Supplier Confirmed Date, Supplier Revised Date.
--    Green on track, yellow behind, red will miss the cut date.
--    Suppliers sign in, see ONLY their own orders, drop their order
--    confirmation and enter or update dates.
--    "Use confirming is mandatory": no supplier date reaches Access by
--    itself. Every new date is its own saved entry, waits flagged red
--    (NEW DATE, NEEDS UPDATING) and ONLY a Grinyer admin can approve or turn
--    it down. Approving sets the Revised delivery date and, with a tick
--    each, moves Cut, Prime, Paint and Packaging. The Initial dates never
--    change, so the original plan can always be seen.
--    Access is only written by the server, locally (16 Dec rule): an
--    approved move waits in sup_moves until gidc-supplier-sync.ps1 writes
--    it with a backup and reads it back.
--
--  WHO (helpers, an allowlist, never a policy reading a column):
--    can_use_supplier_orders()   staff view: admin and manufacturing
--                                (the same people as Ordered Items)
--    can_approve_supplier_dates() admin only
--    my_supplier()               the vendor a supplier login works for,
--                                from profiles.supplier_name, or null
--    A supplier never sees Access order numbers, customer details, prices,
--    cut / prime / paint / packaging dates, other suppliers, or orders not
--    sent yet. Everything a supplier reads comes from sup_supplier_list().
--
--  WHAT IS HERE
--    sup_settings        per vendor: is the supplier's date a ship date or
--                        an arrival date, transit days, working days before
--                        the cut the doors are needed. Andrew 22 Dec: Elmira's
--                        date = arrival at the shop; needed 1 day before cut.
--    sup_access          Access door orders, sent by the server (read only):
--                        P.O., status, dates, door lines
--    sup_initial         the first dates seen for each Access order, kept
--                        forever (the original plan)
--    sup_orders          one row per supplier Sales Order (a P.O. can have
--                        several)
--    sup_dates           every date ever entered, each its own row, with
--                        who, when, and the admin's decision
--    sup_confirmations   confirmation files dropped in, read on the device,
--                        and the line by line check
--    sup_moves           approved date moves waiting for the server
--
--  Andrew, 22 Dec 02:24 UTC: the date printed on an Elmira confirmation is
--  only the day they made it, never a delivery date (kept in the read as
--  confirmation_date). P.O.s like SHP00001 are shop stock from Order
--  Supplies: their own Supplies tab, visible to Elmira too, needed by date
--  from the supply order (no cut date). A P.O. on an Order Supplies order is
--  a supplies P.O.; every other P.O. is doors.
-- =====================================================================

do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'profiles' and column_name = 'supplier_name') then
    raise exception 'Run supplier-logins.sql first.';
  end if;
  if not exists (select 1 from pg_proc where proname = 'can_use_ordered') then
    raise exception 'Run ordered-items.sql first.';
  end if;
  if to_regclass('public.supply_orders') is null then
    raise exception 'Run supplies.sql first.';
  end if;
end $$;

-- ---------- who -------------------------------------------------------
create or replace function public.can_use_supplier_orders()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid()
                    and coalesce(p.active, true)
                    and p.role in ('admin','manufacturing'));
$$;
comment on function public.can_use_supplier_orders is
  'Who may open Supplier Door Orders on the Grinyer side: admin and manufacturing. An allowlist.';

create or replace function public.can_approve_supplier_dates()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid()
                    and coalesce(p.active, true)
                    and p.role = 'admin');
$$;
comment on function public.can_approve_supplier_dates is
  'Andrew 22 Dec 2026: only Grinyer admins confirm (approve or turn down) a supplier date.';

-- ---------- settings ---------------------------------------------------
create table if not exists public.sup_settings (
  vendor        text primary key,
  date_kind     text not null default 'arrival' check (date_kind in ('ship','arrival')),
  transit_days  integer not null default 0 check (transit_days between 0 and 30),
  need_days     integer not null default 1 check (need_days between 0 and 30),
  updated_at    timestamptz not null default now()
);
comment on table public.sup_settings is
  'Per vendor. date_kind: is the supplier''s date the day the doors leave them (ship) or arrive here (arrival). Arrival = ship + transit_days. Needed by = cut date less need_days WORKING days. Andrew 22 Dec 2026: Elmira''s dates are the day the doors arrive at the shop; the doors are wanted 1 day before the cut date.';
insert into public.sup_settings (vendor) values ('Elmira') on conflict do nothing;
-- One row per vendor AND kind of order (22 Dec 2026, handles and GDL join
-- the doors): doors, handles, gdl. Each row keeps its own date rule.
alter table public.sup_settings add column if not exists kind text not null default 'doors';
do $$ begin
  if exists (select 1 from pg_constraint where conname = 'sup_settings_pkey' and conrelid = 'public.sup_settings'::regclass and array_length(conkey, 1) = 1) then
    alter table public.sup_settings drop constraint sup_settings_pkey;
    alter table public.sup_settings add constraint sup_settings_pkey primary key (vendor, kind);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'sup_settings_kind_ok') then
    alter table public.sup_settings add constraint sup_settings_kind_ok check (kind in ('doors','handles','gdl'));
  end if;
end $$;
-- The login's Supplier Company (profiles.supplier_name) must equal this
-- company name, ignoring case and spaces; never part of a name, so another
-- company can never open Elmira's orders. Andrew 22 Dec: "Elmira Door and Trim".
alter table public.sup_settings add column if not exists company text;
update public.sup_settings set company = 'Elmira Door and Trim' where vendor = 'Elmira' and company is null;
-- Handles (Andrew 22 Dec): split between Cedar Shoppe and Elmira, chosen
-- order by order on the staff page (sup_choice), never by handle type.
-- need_days 0: handles are due at the shop by the Cut Date itself (Andrew 22 Dec)
insert into public.sup_settings (vendor, kind, company, need_days) values ('Elmira', 'handles', 'Elmira Door and Trim', 0), ('Cedar Shoppe', 'handles', 'Cedar Shoppe', 0)
  on conflict do nothing;
alter table public.sup_settings enable row level security;
drop policy if exists sup_settings_read on public.sup_settings;
create policy sup_settings_read on public.sup_settings for select to authenticated using (public.can_use_supplier_orders());

-- the vendor a supplier login works for. "Elmira Door + Trim" or "Elmira"
-- on the login both mean the vendor Elmira: the vendor's name must start
-- the supplier name. A login that is also staff, or inactive, is not a
-- supplier here.
create or replace function public.my_supplier()
returns text language sql stable security definer set search_path = public as $$
  select v.vendor
    from public.profiles p
    join public.sup_settings v
      on regexp_replace(lower(p.supplier_name), '\s+', '', 'g') = regexp_replace(lower(coalesce(v.company, v.vendor)), '\s+', '', 'g')
   where p.id = auth.uid()
     and coalesce(p.active, true)
     and coalesce(btrim(p.supplier_name), '') <> ''
     and coalesce(p.role, '') = ''
   order by length(v.vendor) desc
   limit 1;
$$;

create or replace function public.is_supplier()
returns boolean language sql stable security definer set search_path = public as $$
  select public.my_supplier() is not null;
$$;

-- the kinds of order (doors, handles, gdl) the caller's vendor is set up for
create or replace function public.my_supplier_kinds()
returns text[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(kind order by case kind when 'doors' then 1 when 'handles' then 2 else 3 end), '{}')
    from public.sup_settings where vendor = public.my_supplier();
$$;

-- ---------- Access door orders (server only writes) ---------------------
create table if not exists public.sup_access (
  order_no      text primary key,
  order_id      integer,
  po            text not null,
  order_status  text,
  sent          boolean not null default false,   -- ordered from the supplier (order status Order Sent or later, or the Doors Ordered tick)
  received      boolean not null default false,   -- every door line received (or the order In Production or later)
  sales_date    date,
  arrival       date,      -- Access Arrival Date (detail 29)
  cut           date,      -- Schedule Cut Date (30)
  prime         date,      -- Scheduled Prime Date (31)
  paint         date,      -- Scheduled Paint Date (32)
  pack          date,      -- Packaging Date (33)
  install       date,      -- Orders.InstallBookedDate (never moved here)
  doors         integer not null default 0,
  lines         jsonb not null default '[]'::jsonb,   -- [{opening, type, style, w, h, thick, core, qty, status}]
  seen_at       timestamptz not null default now()
);
create index if not exists sup_access_po on public.sup_access (po);
-- kind of order and the vendor it went to (22 Dec 2026). Doors: the doors
-- vendor (Elmira). Handles: the vendor chosen on the staff page, null until
-- chosen, and a null vendor is seen by no supplier.
alter table public.sup_access add column if not exists kind text not null default 'doors';
alter table public.sup_access add column if not exists vendor text;
-- handles: the order screen's Hardware Ordered radio button (Yes / No); sent = Yes
alter table public.sup_access add column if not exists hw text;
-- the day the doors were ordered, from the Access door product's Ordered note (detail 2, text like 21-Dec-26; Andrew 22 Dec)
alter table public.sup_access add column if not exists ordered_on date;
update public.sup_access set vendor = 'Elmira' where kind = 'doors' and vendor is null;
do $$ begin
  if exists (select 1 from pg_constraint where conname = 'sup_access_pkey' and conrelid = 'public.sup_access'::regclass and array_length(conkey, 1) = 1) then
    alter table public.sup_access drop constraint sup_access_pkey;
    alter table public.sup_access add constraint sup_access_pkey primary key (kind, order_no);
  end if;
end $$;
alter table public.sup_access enable row level security;
drop policy if exists sup_access_read on public.sup_access;
create policy sup_access_read on public.sup_access for select to authenticated using (public.can_use_supplier_orders());

create table if not exists public.sup_state (
  id         integer primary key default 1 check (id = 1),
  loaded_at  timestamptz,
  orders     integer not null default 0,
  last_seen  timestamptz
);
insert into public.sup_state (id) values (1) on conflict (id) do nothing;
alter table public.sup_state enable row level security;

-- the original plan: first values seen for each Access order, never changed
create table if not exists public.sup_initial (
  order_no    text primary key,
  arrival     date,
  cut         date,
  prime       date,
  paint       date,
  pack        date,
  captured_at timestamptz not null default now()
);
alter table public.sup_initial add column if not exists kind text not null default 'doors';
do $$ begin
  if exists (select 1 from pg_constraint where conname = 'sup_initial_pkey' and conrelid = 'public.sup_initial'::regclass and array_length(conkey, 1) = 1) then
    alter table public.sup_initial drop constraint sup_initial_pkey;
    alter table public.sup_initial add constraint sup_initial_pkey primary key (kind, order_no);
  end if;
end $$;
alter table public.sup_initial enable row level security;
drop policy if exists sup_initial_read on public.sup_initial;
create policy sup_initial_read on public.sup_initial for select to authenticated using (public.can_use_supplier_orders());

-- ---------- supplier sales orders --------------------------------------
create table if not exists public.sup_orders (
  id            bigserial primary key,
  vendor        text not null default 'Elmira',
  po            text not null,
  sales_order   text,                 -- the supplier's own number (Elmira's "Sales Order #" / "Confirmation #")
  date_ordered  date,
  initial_want  date,                 -- Andrew's sheet "Customer Requested Ship Date"; else the first Access Arrival Date
  shipping      text,                 -- the supplier's shipping update (Ready To Ship, Delayed, On Track)
  source        text not null default 'staff' check (source in ('sheet','access','supplier','staff')),
  hidden        boolean not null default false,
  created_at    timestamptz not null default now(),
  created_by    text
);
-- the kind of order this sales order is for (doors, handles, gdl): Elmira can
-- hold a door order and a handle order on the same P.O.
alter table public.sup_orders add column if not exists kind text not null default 'doors';
drop index if exists public.sup_orders_so;
create unique index if not exists sup_orders_so_kind on public.sup_orders (vendor, kind, sales_order) where sales_order is not null;
create index if not exists sup_orders_po on public.sup_orders (vendor, upper(po));
-- Ready To Ship button (Andrew 22 Dec): who pressed it and when
alter table public.sup_orders add column if not exists ready_at timestamptz;
alter table public.sup_orders add column if not exists ready_name text;
alter table public.sup_orders enable row level security;
drop policy if exists sup_orders_read on public.sup_orders;
create policy sup_orders_read on public.sup_orders for select to authenticated using (public.can_use_supplier_orders());

-- every date ever entered: never updated except for the admin's decision
create table if not exists public.sup_dates (
  id            bigserial primary key,
  sup_order     bigint not null references public.sup_orders(id) on delete cascade,
  value         date,                 -- the date; null when value_text says In Stock or TBD
  value_text    text check (value_text is null or value_text in ('In Stock','TBD')),
  note          text,
  entered_as    text not null check (entered_as in ('sheet','supplier','staff','admin')),
  entered_by    uuid,
  entered_name  text,
  entered_at    timestamptz not null default now(),
  status        text not null default 'pending' check (status in ('pending','approved','turned_down')),
  decided_by    uuid,
  decided_name  text,
  decided_at    timestamptz,
  decision_note text,
  move          bigint                -- the sup_moves row an approval queued
);
create index if not exists sup_dates_order on public.sup_dates (sup_order, entered_at);
create index if not exists sup_dates_pending on public.sup_dates (status) where status = 'pending';
-- Andrew 22 Dec: a date can cover only some doors ("one door might be late"). doors = the grouped
-- door keys it covers (size|core|style|thick, as sup-core groupLines makes them); null = every door.
-- Each door's date is the latest entry that covers it; the order's date is the latest door date.
alter table public.sup_dates add column if not exists doors jsonb;
alter table public.sup_orders add column if not exists ready_doors jsonb;
-- Andrew 22 Dec (second go): every single door has its own date field. One save can give several
-- doors several dates: door_dates = {"D5-1":"2027-01-12","D8-1":"TBD"}, only the doors that changed.
-- doors then lists the same keys; value is the latest of them. The admin approves the whole entry once.
alter table public.sup_dates add column if not exists door_dates jsonb;
alter table public.sup_dates enable row level security;
drop policy if exists sup_dates_read on public.sup_dates;
create policy sup_dates_read on public.sup_dates for select to authenticated using (public.can_use_supplier_orders());

create table if not exists public.sup_confirmations (
  id            bigserial primary key,
  sup_order     bigint not null references public.sup_orders(id) on delete cascade,
  path          text,                 -- storage path in the supplier-confirmations bucket
  file_name     text,
  read          jsonb not null default '{}'::jsonb,   -- what the device read: sales order, date, P.O., lines
  result        jsonb not null default '{}'::jsonb,   -- the line by line check against the Access order
  uploaded_as   text not null check (uploaded_as in ('supplier','staff','admin')),
  uploaded_by   uuid,
  uploaded_name text,
  uploaded_at   timestamptz not null default now()
);
create index if not exists sup_conf_order on public.sup_confirmations (sup_order, uploaded_at);
alter table public.sup_confirmations enable row level security;
drop policy if exists sup_conf_read on public.sup_confirmations;
create policy sup_conf_read on public.sup_confirmations for select to authenticated using (public.can_use_supplier_orders());

-- approved moves for the server to write into Access, all or nothing
create table if not exists public.sup_moves (
  id            bigserial primary key,
  date_id       bigint references public.sup_dates(id),
  order_no      text not null,
  dates         jsonb not null,       -- {"arrival":"2027-01-27","cut":"2027-01-29",...} only the dates to move
  before        jsonb,                -- what Access held, as the server read it before writing
  status        text not null default 'queued' check (status in ('queued','written','failed','cancelled')),
  requested_by  uuid,
  requested_name text,
  requested_at  timestamptz not null default now(),
  done_at       timestamptz,
  error         text
);
create index if not exists sup_moves_queued on public.sup_moves (status) where status = 'queued';
-- which kind of order the move writes (22 Dec 2026): doors = the door dates
-- 29 to 33; gdl = only the Grinyer Door Line Delivery Date (Andrew: "Yes")
alter table public.sup_moves add column if not exists kind text not null default 'doors';
alter table public.sup_moves enable row level security;
drop policy if exists sup_moves_read on public.sup_moves;
create policy sup_moves_read on public.sup_moves for select to authenticated using (public.can_use_supplier_orders());

-- ---------- confirmation files -------------------------------------------
insert into storage.buckets (id, name, public) values ('supplier-confirmations', 'supplier-confirmations', false) on conflict (id) do nothing;
-- path = <vendor lower case>/<uuid>.pdf. Staff read and add any; a supplier
-- only adds and reads under its own vendor folder.
drop policy if exists sup_conf_files_read on storage.objects;
create policy sup_conf_files_read on storage.objects for select to authenticated
  using (bucket_id = 'supplier-confirmations'
         and (public.can_use_supplier_orders()
              or (public.my_supplier() is not null and split_part(name, '/', 1) = lower(public.my_supplier()))));
drop policy if exists sup_conf_files_add on storage.objects;
create policy sup_conf_files_add on storage.objects for insert to authenticated
  with check (bucket_id = 'supplier-confirmations'
              and (public.can_use_supplier_orders()
                   or (public.my_supplier() is not null and split_part(name, '/', 1) = lower(public.my_supplier()))));

-- ---------- helpers --------------------------------------------------------
create or replace function public.sup_who()
returns text language sql stable security definer set search_path = public as $$
  select coalesce(nullif(btrim(name), ''), email) from public.profiles where id = auth.uid();
$$;
revoke all on function public.sup_who() from public, anon;

-- the role a caller acts in: admin / staff / supplier, or null
create or replace function public.sup_role()
returns text language sql stable security definer set search_path = public as $$
  select case when public.can_approve_supplier_dates() then 'admin'
              when public.can_use_supplier_orders() then 'staff'
              when public.my_supplier() is not null then 'supplier' end;
$$;

-- a supplier may only touch an order that is theirs AND sent to them: the
-- Access order of that kind went to the caller's vendor, and the vendor is
-- set up for that kind. Order Supplies P.O.s count under doors (their tab).
drop function if exists public.sup_po_is_sent(text);
create or replace function public.sup_po_is_sent(p_po text, p_kind text default 'doors')
returns boolean language sql stable security definer set search_path = public as $$
  select public.my_supplier() is not null and (
         exists (select 1 from public.sup_access a
                  where a.kind = coalesce(p_kind, 'doors') and upper(a.po) = upper(btrim(p_po)) and a.sent
                    and a.vendor = public.my_supplier()
                    and exists (select 1 from public.sup_settings v where v.vendor = a.vendor and v.kind = a.kind))
      or (coalesce(p_kind, 'doors') = 'doors' and exists (select 1 from public.supply_orders s
                  where upper(s.po_no) = upper(btrim(p_po)) and s.status <> 'cancelled'
                    and lower(coalesce(s.supplier_name, '')) like lower(public.my_supplier()) || '%')));
$$;

-- the vendor a staff entry belongs to: the vendor the Access order of that
-- kind went to, else the only vendor set up for that kind (doors: Elmira)
create or replace function public.sup_vendor_for(p_kind text, p_po text)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(
    (select a.vendor from public.sup_access a where a.kind = coalesce(p_kind, 'doors') and upper(a.po) = upper(btrim(p_po)) and a.vendor is not null
      order by a.received, a.order_no desc limit 1),
    (select min(v.vendor) from public.sup_settings v where v.kind = coalesce(p_kind, 'doors') having count(distinct v.vendor) = 1));
$$;
revoke all on function public.sup_vendor_for(text, text) from public, anon, authenticated;

-- the Order Supplies orders a vendor has: open, or received in the last 30 days
create or replace function public.sup_supply_rows(p_vendor text)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'po', upper(s.po_no), 'needed_by', s.needed_by, 'status', s.status, 'requested_at', s.requested_at,
           'received_on', s.received_on, 'note', s.note,
           'lines', (select coalesce(jsonb_agg(jsonb_build_object('item', l.shop_name, 'supplier_item', l.supplier_item, 'unit', l.unit, 'qty', l.qty)
                                               order by l.shop_name), '[]'::jsonb)
                       from supply_order_lines l where l.order_id = s.id))
           order by s.requested_at), '[]'::jsonb)
    from supply_orders s
   where lower(coalesce(s.supplier_name, '')) like lower(p_vendor) || '%'
     and (s.status = 'requested' or (s.status = 'received' and s.received_on > current_date - 30));
$$;
revoke all on function public.sup_supply_rows(text) from public, anon, authenticated;
revoke all on function public.sup_po_is_sent(text, text) from public, anon;

-- find or make the sales order row a date or confirmation belongs to
drop function if exists public.sup_order_for(text, text, text, text);
create or replace function public.sup_order_for(p_vendor text, p_po text, p_sales_order text, p_source text, p_kind text default 'doors')
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint; so text := nullif(btrim(coalesce(p_sales_order, '')), ''); v_po text := upper(btrim(coalesce(p_po, '')));
        k text := coalesce(p_kind, 'doors');
begin
  if v_po = '' then raise exception 'A P.O. is needed'; end if;
  if p_vendor is null then raise exception 'Choose the supplier for this order first'; end if;
  if not exists (select 1 from sup_settings where vendor = p_vendor and kind = k) then raise exception '% is not set up for %', p_vendor, k; end if;
  if so is not null then
    select id into v_id from sup_orders where vendor = p_vendor and kind = k and sales_order = so;
    if v_id is not null then
      if upper(btrim((select o.po from sup_orders o where o.id = v_id))) <> v_po then
        raise exception 'Sales Order % is already on another P.O.', so;
      end if;
      return v_id;
    end if;
    -- an order row with this P.O. and no sales order yet takes the number
    select id into v_id from sup_orders where vendor = p_vendor and kind = k and upper(sup_orders.po) = v_po and sales_order is null order by id limit 1;
    if v_id is not null then update sup_orders set sales_order = so where id = v_id; return v_id; end if;
  else
    select id into v_id from sup_orders where vendor = p_vendor and kind = k and upper(sup_orders.po) = v_po order by (sales_order is null) desc, id limit 1;
    if v_id is not null then return v_id; end if;
  end if;
  insert into sup_orders (vendor, kind, po, sales_order, source, created_by)
  values (p_vendor, k, v_po, so, p_source, public.sup_who()) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.sup_order_for(text, text, text, text, text) from public, anon, authenticated;

-- ---------- server: Access door orders in ---------------------------------
-- p_kind: which kind of order the list holds (doors from the door sync; gdl
-- from the GDL part of it). Only rows of that kind are replaced. A row's
-- vendor is o.vendor, else the only vendor set up for that kind.
drop function if exists public.sup_access_load(jsonb);
create or replace function public.sup_access_load(p_orders jsonb, p_kind text default 'doors')
returns jsonb language plpgsql security definer set search_path = public as $$
declare n integer; k text := coalesce(p_kind, 'doors');
begin
  if k not in ('doors','gdl','handles') then raise exception 'Unknown kind %', k; end if;
  if p_orders is null then
    if k = 'doors' then update sup_state set last_seen = now() where id = 1; end if;
    return jsonb_build_object('ok', true, 'heartbeat', true);
  end if;
  if jsonb_typeof(p_orders) <> 'array' then raise exception 'orders must be a list'; end if;
  delete from sup_access where kind = k;
  insert into sup_access (kind, vendor, hw, order_no, order_id, po, order_status, sent, received, sales_date, ordered_on, arrival, cut, prime, paint, pack, install, doors, lines, seen_at)
  select k,
         -- handles: the vendor an admin chose for the order (none yet = no supplier sees it)
         case when k = 'handles' then (select c.vendor from sup_choice c where c.kind = 'handles' and c.order_no = o->>'order_no')
              else coalesce(nullif(btrim(o->>'vendor'), ''), public.sup_vendor_for(k, '')) end,
         nullif(o->>'hw', ''), o->>'order_no', nullif(o->>'order_id', '')::int, upper(btrim(coalesce(o->>'po', ''))), o->>'order_status',
         coalesce((o->>'sent')::boolean, false), coalesce((o->>'received')::boolean, false),
         nullif(o->>'sales_date', '')::date, nullif(o->>'ordered_on', '')::date, nullif(o->>'arrival', '')::date, nullif(o->>'cut', '')::date,
         nullif(o->>'prime', '')::date, nullif(o->>'paint', '')::date, nullif(o->>'pack', '')::date, nullif(o->>'install', '')::date,
         -- on a door list GDL lines (product type 2 or 3) never count (Andrew 22 Dec), whatever the server sends
         case when k <> 'doors' then coalesce((o->>'doors')::int, 0)
              when exists (select 1 from jsonb_array_elements(coalesce(o->'lines', '[]'::jsonb)) l where l->>'pt' in ('2', '3'))
              then (select coalesce(sum(coalesce((l->>'qty')::int, 0)), 0) from jsonb_array_elements(o->'lines') l where coalesce(l->>'pt', '') not in ('2', '3'))
              else coalesce((o->>'doors')::int, 0) end,
         coalesce((select jsonb_agg(l) from jsonb_array_elements(coalesce(o->'lines', '[]'::jsonb)) l where k <> 'doors' or coalesce(l->>'pt', '') not in ('2', '3')), '[]'::jsonb), now()
    from jsonb_array_elements(p_orders) o
   where coalesce(o->>'order_no', '') <> '' and coalesce(btrim(o->>'po'), '') <> ''
     -- an order with only GDL doors is not an Elmira door order: it never appears on the door list
     and not (k = 'doors' and jsonb_array_length(coalesce(o->'lines', '[]'::jsonb)) > 0
              and not exists (select 1 from jsonb_array_elements(o->'lines') l where coalesce(l->>'pt', '') not in ('2', '3')))
  on conflict (kind, order_no) do nothing;
  get diagnostics n = row_count;
  perform public.sup_initial_fill(k);
  if k = 'doors' then update sup_state set loaded_at = now(), last_seen = now(), orders = n where id = 1; end if;
  return jsonb_build_object('loaded', n);
end $$;
revoke all on function public.sup_access_load(jsonb, text) from public, anon, authenticated;

-- the original plan, the first time an order of a kind is seen with dates;
-- a date the first load did not have (cut date typed later) fills in once
create or replace function public.sup_initial_fill(p_kind text)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into sup_initial (kind, order_no, arrival, cut, prime, paint, pack)
  select kind, order_no, arrival, cut, prime, paint, pack from sup_access
   where kind = p_kind and (arrival is not null or cut is not null or pack is not null)
  on conflict (kind, order_no) do nothing;
  update sup_initial i set arrival = coalesce(i.arrival, a.arrival), cut = coalesce(i.cut, a.cut), prime = coalesce(i.prime, a.prime),
                           paint = coalesce(i.paint, a.paint), pack = coalesce(i.pack, a.pack)
    from sup_access a
   where a.kind = p_kind and i.kind = a.kind and a.order_no = i.order_no
     and ((i.arrival is null and a.arrival is not null) or (i.cut is null and a.cut is not null) or (i.prime is null and a.prime is not null)
          or (i.paint is null and a.paint is not null) or (i.pack is null and a.pack is not null));
end $$;
revoke all on function public.sup_initial_fill(text) from public, anon, authenticated;

-- ---------- server: moves to write into Access ----------------------------
create or replace function public.sup_moves_queued()
returns jsonb language sql security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'kind', m.kind, 'order_no', m.order_no, 'dates', m.dates,
                                               'by', m.requested_name, 'at', m.requested_at) order by m.id), '[]'::jsonb)
    from sup_moves m where m.status = 'queued';
$$;
revoke all on function public.sup_moves_queued() from public, anon, authenticated;

create or replace function public.sup_move_done(p_id bigint, p_ok boolean, p_before jsonb, p_error text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  update sup_moves set status = case when p_ok then 'written' else 'failed' end, before = p_before,
                       done_at = now(), error = case when p_ok then null else left(coalesce(p_error, 'failed'), 500) end
   where id = p_id and status = 'queued';
  if not found then return jsonb_build_object('ok', false, 'message', 'Not waiting'); end if;
  -- the next read from Access shows the new dates; until then the page shows them as written
  if p_ok then
    update sup_access a set arrival = coalesce(nullif(m.dates->>'arrival', '')::date, a.arrival),
                            cut = coalesce(nullif(m.dates->>'cut', '')::date, a.cut),
                            prime = coalesce(nullif(m.dates->>'prime', '')::date, a.prime),
                            paint = coalesce(nullif(m.dates->>'paint', '')::date, a.paint),
                            pack = coalesce(nullif(m.dates->>'pack', '')::date, a.pack)
      from sup_moves m where m.id = p_id and a.kind = m.kind and a.order_no = m.order_no;
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.sup_move_done(bigint, boolean, jsonb, text) from public, anon, authenticated;

-- ---------- enter a date (supplier, staff or admin) ------------------------
-- Every entry is a new row and waits for an admin, whoever typed it
-- (Andrew 22 Dec: only Grinyer admins confirm). An admin's own entry also
-- waits until they press Approve on it, so the move screen is never skipped.
drop function if exists public.sup_enter_date(text, text, date, text, text, text);
drop function if exists public.sup_enter_date(text, text, date, text, text, text, text);
-- the door keys a date or a Ready To Ship covers: a list of short strings, or null for every door
create or replace function public.sup_door_keys(p jsonb)
returns jsonb language sql immutable as $$
  select case when p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) = 0 then null
              else (select jsonb_agg(distinct left(x, 120)) from jsonb_array_elements_text(p) x where btrim(x) <> '') end;
$$;
-- each door's own date: {key: 'YYYY-MM-DD' | 'In Stock' | 'TBD'}; null when empty; refuses anything else
create or replace function public.sup_door_dates(p jsonb)
returns jsonb language plpgsql stable as $$
declare k text; v text; out jsonb := '{}'::jsonb; dt date;
begin
  if p is null or jsonb_typeof(p) <> 'object' then return null; end if;
  for k, v in select key, value from jsonb_each_text(p) loop
    if btrim(coalesce(k, '')) = '' then continue; end if;
    v := btrim(coalesce(v, ''));
    if v in ('In Stock', 'TBD') then out := out || jsonb_build_object(left(btrim(k), 120), v); continue; end if;
    begin dt := v::date; exception when others then raise exception 'Use a date, In Stock or TBD for %', k; end;
    if dt < current_date - 400 or dt > current_date + 400 then raise exception 'That date looks wrong'; end if;
    out := out || jsonb_build_object(left(btrim(k), 120), dt::text);
  end loop;
  return case when out = '{}'::jsonb then null else out end;
end $$;
drop function if exists public.sup_enter_date(text, text, date, text, text, text, text);
drop function if exists public.sup_enter_date(text, text, date, text, text, text, text, jsonb);
create or replace function public.sup_enter_date(p_po text, p_sales_order text, p_date date, p_text text default null,
                                                 p_note text default null, p_shipping text default null, p_kind text default 'doors',
                                                 p_doors jsonb default null, p_door_dates jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r text := public.sup_role(); v text; oid bigint; did bigint; t text := nullif(btrim(coalesce(p_text, '')), ''); k text := coalesce(p_kind, 'doors');
        dd jsonb := public.sup_door_dates(p_door_dates); dk jsonb;
begin
  if r is null then raise exception 'Not allowed'; end if;
  if dd is not null then
    -- each door its own date: the entry's date is the latest door date (TBD counts as latest)
    select jsonb_agg(key), max(case when value ~ '^\d{4}-' then value::date end) into dk, p_date from jsonb_each_text(dd);
    t := case when exists (select 1 from jsonb_each_text(dd) where value = 'TBD') then 'TBD' when p_date is null then 'In Stock' end;
    if t = 'TBD' then p_date := null; end if;
    p_doors := dk;
  end if;
  v := case when r = 'supplier' then public.my_supplier() else public.sup_vendor_for(k, p_po) end;
  if r = 'supplier' and not public.sup_po_is_sent(p_po, k) then raise exception 'That P.O. is not one of your orders'; end if;
  if p_date is null and t is null and nullif(btrim(coalesce(p_shipping, '')), '') is null then raise exception 'Enter a date'; end if;
  if t is not null and t not in ('In Stock','TBD') then raise exception 'Use a date, In Stock or TBD'; end if;
  if p_date is not null and (p_date < current_date - 400 or p_date > current_date + 400) then raise exception 'That date looks wrong'; end if;
  oid := public.sup_order_for(v, p_po, p_sales_order, case when r = 'supplier' then 'supplier' else 'staff' end, k);
  if nullif(btrim(coalesce(p_shipping, '')), '') is not null then
    update sup_orders set shipping = left(btrim(p_shipping), 40) where id = oid;
  end if;
  -- Andrew 22 Dec: the date sets the shipping update by itself, nobody picks it.
  -- Later than the last date given = Delayed, otherwise On Track. A Ready To
  -- Ship from the sheet stays until a new date comes in.
  if p_date is not null and nullif(btrim(coalesce(p_shipping, '')), '') is null then
    update sup_orders o set shipping = case
        when (select d.value from sup_dates d where d.sup_order = oid and d.value is not null and d.status <> 'turned_down'
               order by d.entered_at desc, d.id desc limit 1) < p_date then 'Delayed' else 'On Track' end,
           ready_at = null, ready_name = null
     where o.id = oid;
  end if;
  if p_date is not null or t is not null then
    insert into sup_dates (sup_order, value, value_text, note, entered_as, entered_by, entered_name, doors, door_dates)
    values (oid, p_date, case when p_date is null then t end, left(nullif(btrim(coalesce(p_note, '')), ''), 300), r, auth.uid(), public.sup_who(),
            public.sup_door_keys(p_doors), dd)
    returning id into did;
  end if;
  return jsonb_build_object('ok', true, 'sup_order', oid, 'date_id', did);
end $$;
revoke all on function public.sup_enter_date(text, text, date, text, text, text, text, jsonb, jsonb) from public, anon;
grant execute on function public.sup_enter_date(text, text, date, text, text, text, text, jsonb, jsonb) to authenticated;

-- The supplier's Ready To Ship button (Andrew 22 Dec). One press marks the
-- order, with who and when; pressing Undo takes it back. No date changes and
-- nothing goes near Access, so no admin okay is needed.
drop function if exists public.sup_ready_to_ship(text, text, boolean);
drop function if exists public.sup_ready_to_ship(text, text, boolean, text);
create or replace function public.sup_ready_to_ship(p_po text, p_sales_order text, p_ready boolean, p_kind text default 'doors', p_doors jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r text := public.sup_role(); v text; oid bigint; last2 date[]; k text := coalesce(p_kind, 'doors');
begin
  if r is null then raise exception 'Not allowed'; end if;
  v := case when r = 'supplier' then public.my_supplier() else public.sup_vendor_for(k, p_po) end;
  if r = 'supplier' and not public.sup_po_is_sent(p_po, k) then raise exception 'That P.O. is not one of your orders'; end if;
  oid := public.sup_order_for(v, p_po, p_sales_order, case when r = 'supplier' then 'supplier' else 'staff' end, k);
  if p_ready then
    update sup_orders set shipping = 'Ready To Ship', ready_at = now(), ready_name = public.sup_who(), ready_doors = public.sup_door_keys(p_doors) where id = oid;
  else
    select array_agg(value order by entered_at desc, id desc) into last2
      from (select d.value, d.entered_at, d.id from sup_dates d where d.sup_order = oid and d.value is not null and d.status <> 'turned_down'
             order by d.entered_at desc, d.id desc limit 2) x;
    update sup_orders set shipping = case when coalesce(array_length(last2, 1), 0) = 2 and last2[1] > last2[2] then 'Delayed'
                                          when coalesce(array_length(last2, 1), 0) >= 1 then 'On Track' end,
                          ready_at = null, ready_name = null, ready_doors = null
     where id = oid;
  end if;
  return jsonb_build_object('ok', true, 'sup_order', oid);
end $$;
revoke all on function public.sup_ready_to_ship(text, text, boolean, text, jsonb) from public, anon;
grant execute on function public.sup_ready_to_ship(text, text, boolean, text, jsonb) to authenticated;

-- ---------- admin: approve or turn down -----------------------------------
-- p_dates: the dates to write into Access, only the ticked ones, e.g.
-- {"arrival":"2027-01-27","cut":"2027-01-29","prime":"2027-02-01"}.
-- Empty or null = approve the supplier date without touching Access
-- (In Stock, TBD, or an order Access does not know).
create or replace function public.sup_decide(p_date_id bigint, p_approve boolean, p_note text default null, p_dates jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d sup_dates; o sup_orders; a sup_access; mid bigint; k text; clean jsonb := '{}'::jsonb; dt date;
begin
  if not public.can_approve_supplier_dates() then raise exception 'Only a Grinyer admin can approve or turn down a date'; end if;
  select * into d from sup_dates where id = p_date_id for update;
  if not found then raise exception 'No such date'; end if;
  if d.status <> 'pending' then raise exception 'That date was already %', replace(d.status, '_', ' '); end if;
  if not p_approve then
    if coalesce(btrim(p_note), '') = '' then raise exception 'Say why, the supplier sees it'; end if;
    update sup_dates set status = 'turned_down', decided_by = auth.uid(), decided_name = public.sup_who(), decided_at = now(),
                         decision_note = left(btrim(p_note), 300) where id = d.id;
    return jsonb_build_object('ok', true);
  end if;
  if p_dates is not null and jsonb_typeof(p_dates) = 'object' then
    for k in select jsonb_object_keys(p_dates) loop
      if k not in ('arrival','cut','prime','paint','pack') then raise exception 'Unknown date %', k; end if;
      if nullif(p_dates->>k, '') is null then continue; end if;
      dt := (p_dates->>k)::date;
      if dt < current_date - 30 or dt > current_date + 400 then raise exception 'The % date looks wrong', k; end if;
      clean := clean || jsonb_build_object(k, dt::text);
    end loop;
  end if;
  if clean <> '{}'::jsonb then
    select * into o from sup_orders where id = d.sup_order;
    if o.kind not in ('doors', 'gdl') then raise exception 'Only door and GDL dates go into Access. Approve this date without moving any Access date.'; end if;
    -- GDL (Andrew 22 Dec): only the GDL Delivery Date moves, never cut, prime, paint or packaging
    if o.kind = 'gdl' and exists (select 1 from jsonb_object_keys(clean) x where x <> 'arrival') then
      raise exception 'For GDL only the Delivery Date goes into Access';
    end if;
    select * into a from sup_access where kind = o.kind and upper(po) = upper(o.po) order by received, order_no desc limit 1;
    if a.order_no is null then raise exception 'No Access order has the P.O. %', o.po; end if;
    if exists (select 1 from sup_moves where order_no = a.order_no and status = 'queued') then
      raise exception 'Order % already has dates waiting to go into Access. Wait a minute and try again.', a.order_no;
    end if;
    insert into sup_moves (date_id, order_no, dates, requested_by, requested_name, kind)
    values (d.id, a.order_no, clean, auth.uid(), public.sup_who(), o.kind) returning id into mid;
  end if;
  update sup_dates set status = 'approved', decided_by = auth.uid(), decided_name = public.sup_who(), decided_at = now(),
                       decision_note = left(nullif(btrim(coalesce(p_note, '')), ''), 300), move = mid where id = d.id;
  return jsonb_build_object('ok', true, 'move', mid);
end $$;
revoke all on function public.sup_decide(bigint, boolean, text, jsonb) from public, anon;
grant execute on function public.sup_decide(bigint, boolean, text, jsonb) to authenticated;

-- an admin may take back a move the server has not written yet
create or replace function public.sup_move_cancel(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_approve_supplier_dates() then raise exception 'Not allowed'; end if;
  update sup_moves set status = 'cancelled', done_at = now(), error = 'Cancelled by ' || coalesce(public.sup_who(), 'an admin')
   where id = p_id and status = 'queued';
  if not found then raise exception 'That move is no longer waiting'; end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.sup_move_cancel(bigint) from public, anon;
grant execute on function public.sup_move_cancel(bigint) to authenticated;

-- ---------- a confirmation was dropped -------------------------------------
drop function if exists public.sup_add_confirmation(text, text, text, text, jsonb, jsonb);
create or replace function public.sup_add_confirmation(p_po text, p_sales_order text, p_path text, p_file_name text,
                                                       p_read jsonb, p_result jsonb, p_kind text default 'doors')
returns jsonb language plpgsql security definer set search_path = public as $$
declare r text := public.sup_role(); v text; oid bigint; cid bigint; k text := coalesce(p_kind, 'doors');
begin
  if r is null then raise exception 'Not allowed'; end if;
  v := case when r = 'supplier' then public.my_supplier() else public.sup_vendor_for(k, p_po) end;
  if r = 'supplier' and not public.sup_po_is_sent(p_po, k) then raise exception 'That P.O. is not one of your orders'; end if;
  if p_path is not null and split_part(p_path, '/', 1) <> lower(coalesce(v, '-')) then raise exception 'Wrong folder'; end if;
  oid := public.sup_order_for(v, p_po, p_sales_order, case when r = 'supplier' then 'supplier' else 'staff' end, k);
  if p_read ? 'date_ordered' and nullif(p_read->>'date_ordered', '') is not null then
    update sup_orders set date_ordered = coalesce(date_ordered, (p_read->>'date_ordered')::date) where id = oid;
  end if;
  insert into sup_confirmations (sup_order, path, file_name, read, result, uploaded_as, uploaded_by, uploaded_name)
  values (oid, p_path, left(p_file_name, 200), coalesce(p_read, '{}'::jsonb), coalesce(p_result, '{}'::jsonb), r, auth.uid(), public.sup_who())
  returning id into cid;
  return jsonb_build_object('ok', true, 'sup_order', oid, 'confirmation', cid);
end $$;
revoke all on function public.sup_add_confirmation(text, text, text, text, jsonb, jsonb, text) from public, anon;
grant execute on function public.sup_add_confirmation(text, text, text, text, jsonb, jsonb, text) to authenticated;

-- ---------- admin: load Andrew's Order Updates sheet -----------------------
-- rows: [{sales_order, date_ordered, po, confirmed (date or "In Stock"/"TBD"),
--         revised, want, shipping}]. Sheet dates count as already approved
-- (they are what the office agreed with Elmira). Safe to load twice: a
-- sales order already loaded is left alone.
create or replace function public.sup_load_sheet(p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare x jsonb; oid bigint; added int := 0; skipped int := 0; who text := public.sup_who(); c text; rv text;
begin
  if not public.can_approve_supplier_dates() then raise exception 'Only an admin can load the sheet'; end if;
  for x in select * from jsonb_array_elements(p_rows) loop
    if coalesce(btrim(x->>'sales_order'), '') = '' or coalesce(btrim(x->>'po'), '') = '' then skipped := skipped + 1; continue; end if;
    if exists (select 1 from sup_orders where vendor = 'Elmira' and kind = 'doors' and sales_order = btrim(x->>'sales_order')) then skipped := skipped + 1; continue; end if;
    insert into sup_orders (vendor, po, sales_order, date_ordered, initial_want, shipping, source, created_by)
    values ('Elmira', upper(btrim(x->>'po')), btrim(x->>'sales_order'), nullif(x->>'date_ordered', '')::date,
            case when coalesce(x->>'want', '') ~ '^\d{4}-\d\d-\d\d$' then (x->>'want')::date end,
            nullif(btrim(coalesce(x->>'shipping', '')), ''), 'sheet', who)
    returning id into oid;
    c := btrim(coalesce(x->>'confirmed', '')); rv := btrim(coalesce(x->>'revised', ''));
    if c <> '' then
      insert into sup_dates (sup_order, value, value_text, entered_as, entered_name, entered_at, status, decided_by, decided_name, decided_at, decision_note)
      values (oid, case when c ~ '^\d{4}-\d\d-\d\d$' then c::date end, case when c in ('In Stock','TBD') then c end,
              'sheet', 'Order Updates sheet', now() - interval '1 second', 'approved', auth.uid(), who, now(), 'From the sheet');
    end if;
    if rv ~ '^\d{4}-\d\d-\d\d$' then
      insert into sup_dates (sup_order, value, entered_as, entered_name, status, decided_by, decided_name, decided_at, decision_note)
      values (oid, rv::date, 'sheet', 'Order Updates sheet', 'approved', auth.uid(), who, now(), 'From the sheet');
    end if;
    added := added + 1;
  end loop;
  return jsonb_build_object('added', added, 'skipped', skipped);
end $$;
revoke all on function public.sup_load_sheet(jsonb) from public, anon;
grant execute on function public.sup_load_sheet(jsonb) to authenticated;

-- ---------- admin / staff: settings ----------------------------------------
drop function if exists public.sup_save_settings(text, text, integer, integer);
create or replace function public.sup_save_settings(p_vendor text, p_date_kind text, p_transit integer, p_need integer, p_kind text default 'doors')
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_approve_supplier_dates() then raise exception 'Only an admin can change this'; end if;
  update sup_settings set date_kind = p_date_kind, transit_days = p_transit, need_days = p_need, updated_at = now()
   where vendor = p_vendor and kind = coalesce(p_kind, 'doors');
  if not found then raise exception 'No such supplier'; end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.sup_save_settings(text, text, integer, integer, text) from public, anon;
grant execute on function public.sup_save_settings(text, text, integer, integer, text) to authenticated;

-- ---------- the staff page ---------------------------------------------------
-- The dealer portal order for each Access order, matched by the Access link
-- the portal keeps (access_order_id, else access_order_no), never by name.
-- A split order opens its first part. Empty when the portal table is not here.
create or replace function public.sup_portal_links()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb; has_no boolean; has_split boolean;
begin
  if to_regclass('public.dealer_orders') is null then return '{}'::jsonb; end if;
  select bool_or(column_name = 'access_order_no'), bool_or(column_name = 'split_of') into has_no, has_split
    from information_schema.columns where table_schema = 'public' and table_name = 'dealer_orders';
  execute format($q$
    select coalesce(jsonb_object_agg(order_no, id), '{}'::jsonb) from (
      select distinct on (a.order_no) a.order_no, d.id
        from public.sup_access a
        join public.dealer_orders d
          on (d.access_order_id is not null and d.access_order_id::text = a.order_id::text) %s
       order by a.order_no, %s d.created_at
    ) x $q$,
    case when has_no then 'or btrim(d.access_order_no) = a.order_no' else '' end,   -- a null or blank number never equals an order number
    case when has_split then '(d.split_of is null) desc,' else '' end) into out;
  return out;
end $$;
revoke all on function public.sup_portal_links() from public, anon, authenticated;

-- p_kind: doors (default, what the live door page asks for), handles or gdl.
-- The same server job reads every kind, so sup_state tells for all of them.
-- Handles add 'choices' (the vendor chosen for each order) and 'vendors'.
drop function if exists public.sup_staff_list();
create or replace function public.sup_staff_list(p_kind text default 'doors')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb; k text := coalesce(p_kind, 'doors');
begin
  if not public.can_use_supplier_orders() then raise exception 'Not allowed'; end if;
  select jsonb_build_object(
    'role', public.sup_role(),
    'kind', k,
    'state', (select to_jsonb(s) from sup_state s where id = 1),
    'settings', (select coalesce(jsonb_agg(to_jsonb(v) order by v.vendor), '[]'::jsonb) from sup_settings v where v.kind = k),
    'access', (select coalesce(jsonb_agg(to_jsonb(a) || jsonb_build_object('initial', to_jsonb(i))), '[]'::jsonb)
                 from sup_access a left join sup_initial i on i.kind = a.kind and i.order_no = a.order_no where a.kind = k),
    'orders', (select coalesce(jsonb_agg(to_jsonb(o)), '[]'::jsonb) from sup_orders o where o.kind = k and not o.hidden),
    'dates', (select coalesce(jsonb_agg(to_jsonb(d) order by d.entered_at, d.id), '[]'::jsonb) from sup_dates d join sup_orders o on o.id = d.sup_order where o.kind = k),
    'confirmations', (select coalesce(jsonb_agg(to_jsonb(c) order by c.uploaded_at), '[]'::jsonb) from sup_confirmations c join sup_orders o on o.id = c.sup_order where o.kind = k),
    'shipments', (select coalesce(jsonb_agg(to_jsonb(x) order by x.entered_at), '[]'::jsonb) from sup_shipments x join sup_orders o on o.id = x.sup_order where o.kind = k and x.undone_at is null),
    'moves', (select coalesce(jsonb_agg(to_jsonb(m) order by m.id), '[]'::jsonb) from sup_moves m
               where k = 'doors' and (m.status = 'queued' or m.requested_at > now() - interval '30 days')),
    'supplies', case when k = 'doors' then public.sup_supply_rows('Elmira') else '[]'::jsonb end,
    'choices', (select coalesce(jsonb_agg(to_jsonb(c) order by c.order_no), '[]'::jsonb) from sup_choice c where c.kind = k),
    'portal', public.sup_portal_links()
  ) into out;
  return out;
end $$;
revoke all on function public.sup_staff_list(text) from public, anon;
grant execute on function public.sup_staff_list(text) to authenticated;

-- ---------- shipments (Andrew 22 Dec) -----------------------------------------
-- The supplier marks an order Shipped, or Partial Shipped with how many of
-- each door went; the rest is back ordered and its new arrival date goes to
-- an admin like any date. Undo keeps the row and stamps undone_at.
-- Received By GIDC is never set here: it comes from Access (the Receiving
-- app writes it there) through the server, line by line (lines[].rec).
create table if not exists public.sup_shipments (
  id          bigserial primary key,
  sup_order   bigint not null references public.sup_orders(id) on delete cascade,
  full_order  boolean not null default true,
  lines       jsonb not null default '[]'::jsonb,   -- partial: [{key, label, qty}] (key = size|core|style|thickness)
  doors       integer not null default 0,
  entered_at  timestamptz not null default now(),
  entered_by  uuid,
  entered_name text,
  undone_at   timestamptz,
  undone_name text
);
create index if not exists sup_shipments_order on public.sup_shipments (sup_order);
alter table public.sup_shipments enable row level security;
drop policy if exists sup_shipments_read on public.sup_shipments;
create policy sup_shipments_read on public.sup_shipments for select to authenticated using (public.can_use_supplier_orders());

-- shipping words from the dates alone (used when Ready To Ship or a shipment is undone)
create or replace function public.sup_shipping_from_dates(p_order bigint)
returns text language sql stable security definer set search_path = public as $$
  select case when count(*) = 2 and (array_agg(value order by entered_at desc, id desc))[1] > (array_agg(value order by entered_at desc, id desc))[2] then 'Delayed'
              when count(*) >= 1 then 'On Track' end
    from (select d.value, d.entered_at, d.id from sup_dates d where d.sup_order = p_order and d.value is not null and d.status <> 'turned_down'
           order by d.entered_at desc, d.id desc limit 2) x
$$;
revoke all on function public.sup_shipping_from_dates(bigint) from public, anon, authenticated;

drop function if exists public.sup_ship(text, text, jsonb, date);
drop function if exists public.sup_ship(text, text, jsonb, date, text);
drop function if exists public.sup_ship(text, text, jsonb, date, text, jsonb);
create or replace function public.sup_ship(p_po text, p_sales_order text, p_lines jsonb default null, p_back_date date default null, p_kind text default 'doors',
                                           p_back_doors jsonb default null, p_back_door_dates jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r text := public.sup_role(); v text; oid bigint; sid bigint; total int; n int; part boolean; k text := coalesce(p_kind, 'doors');
        bdd jsonb := public.sup_door_dates(p_back_door_dates); bt text;
begin
  if r is null then raise exception 'Not allowed'; end if;
  v := case when r = 'supplier' then public.my_supplier() else public.sup_vendor_for(k, p_po) end;
  if r = 'supplier' and not public.sup_po_is_sent(p_po, k) then raise exception 'That P.O. is not one of your orders'; end if;
  part := p_lines is not null and jsonb_typeof(p_lines) = 'array' and jsonb_array_length(p_lines) > 0;
  select coalesce(sum(a.doors), 0) into total from sup_access a where a.kind = k and upper(a.po) = upper(btrim(p_po)) and a.sent;
  if part then
    select coalesce(sum(greatest(coalesce((l->>'qty')::int, 0), 0)), 0) into n from jsonb_array_elements(p_lines) l;
    if n <= 0 then raise exception 'Enter how many doors shipped'; end if;
    if p_back_date is not null and (p_back_date < current_date - 30 or p_back_date > current_date + 400) then raise exception 'That date looks wrong'; end if;
  else
    n := total;
  end if;
  oid := public.sup_order_for(v, p_po, p_sales_order, case when r = 'supplier' then 'supplier' else 'staff' end, k);
  insert into sup_shipments (sup_order, full_order, lines, doors, entered_by, entered_name)
  values (oid, not part, case when part then p_lines else '[]'::jsonb end, n, auth.uid(), public.sup_who())
  returning id into sid;
  update sup_orders set shipping = case when part then 'Partial Shipped' else 'Shipped' end, ready_at = null, ready_name = null where id = oid;
  if part and bdd is not null then
    -- each back ordered door its own date (Andrew 22 Dec), one entry for the admin
    select max(case when value ~ '^\d{4}-' then value::date end) into p_back_date from jsonb_each_text(bdd);
    bt := case when exists (select 1 from jsonb_each_text(bdd) where value = 'TBD') then 'TBD' when p_back_date is null then 'In Stock' end;
    insert into sup_dates (sup_order, value, value_text, note, entered_as, entered_by, entered_name, doors, door_dates)
    values (oid, case when bt is null then p_back_date end, bt, 'Back ordered doors', r, auth.uid(), public.sup_who(),
            (select jsonb_agg(key) from jsonb_each_text(bdd)), bdd);
  elsif part and p_back_date is not null then
    -- the back ordered doors get their own date: the same split as a date for some doors (Andrew 22 Dec)
    insert into sup_dates (sup_order, value, note, entered_as, entered_by, entered_name, doors)
    values (oid, p_back_date, case when k = 'handles' then 'Back ordered handles' else 'Back ordered doors' end, r, auth.uid(), public.sup_who(),
            public.sup_door_keys(p_back_doors));
  end if;
  return jsonb_build_object('ok', true, 'shipment', sid, 'doors', n);
end $$;
revoke all on function public.sup_ship(text, text, jsonb, date, text, jsonb, jsonb) from public, anon;
grant execute on function public.sup_ship(text, text, jsonb, date, text, jsonb, jsonb) to authenticated;

create or replace function public.sup_ship_undo(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r text := public.sup_role(); sh sup_shipments; o sup_orders;
begin
  if r is null then raise exception 'Not allowed'; end if;
  select * into sh from sup_shipments where id = p_id and undone_at is null;
  if not found then raise exception 'That shipment is not there'; end if;
  select * into o from sup_orders where id = sh.sup_order;
  if r = 'supplier' and (o.vendor is distinct from public.my_supplier() or not public.sup_po_is_sent(o.po, o.kind)) then raise exception 'Not allowed'; end if;
  update sup_shipments set undone_at = now(), undone_name = public.sup_who() where id = p_id;
  update sup_orders set shipping = coalesce(
      (select case when s2.full_order then 'Shipped' else 'Partial Shipped' end from sup_shipments s2
        where s2.sup_order = o.id and s2.undone_at is null order by s2.full_order desc, s2.entered_at desc limit 1),
      public.sup_shipping_from_dates(o.id))
   where id = o.id;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.sup_ship_undo(bigint) from public, anon;
grant execute on function public.sup_ship_undo(bigint) to authenticated;

-- ---------- the supplier page ------------------------------------------------
-- Only what the supplier needs: their sales orders and the P.O.s sent to
-- them and not yet received, the door lines (style, size, core, quantity),
-- the want date and their own dates. No Access order number, customer,
-- price, Grinyer schedule, or orders not sent yet.
-- what a supplier may see of an order's lines. Doors: style, size, core,
-- quantity. Handles: type, handle, finish, quantity. Never a status or price.
create or replace function public.sup_supplier_lines(p_kind text, p_lines jsonb)
returns jsonb language sql immutable as $$
  select coalesce(jsonb_agg(case when p_kind = 'handles'
           then jsonb_build_object('opening', l->>'opening', 'type', l->>'type', 'handle', l->>'handle', 'finish', l->>'finish',
                                   'qty', l->'qty', 'rec', coalesce((l->>'rec')::boolean, false))
           else jsonb_build_object('opening', l->>'opening', 'type', l->>'type', 'style', l->>'style',
                                   'w', l->'w', 'h', l->'h', 'thick', l->>'thick', 'core', l->>'core', 'qty', l->'qty', 'rec', coalesce((l->>'rec')::boolean, false)) end), '[]'::jsonb)
    from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) l;
$$;
revoke all on function public.sup_supplier_lines(text, jsonb) from public, anon, authenticated;

-- the date the supplier is asked for: doors = the first Access Arrival Date;
-- handles = the order's first door Cut Date (Andrew 22 Dec: "By the Cut Date")
create or replace function public.sup_want(p_kind text, p_po text)
returns date language sql stable security definer set search_path = public as $$
  select case when p_kind = 'handles' then i.cut else i.arrival end
    from sup_access a join sup_initial i on i.kind = a.kind and i.order_no = a.order_no
   where a.kind = p_kind and a.po = p_po order by a.order_no desc limit 1;
$$;
revoke all on function public.sup_want(text, text) from public, anon, authenticated;

-- p_kind: doors (default), handles or gdl. Only Access orders of that kind
-- sent to the caller's own vendor, and only kinds the vendor is set up for.
-- 'kinds' tells the page which tabs to show.
drop function if exists public.sup_supplier_list();
create or replace function public.sup_supplier_list(p_kind text default 'doors')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v text := public.my_supplier(); out jsonb; k text := coalesce(p_kind, 'doors');
        ok boolean;
begin
  if v is null then raise exception 'Not allowed'; end if;
  ok := k = any(public.my_supplier_kinds());
  with sent as (
    select a.po, sum(a.doors)::int as doors, bool_and(a.received) as received, min(a.arrival) as arrival, min(a.ordered_on) as ordered_on,
           (array_agg(a.lines order by a.order_no desc))[1] as lines
      from sup_access a where ok and a.kind = k and a.vendor = v and a.sent group by a.po
  ), mine as (
    select o.* from sup_orders o where ok and o.vendor = v and o.kind = k and not o.hidden
  ), rows_ as (
    select m.id, m.sales_order, m.po, coalesce(m.date_ordered, s.ordered_on) as date_ordered, m.shipping, m.ready_doors,
           coalesce(m.initial_want, public.sup_want(k, m.po)) as want,
           s.doors, coalesce(s.received, false) as received,
           public.sup_supplier_lines(k, s.lines) as lines,
           coalesce((select jsonb_agg(jsonb_build_object('value', d.value, 'text', d.value_text, 'note', d.note,
                                                         'at', d.entered_at, 'doors', d.doors, 'door_dates', d.door_dates, 'status', d.status, 'decision_note', d.decision_note) order by d.entered_at, d.id)
                       from sup_dates d where d.sup_order = m.id), '[]'::jsonb) as dates,
           (select count(*) from sup_confirmations c where c.sup_order = m.id)::int as confirmations,
           coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'full', x.full_order, 'lines', x.lines, 'doors', x.doors, 'at', x.entered_at, 'name', x.entered_name) order by x.entered_at)
                       from sup_shipments x where x.sup_order = m.id and x.undone_at is null), '[]'::jsonb) as shipments
      from mine m left join sent s on s.po = m.po
     where s.po is not null
    union all
    -- sent to the supplier, no sales order row yet
    select null, null, s.po, s.ordered_on, null, null::jsonb,
           public.sup_want(k, s.po),
           s.doors, s.received,
           public.sup_supplier_lines(k, s.lines),
           '[]'::jsonb, 0, '[]'::jsonb
      from sent s
     where not s.received and not exists (select 1 from mine m where m.po = s.po)
  )
  select jsonb_build_object('vendor', v, 'kind', k, 'kinds', to_jsonb(public.my_supplier_kinds()), 'rows', coalesce(jsonb_agg(to_jsonb(r) order by r.date_ordered nulls last, r.sales_order), '[]'::jsonb))
    into out from rows_ r where not r.received;
  -- the Supplies tab: their Order Supplies P.O.s, with their own sales order rows and dates
  out := out || jsonb_build_object('supplies', (
    select coalesce(jsonb_agg(x || jsonb_build_object(
             'sales_orders', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'sales_order', o.sales_order, 'shipping', o.shipping,
                                'dates', (select coalesce(jsonb_agg(jsonb_build_object('value', d.value, 'text', d.value_text, 'note', d.note,
                                            'at', d.entered_at, 'doors', d.doors, 'door_dates', d.door_dates, 'status', d.status, 'decision_note', d.decision_note) order by d.entered_at, d.id), '[]'::jsonb)
                                            from sup_dates d where d.sup_order = o.id),
                                'confirmations', (select count(*) from sup_confirmations c where c.sup_order = o.id))), '[]'::jsonb)
                                from sup_orders o where o.vendor = v and o.kind = 'doors' and not o.hidden and upper(o.po) = x->>'po'))), '[]'::jsonb)
      from jsonb_array_elements(public.sup_supply_rows(v)) x));
  return out;
end $$;
revoke all on function public.sup_supplier_list(text) from public, anon;
grant execute on function public.sup_supplier_list(text) to authenticated;

-- ---------- handles: which vendor each order went to (Andrew 22 Dec) -------
-- "It's not split by handle type. You'll need to provide a list and we'll
-- toggle which went each way." One row per Access order and kind; no row,
-- or a null vendor, = not chosen yet, and no supplier sees the order.
create table if not exists public.sup_choice (
  kind        text not null default 'handles',
  order_no    text not null,
  vendor      text,
  chosen_by   uuid,
  chosen_name text,
  chosen_at   timestamptz not null default now(),
  primary key (kind, order_no)
);
alter table public.sup_choice enable row level security;
drop policy if exists sup_choice_read on public.sup_choice;
create policy sup_choice_read on public.sup_choice for select to authenticated using (public.can_use_supplier_orders());

-- Handle orders come from the server (gidc-supplier-handles.ps1) through
-- sup_access_load(orders, 'handles'). An earlier draft built them from
-- Ordered Items; Andrew 22 Dec: use the Hardware Ordered radio button.
drop trigger if exists sup_handles_after_load on public.ordered_lines;
drop function if exists public.sup_handles_after_load();
drop function if exists public.sup_handles_refresh();
drop function if exists public.sup_handle_line(text, numeric, text);

-- admin: choose the vendor for orders. p_rows: [{"order_no":"5294","vendor":"Cedar Shoppe"}],
-- vendor null or "" = not chosen. Only vendors set up for the kind.
create or replace function public.sup_choose_vendor(p_kind text, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare x jsonb; k text := coalesce(p_kind, 'handles'); v text; n int := 0;
begin
  if not public.can_approve_supplier_dates() then raise exception 'Only a Grinyer admin can choose the supplier'; end if;
  if k <> 'handles' then raise exception 'Only handle orders are chosen by hand'; end if;
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'rows must be a list'; end if;
  for x in select * from jsonb_array_elements(p_rows) loop
    v := nullif(btrim(coalesce(x->>'vendor', '')), '');
    if v is not null and not exists (select 1 from sup_settings where vendor = v and kind = k) then raise exception '% is not set up for handles', v; end if;
    if coalesce(btrim(x->>'order_no'), '') = '' then continue; end if;
    insert into sup_choice (kind, order_no, vendor, chosen_by, chosen_name, chosen_at)
    values (k, btrim(x->>'order_no'), v, auth.uid(), public.sup_who(), now())
    on conflict (kind, order_no) do update set vendor = excluded.vendor, chosen_by = excluded.chosen_by,
                                                 chosen_name = excluded.chosen_name, chosen_at = excluded.chosen_at;
    update sup_access set vendor = v where kind = k and order_no = btrim(x->>'order_no');
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'chosen', n);
end $$;
revoke all on function public.sup_choose_vendor(text, jsonb) from public, anon;
grant execute on function public.sup_choose_vendor(text, jsonb) to authenticated;

-- ---------- the red count on the tools landing tile ------------------------
create or replace function public.sup_waiting_count()
returns integer language sql stable security definer set search_path = public as $$
  select case when public.can_use_supplier_orders() then (select count(*)::int from sup_dates where status = 'pending') else 0 end;
$$;
revoke all on function public.sup_waiting_count() from public, anon;
grant execute on function public.sup_waiting_count() to authenticated;

-- nothing reads these tables directly from outside but the functions above
revoke insert, update, delete on public.sup_settings, public.sup_access, public.sup_initial, public.sup_orders, public.sup_dates,
                                public.sup_confirmations, public.sup_moves, public.sup_state, public.sup_choice from anon, authenticated;

-- the server's calls (through the supplier-sync edge function, service role)
do $$
declare f text;
begin
  foreach f in array array['sup_access_load(jsonb, text)', 'sup_moves_queued()', 'sup_move_done(bigint, boolean, jsonb, text)'] loop
    begin execute 'grant execute on function public.' || f || ' to service_role';
    exception when undefined_object then null; end;
  end loop;
end $$;
