# =====================================================================
#  GIDC  :  install the GitHub runner watchdog (19 Dec 2026)
#
#  1. copies gidc-runner-watchdog.ps1 to C:\GIDC\jobs
#  2. adds the job "runner watchdog" (GIDC live, every 5 minutes) to
#     C:\GIDC\jobs\jobs.json if it is not there; every other job is kept
#     exactly as it is (a copy of jobs.json is kept first)
#  3. switches it on (gidc-job-switch.ps1 -To new)
#  Safe to run twice. Undo: gidc-job-switch.ps1 -Name "runner watchdog" -To old
# =====================================================================
$ErrorActionPreference = 'Stop'
$jobsDir = 'C:\GIDC\jobs'
$src = Join-Path $PSScriptRoot 'gidc-runner-watchdog.ps1'
Copy-Item -LiteralPath $src -Destination (Join-Path $jobsDir 'gidc-runner-watchdog.ps1') -Force
Write-Host "1. Copied the watchdog to $jobsDir"

$file = Join-Path $jobsDir 'jobs.json'
$raw = Get-Content -LiteralPath $file -Raw
$doc = $raw | ConvertFrom-Json
$names = @($doc.jobs | ForEach-Object { $_.name })
if ($names -contains 'runner watchdog') {
  Write-Host '2. jobs.json already has "runner watchdog"'
} else {
  Copy-Item -LiteralPath $file -Destination ($file + '.' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.bak')
  $job = [pscustomobject]@{
    name = 'runner watchdog'; group = 'live'; execute = 'powershell.exe'
    arguments = '-ExecutionPolicy Bypass -NoProfile -File "C:\GIDC\jobs\gidc-runner-watchdog.ps1"'
    workdir = 'C:\GIDC\jobs'; checkFile = 'C:\GIDC\jobs\gidc-runner-watchdog.ps1'
    schedule = [pscustomobject]@{ everyMinutes = 5 }; timeoutMinutes = 3
  }
  $list = New-Object System.Collections.ArrayList
  foreach ($j in $doc.jobs) { [void]$list.Add($j) }
  [void]$list.Add($job)
  $doc.jobs = $list.ToArray()
  $doc | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $file -Encoding UTF8
  $check = @((Get-Content -LiteralPath $file -Raw | ConvertFrom-Json).jobs | ForEach-Object { $_.name })
  if ($check.Count -ne $names.Count + 1) { throw "jobs.json check failed ($($check.Count) jobs, expected $($names.Count + 1)); the .bak copy is beside it" }
  Write-Host "2. Added 'runner watchdog' to jobs.json ($($check.Count) jobs)"
}
& (Join-Path $jobsDir 'gidc-job-switch.ps1') -Name 'runner watchdog' -To new
Write-Host '3. Done. Log: C:\GIDC\logs\jobs\runner watchdog.log'
