# =====================================================================
#  GIDC  :  GitHub runner watchdog (Andrew 19 Dec 2026: "this can't be a thing")
#  Test without touching anything: -WhatIf (and -RunnerDir <copy of C:\GIDC\runner> to judge a copied log).
#  SAFE TO RUN TWICE. Install: copy over C:\GIDC\jobs\gidc-runner-watchdog.ps1 (check the live path first).
#
#  Runs every 5 minutes as the GIDC live job "runner watchdog" (same login
#  as the runner, GDadmin). It restarts the runner (task "GIDC GitHub
#  runner", C:\GIDC\runner) when:
#    * no Runner.Listener is running, or more than one is;
#    * the runner's own log (C:\GIDC\runner\_diag\Runner_*.log) has shown
#      only connect errors ("A session for this runner already exists",
#      "Runner connect error", lost connection) for 15 minutes or more.
#    * (21 Dec 2026) the runner has been silent, no job and nothing written
#      in C:\GIDC\runner\_diag, for $IdleMinutes (60) minutes. On 20 Dec it
#      sat 46 minutes with one healthy looking listener, no errors, and did
#      not pick up queued jobs; a quiet restart costs a few seconds. A healthy
#      idle runner can also write nothing for half an hour, so 60, not less.
#    * a job (Runner.Worker) has run longer than 130 minutes (the Server
#      Action stops its own jobs at 120), so a hung job cannot block it.
#    * (24 Dec 2026) a job (Runner.Worker) is still alive but GitHub has
#      already ended it: the listener log shows a job finished ("completed
#      with result", "lost communication") or a NEW job starting, after that
#      worker started, at least $OrphanMinutes (5) minutes ago. On 24 Dec a
#      job died mid copy at 04:36 UTC, its worker stayed alive, the old check
#      only saw "a job is running" and every new job was lost at 10 minutes
#      for over an hour. The orphan worker and the processes it started are
#      stopped, then the runner restarts. A job GitHub still counts as
#      running never has such a line after its start, so it is left alone.
#  It never restarts while a normal job is running, at most once every 15
#  minutes, and writes what it did to its job log.
#  Read only otherwise: it changes nothing else.
# =====================================================================
param([int] $StuckMinutes = 15, [int] $IdleMinutes = 60, [int] $HungJobMinutes = 130, [int] $OrphanMinutes = 5, [string] $RunnerDir = 'C:\GIDC\runner', [switch] $WhatIf)
$ErrorActionPreference = 'Stop'
$runner = $RunnerDir   # a copy of the runner folder for a test with -WhatIf
$task = 'GIDC GitHub runner'
$stateFile = 'C:\GIDC\state\runner-watchdog.json'
function Say([string] $m) { Write-Host ('{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $m) }

$state = @{ lastRestart = $null }
if (Test-Path -LiteralPath $stateFile) { try { $j = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json; $state.lastRestart = $j.lastRestart } catch { } }
$lastRestart = $null
if ($state.lastRestart) { try { $lastRestart = [datetime]::Parse($state.lastRestart, [Globalization.CultureInfo]::InvariantCulture) } catch { } }

function Stop-Tree([int] $id) {
  foreach ($c in @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $id" -ErrorAction SilentlyContinue)) {
    Stop-Tree ([int]$c.ProcessId)
    Say ("  stopping {0} (pid {1}) left by the job" -f $c.Name, $c.ProcessId)
    if (-not $WhatIf) { Stop-Process -Id $c.ProcessId -Force -ErrorAction SilentlyContinue }
  }
}
# newest runner log lines, as (time UTC, text)
function Log-Lines {
  $log = Get-ChildItem -LiteralPath (Join-Path $runner '_diag') -Filter 'Runner_*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
  if (-not $log) { return @() }
  $out = New-Object System.Collections.ArrayList
  foreach ($l in @(Get-Content -LiteralPath $log.FullName -Tail 3000)) {
    if ($l -notmatch '^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)Z') { continue }
    [void]$out.Add([pscustomobject]@{ t = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture); l = $l })
  }
  return $out
}
function Restart-Runner([string] $why) {
  if ($lastRestart -and ((Get-Date) - $lastRestart).TotalMinutes -lt $StuckMinutes) { Say "Would restart ($why) but did so at $lastRestart; waiting."; return }
  Say "Restarting the runner: $why"
  if ($WhatIf) { Say '(WhatIf: nothing done)'; return }
  try { Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue } catch { }
  # the workers' own child processes first (a script a dead job left running, e.g. a file copy)
  foreach ($w in @(Get-Process -Name 'Runner.Worker' -ErrorAction SilentlyContinue)) { Stop-Tree $w.Id }
  Get-Process -Name 'Runner.Listener', 'Runner.Worker' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 5
  Start-ScheduledTask -TaskName $task
  New-Item -ItemType Directory -Force -Path (Split-Path $stateFile) | Out-Null
  @{ lastRestart = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture); why = $why } | ConvertTo-Json | Set-Content -LiteralPath $stateFile -Encoding UTF8
  Say 'Runner task started again.'
}

