-- =====================================================================
--  GIDC · Receiving: supplier packing slips mark doors Received (20 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, policy and function is created with
--  "if not exists", "create or replace" or drop and create.
--  Needs nothing else first (profiles from the login files).
--
--  Andrew, 20 Dec 2026: shop staff photograph the Elmira packing slip on a
--  phone. The slip is read, the order is matched (P.O. No. = dealer code,
--  last name, house number; no code = a Grinyer order), every door on the
--  slip is matched to a door on the order, staff check it and press
--  Receive. Received doors go to Received in Access; the order goes from
--  Order Sent (Access's Ordered) or To Be Ordered to In Production. Back ordered doors (Invoiced less than
--  Ordered) stay Ordered until a later slip brings them.
--  Andrew said yes: a door line with 2 doors moves only when both have
--  arrived; the order moves on the first delivery even with back orders.
--
--  The database is never Access. The server program
--  (powershell/gidc-receiving-sync.ps1) reads Access, sends the open orders
--  here, takes new receipts, saves them to a file on the server, and writes
--  Access locally in one transaction (Andrew, 16 Dec), then reports back.
--
--  WHAT IS HERE
--    can_use_receiving()  who may: admin and manufacturing (Andrew: "admin
--                         and shop employees"). An allowlist.
--    recv_orders          the open Access orders with their door lines and
--                         doors (from the server).
--    recv_slips           one row per slip received: what was read, who,
--                         when, and what the server wrote.
--    recv_panels          one row per door received (a door is received once).
--    recv_backorders      doors matched to a slip but back ordered.
--    recv_damaged         doors that arrived damaged (Andrew 20 Dec: Damaged
--                         button per door; the door line goes to QC Failed in
--                         Access, an email goes to Ashley and Andrew, photos
--                         go to CompanyCam). The replacement is received later
--                         like any door.
--    recv_ccam            the CompanyCam project used for an Access order.
--    recv_photos          every damage photo sent to CompanyCam.
--    recv_receive()       the Receive button.
--    recv_undo()          take a slip back while the server has not written it.
--    recv_load(), recv_pending(), recv_report()   server only.
-- =====================================================================

create or replace function public.can_use_receiving()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid()
                    and coalesce(p.active, true)
                    and p.role in ('admin','manufacturing'));
$$;
comment on function public.can_use_receiving is
  'Who may use Receiving: admin and manufacturing (Andrew 20 Dec 2026: admin and shop employees). '
  'An allowlist, so office, dealers, installers and any role added later are shut out.';

create table if not exists public.recv_state (
  id         integer primary key default 1 check (id = 1),
  revision   bigint not null default 0,
  changed_at timestamptz not null default now(),
  last_seen  timestamptz                      -- the server's last call
);
insert into public.recv_state (id) values (1) on conflict (id) do nothing;

create table if not exists public.recv_orders (
  access_order_id integer primary key,
  order_no     text,
  last_name    text,
  first_name   text,
  address1     text,
  client       text,
  order_status text,
  sales_date   date,
  lines        jsonb not null default '[]'::jsonb,   -- [{id, opening, type_id, type, qty, thick, core, style, order_w, order_h, cut_w, cut_h, status_id, status, panels:[{id, number, position, style}]}]
  loaded_at    timestamptz not null default now()
);

create table if not exists public.recv_slips (
  id              bigserial primary key,
  access_order_id integer not null,
  order_no        text,
  client          text,
  supplier        text,
  slip_no         text,
  slip_date       text,
  po              text,
  photo           text,                         -- path in Storage bucket recv-slips
  read            jsonb,                        -- what was read off the photo
  lines           jsonb,                        -- what staff confirmed, slip line by slip line
  received        integer not null default 0,   -- doors received on this slip
  backordered     integer not null default 0,
  received_by     uuid default auth.uid(),
  received_by_name text,
  received_at     timestamptz not null default now(),
  state           text not null default 'new' check (state in ('new','written','error','nothing','undone')),
  note            text,
  written_at      timestamptz
);
create index if not exists recv_slips_order on public.recv_slips (access_order_id);
create index if not exists recv_slips_state on public.recv_slips (state);

create table if not exists public.recv_panels (
  panel_id        integer primary key,          -- Access DoorOrderPanelID
  door_order_id   integer not null,             -- Access DoorOrderID (the door line)
  access_order_id integer not null,
  slip_id         bigint not null references public.recv_slips (id) on delete cascade,
  received_at     timestamptz not null default now()
);
create index if not exists recv_panels_line on public.recv_panels (door_order_id);

create table if not exists public.recv_backorders (
  slip_id         bigint not null references public.recv_slips (id) on delete cascade,
  panel_id        integer not null,
  door_order_id   integer not null,
  access_order_id integer not null,
  description     text,
  primary key (slip_id, panel_id)
);

create table if not exists public.recv_damaged (
  slip_id         bigint not null references public.recv_slips (id) on delete cascade,
  panel_id        integer not null,
  door_order_id   integer not null,
  access_order_id integer not null,
  door            text,                         -- "Door 3A"
  description     text,                         -- the slip line
  note            text,                         -- what staff typed
  primary key (slip_id, panel_id)
);
alter table public.recv_slips add column if not exists damaged integer not null default 0;
alter table public.recv_slips add column if not exists emailed_at timestamptz;

create table if not exists public.recv_ccam (
  access_order_id integer primary key,
  project_id      text not null,
  project_url     text,
  how             text,
  made_at         timestamptz not null default now()
);
create table if not exists public.recv_photos (
  id              bigserial primary key,
  access_order_id integer not null,
  panel_id        integer,
  door            text,
  note            text,
  cc_project      text,
  cc_photo        text,
  taken_by        uuid,
  taken_at        timestamptz not null default now()
);

-- what the server last wrote on each door line and order (so a second slip
-- or a re-run never writes twice)
create table if not exists public.recv_writes (
  kind       text not null check (kind in ('line','order')),
  id         integer not null,
  status_id  integer not null,
  old_status integer,
  written_at timestamptz not null default now(),
  primary key (kind, id)
);

alter table public.recv_state      enable row level security;
alter table public.recv_orders     enable row level security;
alter table public.recv_slips      enable row level security;
alter table public.recv_panels     enable row level security;
alter table public.recv_backorders enable row level security;
alter table public.recv_writes     enable row level security;
alter table public.recv_damaged    enable row level security;
alter table public.recv_ccam       enable row level security;
alter table public.recv_photos     enable row level security;
revoke all on public.recv_damaged, public.recv_ccam, public.recv_photos from anon, authenticated;
grant select on public.recv_damaged, public.recv_photos to authenticated;
do $$ begin execute 'revoke all on sequence public.recv_photos_id_seq from anon, authenticated'; end $$;
drop policy if exists recv_damaged_read on public.recv_damaged;
create policy recv_damaged_read on public.recv_damaged for select to authenticated using (public.can_use_receiving());
drop policy if exists recv_photos_read on public.recv_photos;
create policy recv_photos_read on public.recv_photos for select to authenticated using (public.can_use_receiving());
revoke all on public.recv_state, public.recv_orders, public.recv_slips, public.recv_panels,
              public.recv_backorders, public.recv_writes from anon, authenticated;
grant select on public.recv_state, public.recv_orders, public.recv_slips, public.recv_panels,
               public.recv_backorders to authenticated;
do $$ begin execute 'revoke all on sequence public.recv_slips_id_seq from anon, authenticated'; end $$;

drop policy if exists recv_state_read on public.recv_state;
create policy recv_state_read on public.recv_state for select to authenticated using (public.can_use_receiving());
drop policy if exists recv_orders_read on public.recv_orders;
create policy recv_orders_read on public.recv_orders for select to authenticated using (public.can_use_receiving());
drop policy if exists recv_slips_read on public.recv_slips;
create policy recv_slips_read on public.recv_slips for select to authenticated using (public.can_use_receiving());
drop policy if exists recv_panels_read on public.recv_panels;
create policy recv_panels_read on public.recv_panels for select to authenticated using (public.can_use_receiving());
drop policy if exists recv_backorders_read on public.recv_backorders;
create policy recv_backorders_read on public.recv_backorders for select to authenticated using (public.can_use_receiving());

-- the photos: private, read only through signed links from the function
insert into storage.buckets (id, name, public) values ('recv-slips', 'recv-slips', false) on conflict (id) do nothing;

-- ---------------------------------------------------------------------
--  The Receive button.
--  p_order   Access OrderID
--  p_slip    { supplier, slip_no, slip_date, po, photo, read, lines }
--  p_panels  the doors received (DoorOrderPanelIDs)
--  p_back    the doors back ordered [{ panel, description }]
--  p_damaged the doors that arrived damaged [{ panel, door, description, note }]
--            (Andrew 20 Dec: their door line goes to QC Failed in Access)
-- ---------------------------------------------------------------------
drop function if exists public.recv_receive(integer, jsonb, integer[], jsonb);
create or replace function public.recv_receive(p_order integer, p_slip jsonb, p_panels integer[], p_back jsonb default '[]'::jsonb,
                                               p_damaged jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o recv_orders; sid bigint; who text; n int := 0; already int := 0; nb int := 0; nd int := 0; pid int; lid int; b jsonb;
begin
  if not can_use_receiving() then raise exception 'Receiving is for admin and shop logins only.'; end if;
  select * into o from recv_orders where access_order_id = p_order;
  if not found then raise exception 'Order % is not on the open order list.', p_order; end if;
  if coalesce(cardinality(p_panels), 0) = 0 and jsonb_array_length(coalesce(p_back, '[]'::jsonb)) = 0
     and jsonb_array_length(coalesce(p_damaged, '[]'::jsonb)) = 0 then
    raise exception 'No doors picked.';
  end if;
  select coalesce(nullif(name, ''), email) into who from profiles where id = auth.uid();

  insert into recv_slips (access_order_id, order_no, client, supplier, slip_no, slip_date, po, photo, read, lines, received_by_name)
  values (p_order, o.order_no, o.client, left(p_slip->>'supplier', 80), left(p_slip->>'slip_no', 40), left(p_slip->>'slip_date', 40),
          left(p_slip->>'po', 120), left(p_slip->>'photo', 300), p_slip->'read', p_slip->'lines', who)
  returning id into sid;

  foreach pid in array coalesce(p_panels, '{}'::int[]) loop
    select (l->>'id')::int into lid
      from jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) p
     where (p->>'id')::int = pid limit 1;
    if lid is null then raise exception 'Door % is not on order %.', pid, o.order_no; end if;
    insert into recv_panels (panel_id, door_order_id, access_order_id, slip_id) values (pid, lid, p_order, sid)
      on conflict (panel_id) do nothing;
    if found then n := n + 1; else already := already + 1; end if;
  end loop;

  for b in select * from jsonb_array_elements(coalesce(p_back, '[]'::jsonb)) loop
    pid := (b->>'panel')::int; lid := null;
    select (l->>'id')::int into lid
      from jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) p
     where (p->>'id')::int = pid limit 1;
    if lid is null or exists (select 1 from recv_panels where panel_id = pid) then continue; end if;
    insert into recv_backorders (slip_id, panel_id, door_order_id, access_order_id, description)
    values (sid, pid, lid, p_order, left(b->>'description', 200)) on conflict do nothing;
    nb := nb + 1;
  end loop;

  for b in select * from jsonb_array_elements(coalesce(p_damaged, '[]'::jsonb)) loop
    pid := (b->>'panel')::int; lid := null;
    select (l->>'id')::int into lid
      from jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) p
     where (p->>'id')::int = pid limit 1;
    if lid is null then raise exception 'Door % is not on order %.', pid, o.order_no; end if;
    if exists (select 1 from recv_panels where panel_id = pid) then continue; end if;   -- received before: not this slip's door
    insert into recv_damaged (slip_id, panel_id, door_order_id, access_order_id, door, description, note)
    values (sid, pid, lid, p_order, left(b->>'door', 40), left(b->>'description', 200), left(b->>'note', 500)) on conflict do nothing;
    nd := nd + 1;
  end loop;

  update recv_slips set received = n, backordered = nb, damaged = nd,
         state = case when n = 0 and nd = 0 then 'nothing' else 'new' end,
         note = case when n = 0 and nd = 0 then 'Nothing new: every door picked was already received' end
   where id = sid;
  update recv_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('slip', sid, 'received', n, 'already', already, 'backordered', nb, 'damaged', nd);
