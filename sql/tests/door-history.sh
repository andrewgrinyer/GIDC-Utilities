#!/bin/bash
# Tests sql/door-history.sql against the throwaway local Postgres (socket
# /tmp/pg, port 5499), never Supabase. Runs every file twice.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
$P t -f "$D"/mock-storage.sql >/dev/null || exit 1
$P t -c "do \$\$ begin create role service_role nologin; exception when duplicate_object then null; end \$\$" >/dev/null
$P t -c "create table if not exists public.pallets(id uuid primary key default gen_random_uuid(), name text);
         create table if not exists public.pallet_orders(order_id uuid primary key, pallet_id uuid, position int);
         create table if not exists public.dealer_orders(id uuid primary key default gen_random_uuid(), form jsonb, access_order_id integer);
         -- the dashboard tables as they are live (read 20 Dec 2026)
         create table public.kpi_metrics(key text primary key, section text not null, label text not null,
           unit text not null default 'count', kind text not null default 'flow', source text not null default 'manual',
           formula text, better text not null default 'high', sort int not null default 0, split_by text, note text,
           active boolean not null default true,
           check (better in ('high','low','band')), check (kind in ('flow','level','ratio','sum')),
           check (source in ('manual','access','portal','computed','callrail','sheet')));
         create table public.kpi_daily(metric text not null references kpi_metrics(key) on update cascade, on_date date not null,
           dim text not null default '', value numeric, source text, entered_by text, entered_at timestamptz not null default now(),
           primary key (metric, on_date, dim));
         insert into kpi_metrics(key, section, label) values ('doors_cut','production','Doors cut'),('doors_painted','production','Doors painted'),
           ('doors_packed','production','Doors packed'),('remakes','production','Remakes');
         -- typed on the Daily Production page: before the switch stays, on or after goes
         insert into kpi_daily(metric,on_date,dim,value,source,entered_by) values ('doors_cut','2026-12-18','',40,'manual','x'),('doors_cut','2026-12-21','',99,'manual','x');" >/dev/null || exit 1
for f in cutting.sql production-board.sql finishing.sql packing.sql cut-miscuts.sql door-status.sql door-history.sql door-history.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -f "$D"/door-history-checks.sql 2>&1
