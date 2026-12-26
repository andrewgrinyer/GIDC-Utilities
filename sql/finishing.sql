-- =====================================================================
--  GIDC · Finishing screen: Sanding, Prime & Paint, QC (Tools 3.27, 18 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function and policy is created with
--  "if not exists" or "create or replace", or dropped first.
--
--  Andrew, 18 Dec 2026: an iPad screen for the shop, made to work with a
--  barcode scanner. Doors are sanded twice (Andrew 18 Dec): initial sand,
--  prime, final sand, paint, QC. Four tabs:
--    Initial Sand   each door is scanned (its sticker) or tapped as sanded.
--    Prime & Paint  one button per order moves every initial sanded door to
--                   Primed, and every final sanded door to Painted.
--    Final Sand     each primed door is scanned or tapped as final sanded.
--    QC             each door is scanned (passes) or tapped Pass or Fail;
--                   a failed door goes to Repaint (back to Final Sand) or
--                   Quality Hold.
--  Only doors marked cut (a Cutting scan, or Access at Cut or later) can be
--  sanded (Andrew 18 Dec: only orders marked as cut).
--
--  It reads the orders the Cutting screen already holds (cut_orders, sent up
--  by the cutting server program, sql/cutting.sql) and its cut scans. A door
--  sticker is the Access DoorOrderPanelID, the same sticker Cutting scans.
--
--  ACCESS IS NOT WRITTEN YET. Andrew, 18 Dec: "this again needs to move the
--  status forward in access but let's not do that write to access yet. We'll
--  do this tomorrow when I can safely test it out first". Every mark is kept
--  here with state 'new'; the server program that will write them into
--  Access (the 16 Dec way: download in one move, then write locally) is the
--  next step and reads finish_marks where state = 'new'.
--
--  WHAT IS HERE
--    can_use_finishing()  who may: admin, user, manufacturing (an allowlist,
--                         the same people as the Cutting screen).
--    can_see_finishing()  who may read it: those plus the sanding role.
--    can_finish_step()    sanding marks sand and final_sand only (20 Dec).
--    finish_marks         every mark: step sand, prime, final_sand, paint, qc_pass,
--                         qc_repaint, qc_hold, one row per door (panel).
--                         An order move shares one batch id, so Undo takes
--                         back the whole move.
--    finish_state         one row: revision, so the screens reload on change.
--    finish_stage()       where a door is: 0 not cut, 1 cut, 2 initial sanded,
--                         3 primed (or sent back to repaint), 4 final sanded,
--                         5 painted, 6 QC passed, 7 on Quality Hold.
--    finish_mark()        a scan or a tap on one door.
--    finish_order()       Prime & Paint: move a whole order.
--    finish_undo()        take back a mark (and the rest of its batch).
--    finish_door_packing() which open pallets a door is on (Passed tab).
--    finish_send_back()   the Passed tab (Tools 3.96, Andrew 22 Dec): a door
--                         that passed QC goes back to QC (step qc_back, Access
--                         Painted), to Repaint or to Quality Hold, with why.
--                         The pass stays in the history; a new mark is added.
--                         If the door is on an open pallet it comes off it,
--                         and that pallet is no longer packed.
-- =====================================================================

-- ---------- 1. who may ------------------------------------------------
do $$
declare act text := '';
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'profiles'
                and column_name = 'active')
  then act := 'and coalesce(p.active, true)';
  end if;
  if exists (select 1 from pg_proc f join pg_namespace n on n.oid = f.pronamespace
              where n.nspname = 'public' and f.proname = 'email_ok')
  then act := act || ' and public.email_ok()';
  end if;

  execute format($f$
    create or replace function public.can_use_finishing()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and p.role in ('admin','user','manufacturing','painting'));
    $b$ $f$, act);

  -- Andrew, 20 Dec 2026: a Sanding team role that has only the Initial Sand
  -- and Final Sand tabs (and the sanding supplies). Two helpers, both lists
  -- of who may, so the sanding login never reaches Prime, Paint or QC:
  --   can_see_finishing()     reads the screen: the finishing people + sanding.
  --   can_finish_step(step)   marks a step: the finishing people for every
  --                           step, sanding for sand and final_sand only.
  execute format($f$
    create or replace function public.can_see_finishing()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and p.role in ('admin','user','manufacturing','sanding','painting'));
    $b$ $f$, act);
  execute format($f$
    create or replace function public.can_finish_step(p_step text)
    returns boolean language sql stable security definer set search_path = public as $b$
      select public.can_use_finishing()
          or (p_step in ('sand','final_sand')
              and exists (select 1 from public.profiles p
                           where p.id = auth.uid() %s and p.role = 'sanding'));
    $b$ $f$, act);
  -- Andrew 26 Dec 2026: only ADMINS take a door off Quality Hold (size
  -- check or QC), on the admin QC Hold tab.
  execute format($f$
    create or replace function public.can_clear_finish_hold()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s and p.role = 'admin');
    $b$ $f$, act);
