-- =====================================================================
--  GIDC · Door status history: who and when, for every change (20 Dec 2026)
--
--  SAFE TO RUN TWICE. Tables, indexes and functions use "if not exists" or
--  "create or replace", triggers and policies are dropped first, the
--  backfill skips rows already copied, and the metric rows are upserts.
--  Needs sql/cutting.sql, sql/finishing.sql, sql/packing.sql,
--  sql/cut-miscuts.sql and sql/door-status.sql first.
--
--  Andrew, 20 Dec 2026: every time a door status is updated, record who
--  and when. Access has no history table, so it lives here, and it feeds
--  the company dashboard: Cut, Painted, Packed and remakes (cutting and
--  painting).
--
--  WHAT IS HERE
--    door_history          one row per change, never edited: who, when,
--                          which door, what happened. A take back is its
--                          own row (undo = true), so nothing is lost.
--                          Fed by triggers on the screens' own tables:
--                            cut_scans      Cutting scans and ticks, take backs,
--                                           and the server's Cut write to Access
--                            finish_marks   Initial Sand, Prime, Final Sand,
--                                           Paint, QC pass / repaint / hold
--                            pack_marks     on the pallet, check scan
--                            pallets        a pallet fully checked (packed)
--                            cut_miscuts    mis cut reported, cancelled, remade
--                            door_status_writes  the server's status writes
--                            cut_orders     a status the OFFICE changed in
--                                           Access by hand, seen by the sync
--                                           (orders on the cut schedule window)
--    door_line_seen        the last status the sync saw on each line, so an
--                          office change can be told apart.
--    door_history_kpi()    rebuilds the dashboard numbers for a range of days
--                          from the history; runs by itself after every
--                          change. Metrics (by person, Toronto day):
--                            doors_cut       door stickers cut
--                            doors_painted   doors through Paint
--                            doors_qc        doors that passed QC
--                            doors_packed    doors confirmed on the check scan
--                            remakes         cutting + painting remakes
--                            remakes_cut     mis cuts, against who cut the door
--                            remakes_paint   QC fail to Repaint, against who
--                                            painted the door
--                          A step taken back does not count.
--    From DOOR_HISTORY_FROM (below) these numbers replace the ones typed
--    on the Daily Production page; typed days before it stay as they were.
--
--  Nothing here writes Access.
-- =====================================================================

-- ---------- 1. who may read it ----------------------------------------
-- An allowlist, in a helper (CLAUDE.md): admin, office and the shop.
create or replace function public.can_read_door_history()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles p
                  where p.id = auth.uid() and coalesce(p.active, true)
                    and p.role in ('admin', 'user', 'manufacturing'));
$$;
revoke all on function public.can_read_door_history() from public, anon;
grant execute on function public.can_read_door_history() to authenticated;

-- the day the automatic numbers take over from the typed ones
create or replace function public.door_history_from()
returns date language sql immutable as $$ select date '2026-12-20' $$;

-- ---------- 2. tables -------------------------------------------------
create table if not exists public.door_history (
  id              bigserial primary key,
  at              timestamptz not null default now(),
  by_id           uuid,
  by_name         text,
  station         text not null,          -- cutting, finishing, packing, access
  action          text not null,          -- cut, trim_cut, sand, prime, final_sand, paint,
                                          -- qc_pass, qc_repaint, qc_hold, pack_on, pack_check,
                                          -- pallet_packed, miscut, remade, access_write, office_change
  undo            boolean not null default false,
  access_order_id integer,
  door_order_id   integer,                -- the Access door line
  panel_id        integer,                -- the door sticker (DoorOrderPanelID)
  pallet_id       uuid,
  status_from     integer,                -- Access DoorProductionStatusID, on Access rows
  status_to       integer,
  how             text,                   -- scan, hand, order (a button for the whole order)
  note            text,
  src             text not null,          -- the table it came from
  src_id          text not null           -- that row's id
);
create unique index if not exists door_history_once on public.door_history (src, src_id, action, undo);
create index if not exists door_history_at on public.door_history (at);
create index if not exists door_history_panel on public.door_history (panel_id) where panel_id is not null;
create index if not exists door_history_line on public.door_history (door_order_id);
create index if not exists door_history_order on public.door_history (access_order_id);

alter table public.door_history enable row level security;
revoke all on public.door_history from anon, authenticated;
grant select on public.door_history to authenticated;
drop policy if exists door_history_read on public.door_history;
create policy door_history_read on public.door_history for select to authenticated
  using (public.can_read_door_history());

