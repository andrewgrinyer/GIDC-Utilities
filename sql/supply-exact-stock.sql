-- ====================================================================
--  EXACT STOCK ON HAND (Order Supplies and Paint, 22 December 2026)
--  SAFE TO RUN TWICE: columns are added "if not exists", the key is
--  changed only when it is still the old one, functions are "create or
--  replace". Run after sql/supplies.sql, sql/supplies-pallet-packed-day.sql,
--  sql/cutting.sql, sql/cut-stickers.sql, sql/finishing.sql and
--  sql/packing.sql. It replaces supply_schedule_load and supply_pallet_use,
--  so if supplies.sql or supplies-pallet-packed-day.sql is ever run again,
--  run this file after it.
--
--  Andrew, 22 December 2026: Order Supplies should show exactly how much
--  is on hand at that moment. Stock came off on the day a job was planned
--  for, never on what really happened. Now it comes off on what the shop
--  records:
--    pine, valances   that trim sticker scanned on Cutting (L, R, V)
--    rerail, astragal a door of the line scanned cut
--    sanding discs    the order's doors marked sanded on Finishing
--    primer, paint    the order's doors marked Primed / Painted on Finishing
--    pallets, foam    the first door scanned onto the pallet on Packing
--    hardware         the order's booked install day (Andrew: "the day of
--                     install"); dealer orders have none
--  The planned day stays the day it is needed, so ordering is never later.
--  A job that is never scanned still comes off on its planned day, as
--  before; one the shop has started scanning waits up to a week for the
--  scan (the page has these rules, in stockOf / takenOn).
--
--  WHAT IS HERE
--    supply_schedule.line_id, part, install_on   what takes a line off
--    supply_schedule_load()   keeps them (an old sync sending none still works)
--    supply_items.taken_step  sanding discs: sand or final_sand
--    supply_taken(p_from)     per schedule line, the scan day facts
--    paint_taken(p_from)      per order, first Primed and Painted marks
--    supply_pallet_use()      a pallet's day is its first Packing scan
-- ====================================================================

-- ---------- 1. what takes a schedule line off -------------------------
alter table public.supply_schedule add column if not exists line_id integer not null default 0;
alter table public.supply_schedule add column if not exists part text not null default '';
alter table public.supply_schedule add column if not exists install_on date;
do $$
begin
  if not exists (select 1 from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = any(i.indkey)
                  where i.indrelid = 'public.supply_schedule'::regclass and i.indisprimary and a.attname = 'part') then
    alter table public.supply_schedule drop constraint if exists supply_schedule_pkey;
    alter table public.supply_schedule add primary key (access_order_id, uses, spec, line_id, part);
  end if;
end $$;
comment on column public.supply_schedule.part is
  'What takes it off stock: L, R or V (that trim sticker scanned on Cutting), '
  'door (a door of line_id scanned cut), finish (the order marked on '
  'Finishing), install (the order''s install day), empty (the planned day).';

