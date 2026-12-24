# =====================================================================
#  GIDC  :  put the Access syncs that crash on close through gidc-safe-exit.ps1
#  (24 Dec 2026). Safe to run twice: a job already through it is left alone.
#
#  Edits C:\GIDC\jobs\jobs.json IN PLACE (other threads add jobs to it on
#  the server, so it is never replaced from GitHub here). The old file is
#  copied to C:\GIDC\install-backups\<time>\ first.
#
#    web leads sync, sales map sync   arguments go through the wrapper
#    KPI import                       added as a GIDC live job, hourly at :07,
#                                     same arguments as the task GIDC KPI import
#                                     (switched over by gidc-job-switch.ps1,
#                                     which turns the old task off, never deletes it)
#  materials sync needs no change here: gidc-materials-sync.ps1 runs its
#  parts through the wrapper itself.
#
#  Undo: copy the backup jobs.json back, and
#        gidc-job-switch.ps1 -Name "KPI import" -To old
# =====================================================================
param([string] $JobsFile = 'C:\GIDC\jobs\jobs.json')
$ErrorActionPreference = 'Stop'
$safe = 'C:\GIDC\jobs\gidc-safe-exit.ps1'
if (-not (Test-Path -LiteralPath $safe)) { Write-Host "Install gidc-safe-exit.ps1 into C:\GIDC\jobs first." -ForegroundColor Red; exit 1 }

$raw = Get-Content -LiteralPath $JobsFile -Raw
$j = $raw | ConvertFrom-Json
$backup = Join-Path 'C:\GIDC\install-backups' ((Get-Date).ToString('yyyy-MM-dd_HHmmss') + '_jobs-json')
New-Item -ItemType Directory -Path $backup -Force | Out-Null
Copy-Item -LiteralPath $JobsFile -Destination (Join-Path $backup 'jobs.json') -Force
Write-Host "Old jobs.json copied to $backup"

$changed = 0
foreach ($name in @('web leads sync', 'sales map sync')) {
  $job = @($j.jobs) | Where-Object { $_.name -eq $name } | Select-Object -First 1
  if (-not $job) { Write-Host "  no job '$name', skipped" -ForegroundColor Yellow; continue }
  if ($job.arguments -match 'gidc-safe-exit') { Write-Host "  '$name' already through the wrapper"; continue }
  $new = $job.arguments -replace '-File\s+"([^"]+)"', ('-File "' + $safe + '" -GidcScript "$1"')
  if ($new -eq $job.arguments) { Write-Host "  '$name': could not find -File in its arguments, left alone" -ForegroundColor Yellow; continue }
  $job.arguments = $new
  Write-Host "  '$name' now: $new"
  $changed++
}

$kpi = @($j.jobs) | Where-Object { $_.name -eq 'KPI import' } | Select-Object -First 1
if ($kpi) { Write-Host "  'KPI import' job already there" }
else {
  $task = Get-ScheduledTask -TaskName 'GIDC KPI import' -ErrorAction SilentlyContinue
  if (-not $task) { Write-Host "  no task GIDC KPI import, KPI not added" -ForegroundColor Yellow }
  else {
    $a = $task.Actions | Select-Object -First 1
    $args0 = [string]$a.Arguments
    $script = if ($args0 -match '-File\s+"([^"]+)"') { $Matches[1] } else { $null }
    if (-not $script) { Write-Host "  could not read the KPI task's script, KPI not added" -ForegroundColor Yellow }
    else {
      $at = 7
      $t = $task.Triggers | Select-Object -First 1
      if ($t -and $t.StartBoundary) { try { $at = ([datetimeoffset]::Parse($t.StartBoundary)).Minute } catch { } }
      $newArgs = $args0 -replace '-File\s+"([^"]+)"', ('-File "' + $safe + '" -GidcScript "$1"')
      $entry = [pscustomobject][ordered]@{
        name = 'KPI import'; group = 'live'; execute = 'powershell.exe'; arguments = $newArgs
        workdir = $(if ($a.WorkingDirectory) { $a.WorkingDirectory } else { 'C:\GIDC' }); checkFile = $script
        schedule = [pscustomobject][ordered]@{ everyMinutes = 60; atMinute = $at }; timeoutMinutes = 30
        oldTask = 'GIDC KPI import'
      }
      $j.jobs = @($j.jobs) + $entry
      Write-Host "  'KPI import' added, hourly at :$('{0:00}' -f $at): $newArgs"
      $changed++
    }
  }
}

if ($changed) {
  $tmp = $JobsFile + '.new'
  ConvertTo-Json -InputObject $j -Depth 10 | Set-Content -LiteralPath $tmp -Encoding UTF8
  $null = Get-Content -LiteralPath $tmp -Raw | ConvertFrom-Json   # must read back
  Move-Item -LiteralPath $tmp -Destination $JobsFile -Force
  Write-Host "jobs.json saved, $changed change(s)." -ForegroundColor Green
} else { Write-Host "Nothing to change." }
exit 0