create table if not exists public.door_line_seen (
  door_order_id   integer primary key,
  access_order_id integer,
  status_id       integer,
  seen_at         timestamptz not null default now()
);
alter table public.door_line_seen enable row level security;
revoke all on public.door_line_seen from anon, authenticated;

-- ---------- 3. helpers ------------------------------------------------
create or replace function public.door_history_name(p_id uuid)
returns text language sql stable security definer set search_path = public as $$
  select nullif(btrim(name), '') from profiles where id = p_id;
$$;
revoke all on function public.door_history_name(uuid) from public, anon, authenticated;

create or replace function public.door_history_day(p_at timestamptz)
returns date language sql immutable as $$ select (p_at at time zone 'America/Toronto')::date $$;

-- ---------- 4. triggers on the screens' tables ------------------------
-- Cutting
create or replace function public.door_history_cut_scans()
returns trigger language plpgsql security definer set search_path = public as $$
declare act text := case when new.kind = 'door' then 'cut' else 'trim_cut' end;
begin
  if tg_op = 'INSERT' then
    insert into door_history (at, by_id, by_name, station, action, access_order_id, door_order_id, panel_id, how, src, src_id)
    values (new.scanned_at, new.scanned_by, door_history_name(new.scanned_by), 'cutting', act,
            new.access_order_id, new.door_order_id, new.panel_id, new.how, 'cut_scans', new.id::text)
    on conflict do nothing;
  else
    if new.state in ('undo','undone') and old.state not in ('undo','undone') then
      insert into door_history (by_id, by_name, station, action, undo, access_order_id, door_order_id, panel_id, how, note, src, src_id)
      values (auth.uid(), door_history_name(auth.uid()), 'cutting', act, true,
              new.access_order_id, new.door_order_id, new.panel_id, new.how, 'taken back', 'cut_scans', new.id::text)
      on conflict do nothing;
    end if;
    -- the server set the line to Cut in Access
    if new.state = 'written' and old.state is distinct from 'written' and new.kind = 'door' then
      insert into door_history (at, by_name, station, action, access_order_id, door_order_id, panel_id, status_from, status_to, note, src, src_id)
      values (coalesce(new.written_at, now()), 'Server (from the screens)', 'access', 'access_write',
              new.access_order_id, new.door_order_id, new.panel_id, new.old_status, 6, left(new.note, 300), 'cut_scans', new.id::text)
      on conflict do nothing;
    end if;
    -- a take back the server has put back in Access
    if new.state = 'undone' and old.state = 'undo' then
      insert into door_history (at, by_name, station, action, undo, access_order_id, door_order_id, panel_id, note, src, src_id)
      values (coalesce(new.written_at, now()), 'Server (from the screens)', 'access', 'access_write', true,
              new.access_order_id, new.door_order_id, new.panel_id, left(new.note, 300), 'cut_scans', new.id::text)
      on conflict do nothing;
    end if;
  end if;
  return null;
end $$;
drop trigger if exists door_history on public.cut_scans;
create trigger door_history after insert or update on public.cut_scans
  for each row execute function public.door_history_cut_scans();

-- Finishing
create or replace function public.door_history_finish_marks()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into door_history (at, by_id, by_name, station, action, access_order_id, door_order_id, panel_id, how, note, src, src_id)
    values (new.made_at, new.by_id, coalesce(nullif(btrim(new.by_name), ''), door_history_name(new.by_id)), 'finishing', new.step,
            new.access_order_id, new.door_order_id, new.panel_id, new.how, left(new.note, 300), 'finish_marks', new.id::text)
    on conflict do nothing;
  elsif new.state = 'undone' and old.state <> 'undone' then
    insert into door_history (at, by_id, by_name, station, action, undo, access_order_id, door_order_id, panel_id, how, note, src, src_id)
    values (coalesce(new.undone_at, now()), auth.uid(), door_history_name(auth.uid()), 'finishing', new.step, true,
            new.access_order_id, new.door_order_id, new.panel_id, new.how, 'taken back', 'finish_marks', new.id::text)
    on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists door_history on public.finish_marks;
create trigger door_history after insert or update on public.finish_marks
  for each row execute function public.door_history_finish_marks();

