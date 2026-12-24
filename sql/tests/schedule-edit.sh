#!/bin/bash
# Tests sql/schedule-edit.sql against a local stand in (socket /tmp/pg,
# port 5499, as run.sh). Never points at Supabase. Builds on
# supplier-orders.sh (the sup_moves queue), adds the production board, runs
# the file twice, then checks who may move what and the step order rule.
#   schedule-edit.sh
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(cd "$(dirname "$0")" && pwd)"
bash "$D"/supplier-orders.sh > /tmp/gidc-se-base.txt 2>&1 || { echo "FAIL base"; tail /tmp/gidc-se-base.txt; exit 1; }
grep -q FAIL /tmp/gidc-se-base.txt && { echo "FAIL base checks"; grep FAIL /tmp/gidc-se-base.txt; exit 1; }
for f in production-board.sql schedule-edit.sql schedule-edit.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-se-err || { echo FAIL; cat /tmp/gidc-se-err; exit 1; }
done
$P t -f "$D"/schedule-edit-checks.sql 2>&1
