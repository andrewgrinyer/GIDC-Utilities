#!/bin/bash
# Tests sql/change-orders.sql against a local stand in (socket /tmp/pg,
# port 5499, as run.sh). Never points at Supabase.
#   change-orders.sh
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(cd "$(dirname "$0")" && pwd)"
bash "$D"/sold-to-portal.sh > /tmp/gidc-co-base.txt 2>&1 || { echo "FAIL base"; cat /tmp/gidc-co-base.txt; exit 1; }
grep -q FAIL /tmp/gidc-co-base.txt && { echo "FAIL base checks"; grep FAIL /tmp/gidc-co-base.txt; exit 1; }
for f in change-orders.sql change-orders.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-co-err || { echo FAIL; cat /tmp/gidc-co-err; exit 1; }
done
# final-measure.sql run again after must keep the tick in the view
$P t -f "$D"/../final-measure.sql >/dev/null 2>&1 && $P t -f "$D"/../change-orders.sql >/dev/null 2>&1 || { echo "FAIL rerun order"; exit 1; }
$P t -f "$D"/change-orders-checks.sql