-- Packing: each door on the pallet and on the check scan
create or replace function public.door_history_pack_marks()
returns trigger language plpgsql security definer set search_path = public as $$
declare ao int; dl int;
begin
  -- the Access order and line of the sticker, when the cut schedule has it
  if new.panel_id is not null then
    select o.access_order_id, (l->>'id')::int into ao, dl
      from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) p
     where (p->>'id')::int = new.panel_id limit 1;
  end if;
  if ao is null and new.order_id is not null then
    select access_order_id into ao from dealer_orders where id = new.order_id;
  end if;
  if tg_op = 'INSERT' then
    insert into door_history (at, by_id, by_name, station, action, access_order_id, door_order_id, panel_id, pallet_id, how, note, src, src_id)
    values (new.made_at, new.by_id, coalesce(nullif(btrim(new.by_name), ''), door_history_name(new.by_id)), 'packing',
            'pack_' || new.pass, ao, dl, new.panel_id, new.pallet_id, new.how,
            case when new.panel_id is null then 'row ' || new.row_key end, 'pack_marks', new.id::text)
    on conflict do nothing;
  elsif new.state = 'undone' and old.state <> 'undone' then
    insert into door_history (at, by_id, by_name, station, action, undo, access_order_id, door_order_id, panel_id, pallet_id, how, note, src, src_id)
    values (coalesce(new.undone_at, now()), auth.uid(), door_history_name(auth.uid()), 'packing',
            'pack_' || new.pass, true, ao, dl, new.panel_id, new.pallet_id, new.how, 'taken back', 'pack_marks', new.id::text)
    on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists door_history on public.pack_marks;
create trigger door_history after insert or update on public.pack_marks
  for each row execute function public.door_history_pack_marks();

-- Packing: a whole pallet checked (this is what makes Ready for Install)
create or replace function public.door_history_pallets()
returns trigger language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if new.packed_at is not null and old.packed_at is null then
    k := new.id::text || '@' || extract(epoch from new.packed_at)::bigint;
    insert into door_history (at, by_id, by_name, station, action, pallet_id, src, src_id)
    values (new.packed_at, auth.uid(), coalesce(nullif(btrim(new.packed_by), ''), door_history_name(auth.uid())),
            'packing', 'pallet_packed', new.id, 'pallets', k)
    on conflict do nothing;
  elsif new.packed_at is null and old.packed_at is not null then
    k := new.id::text || '@' || extract(epoch from old.packed_at)::bigint;
    insert into door_history (by_id, by_name, station, action, undo, pallet_id, note, src, src_id)
    values (auth.uid(), door_history_name(auth.uid()), 'packing', 'pallet_packed', true, new.id,
            'a door came off the check', 'pallets', k)
    on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists door_history on public.pallets;
create trigger door_history after update of packed_at on public.pallets
  for each row execute function public.door_history_pallets();

-- Mis cuts
create or replace function public.door_history_cut_miscuts()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into door_history (at, by_id, by_name, station, action, access_order_id, door_order_id, panel_id, note, src, src_id)
    values (new.reported_at, new.reported_by, coalesce(nullif(btrim(new.reported_name), ''), door_history_name(new.reported_by)),
            'cutting', 'miscut', new.access_order_id, new.door_order_id, new.panel_id,
            left(new.reason || coalesce(': ' || new.note, ''), 300), 'cut_miscuts', new.id::text)
    on conflict do nothing;
  elsif new.state = 'cancelled' and old.state <> 'cancelled' then
    insert into door_history (at, by_id, by_name, station, action, undo, access_order_id, door_order_id, panel_id, note, src, src_id)
    values (coalesce(new.cancelled_at, now()), auth.uid(), door_history_name(auth.uid()), 'cutting', 'miscut', true,
            new.access_order_id, new.door_order_id, new.panel_id, 'cancelled', 'cut_miscuts', new.id::text)
    on conflict do nothing;
  elsif new.state = 'done' and old.state <> 'done' then
    insert into door_history (at, by_id, by_name, station, action, access_order_id, door_order_id, panel_id, src, src_id)
    values (coalesce(new.done_at, now()), auth.uid(), door_history_name(auth.uid()), 'cutting', 'remade',
            new.access_order_id, new.door_order_id, new.panel_id, 'cut_miscuts', new.id::text)
    on conflict do nothing;
  end if;
  return null;
end $$;
drop trigger if exists door_history on public.cut_miscuts;
create trigger door_history after insert or update on public.cut_miscuts
  for each row execute function public.door_history_cut_miscuts();

