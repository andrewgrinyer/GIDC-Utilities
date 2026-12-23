-- =====================================================================
--  GIDC · Production Board (Tools 3.18, 14 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function and policy is created with
--  "if not exists" or "create or replace", or dropped first.
--
--  Andrew, 14 Dec 2026: the paper Cut, Prime, Paint and Packaging
--  schedules on the shop board become a live TV page on the tools site,
--  with the installation schedule by truck beside them.
--
--  WHAT IS HERE
--    production_board_lines     one line per step, day, Access order and
--                               paint colour, as the paper schedules group
--                               them: panels, doors, and how many of those
--                               doors have reached the step (9/12 CUT).
--    production_board_installs  one line per truck appointment (install or
--                               revisit) from Access Appointments.
--    production_board_state     one row: a revision number that goes up
--                               whenever anything changes, and when the
--                               server last looked. The TV checks this every
--                               few seconds and reloads only when it moves.
--    production_board_load()    the only way in. Called by the
--                               production-board-sync edge function with the
--                               service key, from the server program that
--                               reads Access every 20 seconds.
--    can_see_production_board() who may look: everybody who works here
--                               (admin, user, sales, manufacturing,
--                               installer). A list of who MAY, so dealers and
--                               any role added later are shut out.
-- =====================================================================

-- ---------- 1. who may look -------------------------------------------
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
    create or replace function public.can_see_production_board()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and p.role in ('admin','user','sales','manufacturing','installer','board'));
    $b$ $f$, act);
end $$;

comment on function public.can_see_production_board is
  'Who may see the production board TV page: everybody who works here. '
  'An allowlist of roles, so dealers and any role invented later are shut out.';
revoke all on function public.can_see_production_board() from public, anon;
grant execute on function public.can_see_production_board() to authenticated;

-- ---------- 2. tables -------------------------------------------------
create table if not exists public.production_board_lines (
  line_key        text primary key,          -- step|order|colour
  step            text not null,
  day             date not null,
  access_order_id integer not null,
  order_no        text,
  client          text,
  sales_date      date,
  colour          text,
  colour_code     text,
  panels          integer not null default 0,
  doors           numeric(8,1) not null default 0,
  doors_done      numeric(8,1) not null default 0,
  pulled_at       timestamptz not null default now()
);
alter table public.production_board_lines drop constraint if exists production_board_lines_step_ok;
alter table public.production_board_lines add constraint production_board_lines_step_ok
  check (step in ('cut','prime','paint','package'));
create index if not exists production_board_lines_day on public.production_board_lines (day);
-- Board 1.2 (Andrew 14 Dec): the Access order status on every order.
alter table public.production_board_lines add column if not exists order_status text;
-- Board 1.7 (Andrew 15 Dec): an order with an install booked whose doors are
-- not all Ready for Install shows its status in red (priority).
alter table public.production_board_lines add column if not exists install_date date;
alter table public.production_board_lines add column if not exists order_doors numeric(8,1);
alter table public.production_board_lines add column if not exists doors_ready numeric(8,1);

create table if not exists public.production_board_installs (
  appt_id         integer primary key,       -- Access Appointments.ApptID
  truck           text not null,             -- GMC 1, GMC 2, Ford, Muffin
  kind            text,                      -- Install or Revisit
  starts_at       timestamp not null,        -- shop time, as Access has it
  minutes         integer,
  access_order_id integer,
  order_no        text,
  client          text,
  town            text,
  what            text,                      -- the appointment's short note
  team            text,                      -- installers on the appointment
  doors           numeric(8,1),
  pulled_at       timestamptz not null default now()
);
create index if not exists production_board_installs_day on public.production_board_installs (starts_at);
alter table public.production_board_installs add column if not exists order_status text;
alter table public.production_board_installs add column if not exists doors_ready numeric(8,1);
alter table public.production_board_installs add column if not exists order_doors numeric(8,1);

create table if not exists public.production_board_state (
  id          integer primary key default 1,
  revision    bigint not null default 0,
  changed_at  timestamptz,
  last_seen   timestamptz,
  window_from date,
  window_to   date,
  trucks      jsonb
);
alter table public.production_board_state drop constraint if exists production_board_state_one;
alter table public.production_board_state add constraint production_board_state_one check (id = 1);
insert into public.production_board_state (id) values (1) on conflict (id) do nothing;