create or replace function public.supply_schedule_load(p_rows jsonb, p_keep_before date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare removed int; added int;
begin
  if jsonb_typeof(p_rows) <> 'array' then raise exception 'rows must be a list'; end if;

  delete from supply_schedule s
   where s.need_on >= p_keep_before
      or s.access_order_id in (select (r->>'order_id')::int from jsonb_array_elements(p_rows) r);
  get diagnostics removed = row_count;

  -- Andrew, 3 December: Matte Black hinges are supplied in place of Aged
  -- Bronze, so a job asking for Aged Bronze hinges takes Black ones.
  -- Hinges only: finger pulls and flush bolts keep their finish.
  with r as (
    select (x->>'order_id')::int as o, x->>'uses' as u,
           case when x->>'uses' = 'hinge'
                then replace(coalesce(btrim(x->>'spec'), ''), 'finish=Aged Bronze', 'finish=Black')
                else coalesce(btrim(x->>'spec'), '') end as sp,
           coalesce(nullif(x->>'line', '')::int, 0) as ln,
           coalesce(btrim(x->>'part'), '') as pt, x
      from jsonb_array_elements(p_rows) x
  ), a as (
    select o, u, sp, ln, pt, max(x->>'order_no') as order_no, max(x->>'job') as job,
           max((x->>'need_on')::date) as need_on,
           max(nullif(x->>'install_on', '')::date) as install_on,
           sum(coalesce((x->>'amount')::numeric, 0)) as amount
      from r group by o, u, sp, ln, pt
  ), c as (
    select o, u, sp, ln, pt, array_agg(v::numeric order by v::numeric desc) as cuts
      from r, jsonb_array_elements_text(coalesce(x->'cuts', '[]'::jsonb)) v
     group by o, u, sp, ln, pt
  )
  insert into supply_schedule (access_order_id, uses, spec, line_id, part, order_no, job, need_on, install_on, amount, cuts, pulled_at)
  select a.o, a.u, a.sp, a.ln, a.pt, a.order_no, a.job, a.need_on, a.install_on, a.amount, coalesce(c.cuts, '{}'), now()
    from a left join c on c.o = a.o and c.u = a.u and c.sp = a.sp and c.ln = a.ln and c.pt = a.pt
   where a.need_on is not null;
  get diagnostics added = row_count;

  return jsonb_build_object('removed', removed, 'added', added);
end $$;
revoke all on function public.supply_schedule_load(jsonb, date) from public, anon, authenticated;
do $$ begin
  execute 'grant execute on function public.supply_schedule_load(jsonb, date) to service_role';
exception when undefined_object then null;
end $$;

-- ---------- 2. which Finishing step uses an item ------------------------
-- Sanding discs are counted per door. Andrew, 23 November: 240 grit, 4
-- doors a disc; 320 grit, 10 doors a disc. My reading (22 December, told
-- to Andrew): 240 is used on the Initial Sand, 320 on the Final Sand.
alter table public.supply_items add column if not exists taken_step text;
alter table public.supply_items drop constraint if exists supply_items_taken_step_ok;
alter table public.supply_items add constraint supply_items_taken_step_ok
  check (taken_step is null or taken_step in ('sand', 'final_sand'));
update public.supply_items set taken_step = 'sand'
 where uses = 'doors' and taken_step is null and per_unit = 200;
update public.supply_items set taken_step = 'final_sand'
 where uses = 'doors' and taken_step is null and per_unit = 500;

-- ---------- 3. the scan facts for each schedule line --------------------
-- One row per schedule line needed on or after p_from (or installed on or
-- after it): the first day its piece was scanned, and whether the shop
-- has scanned anything on the order at all. Days are Toronto days.
create or replace function public.supply_taken(p_from date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb; cutting boolean; finishing boolean;
begin
  if not public.can_use_supplies() then raise exception 'not allowed'; end if;
  cutting := to_regclass('public.cut_scans') is not null;
  finishing := to_regclass('public.finish_marks') is not null;
  execute format($q$
    with s as (
      select * from supply_schedule
       where need_on >= $1 or install_on >= $1
    ), cuts as (
      %s
    ), fin as (
      %s
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'o', s.access_order_id, 'u', s.uses, 'sp', s.spec, 'ln', s.line_id, 'pt', s.part,
             'scan_on', case when s.part in ('L', 'R', 'V') then
                               (select min(c.day) from cuts c where c.kind = 'trim' and c.line = s.line_id
                                   and (c.part = s.part or c.part is null))
                             when s.part = 'door' then
                               (select min(c.day) from cuts c where c.kind = 'door' and c.line = s.line_id) end,
             'cut_order', exists (select 1 from cuts c where c.o = s.access_order_id),
             'sand_on', case when s.part = 'finish' then
                          (select min(f.day) from fin f where f.o = s.access_order_id and f.step = 'sand') end,
             'final_on', case when s.part = 'finish' then
                          (select min(f.day) from fin f where f.o = s.access_order_id and f.step = 'final_sand') end,
             'fin_order', exists (select 1 from fin f where f.o = s.access_order_id)
           )), '[]'::jsonb)
      from s
  $q$,
  case when cutting then
    $c$select access_order_id as o, door_order_id as line, kind, part,
              (scanned_at at time zone 'America/Toronto')::date as day
         from cut_scans where state not in ('undo', 'undone', 'error')$c$
  else
    $c$select null::int as o, null::int as line, null::text as kind, null::text as part, null::date as day where false$c$
  end,
  case when finishing then
    $f$select access_order_id as o, step, (made_at at time zone 'America/Toronto')::date as day
         from finish_marks where state <> 'undone'$f$
  else
    $f$select null::int as o, null::text as step, null::date as day where false$f$
  end) into out using p_from;
  return out;
end $$;
revoke all on function public.supply_taken(date) from public, anon;
grant execute on function public.supply_taken(date) to authenticated;