$listeners = @(Get-Process -Name 'Runner.Listener' -ErrorAction SilentlyContinue)
$workers = @(Get-Process -Name 'Runner.Worker' -ErrorAction SilentlyContinue)
if ($workers.Count -gt 0) {
  $oldest = ($workers | Sort-Object StartTime | Select-Object -First 1).StartTime
  if ($oldest -and ((Get-Date) - $oldest).TotalMinutes -gt $HungJobMinutes) { Restart-Runner ("a job has run since {0:HH:mm}, longer than {1} minutes" -f $oldest, $HungJobMinutes); exit 0 }
  # orphan: GitHub ended this worker's job (or gave the runner a new one) after it started
  $startUtc = $oldest.ToUniversalTime().AddMinutes(1); $nowU = (Get-Date).ToUniversalTime()
  $after = @(Log-Lines | Where-Object { $_.t -gt $startUtc -and $_.l -match 'completed with result|lost communication|Running job:' })
  if ($after.Count -gt 0 -and ($nowU - $after[0].t).TotalMinutes -ge $OrphanMinutes) {
    $what = $after[0].l -replace '^\[[^\]]*\]\s*', ''; if ($what.Length -gt 80) { $what = $what.Substring(0, 80) }
    Restart-Runner ("the job started {0:HH:mm} is over on GitHub (log {1:HH:mm} UTC: {2}) but its worker is still alive" -f $oldest, $after[0].t, $what)
    exit 0
  }
  Say "A job is running (Runner.Worker), nothing to do."; exit 0
}
if ($listeners.Count -eq 0) { Restart-Runner 'no Runner.Listener running'; exit 0 }
if ($listeners.Count -gt 1) { Restart-Runner "$($listeners.Count) copies of Runner.Listener running"; exit 0 }

# One listener: read the end of its newest log.
$log = Get-ChildItem -LiteralPath (Join-Path $runner '_diag') -Filter 'Runner_*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
if (-not $log) { Say 'No runner log found; nothing to judge.'; exit 0 }
$lines = @(Get-Content -LiteralPath $log.FullName -Tail 3000)
$good = 'Listening for Jobs|Running job:|completed with result|Connected to GitHub|Session created'
$bad = 'Runner connect error|TaskAgentSessionConflictException|session for this runner already exists|lost communication|Failed to create session|Runner listener exit'
$lastGood = $null; $firstBadAfter = $null; $lastBad = $null
foreach ($l in $lines) {
  if ($l -notmatch '^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)Z') { continue }
  $t = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
  if ($l -match $good) { $lastGood = $t; $firstBadAfter = $null }
  elseif ($l -match $bad) { $lastBad = $t; if (-not $firstBadAfter) { $firstBadAfter = $t } }
}
$nowUtc = (Get-Date).ToUniversalTime()
# Silent runner: nothing written in _diag (listener or job logs) for $IdleMinutes
$lastWrite = (Get-ChildItem -LiteralPath (Join-Path $runner '_diag') -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1).LastWriteTime
$since = if ($lastRestart -and $lastWrite -and $lastRestart -gt $lastWrite) { $lastRestart } else { $lastWrite }
if ($since -and ((Get-Date) - $since).TotalMinutes -ge $IdleMinutes) {
  Restart-Runner ("silent since {0:HH:mm} (no job, nothing in its logs for {1} minutes)" -f $since, $IdleMinutes); exit 0
}
if ($firstBadAfter -and $lastBad -and ($nowUtc - $lastBad).TotalMinutes -lt 5 -and ($nowUtc - $firstBadAfter).TotalMinutes -ge $StuckMinutes) {
  Restart-Runner ("only connect errors since {0:HH:mm} UTC ({1})" -f $firstBadAfter, $log.Name)
} else {
  # GitHub connections the listener holds, logged to learn what a silent runner looks like
  $conns = 'unknown'
  try { $lp = @(Get-Process Runner.Listener -ErrorAction Stop)[0]; $conns = @(Get-NetTCPConnection -OwningProcess $lp.Id -State Established -ErrorAction Stop | Where-Object { $_.RemotePort -eq 443 }).Count } catch { }
  Say ("Runner fine (last good {0}, last error {1}, {2} GitHub connections)." -f $(if ($lastGood) { $lastGood.ToString('HH:mm') + ' UTC' } else { 'not in log tail' }), $(if ($lastBad) { $lastBad.ToString('HH:mm') + ' UTC' } else { 'none' }), $conns)
}
exit 0
