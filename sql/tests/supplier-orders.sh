#!/bin/bash
# Tests sql/supplier-orders.sql against a local stand in (socket /tmp/pg,
# port 5499, as run.sh). Never points at Supabase. Builds on
# supplier-logins.sh, adds the files it needs, runs it twice, then checks
# who may see and do what.
#   supplier-orders.sh
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(cd "$(dirname "$0")" && pwd)"
bash "$D"/supplier-logins.sh > /tmp/gidc-so-base.txt 2>&1 || { echo "FAIL base"; tail /tmp/gidc-so-base.txt; exit 1; }
grep -q FAIL /tmp/gidc-so-base.txt && { echo "FAIL base checks"; grep FAIL /tmp/gidc-so-base.txt; exit 1; }
$P t -f "$D"/mock-storage.sql >/dev/null 2>&1
$P t -c "do \$\$ begin create role service_role nologin; exception when duplicate_object then null; end \$\$" >/dev/null
# the live dealer_orders has these (other SQL files add them); sup_portal_links must work with them
$P t -c "alter table dealer_orders add column if not exists access_order_no text; alter table dealer_orders add column if not exists split_of uuid" >/dev/null
for f in supplies.sql paint.sql ordered-items.sql supplier-orders.sql supplier-orders.sql; do
  echo "== $f"; $P t -f "$D"/../$f >/dev/null 2>/tmp/gidc-so-err || { echo FAIL; cat /tmp/gidc-so-err; exit 1; }
done
$P t -f "$D"/supplier-orders-checks.sql
$P t -f "$D"/supplier-handles-checks.sql
# a third run of the file keeps every choice and vendor
$P t -f "$D"/../supplier-orders.sql >/dev/null 2>/tmp/gidc-so-err || { echo FAIL third run; cat /tmp/gidc-so-err; exit 1; }
$P t -At -c "select case when (select count(*) from sup_access where kind = 'handles' and vendor = 'Elmira') = 2 and (select count(*) from sup_access where kind = 'handles' and vendor is null) = 1 and (select count(*) from sup_choice) = 4 then 'PASS running the file again keeps the handle choices' else 'FAIL choices lost' end"
