#!/bin/bash
# Tests sql/painting-role.sql (Tools 3.50) against a local stand in. Needs the
# same throwaway local Postgres as run.sh (socket /tmp/pg, port 5499). Never
# points at Supabase. Builds the live shape (with the two things only the live
# database had: the profiles_role_check list and kpi_may_read), runs the files,
# painting-role.sql twice, then sanding-role.sql and the source files again to
# show painting survives them, then checks what a painting login reaches.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
$P t -f "$D"/mock-storage.sql >/dev/null || exit 1
$P t -f "$D"/mock-dealer-sync.sql >/dev/null || exit 1
$P t -f "$D"/mock-split-shape.sql >/dev/null || exit 1
$P t -c "do \$\$ begin create role service_role nologin; exception when duplicate_object then null; end \$\$" >/dev/null
$P t -c "alter table public.profiles add constraint profiles_role_check check (role = any (array['user','admin','sales','manufacturing','installer','dealer','dealer_admin']))" >/dev/null || exit 1
files="cutting.sql supplies.sql paint.sql door-inventory.sql finishing.sql packing.sql production-board.sql security-tighten.sql two-sided-access.sql email-verification.sql cutting.sql finishing.sql supplies.sql paint.sql door-inventory.sql sanding-role.sql"
for f in $files; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
# kpi_may_read as the live database has it (20 Dec 2026), after the login files
$P t >/dev/null <<'SQL' || exit 1
create or replace function public.kpi_may_read() returns boolean language sql stable security definer set search_path to 'public' as $function$
        select exists (
          select 1 from public.profiles p
           where p.id = auth.uid()
             and coalesce(p.active, true)
             and p.role in ('admin', 'user', 'sales')
             --                            ^ add 'manufacturing' here to
             --                              let the shop see it too
        );
      $function$;
SQL
for f in painting-role.sql painting-role.sql sanding-role.sql finishing.sql supplies.sql paint.sql door-inventory.sql two-sided-access.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -c "insert into auth.users(id,email) values (md5('stranger')::uuid,'stranger@x.ca')"
$P t -f "$D"/painting-role-checks.sql 2>&1
