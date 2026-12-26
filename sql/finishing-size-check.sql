-- =====================================================================
--  GIDC · Finishing: the size check at Initial Sand, and trim through
--  every finishing step (26 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function and policy is created with
--  "if not exists" or "create or replace", or dropped first.
--  Needs sql/cutting.sql, sql/cut-stickers.sql and sql/finishing.sql first
--  (run finishing.sql again before this one: it knows the size_hold step).
--
--  Andrew, 26 Dec 2026: catch problems after the initial sand, before any
--  paint is spent on a door.
--    Every door but single and double swing: height, width, and is there a
--    bore hole; with a bore, the bore height (door bottom to the bottom edge
--    of the 2 1/8" hole) and the backset (door edge to the near edge). Each
--    within 1/8" of the drawing. The screen never shows the drawing size
--    until it is measured (Andrew: it lets the tech skip measuring).
--    Every swing door: the hinge pocket engraving, Yes or No.
--    Double swing passive with a T astragal: installed, flush bolt machined
--    out, and the width of the T astragal stem against the Prodim drawing.
--    A flat astragal: installed only.
--    Off by more than 1/8" (or a No): Measure Again first, then Quality
--    Hold (it cannot be primed) and an email to Brendan, Nathan and Andrew.
--    Valance, bump stops and floor strip: the size shows with Yes or No. A
--    No twice goes back to Cutting as a remake, with the same email.
--    Trim follows every step like doors: Initial Sand, Prime, Final Sand,
--    Paint, QC. Access has no field for trim, so trim is kept here only.
--
--  WHAT IS HERE
--    finish_size_checks     every check: the door (or trim piece), what was
--                           measured, each try, the result (pass, hold,
--                           remake), who and when, and when it was emailed.
--    finish_trim_marks      trim pieces through the steps (sand, prime,
--                           final_sand, paint, qc_pass, qc_repaint, remake).
--    finish_door_facts()    what the screen needs for one door's check: the
--                           middle door finger pulls tick, a handle bore
--                           removal, the drawing PDF.
--    finish_size_check()    a door's check is done: pass makes the Initial
--                           Sand mark, hold makes a size_hold mark (Access
--                           Quality Hold).
--    finish_hold_clear()    an ADMIN takes a door off a size hold (QC Hold
--                           tab, Andrew 26 Dec): it goes back to Cut, to be
--                           checked again.
--    finish_trim_find()     what a trim sticker (DoorOrderID + V/L/R/F) is.
--    finish_trim_check()    a trim piece's Yes or No at Initial Sand.
--    finish_trim_mark()     a trim piece scanned or tapped on another step.
--    finish_trim_undo()     take a trim mark back.
--    finish_size_emailed()  the finish-size-alert edge function stamps a
--                           check once the email went (never sent twice).
--  finish_order() (Prime and Paint) is replaced here so a whole order
--  moves its trim with its doors.
-- =====================================================================

-- ---------- 1. tables -------------------------------------------------
create table if not exists public.finish_size_checks (
  id              bigserial primary key,
  kind            text not null default 'door',   -- door or trim
  access_order_id integer not null,
  door_order_id   integer not null,
  panel_id        integer,                        -- doors only
  part            text,                           -- trim only: V, L, R, F
  order_no        text,
  client          text,
  label           text,                           -- Door 5B, or Valance 9805V
  answers         jsonb not null default '{}'::jsonb,   -- every box: drawing, each try, good or not
  result          text not null,                  -- pass, hold, remake
  problem         text,                           -- what was off, in words
  mark_id         bigint,                         -- the finish mark it made
  by_id           uuid default auth.uid(),
  by_name         text,
  made_at         timestamptz not null default now(),
  emailed_at      timestamptz,
  email_note      text
);
alter table public.finish_size_checks drop constraint if exists finish_size_checks_ok;
alter table public.finish_size_checks add constraint finish_size_checks_ok
  check (kind in ('door','trim') and result in ('pass','hold','remake')
         and (part is null or part in ('V','L','R','F')));
create index if not exists finish_size_checks_panel on public.finish_size_checks (panel_id);
create index if not exists finish_size_checks_line on public.finish_size_checks (door_order_id);

create table if not exists public.finish_trim_marks (
  id              bigserial primary key,
  step            text not null,
  how             text not null default 'scan',   -- scan, hand or order
  batch           uuid,
  access_order_id integer not null,
  door_order_id   integer not null,
  part            text not null,                  -- V, L, R, F
  code            text,
  note            text,
  by_id           uuid default auth.uid(),
  by_name         text,
  made_at         timestamptz not null default now(),
  state           text not null default 'new',    -- new, undone (nothing goes to Access)
  undone_at       timestamptz
);
alter table public.finish_trim_marks drop constraint if exists finish_trim_marks_ok;
alter table public.finish_trim_marks add constraint finish_trim_marks_ok
  check (step in ('sand','prime','final_sand','paint','qc_pass','qc_repaint','remake')
         and how in ('scan','hand','order') and part in ('V','L','R','F') and state in ('new','undone'));
create index if not exists finish_trim_marks_line on public.finish_trim_marks (door_order_id, part);
create index if not exists finish_trim_marks_order on public.finish_trim_marks (access_order_id);

alter table public.finish_size_checks enable row level security;
alter table public.finish_trim_marks enable row level security;
drop policy if exists finish_size_checks_read on public.finish_size_checks;
drop policy if exists finish_trim_marks_read on public.finish_trim_marks;
create policy finish_size_checks_read on public.finish_size_checks for select to authenticated using (public.can_see_finishing());
create policy finish_trim_marks_read on public.finish_trim_marks for select to authenticated using (public.can_see_finishing());
revoke insert, update, delete on public.finish_size_checks, public.finish_trim_marks from anon, authenticated;
grant select on public.finish_size_checks, public.finish_trim_marks to authenticated;

-- The check reads the Prodim drawing for the astragal (the same PDFs the
-- Cutting screen shows) and the handle bore removals: the finishing people
-- may read those too.
drop policy if exists cut_files_read_finishing on public.cut_files;
create policy cut_files_read_finishing on public.cut_files for select to authenticated using (public.can_see_finishing());
drop policy if exists cut_drawings_read_finishing on storage.objects;
create policy cut_drawings_read_finishing on storage.objects for select to authenticated
  using (bucket_id = 'cut-drawings' and public.can_see_finishing());
do $$ begin
  if to_regclass('public.cut_bore_removals') is not null then
    execute 'drop policy if exists cut_bore_removals_read_finishing on public.cut_bore_removals';
    execute 'create policy cut_bore_removals_read_finishing on public.cut_bore_removals for select to authenticated using (public.can_see_finishing())';
  end if;
end $$;

-- ---------- 2. helpers ------------------------------------------------
-- one door on the orders the screen holds: { order, no, client, line, panel }
create or replace function public.finish_find_panel(p_panel integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o record; l jsonb; p jsonb;
begin
  for o in select * from cut_orders loop
    for l in select x from jsonb_array_elements(o.lines) x loop
      for p in select y from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) y loop
        if (p->>'id')::int = p_panel then
          return jsonb_build_object('order', o.access_order_id, 'no', o.order_no, 'client', o.client, 'line', l, 'panel', p);
        end if;
      end loop;
    end loop;
  end loop;
  return null;
end $$;
revoke all on function public.finish_find_panel(integer) from public, anon, authenticated;

-- where a trim piece is: -1 back at Cutting for a remake, 0 not cut, 1 cut,
-- 2 initial sanded, 3 primed (or back for repaint), 4 final sanded,
-- 5 painted, 6 QC passed. The page has the same rules (trimStage).
create or replace function public.finish_trim_stage(p_line integer, p_part text, p_status text)
returns integer language plpgsql stable security definer set search_path = public as $$
declare m finish_trim_marks; cut_at timestamptz; acc int;
begin
  select max(scanned_at) into cut_at from cut_scans
   where kind = 'trim' and door_order_id = p_line and (part = p_part or part is null)
     and state not in ('undone','undo','error');
  select * into m from finish_trim_marks where door_order_id = p_line and part = p_part and state <> 'undone'
   order by made_at desc, id desc limit 1;
  if m.id is not null and m.step = 'remake' then
    return case when cut_at > m.made_at then 1 else -1 end;
  end if;
  if m.id is not null then
    return case m.step when 'sand' then 2 when 'prime' then 3 when 'final_sand' then 4 when 'paint' then 5
                       when 'qc_pass' then 6 when 'qc_repaint' then 3 end;
  end if;
  acc := finish_access_stage(p_status);
  return case when cut_at is not null or acc >= 1 then 1 else 0 end;
end $$;
revoke all on function public.finish_trim_stage(integer, text, text) from public, anon;
grant execute on function public.finish_trim_stage(integer, text, text) to authenticated;

-- what a trim sticker is. p_code: the scanner's text (DoorOrderID and a
-- letter, 9805V). Returns { ok, order, no, client, line, part, stage, message }.
create or replace function public.finish_trim_find(p_code text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare clean text; n bigint; pt text; o record; l jsonb;
begin
  if not public.can_see_finishing() then raise exception 'Not allowed'; end if;
  clean := upper(regexp_replace(coalesce(p_code, ''), '[^0-9A-Za-z]', '', 'g'));
  if clean !~ '^[0-9]{1,9}[VLRF]$' then return jsonb_build_object('ok', false, 'message', 'Not a trim sticker'); end if;
  n := left(clean, length(clean) - 1)::bigint; pt := right(clean, 1);
  for o in select * from cut_orders loop
    for l in select x from jsonb_array_elements(o.lines) x loop
      if (l->>'id')::bigint = n then
        if not (pt = any (cut_trim_parts(l))) then
          return jsonb_build_object('ok', false, 'message', 'Sticker ' || clean || ': job ' || coalesce(o.order_no, '?') ||
            ' door ' || coalesce(l->>'opening', '?') || ' has no ' || lower(cut_part_name(pt)));
        end if;
        return jsonb_build_object('ok', true, 'order', o.access_order_id, 'no', o.order_no, 'client', o.client,
          'line', (l->>'id')::int, 'opening', l->>'opening', 'part', pt, 'name', cut_part_name(pt),
          'stage', finish_trim_stage((l->>'id')::int, pt, l->>'status'));
      end if;
    end loop;
  end loop;
  return jsonb_build_object('ok', false, 'message', 'Sticker ' || clean || ' is not on any order the screen holds');
end $$;
revoke all on function public.finish_trim_find(text) from public, anon;
grant execute on function public.finish_trim_find(text) to authenticated;

-- what the screen needs for one door's check
create or replace function public.finish_door_facts(p_panel integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare f jsonb; mid bool := false; bore jsonb; files jsonb := '[]'::jsonb;
begin
  if not public.can_see_finishing() then raise exception 'Not allowed'; end if;
  f := finish_find_panel(p_panel);
  if f is null then return jsonb_build_object('ok', false, 'message', 'That door is not on any order the screen holds'); end if;
  -- the middle door finger pulls tick (Quotation Utility, Final Measure wins), as cut_mid_pulls() reads it
  if to_regclass('public.dealer_orders') is not null then
    begin
      execute $q$
        select coalesce(bool_or(case r -> 'final' ->> 'midPulls' when 'yes' then true when 'no' then false
                                     else coalesce((r -> 'sold' ->> 'midPulls')::boolean, false) end), false)
          from public.dealer_orders o, jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) r
         where o.access_order_id::text = $1::text and coalesce(r ->> 'doorType', '') ~* 'bypass'
           and btrim(coalesce(r ->> 'opening', '')) = btrim(coalesce($2, '')) $q$
        into mid using (f->>'order')::int, f->'line'->>'opening';
    exception when others then mid := false;
    end;
  end if;
  if to_regclass('public.cut_bore_removals') is not null then
    execute $q$ select to_jsonb(b) from public.cut_bore_removals b where b.panel_id = $1 and b.state in ('sent','received')
                 order by b.asked_at desc limit 1 $q$ into bore using p_panel;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('path', path, 'sha', sha)), '[]'::jsonb) into files
    from cut_files where access_order_id = (f->>'order')::int;
  return jsonb_build_object('ok', true, 'mid_pulls', mid, 'bore_removal', bore, 'files', files);
