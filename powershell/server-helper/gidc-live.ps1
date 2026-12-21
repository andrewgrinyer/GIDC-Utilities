# =====================================================================
#  GIDC live  :  one always running task for every frequent server job
#
#  Started by the scheduled task "GIDC live" at start up and checked every
#  5 minutes (a check while it runs does nothing). Every few seconds it reads
#  jobs.json, and starts each "live" job that is due, in its own hidden
#  process with its own log (C:\GIDC\logs\jobs\<job>.log), so one job failing
#  or hanging never stops the others. A job that runs too long is stopped.
#
#  Only jobs listed in switched.json run here (moved from their old task by
#  gidc-job-switch.ps1). With nothing moved, this does nothing at all.
#
#  Status: C:\GIDC\status\STATUS.txt and status-live.json
#  To stop it for a while: create the file C:\GIDC\jobs\STOP-LIVE
#  It also exits by itself when this file is replaced by an install, and the
#  task starts the new copy within 5 minutes. Jobs it started keep running.
# =====================================================================
param([int] $TickSeconds = 5, [int] $RunForSeconds = 0)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'gidc-jobs-common.ps1')

$mutex = New-Object System.Threading.Mutex($false, 'Global\GIDC-live')
if (-not $mutex.WaitOne(0)) { Write-Host 'GIDC live is already running.'; exit 0 }

$me = $PSCommandPath
$myStamp = (Get-Item -LiteralPath $me).LastWriteTimeUtc
$state = Read-GidcState 'live'
$procs = @{}
$began = Get-Date
$lastWrite = [datetime]::MinValue

function Get-NextRun($job, [datetime] $from) {
  $s = $job.schedule
  if ($s.always) { return $from }
  $mins = if ($s.everySeconds) { [double]$s.everySeconds / 60 } elseif ($s.everyMinutes) { [double]$s.everyMinutes } else { 60 }
  if ($null -ne $s.atMinute -and $mins -ge 60) {
    $hours = [int][math]::Max(1, [math]::Round($mins / 60))
    $t = $from.Date.AddHours($from.Hour).AddMinutes([int]$s.atMinute)
    while ($t -le $from -or ($t.Hour % $hours) -ne 0) { $t = $t.AddHours(1) }
    return $t
  }
  return $from.AddMinutes($mins)
}

function ToTime($s) { if ($s) { try { return [datetime]::Parse($s, [Globalization.CultureInfo]::InvariantCulture) } catch { } }; return $null }
function Stamp([datetime] $t) { $t.ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture) }

