-- =====================================================================
--  GIDC · Installer App (Tools 3.113, 23 Dec 2026)
--
--  SAFE TO RUN TWICE. Every table, function, policy and bucket is made
--  with "if not exists", "create or replace", "on conflict do nothing",
--  or dropped first.
--
--  Andrew, 22 and 23 Dec 2026: an installer app. The day's jobs come from
--  the calendar of the truck the installer confirms on the morning
--  checklist (GMC 1, GMC 2, Ford, Muffin: Access Appointments, the same
--  calendars the Production Board reads). A Leave By time with traffic,
--  the drive and a Finish By time between jobs, a daily start checklist
--  with a quick vehicle check, a loading list where every item is scanned
--  onto the truck (doors only for now), install layouts, photos of both
--  sides of every door to CompanyCam, a full sign off on screen, a running
--  late alert to the office, truck positions from Titan GPS, and an
--  automatic On Our Way email to the customer with live tracking.
--
--  NOTHING HERE WRITES ACCESS. The server program gidc-installer-sync.ps1
--  only READS Access and sends the appointments here.
--
--  WHAT IS HERE
--    can_use_installer()       admin, user, installer. The app itself.
--    can_see_install_office()  admin, user. The office view: every truck.
--    install_jobs              one row per truck appointment, with the
--                              customer's address, phone and email (the
--                              Production Board copy has none of those, on
--                              purpose, so this is a table of its own that
--                              only the two helpers above may read).
--    install_trucks            the four trucks, their Titan unit, and the
--                              last position Titan gave.
--    install_days              who drove which truck on which day, and
--                              their morning checklist.
--    install_loads             every scan onto the truck.
--    install_events            on the way, arrived, finished, running late,
--                              checklist problem, leaving short.
--    install_photos            which door sides are in CompanyCam.
--    install_signoffs          the customer's sign off, and Paid In Full,
--                              which the Thank You email waits on.
--    install_tracking          the customer's private tracking links.
--    install_eta_cache         drive times, so the map service is asked
--                              once every few minutes, not on every look.
--    install_jobs_load()       the only way the server's rows come in.
-- =====================================================================

-- ---------- 1. who may ------------------------------------------------
-- Roles are an allowlist: dealers and any role added later are shut out.
do $$
declare act text := '';
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'profiles' and column_name = 'active')
  then act := 'and coalesce(p.active, true)';
  end if;
  execute format($f$
    create or replace function public.can_use_installer()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and p.role in ('admin','user','installer'));
    $b$ $f$, act);
  execute format($f$
    create or replace function public.can_see_install_office()
    returns boolean language sql stable security definer set search_path = public as $b$
      select exists (select 1 from public.profiles p
                      where p.id = auth.uid() %s
                        and p.role in ('admin','user'));
    $b$ $f$, act);
end $$;
revoke all on function public.can_use_installer() from public, anon;
revoke all on function public.can_see_install_office() from public, anon;
grant execute on function public.can_use_installer() to authenticated;
grant execute on function public.can_see_install_office() to authenticated;

-- Andrew 23 Dec: a manager view. can_manage_installs() = admins, or anyone
-- with the Install Manager tick (profiles.install_manager, set by an admin).
alter table public.profiles add column if not exists install_manager boolean not null default false;
create or replace function public.can_manage_installs()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and coalesce(p.active, true)
                    and (p.role = 'admin' or (p.install_manager and p.role in ('admin','user','installer'))));
$$;
revoke all on function public.can_manage_installs() from public, anon;
grant execute on function public.can_manage_installs() to authenticated;

-- only an administrator ticks or unticks it (the SQL editor has no auth.uid() and may)
create or replace function public.profiles_install_manager_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if ((tg_op = 'INSERT' and new.install_manager)
      or (tg_op = 'UPDATE' and new.install_manager is distinct from old.install_manager))
     and auth.uid() is not null and not public.is_admin() then
    raise exception 'Only an administrator can change Install Manager';
  end if;
  return new;
end $$;
drop trigger if exists profiles_install_manager_guard_trg on public.profiles;
create trigger profiles_install_manager_guard_trg
  before insert or update on public.profiles
  for each row execute function public.profiles_install_manager_guard();

-- The People screen reads portal_users: the tick is added to the view as it
-- stands now (whatever columns and options the other files gave it). The
-- other files that rebuild the view keep the column when it is there.
do $$
declare def text; opts text[];
begin
  select c.reloptions, pg_get_viewdef(c.oid) into opts, def from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relname = 'portal_users' and c.relkind = 'v';
  if def is null or def ~ 'install_manager' then return; end if;
  def := regexp_replace(rtrim(def, E'; \n'), E'\\s+FROM\\s', E',\n    p.install_manager\n   FROM ', '');
  execute 'drop view public.portal_users';
  execute format('create view public.portal_users %s as %s',
                 case when opts is null then '' else 'with (' || array_to_string(opts, ', ') || ')' end, def);
  execute 'grant select on public.portal_users to authenticated';
end $$;

-- While a manager is Viewing As a truck, or Practising, the server refuses
-- every write from that login (here and in the installer edge function):
-- nothing is saved, nothing is emailed, nothing goes to CompanyCam.
create table if not exists public.install_modes (
  user_id uuid primary key,
  mode    text not null check (mode in ('view', 'practice')),
  since   timestamptz not null default now()
);
alter table public.install_modes enable row level security;
create or replace function public.install_in_mode()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.install_modes where user_id = auth.uid());
$$;
revoke all on function public.install_in_mode() from public, anon;
grant execute on function public.install_in_mode() to authenticated;