end $$;
comment on function public.can_clear_finish_hold is
  'Who may take a door off Quality Hold (Andrew 26 Dec 2026): admin only. An allowlist.';
revoke all on function public.can_clear_finish_hold() from public, anon;
grant execute on function public.can_clear_finish_hold() to authenticated;
comment on function public.can_see_finishing is
  'Who may read the Finishing screen: admin, user, manufacturing, and sanding (Andrew 20 Dec: '
  'the Initial Sand and Final Sand tabs only). An allowlist.';
comment on function public.can_finish_step is
  'Who may mark a finishing step: can_use_finishing() for every step; the sanding role for '
  'sand and final_sand only (Andrew 20 Dec). An allowlist.';
revoke all on function public.can_see_finishing() from public, anon;
grant execute on function public.can_see_finishing() to authenticated;
revoke all on function public.can_finish_step(text) from public, anon;
grant execute on function public.can_finish_step(text) to authenticated;
comment on function public.can_use_finishing is
  'Who may use the Finishing screen (sanding, prime and paint, QC): admin, user (office) '
  'and manufacturing. An allowlist, so dealers, installers and any role added later are shut out.';
revoke all on function public.can_use_finishing() from public, anon;
grant execute on function public.can_use_finishing() to authenticated;

-- ---------- 2. tables -------------------------------------------------
create table if not exists public.finish_marks (
  id              bigserial primary key,
  step            text not null,
  how             text not null default 'scan',   -- scan, hand (a tap) or order (a Prime & Paint button)
  batch           uuid,                           -- one order move
  access_order_id integer not null,
  door_order_id   integer not null,
  panel_id        integer not null,
  code            text,
  note            text,                           -- what is wrong, on a QC fail
  by_id           uuid default auth.uid(),
  by_name         text,
  made_at         timestamptz not null default now(),
  state           text not null default 'new',    -- new (waiting for Access), undone, written, nothing, error
  undone_at       timestamptz,
  written_at      timestamptz
);
alter table public.finish_marks drop constraint if exists finish_marks_step_ok;
alter table public.finish_marks add constraint finish_marks_step_ok
  check (step in ('sand','prime','final_sand','paint','qc_pass','qc_repaint','qc_hold','qc_back','size_hold'));
alter table public.finish_marks drop constraint if exists finish_marks_how_ok;
alter table public.finish_marks add constraint finish_marks_how_ok check (how in ('scan','hand','order'));
alter table public.finish_marks drop constraint if exists finish_marks_state_ok;
alter table public.finish_marks add constraint finish_marks_state_ok
  check (state in ('new','undone','written','nothing','error'));
create index if not exists finish_marks_panel on public.finish_marks (panel_id);
create index if not exists finish_marks_order on public.finish_marks (access_order_id);
create index if not exists finish_marks_batch on public.finish_marks (batch) where batch is not null;

create table if not exists public.finish_state (
  id          integer primary key default 1,
  revision    bigint not null default 0,
  changed_at  timestamptz
);
alter table public.finish_state drop constraint if exists finish_state_one;
alter table public.finish_state add constraint finish_state_one check (id = 1);
insert into public.finish_state (id) values (1) on conflict (id) do nothing;

alter table public.finish_marks enable row level security;
alter table public.finish_state enable row level security;
drop policy if exists finish_marks_read on public.finish_marks;
drop policy if exists finish_state_read on public.finish_state;
create policy finish_marks_read on public.finish_marks for select to authenticated using (public.can_see_finishing());
create policy finish_state_read on public.finish_state for select to authenticated using (public.can_see_finishing());
revoke insert, update, delete on public.finish_marks, public.finish_state from anon, authenticated;
grant select on public.finish_marks, public.finish_state to authenticated;

