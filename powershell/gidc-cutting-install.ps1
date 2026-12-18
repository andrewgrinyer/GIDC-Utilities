# =====================================================================
#  GIDC  ·  Install the Cutting screen server program on SVR-GDDC
#           (Tools 3.26, 18 Dec 2026, Andrew said yes: "Install, Access
#           writes off")
#
#  Run by the GitHub Action "Server" from the downloaded branch:
#     script: powershell/gidc-cutting-install.ps1
#
#   1. Copies gidc-cutting-sync.ps1 to C:\GIDC (an older copy is kept in
#      C:\GIDC\install-backups\<time>\).
#   2. Adds the job "cutting sync" to C:\GIDC\jobs\jobs.json if it is not
#      there (jobs.json is copied first). GIDC live runs it all the time
#      ("always") and starts it again if it stops.
#   3. Switches the job on (gidc-job-switch.ps1 -Name "cutting sync" -To new).
#
#  The job runs with -NoWrite: it reads Access, sends the cut schedule and
#  drawings to Supabase, and NEVER writes Access. Writing Access is a
#  separate step after a real scan test with Andrew watching: change the
#  job's arguments (take -NoWrite off) with -Writes.
#
#  Safe to run twice: a second run copies the file again and changes
#  nothing else.
#    -Writes   set the job to write Access (only with Andrew's own yes)
#    -Off      switch the job off again (gidc-job-switch -To old)
# =====================================================================
param([switch] $Writes, [switch] $Off)
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
$name = 'cutting sync'

if ($Off) {
  & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To old
  exit $LASTEXITCODE
}

# 1. the program
if (-not $env:GIDC_REPO) { $env:GIDC_REPO = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }
& (Join-Path $jobsDir 'install-files.ps1') -From 'powershell/gidc-cutting-sync.ps1' -To 'C:\GIDC'
if (-not (Test-Path -LiteralPath 'C:\GIDC\gidc-cutting-sync.ps1')) { throw 'gidc-cutting-sync.ps1 did not arrive in C:\GIDC' }

# 2. the job
$p = Join-Path $jobsDir 'jobs.json'
$raw = Get-Content -LiteralPath $p -Raw
$o = $raw | ConvertFrom-Json
$jobs = New-Object System.Collections.ArrayList
foreach ($j in $o.jobs) { [void]$jobs.Add($j) }   # PS 5.1: unroll, never @(x | ConvertFrom-Json)
$args2 = '-ExecutionPolicy Bypass -NoProfile -File "C:\GIDC\gidc-cutting-sync.ps1"' + $(if ($Writes) { '' } else { ' -NoWrite' })
$have = $jobs | Where-Object { $_.name -eq $name } | Select-Object -First 1
if ($have -and $have.arguments -eq $args2) {
  Write-Host "jobs.json already has '$name' as wanted."
} else {
  Copy-Item -LiteralPath $p -Destination ($p + '.before-cutting-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) -Force
  if ($have) { $have.arguments = $args2; Write-Host "jobs.json: '$name' arguments now: $args2" }
  else {
    [void]$jobs.Add([pscustomobject][ordered]@{
      name = $name; group = 'live'; execute = 'powershell.exe'; arguments = $args2
      workdir = 'C:\GIDC'; checkFile = 'C:\GIDC\gidc-cutting-sync.ps1'
      schedule = [pscustomobject]@{ always = $true }; timeoutMinutes = 60
    })
    Write-Host "jobs.json: added '$name' ($args2)"
  }
  $o.jobs = @($jobs)
  ConvertTo-Json -InputObject $o -Depth 6 | Set-Content -LiteralPath $p -Encoding UTF8
}

# A running copy keeps its old arguments: stop it so GIDC live starts the new one.
if ($have -and $have.arguments -ne $args2) {
  Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*gidc-cutting-sync.ps1*' } |
    ForEach-Object { Write-Host "Stopping the running copy (pid $($_.ProcessId)) so it restarts with the new arguments."; Stop-Process -Id $_.ProcessId -Force }
}

# 3. switch it on (does nothing if it is already on)
$switched = Join-Path $jobsDir 'switched.json'
$on = (Test-Path -LiteralPath $switched) -and ((Get-Content -LiteralPath $switched -Raw) -match [regex]::Escape('"' + $name + '"'))
if ($on) { Write-Host "'$name' is already switched on in GIDC live." }
else { & (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name $name -To new }

if (-not $env:GIDC_KPI_KEY -and -not [Environment]::GetEnvironmentVariable('GIDC_KPI_KEY', 'Machine')) {
  Write-Host 'WARNING: no GIDC_KPI_KEY on this machine; the job will stop with "No GIDC_KPI_KEY".' -ForegroundColor Yellow
}
Write-Host 'Done. Log: C:\GIDC\logs\jobs\cutting sync.log and C:\GIDC\logs (cutting).' -ForegroundColor Green
