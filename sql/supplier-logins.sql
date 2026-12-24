-- ====================================================================
--  SUPPLIER LOGINS ON THE PEOPLE SCREEN (Tools 3.82)
--  Run this in the Supabase SQL editor AFTER change-orders.sql.
--  SAFE TO RUN TWICE: the column is only added if missing, the guard and
--  the portal_users view are replaced. No login, order or job is changed
--  by running it.
-- ====================================================================
--
--  Andrew, 22 December 2026: the People screen groups logins into
--  Employees, Dealers and Suppliers, each group can be closed, and there is
--  a search box. Suppliers are new.
--
--  A supplier login is marked by the name of the supplier company it works
--  for, profiles.supplier_name (Masonite, say). Empty means not a supplier.
--  It is a mark only: it opens NO tool, NO dealer data and NO order. What a
--  supplier may see is decided later, in the supplier door order tracker,
--  with its own helper (an allowlist), never by a policy that reads this
--  column directly.
--
--  Only an administrator can set or change it (the SQL editor and the
--  create-dealer-user function have no auth.uid() and may).
-- ====================================================================

do $$
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'profiles'
                    and column_name = 'change_order') then
    raise exception 'Run change-orders.sql first.';
  end if;
end $$;

-- ---------- 1. the supplier mark -------------------------------------
alter table public.profiles add column if not exists supplier_name text;
comment on column public.profiles.supplier_name is
  'Supplier company this login works for (Andrew 22 Dec 2026). Empty = not a supplier. Gives no access by itself.';

create or replace function public.profiles_supplier_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- blank text is stored as empty (null), so the screen never shows a
  -- supplier with no name
  if new.supplier_name is not null and btrim(new.supplier_name) = '' then
    new.supplier_name := null;
  elsif new.supplier_name is not null then
    new.supplier_name := btrim(new.supplier_name);
  end if;
  if ((tg_op = 'INSERT' and new.supplier_name is not null)
      or (tg_op = 'UPDATE' and new.supplier_name is distinct from old.supplier_name))
     and auth.uid() is not null and not public.is_admin() then
    raise exception 'Only an administrator can mark a login as a supplier';
  end if;
  return new;
end $$;
drop trigger if exists profiles_supplier_guard_trg on public.profiles;
create trigger profiles_supplier_guard_trg
  before insert or update on public.profiles
  for each row execute function public.profiles_supplier_guard();

-- ---------- 2. the People screen reads portal_users -----------------
-- Rebuilt the way change-orders.sql builds it, from whatever columns
-- profiles has, and any options already on the view are put back.
do $$
declare cols text := 'p.id, p.name, p.email, p.role';
        has text[];
        opts text[];
begin
  select c.reloptions into opts from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relname = 'portal_users' and c.relkind = 'v';
  select array_agg(column_name::text) into has from information_schema.columns
   where table_schema = 'public' and table_name = 'profiles';
  if 'dealer_role' = any(has) then cols := cols || ', p.dealer_role'; end if;
  cols := cols || ', p.dealer_id';
  if 'created_at' = any(has) then cols := cols || ', p.created_at'; end if;
  if 'active' = any(has) then cols := cols || ', coalesce(p.active, true) as active'; end if;
  if 'email_verified_at' = any(has) then
    cols := cols || ', p.email_verified_at, (p.email_verified_at is not null) as email_verified';
  end if;
  if 'measure_tech' = any(has) then cols := cols || ', p.measure_tech'; end if;
  -- installer.sql (Tools 3.124) adds this; kept if it is there
  if 'install_manager' = any(has) then cols := cols || ', p.install_manager'; end if;
  cols := cols || ', p.change_order, p.supplier_name, d.name as dealer_name';
  execute 'drop view if exists public.portal_users';
  execute format('create view public.portal_users %s as select %s from public.profiles p '
              || 'left join public.dealers d on d.id = p.dealer_id',
                 case when opts is null then '' else 'with (' || array_to_string(opts, ', ') || ')' end, cols);
  execute 'grant select on public.portal_users to authenticated';
end $$;
