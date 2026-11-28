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
  ('Columbia', '6/8', 'Hollow', 112.82),
  ('Columbia', '6/8', 'Solid', 218.34),
  ('Columbia', '6/8', 'Bifold', 138.57),
  ('Columbia', '6/8', '1.75', 269.53),
  ('Columbia', '7/0', 'Hollow', 143.19),
  ('Columbia', '7/0', 'Solid', 252.34),
  ('Columbia', '7/0', 'Bifold', 162.58),
  ('Columbia', '7/0', '1.75', 283.98),
  ('Columbia', '8/0', 'Hollow', 213.72),
  ('Columbia', '8/0', 'Solid', 318.41),
  ('Columbia', '8/0', 'Bifold', 236.12),
  ('Columbia', '8/0', '1.75', 352.34),
  ('Bonneville', '6/8', 'Hollow', 112.82),
  ('Bonneville', '6/8', 'Solid', 218.34),
  ('Bonneville', '6/8', 'Bifold', 138.57),
  ('Bonneville', '6/8', '1.75', 269.53),
  ('Bonneville', '7/0', 'Hollow', 143.19),
  ('Bonneville', '7/0', 'Solid', 252.34),
  ('Bonneville', '7/0', 'Bifold', 162.58),
  ('Bonneville', '7/0', '1.75', 283.98),
  ('Bonneville', '8/0', 'Hollow', 213.72),
  ('Bonneville', '8/0', 'Solid', 318.41),
  ('Bonneville', '8/0', 'Bifold', 236.12),
  ('Bonneville', '8/0', '1.75', 352.34),
  ('Kingston', '6/8', 'Hollow', 112.82),
  ('Kingston', '6/8', 'Solid', 218.34),
  ('Kingston', '6/8', 'Bifold', 138.57),
  ('Kingston', '6/8', '1.75', 269.53),
  ('Kingston', '7/0', 'Hollow', 143.19),
  ('Kingston', '7/0', 'Solid', 252.34),
  ('Kingston', '7/0', 'Bifold', 162.58),
  ('Kingston', '7/0', '1.75', 283.98),
  ('Kingston', '8/0', 'Hollow', 213.72),
  ('Kingston', '8/0', 'Solid', 318.41),
  ('Kingston', '8/0', 'Bifold', 236.12),
  ('Kingston', '8/0', '1.75', 352.34),
  ('Rosario', '6/8', 'Hollow', 112.82),
  ('Rosario', '6/8', 'Solid', 218.34),
  ('Rosario', '6/8', 'Bifold', 138.57),
  ('Rosario', '6/8', '1.75', 269.53),
  ('Rosario', '7/0', 'Hollow', 143.19),
  ('Rosario', '7/0', 'Solid', 252.34),
  ('Rosario', '7/0', 'Bifold', 162.58),
  ('Rosario', '7/0', '1.75', 283.98),
  ('Rosario', '8/0', 'Hollow', 213.72),
  ('Rosario', '8/0', 'Solid', 318.41),
  ('Rosario', '8/0', 'Bifold', 236.12),
  ('Rosario', '8/0', '1.75', 352.34),
  ('Samish (Smooth)', '6/8', 'Hollow', 112.82),
  ('Samish (Smooth)', '6/8', 'Solid', 218.34),
  ('Samish (Smooth)', '6/8', 'Bifold', 138.57),
  ('Samish (Smooth)', '6/8', '1.75', 269.53),
  ('Samish (Smooth)', '7/0', 'Hollow', 143.19),
  ('Samish (Smooth)', '7/0', 'Solid', 252.34),
  ('Samish (Smooth)', '7/0', 'Bifold', 162.58),
  ('Samish (Smooth)', '7/0', '1.75', 283.98),
  ('Samish (Smooth)', '8/0', 'Hollow', 213.72),
  ('Samish (Smooth)', '8/0', 'Solid', 318.41),
  ('Samish (Smooth)', '8/0', 'Bifold', 236.12),
  ('Samish (Smooth)', '8/0', '1.75', 352.34),
  ('Lopez', '6/8', 'Hollow', 112.82),
  ('Lopez', '6/8', 'Solid', 218.34),
  ('Lopez', '6/8', 'Bifold', 138.57),
  ('Lopez', '6/8', '1.75', 269.53),
  ('Lopez', '7/0', 'Hollow', 143.19),
  ('Lopez', '7/0', 'Solid', 252.34),
  ('Lopez', '7/0', 'Bifold', 162.58),
  ('Lopez', '7/0', '1.75', 283.98),
  ('Lopez', '8/0', 'Hollow', 213.72),
  ('Lopez', '8/0', 'Solid', 318.41),
  ('Lopez', '8/0', 'Bifold', 236.12),
  ('Lopez', '8/0', '1.75', 352.34),
  ('Mercer', '6/8', 'Hollow', 133.26),
  ('Mercer', '6/8', 'Solid', 244.89),
  ('Mercer', '6/8', 'Bifold', 156.42),
  ('Mercer', '6/8', '1.75', 279.14),
  ('Mercer', '7/0', 'Hollow', 162.28),
  ('Mercer', '7/0', 'Solid', 280.12),
  ('Mercer', '7/0', 'Bifold', 177.54),
  ('Mercer', '7/0', '1.75', 310.42),
  ('Mercer', '8/0', 'Hollow', 232.19),
  ('Mercer', '8/0', 'Solid', 307.66),
  ('Mercer', '8/0', 'Bifold', 266.46),
  ('Mercer', '8/0', '1.75', 338.06),
  ('Whitman', '6/8', 'Hollow', 133.26),
  ('Whitman', '6/8', 'Solid', 244.89),
  ('Whitman', '6/8', 'Bifold', 156.42),
  ('Whitman', '6/8', '1.75', 279.14),
  ('Whitman', '7/0', 'Hollow', 162.28),
  ('Whitman', '7/0', 'Solid', 280.12),
  ('Whitman', '7/0', 'Bifold', 177.54),
  ('Whitman', '7/0', '1.75', 310.42),
  ('Whitman', '8/0', 'Hollow', 232.19),
  ('Whitman', '8/0', 'Solid', 307.66),
  ('Whitman', '8/0', '1.75', 338.06),
  ('Aberdeen', '6/8', 'Hollow', 133.26),
  ('Aberdeen', '6/8', 'Solid', 244.89),
  ('Aberdeen', '6/8', 'Bifold', 156.42),
  ('Aberdeen', '6/8', '1.75', 279.14),
  ('Aberdeen', '7/0', 'Hollow', 162.28),
  ('Aberdeen', '7/0', 'Solid', 280.12),
  ('Aberdeen', '7/0', 'Bifold', 177.54),
  ('Aberdeen', '7/0', '1.75', 310.42),
  ('Aberdeen', '8/0', 'Hollow', 232.19),
  ('Aberdeen', '8/0', 'Solid', 307.66),
  ('Aberdeen', '8/0', '1.75', 338.06),
  ('Yarrow', '6/8', 'Hollow', 120.71),
  ('Yarrow', '6/8', 'Solid', 232.70),
  ('Yarrow', '6/8', 'Bifold', 156.42),
  ('Yarrow', '6/8', '1.75', 279.14),
  ('Yarrow', '7/0', 'Hollow', 162.28),
  ('Yarrow', '7/0', 'Solid', 280.12),
  ('Yarrow', '7/0', 'Bifold', 177.54),
  ('Yarrow', '7/0', '1.75', 310.42),
  ('Yarrow', '8/0', 'Hollow', 232.19),
  ('Yarrow', '8/0', 'Solid', 307.66),
  ('Yarrow', '8/0', '1.75', 338.06),
  ('Winthrop', '6/8', 'Hollow', 120.71),
  ('Winthrop', '6/8', 'Solid', 232.70),
  ('Winthrop', '6/8', 'Bifold', 156.42),
  ('Winthrop', '6/8', '1.75', 279.14),
  ('Winthrop', '7/0', 'Hollow', 162.28),
  ('Winthrop', '7/0', 'Solid', 280.12),
  ('Winthrop', '7/0', 'Bifold', 177.54),
  ('Winthrop', '7/0', '1.75', 310.42),
  ('Winthrop', '8/0', 'Hollow', 232.19),
  ('Winthrop', '8/0', 'Solid', 307.66),
  ('Winthrop', '8/0', '1.75', 338.06),
  ('Benton', '6/8', 'Hollow', 112.82),
  ('Benton', '6/8', 'Solid', 218.34),
  ('Benton', '6/8', 'Bifold', 138.57),
  ('Benton', '6/8', '1.75', 269.53),
  ('Benton', '8/0', 'Hollow', 213.72),
  ('Benton', '8/0', 'Solid', 318.41),
  ('Benton', '8/0', '1.75', 352.34),
  ('Flat Slab', '6/8', 'Hollow', 97.64),
  ('Flat Slab', '6/8', 'Solid', 167.39),
  ('Flat Slab', '6/8', 'Bifold', 129.78),
  ('Flat Slab', '6/8', '1.75', 199.78),
  ('Flat Slab', '7/0', 'Hollow', 126.38),
  ('Flat Slab', '7/0', 'Solid', 204.58),
  ('Flat Slab', '7/0', 'Bifold', 171.71),
  ('Flat Slab', '7/0', '1.75', 230.30),
  ('Flat Slab', '8/0', 'Hollow', 185.46),
  ('Flat Slab', '8/0', 'Solid', 245.05),
  ('Flat Slab', '8/0', 'Bifold', 219.38),
  ('Flat Slab', '8/0', '1.75', 253.82),
  ('Deman', '6/8', 'Hollow', 112.82),
  ('Deman', '6/8', 'Solid', 218.34),
  ('Deman', '6/8', '1.75', 269.59),
  ('Deman', '7/0', 'Hollow', 143.19),
  ('Deman', '7/0', 'Solid', 252.26),
  ('Deman', '7/0', '1.75', 283.98),
  ('Deman', '8/0', 'Hollow', 213.72),
  ('Deman', '8/0', 'Solid', 318.41),
  ('Deman', '8/0', '1.75', 352.34),
  ('Alki', '6/8', 'Hollow', 112.82),
  ('Alki', '6/8', 'Solid', 218.34),
  ('Robson', '6/8', 'Hollow', 112.82),
  ('Robson', '6/8', 'Solid', 218.34),
  ('Robson', '6/8', 'Bifold', 128.12),
  ('Robson', '7/0', 'Bifold', 154.73),
  ('Robson', '8/0', 'Bifold', 236.12),
  ('Lincoln Park', '6/8', 'Hollow', 133.26),
  ('Lincoln Park', '6/8', 'Solid', 244.89),
  ('Lincoln Park', '6/8', 'Bifold', 174.30),
  ('Lincoln Park', '6/8', '1.75', 279.14),
  ('Lincoln Park', '7/0', 'Hollow', 162.28),
  ('Lincoln Park', '7/0', 'Solid', 280.12),
  ('Lincoln Park', '7/0', 'Bifold', 190.45),
  ('Lincoln Park', '7/0', '1.75', 310.42),
  ('Lincoln Park', '8/0', 'Hollow', 232.19),
  ('Lincoln Park', '8/0', 'Solid', 227.66),
  ('Lincoln Park', '8/0', 'Bifold', 282.46),
  ('Lincoln Park', '8/0', '1.75', 338.06),
  ('Logan', '6/8', 'Hollow', 133.26),
  ('Logan', '6/8', 'Solid', 244.89),
  ('Logan', '6/8', 'Bifold', 174.30),
  ('Logan', '6/8', '1.75', 279.14),
  ('Logan', '7/0', 'Hollow', 162.28),
  ('Logan', '7/0', 'Solid', 280.12),
  ('Logan', '7/0', '1.75', 310.42),
  ('Logan', '8/0', 'Hollow', 232.19),
  ('Logan', '8/0', 'Solid', 227.66),
  ('Logan', '8/0', '1.75', 338.06),
  ('Winslow', '6/8', 'Hollow', 133.26),
  ('Winslow', '6/8', 'Solid', 244.89),
  ('Winslow', '6/8', 'Bifold', 174.30),
  ('Winslow', '6/8', '1.75', 279.14),
  ('Winslow', '7/0', 'Hollow', 162.28),
  ('Winslow', '7/0', 'Solid', 280.12),
  ('Winslow', '7/0', 'Bifold', 190.45),
  ('Winslow', '7/0', '1.75', 310.42),
  ('Winslow', '8/0', 'Hollow', 232.19),
  ('Winslow', '8/0', 'Solid', 227.66),
  ('Winslow', '8/0', '1.75', 338.06),
  ('Berkley', '6/8', 'Hollow', 112.82),
  ('Berkley', '6/8', 'Solid', 218.34),
  ('Berkley', '6/8', 'Bifold', 138.57),
  ('Berkley', '6/8', '1.75', 289.77),
  ('Berkley', '7/0', 'Hollow', 148.96),
  ('Berkley', '7/0', 'Solid', 261.61),
  ('Berkley', '7/0', 'Bifold', 162.58),
  ('Berkley', '7/0', '1.75', 300.46),
  ('Berkley', '8/0', 'Hollow', 220.28),
  ('Berkley', '8/0', 'Solid', 328.43),
  ('Berkley', '8/0', 'Bifold', 236.12),
  ('Berkley', '8/0', '1.75', 369.97),
  ('Melrose', '6/8', 'Hollow', 112.82),
  ('Melrose', '6/8', 'Solid', 218.34),
  ('Melrose', '6/8', 'Bifold', 138.57),
  ('Melrose', '6/8', '1.75', 289.77),
  ('Melrose', '7/0', 'Hollow', 148.96),
  ('Melrose', '7/0', 'Solid', 261.61),
  ('Melrose', '7/0', 'Bifold', 162.58),
  ('Melrose', '7/0', '1.75', 300.46),
  ('Melrose', '8/0', 'Hollow', 220.28),
  ('Melrose', '8/0', 'Solid', 328.43),
  ('Melrose', '8/0', 'Bifold', 236.12),
  ('Melrose', '8/0', '1.75', 369.97),
  ('2 Panel Square', '6/8', 'Hollow', 112.82),
  ('Flush', '6/8', 'Hollow', 112.82),
  ('Cheyenne', '6/8', 'Hollow', 133.26),
  ('2 Panel Roman Smooth', '6/8', 'Hollow', 112.82),
  ('Livingston', '6/8', 'Hollow', 133.26),
  ('Colonial', '6/8', 'Hollow', 112.82),
  ('Colonial Smooth', '6/8', 'Hollow', 112.82),
  ('1 Lite Clear', '6/8', 'Solid', 216.00),
  ('1 Lite Clear', '6/8', '1.75', 424.00),
  ('1 Lite Clear', '7/0', 'Solid', 284.00),
  ('1 Lite Clear', '7/0', '1.75', 456.00),
  ('1 Lite Clear', '8/0', 'Solid', 384.00),
  ('1 Lite Clear', '8/0', '1.75', 596.00),
  ('1 Lite Laminated', '6/8', 'Solid', 260.00),
  ('1 Lite Laminated', '6/8', '1.75', 468.00),
  ('1 Lite Laminated', '7/0', 'Solid', 328.00),
  ('1 Lite Laminated', '7/0', '1.75', 500.00),
  ('1 Lite Laminated', '8/0', 'Solid', 428.00),
  ('1 Lite Laminated', '8/0', '1.75', 640.00),
  ('1 Lite Mirror', '6/8', 'Solid', 444.00),
  ('1 Lite Mirror', '6/8', '1.75', 652.00),
  ('1 Lite Mirror', '7/0', 'Solid', 512.00),
  ('1 Lite Mirror', '7/0', '1.75', 684.00),
  ('1 Lite Mirror', '8/0', 'Solid', 612.00),
  ('1 Lite Mirror', '8/0', '1.75', 824.00),
  ('1 Lite Mirror Double Sided', '6/8', 'Solid', 452.00),
  ('1 Lite Mirror Double Sided', '6/8', '1.75', 660.00),
  ('1 Lite Mirror Double Sided', '7/0', 'Solid', 520.00),
  ('1 Lite Mirror Double Sided', '7/0', '1.75', 692.00),
  ('1 Lite Mirror Double Sided', '8/0', 'Solid', 620.00),
  ('1 Lite Mirror Double Sided', '8/0', '1.75', 832.00),
  ('1 Lite Reed', '6/8', 'Solid', 260.00),
  ('1 Lite Reed', '6/8', '1.75', 468.00),
  ('1 Lite Reed', '7/0', 'Solid', 328.00),
  ('1 Lite Reed', '7/0', '1.75', 500.00),
  ('1 Lite Reed', '8/0', 'Solid', 428.00),
  ('1 Lite Reed', '8/0', '1.75', 640.00),
  ('1 Lite Rain', '6/8', 'Solid', 260.00),
  ('1 Lite Rain', '6/8', '1.75', 468.00),
  ('1 Lite Rain', '7/0', 'Solid', 328.00),
  ('1 Lite Rain', '7/0', '1.75', 500.00),
  ('1 Lite Rain', '8/0', 'Solid', 428.00),
  ('1 Lite Rain', '8/0', '1.75', 640.00),
  ('1 Panel True Shaker', '6/8', 'Solid', 164.00),
  ('1 Panel True Shaker', '6/8', 'Bifold', 380.80),
  ('1 Panel True Shaker', '6/8', '1.75', 248.80),
  ('1 Panel True Shaker', '7/0', 'Solid', 234.40),
  ('1 Panel True Shaker', '7/0', '1.75', 256.80),
  ('1 Panel True Shaker', '8/0', 'Solid', 258.40),
  ('1 Panel True Shaker', '8/0', '1.75', 283.20),
  ('2 Panel True Shaker', '6/8', 'Solid', 176.00),
  ('2 Panel True Shaker', '6/8', 'Bifold', 395.20),
  ('2 Panel True Shaker', '6/8', '1.75', 260.80),
  ('2 Panel True Shaker', '7/0', 'Solid', 246.40),
  ('2 Panel True Shaker', '7/0', '1.75', 268.80),
  ('2 Panel True Shaker', '8/0', 'Solid', 270.40),
  ('2 Panel True Shaker', '8/0', '1.75', 295.20),
  ('3 Panel Equal Shaker', '6/8', 'Solid', 176.00),
  ('3 Panel Equal Shaker', '6/8', 'Bifold', 395.20),
  ('3 Panel Equal Shaker', '6/8', '1.75', 272.80),
  ('3 Panel Equal Shaker', '7/0', 'Solid', 246.40),
  ('3 Panel Equal Shaker', '7/0', '1.75', 280.80),
  ('3 Panel Equal Shaker', '8/0', 'Solid', 270.40),
  ('3 Panel Equal Shaker', '8/0', '1.75', 307.20),
  ('4 Panel True Shaker', '6/8', 'Solid', 188.00),
  ('4 Panel True Shaker', '6/8', 'Bifold', 406.40),
  ('4 Panel True Shaker', '6/8', '1.75', 284.80),
  ('4 Panel True Shaker', '7/0', 'Solid', 262.40),
  ('4 Panel True Shaker', '7/0', '1.75', 292.80),
  ('4 Panel True Shaker', '8/0', 'Solid', 286.40),
  ('4 Panel True Shaker', '8/0', '1.75', 319.20),
  ('5 Panel True Shaker', '6/8', 'Solid', 188.00),
  ('5 Panel True Shaker', '6/8', 'Bifold', 406.40),
  ('5 Panel True Shaker', '7/0', 'Solid', 262.40),
  ('5 Panel True Shaker', '8/0', 'Solid', 286.40),
  ('Plantation Louver', '6/8', 'Solid', 284.00),
  ('Plantation Louver', '6/8', 'Bifold', 495.20),
  ('3 Panel Privacy', '6/8', 'Solid', 296.00),
  ('Monroe Smooth', '6/8', 'Hollow', 129.00),
  ('Birkdale Smooth', '6/8', 'Hollow', 129.00),
  ('Rockport Smooth', '6/8', 'Hollow', 108.00),
  ('Santa Fe Smooth', '6/8', 'Hollow', 108.00),
  ('Colonist Textured', '6/8', 'Hollow', 108.00),
  ('Carrara Smooth', '6/8', 'Hollow', 108.00),
  ('Conmore Smooth', '6/8', 'Hollow', 129.00),
  ('Craftsman III Smooth', '6/8', 'Hollow', 129.00),
  ('Madison Smooth', '6/8', 'Hollow', 129.00),
  ('Camden Textured', '6/8', 'Hollow', 129.00);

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

