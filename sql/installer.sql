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
  ('on_way','arrived','started','done','late','checklist_problem','leaving_short','note','truck_change','no_jobs'));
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
create or replace function public.installer_suggest_truck(p_day date)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(
    (select d.truck from install_days d where d.day = p_day and d.installer = auth.uid()),
    (select j.truck from install_jobs j, profiles p
      where p.id = auth.uid() and j.day = p_day and install_invited(j.team, p.name)
      group by j.truck order by count(*) desc, min(j.starts_at), j.truck limit 1));
$$;
revoke all on function public.install_invited(text, text) from public, anon;
revoke all on function public.installer_suggest_truck(date) from public, anon;
grant execute on function public.installer_suggest_truck(date) to authenticated;

create or replace function public.installer_day(p_day date, p_truck text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t text; me record; r jsonb; ids integer[]; invited boolean;
begin
  if not can_use_installer() then raise exception 'not allowed'; end if;
  -- t = the truck they drive today: asked for, else confirmed, else the
  -- calendar their invited installs are in
  t := coalesce(nullif(p_truck, ''), installer_suggest_truck(p_day));
  select id, name into me from profiles where id = auth.uid();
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
    'myday', (select to_jsonb(d) from install_days d where d.day = p_day and d.installer = auth.uid()),
    'jobs', (select coalesce(jsonb_agg(to_jsonb(j) - 'pulled_at' order by j.starts_at, j.appt_id), '[]')
               from install_jobs j where j.appt_id = any(ids)),
    'loads', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'appt_id', l.appt_id, 'item', l.item,
                 'qty', l.qty, 'at', l.at, 'who', l.who_name) order by l.at), '[]')
                from install_loads l where l.appt_id = any(ids)),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'appt_id', e.appt_id, 'kind', e.kind,
                 'detail', e.detail, 'at', e.at, 'who', e.who_name) order by e.at), '[]')
                 from install_events e where e.appt_id = any(ids)),
    'photos', (select coalesce(jsonb_agg(jsonb_build_object('appt_id', p.appt_id, 'door_no', p.door_no, 'side', p.side)), '[]')
                 from install_photos p where p.appt_id = any(ids)),
    'signoffs', (select coalesce(jsonb_agg(jsonb_build_object('appt_id', s.appt_id, 'signed_at', s.signed_at,
                 'paid_in_full', s.paid_in_full, 'needs_attention', s.needs_attention)), '[]')
                 from install_signoffs s where s.appt_id = any(ids)),
    'position', (select jsonb_build_object('lat', lat, 'lng', lng, 'at', located_at, 'sample', sample)
                   from install_trucks where truck = t),
    'closets', (select coalesce(jsonb_agg(jsonb_build_object('order_id', c.order_id, 'name', c.name, 'path', c.path) order by c.order_id, c.name), '[]')
                  from install_closet_files c where c.order_id in
                    (select j.access_order_id from install_jobs j where j.appt_id = any(ids) and j.access_order_id is not null)),
    'pulled_at', (select max(pulled_at) from install_jobs)
  ) into r;
  return r;
end $$;
revoke all on function public.installer_day(date, text) from public, anon;
grant execute on function public.installer_day(date, text) to authenticated;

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
  if not exists (select 1 from install_trucks where truck = p_truck) then raise exception 'no such truck'; end if;
  if p_day < current_date - 1 or p_day > current_date + 1 then raise exception 'only today'; end if;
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
  if p_kind not in ('arrived','started','note','leaving_short') then raise exception 'not from here'; end if;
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
alter table public.install_closet_files enable row level security;
revoke all on public.install_closet_files from anon, authenticated;
insert into storage.buckets (id, name, public) values ('install-closets', 'install-closets', false)
  on conflict (id) do nothing;