-- The screen reads the orders and cut scans the Cutting screen holds. Those
-- are readable by can_use_cutting(), the same people; this keeps it so if the
-- two lists ever part.
drop policy if exists cut_orders_read_finishing on public.cut_orders;
drop policy if exists cut_scans_read_finishing  on public.cut_scans;
drop policy if exists cut_state_read_finishing  on public.cut_state;
create policy cut_orders_read_finishing on public.cut_orders for select to authenticated using (public.can_see_finishing());
create policy cut_scans_read_finishing  on public.cut_scans  for select to authenticated using (public.can_see_finishing());
create policy cut_state_read_finishing  on public.cut_state  for select to authenticated using (public.can_see_finishing());

-- ---------- 3. where a door is ------------------------------------------
-- The page has the same rules (stageOf in tools-site/finishing/index.html).
create or replace function public.finish_access_stage(p_status text)
returns integer language sql immutable as $$
  select case lower(btrim(coalesce(p_status, '')))
    when 'cut'                        then 1
    when 'initial sanded'             then 2
    when 'primed'                     then 3
    when 'repaint (doors rejected)'   then 3
    when 'final sanded'               then 4
    when 'painted'                    then 5
    when 'final qc completed'         then 6
    when 'hardware installed'         then 6
    when 'ready for install'          then 6
    when 'quality hold'               then 7
    else 0 end;
$$;

create or replace function public.finish_stage(p_panel integer)
returns integer language plpgsql stable security definer set search_path = public as $$
declare st text; acc int; cut bool; m text; ms int;
begin
  select l->>'status' into st
    from cut_orders o, jsonb_array_elements(o.lines) l, jsonb_array_elements(l->'panels') p
   where (p->>'id')::int = p_panel limit 1;
  acc := finish_access_stage(st);
  cut := exists (select 1 from cut_scans where kind = 'door' and panel_id = p_panel and state not in ('undone','undo','error'));
  select step into m from finish_marks where panel_id = p_panel and state <> 'undone' order by made_at desc, id desc limit 1;
  if m is null then return greatest(acc, case when cut then 1 else 0 end); end if;
  ms := case m when 'sand' then 2 when 'prime' then 3 when 'final_sand' then 4 when 'paint' then 5
               when 'qc_pass' then 6 when 'qc_repaint' then 3 when 'qc_hold' then 7 when 'qc_back' then 5
               when 'size_hold' then 7 end;
  -- a QC fail, a door sent back from the Passed tab, or a door held by the
  -- size check (Tools 3.13x, Andrew 26 Dec) goes back (or is held) whatever Access says
  if m in ('qc_repaint','qc_hold','qc_back','size_hold') then return ms; end if;
  return greatest(acc, ms);
end $$;
revoke all on function public.finish_stage(integer) from public, anon;
grant execute on function public.finish_stage(integer) to authenticated;

