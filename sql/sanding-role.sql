-- =====================================================================
--  GIDC · Sanding team role (Tools 3.48, 20 Dec 2026)
--
--  SAFE TO RUN TWICE. Every function is "create or replace" and every
--  policy is dropped before it is made.
--
--  Andrew, 20 Dec 2026: "add a sanding role to the GIDC Staff list. they
--  will only have access to the order sanding materials and finishing
--  initial and final sanding tabs".
--
--  RUN AFTER sql/finishing.sql (run that again first: it now has the
--  helpers can_see_finishing() and can_finish_step(), which let the
--  sanding role read the Finishing screen and mark Initial Sand and Final
--  Sand, and nothing else there) and after sql/supplies.sql.
--
--  WHAT IS HERE
--    1. profiles_guard   'sanding' becomes a team role a login may hold
--                        (the same function is in sql/two-sided-access.sql),
--                        and the live profiles_role_check list gets it too.
--    2. can_use_supply_list(list)  the supplies people for every list, the
--                        sanding role for the sanding list only (the same
--                        helper is in sql/supplies.sql).
--    3. supply_place_order  asks can_use_supply_list (the same function is
--                        in sql/supplies.sql).
--    4. rules on the supplies tables for the sanding list: see the items,
--                        stock, counts, orders and deliveries, count, order,
--                        mark received. NOT items, suppliers or who is copied:
--                        those stay with the shop and administrators.
--    5. the production board's prime and paint days, which the Initial
--                        Sand tab sorts by.
--  Every rule is a list of who may. Nothing here widens what any other
--  role can do.
-- =====================================================================

do $$
begin
  if to_regclass('public.profiles') is null then
    raise exception 'profiles is not here. This is the wrong project.';
  end if;
  if to_regclass('public.supply_items') is null then
    raise exception 'Run sql/supplies.sql first.';
  end if;
  if to_regprocedure('public.can_see_finishing()') is null then
    raise exception 'Run sql/finishing.sql again first (it has the sanding helpers).';
  end if;
end $$;

-- ---------- 1. sanding is a team role ------------------------------------
create or replace function public.profiles_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.dealer_role is not null and new.dealer_id is null then
    raise exception 'Dealer access has to say which dealer';
  end if;
  if new.dealer_role is null then
    new.dealer_id := null;        -- no dealer access, no dealer
  end if;
  if new.dealer_role is not null
     and new.dealer_role not in ('dealer', 'dealer_admin') then
    raise exception 'Unknown dealer access: %', new.dealer_role;
  end if;
  if new.role is not null
     and new.role not in ('admin', 'user', 'sales', 'manufacturing', 'installer', 'sanding', 'painting', 'board') then
    raise exception 'Unknown team role: %', new.role;
  end if;
  return new;
end $$;

drop trigger if exists profiles_guard_trg on public.profiles;
create trigger profiles_guard_trg
  before insert or update on public.profiles
  for each row execute function public.profiles_guard();

-- ---------- 1b. the old role list on the live table -------------------------
-- The live profiles table also carries a check constraint, profiles_role_check,
-- that no file here made (found 20 Dec 2026 when Zak Simpson could not be set
-- to Sanding). It held user, admin, sales, manufacturing, installer, dealer,
-- dealer_admin. Rebuilt with sanding added and every word it had kept, so no
-- login that passes it today stops passing. A null role still passes.
do $$
begin
  if exists (select 1 from pg_constraint
              where conrelid = 'public.profiles'::regclass and conname = 'profiles_role_check')
     and not exists (select 1 from pg_constraint
              where conrelid = 'public.profiles'::regclass and conname = 'profiles_role_check'
                and pg_get_constraintdef(oid) like '%''sanding''%') then
    alter table public.profiles drop constraint profiles_role_check;
    alter table public.profiles add constraint profiles_role_check check (role = any (array[
      'user', 'admin', 'sales', 'manufacturing', 'installer', 'sanding', 'painting', 'board', 'dealer', 'dealer_admin']));
  end if;
end $$;

