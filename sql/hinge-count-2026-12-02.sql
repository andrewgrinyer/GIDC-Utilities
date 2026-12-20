-- ====================================================================
--  HARDWARE: THE HINGE COUNT OF 2 DECEMBER 2026
--  Run this in the Supabase SQL editor, after supplies.sql.
--  Safe to run twice: the counts it wrote before are taken out and
--  written again, so a second run leaves the same numbers, and an item
--  it adds is added only once.
-- ====================================================================
--
--  From two photos Andrew sent on 3 December 2026:
--    page 1 of 6 of the Hardware count sheet (printed 30 November,
--    counted by Cam on 2 December), and a handwritten list of
--    3 1/2 inch hinges.
--
--  Hinges are counted in boxes of 2 (Andrew, 30 November). Stock is
--  kept in hinges, so each box is 2 hinges here (or the item's
--  "comes in packs of" when one is typed, as the count sheet does).
--
--  Andrew, 3 December: a blank box means none on hand.
--  Only page 1 and the handwritten list were sent, so nothing on pages
--  2 to 6 is touched.
--
--  HOW EACH LINE WAS READ
--    Rows 1, 2, 4 to 8, 10 to 12: counted as printed; rows 2, 4, 5 blank,
--      so 0. Each is found by its printed code AND its name, and the
--      whole file stops with nothing changed if one does not match.
--    Row 1 (939): written beside it "combo hinge square x 5/8". Same
--      shelf, same count (13), so the item is renamed
--      Hinge 3" combo square x 5/8 Satin Nickel. What Access matches it
--      by (its spec) is not changed.
--    Row 3: code crossed out, "square" crossed out, "x 5/8" written in,
--      "NEW PART", 18. Read as 3" 5/8 radius Black (on the handwritten
--      list "x 5/8" is the 5/8 radius). The 18 goes to that item and the
--      printed item, 3" square Black, is 0.
--    Row 9: code crossed out, "1/4" crossed out to "5/8", "NEW PART", 6.
--      The 6 goes to 3" 5/8 radius Aged Bronze, and the printed item,
--      3" 1/4 radius Aged Bronze, is 0.
--    Handwritten list: SN is Satin Nickel, BL is the list's Black
--      (written as Matte Black). 3 1/2 x 5/8 is 3.5" 5/8 radius.
--    Any of these "new" items not on the list yet is added, from Onward,
--      named and specified like the rest of the hinges.
-- ====================================================================

do $$
declare
  onw  uuid;
  it   record;
  r    record;
  h    bigint;
  c    text;
  j    int;
  k    int;
  chars text := 'ACDEFHJKLMNPRTUVWXY34679';
  v_note text := 'Count sheet Hardware page 1, counted by Cam, 2 Dec 2026 (photos sent 3 Dec).';
  v_day  date := date '2026-12-02';
