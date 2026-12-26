# =====================================================================
#  Runner watchdog fix (24 Dec 2026). Safe to run twice.
#  The runner hung after finishing a job's work (job dropped at 10 min, no
#  log) while Runner.Worker stayed alive, and the old watchdog took a live
#  worker as "a job is running" for 130 min. The new copy also restarts the
#  runner when a worker outlives its job (a "completed" / "lost
#  communication" / next "Running job" line logged after it started, at
#  least 5 min ago). Copies gidc-runner-watchdog.ps1 into C:\GIDC\jobs;
#  install-files.ps1 keeps the old copy in C:\GIDC\install-backups\<time>\.
#  GIDC live keeps running it on its own schedule; nothing else changes.
#  Server Action: folder powershell/pack-watchdog, script powershell/pack-watchdog/install-watchdog.ps1
# =====================================================================
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell/pack-watchdog' -To $jobsDir -Files 'gidc-runner-watchdog.ps1'
$f = 'gidc-runner-watchdog.ps1'
$a = (Get-FileHash -LiteralPath (Join-Path $jobsDir $f) -Algorithm SHA1).Hash
$b = (Get-FileHash -LiteralPath (Join-Path $env:GIDC_REPO ('powershell\pack-watchdog\' + $f)) -Algorithm SHA1).Hash
Write-Host "$f live SHA1 $a, branch $b, $(if ($a -eq $b) { 'MATCH' } else { 'DIFFERENT' })"
if ($a -ne $b) { throw "$f did not install" }
& (Join-Path $jobsDir $f) -WhatIf
Write-Host 'Done.' -ForegroundColor Green