-- ---------- 2. one supplies list at a time ----------------------------------
-- Andrew, 20 Dec 2026: the Sanding team role orders sanding supplies and
-- nothing else. One list (a category) at a time: the supplies people for
-- every list, sanding for the sanding list only. The same helper is in
-- sql/supplies.sql.
do $$
declare act text := '';
begin
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'profiles'
                and column_name = 'active')
  then act := 'and coalesce(p.active, true)';
  end if;
  if exists (select 1 from pg_proc f join pg_namespace n on n.oid = f.pronamespace
              where n.nspname = 'public' and f.proname = 'email_ok')
  then act := act || ' and public.email_ok()';
  end if;
  execute format($f$
    create or replace function public.can_use_supply_list(p_category text)
    returns boolean language sql stable security definer set search_path = public as $b$
      select public.can_use_supplies()
          or (p_category = 'sanding'
              and exists (select 1 from public.profiles p
                           where p.id = auth.uid() %s and p.role = 'sanding'));
    $b$ $f$, act);
end $$;
comment on function public.can_use_supply_list(text) is
  'Who may use one supplies list: can_use_supplies() for every list; the sanding role for '
  'the sanding list only (Andrew 20 Dec 2026). An allowlist.';
revoke all on function public.can_use_supply_list(text) from public, anon;
grant execute on function public.can_use_supply_list(text) to authenticated;

-- ---------- 3. placing an order ------------------------------------------------
create or replace function public.supply_place_order(
  p_category text, p_supplier uuid, p_lines jsonb, p_needed_by date default null, p_note text default null)
returns public.supply_orders language plpgsql volatile security definer set search_path = public as $$
declare cat public.supply_categories; sup public.supply_suppliers; o public.supply_orders;
        who text; l jsonb; it public.supply_items; q numeric; n int := 0;
begin
  -- the sanding role orders from the sanding list only (sql/sanding-role.sql)
  if not public.can_use_supply_list(p_category) then
    raise exception 'Only the shop and administrators can order supplies.' using errcode = '42501';
  end if;
  select * into cat from supply_categories where code = p_category;
  if cat.code is null then raise exception 'No such supplies list.'; end if;
  if p_supplier is not null then
    select * into sup from supply_suppliers where id = p_supplier;
    if sup.id is null then raise exception 'That supplier is not on the list any more.'; end if;
  end if;
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'Nothing to order.';
  end if;
  select coalesce(nullif(p.name, ''), p.email) into who from profiles p where p.id = auth.uid();

  -- Andrew, 27 November: everything ordered the same day from the same
  -- supplier goes on one PO. An open PO from today takes the new lines;
  -- otherwise a new PO. Under the PO lock, so two at once cannot both
  -- make one.
  perform pg_advisory_xact_lock(hashtext('gidc supply po ' || cat.po_prefix));
  select * into o from supply_orders x
   where x.category = cat.code and x.supplier_id is not distinct from p_supplier
     and x.status = 'requested'
     and (x.requested_at at time zone 'America/Toronto')::date = (now() at time zone 'America/Toronto')::date
   order by x.requested_at limit 1;
  if o.id is null then
    insert into supply_orders (category, po_no, supplier_id, supplier_name, needed_by, note, requested_by)
    values (cat.code, supply_next_po(cat.po_prefix), sup.id, sup.name, p_needed_by,
            nullif(btrim(coalesce(p_note, '')), ''), who)
    returning * into o;
  elsif nullif(btrim(coalesce(p_note, '')), '') is not null then
    update supply_orders set note = coalesce(note || '; ', '') || btrim(p_note) where id = o.id
    returning * into o;
  end if;

  for l in select * from jsonb_array_elements(p_lines) loop
    select * into it from supply_items where id = (l->>'item_id')::uuid;
    if it.id is null or it.category <> cat.code then raise exception 'An item is not on this list.'; end if;
    if it.supplier_id is distinct from p_supplier then
      raise exception '% is not from that supplier.', it.shop_name;
    end if;
    q := (l->>'qty')::numeric;
    if q is null or q <= 0 then raise exception 'Order more than nothing of %.', it.shop_name; end if;
    -- the same item not yet emailed takes the extra; otherwise a new line
    update supply_order_lines set qty = qty + q
     where order_id = o.id and item_id = it.id and emailed_at is null;
    if not found then
      insert into supply_order_lines (order_id, item_id, shop_name, supplier_item, unit, qty)
      values (o.id, it.id, it.shop_name, it.supplier_item, it.unit, q);
    end if;
    n := n + 1;
  end loop;
  return o;
