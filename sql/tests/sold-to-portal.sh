#!/bin/bash
# Tests sql/sold-jobs-to-portal.sql against a local stand in (socket
# /tmp/pg, port 5499, as run.sh). Never points at Supabase.
#   sold-to-portal.sh
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(cd "$(dirname "$0")" && pwd)"
$P -c "drop database if exists t" -c "create database t" postgres >/dev/null
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
for f in mock-measurement-jobs.sql mock-dealer-sync.sql mock-split-shape.sql; do $P t -f "$D"/$f >/dev/null || { echo "FAIL $f"; exit 1; }; done
# live has created_by not null (Andrew's file 10, 10 Dec)
$P t -c "update dealer_orders set created_by = gen_random_uuid() where created_by is null" -c "alter table dealer_orders alter column created_by set not null" \
  -c "create function stamp_creator() returns trigger language plpgsql as \$\$ begin new.created_by := auth.uid(); return new; end \$\$" \
  -c "create trigger stamp_creator before insert on dealer_orders for each row execute function stamp_creator()" >/dev/null || exit 1
for f in measurement-access-link.sql sold-jobs-to-portal.sql sold-jobs-to-portal.sql final-measure.sql final-measure.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-sold-err || { echo FAIL; cat /tmp/gidc-sold-err; exit 1; }
done
$P t -f "$D"/sold-to-portal-checks.sql
