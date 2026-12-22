#!/bin/bash
# Tests sql/supplier-logins.sql against a local stand in (socket /tmp/pg,
# port 5499, as run.sh). Never points at Supabase.
#   supplier-logins.sh
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(cd "$(dirname "$0")" && pwd)"
bash "$D"/change-orders.sh > /tmp/gidc-sup-base.txt 2>&1 || { echo "FAIL base"; tail /tmp/gidc-sup-base.txt; exit 1; }
grep -q FAIL /tmp/gidc-sup-base.txt && { echo "FAIL base checks"; grep FAIL /tmp/gidc-sup-base.txt; exit 1; }
for f in supplier-logins.sql supplier-logins.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sup-err || { echo FAIL; cat /tmp/gidc-sup-err; exit 1; }
done
# the earlier files run again after must keep the supplier column in the view
$P t -f "$D"/../final-measure.sql >/dev/null 2>&1 && $P t -f "$D"/../change-orders.sql >/dev/null 2>&1 || { echo "FAIL rerun order"; exit 1; }
$P t -f "$D"/supplier-logins-checks.sql