-- ---------- 4. one door: a scan or a tap ----------------------------------
-- p_step: sand, final_sand, qc_pass, qc_repaint or qc_hold. p_code: what the scanner
-- typed; or p_panel names the door tapped on the screen.
-- Returns { ok, order_id, order_no, panel, message }.
create or replace function public.finish_mark(
  p_step text, p_code text default null, p_panel integer default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  n bigint; o record; l jsonb; p jsonb; hits int := 0; trim_hit bool := false;
  f_order int; f_no text; f_line jsonb; f_panel jsonb; how text := 'scan';
  s int; label text; who text; word text;
begin
  if not public.can_finish_step(p_step) then raise exception 'Not allowed'; end if;
  if p_step not in ('sand','final_sand','qc_pass','qc_repaint','qc_hold') then
    return jsonb_build_object('ok', false, 'message', 'Unknown step ' || coalesce(p_step, ''));
  end if;

  if p_panel is not null then
    how := 'hand'; n := p_panel;
  else
    if coalesce(btrim(p_code), '') !~ '^\D{0,3}\d{1,9}\D{0,3}$' then
      return jsonb_build_object('ok', false, 'message', 'That is not a sticker number: ' || left(coalesce(p_code, ''), 40));
    end if;
    n := regexp_replace(p_code, '\D', '', 'g')::bigint;
  end if;

  for o in select * from cut_orders loop
    for l in select x from jsonb_array_elements(o.lines) x loop
      for p in select y from jsonb_array_elements(l->'panels') y loop
        if (p->>'id')::bigint = n then
          hits := hits + 1; f_order := o.access_order_id; f_no := o.order_no; f_line := l; f_panel := p;
        end if;
      end loop;
      if how = 'scan' and (l->>'id')::bigint = n
         and (coalesce((l->>'valance')::numeric, 0) > 0 or coalesce((l->>'bump_stops')::boolean, false)) then
        trim_hit := true;
      end if;
    end loop;
  end loop;
  if hits = 0 and trim_hit then
    return jsonb_build_object('ok', false, 'message', 'Sticker ' || n || ' is a valance and bump stop sticker. Only doors are marked here');
  end if;
  if hits = 0 then
    return jsonb_build_object('ok', false, 'message', 'Sticker ' || n || ' is not on any order the screen holds');
  end if;
  if hits > 1 or trim_hit then
    return jsonb_build_object('ok', false, 'message', 'Sticker ' || n || ' matches more than one item. Tap the door on the screen instead');
  end if;

  label := 'Door ' || coalesce(f_line->>'opening', '?') || coalesce(f_panel->>'position', '') || ' on job ' || coalesce(f_no, '?');
  s := finish_stage((f_panel->>'id')::int);
  word := case s when 0 then 'not marked cut' when 1 then 'cut' when 2 then 'initial sanded' when 3 then 'primed'
                 when 4 then 'final sanded' when 5 then 'painted' when 6 then 'QC passed' else 'on Quality Hold' end;

  -- Andrew 26 Dec 2026: every door gets the size check (or the hinge check)
  -- at Initial Sand. A sand mark is only made by finish_size_check() in
  -- sql/finishing-size-check.sql; a scan here tells the screen to open it.
  if p_step = 'sand' and s = 1 and to_regprocedure('public.finish_size_check(integer,jsonb,text,text)') is not null then
    return jsonb_build_object('ok', false, 'check', true, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
      'message', label || ': size check first');
  end if;
  if p_step = 'sand' and s = 0 then
    return jsonb_build_object('ok', false, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
      'message', label || ' is not marked cut yet. Scan it on the Cutting screen first');
  end if;
  if (p_step = 'sand' and s >= 2) or (p_step = 'final_sand' and s >= 4) then
    return jsonb_build_object('ok', false, 'already', true, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
      'message', label || ' is already ' || word);
  end if;
  if p_step = 'final_sand' and s < 3 then
    return jsonb_build_object('ok', false, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
      'message', label || ' is not primed yet (it is ' || word || ')');
  end if;
  -- Andrew 26 Dec 2026: a door on Quality Hold is cleared by an admin only.
  -- A size check hold is cleared with Off Hold (finish_hold_clear), never at QC.
  if s = 7 and p_step in ('qc_pass','qc_repaint','qc_hold') then
    if exists (select 1 from finish_marks m where m.panel_id = (f_panel->>'id')::int and m.state <> 'undone'
                 and m.step = 'size_hold'
                 and not exists (select 1 from finish_marks x where x.panel_id = m.panel_id and x.state <> 'undone'
                                   and (x.made_at, x.id) > (m.made_at, m.id))) then
      return jsonb_build_object('ok', false, 'held', true, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
        'message', label || ' is on a size check hold. An admin takes it off hold on the QC Hold tab');
    end if;
    if p_step = 'qc_hold' then
      return jsonb_build_object('ok', false, 'already', true, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
        'message', label || ' is already on Quality Hold');
    end if;
    if not public.can_clear_finish_hold() then
      return jsonb_build_object('ok', false, 'held', true, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
        'message', label || ' is on Quality Hold. An admin clears it on the QC Hold tab');
    end if;
  end if;
  if p_step = 'qc_pass' and s = 6 then
    return jsonb_build_object('ok', false, 'already', true, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
      'message', label || ' has already passed QC');
  end if;
  if p_step like 'qc%' and s < 5 then
    return jsonb_build_object('ok', false, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
      'message', label || ' is not painted yet (it is ' || word || ')');
  end if;

  select name into who from profiles where id = auth.uid();
  insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, code, note, by_name)
    values (p_step, how, f_order, (f_line->>'id')::int, (f_panel->>'id')::int,
            case when how = 'scan' then left(p_code, 40) end, nullif(btrim(coalesce(p_note, '')), ''), who);
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'order_id', f_order, 'order_no', f_no, 'panel', (f_panel->>'id')::int,
    'message', label || case p_step when 'sand' then ' initial sanded' when 'final_sand' then ' final sanded' when 'qc_pass' then ' passed QC'
                                    when 'qc_repaint' then ' sent back to repaint' else ' put on Quality Hold' end);
end $$;
revoke all on function public.finish_mark(text, text, integer, text) from public, anon;
grant execute on function public.finish_mark(text, text, integer, text) to authenticated;

