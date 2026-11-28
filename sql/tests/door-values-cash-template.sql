-- ====================================================================
--  DOOR INVENTORY VALUES: THE CASH PRICE TIMES ONE MULTIPLIER
--  Run this in the Supabase SQL editor after door-inventory.sql and
--  inventory-value.sql. Safe to run twice: it only fills a value that
--  is blank, so a value typed on the Door Inventory page, or filled by
--  an earlier run, is never changed.
-- ====================================================================
--
--  Andrew, 28 November: there is no table of our cost for each door, so
--  a blank door value is the quote sheet's Cash price (contract workbook
--  v21, Pricing - Cash) times a multiplier he gives. Every value filled
--  here is marked "Estimated, Cash price x 0.7", so the screens say it
--  is not our real cost yet. Typing a value on the Door Inventory page
--  takes the mark off.
--
--  How a line finds its Cash price, as the quote sheet prices a door:
--    style   the line's style, ignoring case, spaces and punctuation,
--            with the names that differ between the price list and the
--            quote sheet matched below (Rasario is Rosario, 2 panel
--            shaker is 2 Panel True Shaker and so on)
--    height  6/8 up to 80" (a line with no height is taken as 6/8, and
--            the list says so), 7/0 up to 84", 8/0 up to 96". Over 96"
--            has no price.
--    core    Hollow, Solid, Bifold, or 1.75 (the Fire column). A line
--            with no core is Hollow, or Solid where the quote sheet has
--            no hollow price for that style.
--  Width does not change the price.
--
--  At the end it lists every line: the value it has and where from, or
--  why it has none, so the doors still to price are in one list.
-- ====================================================================

-- THE ONE NUMBER TO CHANGE: what we pay as a share of the Cash price.
-- 0.70 means our cost is 70% of the Cash price. Andrew, 28 November: 0.7,
-- one time, to be updated later. This file reads the quote sheet's Cash
-- prices from the copy below and never changes the price list.
drop table if exists door_cash_multiplier;
create temporary table door_cash_multiplier as select 0.70::numeric as m;
-- ====================================================================

do $$
begin
  if (select m from door_cash_multiplier) is null or (select m from door_cash_multiplier) <= 0
     or (select m from door_cash_multiplier) > 2 then
    raise exception 'Put the multiplier in first, on the line under THE ONE NUMBER TO CHANGE.';
  end if;
  if to_regclass('public.door_inventory') is null then
    raise exception 'Run door-inventory.sql first. door_inventory is not here yet.';
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'door_inventory' and column_name = 'unit_value') then
    raise exception 'Run inventory-value.sql first. door_inventory has no unit_value yet.';
  end if;
end $$;

-- where a value came from; blank means typed by somebody
alter table public.door_inventory add column if not exists value_source text;
comment on column public.door_inventory.value_source is
  'Where unit_value came from when it was not typed, such as "Estimated, Cash price x 0.7", a stand in until our cost is put in. '
  'Blank when typed on the page.';

-- typing a value on the page takes the mark off
create or replace function public.door_inventory_value_source()
returns trigger language plpgsql as $$
begin
  if new.unit_value is distinct from old.unit_value and new.value_source is not distinct from old.value_source then
    new.value_source := null;
  end if;
  return new;
end $$;
drop trigger if exists door_inventory_value_source on public.door_inventory;
create trigger door_inventory_value_source before update on public.door_inventory
  for each row execute function public.door_inventory_value_source();

-- the quote sheet's Pricing - Cash, v21 (style, height, core, cash price)
drop table if exists door_cash;
create temporary table door_cash (style text, band text, core text, cash numeric);
insert into door_cash values
__CASH_ROWS__;

-- names that differ between the price list and the quote sheet
drop table if exists door_cash_name;
create temporary table door_cash_name (inventory text, sheet text);
insert into door_cash_name values
  ('Rasario', 'Rosario'), ('Samish', 'Samish (Smooth)'),
  ('1 panel shaker', '1 Panel True Shaker'), ('2 panel shaker', '2 Panel True Shaker'),
  ('3 panel shaker', '3 Panel Equal Shaker'), ('4 panel shaker', '4 Panel True Shaker'),
  ('5 panel shaker', '5 Panel True Shaker'), ('1-sided Mirror', '1 Lite Mirror'),
  ('2-sided Mirror', '1 Lite Mirror Double Sided');

drop table if exists door_value_try;
create temporary table door_value_try as
with cash as (
  select lower(regexp_replace(style, '[^A-Za-z0-9]', '', 'g')) as st, band, core, cash from door_cash
),
names as (
  select lower(regexp_replace(inventory, '[^A-Za-z0-9]', '', 'g')) as k,
         lower(regexp_replace(sheet, '[^A-Za-z0-9]', '', 'g')) as v from door_cash_name
),
lines as (
  select d.id, d.style, d.width_in, d.height_in, d.core, d.qty, d.notes,
         coalesce(n.v, lower(regexp_replace(d.style, '[^A-Za-z0-9]', '', 'g'))) as st,
         case when coalesce(d.height_in, 0) <= 0 then '6/8'
              when d.height_in <= 80.05 then '6/8'
              when d.height_in <= 84.05 then '7/0'
              when d.height_in <= 96.05 then '8/0'
              else null end as band
    from public.door_inventory d
    left join names n on n.k = lower(regexp_replace(d.style, '[^A-Za-z0-9]', '', 'g'))
),
cored as (
  select l.*,
         case when coalesce(l.core, '') in ('', 'Hollow')
                   and not exists (select 1 from cash c where c.st = l.st and c.core = 'Hollow' and c.band = l.band)
                   and exists (select 1 from cash c where c.st = l.st and c.core = 'Solid' and c.band = l.band) then 'Solid'
              when coalesce(l.core, '') = '' then 'Hollow'
              else l.core end as ck
    from lines l
)
select c.id, c.band, c.ck, round(p.cash * (select m from door_cash_multiplier), 2) as value,
       case when lower(c.style) = 'other' then 'Style not on the quote sheet' || coalesce(' (' || c.notes || ')', '')
            when c.band is null then 'Over 96 inches high: the quote sheet has no price'
            when not exists (select 1 from cash q where q.st = c.st) then 'Style not on the quote sheet'
            when p.cash is null then 'No Cash price for ' || c.band || ' ' || c.ck
            else null end as why_not
  from cored c
  left join cash p on p.st = c.st and p.band = c.band and p.core = c.ck;

update public.door_inventory d
   set unit_value = t.value, value_source = 'Estimated, Cash price x ' || trim(trailing '0' from (select m from door_cash_multiplier)::text)
  from door_value_try t
 where t.id = d.id and d.unit_value is null and t.value is not null;

notify pgrst, 'reload schema';

-- every line, the doors still to price first
select d.style, d.width_in as width, d.height_in as height, coalesce(d.core, '') as core, d.qty,
       d.unit_value as value_each,
       case when d.unit_value is null then '' else coalesce(d.value_source, 'Typed') end as value_from,
       case when d.unit_value is null then coalesce(t.why_not, 'No price')
            when d.height_in is null and d.value_source like 'Estimated%' then 'Height not recorded, priced as 6/8'
            else '' end as note
  from public.door_inventory d join door_value_try t on t.id = d.id
 order by (d.unit_value is null) desc, d.style, d.width_in, d.height_in;