-- ---------- 2. tables -------------------------------------------------
create table if not exists public.install_jobs (
  appt_id         integer primary key,       -- Access Appointments.ApptID
  day             date not null,
  starts_at       timestamp not null,        -- shop time, as Access has it
  minutes         integer,
  truck           text not null,             -- GMC 1, GMC 2, Ford, Muffin
  kind            text,                      -- Install or Revisit
  access_order_id integer,
  order_no        text,
  client          text,
  first_name      text,
  last_name       text,
  address         text,
  city            text,
  postal          text,
  phone           text,
  email           text,
  notes           text,                      -- the appointment's note
  team            text,                      -- installers on the appointment
  doors           numeric(8,1),
  order_status    text,
  pulled_at       timestamptz not null default now()
);
create index if not exists install_jobs_day on public.install_jobs (day, truck, starts_at);
-- Andrew 24 Dec, Phase 1 jamb installs: the office books them by hand in
-- Access (usually as a Revisit) with the note starting "[Phase 1 Jambs]".
-- Forgiving of typing: any case, brackets or not, "1" or "One", "Jamb" or
-- "Jambs" ("Phase 1 Jamb", "(phase one jambs)", "Phase1-Jambs" all count).
-- phase = 'jambs' makes the app a jambs only job. It is worked out from the
-- note, so it is dropped and made again here (nothing is lost).
alter table public.install_jobs drop column if exists phase;
alter table public.install_jobs add column phase text
  generated always as (case when notes ~* '^\s*[\[(]?\s*phase\s*(1|one)\s*[-:]?\s*jambs?' then 'jambs' end) stored;

create table if not exists public.install_trucks (
  truck        text primary key,
  titan_unit   text,                          -- the unit name or id in Titan
  sort         integer not null default 0,
  lat          double precision,
  lng          double precision,
  speed_kmh    numeric(6,1),
  heading      numeric(5,1),
  located_at   timestamptz,                   -- when the truck was there
  polled_at    timestamptz,                   -- when we last asked Titan
  sample       boolean not null default false, -- true = made up, no Titan key yet
  share_url    text                            -- Titan's own live tracking link for this truck, if they give one
);
alter table public.install_trucks add column if not exists share_url text;
-- Andrew 23 Dec: the odometer fills in from Titan (odometerKm on the same poll)
alter table public.install_trucks add column if not exists odometer_km numeric;
alter table public.install_trucks add column if not exists odometer_at timestamptz;
insert into public.install_trucks (truck, sort) values
  ('GMC 1', 1), ('GMC 2', 2), ('Ford', 3), ('Muffin', 4)
  on conflict (truck) do nothing;
-- Titan unit names (Titan check 23 Dec 2026): GMC 1 and GMC 2 have the same
-- names in Titan. Andrew 23 Dec: "the ford is used for isuzu", so the Ford
-- calendar is the truck Titan calls Isuzu. Only filled when still empty,
-- so a unit an admin sets on the Installs Today screen is kept.
update public.install_trucks set titan_unit = 'GMC 1' where truck = 'GMC 1' and titan_unit is null;
update public.install_trucks set titan_unit = 'GMC 2' where truck = 'GMC 2' and titan_unit is null;
update public.install_trucks set titan_unit = 'Isuzu' where truck = 'Ford' and titan_unit is null;
update public.install_trucks set titan_unit = 'Service Van' where truck = 'Muffin' and titan_unit is null;   -- Andrew 23 Dec: Muffin is the Service Van

create table if not exists public.install_days (
  id             bigserial primary key,
  day            date not null,
  installer      uuid not null,
  installer_name text,
  truck          text not null references public.install_trucks (truck),
  checklist      jsonb not null default '{}'::jsonb,
  problems       text,
  odometer       integer,
  confirmed_at   timestamptz,                 -- null = truck picked, checklist not done
  updated_at     timestamptz not null default now(),
  unique (day, installer)
);

-- Andrew 23 Dec: a truck change never touches Access. install_days.truck is
-- the truck they are DRIVING (its GPS, its inspection); the jobs stay the
-- installs they were invited to, whatever calendar those are booked in.
alter table public.install_days add column if not exists switched_from text;
alter table public.install_days add column if not exists switched_at timestamptz;
-- the steps ticked on each job (the app kept them on the phone only), so the
-- manager view can show what has been checked off and when
alter table public.install_days add column if not exists progress jsonb not null default '{}'::jsonb;
alter table public.install_days add column if not exists progress_at timestamptz;

create table if not exists public.install_loads (
  id          bigserial primary key,
  day         date not null,
  truck       text not null,
  appt_id     integer not null,
  item        text not null,                  -- pick line_key, panel:<DoorOrderPanelID>, trim:<DoorOrderID><L|R|V|F>
  qty         integer not null default 1,
  code        text,                           -- what was scanned
  who         uuid,
  who_name    text,
  at          timestamptz not null default now()
);
create index if not exists install_loads_day on public.install_loads (day, truck);

create table if not exists public.install_events (
  id          bigserial primary key,
  appt_id     integer,
  day         date not null,
  truck       text,
  kind        text not null,
  detail      jsonb not null default '{}'::jsonb,
  who         uuid,
  who_name    text,
  at          timestamptz not null default now(),
  emailed_at  timestamptz,
  handled_at  timestamptz,                    -- office: customer told
  handled_by  text
);
alter table public.install_events drop constraint if exists install_events_kind_ok;
alter table public.install_events add constraint install_events_kind_ok check (kind in
  ('on_way','arrived','arrival_check','started','done','late','checklist_problem','leaving_short','note','truck_change','no_jobs'));
create index if not exists install_events_day on public.install_events (day, truck);

create table if not exists public.install_photos (
  appt_id     integer not null,
  door_no     text not null,
  side        text not null check (side in ('outside','inside')),
  cc_photo_id text,
  cc_project  text,
  who         uuid,
  at          timestamptz not null default now(),
  primary key (appt_id, door_no, side)
);
-- Andrew 24 Dec: arrival checklist photos of existing damage (side 'damage', door_no D1, D2...)
alter table public.install_photos drop constraint if exists install_photos_side_check;
alter table public.install_photos add constraint install_photos_side_check check (side in ('outside','inside','damage'));

create table if not exists public.install_signoffs (
  appt_id          integer primary key,
  signed_name      text not null,
  ticks            jsonb not null default '{}'::jsonb,
  needs_attention  text,
  signature_path   text,
  payment_method   text,
  amount_collected numeric(10,2),
  paid_in_full     boolean not null default false,  -- the Thank You email waits on this
  signed_at        timestamptz not null default now(),
  who              uuid,
  who_name         text
);

-- Andrew 23 Dec: the social media photo permission at the final sign off,
-- worded as the Quotation Utility's contract tick. Unticked = No.
alter table public.install_signoffs add column if not exists photos_ok boolean not null default false;
-- Andrew 24 Dec: "E-transfer should requested proof of sending": the photo
-- or screenshot, in the private install-signoffs bucket.
alter table public.install_signoffs add column if not exists payment_proof_path text;

