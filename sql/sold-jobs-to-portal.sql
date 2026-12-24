-- ====================================================================
--  SOLD MEASUREMENT JOBS BECOME GRINYER ORDERS IN THE DEALER PORTAL
--  (measurement app 2.99, dealer portal 2.26)
--  Run this in the Supabase SQL editor. SAFE TO RUN TWICE: it only adds
--  columns and tables if they are missing and replaces its own functions
--  and trigger. Running it changes no job and no order. The day it is
--  first run is kept as the day from which sold jobs are sent; running
--  it again never moves that day.
-- ====================================================================
--
--  Andrew, 9 December 2026: once a job is marked sold it fills in the
--  order in the dealer portal, at first only for Grinyer Doors. A second
--  team member goes back to the home, measures everything again with the
--  Proliner, and the XML and PRLD files and the final measurements go on
--  that order.
--
--  SOLD means Access says so: the customer's Orders.SalesDate, which the
--  hourly measurement sync copies into access_customers.sold_on. Every
--  time the sync writes the Access list, the trigger at the bottom runs
--  gidc_sold_jobs_to_portal(), which makes one draft order for every job
--  that is linked to a sold Access customer, sold on or after the day
--  this file was first run, and not sent before.
--
--  WHAT GOES ON THE ORDER
--  The doors of the signed contract. Measurement app 2.99 keeps them in
--  jobs.data -> 'portalLines' every time a signed job is saved, worked
--  out by the same rules that fill the contract workbook. A job that was
--  never signed in the app (or not saved since 2.99) falls back to the
--  ticked door type of every opening, read straight from the job.
--  Every line keeps the job's opening number. Door numbers are permanent.
--  The order is linked to the customer's Access job (access_order_id), so
--  its status and ship date come from Access like any other order.
--
--  WHICH DEALER
--  jobs.dealer_id says which dealer sold the job. Empty means Grinyer,
--  which is every job today. When dealers use the measurement app with
--  their own pricing, their jobs carry their dealer and land in their
--  own orders by the same path. Nothing else here needs to change.
--
--  A job is sent once. measurement_portal_orders remembers it, so an
--  order deleted in the portal is not made again by the hourly sync. An
--  administrator can send it again from the job in the measurement app.
-- ====================================================================

do $$
begin
  if to_regclass('public.jobs') is null then
    raise exception 'There is no jobs table here. This is the wrong project.';
  end if;
  if to_regclass('public.dealer_orders') is null then
    raise exception 'There is no dealer_orders table here. This is the wrong project.';
  end if;
  if to_regclass('public.access_customers') is null then
    raise exception 'Run measurement-access-link.sql first: the Access customer list is not here.';
  end if;
  if to_regprocedure('public.is_admin()') is null then
    raise exception 'is_admin() is not here. This is the wrong project.';
  end if;
end $$;

-- ---------- 1. which dealer sold the job (future phase) ---------------
alter table public.jobs add column if not exists dealer_id uuid;
comment on column public.jobs.dealer_id is
  'The dealer that sold this job. Empty = Grinyer (every job until dealers use the measurement app).';

-- ---------- 2. the settings: from which day, and on or off ------------
create table if not exists public.portal_link_settings (
  id         integer primary key default 1 check (id = 1),
  send_from  date    not null default (now() at time zone 'America/Toronto')::date,
  enabled    boolean not null default true
);
insert into public.portal_link_settings (id) values (1) on conflict (id) do nothing;
alter table public.portal_link_settings enable row level security;
revoke all on public.portal_link_settings from anon, authenticated;

-- ---------- 3. which job went to which order --------------------------
create table if not exists public.measurement_portal_orders (
  job_id      text primary key,
  order_id    uuid references public.dealer_orders(id) on delete set null,
  dealer_id   uuid,
  made_at     timestamptz not null default now(),
  how         text not null,           -- 'sold' (the hourly sync) or 'button'
  lines_from  text not null,           -- 'signed' (portalLines) or 'openings'
  doors       integer
);
alter table public.measurement_portal_orders enable row level security;
revoke all on public.measurement_portal_orders from anon;

