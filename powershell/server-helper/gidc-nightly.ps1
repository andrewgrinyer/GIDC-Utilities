# =====================================================================
#  GIDC nightly  :  one task each night for every less urgent server job
#
#  Started by the scheduled task "GIDC nightly". Runs each "nightly" job in
#  jobs.json, in the order listed, one after another, each in its own hidden
#  process with its own log (C:\GIDC\logs\jobs\<job>.log). A job that fails
#  or runs too long is noted and the next job still runs.
#
#  Only jobs listed in switched.json run here (moved from their old task by
#  gidc-job-switch.ps1). With nothing moved, this does nothing at all.
#
#  Status: C:\GIDC\status\STATUS.txt and status-nightly.json
#  To run one job by hand:   ... -File gidc-nightly.ps1 -Only "job name"
# =====================================================================
param([string] $Only = '')

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'gidc-jobs-common.ps1')

$mutex = New-Object System.Threading.Mutex($false, 'Global\GIDC-nightly')
if (-not $mutex.WaitOne(0)) { Write-Host 'GIDC nightly is already running.'; exit 0 }

function Stamp([datetime] $t) { $t.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) }
$state = Read-GidcState 'nightly'
$moved = Get-GidcSwitched
try {
  foreach ($job in @(Get-GidcJobs | Where-Object { $_.group -eq 'nightly' })) {
    $name = [string]$job.name
    if ($Only -and $name -ne $Only) { continue }
    $st = [pscustomobject]@{ name = $name; lastStart = ''; lastEnd = ''; result = 'not moved here yet'; pid = 0; nextRun = '' }
    if ($state[$name]) { $st = $state[$name] }
    $state[$name] = $st
    if ($moved -notcontains $name -and -not $Only) { $st.result = 'not moved here yet'; continue }
    $problem = Get-GidcJobProblem $job
    if ($problem) { $st.result = $problem; $st.lastStart = Stamp (Get-Date); Write-GidcState 'nightly' $state; continue }
    $timeout = if ($job.timeoutMinutes) { [double]$job.timeoutMinutes } else { 120 }
    $st.lastStart = Stamp (Get-Date); $st.result = 'running'; $st.lastEnd = ''
    Write-GidcState 'nightly' $state
    try {
      $p = Start-GidcJob $job
      $st.pid = $p.Id
      if ($p.WaitForExit([int]($timeout * 60000))) {
        $st.result = if ($p.ExitCode -eq 0) { 'ok' } else { 'exit code ' + $p.ExitCode }
      } else {
        Stop-GidcTree $p.Id
        Add-Content -LiteralPath (Get-GidcLogPath $job) -Value ("===== stopped after {0} minutes (too long)" -f $timeout)
        $st.result = "stopped, ran over $timeout minutes"
      }
    } catch { $st.result = 'could not start: ' + $_.Exception.Message }
    $st.pid = 0; $st.lastEnd = Stamp (Get-Date)
    Write-GidcState 'nightly' $state
  }
  Write-GidcState 'nightly' $state
} finally { $mutex.ReleaseMutex() }
