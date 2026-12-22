# =====================================================================
#  GIDC  :  move one job between its old scheduled task and GIDC live / nightly
#
#    -Name "dealer sync" -To new    old task is switched OFF (kept, not deleted),
#                                   then the job starts running from GIDC live/nightly
#    -Name "dealer sync" -To old    the job stops running from GIDC live/nightly,
#                                   then the old task is switched back ON
#
#  It waits for a running copy to finish first, so the job never runs twice
#  at the same time. The old task is never deleted: going back is always
#  one command. Nothing else changes.
# =====================================================================
param(
  [Parameter(Mandatory = $true)] [string] $Name,
  [Parameter(Mandatory = $true)] [ValidateSet('new', 'old')] [string] $To,
  [int] $WaitMinutes = 30
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'gidc-jobs-common.ps1')

$job = Get-GidcJobs | Where-Object { $_.name -eq $Name } | Select-Object -First 1
if (-not $job) { Write-Host "There is no job called '$Name' in jobs.json." -ForegroundColor Red; exit 1 }
$old = $null
if ($job.oldTask) { $old = Get-ScheduledTask -TaskName $job.oldTask -ErrorAction SilentlyContinue }
$moved = @(Get-GidcSwitched)

function Wait-Until([scriptblock] $done, [string] $what) {
  $until = (Get-Date).AddMinutes($WaitMinutes)
  while (-not (& $done)) {
    if ((Get-Date) -gt $until) { throw "Gave up waiting for $what after $WaitMinutes minutes." }
    Write-Host "  waiting for $what ..."; Start-Sleep -Seconds 10
  }
}

if ($To -eq 'new') {
  if ($moved -contains $Name) { Write-Host "'$Name' already runs from GIDC $($job.group)."; exit 0 }
  $problem = Get-GidcJobProblem $job
  if ($problem) { Write-Host "Not moved: $problem" -ForegroundColor Red; exit 1 }
  if ($old) {
    Disable-ScheduledTask -TaskName $job.oldTask | Out-Null
    Write-Host "Old task '$($job.oldTask)' switched off (kept)."
    Wait-Until { (Get-ScheduledTask -TaskName $job.oldTask).State -ne 'Running' } "the old task to finish its current run"
  } elseif ($job.oldTask) { Write-Host "Note: no old task called '$($job.oldTask)' was found." -ForegroundColor Yellow }
  Set-GidcSwitched (@($moved) + $Name)
  Write-Host "'$Name' now runs from GIDC $($job.group)." -ForegroundColor Green
} else {
  if ($moved -contains $Name) {
    Set-GidcSwitched @($moved | Where-Object { $_ -ne $Name })
    Write-Host "'$Name' no longer runs from GIDC $($job.group)."
    Wait-Until {
      $s = Read-GidcState $job.group
      -not ($s[$Name] -and $s[$Name].result -eq 'running' -and $s[$Name].pid -gt 0 -and (Get-Process -Id $s[$Name].pid -ErrorAction SilentlyContinue))
    } "its current run to finish"
  }
  if ($old) {
    Enable-ScheduledTask -TaskName $job.oldTask | Out-Null
    Write-Host "Old task '$($job.oldTask)' switched back on." -ForegroundColor Green
  } elseif ($job.oldTask) { Write-Host "No old task called '$($job.oldTask)' exists to switch back on." -ForegroundColor Red; exit 1 }
}
exit 0