end $$;
revoke all on function public.finish_door_facts(integer) from public, anon;
grant execute on function public.finish_door_facts(integer) to authenticated;

-- ---------- 3. a door's check ------------------------------------------
-- p_answers: what the screen measured (kept as it is for the record and the email).
-- p_result: pass or hold. p_problem: what was off, in words (hold only).
create or replace function public.finish_size_check(
  p_panel integer, p_answers jsonb, p_result text, p_problem text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare f jsonb; s int; who text; mk bigint; cid bigint; label text;
begin
  if not public.can_finish_step('sand') then raise exception 'Not allowed'; end if;
  if p_result not in ('pass','hold') then return jsonb_build_object('ok', false, 'message', 'Pass or hold'); end if;
  f := finish_find_panel(p_panel);
  if f is null then return jsonb_build_object('ok', false, 'message', 'Sticker ' || p_panel || ' is not on any order the screen holds'); end if;
  label := 'Door ' || coalesce(f->'line'->>'opening', '?') || coalesce(f->'panel'->>'position', '') || ' on job ' || coalesce(f->>'no', '?');
  s := finish_stage(p_panel);
  if s = 0 then return jsonb_build_object('ok', false, 'panel', p_panel, 'message', label || ' is not marked cut yet. Scan it on the Cutting screen first'); end if;
  if s <> 1 then return jsonb_build_object('ok', false, 'already', true, 'panel', p_panel, 'order_id', (f->>'order')::int,
    'message', label || case when s = 7 then ' is on Quality Hold' else ' is already initial sanded' end); end if;
  select name into who from profiles where id = auth.uid();
  insert into finish_marks (step, how, access_order_id, door_order_id, panel_id, note, by_name)
    values (case p_result when 'pass' then 'sand' else 'size_hold' end, 'hand', (f->>'order')::int,
            (f->'line'->>'id')::int, p_panel,
            case when p_result = 'hold' then left('Size Check: ' || coalesce(nullif(btrim(p_problem), ''), 'off'), 300) end, who)
    returning id into mk;
  insert into finish_size_checks (kind, access_order_id, door_order_id, panel_id, order_no, client, label, answers, result, problem, mark_id, by_name)
    values ('door', (f->>'order')::int, (f->'line'->>'id')::int, p_panel, f->>'no', f->>'client',
            'Door ' || coalesce(f->'line'->>'opening', '?') || coalesce(f->'panel'->>'position', ''),
            coalesce(p_answers, '{}'::jsonb), p_result, nullif(btrim(coalesce(p_problem, '')), ''), mk, who)
    returning id into cid;
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', p_result = 'pass', 'held', p_result = 'hold', 'check', cid, 'order_id', (f->>'order')::int,
    'order_no', f->>'no', 'panel', p_panel,
    'message', label || case p_result when 'pass' then ' checked and initial sanded'
                                      else ' put on Quality Hold. Brendan, Nathan and Andrew are emailed' end);
