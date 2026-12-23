-- =====================================================================
--  GIDC · CNC door check (Cutting screen, 22 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function and policy is created with
--  "if not exists" or "create or replace", or dropped first.
--
--  Andrew, 22 Dec 2026: on the CNC side of the Cutting screen, a full
--  screen check pops up after the first door cut each day and then every
--  15 doors (doors 1, 16, 31 and so on, counted across all orders). The
--  operator ticks: width top, middle, bottom; height left, middle, right;
--  hinge and handle location as per the drawing; hinges cut clean; hinges
--  drilled; handle hole cut; barrel recess cut and drilled; door engraved
--  (or Not Engraved). Problem Found turns the screen red, asks where the
--  problem is, and says HOLD FOR ASSISTANCE, Contact Andrew Grinyer. The
--  red hold stays (also after a reload) until an admin clears it, from any
--  device. Andrew is emailed (edge function cut-check-alert).
--
--  WHAT IS HERE
--    cut_check_doors      every CNC door counted today, once per door.
--    cut_door_checks      one row per check: the door, what was ticked,
--                         where the problem was, who and when.
--    can_clear_cut_check() who may clear a red hold (admins, allowlist).
--    cut_check_count()    the screen counts a door cut on the CNC side; at
--                         door 1, 16, 31 ... it opens a check.
--    cut_check_pass()     every box ticked.
--    cut_check_problem()  Problem Found: the red hold starts.
--    cut_check_where()    where the problem is (one or more places).
--    cut_check_clear()    an admin clears the red hold.
--    cut_check_emailed()  the edge function stamps what it emailed.
--
--  Nothing here writes Access.
--  Needs sql/cutting.sql first (can_use_cutting, cut_orders, cut_state)
--  and is_admin() (sql/two-sided-access.sql).
-- =====================================================================

create table if not exists public.cut_check_doors (
  day             date not null,
  panel_id        integer not null,
  access_order_id integer,
  counted_at      timestamptz not null default now(),
  primary key (day, panel_id)
);
alter table public.cut_check_doors enable row level security;
drop policy if exists cut_check_doors_read on public.cut_check_doors;
create policy cut_check_doors_read on public.cut_check_doors for select to authenticated using (public.can_use_cutting());
revoke insert, update, delete on public.cut_check_doors from anon, authenticated;
grant select on public.cut_check_doors to authenticated;

create table if not exists public.cut_door_checks (
  id               bigserial primary key,
  day              date not null,
  seq              integer not null,                       -- the CNC door number today: 1, 16, 31 ...
  access_order_id  integer not null,
  door_order_id    integer not null,
  panel_id         integer not null,
  order_no         text,
  client           text,
  opening          text,
  position         text,
  door             jsonb not null default '{}'::jsonb,     -- the Access line as the screen had it
  opened_at        timestamptz not null default now(),
  state            text not null default 'open',           -- open, passed, problem, cleared
  ticks            jsonb not null default '{}'::jsonb,
  problems         jsonb not null default '[]'::jsonb,     -- where the problem is, in words
  checked_by       uuid,
  checked_name     text,
  checked_at       timestamptz,
  problem_at       timestamptz,
  emailed_at       timestamptz,
  emailed_problems jsonb,
  email_note       text,
  cleared_by       uuid,
  cleared_name     text,
  cleared_at       timestamptz
);
alter table public.cut_door_checks drop constraint if exists cut_door_checks_state_ok;
alter table public.cut_door_checks add constraint cut_door_checks_state_ok check (state in ('open','passed','problem','cleared'));
create unique index if not exists cut_door_checks_day_seq on public.cut_door_checks (day, seq);
create index if not exists cut_door_checks_waiting on public.cut_door_checks (state) where state in ('open','problem');

alter table public.cut_door_checks enable row level security;
drop policy if exists cut_door_checks_read on public.cut_door_checks;
create policy cut_door_checks_read on public.cut_door_checks for select to authenticated using (public.can_use_cutting());
revoke insert, update, delete on public.cut_door_checks from anon, authenticated;
grant select on public.cut_door_checks to authenticated;

-- the shop's day, so the count starts over each morning in Toronto
create or replace function public.cut_check_today()
returns date language sql stable as $$ select (now() at time zone 'America/Toronto')::date $$;

-- who may clear a red hold: an allowlist, admins only for now (Andrew to say if more)
create or replace function public.can_clear_cut_check()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_admin(), false)
$$;
revoke all on function public.can_clear_cut_check() from public, anon;
grant execute on function public.can_clear_cut_check() to authenticated;

create or replace function public.cut_check_bump()
returns void language sql security definer set search_path = public as $$
  update cut_state set revision = revision + 1, changed_at = now() where id = 1;
$$;
revoke all on function public.cut_check_bump() from public, anon, authenticated;

create or replace function public.cut_check_who()
returns text language sql stable security definer set search_path = public as $$
  select coalesce(nullif(btrim(pr.name), ''), pr.email) from profiles pr where pr.id = auth.uid()
$$;
revoke all on function public.cut_check_who() from public, anon, authenticated;