-- ---------- 3. the loader -------------------------------------------------
-- p_lines / p_installs null = a heartbeat: nothing changed, only last_seen
-- moves. Otherwise everything from p_from to p_to is replaced, all or
-- nothing, and anything older than a week before p_from is cleared away.
create or replace function public.production_board_load(
  p_lines jsonb, p_installs jsonb, p_from date, p_to date, p_trucks jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare nl int := 0; ni int := 0;
begin
  if p_lines is null and p_installs is null then
    update production_board_state set last_seen = now() where id = 1;
    return jsonb_build_object('heartbeat', true);
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'production_board_load needs p_from and p_to';
  end if;

  delete from production_board_lines where day < p_from - 7 or day between p_from and p_to;
  insert into production_board_lines
    (line_key, step, day, access_order_id, order_no, client, sales_date, colour, colour_code,
     panels, doors, doors_done, order_status, install_date, order_doors, doors_ready, pulled_at)
  select r->>'line_key', r->>'step', (r->>'day')::date, (r->>'order_id')::int,
         r->>'order_no', r->>'client', nullif(r->>'sales_date','')::date,
         r->>'colour', r->>'colour_code',
         coalesce((r->>'panels')::int, 0), coalesce((r->>'doors')::numeric, 0),
         coalesce((r->>'doors_done')::numeric, 0), r->>'order_status',
         nullif(r->>'install_date','')::date, nullif(r->>'order_doors','')::numeric,
         nullif(r->>'doors_ready','')::numeric, now()
    from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) r
     on conflict (line_key) do update set
       step = excluded.step, day = excluded.day, access_order_id = excluded.access_order_id,
       order_no = excluded.order_no, client = excluded.client, sales_date = excluded.sales_date,
       colour = excluded.colour, colour_code = excluded.colour_code, panels = excluded.panels,
       doors = excluded.doors, doors_done = excluded.doors_done, order_status = excluded.order_status,
       install_date = excluded.install_date, order_doors = excluded.order_doors,
       doors_ready = excluded.doors_ready, pulled_at = excluded.pulled_at;
  get diagnostics nl = row_count;

  delete from production_board_installs
   where starts_at < (p_from - 7)::timestamp
      or (starts_at >= p_from::timestamp and starts_at < (p_to + 1)::timestamp);
  insert into production_board_installs
    (appt_id, truck, kind, starts_at, minutes, access_order_id, order_no, client, town, what, team, doors, order_status, doors_ready, order_doors, pulled_at)
  select (r->>'appt_id')::int, r->>'truck', r->>'kind', (r->>'starts_at')::timestamp,
         nullif(r->>'minutes','')::int, nullif(r->>'order_id','')::int, r->>'order_no',
         r->>'client', r->>'town', r->>'what', r->>'team', nullif(r->>'doors','')::numeric,
         r->>'order_status', nullif(r->>'doors_ready','')::numeric,
         nullif(r->>'order_doors','')::numeric, now()
    from jsonb_array_elements(coalesce(p_installs, '[]'::jsonb)) r
     on conflict (appt_id) do update set
       truck = excluded.truck, kind = excluded.kind, starts_at = excluded.starts_at,
       minutes = excluded.minutes, access_order_id = excluded.access_order_id,
       order_no = excluded.order_no, client = excluded.client, town = excluded.town,
       what = excluded.what, team = excluded.team, doors = excluded.doors,
       order_status = excluded.order_status, doors_ready = excluded.doors_ready,
       order_doors = excluded.order_doors, pulled_at = excluded.pulled_at;
  get diagnostics ni = row_count;

  update production_board_state
     set revision = revision + 1, changed_at = now(), last_seen = now(),
         window_from = p_from, window_to = p_to,
         trucks = coalesce(p_trucks, trucks)
   where id = 1;
  return jsonb_build_object('lines', nl, 'installs', ni);
end $$;

revoke all on function public.production_board_load(jsonb, jsonb, date, date, jsonb) from public, anon, authenticated;
do $$ begin
  execute 'grant execute on function public.production_board_load(jsonb, jsonb, date, date, jsonb) to service_role';
exception when undefined_object then null; end $$;

-- ---------- 4. who may read -----------------------------------------------
alter table public.production_board_lines    enable row level security;
alter table public.production_board_installs enable row level security;
alter table public.production_board_state    enable row level security;

drop policy if exists production_board_lines_read    on public.production_board_lines;
drop policy if exists production_board_installs_read on public.production_board_installs;
drop policy if exists production_board_state_read    on public.production_board_state;
create policy production_board_lines_read on public.production_board_lines
  for select to authenticated using (public.can_see_production_board());
create policy production_board_installs_read on public.production_board_installs
  for select to authenticated using (public.can_see_production_board());
create policy production_board_state_read on public.production_board_state
  for select to authenticated using (public.can_see_production_board());

revoke all on public.production_board_lines, public.production_board_installs,
              public.production_board_state from anon;
grant select on public.production_board_lines, public.production_board_installs,
                public.production_board_state to authenticated;

-- ---------- 5. check ------------------------------------------------------
select 'production board ready' as result,
       (select revision from public.production_board_state where id = 1) as revision,
       (select last_seen from public.production_board_state where id = 1) as server_last_seen,
       (select count(*) from public.production_board_lines) as lines,
       (select count(*) from public.production_board_installs) as installs;
