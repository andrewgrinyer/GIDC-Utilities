# Security scan snapshot

Builds a clean copy of the live code (no history, no workflows that run, no customer data)
for an outside scanner such as Codex Security. Pushed to the private repo
andrewgrinyer/gidc-security-scan.

1. installlog.tsv = latest row per function and SQL file from gidc_ops.install_log
   (run sql/checks/live-install-log.sql through install-supabase.yml, mode read-only).
2. Live site commits come from deploy-cloudflare.yml in check mode ("Recorded commit"); edit them in build.sh.
3. bash scripts/security-snapshot/build.sh, then check for secrets before pushing.
