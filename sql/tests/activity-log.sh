#!/bin/bash
# Tests sql/activity-log.sql against the throwaway local Postgres (socket
# /tmp/pg, port 5499), never Supabase. Loads door-history.sh's world first,
# then runs activity-log.sql twice.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
bash "$D"/door-history.sh >/dev/null 2>&1
$P t -c "alter table public.dealer_orders add column if not exists order_ref text;
         alter table public.dealer_orders add column if not exists status text default 'submitted';
         alter table public.pallets add column if not exists cleared_at timestamptz;
         alter table public.pallets add column if not exists cleared_by text;
         create table if not exists public.access_write_jobs(id bigserial primary key, order_id uuid, kind text, status text default 'queued',
           message text, requested_by uuid, requested_at timestamptz default now());
         create table if not exists public.recv_slips(id bigserial primary key, access_order_id int, order_no text, client text, supplier text,
           slip_no text, received int default 0, backordered int default 0, received_by uuid, received_by_name text,
           received_at timestamptz default now(), state text default 'new');
         create table if not exists public.change_orders(id uuid primary key default gen_random_uuid(), order_id uuid, job_id text,
           status text default 'waiting', customer text, sent_by_name text, created_at timestamptz default now(),
           decided_by_name text, decided_at timestamptz, reason text);
         grant select, update on public.dealer_orders to authenticated;" >/dev/null || exit 1
for f in activity-log.sql activity-log.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -f "$D"/activity-log-checks.sql 2>&1