try {
  while ($true) {
    if (Test-Path -LiteralPath (Join-Path $GidcJobs 'STOP-LIVE')) { Write-Host 'STOP-LIVE found, stopping.'; break }
    if ((Get-Item -LiteralPath $me).LastWriteTimeUtc -ne $myStamp) { Write-Host 'A new copy was installed, exiting so the task starts it.'; break }
    if ($RunForSeconds -gt 0 -and ((Get-Date) - $began).TotalSeconds -ge $RunForSeconds) { break }

    $now = Get-Date
    $changed = $false
    $moved = Get-GidcSwitched
    $jobs = @(Get-GidcJobs | Where-Object { $_.group -eq 'live' })

    foreach ($job in $jobs) {
      try {
        $name = [string]$job.name
        $st = $state[$name]
        if (-not $st) { $st = [pscustomobject]@{ name = $name; lastStart = ''; lastEnd = ''; result = 'not moved here yet'; pid = 0; nextRun = '' }; $state[$name] = $st; $changed = $true }
        $timeout = if ($job.timeoutMinutes) { [double]$job.timeoutMinutes } else { 60 }

        # Is it running?
        $running = $false
        if ($procs.ContainsKey($name)) {
          $p = $procs[$name]
          if ($p.HasExited) {
            $st.lastEnd = Stamp (Get-Date); $st.result = if ($p.ExitCode -eq 0) { 'ok' } else { 'exit code ' + $p.ExitCode }
            $st.pid = 0; $procs.Remove($name); $changed = $true
          } else { $running = $true }
        } elseif ($st.pid -gt 0) {
          # started by an earlier copy of this loop
          $q = Get-Process -Id $st.pid -ErrorAction SilentlyContinue
          $ls = ToTime $st.lastStart
          if ($q -and $ls -and [math]::Abs(($q.StartTime - $ls).TotalSeconds) -lt 30) { $running = $true }
          else { $st.pid = 0; if ($st.result -eq 'running') { $st.result = 'finished (result not seen)' }; $changed = $true }
        }
        if ($running -and -not $job.schedule.always) {
          $ls = ToTime $st.lastStart
          if ($ls -and ((Get-Date) - $ls).TotalMinutes -gt $timeout) {
            Stop-GidcTree $st.pid
            Add-Content -LiteralPath (Get-GidcLogPath $job) -Value ("===== stopped after {0} minutes (too long)" -f $timeout)
            $st.result = "stopped, ran over $timeout minutes"; $st.lastEnd = Stamp (Get-Date); $st.pid = 0
            if ($procs.ContainsKey($name)) { $procs.Remove($name) }
            $changed = $true
          }
          continue
        }
        if ($running) { continue }

        if ($moved -notcontains $name) {
          if ($st.result -ne 'not moved here yet') { $st.result = 'not moved here yet'; $changed = $true }
          continue
        }

        $next = ToTime $st.nextRun
        if (-not $next) { $next = if ($job.schedule.always -or -not $st.lastStart) { $now } else { Get-NextRun $job $now }; $st.nextRun = Stamp $next; $changed = $true }
        if ($job.schedule.always) {
          $ls = ToTime $st.lastStart
          if ($ls -and ($now - $ls).TotalSeconds -lt 60) { continue }   # no fast crash loop
        } elseif ($now -lt $next) { continue }

        $problem = Get-GidcJobProblem $job
        if ($problem) {
          $st.result = $problem; $st.nextRun = Stamp ($now.AddMinutes(5)); $changed = $true
          continue
        }
        # Log still held open by a copy of this job left from an earlier run
        # (20 Dec: two change syncs hung after "Nothing changed" and held their
        # logs for hours, so every start failed). Stop copies older than the
        # job's time limit. If one will not stop, the job logs to <job>-b.log.
        $mainLog = Join-Path $GidcLogs ((($job.name) -replace '[^A-Za-z0-9\-]+', '-').Trim('-') + '.log')
        if (-not (Test-GidcFileFree $mainLog)) {
          $gone = @(); try { $gone = @(Stop-GidcLeftovers $job $timeout) } catch { }
          if ($gone.Count) { Write-Host ("{0}: stopped copies left running (started, pid): {1}" -f $name, ($gone -join ', ')); Start-Sleep -Seconds 2 }
        }
        try {
          $p = Start-GidcJob $job
          $procs[$name] = $p
          $st.pid = $p.Id; $st.lastStart = Stamp $now; $st.result = 'running'
          $st.nextRun = Stamp (Get-NextRun $job $now)
        } catch {
          $st.result = 'could not start: ' + $_.Exception.Message; $st.nextRun = Stamp ($now.AddMinutes(5))
        }
        $changed = $true
      } catch {
        # One job's trouble never stops the others (or GIDC live itself).
        Write-Host ("{0}: {1}" -f $job.name, $_.Exception.Message)
        try { $state[[string]$job.name].result = 'GIDC live error: ' + $_.Exception.Message; $state[[string]$job.name].nextRun = Stamp ((Get-Date).AddMinutes(5)) } catch { }
        $changed = $true
      }
    }

    if ($changed -or ((Get-Date) - $lastWrite).TotalSeconds -ge 60) {
      try { Write-GidcState 'live' $state; $lastWrite = Get-Date } catch { }
    }
    Start-Sleep -Seconds $TickSeconds
  }
} finally {
  try { Write-GidcState 'live' $state } catch { }
  $mutex.ReleaseMutex()
}
