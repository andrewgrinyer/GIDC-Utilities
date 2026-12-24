#!/bin/bash
# Tests sql/door-status.sql against the throwaway local Postgres (socket
# /tmp/pg, port 5499), never Supabase. Runs every file twice.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
$P t -f "$D"/mock-storage.sql >/dev/null || exit 1
$P t -c "do \$\$ begin create role service_role nologin; exception when duplicate_object then null; end \$\$" >/dev/null
$P t -c "create table if not exists public.pallets(id uuid primary key default gen_random_uuid(), name text);
         create table if not exists public.pallet_orders(order_id uuid primary key, pallet_id uuid, position int);
         create table if not exists public.dealer_orders(id uuid primary key default gen_random_uuid(), form jsonb, access_order_id integer);" >/dev/null || exit 1
for f in cutting.sql finishing.sql packing.sql door-status.sql door-status.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -f "$D"/door-status-checks.sql 2>&1
