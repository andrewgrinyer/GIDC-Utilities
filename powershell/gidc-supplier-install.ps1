# =====================================================================
#  GIDC  ·  Install the Supplier Door Orders server program on SVR-GDDC
#           (Tools 3.83, 22 Dec 2026; install only with Andrew's yes)
#
#  Run by the GitHub Action "Server" from the downloaded branch:
#     script: powershell/gidc-supplier-install.ps1
#       args: (none)   reads Access, NEVER writes it (-NoWrite): approved
#                      dates wait on the tools page as "Waiting For The Server"
#             -Test    writes approved dates into the TEST copy of Access
#                      (D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb)
#                      and reads that copy too
#             -Writes  writes approved dates into LIVE Access. Only with
#                      Andrew's own yes, after he has tried -Test.
#             -Off     switches the job off
#
#   1. Copies gidc-supplier-sync.ps1 to C:\GIDC (install-files.ps1 keeps
#      the older copy in C:\GIDC\install-backups\<time>\).
#   2. Adds or updates the job "supplier sync" in C:\GIDC\jobs\jobs.json
#      (copied first). GIDC live runs it all the time ("always").
#   3. Stops a running copy and switches the job on.
#  Safe to run twice.
# =====================================================================
param([switch] $Test, [switch] $Writes, [switch] $Off, [switch] $Gdl)   # -Gdl: also read Concept SGA (GDL) orders (needs the supplier-sync fn that takes kind)
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
$name = 'supplier sync'
if ($Off) { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To old; exit $LASTEXITCODE }
if ($Test -and $Writes) { throw 'Pick -Test or -Writes, not both' }

if (-not $env:GIDC_REPO) { $env:GIDC_REPO = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }
# the sync dot sources gidc-supplier-handles.ps1 (handle orders), so both go
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell' -To 'C:\GIDC' -Files "gidc-supplier-sync.ps1,gidc-supplier-handles.ps1"
foreach ($f in 'gidc-supplier-sync.ps1', 'gidc-supplier-handles.ps1') {
  if (-not (Test-Path -LiteralPath (Join-Path 'C:\GIDC' $f))) { throw "$f did not arrive in C:\GIDC" }
}

$testDb = 'D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb'
$mode = if ($Writes) { '' } elseif ($Test) { ' -TestDatabase "' + $testDb + '"' } else { ' -NoWrite' }
if ($Test -and -not (Test-Path -LiteralPath $testDb)) { throw "No TEST copy at $testDb" }
$args2 = '-ExecutionPolicy Bypass -NoProfile -File "C:\GIDC\gidc-supplier-sync.ps1"' + $mode
if ($Gdl) { $args2 += ' -Gdl' }

$p = Join-Path $jobsDir 'jobs.json'
$o = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
$jobs = New-Object System.Collections.ArrayList
foreach ($j in $o.jobs) { [void]$jobs.Add($j) }   # PS 5.1: unroll, never @(x | ConvertFrom-Json)
$have = $jobs | Where-Object { $_.name -eq $name } | Select-Object -First 1
if ($have -and $have.arguments -eq $args2) { Write-Host "jobs.json already has '$name' as wanted." }
else {
  Copy-Item -LiteralPath $p -Destination ($p + '.before-supplier-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -Force
  if ($have) { $have.arguments = $args2; Write-Host "jobs.json: '$name' arguments now: $args2" }
  else {
    [void]$jobs.Add([pscustomobject][ordered]@{
      name = $name; group = 'live'; execute = 'powershell.exe'; arguments = $args2
      workdir = 'C:\GIDC'; checkFile = 'C:\GIDC\gidc-supplier-sync.ps1'
      schedule = [pscustomobject]@{ always = $true }; timeoutMinutes = 60
    })
    Write-Host "jobs.json: added '$name'"
  }
  $o.jobs = @($jobs)
  ConvertTo-Json -InputObject $o -Depth 6 | Set-Content -LiteralPath $p -Encoding UTF8
}
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*gidc-supplier-sync.ps1*' } |
  ForEach-Object { Write-Host "Stopping the running copy (pid $($_.ProcessId))."; Stop-Process -Id $_.ProcessId -Force }
$switched = Join-Path $jobsDir 'switched.json'
$on = (Test-Path -LiteralPath $switched) -and ((Get-Content -LiteralPath $switched -Raw) -match [regex]::Escape('"' + $name + '"'))
if ($on) { Write-Host "'$name' is already switched on in GIDC live." } else { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To new }
if (-not $env:GIDC_KPI_KEY -and -not [Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine')) { Write-Host 'WARNING: no GIDC_KPI_KEY on this machine.' -ForegroundColor Yellow }
$what = if ($Writes) { 'LIVE Access writes ON' } elseif ($Test) { 'writes go to the TEST copy only' } else { 'read only, no Access writes' }
Write-Host "Done ($what). Log: C:\GIDC\logs\supplier-sync.log" -ForegroundColor Green