create table if not exists public.install_tracking (
  token       text primary key,
  appt_id     integer not null,
  truck       text not null,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  emailed_to  text,
  ended_at    timestamptz
);
create index if not exists install_tracking_appt on public.install_tracking (appt_id);

create table if not exists public.install_eta_cache (
  key          text primary key,
  seconds      integer,
  meters       integer,
  traffic      boolean,
  computed_at  timestamptz not null default now()
);

-- ---------- 3. nobody reads the tables straight -----------------------
-- Everything goes through the functions below, which check the helpers.
alter table public.install_jobs      enable row level security;
alter table public.install_trucks    enable row level security;
alter table public.install_days      enable row level security;
alter table public.install_loads     enable row level security;
alter table public.install_events    enable row level security;
alter table public.install_photos    enable row level security;
alter table public.install_signoffs  enable row level security;
alter table public.install_tracking  enable row level security;
alter table public.install_eta_cache enable row level security;

-- ---------- 4. the server's rows ---------------------------------------
-- p_jobs null = a heartbeat. Otherwise everything from p_from to p_to is
-- replaced, all or nothing, and rows older than 30 days are cleared away.
create or replace function public.install_jobs_load(p_jobs jsonb, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  if p_jobs is null then return jsonb_build_object('heartbeat', true); end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'install_jobs_load needs p_from and p_to';
  end if;
  delete from install_jobs where day < current_date - 30 or day between p_from and p_to;
  insert into install_jobs (appt_id, day, starts_at, minutes, truck, kind, access_order_id, order_no,
      client, first_name, last_name, address, city, postal, phone, email, notes, team, doors, order_status, pulled_at)
  select (r->>'appt_id')::int, (r->>'starts_at')::timestamp::date, (r->>'starts_at')::timestamp,
         nullif(r->>'minutes','')::int, r->>'truck', r->>'kind', nullif(r->>'order_id','')::int,
         r->>'order_no', r->>'client', r->>'first_name', r->>'last_name', r->>'address', r->>'city',
         r->>'postal', r->>'phone', r->>'email', r->>'notes', r->>'team',
         nullif(r->>'doors','')::numeric, r->>'order_status', now()
    from jsonb_array_elements(p_jobs) r
   where (r->>'starts_at')::timestamp::date between p_from and p_to
      on conflict (appt_id) do update set
        day = excluded.day, starts_at = excluded.starts_at, minutes = excluded.minutes,
        truck = excluded.truck, kind = excluded.kind, access_order_id = excluded.access_order_id,
        order_no = excluded.order_no, client = excluded.client, first_name = excluded.first_name,
        last_name = excluded.last_name, address = excluded.address, city = excluded.city,
        postal = excluded.postal, phone = excluded.phone, email = excluded.email, notes = excluded.notes,
        team = excluded.team, doors = excluded.doors, order_status = excluded.order_status,
        pulled_at = excluded.pulled_at;
  get diagnostics n = row_count;
  return jsonb_build_object('jobs', n);
end $$;
revoke all on function public.install_jobs_load(jsonb, date, date) from public, anon, authenticated;
do $$ begin
  execute 'grant execute on function public.install_jobs_load(jsonb, date, date) to service_role';
exception when undefined_object then null; end $$;

-- ---------- 5. the installer's day -------------------------------------
-- The truck this person is in today: what they confirmed, else the truck
-- whose appointments name them in the team, else none.
-- Andrew 23 Dec: "which truck displays on each installer app needs to pull
-- from who was invited to that install". The people invited to an
-- appointment in Access are its ApptTeamMembers. A sign in is invited when
-- its whole profile name is in that list. Its first name alone counts only
-- when it is a whole word there ("Dan" never matches "Daniel"), appears
-- once in that list, and nobody else in People has the same first name.
create or replace function public.install_invited(p_team text, p_name text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare nm text := lower(trim(coalesce(p_name, ''))); fn text; team text := lower(coalesce(p_team, ''));
begin
  if nm = '' or team = '' then return false; end if;
  if position(nm in team) > 0 then return true; end if;
  fn := regexp_replace(split_part(nm, ' ', 1), '[^a-z]', '', 'g');
  if length(fn) < 2 then return false; end if;
  if (select count(*) from regexp_matches(team, '(^|[^a-z])' || fn || '($|[^a-z])', 'g')) <> 1 then return false; end if;
  return not exists (select 1 from profiles p
                      where lower(trim(coalesce(p.name, ''))) <> nm
                        and regexp_replace(split_part(lower(trim(coalesce(p.name, ''))), ' ', 1), '[^a-z]', '', 'g') = fn);
end $$;

-- The truck for today: the one they already confirmed, else the truck
-- with the most installs they are invited to (ties: earliest start).
create or replace function public.installer_suggest_truck_for(p_day date, p_uid uuid)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(
    (select d.truck from install_days d where d.day = p_day and d.installer = p_uid),
    (select j.truck from install_jobs j, profiles p
      where p.id = p_uid and j.day = p_day and install_invited(j.team, p.name)
      group by j.truck order by count(*) desc, min(j.starts_at), j.truck limit 1));
$$;
revoke all on function public.installer_suggest_truck_for(date, uuid) from public, anon, authenticated;
create or replace function public.installer_suggest_truck(p_day date)
returns text language sql stable security definer set search_path = public as $$
  select public.installer_suggest_truck_for(p_day, auth.uid());
$$;
revoke all on function public.install_invited(text, text) from public, anon;
revoke all on function public.installer_suggest_truck(date) from public, anon;
grant execute on function public.installer_suggest_truck(date) to authenticated;

-- Andrew 23 Dec: the toolbox safety meeting is once a week, on Monday. Who
-- missed Monday (off, or no Monday shift) does it on their first working day
-- that week. This gives the meeting already held this week (an earlier
-- locked day, Monday to Sunday, with names ticked), or null if it is due.
create or replace function public.install_toolbox_week(p_day date, p_uid uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('day', d.day, 'at', d.confirmed_at, 'truck', d.truck,
           'crew', (select coalesce(jsonb_agg(c->>'name'), '[]') from jsonb_array_elements(d.checklist->'toolbox'->'crew') c))
    from install_days d
   where d.installer = p_uid and d.day < p_day and d.day >= date_trunc('week', p_day)::date
     and d.confirmed_at is not null and jsonb_typeof(d.checklist->'toolbox'->'crew') = 'array'
     and jsonb_array_length(d.checklist->'toolbox'->'crew') > 0
   order by d.day limit 1;
$$;
revoke all on function public.install_toolbox_week(date, uuid) from public, anon, authenticated;

-- One person's day, as their app sees it. Not callable from outside: the
-- app calls installer_day (themselves), a manager install_truck_view.
create or replace function public.installer_day_for(p_day date, p_truck text, p_uid uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t text; me record; r jsonb; ids integer[]; invited boolean;
begin
  -- t = the truck they drive today: asked for, else confirmed, else the
  -- calendar their invited installs are in
  t := coalesce(nullif(p_truck, ''), installer_suggest_truck_for(p_day, p_uid));
  select id, name into me from profiles where id = p_uid;
  -- the jobs: every install today they are invited to, on any truck's
  -- calendar (Andrew 23 Dec), whatever truck they drive.
  select array_agg(j.appt_id) into ids from install_jobs j where j.day = p_day and install_invited(j.team, me.name);
  -- No fallback (Andrew: the app must never show a different schedule).
  -- Invited to nothing: no jobs, the app says call the office and tells them.
  invited := ids is not null;
  ids := coalesce(ids, '{}');
  select jsonb_build_object(
    'day', p_day, 'truck', t, 'me', me.name, 'by_invite', invited,
    'day_jobs', (select count(*) from install_jobs j where j.day = p_day),
    'calendar', (select string_agg(distinct j.truck, ', ') from install_jobs j where j.appt_id = any(ids)),
    'trucks', (select coalesce(jsonb_agg(jsonb_build_object('truck', truck, 'unit', titan_unit, 'jobs',
                 (select count(*) from install_jobs j where j.day = p_day and j.truck = k.truck),
                 'invited', (select count(*) from install_jobs j where j.day = p_day and j.truck = k.truck
                               and install_invited(j.team, me.name))) order by sort), '[]')
                 from install_trucks k),
    'myday', (select to_jsonb(d) from install_days d where d.day = p_day and d.installer = p_uid),
    'toolbox_week', install_toolbox_week(p_day, p_uid),
    'jobs', (select coalesce(jsonb_agg(to_jsonb(j) - 'pulled_at' order by j.starts_at, j.appt_id), '[]')
               from install_jobs j where j.appt_id = any(ids)),
    'loads', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'appt_id', l.appt_id, 'item', l.item,
                 'qty', l.qty, 'at', l.at, 'who', l.who_name) order by l.at), '[]')
                from install_loads l where l.appt_id = any(ids)),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'appt_id', e.appt_id, 'kind', e.kind,
                 'detail', e.detail, 'at', e.at, 'who', e.who_name) order by e.at), '[]')
                 from install_events e where e.appt_id = any(ids)),
    'photos', (select coalesce(jsonb_agg(jsonb_build_object('appt_id', p.appt_id, 'door_no', p.door_no, 'side', p.side,
                 'at', p.at, 'who', (select name from profiles where id = p.who))), '[]')
                 from install_photos p where p.appt_id = any(ids)),
    'signoffs', (select coalesce(jsonb_agg(jsonb_build_object('appt_id', s.appt_id, 'signed_at', s.signed_at,
                 'paid_in_full', s.paid_in_full, 'needs_attention', s.needs_attention, 'who', s.who_name, 'signed_name', s.signed_name)), '[]')
                 from install_signoffs s where s.appt_id = any(ids)),
    'position', (select jsonb_build_object('lat', lat, 'lng', lng, 'at', located_at, 'sample', sample, 'odometer_km', odometer_km, 'odometer_at', odometer_at)
                   from install_trucks where truck = t),
    'closets', (select coalesce(jsonb_agg(jsonb_build_object('order_id', c.order_id, 'name', c.name, 'path', c.path,
                   'checked_at', (select k.checked_at from install_closet_checks k where k.order_id = c.order_id)) order by c.order_id, c.name), '[]')
                  from install_closet_files c where c.order_id in
                    (select j.access_order_id from install_jobs j where j.appt_id = any(ids) and j.access_order_id is not null)),
    'invoices', install_invoices_for(ids),
    'jamb_sheets', install_jamb_sheets_for(ids),
    'pulled_at', (select max(pulled_at) from install_jobs)
  ) into r;
  return r;
