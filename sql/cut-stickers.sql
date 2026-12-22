-- =====================================================================
--  GIDC · Production stickers from Cutting (Tools 3.67, 21 Dec 2026)
--
--  SAFE TO RUN TWICE. Columns are added "if not exists", functions are
--  "create or replace", the table "if not exists", policies dropped first.
--  Run it after sql/cutting.sql.
--
--  Andrew, 21 Dec 2026: Cutting prints the job's production stickers, and the
--  trim stickers say which piece they are: bump stop left, bump stop right,
--  valance, floor strip. Access has no field for that, so the piece is kept
--  here in Supabase.
--
--  Trim sticker barcode = Access DoorOrderID followed by one letter:
--      L  bump stop left      R  bump stop right
--      V  valance             F  floor strip
--  A door sticker is still the DoorOrderPanelID, so door stickers already
--  printed keep scanning on Cutting, Finishing and Packing. An old trim
--  sticker (the DoorOrderID with no letter) still counts as any one trim
--  piece of its line, as before.
--
--  WHAT IS HERE
--    cut_scans.part         L, R, V, F, or empty (an old sticker / a door).
--    cut_trim_parts(line)   the pieces a cut schedule line has.
--    cut_scan(code, order, line, panel, part)
--                           the scan, now knowing the piece. The four
--                           argument cut_scan stays and passes no piece, so a
--                           Cutting page that was open before the update
--                           keeps working.
--    cut_sticker_prints     which stickers were printed, when and by whom,
--                           so the screen can show Printed / Not Printed.
--    cut_stickers_printed() the screen records a print.
--    cut_orders.info        order date, phone and address for the build
--                           sheet header. cut_load is replaced here to keep
--                           it: if sql/cutting.sql is ever run again, run
--                           this file after it.
-- =====================================================================

-- ---------- 1. the piece on a scan ------------------------------------
alter table public.cut_scans add column if not exists part text;
alter table public.cut_scans drop constraint if exists cut_scans_part_ok;
alter table public.cut_scans add constraint cut_scans_part_ok check (part is null or part in ('L','R','V','F'));

-- the pieces a line has, in the order an old letterless sticker fills them
create or replace function public.cut_trim_parts(l jsonb)
returns text[] language sql immutable as $$
  select array_remove(array[
    case when coalesce((l->>'valance')::numeric, 0) > 0 then 'V' end,
    case when coalesce((l->>'bump_stops')::boolean, false) then 'L' end,
    case when coalesce((l->>'bump_stops')::boolean, false) then 'R' end,
    case when coalesce((l->>'floor_strip')::boolean, false) and not coalesce((l->>'gdl')::boolean, false) then 'F' end
  ], null);
$$;

create or replace function public.cut_part_name(p text)
returns text language sql immutable as $$
  select case p when 'L' then 'Bump Stop Left' when 'R' then 'Bump Stop Right'
                when 'V' then 'Valance' when 'F' then 'Floor Strip' else 'Trim' end;
$$;