-- The server's Finishing and Packing status writes into Access
create or replace function public.door_history_status_writes()
returns trigger language plpgsql security definer set search_path = public as $$
declare r record;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;
  if tg_op = 'UPDATE' and new.status_id = old.status_id and new.written_at = old.written_at then return null; end if;
  insert into door_history (at, by_name, station, action, undo, access_order_id, door_order_id, status_to, note, src, src_id)
  values (case when tg_op = 'DELETE' then now() else r.written_at end, 'Server (from the screens)', 'access', 'access_write',
          tg_op = 'DELETE', r.access_order_id, r.door_order_id,
          case when tg_op = 'DELETE' then r.old_status else r.status_id end,
          case when tg_op = 'DELETE' then 'put back to what Access had' else r.source end,
          'door_status_writes', r.door_order_id || '@' || extract(epoch from clock_timestamp())::numeric(20,6))
  on conflict do nothing;
  return null;
end $$;
drop trigger if exists door_history on public.door_status_writes;
create trigger door_history after insert or update or delete on public.door_status_writes
  for each row execute function public.door_history_status_writes();

-- A status the office changed in Access by hand. The sync loads the cut
-- schedule window every few minutes; a line whose status moved without the
-- server having just written it was moved in Access.
create or replace function public.door_history_cut_orders()
returns trigger language plpgsql security definer set search_path = public as $$
declare l jsonb; lid int; sid int; was record;
begin
  for l in select x from jsonb_array_elements(coalesce(new.lines, '[]'::jsonb)) x loop
    lid := nullif(l->>'id', '')::int;
    sid := nullif(l->>'status_id', '')::int;
    continue when lid is null;
    select * into was from door_line_seen where door_order_id = lid;
    if not found then
      insert into door_line_seen (door_order_id, access_order_id, status_id) values (lid, new.access_order_id, sid);
      continue;
    end if;
    if was.status_id is distinct from sid then
      if not exists (select 1 from door_history h
                      where h.door_order_id = lid and h.action = 'access_write'
                        and h.at > now() - interval '30 minutes'
                        and (h.status_to is null or h.status_to = sid)) then
        insert into door_history (by_name, station, action, access_order_id, door_order_id, status_from, status_to, note, src, src_id)
        values ('Office (Access)', 'access', 'office_change', new.access_order_id, lid, was.status_id, sid,
                coalesce(l->>'status', ''), 'cut_orders',
                lid || '@' || extract(epoch from clock_timestamp())::numeric(20,6))
        on conflict do nothing;
      end if;
      update door_line_seen set status_id = sid, access_order_id = new.access_order_id, seen_at = now() where door_order_id = lid;
    end if;
  end loop;
  return null;
end $$;
drop trigger if exists door_history on public.cut_orders;
create trigger door_history after insert or update of lines on public.cut_orders
  for each row execute function public.door_history_cut_orders();

-- ---------- 5. backfill what the screens already recorded --------------
insert into door_history (at, by_id, by_name, station, action, access_order_id, door_order_id, panel_id, how, src, src_id)
select s.scanned_at, s.scanned_by, door_history_name(s.scanned_by), 'cutting',
       case when s.kind = 'door' then 'cut' else 'trim_cut' end,
       s.access_order_id, s.door_order_id, s.panel_id, s.how, 'cut_scans', s.id::text
  from cut_scans s
on conflict do nothing;
insert into door_history (at, by_name, station, action, undo, access_order_id, door_order_id, panel_id, how, note, src, src_id)
select coalesce(s.written_at, s.scanned_at), null, 'cutting',
       case when s.kind = 'door' then 'cut' else 'trim_cut' end, true,
       s.access_order_id, s.door_order_id, s.panel_id, s.how, 'taken back (time not kept before 20 Dec)', 'cut_scans', s.id::text
  from cut_scans s where s.state in ('undo','undone')
on conflict do nothing;

insert into door_history (at, by_id, by_name, station, action, access_order_id, door_order_id, panel_id, how, note, src, src_id)
select m.made_at, m.by_id, coalesce(nullif(btrim(m.by_name), ''), door_history_name(m.by_id)), 'finishing', m.step,
       m.access_order_id, m.door_order_id, m.panel_id, m.how, left(m.note, 300), 'finish_marks', m.id::text
  from finish_marks m
