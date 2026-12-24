-- =====================================================================
--  GIDC  ·  Schedule Viewer edit mode: move a production step to another
--  day   (Tools 3.139, Schedule Viewer 1.6, Andrew 24 Dec 2026)
--
--  SAFE TO RUN TWICE. Every function is create or replace, the one column
--  is added only if missing, nothing is dropped and no row is changed.
--
--  Andrew, 24 Dec 2026: "On the scheduling app I want to have a button at
--  the top that allows an admin to enter edit mode. This will allow users
--  to drag and drop project tasks from one day to another. Cut prime paint
--  package must always happen in that order."
--
--  HOW A MOVE GETS INTO ACCESS
--    No new writer. A move is queued in sup_moves, the queue the Supplier
--    Door Orders tool already uses for approved date moves, and the server
--    program that already writes those (gidc-supplier-sync.ps1, job
--    "supplier sync", live since 22 Dec) writes it the way Andrew asked on
--    16 Dec: downloaded to a file on SVR-GDDC first, Access opened by its
--    local path, one transaction, read back twice, hourly backup, logged
--    with the old value. It writes the same ProductsSelectedDetails dates
--    the board reads (30 Schedule Cut, 31 Scheduled Prime, 32 Scheduled
--    Paint, 33 Packaging) and nothing else. The production board sync then
--    reads the new date within about 20 seconds, so the TV board, the
--    Schedule Viewer and Cutting all follow.
--
--  RULES
--    Admins only (can_edit_schedule, an allowlist).
--    Cut, Prime, Paint, Package stay in that order. Two steps on the same
--      day are allowed (the board already circles some of those in red).
--    Every later step of the order comes along, keeping its spacing in shop
--      working days (Monday to Thursday, plus a Friday or weekend day with
--      work on it); earlier steps never move (Andrew 24 Dec).
--    Finished work cannot be moved: a step whose doors are all done.
--    A booked install is fixed and never written. A move that leaves any
--      step on or after the install day gets a big red warning first
--      (Andrew 24 Dec); the admin can still go on in a second step.
--    The move is checked against what the board holds for the order, with
--      every move still waiting for the server laid over it.
--    The step must still be on the day the screen showed (nobody moved it
--      in the meantime), and the new day within 30 days back to 400 ahead
--      (the writer refuses anything else).
--
--  Needs sql/production-board.sql and sql/supplier-orders.sql first.
-- =====================================================================

do $$ begin
  if to_regclass('public.sup_moves') is null then
    raise exception 'Run sql/supplier-orders.sql first: schedule moves go through its sup_moves queue';
  end if;
  if to_regclass('public.production_board_lines') is null then
    raise exception 'Run sql/production-board.sql first';
  end if;
end $$;

-- which screen asked for a move: null = Supplier Door Orders, 'schedule' = Schedule Viewer
alter table public.sup_moves add column if not exists source text;

-- ---------- who may move the schedule: admins, an allowlist ---------------
create or replace function public.can_edit_schedule()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid()
                    and coalesce(p.active, true)
                    and p.role in ('admin'));
$$;
comment on function public.can_edit_schedule is
  'Who may drag production steps to another day on the Schedule Viewer: admins. An allowlist.';
revoke all on function public.can_edit_schedule() from public, anon;
grant execute on function public.can_edit_schedule() to authenticated;