end $$;
revoke all on function public.installer_day_for(date, text, uuid) from public, anon, authenticated;

create or replace function public.installer_day(p_day date, p_truck text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not can_use_installer() then raise exception 'not allowed'; end if;
  return installer_day_for(p_day, p_truck, auth.uid()) || jsonb_build_object('mode', (select mode from install_modes where user_id = auth.uid()), 'manager', can_manage_installs());
end $$;
revoke all on function public.installer_day(date, text) from public, anon;
grant execute on function public.installer_day(date, text) to authenticated;

-- The steps ticked on the jobs, sent as they are ticked.
create or replace function public.install_progress_save(p_day date, p_done jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not can_use_installer() then raise exception 'not allowed'; end if;
  if install_in_mode() then raise exception 'view only: nothing was saved'; end if;
  if jsonb_typeof(coalesce(p_done, 'null'::jsonb)) <> 'object' or length(p_done::text) > 60000 then raise exception 'bad progress'; end if;
  update install_days set progress = p_done, progress_at = now(), updated_at = now()
   where day = p_day and installer = auth.uid();
end $$;
revoke all on function public.install_progress_save(date, jsonb) from public, anon;
grant execute on function public.install_progress_save(date, jsonb) to authenticated;

-- A manager turns View As or Practice on (p_mode 'view' or 'practice') or
-- off (null). Only managers may turn one on; anyone may turn theirs off.
create or replace function public.install_mode_set(p_mode text)
returns text language plpgsql security definer set search_path = public as $$
begin
  if coalesce(p_mode, '') = '' then delete from install_modes where user_id = auth.uid(); return null; end if;
  if not can_manage_installs() then raise exception 'managers only'; end if;
  if p_mode not in ('view', 'practice') then raise exception 'no such mode'; end if;
  insert into install_modes (user_id, mode) values (auth.uid(), p_mode)
  on conflict (user_id) do update set mode = excluded.mode, since = now();
  return p_mode;
end $$;
revoke all on function public.install_mode_set(text) from public, anon;
grant execute on function public.install_mode_set(text) to authenticated;

-- Andrew 23 Dec: "a button at the top that says see what so and so sees,
-- and pick an installer". The installers, with today's jobs and, when they
-- have none today, their next day with installs (two weeks ahead). Read only.
create or replace function public.install_installers(p_day date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not can_manage_installs() then raise exception 'managers only'; end if;
  return (select coalesce(jsonb_agg(x order by x->>'name'), '[]') from (
    select jsonb_build_object('id', p.id, 'name', p.name,
      'jobs', (select count(*) from install_jobs j where j.day = p_day and install_invited(j.team, p.name)),
      'trucks', (select string_agg(distinct j.truck, ', ') from install_jobs j where j.day = p_day and install_invited(j.team, p.name)),
      'driving', (select d.truck from install_days d where d.day = p_day and d.installer = p.id),
      'next_day', (select min(j.day) from install_jobs j where j.day > p_day and j.day <= p_day + 14 and install_invited(j.team, p.name))) as x
      from profiles p
     where coalesce(p.active, true) and p.role in ('admin', 'user', 'installer')
       and (p.role = 'installer' or exists (select 1 from install_jobs j where j.day = p_day and install_invited(j.team, p.name)))) t);
end $$;
revoke all on function public.install_installers(date) from public, anon;
grant execute on function public.install_installers(date) to authenticated;

-- One installer's day, as their phone shows it, for the manager. Read only.
create or replace function public.install_person_view(p_day date, p_uid uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not can_manage_installs() then raise exception 'managers only'; end if;
  return installer_day_for(p_day, null, p_uid) || jsonb_build_object(
    'progress', coalesce((select d.progress from install_days d where d.day = p_day and d.installer = p_uid), '{}'::jsonb));
end $$;
revoke all on function public.install_person_view(date, uuid) from public, anon;
grant execute on function public.install_person_view(date, uuid) to authenticated;

-- The manager view (Andrew 23 Dec): pick a truck and a day, see the team on
-- it by name and what each one's app shows, with what they have ticked.
-- Team = everyone invited to an install in that truck's calendar that day,
-- plus anyone driving that truck today. Read only.
create or replace function public.install_truck_view(p_day date, p_truck text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not can_manage_installs() then raise exception 'managers only'; end if;
  return jsonb_build_object('day', p_day, 'truck', p_truck,
    'trucks', (select coalesce(jsonb_agg(jsonb_build_object('truck', truck, 'unit', titan_unit) order by sort), '[]') from install_trucks),
    'calendar', (select coalesce(jsonb_agg(jsonb_build_object('appt_id', j.appt_id, 'client', j.client, 'starts_at', j.starts_at, 'team', j.team) order by j.starts_at), '[]')
                   from install_jobs j where j.day = p_day and j.truck = p_truck),
    'team', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name,
               'scheduled', (select string_agg(distinct j.truck, ', ') from install_jobs j where j.day = p_day and install_invited(j.team, p.name)),
               'driving', d.truck, 'switched_from', d.switched_from, 'switched_at', d.switched_at,
               'confirmed_at', d.confirmed_at, 'progress_at', d.progress_at,
               'app', installer_day_for(p_day, null, p.id) || jsonb_build_object('progress', coalesce(d.progress, '{}'::jsonb)))
             order by p.name), '[]')
             from profiles p left join install_days d on d.day = p_day and d.installer = p.id
             where coalesce(p.active, true) and p.role in ('admin','user','installer')
               and (d.truck = p_truck or exists (select 1 from install_jobs j where j.day = p_day and j.truck = p_truck and install_invited(j.team, p.name)))));
end $$;
revoke all on function public.install_truck_view(date, text) from public, anon;
grant execute on function public.install_truck_view(date, text) to authenticated;

-- Pick or change the truck (Andrew 23 Dec: "an option to change/confirm
-- which truck they're using"), and, with p_confirm, the morning checklist.
-- A vehicle problem goes in p_problems and is emailed by the app.
create or replace function public.installer_set_day(p_day date, p_truck text,
  p_checklist jsonb default null, p_odometer integer default null,
  p_problems text default null, p_confirm boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare nm text; r install_days;
begin
  if not can_use_installer() then raise exception 'not allowed'; end if;
  if install_in_mode() then raise exception 'view only: nothing was saved'; end if;
  if not exists (select 1 from install_trucks where truck = p_truck) then raise exception 'no such truck'; end if;
  if p_day < current_date - 1 or p_day > current_date + 1 then raise exception 'only today'; end if;
  -- Andrew 23 Dec: nobody skips the checks on a real day (Skip is Practice only, on the phone).
  -- The safety meeting is weekly: needed with names unless held already this week.
  if p_confirm and (p_checklist is null or p_checklist ? 'skipped' or p_odometer is null
                    or not (p_checklist ? 'vehicle' or p_checklist ? 'schedule1')
                    or (install_toolbox_week(p_day, auth.uid()) is null
                        and coalesce(jsonb_array_length(case when jsonb_typeof(p_checklist->'toolbox'->'crew') = 'array' then p_checklist->'toolbox'->'crew' end), 0) = 0)) then
    raise exception 'the checklist is not done';
  end if;
  select name into nm from profiles where id = auth.uid();
  insert into install_days (day, installer, installer_name, truck, checklist, odometer, problems, confirmed_at)
  values (p_day, auth.uid(), nm, p_truck, coalesce(p_checklist, '{}'::jsonb), p_odometer, p_problems,
          case when p_confirm then now() end)
  on conflict (day, installer) do update set
    truck = excluded.truck,
    checklist = coalesce(p_checklist, install_days.checklist),
    odometer = coalesce(p_odometer, install_days.odometer),
    problems = coalesce(p_problems, install_days.problems),
    confirmed_at = case when p_confirm then now()
                        when install_days.truck <> excluded.truck then null   -- a new truck is a new check
                        else install_days.confirmed_at end,
    switched_from = case when install_days.truck <> excluded.truck then install_days.truck else install_days.switched_from end,
    switched_at = case when install_days.truck <> excluded.truck then now() else install_days.switched_at end,
    updated_at = now()
  returning * into r;
  return to_jsonb(r);
end $$;
revoke all on function public.installer_set_day(date, text, jsonb, integer, text, boolean) from public, anon;
grant execute on function public.installer_set_day(date, text, jsonb, integer, text, boolean) to authenticated;

-- One scan onto the truck. The app has matched the code to an item of
-- the job already; this records it.
create or replace function public.install_load_scan(p_appt integer, p_item text, p_qty integer default 1, p_code text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare j install_jobs; nm text; r install_loads;
begin
  if not can_use_installer() then raise exception 'not allowed'; end if;
  if install_in_mode() then raise exception 'view only: nothing was saved'; end if;
  select * into j from install_jobs where appt_id = p_appt;
  if not found then raise exception 'no such job'; end if;
  if coalesce(p_item, '') = '' or p_qty is null or p_qty < 1 or p_qty > 500 then raise exception 'bad scan'; end if;
  select name into nm from profiles where id = auth.uid();
  insert into install_loads (day, truck, appt_id, item, qty, code, who, who_name)
  values (j.day, coalesce((select d.truck from install_days d where d.day = j.day and d.installer = auth.uid()), j.truck), p_appt, left(p_item, 200), p_qty, left(p_code, 80), auth.uid(), nm)
  returning * into r;
  return to_jsonb(r);
end $$;
revoke all on function public.install_load_scan(integer, text, integer, text) from public, anon;
grant execute on function public.install_load_scan(integer, text, integer, text) to authenticated;

create or replace function public.install_load_undo(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not can_use_installer() then raise exception 'not allowed'; end if;
  if install_in_mode() then raise exception 'view only: nothing was saved'; end if;
  delete from install_loads where id = p_id and day >= current_date - 1;
end $$;
revoke all on function public.install_load_undo(bigint) from public, anon;
grant execute on function public.install_load_undo(bigint) to authenticated;

-- Arrived, started, a note. On the way, done, late and checklist problems
-- come through the installer edge function, which also sends the emails.
create or replace function public.install_event(p_appt integer, p_kind text, p_detail jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare j install_jobs; nm text; r install_events;
begin
  if not can_use_installer() then raise exception 'not allowed'; end if;
  if install_in_mode() then raise exception 'view only: nothing was saved'; end if;
  if p_kind not in ('arrived','arrival_check','started','note','leaving_short') then raise exception 'not from here'; end if;
  select * into j from install_jobs where appt_id = p_appt;
  if not found then raise exception 'no such job'; end if;
  select name into nm from profiles where id = auth.uid();
  insert into install_events (appt_id, day, truck, kind, detail, who, who_name)
  values (p_appt, j.day, coalesce((select d.truck from install_days d where d.day = j.day and d.installer = auth.uid()), j.truck), p_kind, coalesce(p_detail, '{}'::jsonb), auth.uid(), nm)
  returning * into r;
  -- the customer's tracking stops once the truck is there
  if p_kind = 'arrived' then
    update install_tracking set ended_at = now() where appt_id = p_appt and ended_at is null;
  end if;
  return to_jsonb(r);
end $$;
revoke all on function public.install_event(integer, text, jsonb) from public, anon;
grant execute on function public.install_event(integer, text, jsonb) to authenticated;

-- ---------- 6. the office view ------------------------------------------
create or replace function public.install_office(p_day date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not can_see_install_office() then raise exception 'not allowed'; end if;
  return jsonb_build_object(
    'day', p_day,
    'trucks', (select coalesce(jsonb_agg(to_jsonb(k) order by sort), '[]') from install_trucks k),
    'days', (select coalesce(jsonb_agg(jsonb_build_object('truck', truck, 'installer', installer_name,
               'confirmed_at', confirmed_at, 'problems', problems, 'odometer', odometer,
               'switched_from', switched_from, 'switched_at', switched_at,
               'jobs', (select coalesce(jsonb_agg(j.appt_id), '[]') from install_jobs j
                         where j.day = p_day and install_invited(j.team, install_days.installer_name)))), '[]')
               from install_days where day = p_day),
    'jobs', (select coalesce(jsonb_agg(to_jsonb(j) - 'pulled_at' order by j.truck, j.starts_at), '[]')
               from install_jobs j where j.day = p_day),
    'loads', (select coalesce(jsonb_agg(jsonb_build_object('truck', truck, 'appt_id', appt_id, 'item', item, 'qty', qty)), '[]')
                from install_loads where day = p_day),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'appt_id', appt_id, 'truck', truck,
                 'kind', kind, 'detail', detail, 'at', at, 'who', who_name, 'handled_at', handled_at,
                 'handled_by', handled_by) order by at), '[]')
                 from install_events where day = p_day),
    'photos', (select coalesce(jsonb_agg(jsonb_build_object('appt_id', p.appt_id, 'door_no', p.door_no, 'side', p.side)), '[]')
                 from install_photos p join install_jobs j on j.appt_id = p.appt_id where j.day = p_day),
    'signoffs', (select coalesce(jsonb_agg(jsonb_build_object('appt_id', s.appt_id, 'signed_at', s.signed_at,
                 'paid_in_full', s.paid_in_full, 'photos_ok', s.photos_ok, 'amount', s.amount_collected, 'method', s.payment_method,
                 'needs_attention', s.needs_attention)), '[]')
                 from install_signoffs s join install_jobs j on j.appt_id = s.appt_id where j.day = p_day),
    'pulled_at', (select max(pulled_at) from install_jobs));
end $$;
revoke all on function public.install_office(date) from public, anon;
grant execute on function public.install_office(date) to authenticated;

-- The office has called the next customer.
create or replace function public.install_event_handled(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not can_see_install_office() then raise exception 'not allowed'; end if;
  update install_events set handled_at = now(),
         handled_by = (select name from profiles where id = auth.uid())
   where id = p_id and handled_at is null;
end $$;
revoke all on function public.install_event_handled(bigint) from public, anon;
grant execute on function public.install_event_handled(bigint) to authenticated;

-- Which Titan unit is which truck (admins, from the office view).
create or replace function public.install_truck_unit(p_truck text, p_unit text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'admin') then raise exception 'admins only'; end if;
  update install_trucks set titan_unit = nullif(trim(p_unit), '') where truck = p_truck;
end $$;
revoke all on function public.install_truck_unit(text, text) from public, anon;
grant execute on function public.install_truck_unit(text, text) to authenticated;

-- ---------- 7. the signature pictures -------------------------------------
-- Private. Only the installer edge function (service key) writes and reads.
insert into storage.buckets (id, name, public) values ('install-signoffs', 'install-signoffs', false)
  on conflict (id) do nothing;

-- ---------- 8. closet drawing PDFs (Andrew 23 Dec: "Customer order folder") --
-- The server program copies the closet PDFs from each customer's folder in
-- Customer Orders up here (any PDF with "closet" in its name, or in a
-- subfolder with "closet" in its name). The installer app opens them
-- through the installer edge function, which gives a short lived link.
create table if not exists public.install_closet_files (
  path text primary key,
  order_id integer not null,
  name text not null,
  sha text not null,
  bytes integer,
  saved_at timestamptz not null default now()
);
create index if not exists install_closet_files_order on public.install_closet_files (order_id);
-- When the server last walked each order's job folder (Andrew 24 Dec: the
-- copy is a DRAFT, "I'd hate for the drawings to be updated on the server and
-- not on the app"). Written on every walk, changed or not; folder_found false
-- means the folder was not found that time and nothing was tidied.
create table if not exists public.install_closet_checks (
  order_id     integer primary key,
  checked_at   timestamptz not null default now(),
  folder_found boolean not null default false
);
alter table public.install_closet_checks enable row level security;
revoke all on public.install_closet_checks from anon, authenticated;
alter table public.install_closet_files enable row level security;
revoke all on public.install_closet_files from anon, authenticated;
insert into storage.buckets (id, name, public) values ('install-closets', 'install-closets', false)
  on conflict (id) do nothing;
-- Who may open a job's files (Andrew 24 Dec: only people who can open that
-- job): Install Managers and admins, or an installer invited to an install
-- of that order from a week back to two weeks ahead.
create or replace function public.install_order_ok(p_order integer)
returns boolean language sql stable security definer set search_path = public as $$
  select p_order is not null and (can_manage_installs()
    or exists (select 1 from install_jobs j
                where j.access_order_id = p_order
                  and j.day between current_date - 7 and current_date + 14
                  and install_invited(j.team, (select name from profiles where id = auth.uid()))))
$$;
revoke all on function public.install_order_ok(integer) from public, anon;
grant execute on function public.install_order_ok(integer) to authenticated;

create or replace function public.install_file_ok(p_path text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from install_closet_files f where f.path = p_path and install_order_ok(f.order_id))
$$;
revoke all on function public.install_file_ok(text) from public, anon;
grant execute on function public.install_file_ok(text) to authenticated;

-- ---------- 9. invoices (Andrew 24 Dec) ---------------------------------------
-- "open the invoice which will be saved on the server in their file": the
-- QuickBooks thread owns public.order_invoices and the private bucket
-- 'order-invoices' (sql/order-invoices.sql), one row per QuickBooks invoice,
-- looked up here by Access order, never by file name. Read through dynamic
-- SQL, so this file installs before or after that one.
create or replace function public.install_invoices_for(p_ids integer[])
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if to_regclass('public.order_invoices') is null then return '[]'::jsonb; end if;
  execute $q$
    select coalesce(jsonb_agg(jsonb_build_object('order_id', i.access_order_id, 'qbo_id', i.qbo_id, 'number', i.qbo_number,
             'total', i.total, 'balance', i.balance, 'saved_at', i.saved_at) order by i.access_order_id), '[]'::jsonb)
      from (select distinct on (access_order_id) * from public.order_invoices
             where access_order_id in (select j.access_order_id from public.install_jobs j where j.appt_id = any($1))
               and storage_path is not null
             order by access_order_id, saved_at desc nulls last) i $q$ into r using p_ids;
  return r;
end $$;
revoke all on function public.install_invoices_for(integer[]) from public, anon, authenticated;

-- the stored PDF's path, only for someone who may open that job
create or replace function public.install_invoice_path(p_qbo text)
returns text language plpgsql stable security definer set search_path = public as $$
declare o integer; p text;
begin
  if to_regclass('public.order_invoices') is null then return null; end if;
  execute 'select access_order_id, storage_path from public.order_invoices where qbo_id = $1' into o, p using p_qbo;
  if p is null or not install_order_ok(o) then return null; end if;
  return p;
end $$;
revoke all on function public.install_invoice_path(text) from public, anon;
grant execute on function public.install_invoice_path(text) to authenticated;

-- ---------- 10. the jamb sheet (Andrew 24 Dec) -----------------------------
-- "turn the jamb sheet from the estimate sales tool into installation
-- drawings and documents": the Quotation Utility job linked to the Access
-- order (jobs.access_order_no), its openings marked Rough Opening, as the
-- Door Jamb Take-Off Work Sheet lists them. Only what was measured; the app
-- flags anything missing and never fills it in.
create or replace function public.install_jamb_sheets_for(p_ids integer[])
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  begin
    select coalesce(jsonb_agg(jsonb_build_object('order_id', x.access_order_id, 'job_id', x.job_id, 'openings', x.ops,
             'takeoff', (select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) from jamb_takeoff(x.order_no) t))), '[]'::jsonb) into r
      from (select distinct on (ij.access_order_id) ij.access_order_id, ij.order_no, q.id as job_id,
                   (select coalesce(jsonb_agg(jsonb_build_object(
                       'n', op->>'number', 'location', op->>'location', 'jamb_w', op->'jambW', 'swing', op->>'swingDir',
                       'hinge_match', coalesce((op->>'hingeMatch')::boolean, false), 'existing', op->>'existingType',
                       'open_w', op->'openW', 'open_h', op->'openH', 'width', op->'width', 'height', op->'height',
                       'door_type', (select o->'v'->>'doorType' from jsonb_array_elements(coalesce(op->'options', '[]'::jsonb)) o where coalesce((o->>'include')::boolean, false) limit 1),
                       'product', (select o->'v'->>'productType' from jsonb_array_elements(coalesce(op->'options', '[]'::jsonb)) o where coalesce((o->>'include')::boolean, false) limit 1),
                       -- the sales contract (Andrew 24 Dec "pull the width from the sales contract"): the signed
                       -- option's line as the Quotation Utility keeps it (job.portalLines, slab size per door + style)
                       'contract', (select jsonb_build_object('slab_w', l->'slabW', 'slab_h', l->'slabH', 'width', l->'width', 'height', l->'height',
                                            'style', l->>'doorStyle', 'door_type', l->>'doorType', 'opt', q.data->'portalLines'->>'opt')
                                      from jsonb_array_elements(coalesce(q.data->'portalLines'->'lines', '[]'::jsonb)) l
                                     where l->>'opening' = op->>'number' limit 1))
                     order by e.i), '[]'::jsonb)
                      from jsonb_array_elements(coalesce(q.data->'openings', '[]'::jsonb)) with ordinality e(op, i)
                     where op->>'cond' = 'Rough Opening') as ops
              from install_jobs ij join jobs q on q.access_order_no = ij.order_no
             where ij.appt_id = any(p_ids) and ij.access_order_id is not null and ij.order_no is not null
             order by ij.access_order_id, q.updated desc nulls last) x
     where jsonb_array_length(x.ops) > 0;
  exception when undefined_table or undefined_column or invalid_text_representation then r := '[]'::jsonb; end;
  return r;
end $$;
revoke all on function public.install_jamb_sheets_for(integer[]) from public, anon, authenticated;


-- The jamb takeoff (Andrew 24 Dec: "3 pieces per opening hinge strike
-- header"). ONE source for the installer materials list and for jamb stock
-- in Order Supplies (that thread calls this, never its own math). One row
-- per piece: a single has hinge, strike and header; a double has two hinge
-- legs and a header. Stock (Shop Supplies, FJP primed, 4 5/8 or 6 5/8 wide;
-- any other width takes 6 5/8 as the Quotation Utility prices it), Andrew 24 Dec:
--   legs    doors up to 80" take 7' pieces; 84" and 96" doors take 8'.
--   header  its own 7' piece; an opening wider than 84" takes 8'.
-- Anything longer, or a door height not known, gets no stock piece and a flag.
-- the Access line of one opening (cut_orders), null when there is none
create or replace function public.install_order_line(p_order_no text, p_opening text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  begin
    select l into r from cut_orders c, jsonb_array_elements(c.lines) l
     where c.order_no = p_order_no and trim(l->>'opening') = trim(p_opening) limit 1;
  exception when undefined_table or undefined_column then r := null; end;
  return r;
end $$;
revoke all on function public.install_order_line(text, text) from public, anon, authenticated;
drop function if exists public.jamb_takeoff(text);   -- its columns changed
create or replace function public.jamb_takeoff(p_order_no text)
returns table (opening text, location text, door_type text, piece text, jamb_w numeric, length_in numeric, qty integer, stock_item uuid, flag text)
language plpgsql stable security definer set search_path = public as $$
begin
  begin
    return query
    with q as (select j.data from jobs j where j.access_order_no = p_order_no order by j.updated desc nulls last limit 1),
         ops as (select op, e.i,
                        (select o->'v'->>'doorType' from jsonb_array_elements(coalesce(op->'options', '[]'::jsonb)) o
                          where coalesce((o->>'include')::boolean, false) limit 1) as t
                   from q, jsonb_array_elements(coalesce(q.data->'openings', '[]'::jsonb)) with ordinality e(op, i)
                  where op->>'cond' = 'Rough Opening'),
         sz as (select ops.*,
                  case when coalesce(op->>'jambW', '') ~ '^[0-9.]+$' then (op->>'jambW')::numeric end as jw,
                  coalesce(nullif(install_order_line(p_order_no, op->>'number')->>'order_h', '')::numeric,
                           case when coalesce(op->>'height', '') ~ '^[0-9.]+$' then (op->>'height')::numeric end) as dh,
                  coalesce(case when coalesce(op->>'openW', '') ~ '^[0-9.]+$' then (op->>'openW')::numeric end,
                           nullif(install_order_line(p_order_no, op->>'number')->>'order_w', '')::numeric
                             * case when coalesce(ops.t, '') ~* 'double' then 2 else 1 end) as ow
                  from ops),
         pc as (select sz.*, p.piece, p.qty,
                  case when p.piece = 'header' then case when sz.ow is null or sz.ow <= 84 then 84 when sz.ow <= 96 then 96 end
                       else case when sz.dh is null then null when sz.dh <= 80 then 84 when sz.dh <= 96 then 96 end end as len
                  from sz, lateral (values ('hinge', case when coalesce(sz.t, '') ~* 'double' then 2 else 1 end),
                                           ('strike', case when coalesce(sz.t, '') ~* 'double' then 0 else 1 end),
                                           ('header', 1)) p(piece, qty)
                 where p.qty > 0)
    select r.opening, r.location, r.door_type, r.piece, r.jamb_w, r.length_in, r.qty, r.stock_item, r.flag from (
    select pc.i, pc.op->>'number' as opening, pc.op->>'location' as location, pc.t as door_type, pc.piece, pc.jw as jamb_w,
           pc.len::numeric as length_in, pc.qty,
           case when pc.jw is null or pc.len is null then null
                when pc.jw = 4.625 and pc.len = 84 then 'cf26320c-a5b0-4c2c-8a3e-e8d4bb70d8cd'::uuid
                when pc.jw = 4.625 and pc.len = 96 then 'de7ec892-7e79-4c76-ae4e-ec7b6cb38369'::uuid
                when pc.len = 84 then '39e8485c-fa28-4349-bcd4-d48bb7ac507a'::uuid
                else '880ff27a-fb86-45ab-8c08-eeb0c3f98662'::uuid end as stock_item,
           case when pc.jw is null then 'Jamb width not on the jamb sheet'
                when pc.piece <> 'header' and pc.dh is null then 'Door height not known'
                when pc.len is null then 'Longer than an 8 foot piece' end as flag
      from pc
    union all
    -- shims (Andrew 24 Dec): 1/6 of a bundle per door jamb = one row per opening, qty 1 (the
    -- Install Supplies item "Shims" counts 6 openings per bundle), even when the opening has a flag
    select sz.i, sz.op->>'number', sz.op->>'location', sz.t, 'shims', null::numeric, null::numeric, 1,
           '6ccb0f74-3196-4035-a169-e8b0430b6f2b'::uuid, null::text
      from sz) r
     order by r.i, case r.piece when 'hinge' then 1 when 'strike' then 2 when 'header' then 3 else 4 end;
  exception when undefined_table or undefined_column then return; end;
end $$;
revoke all on function public.jamb_takeoff(text) from public, anon, authenticated;
