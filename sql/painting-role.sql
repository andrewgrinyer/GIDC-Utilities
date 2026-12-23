-- =====================================================================
--  GIDC · Painting team role (Tools 3.50, 20 Dec 2026)
--
--  SAFE TO RUN TWICE. Functions are "create or replace", the role list
--  constraint is only rebuilt when it lacks painting, and a helper is only
--  rewritten when it does not name painting yet.
--
--  Andrew, 20 Dec 2026: "add a production position that's painting and he
--  can have access to the finishing tab and all order supplies, door
--  inventory, and company dashboard...nothing else".
--
--  WHAT IS HERE
--    1. profiles_guard       'painting' is a team role a login may hold (the
--                            same function is in two-sided-access.sql and
--                            sanding-role.sql).
--    2. profiles_role_check  the old list on the live table gets painting.
--    3. the helpers, each a list of who may, get painting added:
--         can_use_finishing()    Finishing, every tab      (finishing.sql)
--         can_see_finishing()    reading Finishing         (finishing.sql)
--         can_use_supplies()     every Order Supplies list (supplies.sql)
--         can_use_paint()        Paint under Order Supplies (paint.sql)
--         can_see_inventory()    Door Inventory, reading   (door-inventory.sql)
--         can_change_inventory() Door Inventory, changing  (door-inventory.sql)
--         kpi_may_read()         the Company Dashboard figures. This one has
--                                no file in the repo (kpi-staff-read-only.sql
--                                was never kept), so this file is its record.
--       The live text of each is kept and only its role list is touched, so
--       anything else in it (the active and email checks) stays as it is.
--  Nothing else opens: Cutting, Packing, Receiving, Go Backs, the board, the
--  door history and the prices all stay as they were.
-- =====================================================================

do $$
begin
  if to_regclass('public.profiles') is null then
    raise exception 'profiles is not here. This is the wrong project.';
  end if;
end $$;

-- ---------- 1. painting is a team role --------------------------------------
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

-- ---------- 2. the old role list on the live table -----------------------------
do $$
begin
  if exists (select 1 from pg_constraint
              where conrelid = 'public.profiles'::regclass and conname = 'profiles_role_check')
     and not exists (select 1 from pg_constraint
              where conrelid = 'public.profiles'::regclass and conname = 'profiles_role_check'
                and pg_get_constraintdef(oid) like '%''painting''%') then
    alter table public.profiles drop constraint profiles_role_check;
    alter table public.profiles add constraint profiles_role_check check (role = any (array[
      'user', 'admin', 'sales', 'manufacturing', 'installer', 'sanding', 'painting', 'board', 'dealer', 'dealer_admin']));
  end if;
end $$;

-- ---------- 3. the helpers ---------------------------------------------------------
-- Each one's role list is "p.role in (...)". painting goes on the end of it.
do $$
declare fn text; def text; fixed text;
begin
  foreach fn in array array['can_use_finishing','can_see_finishing','can_use_supplies','can_use_paint',
                            'can_see_inventory','can_change_inventory','kpi_may_read'] loop
    if to_regprocedure('public.' || fn || '()') is null then
      raise notice '% is not here, left alone', fn; continue;
    end if;
    def := pg_get_functiondef(('public.' || fn || '()')::regprocedure);
    if def ~ '''painting''' then continue; end if;
    fixed := regexp_replace(def, '(p\.role in \([^)]*)\)', '\1, ''painting'')');
    if fixed = def then raise exception 'Could not find the role list in %', fn; end if;
    execute fixed;
  end loop;
end $$;

notify pgrst, 'reload schema';
