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

-- Concept SGA, GDL orders. The login's Supplier Company must equal the
-- company name (case and spaces ignored). Placeholder until Andrew gives
-- the exact name. Need By: 1 working day before the order's door Paint
-- Date (my reading, asked 22 Dec), so need_days 1.
insert into public.sup_settings (vendor, kind, company, date_kind, need_days)
values ('Concept SGA', 'gdl', 'Concept SGA', 'arrival', 1)
on conflict do nothing;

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