-- Paint: per order, the first day a door was marked Primed and Painted on
-- Finishing. Read by the Paint page, which takes primer and colour off on
-- those days instead of the Scheduled Prime / Paint Date.
create or replace function public.paint_taken(p_from date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb;
begin
  if not public.can_use_paint() then raise exception 'not allowed'; end if;
  if to_regclass('public.finish_marks') is null then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object('o', o, 'prime_on', prime_on, 'paint_on', paint_on)), '[]'::jsonb)
    into out
    from (select access_order_id as o,
                 min((made_at at time zone 'America/Toronto')::date) filter (where step = 'prime') as prime_on,
                 min((made_at at time zone 'America/Toronto')::date) filter (where step = 'paint') as paint_on
            from finish_marks
           where state <> 'undone' and made_at >= p_from
           group by access_order_id) x;
  return out;
end $$;
revoke all on function public.paint_taken(date) from public, anon;
grant execute on function public.paint_taken(date) to authenticated;

-- ---------- 4. a pallet's day is its first Packing scan -----------------
-- Andrew, 22 December: pallets and foam come off the day they are packed.
-- The first door scanned onto the pallet on the Packing screen is that
-- day. A pallet packed before the Packing screen, or never scanned, keeps
-- the rule from 17 December below (first Access Packaging Date).
create or replace function public.supply_pallet_use(p_from date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb; packed boolean; scanned boolean;
begin
  if not public.can_use_supplies() then raise exception 'not allowed'; end if;
  if to_regclass('public.pallets') is null or to_regclass('public.pallet_orders') is null
     or to_regclass('public.dealer_orders') is null then
    return '[]'::jsonb;
  end if;
  packed := to_regclass('public.access_dealer_orders') is not null
        and exists (select 1 from information_schema.columns
                     where table_schema = 'public' and table_name = 'dealer_orders' and column_name = 'access_order_id');
  scanned := to_regclass('public.pack_marks') is not null;
  execute format($q$
    with lines as (
      select po.pallet_id::text as pid, o.id::text as oid, r
        from pallet_orders po
        join dealer_orders o on o.id::text = po.order_id::text
        left join lateral jsonb_array_elements(
               case when jsonb_typeof(o.form::jsonb -> 'rows') = 'array' then o.form::jsonb -> 'rows' else '[]'::jsonb end) r on true
    ), doors as (
      select pid,
             sum(case when r is null then 0
                      else greatest(1, coalesce(substring(r->>'qty' from '^\s*(\d+)')::int, 1)) end) as doors,
             sum(case when r is null then 0
                      else greatest(1, coalesce(substring(r->>'qty' from '^\s*(\d+)')::int, 1))
                         * (coalesce(substring(r->>'height' from '^\s*(\d+(?:\.\d+)?)')::numeric, 80) + 12) end) as foam
        from lines group by pid
    ), packs as (
      %s
    ), marks as (
      %s
    ), days as (
      select p.id::text as pid, p.name, p.built_on, k.first_packed, k.waiting,
             case when m.first_mark is not null then m.first_mark
                  when k.first_packed is not null then greatest(p.built_on, k.first_packed)
                  when k.waiting then null
                  else p.built_on end as day
        from pallets p left join packs k on k.pid = p.id::text
                       left join marks m on m.pid = p.id::text
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'pallet_id', y.pid, 'name', y.name, 'day', y.day, 'built_on', y.built_on,
             'doors', d.doors, 'foam_in', d.foam) order by y.day, y.name), '[]'::jsonb)
      from days y join doors d on d.pid = y.pid
     where y.day is not null and y.day >= $1
  $q$,
  case when packed then
    -- the first Packaging Date of its orders up to today; waiting = orders on
    -- it but none packed yet (every date still to come)
    $p$select po.pallet_id::text as pid,
              min(s.packed_on) filter (where s.packed_on <= current_date) as first_packed,
              bool_and(s.packed_on > current_date) as waiting
         from pallet_orders po
         join dealer_orders o on o.id::text = po.order_id::text
         left join access_dealer_orders s on s.order_id = o.access_order_id
        group by po.pallet_id::text$p$
  else
    $p$select null::text as pid, null::date as first_packed, null::boolean as waiting where false$p$
  end,
  case when scanned then
    -- the day the first door went on it on the Packing screen, Toronto time
    $m$select pallet_id::text as pid, min((made_at at time zone 'America/Toronto')::date) as first_mark
         from pack_marks where state = 'ok' group by pallet_id::text$m$
  else
    $m$select null::text as pid, null::date as first_mark where false$m$
  end) into out using p_from;
  return out;
end $$;
revoke all on function public.supply_pallet_use(date) from public, anon;
grant execute on function public.supply_pallet_use(date) to authenticated;
