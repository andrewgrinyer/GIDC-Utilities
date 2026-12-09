#!/bin/bash
# Tests sql/ge-environmental.sql against a local stand in. Needs the same
# throwaway local Postgres as run.sh (socket /tmp/pg, port 5499). Never
# points at Supabase. Runs the file twice, then checks who sees what.
#
#   ge-environmental.sh          the live shape
#   ge-environmental.sh after    after the three login files
P="psql -h /tmp/pg -p 5499 -U postgres -X -q -v ON_ERROR_STOP=1"
D="$(dirname "$0")"
$P -c "drop database if exists t" -c "create database t" postgres
sed 's/NOTNULL_HERE//' "$D"/mock-live-shape.sql | $P t >/dev/null || exit 1
$P t -f "$D"/mock-storage.sql >/dev/null || exit 1
# The three, as the live profiles have them (Ashley with a stray space).
$P t >/dev/null <<'SQL'
insert into auth.users(id,email) values (md5('andrew')::uuid,'a@x.ca'),(md5('ashley')::uuid,'b@x.ca'),(md5('kevin')::uuid,'k@x.ca');
update profiles set name='Andrew Grinyer', role='admin' where id=md5('andrew')::uuid;
update profiles set name=' ashley  grinyer', role='admin' where id=md5('ashley')::uuid;
update profiles set name='Kevin Good', role=null where id=md5('kevin')::uuid;
SQL
files="ge-environmental.sql ge-environmental.sql"
[ "$1" = after ] && files="ge-environmental.sql security-tighten.sql two-sided-access.sql email-verification.sql ge-environmental.sql"
for f in $files; do
  echo "== $f"; $P t -f "$D"/../$f >/tmp/gidc-sql-out 2>/tmp/gidc-sql-err || { echo FAIL; cat /tmp/gidc-sql-err; exit 1; }
done
cat /tmp/gidc-sql-out
$P t -c "insert into auth.users(id,email) values (md5('stranger')::uuid,'stranger@x.ca')"
[ "$1" = after ] && $P t -c "update profiles set email_verified_at = now()" >/dev/null 2>&1
$P t -f "$D"/ge-environmental-checks.sql 2>&1