-- ---------- 5. Prime & Paint: a whole order --------------------------------
-- prime: every initial sanded door on the order becomes primed.
-- paint: every final sanded door on the order becomes painted.
create or replace function public.finish_order(p_order integer, p_step text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o record; l jsonb; p jsonb; b uuid := gen_random_uuid(); k int := 0; who text; want int;
begin
  if not public.can_use_finishing() then raise exception 'Not allowed'; end if;
  if p_step not in ('prime','paint') then return jsonb_build_object('ok', false, 'message', 'Unknown step'); end if;
  select * into o from cut_orders where access_order_id = p_order;
  if not found then return jsonb_build_object('ok', false, 'message', 'That order is not on the screen'); end if;
  want := case p_step when 'prime' then 2 else 4 end;
  select name into who from profiles where id = auth.uid();
  for l in select x from jsonb_array_elements(o.lines) x loop
    for p in select y from jsonb_array_elements(l->'panels') y loop
      if finish_stage((p->>'id')::int) = want then
        insert into finish_marks (step, how, batch, access_order_id, door_order_id, panel_id, by_name)
          values (p_step, 'order', b, o.access_order_id, (l->>'id')::int, (p->>'id')::int, who);
        k := k + 1;
      end if;
    end loop;
  end loop;
  if k = 0 then
    return jsonb_build_object('ok', false, 'message', 'No doors on job ' || coalesce(o.order_no, '?') || ' are ready to ' || p_step);
  end if;
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'batch', b, 'count', k, 'order_id', o.access_order_id, 'order_no', o.order_no,
    'message', k || ' door' || case when k = 1 then '' else 's' end || ' on job ' || coalesce(o.order_no, '?') ||
               case p_step when 'prime' then ' primed' else ' painted' end);
end $$;
revoke all on function public.finish_order(integer, text) from public, anon;
grant execute on function public.finish_order(integer, text) to authenticated;

-- ---------- 6. take back ------------------------------------------------------
-- Takes back the mark, and every mark of the same order move. Only the
-- newest mark of a door can be taken back, so the steps unwind in order.
create or replace function public.finish_undo(p_mark bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m finish_marks; k int;
begin
  if not public.can_see_finishing() then raise exception 'Not allowed'; end if;
  select * into m from finish_marks where id = p_mark;
  if not found then return jsonb_build_object('ok', false, 'message', 'No such mark'); end if;
  -- the sanding role takes back sanding marks only
  if not public.can_finish_step(m.step) then raise exception 'Not allowed'; end if;
  if m.state = 'undone' then return jsonb_build_object('ok', true, 'message', 'Already taken back'); end if;
  -- Andrew 26 Dec 2026: only an admin takes a door off hold
  if m.step in ('qc_hold','size_hold') and m.state <> 'undone' and not public.can_clear_finish_hold() then
    return jsonb_build_object('ok', false, 'message', 'Only an admin takes a door off Quality Hold, on the QC Hold tab');
  end if;
  if exists (select 1 from finish_marks x
              where x.state <> 'undone' and x.made_at > m.made_at
                and x.panel_id in (select panel_id from finish_marks
                                    where id = p_mark or (m.batch is not null and batch = m.batch))
                and (m.batch is null or x.batch is distinct from m.batch)) then
    return jsonb_build_object('ok', false, 'message', 'A later step has been marked on that door since. Take that back first');
  end if;
  update finish_marks set state = 'undone', undone_at = now()
   where state <> 'undone' and (id = p_mark or (m.batch is not null and batch = m.batch));
  get diagnostics k = row_count;
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'count', k, 'message', 'Taken back');
end $$;
revoke all on function public.finish_undo(bigint) from public, anon;
grant execute on function public.finish_undo(bigint) to authenticated;

-- ---------- 7. the Passed tab: send a passed door back (Tools 3.96) -------------
-- Andrew 22 Dec 2026: "a we passed tab ... that's searchable incase staff
-- passes a doors that's failed or damaged a door and needs to move it back".
-- Only the people who may pass QC may send a door back.

-- the open pallets a door is on, for the warning on the screen
create or replace function public.finish_door_packing(p_panel integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb;
begin
  if not public.can_use_finishing() then raise exception 'Not allowed'; end if;
  if to_regclass('public.pack_marks') is null then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(x order by x->>'name'), '[]'::jsonb) into out from (
    select jsonb_build_object('pallet', p.id, 'name', p.name,
             'on', bool_or(m.pass = 'on'), 'checked', bool_or(m.pass = 'check'),
             'packed', p.packed_at is not null) as x
      from pack_marks m join pallets p on p.id = m.pallet_id
     where m.panel_id = p_panel and m.state = 'ok' and p.closed_at is null
     group by p.id, p.name, p.packed_at) q;
  return out;