-- ---------- 2. a scan, knowing the piece ------------------------------
-- p_code: what the scanner typed. p_order / p_line / p_panel / p_part: a tick
-- by hand on the screen names the item instead (p_code is then ignored).
create or replace function public.cut_scan(p_code text, p_order integer, p_line integer, p_panel integer, p_part text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  n bigint; o record; l jsonb; p jsonb; hits int := 0;
  f_order int; f_no text; f_line jsonb; f_panel jsonb; f_kind text; f_part text;
  parts text[]; have int; need int; label text; how text := 'scan'; clean text;
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  f_part := nullif(upper(btrim(coalesce(p_part, ''))), '');
  if f_part is not null and f_part not in ('L','R','V','F') then
    return jsonb_build_object('ok', false, 'message', 'Unknown trim piece ' || f_part);
  end if;

  if p_order is not null then
    how := 'hand';
    select * into o from cut_orders where access_order_id = p_order;
    if not found then return jsonb_build_object('ok', false, 'message', 'That order is not on the cut schedule'); end if;
    select x into l from jsonb_array_elements(o.lines) x where (x->>'id')::int = p_line;
    if l is null then return jsonb_build_object('ok', false, 'message', 'That door line is not on the order'); end if;
    f_order := o.access_order_id; f_no := o.order_no; f_line := l;
    if p_panel is not null then
      select x into f_panel from jsonb_array_elements(l->'panels') x where (x->>'id')::int = p_panel;
      if f_panel is null then return jsonb_build_object('ok', false, 'message', 'That door is not on the line'); end if;
      f_kind := 'door'; f_part := null;
    else
      f_kind := 'trim';
    end if;
    hits := 1;
  else
    -- what a scanner sends: the number, maybe a trim letter, maybe spaces or stars round it
    clean := upper(regexp_replace(coalesce(p_code, ''), '[\s*]', '', 'g'));
    if clean ~ '^\d{1,9}[LRVF]$' then
      n := left(clean, length(clean) - 1)::bigint; f_part := right(clean, 1);
    elsif coalesce(btrim(p_code), '') ~ '^\D{0,3}\d{1,9}\D{0,3}$' then
      n := regexp_replace(p_code, '\D', '', 'g')::bigint; f_part := null;
    else
      return jsonb_build_object('ok', false, 'message', 'That is not a sticker number: ' || left(coalesce(p_code, ''), 40));
    end if;
    for o in select * from cut_orders loop
      for l in select x from jsonb_array_elements(o.lines) x loop
        -- a door sticker: the panel id (never with a trim letter)
        if f_part is null then
          for p in select y from jsonb_array_elements(l->'panels') y loop
            if (p->>'id')::bigint = n then
              hits := hits + 1; f_order := o.access_order_id; f_no := o.order_no; f_line := l; f_panel := p; f_kind := 'door';
            end if;
          end loop;
        end if;
        -- a trim sticker: the door line id
        if (l->>'id')::bigint = n and cardinality(public.cut_trim_parts(l)) > 0 then
          hits := hits + 1; f_order := o.access_order_id; f_no := o.order_no; f_line := l; f_panel := null; f_kind := 'trim';
        end if;
      end loop;
    end loop;
    if hits = 0 then
      return jsonb_build_object('ok', false, 'message', 'Sticker ' || n || coalesce(f_part, '') || ' is not on any order on the cut schedule');
    end if;
    if hits > 1 then
      return jsonb_build_object('ok', false, 'message', 'Sticker ' || n || ' matches more than one item. Tick it by hand on the screen');
    end if;
  end if;

  label := 'Opening ' || coalesce(f_line->>'opening', '?');
  if f_kind = 'door' then
    label := label || ' ' || coalesce(f_panel->>'position', '');
    if exists (select 1 from cut_scans where kind = 'door' and panel_id = (f_panel->>'id')::int and state not in ('undone','undo','error')) then
      return jsonb_build_object('ok', false, 'already', true, 'order_id', f_order, 'order_no', f_no,
        'message', label || ' on job ' || coalesce(f_no, '?') || ' is already marked cut');
    end if;
    insert into cut_scans (code, kind, how, access_order_id, door_order_id, panel_id)
      values (coalesce(p_code, 'hand'), 'door', how, f_order, (f_line->>'id')::int, (f_panel->>'id')::int);
    have := 1; need := 1;
  else
    parts := public.cut_trim_parts(f_line);
    need := greatest(cardinality(parts), 1);
    select count(*) into have from cut_scans
     where kind = 'trim' and door_order_id = (f_line->>'id')::int and state not in ('undone','undo','error');
    if f_part is not null then
      if not (f_part = any(parts)) then
        return jsonb_build_object('ok', false, 'order_id', f_order, 'order_no', f_no,
          'message', label || ' on job ' || coalesce(f_no, '?') || ' has no ' || cut_part_name(f_part));
      end if;
      if exists (select 1 from cut_scans where kind = 'trim' and door_order_id = (f_line->>'id')::int and part = f_part
                    and state not in ('undone','undo','error')) then
        return jsonb_build_object('ok', false, 'already', true, 'order_id', f_order, 'order_no', f_no,
          'message', label || ' ' || cut_part_name(f_part) || ' on job ' || coalesce(f_no, '?') || ' is already marked cut');
      end if;
    end if;
    if have >= need then
      return jsonb_build_object('ok', false, 'already', true, 'order_id', f_order, 'order_no', f_no,
        'message', label || ' trim on job ' || coalesce(f_no, '?') || ' is already all cut');
    end if;
    insert into cut_scans (code, kind, how, access_order_id, door_order_id, part)
      values (coalesce(p_code, 'hand'), 'trim', how, f_order, (f_line->>'id')::int, f_part);
    have := have + 1;
    label := label || ' ' || case when f_part is null then 'trim' else cut_part_name(f_part) end;
  end if;

  update cut_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'kind', f_kind, 'part', f_part, 'order_id', f_order, 'order_no', f_no,
    'line', (f_line->>'id')::int, 'panel', (f_panel->>'id')::int, 'count', have, 'of', need,
    'message', label || ' on job ' || coalesce(f_no, '?') ||
      case when f_kind = 'trim' then ' (' || have || ' of ' || need || ')' else '' end || ' marked cut');
