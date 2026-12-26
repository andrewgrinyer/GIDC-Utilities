# GIDC Live Code Snapshot (Read Only, For Security Scanning)

This repository is a one time copy of the code that runs Grinyer Interior Doors & Closets' live systems, taken 26 Dec 2026. It exists only so an outside security scanner can read everything in one place. Nothing here is installed from this copy, and nothing in it runs.

Copyright Andrew Grinyer. Private.

## What Is In It

| Folder | What it is | Live at |
|---|---|---|
| apps/quotation-utility | Quotation Utility (sales measuring and estimates app) | measurement.gidc.ca |
| apps/dealer-portal | Dealer portal (no Cloudflare Access in front; database rules are the only guard) | dealers.gidc.ca |
| apps/tools-site | Staff tools site (behind Cloudflare Access) | tools.gidc.ca |
| apps/final-measure | Final Measure app | finalmeasure.gidc.ca |
| supabase/functions | Supabase edge functions (41) | Supabase project baakegbtuygtldksmant |
| sql | Database rules, tables and functions (row level security lives here) | Supabase |
| server/powershell | Scripts that run on the office server against the Access database | Office server |
| apps-script | Google Apps Script for the website contact form sheet | Google |
| docs/workflows-as-text | The GitHub Actions that install the above, renamed to .txt so they cannot run here | |
| docs/CONTEXT.md | System notes: how the pieces fit and why | |

`SOURCES.tsv` lists, for every folder and file, the commit it was taken from and how that commit was chosen.

## How Accurate It Is

- The four web apps are exactly the commits Cloudflare records as live.
- 25 of the 41 edge functions and most SQL files are exactly the commits recorded by the install log in Supabase. The other 16 functions were installed by hand before that log existed, so the newest version in the source repository is used.
- Server scripts are the newest version of each file in the source repository; the copies on the server are not recorded, so a few may differ.
- Pictures, videos, PDFs and other non code files were left out.
- No git history, no customer data, no secrets. The `sb_publishable_` Supabase key appears in pages on purpose: it is public by design and grants nothing on its own.