on conflict do nothing;
insert into door_history (at, station, action, undo, access_order_id, door_order_id, panel_id, how, note, src, src_id)
select coalesce(m.undone_at, m.made_at), 'finishing', m.step, true,
       m.access_order_id, m.door_order_id, m.panel_id, m.how, 'taken back', 'finish_marks', m.id::text
  from finish_marks m where m.state = 'undone'
on conflict do nothing;

insert into door_history (at, by_id, by_name, station, action, panel_id, pallet_id, how, src, src_id)
select m.made_at, m.by_id, coalesce(nullif(btrim(m.by_name), ''), door_history_name(m.by_id)), 'packing',
       'pack_' || m.pass, m.panel_id, m.pallet_id, m.how, 'pack_marks', m.id::text
  from pack_marks m
on conflict do nothing;
insert into door_history (at, station, action, undo, panel_id, pallet_id, how, note, src, src_id)
select coalesce(m.undone_at, m.made_at), 'packing', 'pack_' || m.pass, true, m.panel_id, m.pallet_id, m.how,
       'taken back', 'pack_marks', m.id::text
  from pack_marks m where m.state = 'undone'
on conflict do nothing;

insert into door_history (at, by_id, by_name, station, action, access_order_id, door_order_id, panel_id, note, src, src_id)
select c.reported_at, c.reported_by, coalesce(nullif(btrim(c.reported_name), ''), door_history_name(c.reported_by)),
       'cutting', 'miscut', c.access_order_id, c.door_order_id, c.panel_id,
       left(c.reason || coalesce(': ' || c.note, ''), 300), 'cut_miscuts', c.id::text
  from cut_miscuts c
on conflict do nothing;
insert into door_history (at, station, action, undo, access_order_id, door_order_id, panel_id, note, src, src_id)
select coalesce(c.cancelled_at, c.reported_at), 'cutting', 'miscut', true, c.access_order_id, c.door_order_id, c.panel_id,
       'cancelled', 'cut_miscuts', c.id::text
  from cut_miscuts c where c.state = 'cancelled'
on conflict do nothing;

-- the status every line has now, so only later office changes are logged
insert into door_line_seen (door_order_id, access_order_id, status_id)
select distinct on ((l->>'id')::int) (l->>'id')::int, o.access_order_id, nullif(l->>'status_id', '')::int
  from cut_orders o, jsonb_array_elements(o.lines) l
 where nullif(l->>'id', '') is not null
on conflict (door_order_id) do nothing;

-- ---------- 6. the dashboard numbers ----------------------------------
insert into kpi_metrics (key, section, label, unit, kind, source, better, sort, split_by, note, active) values
  ('doors_cut',     'production', 'Doors cut',            'count', 'flow', 'computed', 'high', 10, 'person',
   'Door stickers marked cut on the Cutting screen, by who scanned or ticked them, Toronto day. A scan taken back does not count. Typed in on the Daily Production page before 20 Dec 2026.', true),
  ('doors_painted', 'production', 'Doors painted',        'count', 'flow', 'computed', 'high', 20, 'person',
   'Doors moved to Painted on the Finishing screen (Paint tab), by who pressed it. Typed in before 20 Dec 2026.', true),
  ('doors_qc',      'production', 'Doors passed QC',      'count', 'flow', 'computed', 'high', 22, 'person',
   'Doors passed on the QC tab of the Finishing screen, by who passed them.', true),
  ('doors_packed',  'production', 'Doors packed',         'count', 'flow', 'computed', 'high', 25, 'person',
   'Doors confirmed on the second (check) scan of the Packing screen, by who scanned them. Typed in before 20 Dec 2026.', true),
  ('remakes',       'production', 'Remakes',              'count', 'flow', 'computed', 'low',  30, 'person',
   'Cutting remakes plus painting remakes, the two lines below, against who cut or painted the door. Typed in before 20 Dec 2026.', true),
  ('remakes_cut',   'production', 'Cutting remakes',      'count', 'flow', 'computed', 'low',  32, 'person',
   'Mis Cut Reorder on the Cutting screen, counted the day it was reported, against who cut that door. A report cancelled does not count.', true),
  ('remakes_paint', 'production', 'Painting remakes',     'count', 'flow', 'computed', 'low',  34, 'person',
   'QC fail sent to Repaint on the Finishing screen, counted the day of the fail, against who painted that door. Quality Hold is not a remake.', true)
on conflict (key) do update set
  section = excluded.section, label = excluded.label, unit = excluded.unit, kind = excluded.kind,
  source = excluded.source, better = excluded.better, sort = excluded.sort, split_by = excluded.split_by,
  note = excluded.note, active = true;

