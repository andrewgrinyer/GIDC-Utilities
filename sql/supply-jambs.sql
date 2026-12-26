-- SAFE TO RUN TWICE. Jamb stock comes off Order Supplies on Phase 1 jamb installs (Andrew 24 Dec 2026).
--
-- Run after sql/installer.sql (install_jobs.phase and jamb_takeoff) and sql/supplies.sql.
--
-- Andrew 24 Dec: "Jambs are already in the stock tool"; jamb jobs take stock
-- off. The four Shop Supplies jamb items (4 5/8 and 6 5/8, 7 ft and 8 ft,
-- FJP Primed) become uses = 'jamb' with a spec that names width and length.
-- What each opening takes comes ONLY from public.jamb_takeoff (owned by the
-- installer app, so the installer's materials list and stock never disagree):
-- three pieces per opening (hinge, strike, header; a double has two hinge legs
-- and a header), legs 7 ft for doors up to 80", 8 ft for 84" and 96"; header
-- 7 ft, 8 ft when the opening is wider than 84"; width 4 5/8 uses the 4 5/8
-- items, any other width 6 5/8.
--
-- When: the day of the Phase 1 jamb appointment (install_jobs.phase =
-- 'jambs'), the same rule as hardware on the install day. install_jobs only
-- holds yesterday to 13 days ahead and deletes old rows, so what came off is
-- written once into supply_jamb_taken, keyed by appointment and item, and
-- never changes after (a later move or cancel does not put it back; a count
-- fixes the number). A booking moved before its day simply moves.

-- ---------- 1. the items -----------------------------------------------------
alter table public.supply_items drop constraint if exists supply_items_ok;
alter table public.supply_items add constraint supply_items_ok
  check (btrim(shop_name) <> '' and btrim(unit) <> ''
         and (uses is null or uses in ('rerail', 'pine', 'valance_small', 'valance_large', 'doors',
                                       'astragal_7', 'astragal_8', 'hinge', 'track', 'roller_set',
                                       'floor_guide', 'finger_pull', 'flush_bolt',
                                       'pallet', 'door_foam', 'jamb'))
         and (uses is null or coalesce(per_unit, 0) > 0)
         and (per_unit is null or per_unit < 100000)
         and waste_pct >= 0 and waste_pct <= 100
         and (warn_qty is null or warn_qty >= 0)
         and (standard_order is null or standard_order >= 0)
         and (price is null or (price >= 0 and price < 10000000))
         and (order_step is null or (order_step > 0 and order_step < 100000)));

-- The live ids (read only check sql/checks/jamb-stock-items.sql, 24 Dec), the
-- same ids jamb_takeoff returns as stock_item. Only items still without a use
-- are touched, so a later hand change on the page is kept.
update public.supply_items i
   set uses = 'jamb', per_unit = 1, waste_pct = 0, spec = v.spec, updated_at = now(), updated_by = 'supply-jambs.sql'
  from (values ('cf26320c-a5b0-4c2c-8a3e-e8d4bb70d8cd'::uuid, 'width=4 5/8; length=7 ft'),
               ('de7ec892-7e79-4c76-ae4e-ec7b6cb38369'::uuid, 'width=4 5/8; length=8 ft'),
               ('39e8485c-fa28-4349-bcd4-d48bb7ac507a'::uuid, 'width=6 5/8; length=7 ft'),
               ('880ff27a-fb86-45ab-8c08-eeb0c3f98662'::uuid, 'width=6 5/8; length=8 ft')) v(id, spec)
 where i.id = v.id and i.uses is null;

-- Shims (Andrew 24 Dec: "1/6 bundle of shims per door jamb", added to Install
-- Supplies). jamb_takeoff gives one 'shims' row per jamb opening (a double
-- counts once) with this item as stock_item; per_unit 6 = openings a bundle.
-- Supplier, minimum and standard order are left blank for Andrew.
insert into public.supply_items (id, category, shop_name, unit, uses, spec, per_unit, waste_pct, sort, updated_by)
values ('6ccb0f74-3196-4035-a169-e8b0430b6f2b', 'install', 'Shims', 'bundle', 'jamb', 'shims', 6, 0, 10, 'supply-jambs.sql')
on conflict (id) do nothing;

-- ---------- 2. what came off, kept for good ---------------------------------
create table if not exists public.supply_jamb_taken (
  appt_id         integer not null,          -- Access Appointments.ApptID (install_jobs.appt_id)
  item_id         uuid not null references public.supply_items(id) on delete cascade,
  qty             integer not null check (qty > 0),
  day             date not null,             -- the appointment day it came off
  access_order_id integer,
  order_no        text,
  job             text,
  taken_at        timestamptz not null default now(),
  primary key (appt_id, item_id)
);
alter table public.supply_jamb_taken enable row level security;
revoke all on public.supply_jamb_taken from public, anon, authenticated;
comment on table public.supply_jamb_taken is
  'Jamb pieces taken off Order Supplies by each Phase 1 jamb appointment, written once on or after its day '
  'by supply_jamb_use from jamb_takeoff. Read through supply_jamb_use only.';

-- ---------- 3. taken and to come, for the Order Supplies page ---------------
-- Writes any appointment whose day has come and is not written yet, then
-- returns what came off from p_from and what is booked up to p_to (ahead).
create or replace function public.supply_jamb_use(p_from date, p_to date)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare today date := (now() at time zone 'America/Toronto')::date; out jsonb;
begin
  if not public.can_use_supplies() then raise exception 'not allowed'; end if;
  if to_regclass('public.install_jobs') is null or to_regprocedure('public.jamb_takeoff(text)') is null
     or not exists (select 1 from information_schema.columns
                     where table_schema = 'public' and table_name = 'install_jobs' and column_name = 'phase') then
    return '[]'::jsonb;
  end if;

  execute $q$
    insert into supply_jamb_taken (appt_id, item_id, qty, day, access_order_id, order_no, job)
    select j.appt_id, t.stock_item, sum(t.qty)::int, j.day, j.access_order_id, j.order_no,
           nullif(btrim(coalesce(j.client, concat_ws(' ', j.first_name, j.last_name))), '')
      from install_jobs j
      cross join lateral jamb_takeoff(j.order_no) t
      join supply_items i on i.id = t.stock_item and i.uses = 'jamb'
     where j.phase = 'jambs' and j.day <= $1 and j.order_no is not null
       and t.stock_item is not null and coalesce(t.qty, 0) > 0
     group by j.appt_id, t.stock_item, j.day, j.access_order_id, j.order_no, j.client, j.first_name, j.last_name
    on conflict (appt_id, item_id) do nothing
  $q$ using today;

  execute $q$
    with taken as (
      select x.appt_id, x.item_id, x.qty, x.day, x.access_order_id, x.order_no, x.job, false as ahead
        from supply_jamb_taken x where x.day >= $1
    ), ahead as (
      select j.appt_id, t.stock_item as item_id, sum(t.qty)::int as qty, j.day, j.access_order_id, j.order_no,
             nullif(btrim(coalesce(j.client, concat_ws(' ', j.first_name, j.last_name))), '') as job, true as ahead
        from install_jobs j
        cross join lateral jamb_takeoff(j.order_no) t
       where j.phase = 'jambs' and j.day > $3 and j.day <= $2 and j.order_no is not null
         and t.stock_item is not null and coalesce(t.qty, 0) > 0
       group by j.appt_id, t.stock_item, j.day, j.access_order_id, j.order_no, j.client, j.first_name, j.last_name
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'appt_id', r.appt_id, 'item_id', r.item_id, 'spec', i.spec, 'qty', r.qty, 'day', r.day,
             'access_order_id', r.access_order_id, 'order_no', r.order_no, 'job', r.job, 'ahead', r.ahead)
             order by r.day, r.appt_id), '[]'::jsonb)
      from (select * from taken union all select * from ahead) r
      join supply_items i on i.id = r.item_id
  $q$ into out using p_from, p_to, today;
  return out;
end $$;
revoke all on function public.supply_jamb_use(date, date) from public, anon;
grant execute on function public.supply_jamb_use(date, date) to authenticated;
comment on function public.supply_jamb_use(date, date) is
  'Jamb pieces off Order Supplies: writes Phase 1 jamb appointments whose day has come into supply_jamb_taken '
  '(once), returns taken rows from p_from plus booked ones up to p_to (ahead). Pieces from jamb_takeoff only.';