end $$;
revoke all on function public.finish_door_packing(integer) from public, anon;
grant execute on function public.finish_door_packing(integer) to authenticated;

-- p_to: qc_back (back to QC, painted), qc_repaint (back to Final Sand) or qc_hold.
-- p_reason: Passed By Mistake or Damaged. p_note: what is wrong (optional).
create or replace function public.finish_send_back(
  p_panel integer, p_to text, p_reason text, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  o record; l jsonb; p jsonb; f_order int; f_no text; f_line jsonb; f_panel jsonb;
  label text; who text; why text; pal record; names text[] := '{}'; k int := 0;
begin
  if not public.can_use_finishing() then raise exception 'Not allowed'; end if;
  if p_to not in ('qc_back','qc_repaint','qc_hold') then
    return jsonb_build_object('ok', false, 'message', 'Pick where the door goes');
  end if;
  if coalesce(p_reason, '') not in ('Passed By Mistake','Damaged') then
    return jsonb_build_object('ok', false, 'message', 'Pick why: Passed By Mistake or Damaged');
  end if;
  for o in select * from cut_orders loop
    for l in select x from jsonb_array_elements(o.lines) x loop
      for p in select y from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) y loop
        if (p->>'id')::int = p_panel then f_order := o.access_order_id; f_no := o.order_no; f_line := l; f_panel := p; end if;
      end loop;
    end loop;
  end loop;
  if f_order is null then
    return jsonb_build_object('ok', false, 'message', 'Sticker ' || p_panel || ' is not on any order the screen holds');
  end if;
  label := 'Door ' || coalesce(f_line->>'opening', '?') || coalesce(f_panel->>'position', '') || ' on job ' || coalesce(f_no, '?');
  if finish_stage(p_panel) <> 6 then
    return jsonb_build_object('ok', false, 'order_id', f_order, 'panel', p_panel,
      'message', label || ' has not passed QC, so there is nothing to send back');
  end if;
  if to_regclass('public.pack_marks') is not null then
    if exists (select 1 from pallet_orders po join pallets pl on pl.id = po.pallet_id
                 join dealer_orders d on d.id = po.order_id
                where d.access_order_id = f_order and d.status::text = 'shipped'
                  and exists (select 1 from pack_marks m where m.pallet_id = pl.id and m.panel_id = p_panel and m.state = 'ok')) then
      return jsonb_build_object('ok', false, 'order_id', f_order, 'panel', p_panel,
        'message', label || ' has shipped. Ask the office to sort it out');
    end if;
  end if;

  why := p_reason || coalesce(': ' || nullif(btrim(coalesce(p_note, '')), ''), '');
  select name into who from profiles where id = auth.uid();
  insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, note, by_name)
    values (p_to, 'hand', f_order, (f_line->>'id')::int, p_panel, left(why, 300), who);

  -- off any open pallet: it is no longer good to ship
  if to_regclass('public.pack_marks') is not null then
  for pal in select distinct pl.id, pl.name from pack_marks m join pallets pl on pl.id = m.pallet_id
              where m.panel_id = p_panel and m.state = 'ok' and pl.closed_at is null loop
    update pack_marks set state = 'undone', undone_at = now()
     where pallet_id = pal.id and panel_id = p_panel and state = 'ok';
    get diagnostics k = row_count;
    update pallets set packed_at = null, packed_by = null where id = pal.id and packed_at is not null;
    names := names || coalesce(pal.name, 'pallet');
  end loop;
  end if;
  if cardinality(names) > 0 then
    update pack_state set revision = revision + 1, changed_at = now() where id = 1;
  end if;
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'order_id', f_order, 'order_no', f_no, 'panel', p_panel, 'pallets', to_jsonb(names),
    'message', label || case p_to when 'qc_back' then ' sent back to QC' when 'qc_repaint' then ' sent back to repaint'
                                  else ' put on Quality Hold' end ||
               case when cardinality(names) > 0 then ' and taken off pallet ' || array_to_string(names, ', ') else '' end);
end $$;
revoke all on function public.finish_send_back(integer, text, text, text) from public, anon;
grant execute on function public.finish_send_back(integer, text, text, text) to authenticated;

notify pgrst, 'reload schema';