-- a door was cut on the CNC side (the screen calls this after a door scan or
-- tick on an order open on the RIGHT side). Each door counts once a day.
create or replace function public.cut_check_count(p_panel integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  o record; l jsonb; p jsonb; f_order record; f_line jsonb; f_panel jsonb;
  d date := public.cut_check_today(); n integer; new_id bigint;
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  for o in select * from cut_orders loop
    for l in select x from jsonb_array_elements(o.lines) x loop
      for p in select y from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) y loop
        if (p->>'id')::int = p_panel then f_order := o; f_line := l; f_panel := p; end if;
      end loop;
    end loop;
  end loop;
  if f_panel is null then return jsonb_build_object('ok', false, 'message', 'That door is not on the cut schedule'); end if;

  insert into cut_check_doors (day, panel_id, access_order_id) values (d, p_panel, f_order.access_order_id)
  on conflict do nothing;
  if not found then return jsonb_build_object('ok', true, 'counted', false); end if;
  select count(*) into n from cut_check_doors where day = d;
  if (n - 1) % 15 <> 0 then return jsonb_build_object('ok', true, 'counted', true, 'seq', n); end if;

  insert into cut_door_checks (day, seq, access_order_id, door_order_id, panel_id, order_no, client, opening, position, door)
  values (d, n, f_order.access_order_id, (f_line->>'id')::int, p_panel, f_order.order_no, f_order.client,
          f_line->>'opening', f_panel->>'position', f_line - 'panels' || jsonb_build_object('panel', f_panel))
  on conflict (day, seq) do nothing
  returning id into new_id;
  perform cut_check_bump();
  return jsonb_build_object('ok', true, 'counted', true, 'seq', n, 'check', new_id);
end $$;
revoke all on function public.cut_check_count(integer) from public, anon;
grant execute on function public.cut_check_count(integer) to authenticated;

create or replace function public.cut_check_pass(p_id bigint, p_ticks jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  update cut_door_checks set state = 'passed', ticks = coalesce(p_ticks, '{}'::jsonb),
         checked_by = auth.uid(), checked_name = cut_check_who(), checked_at = now()
   where id = p_id and state = 'open';
  if not found then return jsonb_build_object('ok', false, 'message', 'That check is not open'); end if;
  perform cut_check_bump();
  return jsonb_build_object('ok', true, 'message', 'Door check passed');
end $$;
revoke all on function public.cut_check_pass(bigint, jsonb) from public, anon;
grant execute on function public.cut_check_pass(bigint, jsonb) to authenticated;

-- Problem Found: the red hold starts at once, before anybody says where
create or replace function public.cut_check_problem(p_id bigint, p_ticks jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  update cut_door_checks set state = 'problem', problem_at = now(), ticks = coalesce(p_ticks, ticks),
         checked_by = auth.uid(), checked_name = cut_check_who(), checked_at = now()
   where id = p_id and state = 'open';
  if not found then return jsonb_build_object('ok', false, 'message', 'That check is not open'); end if;
  perform cut_check_bump();
  return jsonb_build_object('ok', true, 'message', 'Hold for assistance');
end $$;
revoke all on function public.cut_check_problem(bigint, jsonb) from public, anon;
grant execute on function public.cut_check_problem(bigint, jsonb) to authenticated;

create or replace function public.cut_check_where(p_id bigint, p_problems jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  if jsonb_typeof(p_problems) <> 'array' or jsonb_array_length(p_problems) = 0 then
    return jsonb_build_object('ok', false, 'message', 'Pick where the problem is');
  end if;
  update cut_door_checks set problems = p_problems where id = p_id and state = 'problem';
  if not found then return jsonb_build_object('ok', false, 'message', 'That check is not on hold'); end if;
  perform cut_check_bump();
  return jsonb_build_object('ok', true, 'message', 'Sent');
end $$;
revoke all on function public.cut_check_where(bigint, jsonb) from public, anon;
grant execute on function public.cut_check_where(bigint, jsonb) to authenticated;

create or replace function public.cut_check_clear(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_clear_cut_check() then return jsonb_build_object('ok', false, 'message', 'Only an admin can clear the hold'); end if;
  update cut_door_checks set state = 'cleared', cleared_by = auth.uid(), cleared_name = cut_check_who(), cleared_at = now()
   where id = p_id and state = 'problem';
  if not found then return jsonb_build_object('ok', false, 'message', 'Nothing on hold to clear'); end if;
  perform cut_check_bump();
  return jsonb_build_object('ok', true, 'message', 'Hold cleared, the CNC can carry on');
end $$;
revoke all on function public.cut_check_clear(bigint) from public, anon;
grant execute on function public.cut_check_clear(bigint) to authenticated;

-- the edge function, as the caller, stamps what it emailed (so the same news is never sent twice)
create or replace function public.cut_check_emailed(p_id bigint, p_problems jsonb, p_note text default null)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  update cut_door_checks set emailed_at = now(), emailed_problems = coalesce(p_problems, '[]'::jsonb), email_note = p_note
   where id = p_id;
  return found;
end $$;
revoke all on function public.cut_check_emailed(bigint, jsonb, text) from public, anon;
grant execute on function public.cut_check_emailed(bigint, jsonb, text) to authenticated;
