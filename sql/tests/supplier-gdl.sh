#!/bin/bash
# Tests sql/supplier-gdl.sql (Concept SGA, GDL) on the local stand in, after
# supplier-orders.sh (socket /tmp/pg, port 5499). Never points at Supabase.
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(cd "$(dirname "$0")" && pwd)"
bash "$D"/supplier-orders.sh > /tmp/gidc-sg-base.txt 2>&1 || { echo "FAIL base"; tail /tmp/gidc-sg-base.txt; exit 1; }
grep -q FAIL /tmp/gidc-sg-base.txt && { echo "FAIL base checks"; grep FAIL /tmp/gidc-sg-base.txt; exit 1; }
for f in supplier-gdl.sql supplier-gdl.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sg-err || { echo FAIL; cat /tmp/gidc-sg-err; exit 1; }
done
$P t -f "$D"/supplier-gdl-checks.sql 2>&1
