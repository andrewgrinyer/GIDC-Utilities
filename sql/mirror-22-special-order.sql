-- =====================================================================
--  GIDC  ·  22 inch x 6/8 mirror doors priced S/O  (21 Dec 2026, portal 2.52)
--  Safe to run twice.
--
--  Andrew 21 Dec: "22" x 6/8 mirror doors need to be s/o pricing".
--
--  wholesale_prices gets so_widths: slab widths (inches) that price S/O on
--  that row while every other width keeps the price. Set on the 6'8 rows of
--  both mirror styles (1-sided Mirror, Double sided Mirror; the order names
--  1 Lite Mirror, 1 Lite Mirror Double Sided and DSM Mirror Shaker Cut
--  reach them through the alias table). Only the Solid column has a price.
--
--  The slab width is the line's stock slab (stdW, from the Proliner file)
--  or else the width column, which is one door on a swing, bypass or barn
--  and the opening on anything else (divided by the quantity), the same as
--  the portal's checks. A width within half an inch of 22 matches.
--
--  gidc_so_width(row) is the helper; gidc_order_total asks it after the
--  unit price. The portal (2.52) reads the same column.
--  To undo: set so_widths = null on those rows.
-- =====================================================================

alter table public.wholesale_prices add column if not exists so_widths numeric[];
comment on column public.wholesale_prices.so_widths is
  'Slab widths that price S/O on this row (22 inch 6/8 mirror, Andrew 21 Dec 2026).';

update public.wholesale_prices
   set so_widths = array[22]::numeric[]
 where public.gidc_pnorm(style) in (public.gidc_pnorm('1-sided Mirror'), public.gidc_pnorm('Double sided Mirror'))
   and size_key like '6''8|%'
   and so_widths is distinct from array[22]::numeric[];

create or replace function public.gidc_so_width(p_row jsonb)
returns boolean language sql stable set search_path to 'public' as $fn$
  with s as (
    select coalesce(
      (select a.price_style from public.wholesale_style_alias a
        where public.gidc_pnorm(a.order_style) = public.gidc_pnorm(p_row ->> 'doorStyle')),
      p_row ->> 'doorStyle') as st
  ),
  w as (
    select coalesce(
      nullif(p_row ->> 'stdW', '')::numeric,
      case when coalesce(p_row ->> 'doorType', '') ilike '%swing%'
             or lower(trim(coalesce(p_row ->> 'doorType', ''))) in ('bypass', 'barn')
           then nullif(p_row ->> 'width', '')::numeric
           else nullif(p_row ->> 'width', '')::numeric
                / greatest(1, coalesce(nullif(p_row ->> 'qty', '')::numeric, 1)::int)
      end) as slab
  ),
  h as (
    select public.gidc_height_key(nullif(p_row ->> 'height', '')::numeric,
             case when coalesce(p_row ->> 'doorType', '') ilike '%bifold%' then 'Bifold' else 'Solid' end) as hk
  )
  select exists (
    select 1 from public.wholesale_prices wp, s, w, h, unnest(wp.so_widths) x
     where public.gidc_pnorm(wp.style) = public.gidc_pnorm(s.st)
       and split_part(wp.size_key, '|', 1) = h.hk
       and w.slab is not null and abs(w.slab - x) < 0.5);
$fn$;

create or replace function public.gidc_order_total(p_form jsonb)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare
  r        jsonb;
  q        int;
  unit     numeric;
  tot      numeric := 0;
  custom   int     := 0;
  e_rerail numeric := coalesce((select amount from public.wholesale_extras where key = 'reRail'), 0);
  e_restil numeric := coalesce((select amount from public.wholesale_extras where key = 'reStile'), 0);
  e_astrag numeric := coalesce((select amount from public.wholesale_extras where key = 'astragal'), 0);
  e_tastrg numeric := coalesce((select amount from public.wholesale_extras where key = 'tAstragal'), 0);
  e_cpdoor numeric := coalesce((select amount from public.wholesale_extras where key = 'customPaintPerDoor'), 0);
  e_cporder numeric:= coalesce((select amount from public.wholesale_extras where key = 'customPaintOrder'), 0);
  hollow   boolean;
  dtype    text;
  astrag_w numeric;
begin
  for r in select jsonb_array_elements(coalesce(p_form -> 'rows', '[]'::jsonb)) loop
    begin
      q := greatest(1, coalesce(nullif(r ->> 'qty', '')::numeric, 1)::int);
      unit := public.gidc_unit_price(r ->> 'doorStyle', r ->> 'productType',
                                     r ->> 'doorType',
                                     nullif(r ->> 'height', '')::numeric);
      /* a slab width the list marks S/O (22 inch 6/8 mirror, Andrew 21 Dec 2026) */
      if unit is not null and public.gidc_so_width(r) then
        unit := null;
      end if;
      if unit is not null then
        tot := tot + unit * q;
      end if;
      /* no rework charge on a door with no thin rail to cut away, even
         where an older saved line still says YES */
      hollow := public.gidc_is_hollow_core(r ->> 'doorStyle', r ->> 'productType');
      if hollow and upper(coalesce(r ->> 'reRail',  '')) in ('YES','Y') then
        tot := tot + e_rerail * q;
      end if;
      if hollow and upper(coalesce(r ->> 'reStile', '')) in ('YES','Y') then
        tot := tot + e_restil * q;
      end if;

      /* ---- the astragal ---- */
      dtype := coalesce(r ->> 'doorType', '');
      astrag_w := coalesce(nullif(r ->> 'astragal', '')::numeric, 0);
      if astrag_w > 0 then
        tot := tot + e_tastrg;                       -- a T astragal, instead
      elsif (dtype ilike '%double swing%' or dtype ilike '%french%')
            and dtype not ilike '%dummy%' then
        tot := tot + e_astrag;
      end if;

      if public.gidc_is_custom_paint(r ->> 'paintColour') then custom := custom + q; end if;
    exception when others then
      null;   -- a line that will not parse is simply left out of the figure
    end;
  end loop;

  if custom > 0 then
    tot := tot + e_cporder + e_cpdoor * custom;
  end if;
  return round(tot, 2);
end $function$;