begin
  if to_regclass('public.supply_items') is null or to_regclass('public.supply_counts') is null then
    raise exception 'Run supplies.sql first. The supplies tables are not here yet.';
  end if;

  -- The lines as read. code is the printed code ('' where it was crossed
  -- out or the line is new), then the spec of the item the count goes to,
  -- the name it must have (rows with a code only), and the boxes counted.
  create temp table hc_lines (
    n int, code text, size text, corner text, finish text, printed_name text, boxes numeric
  ) on commit drop;
  insert into hc_lines values
    ( 1, '939', '3',   'square',     'Satin Nickel', 'Hinge 3" square Satin Nickel',    13),
    ( 2, 'XM4', '3',   'square',     'Bright Brass', 'Hinge 3" square Bright Brass',     0),
    ( 3, '',    '3',   'square',     'Black',        'Hinge 3" square Black',            0),
    ( 3, '',    '3',   '5/8 radius', 'Black',        null,                              18),
    ( 4, 'F9N', '3',   'square',     'Aged Bronze',  'Hinge 3" square Aged Bronze',      0),
    ( 5, 'DJL', '3',   'square',     'Chrome',       'Hinge 3" square Chrome',           0),
    ( 6, '7YW', '3',   '1/4 radius', 'Satin Nickel', 'Hinge 3" 1/4 radius Satin Nickel', 83),
    ( 7, 'W9T', '3',   '1/4 radius', 'Bright Brass', 'Hinge 3" 1/4 radius Bright Brass', 5),
    ( 8, 'A7A', '3',   '1/4 radius', 'Black',        'Hinge 3" 1/4 radius Black',        1),
    ( 9, '',    '3',   '1/4 radius', 'Aged Bronze',  'Hinge 3" 1/4 radius Aged Bronze',  0),
    ( 9, '',    '3',   '5/8 radius', 'Aged Bronze',  null,                               6),
    (10, 'KTY', '3',   '1/4 radius', 'Chrome',       'Hinge 3" 1/4 radius Chrome',       6),
    (11, 'DW3', '3',   '5/8 radius', 'Satin Nickel', 'Hinge 3" 5/8 radius Satin Nickel', 38),
    (12, 'P4W', '3',   '5/8 radius', 'Bright Brass', 'Hinge 3" 5/8 radius Bright Brass', 1),
    (21, '',    '3.5', '5/8 radius', 'Satin Nickel', null,                              30),
    (22, '',    '3.5', '1/4 radius', 'Satin Nickel', null,                              94),
    (23, '',    '3.5', '5/8 radius', 'Black',        null,                              67),
    (24, '',    '3.5', '1/4 radius', 'Black',        null,                              52);

  -- Add any item the count goes to that is not on the list yet.
  select id into onw from public.supply_suppliers
   where lower(regexp_replace(name, '[^A-Za-z0-9]', '', 'g')) = 'onward' limit 1;
  for r in select distinct size, corner, finish from hc_lines loop
    if not exists (select 1 from public.supply_items
                    where category = 'hardware' and uses = 'hinge'
                      and spec = 'size=' || r.size || '; corner=' || r.corner || '; finish=' || r.finish) then
      insert into public.supply_items (category, shop_name, unit, uses, spec, per_unit, waste_pct, sort, supplier_id)
      values ('hardware', 'Hinge ' || r.size || '" ' || r.corner || ' ' || r.finish, 'hinge', 'hinge',
              'size=' || r.size || '; corner=' || r.corner || '; finish=' || r.finish, 1, 0,
              coalesce((select max(sort) from public.supply_items where category = 'hardware' and uses = 'hinge'), 100) + 1,
              onw);
      raise notice 'Added %', 'Hinge ' || r.size || '" ' || r.corner || ' ' || r.finish;
    end if;
  end loop;

  alter table hc_lines add column item_id uuid;
  update hc_lines l set item_id = s.id
    from public.supply_items s
   where s.category = 'hardware' and s.uses = 'hinge'
     and s.spec = 'size=' || l.size || '; corner=' || l.corner || '; finish=' || l.finish;
  if exists (select 1 from hc_lines where item_id is null) then
    raise exception 'A hinge could not be found. Nothing was changed.';
  end if;

  -- Check every printed code against the item's own id, worked out the
  -- same way the count sheet does (countsheet.js codeFor). A code that
  -- does not match means the sheet is not this list: stop.
  for it in select l.n, l.code, l.printed_name, s.id, s.shop_name
              from hc_lines l join public.supply_items s on s.id = l.item_id
             where l.code <> '' loop
    c := '';
    h := 2166136261;
    for k in 1 .. length(it.id::text) loop
      h := ((h # ascii(substr(it.id::text, k, 1))) * 16777619) % 4294967296;
    end loop;
    for j in 1 .. length(it.code) loop
      c := c || substr(chars, (h % 24)::int + 1, 1);
      h := h / 24;
      if h = 0 then
        h := 2166136261;
        for k in 1 .. length(c || it.id::text) loop
          h := ((h # ascii(substr(c || it.id::text, k, 1))) * 16777619) % 4294967296;
        end loop;
      end if;
    end loop;
    if c <> it.code then
      raise exception 'Row % on the sheet is code %, but % works out to %. Nothing was changed.', it.n, it.code, it.shop_name, c;
    end if;
    if it.shop_name <> it.printed_name
       and not (it.n = 1 and it.shop_name = 'Hinge 3" combo square x 5/8 Satin Nickel') then
      raise exception 'Row % (%) is now named "%", not "%" as printed. Nothing was changed.', it.n, it.code, it.shop_name, it.printed_name;
    end if;
  end loop;

  -- Row 1 is a combo hinge (written on the sheet).
  update public.supply_items
     set shop_name = 'Hinge 3" combo square x 5/8 Satin Nickel'
   where id = (select item_id from hc_lines where n = 1)
     and shop_name <> 'Hinge 3" combo square x 5/8 Satin Nickel';

  -- The counts, as the stock at the end of 2 December. A second run
  -- takes out what the first wrote and writes it again.
  delete from public.supply_counts
   where note = v_note and counted_on = v_day
     and item_id in (select item_id from hc_lines);
  insert into public.supply_counts (item_id, qty, counted_on, note)
  select l.item_id,
         l.boxes * coalesce(nullif(s.order_step, 0), 2),
         v_day, v_note
    from hc_lines l join public.supply_items s on s.id = l.item_id;
end $$;

-- What it wrote: boxes and hinges, one line per item.
select i.shop_name as item,
       (c.qty / coalesce(nullif(i.order_step, 0), 2))::numeric(9,1) as boxes,
       c.qty as hinges,
       c.counted_on
  from public.supply_counts c
  join public.supply_items i on i.id = c.item_id
 where c.counted_on = date '2026-12-02'
   and c.note = 'Count sheet Hardware page 1, counted by Cam, 2 Dec 2026 (photos sent 3 Dec).'
 order by i.sort, i.shop_name;
