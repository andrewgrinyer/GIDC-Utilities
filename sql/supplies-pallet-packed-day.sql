-- ====================================================================
--  PACKAGING: a pallet comes off stock on the day it was PACKED
--  (Tools 3.23, Andrew 17 December). Safe to run twice: it only replaces
--  one read only function, supply_pallet_use. The same function is in
--  supplies.sql, so running that file later keeps this.
-- ====================================================================

-- WHAT THE PALLETS USED (Andrew, 27 November: one shipping pallet for
-- every packed pallet, foam for every door on it, all of it known in the
-- dealer portal). One row per pallet with at least one order on it: its
-- name, its doors and the foam they take, on the day it was packed.
-- A door is a level on the pallet, as the portal counts them: one per
-- door on the line, a bifold pair being one. Foam is the door's height
-- on the order plus 12". Read by the Packaging Materials page, which
-- takes stock down by it the way the Access schedule does. Empty when
-- the portal's pallet tables are not in this database.
--
-- THE DAY IS THE PACKING DAY, NOT THE DAY THE PALLET WAS MADE (Andrew,
-- 17 December: three skids packed, stock still showed 6). A pallet made
-- in the portal on 26 November for Chicago had its orders packed on 17
-- December, so going by the day it was made it fell before the 27
-- November count and never came off stock. The day is now the first
-- Packaging Date in Access of the orders on it (the day the skid was
-- started on the floor; an order added to it later does not move it),
-- never before the day it was made. A pallet whose orders have no
-- Packaging Date keeps the day it was made. A pallet whose orders are
-- all still to be packed is not used yet.
create or replace function public.supply_pallet_use(p_from date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb; packed boolean;
begin
  if not public.can_use_supplies() then raise exception 'not allowed'; end if;
  if to_regclass('public.pallets') is null or to_regclass('public.pallet_orders') is null
     or to_regclass('public.dealer_orders') is null then
    return '[]'::jsonb;
  end if;
  packed := to_regclass('public.access_dealer_orders') is not null
        and exists (select 1 from information_schema.columns
                     where table_schema = 'public' and table_name = 'dealer_orders' and column_name = 'access_order_id');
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
    ), days as (
      select p.id::text as pid, p.name, p.built_on, k.first_packed, k.waiting,
             case when k.first_packed is not null then greatest(p.built_on, k.first_packed)
                  when k.waiting then null
                  else p.built_on end as day
        from pallets p left join packs k on k.pid = p.id::text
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
  end) into out using p_from;
  return out;
end $$;
revoke all on function public.supply_pallet_use(date) from public, anon;
grant execute on function public.supply_pallet_use(date) to authenticated;