end $$;
revoke all on function public.cut_scan(text, integer, integer, integer, text) from public, anon;
grant execute on function public.cut_scan(text, integer, integer, integer, text) to authenticated;

-- the four argument scan (a page opened before this update) passes no piece
create or replace function public.cut_scan(p_code text, p_order integer default null, p_line integer default null, p_panel integer default null)
returns jsonb language sql security definer set search_path = public as $$
  select public.cut_scan(p_code, p_order, p_line, p_panel, null::text);
$$;
revoke all on function public.cut_scan(text, integer, integer, integer) from public, anon;
grant execute on function public.cut_scan(text, integer, integer, integer) to authenticated;

-- ---------- 3. which stickers were printed ------------------------------
create table if not exists public.cut_sticker_prints (
  id              bigserial primary key,
  access_order_id integer not null,
  code            text not null,          -- the barcode printed: 15372, 8598V ...
  printed_by      uuid default auth.uid(),
  printed_at      timestamptz not null default now()
);
create index if not exists cut_sticker_prints_order on public.cut_sticker_prints (access_order_id);

alter table public.cut_sticker_prints enable row level security;
drop policy if exists cut_sticker_prints_read on public.cut_sticker_prints;
create policy cut_sticker_prints_read on public.cut_sticker_prints for select to authenticated using (public.can_use_cutting());
revoke insert, update, delete on public.cut_sticker_prints from anon, authenticated;
grant select on public.cut_sticker_prints to authenticated;

create or replace function public.cut_stickers_printed(p_order integer, p_codes text[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  if not exists (select 1 from cut_orders where access_order_id = p_order) then
    return jsonb_build_object('ok', false, 'message', 'That order is not on the cut schedule');
  end if;
  insert into cut_sticker_prints (access_order_id, code)
    select p_order, left(btrim(c), 20) from unnest(coalesce(p_codes, '{}')) c where btrim(coalesce(c, '')) <> '';
  get diagnostics n = row_count;
  update cut_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'printed', n);
end $$;
revoke all on function public.cut_stickers_printed(integer, text[]) from public, anon;
grant execute on function public.cut_stickers_printed(integer, text[]) to authenticated;

-- old prints go with their orders, like the scans
delete from public.cut_sticker_prints where printed_at < now() - interval '120 days';

-- ---------- 4. build sheet header ----------------------------------------
alter table public.cut_orders add column if not exists info jsonb not null default '{}'::jsonb;

-- the same as sql/cutting.sql, and keeps the order's info as well
create or replace function public.cut_load(p_orders jsonb, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  if p_orders is null then
    update cut_state set last_seen = now() where id = 1;
    return jsonb_build_object('heartbeat', true);
  end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'cut_load needs p_from and p_to'; end if;
  delete from cut_orders where cut_date < p_from - 14 or cut_date between p_from and p_to;
  insert into cut_orders (access_order_id, order_no, client, cut_date, order_status, folder_found, lines, info, pulled_at)
  select (r->>'order_id')::int, r->>'order_no', r->>'client', (r->>'cut_date')::date, r->>'order_status',
         (r->>'folder_found')::boolean, coalesce(r->'lines', '[]'::jsonb),
         case when jsonb_typeof(r->'info') = 'object' then r->'info' else '{}'::jsonb end, now()
    from jsonb_array_elements(p_orders) r
  on conflict (access_order_id) do update set
    order_no = excluded.order_no, client = excluded.client, cut_date = excluded.cut_date,
    order_status = excluded.order_status, folder_found = excluded.folder_found,
    lines = excluded.lines, info = excluded.info, pulled_at = excluded.pulled_at;
  get diagnostics n = row_count;
  delete from cut_files f where not exists (select 1 from cut_orders o where o.access_order_id = f.access_order_id);
  delete from cut_scans s where scanned_at < now() - interval '120 days'
     and state in ('written','nothing','undone');
  update cut_state set revision = revision + 1, changed_at = now(), last_seen = now(),
                       window_from = p_from, window_to = p_to where id = 1;
  return jsonb_build_object('orders', n);
end $$;
revoke all on function public.cut_load(jsonb, date, date) from public, anon, authenticated;
grant execute on function public.cut_load(jsonb, date, date) to service_role;
