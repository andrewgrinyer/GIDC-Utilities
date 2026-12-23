# =====================================================================
#  GIDC  ·  Install the Order Details list server program on SVR-GDDC
#           (Tools 3.131, 23 Dec 2026; install only with Andrew's yes)
#
#  Run by the GitHub Action "Server" from the downloaded branch:
#     script: powershell/gidc-order-list-install.ps1   args: (none) | -Off
#
#   1. Copies gidc-order-list-sync.ps1 to C:\GIDC (install-files.ps1 keeps
#      the older copy in C:\GIDC\install-backups\<time>\).
#   2. Adds or updates the job "order list sync" in C:\GIDC\jobs\jobs.json
#      (copied first). GIDC live runs it all the time ("always").
#   3. Switches the job on (gidc-job-switch.ps1 -Name "order list sync" -To new).
#
#  The program only READS Access (Mode=Read). It never writes it.
#  -Off switches the job off again. Safe to run twice.
# =====================================================================
param([switch] $Off)
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
$name = 'order list sync'
if ($Off) { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To old; exit $LASTEXITCODE }

if (-not $env:GIDC_REPO) { $env:GIDC_REPO = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell/gidc-order-list-sync.ps1' -To 'C:\GIDC'
if (-not (Test-Path -LiteralPath 'C:\GIDC\gidc-order-list-sync.ps1')) { throw 'gidc-order-list-sync.ps1 did not arrive in C:\GIDC' }

$p = Join-Path $jobsDir 'jobs.json'
$o = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
$jobs = New-Object System.Collections.ArrayList
foreach ($j in $o.jobs) { [void]$jobs.Add($j) }   # PS 5.1: unroll, never @(x | ConvertFrom-Json)
$args2 = '-ExecutionPolicy Bypass -NoProfile -File "C:\GIDC\gidc-order-list-sync.ps1"'
$have = $jobs | Where-Object { $_.name -eq $name } | Select-Object -First 1
if ($have -and $have.arguments -eq $args2) { Write-Host "jobs.json already has '$name' as wanted." }
else {
  Copy-Item -LiteralPath $p -Destination ($p + '.before-order-list-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -Force
  if ($have) { $have.arguments = $args2; Write-Host "jobs.json: '$name' arguments now: $args2" }
  else {
    [void]$jobs.Add([pscustomobject][ordered]@{
      name = $name; group = 'live'; execute = 'powershell.exe'; arguments = $args2
      workdir = 'C:\GIDC'; checkFile = 'C:\GIDC\gidc-order-list-sync.ps1'
      schedule = [pscustomobject]@{ always = $true }; timeoutMinutes = 60
    })
    Write-Host "jobs.json: added '$name'"
  }
  $o.jobs = @($jobs)
  ConvertTo-Json -InputObject $o -Depth 6 | Set-Content -LiteralPath $p -Encoding UTF8
}
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*gidc-order-list-sync.ps1*' } |
  ForEach-Object { Write-Host "Stopping the running copy (pid $($_.ProcessId))."; Stop-Process -Id $_.ProcessId -Force }
$switched = Join-Path $jobsDir 'switched.json'
$on = (Test-Path -LiteralPath $switched) -and ((Get-Content -LiteralPath $switched -Raw) -match [regex]::Escape('"' + $name + '"'))
if ($on) { Write-Host "'$name' is already switched on in GIDC live." } else { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To new }
if (-not $env:GIDC_KPI_KEY -and -not [Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine')) { Write-Host 'WARNING: no GIDC_KPI_KEY on this machine.' -ForegroundColor Yellow }
Write-Host "Done. Read only. Log: C:\GIDC\logs\order-list-sync.log" -ForegroundColor Green
