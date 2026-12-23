#!/bin/bash
# Tests sql/board-role.sql (Tools 3.122) against a local stand in. Needs the
# same throwaway local Postgres as run.sh (socket /tmp/pg, port 5499). Never
# points at Supabase. Builds the live shape the way painting-role.sh does,
# runs board-role.sql twice, then the source files again to show board
# survives them, then checks what a board login reaches.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
bash "$D"/painting-role.sh >/dev/null 2>&1 || { echo "painting-role.sh setup failed"; exit 1; }
# put the live database's guard and board helper back as they were before 3.122 (no board)
$P t -c "do \$\$ declare d text; begin
  d := pg_get_functiondef('public.profiles_guard()'::regprocedure); execute replace(d, ', ''board'')', ')');
  d := pg_get_functiondef('public.can_see_production_board()'::regprocedure); execute replace(d, ',''board'')', ')');
  alter table public.profiles drop constraint if exists profiles_role_check;
  alter table public.profiles add constraint profiles_role_check check (role = any (array['user','admin','sales','manufacturing','installer','sanding','painting','dealer','dealer_admin']));
end \$\$" >/dev/null || exit 1
for f in board-role.sql board-role.sql production-board.sql two-sided-access.sql painting-role.sql sanding-role.sql cut-miscuts.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -f "$D"/board-role-checks.sql 2>&1