end $$;

-- take a slip back, only while the server has not written it into Access
create or replace function public.recv_undo(p_slip bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s recv_slips;
begin
  if not can_use_receiving() then raise exception 'Receiving is for admin and shop logins only.'; end if;
  select * into s from recv_slips where id = p_slip for update;
  if not found then raise exception 'That slip is not there.'; end if;
  if s.state not in ('new','nothing','error') then
    raise exception 'Already written into Access. Change it in Access by hand.';
  end if;
  delete from recv_panels where slip_id = p_slip;
  delete from recv_backorders where slip_id = p_slip;
  delete from recv_damaged where slip_id = p_slip;
  update recv_slips set state = 'undone', note = 'Taken back', written_at = now() where id = p_slip;
  update recv_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('message', 'Taken back. Nothing was written into Access.');
end $$;

-- ---------------------------------------------------------------------
--  Server only
-- ---------------------------------------------------------------------
-- every open order, all or nothing. p_orders null = heartbeat only.
create or replace function public.recv_load(p_orders jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  update recv_state set last_seen = now() where id = 1;
  if p_orders is null then return jsonb_build_object('ok', true); end if;
  if jsonb_typeof(p_orders) <> 'array' then raise exception 'orders must be a list'; end if;
  delete from recv_orders where true;
  insert into recv_orders (access_order_id, order_no, last_name, first_name, address1, client, order_status, sales_date, lines, loaded_at)
  select (o->>'order_id')::int, o->>'order_no', o->>'last_name', o->>'first_name', o->>'address1', o->>'client',
         o->>'order_status', nullif(o->>'sales_date', '')::date, coalesce(o->'lines', '[]'::jsonb), now()
    from jsonb_array_elements(p_orders) o
   where (o->>'order_id') is not null
  on conflict (access_order_id) do nothing;
  get diagnostics n = row_count;
  update recv_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('loaded', n);
end $$;

-- the slips to write: per slip, the door lines that should now be Received
-- (every door on the line received, on this slip or before) and the order.
-- A line with a door marked damaged on this slip goes to QC Failed instead
-- (Andrew 20 Dec); its replacement, received on a later slip, makes it Received.
create or replace function public.recv_pending()
returns jsonb language sql stable security definer set search_path = public as $$
  with s as (select * from recv_slips where state = 'new' order by id limit 20),
  lines as (
    select s.id as slip_id, (l->>'id')::int as line,
           (select count(*) from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb))) as doors,
           (select count(*) from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) p
             where exists (select 1 from recv_panels r where r.panel_id = (p->>'id')::int and r.slip_id <= s.id)) as got,
           exists (select 1 from recv_panels r where r.slip_id = s.id and r.door_order_id = (l->>'id')::int) as touched,
           exists (select 1 from recv_damaged d where d.slip_id = s.id and d.door_order_id = (l->>'id')::int) as damaged
      from s join recv_orders o on o.access_order_id = s.access_order_id, jsonb_array_elements(o.lines) l
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'slip', s.id, 'order_id', s.access_order_id, 'order_no', s.order_no, 'client', s.client,
           'order_target', 'In Production',
           'lines', (select coalesce(jsonb_agg(jsonb_build_object('line', x.line, 'target', case when x.damaged then 'QC Failed' else 'Received' end,
                                                                   'last_written', w.status_id) order by x.line), '[]'::jsonb)
                       from lines x left join recv_writes w on w.kind = 'line' and w.id = x.line
                      where x.slip_id = s.id and (x.damaged or (x.touched and x.doors > 0 and x.got = x.doors))),
           'waiting', (select coalesce(jsonb_agg(x.line order by x.line), '[]'::jsonb)
                         from lines x where x.slip_id = s.id and x.touched and not x.damaged and x.got < x.doors)
         ) order by s.id), '[]'::jsonb)
    from s;
