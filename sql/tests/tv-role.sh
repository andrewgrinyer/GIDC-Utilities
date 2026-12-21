#!/bin/bash
# Tests sql/tv-role.sql with sql/signin-security.sql (see painting-role.sh)
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"; D="$(dirname "$0")"
bash "$D"/painting-role.sh > /tmp/gidc-pr 2>&1; grep -iE "FAIL" /tmp/gidc-pr
$P t <<'S'
create table if not exists auth.mfa_factors(id uuid primary key, user_id uuid, status text);
create table if not exists auth.sessions(id uuid primary key, user_id uuid, created_at timestamptz, refreshed_at timestamp);
create or replace function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
S
# painting-role.sql again afterwards must not take the TV away
for f in tv-role signin-security tv-role signin-security painting-role sanding-role; do $P t -f "$D"/../$f.sql >/dev/null 2>/tmp/gidc-sql-err || { echo "FAIL $f"; cat /tmp/gidc-sql-err; exit 1; }; done
$P t -At -f "$D"/tv-role-checks.sql 2>&1
