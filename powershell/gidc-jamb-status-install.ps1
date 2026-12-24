# =====================================================================
#  GIDC  ·  Install the Phase 1 jamb status program on SVR-GDDC
#           (24 Dec 2026; install only with Andrew's yes)
#
#  Run by the GitHub Action "Server" from the downloaded branch:
#     script: powershell/gidc-jamb-status-install.ps1   args: (none) | -Off
#
#   1. Copies gidc-jamb-status.ps1 to C:\GIDC (install-files.ps1 keeps the
#      older copy in C:\GIDC\install-backups\<time>\).
#   2. One dry run against live Access (-WhatIf -Once): shows what it would
#      put back, writes nothing, and seeds its memory of each order's status.
#   3. Adds or updates the job "jamb status" in C:\GIDC\jobs\jobs.json (copied
#      first): GIDC live runs it all the time ("always"); it reads every minute.
#   4. Switches the job on (gidc-job-switch.ps1 -Name "jamb status" -To new).
#
#  It WRITES Access, and only this: Orders.OrderStatusID from 12
#  Revisit/Repair Booked back to the earlier status, for a [Phase 1 Jambs]
#  Revisit on an order with no install date (see gidc-jamb-status.ps1).
#  -Off switches the job off again. Safe to run twice.
# =====================================================================
param([switch] $Off)
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
$name = 'jamb status'
if ($Off) { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To old; exit $LASTEXITCODE }

if (-not $env:GIDC_REPO) { $env:GIDC_REPO = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell/gidc-jamb-status.ps1' -To 'C:\GIDC'
if (-not (Test-Path -LiteralPath 'C:\GIDC\gidc-jamb-status.ps1')) { throw 'gidc-jamb-status.ps1 did not arrive in C:\GIDC' }

Write-Host "Dry run against live Access (nothing written):"
$dry = Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', '"C:\GIDC\gidc-jamb-status.ps1"', '-Once', '-WhatIf' -PassThru -NoNewWindow -RedirectStandardOutput 'C:\GIDC\jamb-status-dry.txt'
if (-not $dry.WaitForExit(180000)) { try { $dry.Kill() } catch { }; throw 'The dry run did not finish in 3 minutes: not installed' }
Get-Content 'C:\GIDC\jamb-status-dry.txt' | Where-Object { $_ -notmatch '^What if' } | ForEach-Object { Write-Host "   $_" }
$tail = @(Get-Content 'C:\GIDC\logs\jamb-status.log' -Tail 3)
$tail | ForEach-Object { Write-Host "   log: $_" }
if (($tail -join ' ') -notmatch 'pass done' -or ($tail -join ' ') -match 'error:') { throw 'The dry run did not end cleanly: not installed' }

$p = Join-Path $jobsDir 'jobs.json'
$o = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
$jobs = New-Object System.Collections.ArrayList
foreach ($j in $o.jobs) { [void]$jobs.Add($j) }   # PS 5.1: unroll, never @(x | ConvertFrom-Json)
$args2 = '-ExecutionPolicy Bypass -NoProfile -File "C:\GIDC\gidc-jamb-status.ps1"'
$have = $jobs | Where-Object { $_.name -eq $name } | Select-Object -First 1
if ($have -and $have.arguments -eq $args2) { Write-Host "jobs.json already has '$name' as wanted." }
else {
  Copy-Item -LiteralPath $p -Destination ($p + '.before-jamb-status-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -Force
  if ($have) { $have.arguments = $args2; Write-Host "jobs.json: '$name' arguments now: $args2" }
  else {
    [void]$jobs.Add([pscustomobject][ordered]@{
      name = $name; group = 'live'; execute = 'powershell.exe'; arguments = $args2
      workdir = 'C:\GIDC'; checkFile = 'C:\GIDC\gidc-jamb-status.ps1'
      schedule = [pscustomobject]@{ always = $true }; timeoutMinutes = 60
    })
    Write-Host "jobs.json: added '$name'"
  }
  $o.jobs = @($jobs)
  ConvertTo-Json -InputObject $o -Depth 6 | Set-Content -LiteralPath $p -Encoding UTF8
}
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*gidc-jamb-status.ps1*' -and $_.CommandLine -notlike '*-WhatIf*' } |
  ForEach-Object { Write-Host "Stopping the running copy (pid $($_.ProcessId)), GIDC live starts the new one."; Stop-Process -Id $_.ProcessId -Force }
$switched = Join-Path $jobsDir 'switched.json'
$on = (Test-Path -LiteralPath $switched) -and ((Get-Content -LiteralPath $switched -Raw) -match [regex]::Escape('"' + $name + '"'))
if ($on) { Write-Host "'$name' is already switched on in GIDC live." } else { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To new }
Write-Host "Done. Log: C:\GIDC\logs\jamb-status.log  Changes: C:\GIDC\jamb-status\access-writes.csv" -ForegroundColor Green
