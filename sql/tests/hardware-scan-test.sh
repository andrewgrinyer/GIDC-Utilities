#!/bin/bash
# Tests sql/hardware-scan-test.sql against a local stand in (socket /tmp/pg,
# port 5499, like run.sh). Never points at Supabase. Runs the file twice,
# then checks who may read, teach and remove codes.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
# As live: new sign ups arrive with no role (security-tighten), two sided roles.
for f in security-tighten.sql two-sided-access.sql hardware-scan-test.sql hardware-scan-test.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
$P t -f "$D"/hardware-scan-test-checks.sql 2>&1
