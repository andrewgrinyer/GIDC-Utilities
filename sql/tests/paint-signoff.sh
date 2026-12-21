#!/bin/bash
# Tests sql/paint-signoff.sql against a local stand in (socket /tmp/pg,
# port 5499, as run.sh). Never points at Supabase.
#   paint-signoff.sh
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(cd "$(dirname "$0")" && pwd)"
bash "$D"/sold-to-portal.sh > /tmp/gidc-ps-base.txt 2>&1 || { echo "FAIL base"; cat /tmp/gidc-ps-base.txt; exit 1; }
grep -q FAIL /tmp/gidc-ps-base.txt && { echo "FAIL base checks"; grep FAIL /tmp/gidc-ps-base.txt; exit 1; }
for f in change-orders.sql paint-signoff.sql paint-signoff.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-ps-err || { echo FAIL; cat /tmp/gidc-ps-err; exit 1; }
done
# the other files run again after must not undo it
$P t -f "$D"/../final-measure.sql >/dev/null 2>&1 && $P t -f "$D"/../change-orders.sql >/dev/null 2>&1 || { echo "FAIL rerun order"; exit 1; }
$P t -f "$D"/paint-signoff-checks.sql 2>&1 | grep -E "PASS|FAIL|ERROR"