-- Rebuilds those seven metrics for every Toronto day from p_from to p_to
-- (never before door_history_from()). Writes one row per person per day;
-- a day it finds nothing for gets no row, which the dashboard draws as a
-- nought once the day is over.
create or replace function public.door_history_kpi(p_from date, p_to date)
returns integer language plpgsql security definer set search_path = public as $$
declare n int := 0; d0 date := greatest(p_from, door_history_from()); d1 date := p_to;
begin
  if d1 is null or d1 < d0 then return 0; end if;
  delete from kpi_daily
   where metric in ('doors_cut','doors_painted','doors_qc','doors_packed','remakes','remakes_cut','remakes_paint')
     and on_date between d0 and d1;

  with live as (   -- every step that was not taken back
    select h.* from door_history h
     where not h.undo
       and h.action in ('cut','paint','qc_pass','pack_check','miscut','qc_repaint')
       and h.at >= (d0::timestamp at time zone 'America/Toronto')
       and h.at <  ((d1 + 1)::timestamp at time zone 'America/Toronto')
       and not exists (select 1 from door_history u
                        where u.undo and u.src = h.src and u.src_id = h.src_id and u.action = h.action)
  ),
  counted as (
    select door_history_day(l.at) as day,
           case l.action when 'cut' then 'doors_cut' when 'paint' then 'doors_painted'
                         when 'qc_pass' then 'doors_qc' when 'pack_check' then 'doors_packed'
                         when 'miscut' then 'remakes_cut' when 'qc_repaint' then 'remakes_paint' end as metric,
           case when l.action in ('miscut','qc_repaint') then
             -- the remake goes against who made the door: the last cut (mis cut)
             -- or paint (repaint) of that sticker before it was reported
             coalesce((select p.by_name from door_history p
                        where p.panel_id = l.panel_id and not p.undo
                          and p.action = case when l.action = 'miscut' then 'cut' else 'paint' end
                          and p.at <= l.at
                        order by p.at desc, p.id desc limit 1), 'Not recorded')
           else coalesce(nullif(btrim(l.by_name), ''), 'Not recorded') end as who
      from live l
  ),
  rows as (
    select metric, day, who, count(*) as v from counted group by 1, 2, 3
    union all
    select 'remakes', day, who, count(*) from counted where metric in ('remakes_cut','remakes_paint') group by 2, 3
  )
  insert into kpi_daily (metric, on_date, dim, value, source, entered_by)
  select metric, day, left(who, 80), v, 'door history', 'door history' from rows
  on conflict (metric, on_date, dim) do update set value = excluded.value, source = excluded.source,
    entered_by = excluded.entered_by, entered_at = now();
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.door_history_kpi(date, date) from public, anon, authenticated;

-- after any change to the history, rebuild the Toronto days it touched,
-- including the day of a step that was taken back later, and the day of a
-- remake whose door it was
create or replace function public.door_history_kpi_after()
returns trigger language plpgsql security definer set search_path = public as $$
declare lo date; hi date;
begin
  select min(d), max(d) into lo, hi from (
    select door_history_day(n.at) as d from new_rows n
    union all
    select door_history_day(h.at) from door_history h join new_rows n
        on n.undo and h.src = n.src and h.src_id = n.src_id and h.action = n.action and not h.undo
    union all
    select door_history_day(r.at) from door_history r join new_rows n
        on n.action in ('cut','paint') and r.panel_id = n.panel_id
       and r.action in ('miscut','qc_repaint') and r.at >= n.at
  ) x;
  if lo is not null then perform door_history_kpi(lo, hi); end if;
  return null;
end $$;
drop trigger if exists door_history_kpi on public.door_history;
create trigger door_history_kpi after insert on public.door_history
  referencing new table as new_rows for each statement execute function public.door_history_kpi_after();

-- From the switch day the Daily Production page is retired (Andrew 20 Dec):
-- anything typed for these metrics on or after it goes, so a typed figure is
-- never added on top of the automatic one. Typed days before it stay.
delete from kpi_daily
 where metric in ('doors_cut','doors_painted','doors_packed','remakes')
   and on_date >= public.door_history_from()
   and coalesce(entered_by, '') <> 'door history';

-- the history so far
select public.door_history_kpi(public.door_history_from(), (now() at time zone 'America/Toronto')::date);

notify pgrst, 'reload schema';