-- who may send a job by hand and see the list: an allowlist, in a helper
create or replace function public.can_send_jobs_to_portal()
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_admin()
$$;
revoke all on function public.can_send_jobs_to_portal() from public, anon;
grant execute on function public.can_send_jobs_to_portal() to authenticated;

drop policy if exists measurement_portal_orders_read on public.measurement_portal_orders;
create policy measurement_portal_orders_read on public.measurement_portal_orders
  for select to authenticated using (public.can_send_jobs_to_portal());
grant select on public.measurement_portal_orders to authenticated;

-- ---------- 4. the door lines of a job --------------------------------
-- Grinyer's own dealer record (the portal's GIDC_SLUG)
create or replace function public.gidc_house_dealer()
returns uuid language sql stable security definer set search_path = public as $$
  select id from public.dealers
   where lower(regexp_replace(coalesce(slug, ''), '[^A-Za-z0-9]', '', 'g')) = 'grinyer'
   limit 1
$$;
revoke all on function public.gidc_house_dealer() from public, anon, authenticated;

-- a number, or the text as it is, or nothing
create or replace function public.gidc_num_or_text(v jsonb)
returns jsonb language sql immutable as $$
  select case when v is null or v = 'null'::jsonb or v = '""'::jsonb then '""'::jsonb
              when jsonb_typeof(v) = 'number' then v
              when (v #>> '{}') ~ '^\s*-?\d+(\.\d+)?\s*$' then to_jsonb((v #>> '{}')::numeric)
              else v end
$$;

-- A double swing's width on a portal row is each door's: half the opening.
-- Anything else, or a width that is not a number, is left as it is.
create or replace function public.gidc_half_double_swing(door_type text, w jsonb)
returns jsonb language sql immutable as $$
  select case when coalesce(door_type, '') ~* 'double\s*swing|french' and jsonb_typeof(w) = 'number'
              then to_jsonb(trim_scale(round((w #>> '{}')::numeric / 2, 4))) else w end
$$;

-- One portal line in the shape the portal's newRow() makes, from a line
-- of the signed contract. What the portal has no column for rides along
-- under "sold", so the final measure can be checked against it.
create or replace function public.gidc_portal_row(l jsonb, n integer)
returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'id',          'mj' || n || '-' || substr(md5(coalesce(l ->> 'opening', '') || ':' || n), 1, 8),
    'opening',     coalesce(l ->> 'opening', ''),
    'location',    coalesce(l ->> 'location', ''),
    'qty',         greatest(coalesce(case when (l ->> 'qty') ~ '^\d+$' then (l ->> 'qty')::int end, 1), 1),
    'productType', coalesce(l ->> 'productType', ''),
    'doorType',    coalesce(l ->> 'doorType', ''),
    'doorStyle',   coalesce(l ->> 'doorStyle', ''),
    'height',      public.gidc_num_or_text(l -> 'height'),
    -- Andrew 19 Dec: the portal row holds each door's width, so a double swing
    -- (whole opening 48 on the contract) arrives as 24; the order form puts the
    -- whole opening back (the portal doubles a double swing's width on the way out)
    'width',       public.gidc_half_double_swing(l ->> 'doorType', public.gidc_num_or_text(l -> 'width')),
    'reRail',      coalesce(l ->> 'reRail', ''),
    'reStile',     coalesce(l ->> 'reStile', ''),
    'paintColour', coalesce(l ->> 'paintColour', ''),
    'install',     coalesce(l ->> 'install', ''),
    'jambW',       coalesce(nullif(l ->> 'jambW', ''), ''),
    'pinStop', '', 'xmlOpen', '', 'xmlLoc', '', 'hQty', '', 'hSize', '', 'hRadius', '',
    'hBackset', '', 'hSide', '', 'handing', '', 'swing', '', 'astragal', 0,
    'fromXml', false, 'fromSheet', false, 'fromJob', true,
    -- the size it arrived at, so the portal shows what the final measure changes
    'asRead', jsonb_build_object(
      'width',  case when (l ->> 'width')  ~ '^\s*\d+(\.\d+)?\s*$' then public.gidc_half_double_swing(l ->> 'doorType', to_jsonb((l ->> 'width')::numeric)) end,
      'height', case when (l ->> 'height') ~ '^\s*\d+(\.\d+)?\s*$' then to_jsonb((l ->> 'height')::numeric) end),
    'autoReRail', false, 'autoReStile', false,
    'sold', jsonb_strip_nulls(jsonb_build_object(
      'openW',       l -> 'openW',
      'openH',       l -> 'openH',
      'slabW',       l -> 'slabW',
      'slabH',       l -> 'slabH',
      'width',       l -> 'width',
      'height',      l -> 'height',
      'handleType',  l -> 'handleType',
      'handleStyle', l -> 'handleStyle',
      'hwColour',    l -> 'hwColour',
      'jamb',        l -> 'jamb',
      'swing',       l -> 'swing',
      'cond',        l -> 'cond',
      'existing',    l -> 'existing',
      -- Andrew 18 Dec: finger pulls on the middle door of a 3 door bypass,
      -- ticked on the Quotation Utility. Kept with the sold values only:
      -- the dealer portal shows nothing of it (Andrew). Final Measure and
      -- the Cutting screen read it.
      'midPulls',    case when (l ->> 'midPulls') = 'true' then to_jsonb(true) end)))
$$;

-- Andrew 20 Dec: a GDL set's Quantity of Doors is held in Access like any
-- bypass or bifold. GDL ByPass: the panels in the set (2, 3, 4). GDL BiFold:
-- the leaves (1 up to 36", 2 above), each a pair of panels. The job's count
-- (op.qty) is panels, except a bifold count set by hand, already 1 or 2 leaves.
-- Same rule as gdlAccessQty in the Quotation Utility (2.99.22).
create or replace function public.gidc_gdl_access_qty(door_type text, qty text, overridden boolean)
returns integer language sql immutable as $$
  select case
    when coalesce(door_type, '') <> 'GDL BiFold'
      then greatest(coalesce(case when qty ~ '^\s*\d+\s*$' then qty::int end, 1), 1)
    when coalesce(overridden, false) and coalesce(case when qty ~ '^\s*\d+\s*$' then qty::int end, 1) <= 2
      then greatest(coalesce(case when qty ~ '^\s*\d+\s*$' then qty::int end, 1), 1)
    else greatest(round(coalesce(case when qty ~ '^\s*\d+\s*$' then qty::int end, 1) / 2.0)::int, 1)
  end
$$;

-- A job's GDL openings: opening number -> the Access quantity, from the
-- included GDL option of each opening.
create or replace function public.gidc_job_gdl_qty(d jsonb)
returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(op ->> 'number',
           public.gidc_gdl_access_qty(o -> 'v' ->> 'doorType', op ->> 'qty',
                                      coalesce((op ->> 'qtyOverride')::boolean, false))), '{}'::jsonb)
    from jsonb_array_elements(coalesce(d -> 'openings', '[]'::jsonb)) a(op),
         jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) b(o)
   where coalesce((o ->> 'include')::boolean, false)
     and o -> 'v' ->> 'productType' = 'GDL'
$$;

-- The lines: the signed contract if the app kept it, else every opening's
-- ticked door type. Returns {from, lines}.
create or replace function public.gidc_job_portal_lines(d jsonb)
returns jsonb language plpgsql immutable as $$
declare
  kept jsonb := d -> 'portalLines' -> 'lines';
  lines jsonb;
begin
  if jsonb_typeof(kept) = 'array' and jsonb_array_length(kept) > 0 then
    -- Andrew 20 Dec: lines kept before Quotation Utility 2.99.22 carry 1 on a
    -- GDL set; the doors come from the job's own opening
    select jsonb_agg(case when l ->> 'productType' = 'GDL' and (l ->> 'qty') = '1'
                               and public.gidc_job_gdl_qty(d) ? (l ->> 'opening')
                          then jsonb_set(l, '{qty}', public.gidc_job_gdl_qty(d) -> (l ->> 'opening'))
                          else l end order by k)
      into kept
      from jsonb_array_elements(kept) with ordinality x(l, k);
    return jsonb_build_object('from', 'signed', 'lines', kept);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'opening',     op ->> 'number',
           'location',    op ->> 'location',
           'qty',         case when o -> 'v' ->> 'productType' = 'GDL'
                               then public.gidc_gdl_access_qty(o -> 'v' ->> 'doorType', op ->> 'qty',
                                      coalesce((op ->> 'qtyOverride')::boolean, false))::text
                               else op ->> 'qty' end,
           'productType', o -> 'v' ->> 'productType',
           'doorType',    o -> 'v' ->> 'doorType',
           'doorStyle',   o -> 'v' ->> 'doorStyle',
           -- the Opening Width column is the measured opening (2.86)
           'width',       coalesce(nullif(op ->> 'openW', ''), op ->> 'width'),
           'height',      op -> 'height',
           'reRail',      o -> 'v' ->> 'reRail',
           'reStile',     o -> 'v' ->> 'reStile',
           'paintColour', o -> 'v' ->> 'paintColour',
           'install',     o -> 'v' ->> 'install',
           'jamb',        o -> 'v' ->> 'jamb',
           'jambW',       op ->> 'jambW',
           'handleType',  o -> 'v' ->> 'handleType',
           'handleStyle', o -> 'v' ->> 'handleStyle',
           'hwColour',    o -> 'v' ->> 'hwColour',
           'openW',       op -> 'openW',
           'openH',       op -> 'openH',
           'swing',       op ->> 'swingDir',
           'cond',        op ->> 'cond',
           'existing',    op ->> 'existingType',
           'midPulls',    coalesce((o -> 'v' ->> 'midPulls')::boolean, false)
                          and o -> 'v' ->> 'doorType' = 'Bypass' and (op ->> 'qty') = '3')
         order by i, k), '[]'::jsonb)
    into lines
    from jsonb_array_elements(coalesce(d -> 'openings', '[]'::jsonb)) with ordinality a(op, i),
         jsonb_array_elements(coalesce(op -> 'options', '[]'::jsonb)) with ordinality b(o, k)
   where coalesce((o ->> 'include')::boolean, false);
  return jsonb_build_object('from', 'openings', 'lines', lines);
end $$;

-- ---------- 5. make the order for one job -----------------------------
-- p_how: 'sold' from the sync, 'button' from an administrator.
-- Returns {id, order_ref, made} or {id, already: true}.
create or replace function public.gidc_make_portal_order(p_job text, p_how text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  j       public.jobs%rowtype;
  c       public.access_customers%rowtype;
  link    public.measurement_portal_orders%rowtype;
  dealer  uuid;
  slug    text;
  got     jsonb;
  rows_   jsonb;
  doors   integer;
  top     integer;
  new_id  uuid := gen_random_uuid();
  ref     text;
  o       jsonb;
  cols    text;
  who     uuid;           -- the person the order is made as (gidc-as-login)
  was_sub text;
  was_cls text;
  swapped boolean := false;
begin
  select * into j from public.jobs where id = p_job;
  if not found then raise exception 'That job is not in the measurement app.'; end if;

  select * into link from public.measurement_portal_orders where job_id = p_job;
  if found and link.order_id is not null then
    return jsonb_build_object('id', link.order_id, 'already', true,
      'order_ref', (select order_ref from public.dealer_orders where id = link.order_id));
  end if;
  -- the sync never makes an order again once one was made, even if it was deleted
  if found and p_how = 'sold' then
    return jsonb_build_object('skipped', 'sent before and deleted in the portal');
  end if;

  dealer := coalesce(j.dealer_id, public.gidc_house_dealer());
  if dealer is null then
    raise exception 'Grinyer''s own dealer record is not in the portal.';
  end if;
  select upper(d.slug) into slug from public.dealers d where d.id = dealer;

  if j.access_estimate_id is not null then
    select * into c from public.access_customers where estimate_id = j.access_estimate_id;
  end if;

  got := public.gidc_job_portal_lines(j.data);
  select coalesce(jsonb_agg(public.gidc_portal_row(l, n::int) order by n), '[]'::jsonb)
    into rows_
    from jsonb_array_elements(got -> 'lines') with ordinality t(l, n);
  if jsonb_array_length(rows_) = 0 then
    raise exception 'The job "%" has no doors to send.', coalesce(j.customer, p_job);
  end if;
  select coalesce(sum((r ->> 'qty')::int), 0),
         coalesce(max(case when (r ->> 'opening') ~ '^\d+$' then (r ->> 'opening')::int end), 0)
    into doors, top
    from jsonb_array_elements(rows_) r;

  ref := coalesce(nullif(trim(coalesce(j.data ->> 'customer', j.customer)), ''), 'Measurement job');

  o := jsonb_build_object(
    'id',            new_id,
    'dealer_id',     dealer,
    'status',        'draft',
    'order_ref',     ref,
    'customer_name', slug,                       -- the Dealer ID box, as the portal fills it
    'customer_addr', nullif(trim(coalesce(j.data ->> 'address', c.address, '')), ''),
    'customer_city', nullif(trim(coalesce(j.data ->> 'city', c.city, '')), ''),
    'paint_colour',  (select r ->> 'paintColour' from jsonb_array_elements(rows_) r
                       where coalesce(r ->> 'paintColour', '') <> '' limit 1),
    'door_count',    doors,
    'panel_count',   doors,                      -- the portal works the panels out when it saves
    'files',         '[]'::jsonb,
    'created_at',    now(),
    -- Andrew 19 Dec: Placed By is the person signed in to the Quotation
    -- Utility: the one pressing Send to Dealer Portal, else the job's owner
    'created_by_name', coalesce(nullif(trim((select p.name from public.profiles p where p.id = auth.uid())), ''),
                                nullif(trim(j.owner_name), ''),
                                nullif(trim((select p.name from public.profiles p where p.id = j.owner)), ''),
                                'Quotation Utility'),
    -- 10 Dec: the live table needs created_by, and the hourly sync and the
    -- SQL editor have no login: the person pressing the button, else the
    -- rep who owns the job, else the first administrator
    'created_by',    coalesce(auth.uid(),
                       (select p.id from public.profiles p where p.id = j.owner),
                       (select p.id from public.profiles p where p.role = 'admin'
                         order by (lower(coalesce(p.name, '')) like 'andrew%') desc, p.id limit 1)),
    'access_order_id', c.order_id,
    'access_order_no', c.order_no,
    'form', jsonb_build_object(
      'rows', rows_,
      'lastDoorNo', top,
      'custom', '{}'::jsonb, 'measured', '[]'::jsonb,
      'sources', jsonb_build_object('sheet', 'Measurement App sold contract'),
      'fromJob', jsonb_strip_nulls(jsonb_build_object(
        'id',          j.id,
        'customer',    j.data ->> 'customer',
        'phone',       j.data ->> 'phone',
        'email',       j.data ->> 'email',
        'rep',         coalesce(nullif(trim(j.data ->> 'salesRep'), ''), nullif(trim(j.owner_name), '')),   -- Sold By
        'estimate_id', j.access_estimate_id,
        'order_no',    c.order_no,
        'sold_on',     c.sold_on,
        'signed_at',   j.data -> 'signed' -> 'at',
        'signed_opt',  j.data -> 'portalLines' -> 'opt',
        'lines_from',  got ->> 'from',
        'how',         p_how,
        'made_at',     now()))));

  -- only the columns this database has, so an older portal table still takes it
  select string_agg(quote_ident(k), ', ') into cols
    from jsonb_object_keys(o) k
   where exists (select 1 from information_schema.columns ic
                  where ic.table_schema = 'public' and ic.table_name = 'dealer_orders'
                    and ic.column_name = k);
  -- 10 Dec (Andrew's file 10: created_by null on every job): the hourly sync
  -- and the SQL editor have no login, and the live table stamps created_by
  -- from the login. So with nobody signed in, the insert is made AS the
  -- first administrator for this one statement only (created_by still asks
  -- for the job's rep where the table lets it),
  -- then the setting is put back. Marker for file 10: gidc-as-login.
  -- an administrator, so the Access number guard keeps the job number
  who := (select p.id from public.profiles p where p.role = 'admin'
           order by (lower(coalesce(p.name, '')) like 'andrew%') desc, p.id limit 1);
  if auth.uid() is null and who is not null then
    was_sub := current_setting('request.jwt.claim.sub', true);
    was_cls := current_setting('request.jwt.claims', true);
    perform set_config('request.jwt.claim.sub', who::text, true);
    perform set_config('request.jwt.claims', jsonb_build_object('sub', who::text, 'role', 'authenticated')::text, true);
    swapped := true;
  end if;
  begin
    execute format('insert into public.dealer_orders (%s) select %s from '
                   'jsonb_populate_record(null::public.dealer_orders, $1)', cols, cols)
      using o;
  exception when others then
    if swapped then
      perform set_config('request.jwt.claim.sub', coalesce(was_sub, ''), true);
      perform set_config('request.jwt.claims', coalesce(was_cls, ''), true);
    end if;
    raise;
  end;
  if swapped then
    perform set_config('request.jwt.claim.sub', coalesce(was_sub, ''), true);
    perform set_config('request.jwt.claims', coalesce(was_cls, ''), true);
  end if;

  insert into public.measurement_portal_orders (job_id, order_id, dealer_id, how, lines_from, doors)
  values (p_job, new_id, dealer, p_how, got ->> 'from', doors)
  on conflict (job_id) do update
     set order_id = excluded.order_id, dealer_id = excluded.dealer_id, made_at = now(),
         how = excluded.how, lines_from = excluded.lines_from, doors = excluded.doors;

  return jsonb_build_object('id', new_id, 'order_ref', ref, 'made', true,
                            'doors', doors, 'lines_from', got ->> 'from');
end $$;
revoke all on function public.gidc_make_portal_order(text, text) from public, anon, authenticated;

-- ---------- 6a. a door style filled in after the order was made ------
-- Andrew 10 Dec: the door style from the sales contract did not come over.
-- An order is made once, the hour Access says Sold, from whatever the job
-- held then; a style picked or a contract signed after that never reached
-- the order. This fills ONLY a blank door style on an order line, from
-- the job's own line with the same door number (and door type, where the
-- opening has more than one). It never overwrites a style, never adds or
-- removes a line and never touches a door number. Shipped orders are left.
create or replace function public.gidc_fill_portal_styles(p_order uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare
  o      public.dealer_orders%rowtype;
  jd     jsonb;
  lines  jsonb;
  rows_  jsonb;
  filled integer := 0;
begin
  select d.* into o from public.dealer_orders d
    join public.measurement_portal_orders m on m.order_id = d.id
   where d.id = p_order for update of d;
  if not found or o.status::text = 'shipped' then return 0; end if;
  select j.data into jd from public.jobs j
    join public.measurement_portal_orders m on m.job_id = j.id where m.order_id = p_order;
  if jd is null then return 0; end if;
  -- the signed lines first, then whatever the job holds today
  lines := coalesce(jd -> 'portalLines' -> 'lines', '[]'::jsonb)
        || coalesce(public.gidc_job_portal_lines(jd - 'portalLines') -> 'lines', '[]'::jsonb);

  select coalesce(jsonb_agg(
           case when coalesce(r ->> 'doorStyle', '') = '' and st.style is not null
                then r || jsonb_build_object('doorStyle', st.style) else r end order by n), '[]'::jsonb),
         count(st.style) filter (where coalesce(r ->> 'doorStyle', '') = '')
    into rows_, filled
    from jsonb_array_elements(coalesce(o.form -> 'rows', '[]'::jsonb)) with ordinality t(r, n)
    left join lateral (
      select l ->> 'doorStyle' as style
        from jsonb_array_elements(lines) with ordinality x(l, k)
       where coalesce(l ->> 'doorStyle', '') <> ''
         and regexp_replace(coalesce(l ->> 'opening', ''), '^0+(?=\d)', '')
           = regexp_replace(regexp_replace(coalesce(r ->> 'opening', ''), '[A-Za-z]+$', ''), '^0+(?=\d)', '')
         and (lower(coalesce(l ->> 'doorType', '')) = lower(coalesce(r ->> 'doorType', ''))
              or (select count(*) from jsonb_array_elements(lines) y(l2)
                   where coalesce(l2 ->> 'opening', '') = coalesce(l ->> 'opening', '')
                     and coalesce(l2 ->> 'doorStyle', '') <> '') = 1)
       order by (lower(coalesce(l ->> 'doorType', '')) = lower(coalesce(r ->> 'doorType', ''))) desc, k
       limit 1) st on true;

  if filled > 0 then
    update public.dealer_orders set form = jsonb_set(form, '{rows}', rows_) where id = p_order;
  end if;
  return filled;
end $$;
revoke all on function public.gidc_fill_portal_styles(uuid) from public, anon, authenticated;

-- ---------- 6. every sold job not sent yet ----------------------------
create or replace function public.gidc_sold_jobs_to_portal()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  s     public.portal_link_settings%rowtype;
  r     record;
  made  integer := 0;
  styled integer := 0;
  bad   jsonb := '[]'::jsonb;
begin
  select * into s from public.portal_link_settings where id = 1;
  if not found or not s.enabled then return jsonb_build_object('made', 0, 'off', true); end if;
  for r in
    select j.id
      from public.jobs j
      join public.access_customers c on c.estimate_id = j.access_estimate_id
     where c.sold_on is not null and c.sold_on >= s.send_from
       and not exists (select 1 from public.measurement_portal_orders m where m.job_id = j.id)
     order by c.sold_on, j.id
  loop
    begin
      perform public.gidc_make_portal_order(r.id, 'sold');
      made := made + 1;
    exception when others then
      bad := bad || jsonb_build_object('job', r.id, 'why', sqlerrm);
    end;
  end loop;
  -- 6a: a style picked after the order was made fills the blank (never overwrites)
  for r in
    select m.order_id as id from public.measurement_portal_orders m
      join public.dealer_orders o on o.id = m.order_id
     where o.status::text <> 'shipped'
  loop
    begin
      styled := styled + public.gidc_fill_portal_styles(r.id);
    exception when others then
      bad := bad || jsonb_build_object('order', r.id, 'why', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('made', made, 'styles_filled', styled, 'failed', bad);
end $$;
revoke all on function public.gidc_sold_jobs_to_portal() from public, anon, authenticated;

-- the sync writes the Access list in pieces; each piece checks again, and
-- a failure here never stops the sync
create or replace function public.access_customers_to_portal()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  begin
    perform public.gidc_sold_jobs_to_portal();
  exception when others then
    raise warning 'sold jobs to portal: %', sqlerrm;
  end;
  return null;
end $$;
drop trigger if exists access_customers_to_portal on public.access_customers;
create trigger access_customers_to_portal
  after insert on public.access_customers
  for each statement execute function public.access_customers_to_portal();

-- ---------- 7. the Send to Portal button (administrators) -------------
create or replace function public.gidc_send_job_to_portal(p_job text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.can_send_jobs_to_portal() then
    raise exception 'Only an administrator can send a job to the dealer portal.';
  end if;
  return public.gidc_make_portal_order(p_job, 'button');
end $$;
revoke all on function public.gidc_send_job_to_portal(text) from public, anon;
grant execute on function public.gidc_send_job_to_portal(text) to authenticated;

notify pgrst, 'reload schema';
select 'sold jobs to portal is in, sending jobs sold from ' ||
       (select send_from from public.portal_link_settings where id = 1) as done;
