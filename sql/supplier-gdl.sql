-- =====================================================================
--  GIDC · Supplier Orders: Concept SGA (GDL)   (22 Dec 2026)
--
--  SAFE TO RUN TWICE. Settings row "on conflict do nothing", functions
--  "create or replace". Running it again changes no saved order or date.
--  Needs sql/supplier-orders.sql (the several vendors and kinds version,
--  kind column on sup_settings / sup_access / sup_orders) run first.
--
--  Andrew, 22 Dec 2026: "build the GDL tool which has sent orders to
--  Concept SGA". The Elmira supplier page, for GDL lines only (kind gdl).
--  The server sync (gidc-supplier-sync.ps1 -Gdl) sends every open Access
--  order with GDL lines through sup_access_load(orders, 'gdl'), then
--  sup_gdl_link(orders) below, which:
--   - makes the Concept SGA order row for every sent order with SGA's own
--     order number (Access: Grinyer Door Line product, PO Number) and the
--     date ordered (its Ordered box), never changing one already there;
--   - the first time, saves the Access Delivery Date as SGA's first date,
--     approved as it is loaded (it is what SGA already told the office),
--     like the dates loaded from Andrew's Elmira sheet. Later dates from
--     SGA or staff wait for a Grinyer admin as always.
-- =====================================================================

-- Concept SGA, GDL orders. No SGA login yet (Andrew 22 Dec: "No login for
-- SGA yet"): staff enter SGA's dates, confirmations and shipping. The
-- company name is a placeholder for when there is one.
-- NEED BY (Andrew 22 Dec): "GDL doors need to come 5 days before the install
-- date; if no install date they should arrive at the paint date if the order
-- has doors; if not we should have to enter a day." need_days = the days
-- before the install, read as WORKING days (a setting on the page).
insert into public.sup_settings (vendor, kind, company, date_kind, need_days)
values ('Concept SGA', 'gdl', 'Concept SGA', 'arrival', 5)
on conflict do nothing;

-- the Need By date staff type for a GDL only order with no install date
create table if not exists public.sup_need_by (
  kind      text not null default 'gdl',
  order_no  text not null,
  need_by   date not null,
  set_by    uuid,
  set_name  text,
  set_at    timestamptz not null default now(),
  primary key (kind, order_no)
);
alter table public.sup_need_by enable row level security;
drop policy if exists sup_need_by_read on public.sup_need_by;
create policy sup_need_by_read on public.sup_need_by for select to authenticated using (public.can_use_supplier_orders());
revoke insert, update, delete on public.sup_need_by from anon, authenticated;

-- staff set (or clear, p_date null) the typed Need By of a GDL order
create or replace function public.sup_set_need_by(p_order_no text, p_date date, p_kind text default 'gdl')
returns jsonb language plpgsql security definer set search_path = public as $$
declare k text := coalesce(p_kind, 'gdl');
begin
  if public.sup_role() is distinct from 'staff' and public.sup_role() is distinct from 'admin' then raise exception 'Not allowed'; end if;
  if k <> 'gdl' then raise exception 'Need By is typed only for GDL orders'; end if;
  if not exists (select 1 from sup_access where kind = k and order_no = btrim(p_order_no)) then raise exception 'No GDL order %', p_order_no; end if;
  if p_date is null then
    delete from sup_need_by where kind = k and order_no = btrim(p_order_no);
    return jsonb_build_object('ok', true, 'cleared', true);
  end if;
  if p_date < current_date - 60 or p_date > current_date + 400 then raise exception 'That date looks wrong'; end if;
  insert into sup_need_by (kind, order_no, need_by, set_by, set_name) values (k, btrim(p_order_no), p_date, auth.uid(), public.sup_who())
  on conflict (kind, order_no) do update set need_by = excluded.need_by, set_by = excluded.set_by, set_name = excluded.set_name, set_at = now();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.sup_set_need_by(text, date, text) from public, anon;
grant execute on function public.sup_set_need_by(text, date, text) to authenticated;

-- what the GDL staff page needs beside sup_staff_list('gdl'): typed Need By dates
create or replace function public.sup_gdl_extra()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.can_use_supplier_orders() then raise exception 'Not allowed'; end if;
  return jsonb_build_object('need_by', (select coalesce(jsonb_object_agg(order_no, jsonb_build_object('date', need_by, 'by', set_name, 'at', set_at)), '{}'::jsonb)
                                          from sup_need_by where kind = 'gdl'));
end $$;
revoke all on function public.sup_gdl_extra() from public, anon;
grant execute on function public.sup_gdl_extra() to authenticated;

create or replace function public.sup_gdl_link(p_orders jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o jsonb; v_id bigint; made int := 0; dated int := 0; skipped int := 0;
        so text; v_po text; d date; ord date;
begin
  if p_orders is null or jsonb_typeof(p_orders) <> 'array' then return jsonb_build_object('ok', true, 'made', 0); end if;
  for o in select x from jsonb_array_elements(p_orders) x
            where coalesce((x->>'sent')::boolean, false) and not coalesce((x->>'received')::boolean, false) loop
    v_po := upper(btrim(coalesce(o->>'po', '')));
    if v_po = '' then continue; end if;
    so := nullif(btrim(coalesce(o->>'sga_order', '')), '');
    if so is not null and so !~ '^[0-9A-Za-z-]{3,20}$' then so := null; end if;
    begin
      d := nullif(o->>'arrival', '')::date;
    exception when others then d := null; end;
    begin
      ord := nullif(o->>'ordered_on', '')::date;
    exception when others then ord := null; end;
    -- an order with no row yet gets one; an existing row is never renumbered
    select id into v_id from sup_orders where vendor = 'Concept SGA' and kind = 'gdl' and upper(sup_orders.po) = v_po order by id limit 1;
    if v_id is null then
      begin
        v_id := public.sup_order_for('Concept SGA', v_po, so, 'access', 'gdl');
        made := made + 1;
      exception when others then
        skipped := skipped + 1;   -- e.g. the same SGA order number already on another P.O.
        continue;
      end;
    end if;
    update sup_orders set date_ordered = coalesce(date_ordered, ord),
                          sales_order = coalesce(sales_order, case when not exists (select 1 from sup_orders x where x.vendor = 'Concept SGA' and x.kind = 'gdl' and x.sales_order = so) then so end)
     where id = v_id;
    if d is not null and not exists (select 1 from sup_dates where sup_order = v_id) then
      insert into sup_dates (sup_order, value, note, entered_as, entered_name, status, decided_name, decided_at, decision_note)
      values (v_id, d, 'Delivery Date in Access when the GDL tool started', 'sheet', 'From Access', 'approved', 'From Access', now(), 'Loaded from Access');
      dated := dated + 1;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'made', made, 'dated', dated, 'skipped', skipped);
end $$;
revoke all on function public.sup_gdl_link(jsonb) from public, anon, authenticated;
do $$ begin
  begin execute 'grant execute on function public.sup_gdl_link(jsonb) to service_role';
  exception when undefined_object then null; end;
end $$;

-- the red count on the Concept SGA GDL Orders tile: GDL dates waiting for an admin
create or replace function public.sup_gdl_waiting_count()
returns integer language sql stable security definer set search_path = public as $$
  select case when public.can_use_supplier_orders() then
    (select count(*)::int from sup_dates d join sup_orders o on o.id = d.sup_order where d.status = 'pending' and o.kind = 'gdl') else 0 end;
$$;
revoke all on function public.sup_gdl_waiting_count() from public, anon;
grant execute on function public.sup_gdl_waiting_count() to authenticated;
