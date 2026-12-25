#!/bin/bash
# Tests sql/job-files.sql against the local stand in (socket /tmp/pg, port 5499,
# as run.sh). Never points at Supabase.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(cd "$(dirname "$0")" && pwd)"
bash "$D"/sold-to-portal.sh > /tmp/gidc-jf-base.txt 2>&1 || { echo "FAIL base"; cat /tmp/gidc-jf-base.txt; exit 1; }
$P t -c "select 1 from storage.buckets limit 1" >/dev/null 2>&1 || $P t -f "$D"/mock-storage.sql >/dev/null
$P t -c "insert into auth.users(id,email) values (md5('stranger')::uuid,'stranger@x.ca') on conflict do nothing; delete from public.profiles where id = md5('stranger')::uuid" >/dev/null 2>&1
for f in job-files.sql job-files.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-jf-err || { echo FAIL; cat /tmp/gidc-jf-err; exit 1; }
done
$P t -f "$D"/job-files-checks.sql 2>&1 | grep -E "PASS|FAIL|ERROR"
