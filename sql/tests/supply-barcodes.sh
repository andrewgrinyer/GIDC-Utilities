#!/bin/bash
# Tests sql/supply-barcodes.sql against the throwaway local Postgres (socket
# /tmp/pg, port 5499), never Supabase. Runs the file twice.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
$P t -f "$D"/mock-storage.sql >/dev/null || exit 1
$P t -c "do \$\$ begin create role service_role nologin; exception when duplicate_object then null; end \$\$" >/dev/null
$P t -c "alter table public.profiles add column if not exists dealer_role text" >/dev/null
for f in supplies.sql cutting.sql finishing.sql sanding-role.sql order-page.sql supply-barcodes.sql supply-barcodes.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -c "alter table public.cut_orders add column if not exists info jsonb not null default '{}'::jsonb" >/dev/null
$P t -f "$D"/order-page-fixture.sql >/dev/null || exit 1
(cd "$D"/../.. && $P t -f sql/tests/supply-barcodes-checks.sql 2>&1)
