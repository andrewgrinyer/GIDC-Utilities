-- =====================================================================
--  GIDC  ·  Masonite dealer prices show S/O  (20 Dec 2026, portal 2.44)
--  Safe to run twice.
--
--  Andrew 20 Dec: "we need to update the masonite dealer pricelist in the
--  dealer portal as they're completely wrong, return S/O for now".
--
--  wholesale_prices gets a special_order tick. A ticked row keeps its old
--  figure (so the shelf and the inventory screen still know which cores a
--  style comes in), but the database's unit price for it is nothing, so
--  the line is S/O and is left out of the order total, exactly like a cell
--  the price list never had. The portal reads the same tick (2.44).
--
--  The Masonite styles are the ones under the Masonite heading of the
--  price sheet that the dealer price list holds. Several were already 0
--  (already S/O); the ones that really change are Lincoln Park, Logan,
--  Winslow, Berkley and Melrose (and Riverside 6'8 hollow at 0.80).
--
--  When Andrew sends the right prices: update the price, and set
--  special_order = false on those rows.
-- =====================================================================

alter table public.wholesale_prices
  add column if not exists special_order boolean not null default false;
comment on column public.wholesale_prices.special_order is
  'Priced S/O on dealer orders whatever the price says (Masonite, Andrew 20 Dec 2026).';

update public.wholesale_prices
   set special_order = true
 where public.gidc_pnorm(style) in (
         public.gidc_pnorm('Lincoln Park'), public.gidc_pnorm('Logan'),
         public.gidc_pnorm('Winslow'),      public.gidc_pnorm('Berkley'),
         public.gidc_pnorm('Melrose'),      public.gidc_pnorm('2 Panel'),
         public.gidc_pnorm('Riverside'),    public.gidc_pnorm('Cheyenne'),
         public.gidc_pnorm('2 Panel Roman Smooth'), public.gidc_pnorm('Livingston'),
         public.gidc_pnorm('2 Panel Arch Top'))
   and not special_order;

create or replace function public.gidc_unit_price(p_style text, p_product text, p_type text, p_height numeric)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with s as (
    select coalesce(
      (select a.price_style from public.wholesale_style_alias a
        where public.gidc_pnorm(a.order_style) = public.gidc_pnorm(p_style)),
      p_style) as st
  ),
  k as (
    -- the line's own answer, then the door's answer where the line is
    -- saying something the door cannot be
    select case
      when public.gidc_is_stile_rail(p_style)
       and coalesce(public.gidc_core_key(p_product, p_type), 'Hollow') = 'Hollow'
      then 'Solid'
      else public.gidc_core_key(p_product, p_type)
    end as core
  ),
  f as (
    -- and the backstop: a style the list never prices hollow is a style
    -- that is not made hollow, whether or not anyone named it above
    select case
      when coalesce(k.core, 'Hollow') = 'Hollow'
       and not exists (select 1 from public.wholesale_prices w, s
                        where public.gidc_pnorm(w.style) = public.gidc_pnorm(s.st)
                          and w.size_key like '%|Hollow' and w.price > 0)
       and exists     (select 1 from public.wholesale_prices w, s
                        where public.gidc_pnorm(w.style) = public.gidc_pnorm(s.st)
                          and w.size_key like '%|Solid'  and w.price > 0)
      then 'Solid'
      else k.core
    end as core
    from k
  ),
  h as (select core, public.gidc_height_key(p_height, core) as hk from f)
  select wp.price
    from public.wholesale_prices wp, h, s
   where public.gidc_pnorm(wp.style) = public.gidc_pnorm(s.st)
     and wp.size_key = h.hk || '|' || h.core
     /* Masonite, Andrew 20 Dec 2026: a style marked special order has no
        price, so its line is S/O and is left out of the total */
     and not coalesce(wp.special_order, false);
$function$;


-- ---------------------------------------------------------------------
--  Saved totals (Andrew 20 Dec: "you need to change their saved total
--  right away, update the two shipped orders as well"). The five open CDC
--  orders and the two shipped, not invoiced orders with Masonite lines get
--  their order_total worked out again, so the Masonite lines are left out.
--  The old totals are kept in dealer_orders_total_backup_masonite first
--  (only the first run writes the copy). Invoiced orders are not touched.
-- ---------------------------------------------------------------------
create table if not exists public.dealer_orders_total_backup_masonite (
  order_id uuid primary key, order_ref text, old_total numeric, saved_at timestamptz not null default now());
alter table public.dealer_orders_total_backup_masonite enable row level security;
revoke all on public.dealer_orders_total_backup_masonite from anon, authenticated;

with t as (
  select o.id, o.order_ref, o.order_total from public.dealer_orders o
   where o.order_ref in ('paap114','bigus1850','siegel1114','nayak57','McDevitt','perry1304','wynne111')
     and not exists (select 1 from public.dealer_invoices i where i.order_id = o.id and i.voided_at is null))
insert into public.dealer_orders_total_backup_masonite (order_id, order_ref, old_total)
select id, order_ref, order_total from t
on conflict (order_id) do nothing;

update public.dealer_orders o
   set order_total = public.gidc_order_total(o.form)
  from public.dealer_orders_total_backup_masonite b
 where b.order_id = o.id
   and o.order_total is distinct from public.gidc_order_total(o.form)
   and not exists (select 1 from public.dealer_invoices i where i.order_id = o.id and i.voided_at is null);

select b.order_ref, b.old_total, o.order_total as new_total,
       (select string_agg(distinct style, ', ') from public.wholesale_prices where special_order) as ticked
  from public.dealer_orders_total_backup_masonite b join public.dealer_orders o on o.id = b.order_id
 order by b.order_ref;
