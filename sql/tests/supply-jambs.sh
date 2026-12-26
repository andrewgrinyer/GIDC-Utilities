#!/bin/bash
# Tests sql/supply-jambs.sql against the throwaway local Postgres (socket
# /tmp/pg, port 5499), never Supabase. Runs the file twice.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
$P t -f "$D"/mock-storage.sql >/dev/null || exit 1
$P t -c "do \$\$ begin create role service_role nologin; exception when duplicate_object then null; end \$\$" >/dev/null
$P t -c "alter table public.profiles add column if not exists dealer_role text" >/dev/null
for f in supplies.sql installer.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
# the four live jamb items, with their live ids, before the file runs
$P t >/dev/null <<'SQL' || exit 1
insert into public.supply_items (id, category, shop_name, unit, waste_pct, warn_qty, standard_order) values
 ('cf26320c-a5b0-4c2c-8a3e-e8d4bb70d8cd', 'shop', '4 5/8 Jamb 7'' FJP Primed', 'piece', 0, 20, 20),
 ('de7ec892-7e79-4c76-ae4e-ec7b6cb38369', 'shop', '4 5/8" Jamb 8'' FJP Primed', 'piece', 0, 10, 10),
 ('39e8485c-fa28-4349-bcd4-d48bb7ac507a', 'shop', '6 5/8" Jamb 7'' FJP Primed', 'piece', 0, 10, 10),
 ('880ff27a-fb86-45ab-8c08-eeb0c3f98662', 'shop', '6 5/8" Jamb 8'' FJP Primed', 'piece', 0, 10, 10);
SQL
for f in supply-jambs.sql supply-jambs.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
# supplies.sql again must keep the jamb items valid
echo "== supplies.sql again"; $P t -f "$D"/../supplies.sql >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
$P t -f "$D"/supply-jambs-checks.sql 2>&1