$$;

-- p_results: [{ slip, state: written|nothing|error, note, lines: [{ line, status_id, old_status }], order: { status_id, old_status } }]
create or replace function public.recv_report(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; l jsonb; n int := 0;
begin
  for r in select * from jsonb_array_elements(coalesce(p_results, '[]'::jsonb)) loop
    update recv_slips set state = case when r->>'state' in ('written','nothing','error') then r->>'state' else 'error' end,
                          note = left(r->>'note', 500), written_at = now()
     where id = (r->>'slip')::bigint and state = 'new';
    for l in select * from jsonb_array_elements(coalesce(r->'lines', '[]'::jsonb)) loop
      insert into recv_writes (kind, id, status_id, old_status)
      values ('line', (l->>'line')::int, (l->>'status_id')::int, nullif(l->>'old_status', '')::int)
      on conflict (kind, id) do update set status_id = excluded.status_id, written_at = now();
    end loop;
    if r ? 'order' and jsonb_typeof(r->'order') = 'object' then
      insert into recv_writes (kind, id, status_id, old_status)
      values ('order', (r->>'order_id')::int, (r->'order'->>'status_id')::int, nullif(r->'order'->>'old_status', '')::int)
      on conflict (kind, id) do update set status_id = excluded.status_id, written_at = now();
    end if;
    n := n + 1;
  end loop;
  if n > 0 then update recv_state set revision = revision + 1, changed_at = now() where id = 1; end if;
  return jsonb_build_object('reported', n);
end $$;

do $$
declare f text;
begin
  foreach f in array array['recv_load(jsonb)', 'recv_pending()', 'recv_report(jsonb)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    begin execute 'grant execute on function public.' || f || ' to service_role';
    exception when undefined_object then null; end;
  end loop;
  foreach f in array array['recv_receive(integer, jsonb, integer[], jsonb, jsonb)', 'recv_undo(bigint)', 'can_use_receiving()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

notify pgrst, 'reload schema';