-- ---------- the order's step days as they will be ---------------------------
-- What the board holds for the order, with every move the server has not
-- written yet laid over it, and every move it wrote that the board has not
-- read back from Access yet. Returns {"cut":"2027-01-04",...}; a step with
-- two different days on the board comes back as "two".
create or replace function public.sched_order_days(p_order integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb := '{}'::jsonb; r record; m record; ono text; pulled timestamptz;
begin
  for r in select step, min(day) as lo, max(day) as hi from production_board_lines
            where access_order_id = p_order group by step loop
    out := out || jsonb_build_object(r.step, case when r.lo = r.hi then r.lo::text else 'two' end);
  end loop;
  select max(order_no), max(pulled_at) into ono, pulled from production_board_lines where access_order_id = p_order;
  if ono is null then return out; end if;
  for m in select dates from sup_moves
            where kind = 'doors' and order_no = ono
              and (status = 'queued' or (status = 'written' and done_at > coalesce(pulled, '-infinity'::timestamptz)))
            order by id loop
    if m.dates ? 'cut'   then out := out || jsonb_build_object('cut',     m.dates->>'cut');   end if;
    if m.dates ? 'prime' then out := out || jsonb_build_object('prime',   m.dates->>'prime'); end if;
    if m.dates ? 'paint' then out := out || jsonb_build_object('paint',   m.dates->>'paint'); end if;
    if m.dates ? 'pack'  then out := out || jsonb_build_object('package', m.dates->>'pack');  end if;
  end loop;
  return out;
end $$;
revoke all on function public.sched_order_days(integer) from public, anon, authenticated;

-- ---------- shop working days -----------------------------------------------
-- Monday to Thursday; a Friday, Saturday or Sunday only when the board has
-- work booked on it (Andrew 14 Dec: often closed Fridays), or when it is the
-- day the admin dropped on.
create or replace function public.sched_workday(p_day date, p_drop date)
returns boolean language sql stable security definer set search_path = public as $$
  select p_day = p_drop or extract(isodow from p_day) between 1 and 4
      or exists (select 1 from production_board_lines where day = p_day);
$$;
revoke all on function public.sched_workday(date, date) from public, anon, authenticated;

-- p_day moved p_n working days (back when p_n is below zero)
create or replace function public.sched_shift(p_day date, p_n integer, p_drop date)
returns date language plpgsql stable security definer set search_path = public as $$
declare d date := p_day; k int := 0; dir int := sign(p_n)::int;
begin
  while k < abs(p_n) loop
    d := d + dir;
    if public.sched_workday(d, p_drop) then k := k + 1; end if;
  end loop;
  return d;
end $$;
revoke all on function public.sched_shift(date, integer, date) from public, anon, authenticated;

-- ---------- move one step of one order to another day ---------------------
-- Andrew 24 Dec: "If you drag a paint, the cut prime will stay. You should
-- not be able to drag move completed work." and "A drag will drag along any
-- work that comes after that step." So the dragged step goes to the day it
-- was dropped on, every later step of the order moves the same number of
-- shop working days (keeps its spacing), earlier steps never move, and a step
-- whose doors are all done for the order (doors_done = doors) cannot move.
-- Dropping a step before an earlier one is refused with the reason. A move
-- that leaves a step on or after the booked install comes back as INSTALL: and is only
-- saved when the admin says so (p_late_ok).
drop function if exists public.sched_move(integer, text, date, date);
create or replace function public.sched_move(p_order integer, p_step text, p_from date, p_to date, p_late_ok boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  days jsonb; ono text; mid bigint; dates jsonb := '{}'::jsonb; moving text[] := '{}';
  steps text[] := array['cut','prime','paint','package'];
  names text[] := array['Cut','Prime','Paint','Package'];
  i int; me int; n int := 0; s text; d numeric; x numeric; dd date; nd date; inst date; truck text; who text; latest date;
begin
  if not public.can_edit_schedule() then raise exception 'Only an admin can move the schedule'; end if;
  if p_step is null or not (p_step = any(steps)) then raise exception 'Unknown step %', coalesce(p_step, '(none)'); end if;
  if p_from is null or p_to is null then raise exception 'A move needs the day it is on and the day it goes to'; end if;
  if p_to < current_date - 30 or p_to > current_date + 400 then
    raise exception 'That day is too far away to move to';
  end if;
  select max(order_no), max(install_date), max(client) into ono, inst, who from production_board_lines where access_order_id = p_order;
  if ono is null then raise exception 'That order is not on the schedule any more. The screen will refresh.'; end if;

  days := public.sched_order_days(p_order);
  me := array_position(steps, p_step);
  for i in me..4 loop
    if days->>steps[i] = 'two' then
      raise exception 'Order % has two different % dates in Access. Fix it in Access first.', ono, names[i];
    end if;
  end loop;
  if (days->>p_step) is distinct from p_from::text then
    raise exception 'That step was moved since the screen loaded. The screen will refresh.';
  end if;
  if p_to = p_from then return jsonb_build_object('ok', true, 'move', null, 'same', true); end if;

  -- earlier steps never move: the drop may not be before any of them
  for i in 1..(me - 1) loop
    if days->>steps[i] is not null and days->>steps[i] <> 'two' and p_to < (days->>steps[i])::date then
      raise exception '% cannot be before %. % is on %.', names[me], names[i], names[i], to_char((days->>steps[i])::date, 'Dy Mon FMDD');
    end if;
  end loop;

  -- how many working days the drag moved
  dd := p_from;
  while dd <> p_to loop
    dd := dd + case when p_to > p_from then 1 else -1 end;
    if public.sched_workday(dd, p_to) then n := n + case when p_to > p_from then 1 else -1 end; end if;
  end loop;

  -- the dragged step and every later one, keeping their spacing
  for i in me..4 loop
    s := steps[i];
    if days->>s is null then continue; end if;
    nd := case when i = me then p_to else public.sched_shift((days->>s)::date, n, p_to) end;
    if nd = (days->>s)::date then continue; end if;
    select sum(l.doors), sum(l.doors_done) into d, x from production_board_lines l where l.access_order_id = p_order and l.step = s;
    if coalesce(d, 0) > 0 and coalesce(x, 0) >= d then
      raise exception '% is finished for order %. Finished work cannot be moved.', names[i], ono;
    end if;
    moving := moving || s;
    dates := dates || jsonb_build_object(case when s = 'package' then 'pack' else s end, nd::text);
  end loop;
  if moving = '{}' then return jsonb_build_object('ok', true, 'move', null, 'same', true); end if;

  -- A booked install is fixed (Andrew 24 Dec: "Install dates can't be moved
  -- they're set in stone"); nothing here ever writes it. If the move leaves
  -- any step ON or after the install day the doors cannot be ready, so the
  -- page gets INSTALL: with the details and shows its big red warning; the
  -- move is only saved when the admin goes through it (p_late_ok).
  -- The install is the order's next install on a truck (production_board_installs,
  -- revisits left out), else Orders.InstallBookedDate on the board lines, which
  -- covers an install booked outside the weeks the server sends. Dealer
  -- orders have no truck install and no booked install date.
  select a.starts_at::date, a.truck into dd, truck from production_board_installs a
   where a.access_order_id = p_order and coalesce(a.kind, '') <> 'Revisit' and a.starts_at::date >= current_date
   order by a.starts_at limit 1;
  if dd is not null and (inst is null or inst < current_date or dd < inst) then inst := dd; end if;
  if inst is not null and inst < current_date then inst := null; end if;
  latest := null;
  foreach s in array steps loop
    nd := coalesce(nullif(dates->>(case when s = 'package' then 'pack' else s end), '')::date, case when days->>s is null or days->>s = 'two' then null else (days->>s)::date end);
    if nd is not null and (latest is null or nd > latest) then latest := nd; end if;
  end loop;
  if inst is not null and latest is not null and latest >= inst and not coalesce(p_late_ok, false) then
    raise exception 'INSTALL:%', jsonb_build_object('order_no', ono, 'client', who, 'install', inst, 'truck', truck,
                                                   'package', coalesce(dates->>'pack', days->>'package'), 'latest', latest)::text;
  end if;

  insert into sup_moves (date_id, order_no, dates, requested_by, requested_name, kind, source)
  values (null, ono, dates, auth.uid(), public.sup_who(), 'doors', 'schedule')
  returning id into mid;
  return jsonb_build_object('ok', true, 'move', mid, 'steps', to_jsonb(moving), 'dates', dates);
end $$;
revoke all on function public.sched_move(integer, text, date, date, boolean) from public, anon;
grant execute on function public.sched_move(integer, text, date, date, boolean) to authenticated;

-- ---------- what the Schedule Viewer lays over the board while editing ------
-- Every door date move waiting for the server, written in the last 15
-- minutes, failed or cancelled in the last 15 minutes. The page lays the
-- waiting and freshly written ones over the board until Access shows them.
create or replace function public.sched_moves_recent()
returns jsonb language sql stable security definer set search_path = public as $$
  select case when not public.can_edit_schedule() then '[]'::jsonb else
    coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'order_no', m.order_no, 'dates', m.dates,
                                                  'status', m.status, 'error', m.error, 'source', m.source,
                                                  'by', m.requested_name, 'at', m.requested_at, 'done_at', m.done_at) order by m.id)
                from sup_moves m
               where m.kind = 'doors'
                 and (m.status = 'queued' or m.done_at > now() - interval '15 minutes')), '[]'::jsonb) end;
$$;
revoke all on function public.sched_moves_recent() from public, anon;
grant execute on function public.sched_moves_recent() to authenticated;

-- ---------- take back a move the server has not written yet ----------------
-- Only Schedule Viewer moves; Supplier Door Orders keeps its own Cancel.
create or replace function public.sched_move_cancel(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_edit_schedule() then raise exception 'Only an admin can move the schedule'; end if;
  update sup_moves set status = 'cancelled', done_at = now(), error = 'Undone on the Schedule Viewer by ' || coalesce(public.sup_who(), 'an admin')
   where id = p_id and status = 'queued' and source = 'schedule';
  if not found then raise exception 'That move is already in Access. Drag it back instead.'; end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.sched_move_cancel(bigint) from public, anon;
grant execute on function public.sched_move_cancel(bigint) to authenticated;

notify pgrst, 'reload schema';

select 'schedule edit ready' as result,
       (select count(*) from public.sup_moves where source = 'schedule') as schedule_moves_so_far;