end $$;
revoke all on function public.finish_size_check(integer, jsonb, text, text) from public, anon;
grant execute on function public.finish_size_check(integer, jsonb, text, text) to authenticated;

-- the office takes a door off a size hold: back to Cut, to be checked again
create or replace function public.finish_hold_clear(p_panel integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m finish_marks;
begin
  if not public.can_clear_finish_hold() then raise exception 'Not allowed'; end if;
  select * into m from finish_marks where panel_id = p_panel and state <> 'undone' order by made_at desc, id desc limit 1;
  if m.id is null or m.step <> 'size_hold' then
    return jsonb_build_object('ok', false, 'message', 'That door is not on a size check hold');
  end if;
  update finish_marks set state = 'undone', undone_at = now() where id = m.id;
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'panel', p_panel, 'order_id', m.access_order_id,
    'message', 'Off hold. Scan it on Initial Sand to check it again');
end $$;
revoke all on function public.finish_hold_clear(integer) from public, anon;
grant execute on function public.finish_hold_clear(integer) to authenticated;

-- ---------- 4. trim -----------------------------------------------------
-- the line of a trim piece on the orders the screen holds
create or replace function public.finish_find_line(p_line integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o record; l jsonb;
begin
  for o in select * from cut_orders loop
    for l in select x from jsonb_array_elements(o.lines) x loop
      if (l->>'id')::int = p_line then return jsonb_build_object('order', o.access_order_id, 'no', o.order_no, 'client', o.client, 'line', l); end if;
    end loop;
  end loop;
  return null;
end $$;
revoke all on function public.finish_find_line(integer) from public, anon, authenticated;

-- Initial Sand: the trim piece's Yes (pass) or No twice (remake at Cutting)
create or replace function public.finish_trim_check(
  p_line integer, p_part text, p_answers jsonb, p_result text, p_code text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare f jsonb; s int; who text; mk bigint; cid bigint; label text; pt text := upper(coalesce(p_part, ''));
begin
  if not public.can_finish_step('sand') then raise exception 'Not allowed'; end if;
  if p_result not in ('pass','remake') then return jsonb_build_object('ok', false, 'message', 'Yes or No'); end if;
  f := finish_find_line(p_line);
  if f is null or not (pt = any (cut_trim_parts(f->'line'))) then
    return jsonb_build_object('ok', false, 'message', 'That trim piece is not on any order the screen holds');
  end if;
  label := cut_part_name(pt) || ' ' || p_line || pt || ', door ' || coalesce(f->'line'->>'opening', '?') || ' on job ' || coalesce(f->>'no', '?');
  s := finish_trim_stage(p_line, pt, f->'line'->>'status');
  if s = -1 then return jsonb_build_object('ok', false, 'message', label || ' is back at Cutting for a remake'); end if;
  if s = 0 then return jsonb_build_object('ok', false, 'message', label || ' is not marked cut yet. Scan it on the Cutting screen first'); end if;
  if s >= 2 then return jsonb_build_object('ok', false, 'already', true, 'order_id', (f->>'order')::int, 'message', label || ' is already initial sanded'); end if;
  select name into who from profiles where id = auth.uid();
  insert into finish_trim_marks (step, how, access_order_id, door_order_id, part, code, note, by_name)
    values (case p_result when 'pass' then 'sand' else 'remake' end, case when p_code is null then 'hand' else 'scan' end,
            (f->>'order')::int, p_line, pt, left(p_code, 40),
            case when p_result = 'remake' then 'Size Check: wrong size, remake' end, who)
    returning id into mk;
  -- a remake: the piece shows as not cut on the Cutting screen again, so it is cut and scanned anew
  if p_result = 'remake' then
    update cut_scans set state = 'undone', note = left(coalesce(note || ' ', '') || 'Remake from the size check', 300)
     where id in (select id from cut_scans where kind = 'trim' and door_order_id = p_line
                    and state not in ('undone','undo','error') and (part = pt or part is null)
                  order by (part = pt) desc nulls last, scanned_at desc limit 1);
    update cut_state set revision = revision + 1, changed_at = now() where id = 1;
  end if;
  insert into finish_size_checks (kind, access_order_id, door_order_id, part, order_no, client, label, answers, result, problem, mark_id, by_name)
    values ('trim', (f->>'order')::int, p_line, pt, f->>'no', f->>'client', cut_part_name(pt) || ' ' || p_line || pt || ' (door ' || coalesce(f->'line'->>'opening', '?') || ')',
            coalesce(p_answers, '{}'::jsonb), p_result, case when p_result = 'remake' then 'Not the size on the drawing, answered No twice' end, mk, who)
    returning id into cid;
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', p_result = 'pass', 'remake', p_result = 'remake', 'check', cid, 'order_id', (f->>'order')::int,
    'message', label || case p_result when 'pass' then ' checked and initial sanded'
                                      else ' goes back to Cutting as a remake. Nathan, Brendan and Andrew are emailed' end);
end $$;
revoke all on function public.finish_trim_check(integer, text, jsonb, text, text) from public, anon;
grant execute on function public.finish_trim_check(integer, text, jsonb, text, text) to authenticated;

-- every other step: final_sand, qc_pass, qc_repaint (prime and paint move by order)
create or replace function public.finish_trim_mark(p_step text, p_line integer, p_part text, p_code text default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare f jsonb; s int; who text; label text; pt text := upper(coalesce(p_part, ''));
begin
  if not public.can_finish_step(p_step) then raise exception 'Not allowed'; end if;
  if p_step not in ('final_sand','qc_pass','qc_repaint') then return jsonb_build_object('ok', false, 'message', 'Unknown step ' || coalesce(p_step, '')); end if;
  f := finish_find_line(p_line);
  if f is null or not (pt = any (cut_trim_parts(f->'line'))) then
    return jsonb_build_object('ok', false, 'message', 'That trim piece is not on any order the screen holds');
  end if;
  label := cut_part_name(pt) || ' ' || p_line || pt || ', door ' || coalesce(f->'line'->>'opening', '?') || ' on job ' || coalesce(f->>'no', '?');
  s := finish_trim_stage(p_line, pt, f->'line'->>'status');
  if p_step = 'final_sand' and s >= 4 then return jsonb_build_object('ok', false, 'already', true, 'order_id', (f->>'order')::int, 'message', label || ' is already final sanded'); end if;
  if p_step = 'final_sand' and s <> 3 then return jsonb_build_object('ok', false, 'order_id', (f->>'order')::int, 'message', label || ' is not primed yet'); end if;
  if p_step = 'qc_pass' and s = 6 then return jsonb_build_object('ok', false, 'already', true, 'order_id', (f->>'order')::int, 'message', label || ' has already passed QC'); end if;
  if p_step like 'qc%' and s <> 5 then return jsonb_build_object('ok', false, 'order_id', (f->>'order')::int, 'message', label || ' is not painted yet'); end if;
  select name into who from profiles where id = auth.uid();
  insert into finish_trim_marks (step, how, access_order_id, door_order_id, part, code, note, by_name)
    values (p_step, case when p_code is null then 'hand' else 'scan' end, (f->>'order')::int, p_line, pt, left(p_code, 40),
            nullif(btrim(coalesce(p_note, '')), ''), who);
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'order_id', (f->>'order')::int,
    'message', label || case p_step when 'final_sand' then ' final sanded' when 'qc_pass' then ' passed QC' else ' sent back to repaint' end);
end $$;
revoke all on function public.finish_trim_mark(text, integer, text, text, text) from public, anon;
grant execute on function public.finish_trim_mark(text, integer, text, text, text) to authenticated;

create or replace function public.finish_trim_undo(p_mark bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m finish_trim_marks; k int;
begin
  select * into m from finish_trim_marks where id = p_mark;
  if not found then return jsonb_build_object('ok', false, 'message', 'No such mark'); end if;
  -- a remake is taken back by the office only; the sanding role takes back sanding marks only
  if not public.can_finish_step(case when m.step = 'remake' then 'prime' else m.step end) then raise exception 'Not allowed'; end if;
  if m.state = 'undone' then return jsonb_build_object('ok', true, 'message', 'Already taken back'); end if;
  if exists (select 1 from finish_trim_marks x where x.state <> 'undone' and x.made_at > m.made_at
               and x.door_order_id = m.door_order_id and x.part = m.part
               and (m.batch is null or x.batch is distinct from m.batch)) then
    return jsonb_build_object('ok', false, 'message', 'A later step has been marked on that piece since. Take that back first');
  end if;
  update finish_trim_marks set state = 'undone', undone_at = now()
   where state <> 'undone' and (id = p_mark or (m.batch is not null and batch = m.batch));
  get diagnostics k = row_count;
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'count', k, 'message', 'Taken back');
end $$;
revoke all on function public.finish_trim_undo(bigint) from public, anon;
grant execute on function public.finish_trim_undo(bigint) to authenticated;

-- ---------- 5. Prime and Paint move the order's trim too ------------------
create or replace function public.finish_order(p_order integer, p_step text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o record; l jsonb; p jsonb; pt text; b uuid := gen_random_uuid(); k int := 0; t int := 0; who text; want int;
begin
  if not public.can_use_finishing() then raise exception 'Not allowed'; end if;
  if p_step not in ('prime','paint') then return jsonb_build_object('ok', false, 'message', 'Unknown step'); end if;
  select * into o from cut_orders where access_order_id = p_order;
  if not found then return jsonb_build_object('ok', false, 'message', 'That order is not on the screen'); end if;
  want := case p_step when 'prime' then 2 else 4 end;
  select name into who from profiles where id = auth.uid();
  for l in select x from jsonb_array_elements(o.lines) x loop
    for p in select y from jsonb_array_elements(coalesce(l->'panels', '[]'::jsonb)) y loop
      if finish_stage((p->>'id')::int) = want then
        insert into finish_marks (step, how, batch, access_order_id, door_order_id, panel_id, by_name)
          values (p_step, 'order', b, o.access_order_id, (l->>'id')::int, (p->>'id')::int, who);
        k := k + 1;
      end if;
    end loop;
    foreach pt in array cut_trim_parts(l) loop
      if finish_trim_stage((l->>'id')::int, pt, l->>'status') = want then
        insert into finish_trim_marks (step, how, batch, access_order_id, door_order_id, part, by_name)
          values (p_step, 'order', b, o.access_order_id, (l->>'id')::int, pt, who);
        t := t + 1;
      end if;
    end loop;
  end loop;
  if k + t = 0 then
    return jsonb_build_object('ok', false, 'message', 'Nothing on job ' || coalesce(o.order_no, '?') || ' is ready to ' || p_step);
  end if;
  update finish_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'batch', b, 'count', k, 'trim', t, 'order_id', o.access_order_id, 'order_no', o.order_no,
    'message', case when k > 0 then k || ' door' || case when k = 1 then '' else 's' end else '' end ||
               case when k > 0 and t > 0 then ' and ' else '' end ||
               case when t > 0 then t || ' trim piece' || case when t = 1 then '' else 's' end else '' end ||
               ' on job ' || coalesce(o.order_no, '?') || case p_step when 'prime' then ' primed' else ' painted' end);
end $$;
revoke all on function public.finish_order(integer, text) from public, anon;
grant execute on function public.finish_order(integer, text) to authenticated;

-- an order move's Undo takes back its trim as well
create or replace function public.finish_trim_batch_undo()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.batch is not null and new.state = 'undone' and old.state <> 'undone' then
    update finish_trim_marks set state = 'undone', undone_at = now() where batch = new.batch and state <> 'undone';
  end if;
  return null;
end $$;
drop trigger if exists finish_trim_batch_undo on public.finish_marks;
create trigger finish_trim_batch_undo after update on public.finish_marks
  for each row execute function public.finish_trim_batch_undo();

-- ---------- 6. the email stamp --------------------------------------------
create or replace function public.finish_size_emailed(p_id bigint, p_note text default null)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not public.can_see_finishing() then raise exception 'Not allowed'; end if;
  update finish_size_checks set emailed_at = now(), email_note = p_note where id = p_id and emailed_at is null and result <> 'pass';
  return found;
end $$;
revoke all on function public.finish_size_emailed(bigint, text) from public, anon;
grant execute on function public.finish_size_emailed(bigint, text) to authenticated;

notify pgrst, 'reload schema';
