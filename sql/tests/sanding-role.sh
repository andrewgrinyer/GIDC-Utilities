#!/bin/bash
# Tests sql/sanding-role.sql (Tools 3.48) against a local stand in. Needs the
# same throwaway local Postgres as run.sh (socket /tmp/pg, port 5499). Never
# points at Supabase. Runs the files the live database has, then
# sanding-role.sql twice, then checks the sanding login reaches the sanding
# tabs and the sanding supplies list and nothing else, and that the shop
# keeps what it had.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
$P t -f "$D"/mock-storage.sql >/dev/null || exit 1
$P t -c "do \$\$ begin create role service_role nologin; exception when duplicate_object then null; end \$\$" >/dev/null
files="cutting.sql supplies.sql finishing.sql security-tighten.sql two-sided-access.sql email-verification.sql production-board.sql finishing.sql supplies.sql sanding-role.sql sanding-role.sql"
# the live table carries this old list (found 20 Dec 2026), the mock does not
$P t -c "alter table public.profiles add constraint profiles_role_check check (role = any (array['user','admin','sales','manufacturing','installer','dealer','dealer_admin']))" >/dev/null || exit 1
for f in $files; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -c "insert into auth.users(id,email) values (md5('stranger')::uuid,'stranger@x.ca')"
$P t -f "$D"/sanding-role-checks.sql 2>&1
