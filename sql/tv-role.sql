-- =====================================================================
--  GIDC · Production TV role                              (21 Dec 2026)
--
--  SAFE TO RUN TWICE. Functions are "create or replace", the role list
--  constraint is only rebuilt when it lacks tv, and the helper is only
--  rewritten when it does not name tv yet.
--
--  Andrew, 21 Dec 2026: "Let's make a sign in for the tv. And that's all
--  it gets." The login opens the production board and nothing else, and
--  is never signed out. It gets:
--    1. profiles_guard, profiles_role_check   tv is a team role
--    2. can_see_production_board()            tv added, nothing else is
--  sql/signin-security.sql also refuses a tv login every request that is
--  not one of the board's own reads, whatever the other rules say, so run
--  that file too.
-- =====================================================================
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
     and new.role not in ('admin', 'user', 'sales', 'manufacturing', 'installer', 'sanding', 'painting', 'tv') then
    raise exception 'Unknown team role: %', new.role;
  end if;
  return new;
end $$;

drop trigger if exists profiles_guard_trg on public.profiles;
create trigger profiles_guard_trg
  before insert or update on public.profiles
  for each row execute function public.profiles_guard();

do $$
begin
  if exists (select 1 from pg_constraint
              where conrelid = 'public.profiles'::regclass and conname = 'profiles_role_check')
     and not exists (select 1 from pg_constraint
              where conrelid = 'public.profiles'::regclass and conname = 'profiles_role_check'
                and pg_get_constraintdef(oid) like '%''tv''%') then
    alter table public.profiles drop constraint profiles_role_check;
    alter table public.profiles add constraint profiles_role_check check (role = any (array[
      'user', 'admin', 'sales', 'manufacturing', 'installer', 'sanding', 'painting', 'tv', 'dealer', 'dealer_admin']));
  end if;
end $$;

-- the live text is kept and only its role list is touched
do $$
declare def text := pg_get_functiondef('public.can_see_production_board()'::regprocedure); fixed text;
begin
  if def ~ '''tv''' then return; end if;
  fixed := regexp_replace(def, '(p\.role in \([^)]*)\)', '\1, ''tv'')');
  if fixed = def then raise exception 'Could not find the role list in can_see_production_board'; end if;
  execute fixed;
end $$;

notify pgrst, 'reload schema';
