#!/bin/bash
# Tests sql/supply-exact-stock.sql against the throwaway local Postgres
# (socket /tmp/pg, port 5499), never Supabase. Runs the file twice, then
# checks the load keeps line, part and install day, and the scan facts.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
$P t -f "$D"/mock-storage.sql >/dev/null || exit 1
$P t -f "$D"/mock-dealer-sync.sql >/dev/null || exit 1
$P t -f "$D"/mock-split-shape.sql >/dev/null || exit 1
$P t -c "do \$\$ begin create role service_role nologin; exception when duplicate_object then null; end \$\$" >/dev/null
for f in supplies.sql supplies-pallet-packed-day.sql paint.sql cutting.sql cut-stickers.sql finishing.sql packing.sql supply-exact-stock.sql supply-exact-stock.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -f "$D"/supply-exact-stock-checks.sql 2>&1
