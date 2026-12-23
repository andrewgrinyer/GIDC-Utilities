-- =====================================================================
--  GIDC · Shop TV board only role (Tools 3.122, 23 Dec 2026)
--
--  SAFE TO RUN TWICE. The role list constraint and each function are only
--  changed when they do not name 'board' yet; the live text of each is kept
--  and only its role list gets 'board' added.
--
--  Andrew, 23 Dec 2026: "the one for the shop board that only allows access
--  to that page". A login with team access 'board' reads the Production
--  Board (tools.gidc.ca/board/) and nothing else.
--
--  WHAT IS HERE
--    1. profiles_guard            'board' is a team role a login may hold.
--    2. profiles_role_check       the role list on the table gets board.
--    3. can_see_production_board() the board tables, and the open mis cuts
--                                 the board shows (cut-miscuts.sql), get board.
--  Every other helper is an allowlist that does not name board, so the
--  database refuses it everything else. The other sites (Quotation Utility,
--  dealer portal, Final Measure) also only admit roles they name.
-- =====================================================================

do $$
begin
  if to_regclass('public.profiles') is null then
    raise exception 'profiles is not here. This is the wrong project.';
  end if;
  if to_regprocedure('public.can_see_production_board()') is null then
    raise exception 'Run sql/production-board.sql first.';
  end if;
end $$;

-- ---------- 1 and 3. the guard and the board helper --------------------------
do $$
declare fn text; def text; fixed text;
begin
  foreach fn in array array['profiles_guard', 'can_see_production_board'] loop
    def := pg_get_functiondef(('public.' || fn || '()')::regprocedure);
    if def ~ '''board''' then continue; end if;
    if fn = 'profiles_guard' then
      fixed := regexp_replace(def, '(new\.role not in \([^)]*)\)', '\1, ''board'')');
    else
      fixed := regexp_replace(def, '(p\.role in \([^)]*)\)', '\1, ''board'')');
    end if;
    if fixed = def then raise exception 'Could not find the role list in %', fn; end if;
    execute fixed;
  end loop;
end $$;

-- ---------- 2. the role list on the table -----------------------------------------
do $$
declare def text;
begin
  select pg_get_constraintdef(oid) into def from pg_constraint
   where conrelid = 'public.profiles'::regclass and conname = 'profiles_role_check';
  if def is not null and def !~ '''board''' then
    if def !~ 'ARRAY\[' then raise exception 'profiles_role_check is not a list: %', def; end if;
    alter table public.profiles drop constraint profiles_role_check;
    execute 'alter table public.profiles add constraint profiles_role_check '
         || regexp_replace(def, 'ARRAY\[', 'ARRAY[''board''::text, ');
  end if;
end $$;

notify pgrst, 'reload schema';

select (select pg_get_constraintdef(oid) from pg_constraint
         where conrelid = 'public.profiles'::regclass and conname = 'profiles_role_check') as role_check,
       pg_get_functiondef('public.profiles_guard()'::regprocedure) ~ '''board''' as guard_has_board,
       pg_get_functiondef('public.can_see_production_board()'::regprocedure) ~ '''board''' as board_helper_has_board;
