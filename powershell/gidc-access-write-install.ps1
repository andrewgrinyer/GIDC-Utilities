# =====================================================================
#  GIDC  ·  Install the Write To Access server program on SVR-GDDC
#           (dealer portal 2.33, 19 Dec 2026)
#
#  Run by the GitHub Action "Server" from the downloaded branch:
#     script: powershell/gidc-access-write-install.ps1
#
#   1. Copies gidc-access-write.ps1 to C:\GIDC (an older copy is kept in
#      C:\GIDC\install-backups\<time>\).
#   2. Adds the job "access write" to C:\GIDC\jobs\jobs.json if it is not
#      there (jobs.json is copied first). GIDC live runs it all the time
#      ("always") and starts it again if it stops.
#   3. Switches the job on (gidc-job-switch.ps1 -Name "access write" -To new).
#
#  The job runs with -NoWrite: it only reads each dealer's address off
#  Access for the portal's preview, and NEVER takes an order or writes
#  Access. Writing is a separate step, only with Andrew's own yes, after
#  the proof on a copy (gidc-access-write-test.ps1): -Writes.
#
#  Safe to run twice: a second run copies the file again and changes
#  nothing else.
#    -Test     set the job to take portal jobs and write ONLY the TEST copy
#              (D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb,
#              Andrew 19 Dec: try real orders there first)
#    -Writes   set the job to write live Access (only with Andrew's own yes)
#    -Off      switch the job off again (gidc-job-switch -To old)
#    -FoldersBackfill  portal 2.41: after installing, make the estimate and sold
#              folders of DEALER orders and save the order form into
#              the order folder (made when missing) for live writes made before
# =====================================================================
param([switch] $Test, [switch] $Writes, [switch] $Off, [switch] $FoldersBackfill, [string] $BackfillOrderNos = '')
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
$name = 'access write'

if ($Off) {
  & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To old
  exit $LASTEXITCODE
}

# 1. the program
if (-not $env:GIDC_REPO) { $env:GIDC_REPO = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell/gidc-access-write.ps1' -To 'C:\GIDC'
if (-not (Test-Path -LiteralPath 'C:\GIDC\gidc-access-write.ps1')) { throw 'gidc-access-write.ps1 did not arrive in C:\GIDC' }
# portal 2.41: the PRLD robot's order folder finder, for the order form copy
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell/prld-to-xml/gidc-prld-common.ps1' -To 'C:\GIDC'
if (-not (Test-Path -LiteralPath 'C:\GIDC\gidc-prld-common.ps1')) { throw 'gidc-prld-common.ps1 did not arrive in C:\GIDC' }

# 2. the job
$p = Join-Path $jobsDir 'jobs.json'
$raw = Get-Content -LiteralPath $p -Raw
$o = $raw | ConvertFrom-Json
$jobs = New-Object System.Collections.ArrayList
foreach ($j in $o.jobs) { [void]$jobs.Add($j) }   # PS 5.1: unroll, never @(x | ConvertFrom-Json)
if ($Test -and $Writes) { throw 'Pick -Test or -Writes, not both.' }
$testDb = 'D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb'
if ($Test -and -not (Test-Path -LiteralPath $testDb)) { throw "No TEST copy at $testDb (run gidc-access-test-setup.ps1 first)." }
$args2 = '-ExecutionPolicy Bypass -NoProfile -File "C:\GIDC\gidc-access-write.ps1"' +
  $(if ($Test) { ' -TestDatabase "' + $testDb + '"' } elseif ($Writes) { '' } else { ' -NoWrite' })
Write-Host ("Mode: " + $(if ($Test) { "TEST copy only" } elseif ($Writes) { "LIVE Access" } else { "read only (dealer details)" }))
$have = $jobs | Where-Object { $_.name -eq $name } | Select-Object -First 1
if ($have -and $have.arguments -eq $args2) {
  Write-Host "jobs.json already has '$name' as wanted."
} else {
  Copy-Item -LiteralPath $p -Destination ($p + '.before-access-write-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -Force
  if ($have) { $have.arguments = $args2; Write-Host "jobs.json: '$name' arguments now: $args2" }
  else {
    [void]$jobs.Add([pscustomobject][ordered]@{
      name = $name; group = 'live'; execute = 'powershell.exe'; arguments = $args2
      workdir = 'C:\GIDC'; checkFile = 'C:\GIDC\gidc-access-write.ps1'
      schedule = [pscustomobject]@{ always = $true }; timeoutMinutes = 60
    })
    Write-Host "jobs.json: added '$name' ($args2)"
  }
  $o.jobs = @($jobs)
  ConvertTo-Json -InputObject $o -Depth 6 | Set-Content -LiteralPath $p -Encoding UTF8
}

# A running copy keeps its old code and arguments: stop it so GIDC live
# starts the new one (within a minute).
if ($have) {
  Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*gidc-access-write.ps1*' } |
    ForEach-Object { Write-Host "Stopping the running copy (pid $($_.ProcessId)) so it restarts with the new copy."; Stop-Process -Id $_.ProcessId -Force }
}

# 3. switch it on (does nothing if it is already on)
$switched = Join-Path $jobsDir 'switched.json'
$on = (Test-Path -LiteralPath $switched) -and ((Get-Content -LiteralPath $switched -Raw) -match [regex]::Escape('"' + $name + '"'))
if ($on) { Write-Host "'$name' is already switched on in GIDC live." }
else { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To new }

if (-not $env:GIDC_KPI_KEY -and -not [Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine')) {
  Write-Host 'WARNING: no GIDC_KPI_KEY on this machine; the job will stop with "No GIDC_KPI_KEY".' -ForegroundColor Yellow
}
if ($FoldersBackfill) {
  if (-not $env:GIDC_KPI_KEY) { $env:GIDC_KPI_KEY = [Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine') }
  Write-Host 'Order forms into the order folders for live writes made before portal 2.41:' -ForegroundColor Cyan
  & powershell.exe -ExecutionPolicy Bypass -NoProfile -File 'C:\GIDC\gidc-access-write.ps1' -FoldersBackfill -BackfillOrderNos $(if ($BackfillOrderNos) { $BackfillOrderNos } else { throw 'Give -BackfillOrderNos (Access job numbers) with -FoldersBackfill' })
}
Write-Host 'Done. Log: C:\GIDC\logs\jobs\access write.log and C:\GIDC\logs\access-write.log.' -ForegroundColor Green
