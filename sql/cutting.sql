-- =====================================================================
--  GIDC · Cutting screen (Tools 3.26, 18 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function and policy is created with
--  "if not exists" or "create or replace", or dropped first.
--
--  Andrew, 18 Dec 2026: a Cutting screen in the shop. It lists each day's
--  cut schedule, opens two orders at once (one on the CNC, one cut by hand),
--  lists every door, valance and bump stop to cut, largest first, shows the
--  drawing for each, and the barcode scanner marks things cut. A scan is
--  what tells Access the door is cut.
--
--  WHAT IS HERE
--    cut_orders        one row per Access order with a Schedule Cut Date in
--                      the server's window: the order and every door line
--                      and panel on it (jsonb), as the server read Access.
--    cut_files         the door drawing PDFs the server copied up from the
--                      job folders (Storage bucket cut-drawings).
--    cut_scans         every scan. A door sticker is the Access
--                      DoorOrderPanelID; the valance and bump stops of an
--                      opening share one sticker, the DoorOrderID, scanned
--                      once for each piece (three scans = valance and two
--                      bump stops). state: new, written (Access updated),
--                      nothing (no Access field: valance, bump stops, a
--                      line with doors still to cut), undo, undone, error.
--    cut_state         one row: revision and heartbeat, like the board.
--    can_use_cutting() who may: admin, user, manufacturing. A list of who
--                      MAY, so dealers and any role added later are shut out.
--    cut_scan()        the screen records a scan (or a tick by hand).
--    cut_scan_undo()   take back a scan; the server puts Access back.
--    cut_load(), cut_pending(), cut_report()   server only (service key, via
--                      the cutting-sync edge function).
--
--  The database is never Access. The server program reads Access, sends it
--  here, collects new scans, saves them to a file on the server, and only
--  then writes them into Access from the server's own disk (Andrew, 16 Dec:
--  never write into Access over the internet).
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
    create or replace function public.can_use_cutting()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and p.role in ('admin','user','manufacturing'));
    $b$ $f$, act);
end $$;
comment on function public.can_use_cutting is
  'Who may use the Cutting screen: admin, user (office) and manufacturing. '
  'An allowlist, so dealers, installers and any role added later are shut out.';
revoke all on function public.can_use_cutting() from public, anon;
grant execute on function public.can_use_cutting() to authenticated;

-- ---------- 2. tables -------------------------------------------------
create table if not exists public.cut_orders (
  access_order_id integer primary key,
  order_no        text,
  client          text,
  cut_date        date not null,
  order_status    text,
  folder_found    boolean,
  lines           jsonb not null default '[]'::jsonb,
  pulled_at       timestamptz not null default now()
);
create index if not exists cut_orders_day on public.cut_orders (cut_date);

create table if not exists public.cut_files (
  path            text primary key,              -- <order id>/<file name>
  access_order_id integer not null,
  opening         text not null,                 -- "1", "12A": the PDF's own name
  sha             text not null,
  bytes           integer,
  uploaded_at     timestamptz not null default now()
);
create index if not exists cut_files_order on public.cut_files (access_order_id);

create table if not exists public.cut_scans (
  id              bigserial primary key,
  code            text not null,
  kind            text not null,                 -- door or trim
  how             text not null default 'scan',  -- scan or hand (a tick on screen)
  access_order_id integer not null,
  door_order_id   integer not null,
  panel_id        integer,                       -- doors only
  scanned_by      uuid default auth.uid(),
  scanned_at      timestamptz not null default now(),
  state           text not null default 'new',
  note            text,
  old_status      integer,                       -- the Access status before, for undo
  written_at      timestamptz
);
alter table public.cut_scans drop constraint if exists cut_scans_kind_ok;
alter table public.cut_scans add constraint cut_scans_kind_ok check (kind in ('door','trim'));
alter table public.cut_scans drop constraint if exists cut_scans_state_ok;
alter table public.cut_scans add constraint cut_scans_state_ok
  check (state in ('new','written','nothing','undo','undone','error'));
create index if not exists cut_scans_order on public.cut_scans (access_order_id);
create index if not exists cut_scans_waiting on public.cut_scans (state) where state in ('new','undo');

create table if not exists public.cut_state (
  id          integer primary key default 1,
  revision    bigint not null default 0,
  changed_at  timestamptz,
  last_seen   timestamptz,
  window_from date,
  window_to   date
);
alter table public.cut_state drop constraint if exists cut_state_one;
alter table public.cut_state add constraint cut_state_one check (id = 1);
insert into public.cut_state (id) values (1) on conflict (id) do nothing;

-- ---------- 3. reading ------------------------------------------------
alter table public.cut_orders enable row level security;
alter table public.cut_files  enable row level security;
alter table public.cut_scans  enable row level security;
alter table public.cut_state  enable row level security;

