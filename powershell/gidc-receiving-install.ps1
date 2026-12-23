# =====================================================================
#  GIDC  ·  Install the Receiving server program on SVR-GDDC
#           (Tools 3.38, 20 Dec 2026; install only with Andrew's yes)
#
#  Run by the GitHub Action "Server" from the downloaded branch:
#     script: powershell/gidc-receiving-install.ps1   args: -Test | -Writes | (none) | -Off
#
#   1. Copies gidc-receiving-sync.ps1 to C:\GIDC (install-files.ps1 keeps
#      the older copy in C:\GIDC\install-backups\<time>\).
#   2. Adds or updates the job "receiving sync" in C:\GIDC\jobs\jobs.json
#      (copied first). GIDC live runs it all the time ("always").
#   3. Switches the job on (gidc-job-switch.ps1 -Name "receiving sync" -To new).
#
#    (none)   reads Access, sends open orders, NEVER writes Access (-NoWrite)
#    -Test    writes the TEST copy of Access (D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb)
#    -Writes  writes the live Access (only with Andrew's own yes)
#    -Off     switches the job off again
#
#  Safe to run twice.
# =====================================================================
param([switch] $Writes, [switch] $Test, [switch] $Off)
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
$name = 'receiving sync'
$testDb = 'D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb'

if ($Off) { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To old; exit $LASTEXITCODE }
if ($Writes -and $Test) { throw 'Pick -Writes or -Test, not both' }
if ($Test -and -not (Test-Path -LiteralPath $testDb)) { throw "No TEST copy at $testDb" }

if (-not $env:GIDC_REPO) { $env:GIDC_REPO = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell/gidc-receiving-sync.ps1' -To 'C:\GIDC'
if (-not (Test-Path -LiteralPath 'C:\GIDC\gidc-receiving-sync.ps1')) { throw 'gidc-receiving-sync.ps1 did not arrive in C:\GIDC' }

$p = Join-Path $jobsDir 'jobs.json'
$o = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
$jobs = New-Object System.Collections.ArrayList
foreach ($j in $o.jobs) { [void]$jobs.Add($j) }   # PS 5.1: unroll, never @(x | ConvertFrom-Json)
$args2 = '-ExecutionPolicy Bypass -NoProfile -File "C:\GIDC\gidc-receiving-sync.ps1"' +
         $(if ($Writes) { '' } elseif ($Test) { ' -TestDatabase "' + $testDb + '"' } else { ' -NoWrite' })
$have = $jobs | Where-Object { $_.name -eq $name } | Select-Object -First 1
if ($have -and $have.arguments -eq $args2) { Write-Host "jobs.json already has '$name' as wanted." }
else {
  Copy-Item -LiteralPath $p -Destination ($p + '.before-receiving-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -Force
  if ($have) { $have.arguments = $args2; Write-Host "jobs.json: '$name' arguments now: $args2" }
  else {
    [void]$jobs.Add([pscustomobject][ordered]@{
      name = $name; group = 'live'; execute = 'powershell.exe'; arguments = $args2
      workdir = 'C:\GIDC'; checkFile = 'C:\GIDC\gidc-receiving-sync.ps1'
      schedule = [pscustomobject]@{ always = $true }; timeoutMinutes = 60
    })
    Write-Host "jobs.json: added '$name' ($args2)"
  }
  $o.jobs = @($jobs)
  ConvertTo-Json -InputObject $o -Depth 6 | Set-Content -LiteralPath $p -Encoding UTF8
}
# a running copy keeps its old code: stop it so GIDC live starts the new one
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*gidc-receiving-sync.ps1*' } |
  ForEach-Object { Write-Host "Stopping the running copy (pid $($_.ProcessId))."; Stop-Process -Id $_.ProcessId -Force }

$switched = Join-Path $jobsDir 'switched.json'
$on = (Test-Path -LiteralPath $switched) -and ((Get-Content -LiteralPath $switched -Raw) -match [regex]::Escape('"' + $name + '"'))
if ($on) { Write-Host "'$name' is already switched on in GIDC live." } else { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To new }
if (-not $env:GIDC_KPI_KEY -and -not [Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine')) {
  Write-Host 'WARNING: no GIDC_KPI_KEY on this machine.' -ForegroundColor Yellow
}
Write-Host "Done ($(if ($Writes) { 'LIVE Access writes' } elseif ($Test) { 'TEST copy writes' } else { 'no Access writes' })). Log: C:\GIDC\logs\receiving-sync.log" -ForegroundColor Green
