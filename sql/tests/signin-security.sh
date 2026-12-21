#!/bin/bash
# Tests sql/signin-security.sql on the throwaway local Postgres (see packing.sh)
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"; D="$(dirname "$0")"
bash "$D"/packing.sh after >/dev/null 2>&1
$P t <<'S'
create table if not exists auth.mfa_factors(id uuid primary key, user_id uuid, status text);
create table if not exists auth.sessions(id uuid primary key, user_id uuid, created_at timestamptz, refreshed_at timestamp);
create or replace function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
S
$P t -f "$D"/../signin-security.sql >/dev/null || exit 1
$P t -f "$D"/../signin-security.sql || exit 1
$P t -At -f "$D"/signin-security-checks.sql 2>&1