drop policy if exists cut_orders_read on public.cut_orders;
drop policy if exists cut_files_read  on public.cut_files;
drop policy if exists cut_scans_read  on public.cut_scans;
drop policy if exists cut_state_read  on public.cut_state;
create policy cut_orders_read on public.cut_orders for select to authenticated using (public.can_use_cutting());
create policy cut_files_read  on public.cut_files  for select to authenticated using (public.can_use_cutting());
create policy cut_scans_read  on public.cut_scans  for select to authenticated using (public.can_use_cutting());
create policy cut_state_read  on public.cut_state  for select to authenticated using (public.can_use_cutting());
-- nobody writes these tables directly: only the functions below
revoke insert, update, delete on public.cut_orders, public.cut_files, public.cut_scans, public.cut_state from anon, authenticated;
grant select on public.cut_orders, public.cut_files, public.cut_scans, public.cut_state to authenticated;

-- the drawings: a private bucket, read by the same people
insert into storage.buckets (id, name, public) values ('cut-drawings', 'cut-drawings', false)
  on conflict (id) do nothing;
drop policy if exists cut_drawings_read on storage.objects;
create policy cut_drawings_read on storage.objects for select to authenticated
  using (bucket_id = 'cut-drawings' and public.can_use_cutting());

-- ---------- 4. a scan from the screen ----------------------------------
-- p_code: what the scanner typed. p_order / p_line / p_panel: a tick by hand
-- on the screen names the item instead (p_code is then ignored).
-- Returns { ok, kind, order_id, order_no, line, panel, count, of, message }.
create or replace function public.cut_scan(
  p_code text, p_order integer default null, p_line integer default null, p_panel integer default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  n bigint; o record; l jsonb; p jsonb; hits int := 0;
  f_order int; f_no text; f_line jsonb; f_panel jsonb; f_kind text;
  have int; need int; label text; how text := 'scan';
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;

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
      f_kind := 'door';
    else
      f_kind := 'trim';
    end if;
    hits := 1;
  else
    -- what a scanner sends: digits, maybe with spaces, a star or a newline round them
    if coalesce(btrim(p_code), '') !~ '^\D{0,3}\d{1,9}\D{0,3}$' then
      return jsonb_build_object('ok', false, 'message', 'That is not a sticker number: ' || left(coalesce(p_code, ''), 40));
    end if;
    n := regexp_replace(p_code, '\D', '', 'g')::bigint;
    -- a door sticker: the panel id, on any order on the schedule
    for o in select * from cut_orders loop
      for l in select x from jsonb_array_elements(o.lines) x loop
        for p in select y from jsonb_array_elements(l->'panels') y loop
          if (p->>'id')::bigint = n then
            hits := hits + 1; f_order := o.access_order_id; f_no := o.order_no; f_line := l; f_panel := p; f_kind := 'door';
          end if;
        end loop;
        -- a valance or bump stop sticker: the door line id
        if (l->>'id')::bigint = n and (coalesce((l->>'valance')::numeric, 0) > 0 or coalesce((l->>'bump_stops')::boolean, false)) then
          hits := hits + 1; f_order := o.access_order_id; f_no := o.order_no; f_line := l; f_panel := null; f_kind := 'trim';
        end if;
      end loop;
    end loop;
    if hits = 0 then
      return jsonb_build_object('ok', false, 'message', 'Sticker ' || n || ' is not on any order on the cut schedule');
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
    need := (case when coalesce((f_line->>'valance')::numeric, 0) > 0 then 1 else 0 end)
          + (case when coalesce((f_line->>'bump_stops')::boolean, false) then 2 else 0 end);
    if need = 0 then need := 1; end if;
    select count(*) into have from cut_scans
     where kind = 'trim' and door_order_id = (f_line->>'id')::int and state not in ('undone','undo','error');
    if have >= need then
      return jsonb_build_object('ok', false, 'already', true, 'order_id', f_order, 'order_no', f_no,
        'message', label || ' valance and bump stops on job ' || coalesce(f_no, '?') || ' are already all cut');
    end if;
    insert into cut_scans (code, kind, how, access_order_id, door_order_id)
      values (coalesce(p_code, 'hand'), 'trim', how, f_order, (f_line->>'id')::int);
    have := have + 1;
    label := label || ' valance and bump stops';
  end if;

  update cut_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'kind', f_kind, 'order_id', f_order, 'order_no', f_no,
    'line', (f_line->>'id')::int, 'panel', (f_panel->>'id')::int, 'count', have, 'of', need,
    'message', label || ' on job ' || coalesce(f_no, '?') ||
      case when f_kind = 'trim' then ' (' || have || ' of ' || need || ')' else '' end || ' marked cut');
end $$;
revoke all on function public.cut_scan(text, integer, integer, integer) from public, anon;
grant execute on function public.cut_scan(text, integer, integer, integer) to authenticated;

