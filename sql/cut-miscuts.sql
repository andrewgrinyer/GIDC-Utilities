-- =====================================================================
--  GIDC · Mis-cut, reorder required (Cutting screen, 18 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function and policy is created with
--  "if not exists" or "create or replace", or dropped first.
--
--  Andrew, 18 Dec 2026: a button on the Cutting screen for a door that was
--  cut wrong. It emails Ashley and Andrew to order a replacement door, the
--  door is split off the order (Access and the dealer portal) and someone
--  is alerted to reschedule making it, and the install side has to know a
--  GIDC order is short a door.
--
--  WHAT IS HERE
--    cut_miscuts         one row per mis-cut door: what the door is (a copy
--                        of the Access line as the screen had it), why, who,
--                        the next booked install of the order, and where the
--                        reorder is at.
--    cut_miscut()        the screen reports a mis-cut door.
--    cut_miscut_cancel() taken back (pressed by mistake).
--    cut_miscut_done()   the new door is made: the install tag goes away.
--    The Production Board and Schedule Viewer read the open rows and put a
--    red SHORT 1 DOOR: REMAKE tag on the order's install (Andrew's pick).
--    cut_miscut_emailed() the cut-miscut-alert edge function stamps a row
--                        once the email went (never sent twice).
--
--  Nothing here writes Access. Splitting the door off into its own Access
--  job (and the dealer portal) is done later by the server program, once
--  Andrew has tested Access writes (split_state stays 'waiting' till then).
--  Needs sql/cutting.sql first (can_use_cutting, cut_orders, cut_state).
-- =====================================================================

create table if not exists public.cut_miscuts (
  id              bigserial primary key,
  access_order_id integer not null,
  door_order_id   integer not null,
  panel_id        integer not null,
  order_no        text,
  client          text,
  opening         text,
  position        text,
  door            jsonb not null default '{}'::jsonb,  -- the Access line as the screen had it
  reason          text not null,
  note            text,
  reported_by     uuid default auth.uid(),
  reported_name   text,
  reported_at     timestamptz not null default now(),
  install_at      timestamp,                           -- next booked install (production board)
  install_truck   text,
  state           text not null default 'open',        -- open, done (remade), cancelled
  split_state     text not null default 'waiting',     -- waiting, done (server, later)
  emailed_at      timestamptz,
  email_note      text,
  cancelled_at    timestamptz
);
alter table public.cut_miscuts drop constraint if exists cut_miscuts_state_ok;
alter table public.cut_miscuts add constraint cut_miscuts_state_ok check (state in ('open','done','cancelled'));
alter table public.cut_miscuts add column if not exists done_at timestamptz;
create index if not exists cut_miscuts_order on public.cut_miscuts (access_order_id);

alter table public.cut_miscuts enable row level security;
drop policy if exists cut_miscuts_read on public.cut_miscuts;
create policy cut_miscuts_read on public.cut_miscuts for select to authenticated using (public.can_use_cutting());
-- the board and viewer see open ones (only who may see the board; needs sql/production-board.sql)
drop policy if exists cut_miscuts_board_read on public.cut_miscuts;
create policy cut_miscuts_board_read on public.cut_miscuts for select to authenticated
  using (state = 'open' and public.can_see_production_board());

-- both screens redraw when a mis-cut comes or goes
create or replace function public.cut_miscut_bump()
returns void language sql security definer set search_path = public as $$
  update cut_state set revision = revision + 1, changed_at = now() where id = 1;
  update production_board_state set revision = revision + 1, changed_at = now() where id = 1;
$$;
revoke all on function public.cut_miscut_bump() from public, anon, authenticated;
revoke insert, update, delete on public.cut_miscuts from anon, authenticated;
grant select on public.cut_miscuts to authenticated;

-- the screen reports a mis-cut door (by its Access DoorOrderPanelID)
create or replace function public.cut_miscut(p_panel integer, p_reason text, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  o record; l jsonb; p jsonb; f_order record; f_line jsonb; f_panel jsonb; inst record; nm text; new_id bigint;
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  if coalesce(btrim(p_reason), '') = '' then return jsonb_build_object('ok', false, 'message', 'Pick a reason'); end if;
  for o in select * from cut_orders loop
    for l in select x from jsonb_array_elements(o.lines) x loop
      for p in select y from jsonb_array_elements(l->'panels') y loop
        if (p->>'id')::int = p_panel then f_order := o; f_line := l; f_panel := p; end if;
      end loop;
    end loop;
  end loop;
  if f_panel is null then return jsonb_build_object('ok', false, 'message', 'That door is not on the cut schedule'); end if;
  if exists (select 1 from cut_miscuts where panel_id = p_panel and state = 'open') then
    return jsonb_build_object('ok', false, 'message', 'That door is already reported as a mis-cut');
  end if;
  select coalesce(nullif(btrim(pr.name), ''), pr.email) into nm from profiles pr where pr.id = auth.uid();
  select i.starts_at, i.truck into inst from production_board_installs i
   where i.access_order_id = f_order.access_order_id and coalesce(i.kind, 'Install') <> 'Revisit'
     and i.starts_at >= date_trunc('day', now() at time zone 'America/Toronto')
   order by i.starts_at limit 1;
  insert into cut_miscuts (access_order_id, door_order_id, panel_id, order_no, client, opening, position, door,
                           reason, note, reported_name, install_at, install_truck)
  values (f_order.access_order_id, (f_line->>'id')::int, p_panel, f_order.order_no, f_order.client,
          f_line->>'opening', f_panel->>'position', f_line - 'panels' || jsonb_build_object('panel', f_panel),
          left(btrim(p_reason), 80), nullif(left(btrim(coalesce(p_note, '')), 500), ''), nm, inst.starts_at, inst.truck)
  returning id into new_id;
  perform cut_miscut_bump();
  return jsonb_build_object('ok', true, 'id', new_id,
    'message', 'Door ' || coalesce(f_line->>'opening', '') || ' ' || coalesce(f_panel->>'position', '') || ' reported as a mis-cut');
end $$;
revoke all on function public.cut_miscut(integer, text, text) from public, anon;
grant execute on function public.cut_miscut(integer, text, text) to authenticated;

create or replace function public.cut_miscut_cancel(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  update cut_miscuts set state = 'cancelled', cancelled_at = now() where id = p_id and state = 'open';
  if not found then return jsonb_build_object('ok', false, 'message', 'Nothing to take back'); end if;
  perform cut_miscut_bump();
  return jsonb_build_object('ok', true, 'message', 'Mis-cut taken back');
end $$;
revoke all on function public.cut_miscut_cancel(bigint) from public, anon;
grant execute on function public.cut_miscut_cancel(bigint) to authenticated;

create or replace function public.cut_miscut_done(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  update cut_miscuts set state = 'done', done_at = now() where id = p_id and state = 'open';
  if not found then return jsonb_build_object('ok', false, 'message', 'Nothing open to mark remade'); end if;
  perform cut_miscut_bump();
  return jsonb_build_object('ok', true, 'message', 'Marked remade');
end $$;
revoke all on function public.cut_miscut_done(bigint) from public, anon;
grant execute on function public.cut_miscut_done(bigint) to authenticated;

-- the edge function, as the caller, stamps the email once it went
create or replace function public.cut_miscut_emailed(p_id bigint, p_note text default null)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  update cut_miscuts set emailed_at = now(), email_note = p_note where id = p_id and emailed_at is null;
  return found;
end $$;
revoke all on function public.cut_miscut_emailed(bigint, text) from public, anon;
grant execute on function public.cut_miscut_emailed(bigint, text) to authenticated;
