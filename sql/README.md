# The database changes that are current

Run in the Supabase SQL editor. Every file is safe to run twice, and
tested in every order against a copy of the live shape.

1. **security-tighten.sql** — closes three holes found on 21 October.
   Independent of the rest. Run this first and soon.
2. **two-sided-access.sql** — splits one role into team access and
   dealer access so a person can have either or both. Migrates existing
   dealers across. Nobody's access changes.
3. **email-verification.sql** — adds the verification record and the
   switch. Refuses to run before step 2. Changes nobody's access until
   you turn the switch on.

Steps 2 and 3 go live together with the screens that read them. The
whole order, with a test pass, is in `docs/login-rollout.md`.

**tests/** runs these files against a local stand in for the live
database, in any order and twice, and prints what each kind of login can
see. Never pointed at Supabase.

**dealer-order-number.sql** adds the Access order number to dealer
orders: shown on the portal's order list, set there by administrators,
and used by the hourly sync before it tries to match by name. Needs the
dealer-sync edge function from this same change. Independent of the
login files. `tests/order-number.sh` tests it locally.

**dealer-invoicing.sql** adds invoicing a pallet from the portal (2.09):
the invoice record, the customs papers kept per pallet, per dealer
QuickBooks settings, the QuickBooks item list and the remembered item
matches. Administrators only, through `can_invoice()`. Independent of the
login files. `tests/invoicing.sh` tests it locally. See
`docs/dealer-invoicing.md`.

**dealer-sync-check.sql** is read only. It says when the office server
last got orders through and how many portal orders are linked, and
prints the sync function's code so it can be put in the repo.

**dealer-sync-unmatched.sql** is read only. It lists the portal orders
the sync cannot match, with the Access jobs that carry the same surname.

**door-inventory.sql** adds the door inventory, the one new table, team
only. Styles and cores are not listed again: the tools page takes them
from wholesale_prices and wholesale_style_alias, and the send-order edge
function matches each new dealer order against the shelf the same way.
Independent of the login files. `tests/inventory.sh` tests it locally.

**door-inventory-count-2026-11-12.sql** loads Andrew's count of 12
November (42 lines, 54 doors) after door-inventory.sql. Styles put under
the price list's names where clear; a style the price list does not have
is Other with its name in the notes. Lines the sheet marked unclear say
"Check:" and show under Needs a check on the tools page.

**security-audit.sql** is read only and can be run any time. It reports
what is actually exposed rather than what anybody remembers writing.

Also do this in the Supabase dashboard, which no SQL file can do for
you: Authentication, Sign In / Providers, Email, turn off **Allow new
users to sign up**. Note that this stops the measurement app creating
logins, which is deliberate: logins are made on the tools site.

**paint.sql** adds the Paint tool's tables: the colours with their
coverage and warning levels, the schedule the server sends from Access,
counts, and order requests. Administrators and manufacturing only,
through can_use_paint(). The schedule is written only by the paint-sync
edge function. Independent of the login files. `tests/paint.sh` tests
it locally.

## sales-map.sql (26 Nov 2026)

The Sales Map on the tools site: `sales_map_customers`, `sales_map_showrooms`,
`sales_map_runs`, read by administrators only through `can_see_sales_map()`,
written only by `sales_map_load()` from the `sales-map-sync` edge function.
Test: `sql/tests/sales-map.sh` and `sql/tests/sales-map.sh after`.