-- take back the newest live scan of a door or of a line's trim
create or replace function public.cut_scan_undo(p_scan bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s cut_scans;
begin
  if not public.can_use_cutting() then raise exception 'Not allowed'; end if;
  select * into s from cut_scans where id = p_scan;
  if not found then return jsonb_build_object('ok', false, 'message', 'No such scan'); end if;
  if s.state in ('undo','undone') then return jsonb_build_object('ok', true, 'message', 'Already taken back'); end if;
  -- not yet seen by the server: nothing to put back in Access
  update cut_scans set state = case when s.state = 'new' then 'undone' else 'undo' end, note = 'taken back on the screen'
   where id = p_scan;
  update cut_state set revision = revision + 1, changed_at = now() where id = 1;
  return jsonb_build_object('ok', true, 'message', 'Taken back');
end $$;
revoke all on function public.cut_scan_undo(bigint) from public, anon;
grant execute on function public.cut_scan_undo(bigint) to authenticated;

-- ---------- 5. the server's side (service key only) ---------------------
-- p_orders null = heartbeat. Otherwise every order with a cut date from p_from
-- to p_to is replaced, all or nothing; orders older than two weeks before
-- p_from go, and so do their files and finished scans.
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
  insert into cut_orders (access_order_id, order_no, client, cut_date, order_status, folder_found, lines, pulled_at)
  select (r->>'order_id')::int, r->>'order_no', r->>'client', (r->>'cut_date')::date, r->>'order_status',
         (r->>'folder_found')::boolean, coalesce(r->'lines', '[]'::jsonb), now()
    from jsonb_array_elements(p_orders) r
  on conflict (access_order_id) do update set
    order_no = excluded.order_no, client = excluded.client, cut_date = excluded.cut_date,
    order_status = excluded.order_status, folder_found = excluded.folder_found,
    lines = excluded.lines, pulled_at = excluded.pulled_at;
  get diagnostics n = row_count;
  delete from cut_files f where not exists (select 1 from cut_orders o where o.access_order_id = f.access_order_id);
  delete from cut_scans s where scanned_at < now() - interval '120 days'
     and state in ('written','nothing','undone');
  update cut_state set revision = revision + 1, changed_at = now(), last_seen = now(),
                       window_from = p_from, window_to = p_to where id = 1;
  return jsonb_build_object('orders', n);
end $$;

-- scans the server has to deal with, oldest first, with what it needs to know:
-- whether every door on the line is now cut (then the line goes to Cut in Access)
create or replace function public.cut_pending()
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by x->>'id'), '[]'::jsonb) from (
    select jsonb_build_object(
      'id', s.id, 'kind', s.kind, 'state', s.state, 'order_id', s.access_order_id,
      'line', s.door_order_id, 'panel', s.panel_id, 'old_status', s.old_status,
      'line_panels', (select jsonb_array_length(l->'panels') from cut_orders o, jsonb_array_elements(o.lines) l
                       where o.access_order_id = s.access_order_id and (l->>'id')::int = s.door_order_id limit 1),
      'line_cut', (select count(distinct c.panel_id) from cut_scans c
                    where c.kind = 'door' and c.door_order_id = s.door_order_id
                      and c.state in ('new','written','nothing')),
      -- what Access said before this screen set the line to Cut, for undo
      'line_old_status', (select c.old_status from cut_scans c
                           where c.kind = 'door' and c.door_order_id = s.door_order_id
                             and c.state = 'written' and c.old_status is not null
                           order by c.id desc limit 1)) x
      from cut_scans s where s.state in ('new','undo') order by s.id limit 200) q;
$$;

-- p_results: [{ id, state: written|nothing|undone|error, note, old_status }]
create or replace function public.cut_report(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  update cut_scans s set state = r->>'state', note = left(r->>'note', 300),
         old_status = coalesce(nullif(r->>'old_status','')::int, s.old_status), written_at = now()
    from jsonb_array_elements(coalesce(p_results, '[]'::jsonb)) r
   where s.id = (r->>'id')::bigint and r->>'state' in ('written','nothing','undone','error');
  get diagnostics n = row_count;
  if n > 0 then update cut_state set revision = revision + 1, changed_at = now() where id = 1; end if;
  return jsonb_build_object('reported', n);
end $$;

create or replace function public.cut_file_saved(p_path text, p_order integer, p_opening text, p_sha text, p_bytes integer)
returns void language sql security definer set search_path = public as $$
  insert into cut_files (path, access_order_id, opening, sha, bytes, uploaded_at)
  values (p_path, p_order, p_opening, p_sha, p_bytes, now())
  on conflict (path) do update set access_order_id = excluded.access_order_id, opening = excluded.opening,
    sha = excluded.sha, bytes = excluded.bytes, uploaded_at = now();
  update cut_state set revision = revision + 1, changed_at = now() where id = 1;
$$;

do $$
declare f text;
begin
  foreach f in array array['cut_load(jsonb, date, date)', 'cut_pending()', 'cut_report(jsonb)',
                           'cut_file_saved(text, integer, text, text, integer)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    begin execute 'grant execute on function public.' || f || ' to service_role';
    exception when undefined_object then null; end;
  end loop;
end $$;

notify pgrst, 'reload schema';