end $$;
revoke all on function public.supply_place_order(text, uuid, jsonb, date, text) from public, anon;
grant execute on function public.supply_place_order(text, uuid, jsonb, date, text) to authenticated;

-- ---------- 4. the sanding list's rules ---------------------------------------
-- Added beside the shop's rules (rules for the same table are OR'd), so the
-- shop and administrators keep exactly what they had.
drop policy if exists supply_categories_read_list on public.supply_categories;
create policy supply_categories_read_list on public.supply_categories
  for select to authenticated using (public.can_use_supply_list(code));

drop policy if exists supply_items_read_list on public.supply_items;
create policy supply_items_read_list on public.supply_items
  for select to authenticated using (public.can_use_supply_list(category));

-- the suppliers of the items on a list they may use (names and emails on
-- the order screen); changing suppliers stays with the shop
drop policy if exists supply_suppliers_read_list on public.supply_suppliers;
create policy supply_suppliers_read_list on public.supply_suppliers
  for select to authenticated using (exists (
    select 1 from public.supply_items i
     where i.supplier_id = supply_suppliers.id and public.can_use_supply_list(i.category)));

-- what the schedule will use (door counts by day), for the disc prediction
drop policy if exists supply_schedule_read_list on public.supply_schedule;
create policy supply_schedule_read_list on public.supply_schedule
  for select to authenticated using (public.can_use_supply_list('sanding'));

drop policy if exists supply_counts_read_list   on public.supply_counts;
drop policy if exists supply_counts_add_list    on public.supply_counts;
drop policy if exists supply_counts_remove_list on public.supply_counts;
create policy supply_counts_read_list on public.supply_counts for select to authenticated
  using (exists (select 1 from public.supply_items i
                  where i.id = supply_counts.item_id and public.can_use_supply_list(i.category)));
create policy supply_counts_add_list on public.supply_counts for insert to authenticated
  with check (exists (select 1 from public.supply_items i
                       where i.id = supply_counts.item_id and public.can_use_supply_list(i.category)));
create policy supply_counts_remove_list on public.supply_counts for delete to authenticated
  using (exists (select 1 from public.supply_items i
                  where i.id = supply_counts.item_id and public.can_use_supply_list(i.category)));

drop policy if exists supply_orders_read_list   on public.supply_orders;
drop policy if exists supply_orders_change_list on public.supply_orders;
create policy supply_orders_read_list on public.supply_orders for select to authenticated
  using (public.can_use_supply_list(category));
create policy supply_orders_change_list on public.supply_orders for update to authenticated
  using (public.can_use_supply_list(category)) with check (public.can_use_supply_list(category));

drop policy if exists supply_order_lines_read_list on public.supply_order_lines;
create policy supply_order_lines_read_list on public.supply_order_lines for select to authenticated
  using (exists (select 1 from public.supply_orders o
                  where o.id = supply_order_lines.order_id and public.can_use_supply_list(o.category)));

drop policy if exists supply_receipts_read_list   on public.supply_receipts;
drop policy if exists supply_receipts_add_list    on public.supply_receipts;
drop policy if exists supply_receipts_remove_list on public.supply_receipts;
create policy supply_receipts_read_list on public.supply_receipts for select to authenticated
  using (exists (select 1 from public.supply_order_lines l join public.supply_orders o on o.id = l.order_id
                  where l.id = supply_receipts.line_id and public.can_use_supply_list(o.category)));
create policy supply_receipts_add_list on public.supply_receipts for insert to authenticated
  with check (exists (select 1 from public.supply_order_lines l join public.supply_orders o on o.id = l.order_id
                       where l.id = supply_receipts.line_id and public.can_use_supply_list(o.category)));
create policy supply_receipts_remove_list on public.supply_receipts for delete to authenticated
  using (exists (select 1 from public.supply_order_lines l join public.supply_orders o on o.id = l.order_id
                  where l.id = supply_receipts.line_id and public.can_use_supply_list(o.category)));

-- ---------- 5. prime and paint days for the sanding tabs -----------------------
do $$
begin
  if to_regclass('public.production_board_lines') is not null then
    execute 'drop policy if exists production_board_lines_read_finishing on public.production_board_lines';
    execute 'create policy production_board_lines_read_finishing on public.production_board_lines '
            'for select to authenticated using (step in (''prime'', ''paint'') and public.can_see_finishing())';
  end if;
end $$;

notify pgrst, 'reload schema';
