# =====================================================================
#  GIDC alerts  :  email Andrew when a server job breaks, and when it is fixed
#
#  Andrew, 15 December 2026: "you'll also notify me somehow if the updates
#  break?"  Runs as a GIDC live job every 10 minutes, and once more inside
#  GIDC nightly (which also checks that GIDC live itself is still going).
#
#  It looks at
#    * every job of GIDC live and GIDC nightly that has been moved there
#    * every scheduled task whose name starts with "GIDC " and is switched on
#      (KPI import, dealer sync, supplies sync, production board, ...)
#  A problem is
#    * failed twice in a row (two runs in a row that did not end ok), or
#    * stopped running (nothing started for twice its usual gap, plus 15 min)
#  One email when a problem starts, one when it is fixed. Never an email
#  for every run. Nothing to report = no email.
#
#  Sends through Resend with the key saved by the nightly backup setup
#  (C:\GIDC\backup\keys.dat, encrypted by Windows). Without that key it only
#  writes C:\GIDC\logs\jobs\alerts.log.
#
#  Test email:   powershell -File gidc-alerts.ps1 -Test
# =====================================================================
param([switch] $Test, [switch] $FromNightly)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
. (Join-Path $PSScriptRoot 'gidc-jobs-common.ps1')

$StateFile = Join-Path $GidcStatus 'alerts.json'
$DefaultTo = 'andrew@grinyer.ca'
$ok = @('ok', 'running', 'not moved here yet', '')

function Say([string] $m) { Write-Host ("{0}  {1}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $m) }
function ToTime($s) { if ($s) { try { return [datetime]::Parse([string]$s, [Globalization.CultureInfo]::InvariantCulture) } catch { } }; return $null }
function Fmt($t) { if ($t) { return ([datetime]$t).ToString('ddd d MMM h:mm tt') } else { return 'never' } }

# ---------------------------------------------------------------------
#  Saved state: per item, the last run seen, failures in a row, and
#  whether an email about it has gone out
# ---------------------------------------------------------------------
$state = @{}
if (Test-Path -LiteralPath $StateFile) {
  try { (Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json).items | ForEach-Object { $state[$_.name] = $_ } } catch { }
}
function Item([string] $name) {
  if (-not $state[$name]) { $state[$name] = [pscustomobject]@{ name = $name; seen = ''; fails = 0; down = $false; why = '' } }
  return $state[$name]
}

$problems = New-Object System.Collections.ArrayList
$fixed    = New-Object System.Collections.ArrayList
$wentDown = New-Object System.Collections.ArrayList   # items, to undo if no email goes out
$cameUp   = New-Object System.Collections.ArrayList
$now = Get-Date

# Called once per item with what is true now.
#   runKey  changes each time a new run is seen (start time)
#   failed  that run did not end ok
#   stale   text when nothing has run for too long, else empty
function Check([string] $name, [string] $runKey, [bool] $failed, [string] $result, [string] $stale) {
  $it = Item $name
  if ($runKey -and $runKey -ne $it.seen) {
    $it.seen = $runKey
    if ($failed) { $it.fails = [int]$it.fails + 1 } else { $it.fails = 0 }
  }
  $why = ''
  if ([int]$it.fails -ge 2) { $why = "failed $($it.fails) times in a row, last result: $result" }
  elseif ($stale) { $why = $stale }
  if ($why -and -not $it.down) { $it.down = $true; $it.why = $why; [void]$problems.Add("$name : $why"); [void]$wentDown.Add($it) }
  elseif (-not $why -and $it.down) { $it.down = $false; [void]$fixed.Add("$name : working again (was: $($it.why))"); [void]$cameUp.Add(@($it, $it.why)); $it.why = '' }
}

# ---------------------------------------------------------------------
#  1 GIDC live and GIDC nightly jobs (only the ones moved there)
# ---------------------------------------------------------------------
$moved = Get-GidcSwitched
$jobs = @(Get-GidcJobs)
foreach ($which in @('live', 'nightly')) {
  $st = Read-GidcState $which
  foreach ($job in @($jobs | Where-Object { $_.group -eq $which -and $moved -contains $_.name })) {
    if (([string]$job.name).StartsWith('alerts')) { continue }
    $s = $st[[string]$job.name]
    $start = if ($s) { ToTime $s.lastStart } else { $null }
    $result = if ($s) { [string]$s.result } else { '' }
    $gapMin = if ($which -eq 'nightly') { 24 * 60 }
              elseif ($job.schedule.always) { 10 }
              elseif ($job.schedule.everySeconds) { [double]$job.schedule.everySeconds / 60 }
              elseif ($job.schedule.everyMinutes) { [double]$job.schedule.everyMinutes } else { 60 }
    $stale = ''
    if ($result -ne 'running' -and -not $job.schedule.always) {
      $limit = if ($start) { $start.AddMinutes(2 * $gapMin + 15) } else { $null }
      if ($start -and $now -gt $limit) { $stale = "has not run since $(Fmt $start)" }
    }
    $failed = -not ($ok -contains $result)
    $key = if ($s -and $result -ne 'running') { [string]$s.lastStart } else { '' }
    # up for half an hour = healthy again: an always running job never 'finishes'
    if ($job.schedule.always -and $result -eq 'running' -and $start -and $now -gt $start.AddMinutes(30)) { (Item ("GIDC $which, " + $job.name)).fails = 0 }
    Check ("GIDC $which, " + $job.name) $key $failed $result $stale
  }
}

# GIDC live itself: the nightly run checks that it is still writing its status.
if ($FromNightly) {
  $p = Join-Path $GidcStatus 'status-live.json'
  $w = $null
  if (Test-Path -LiteralPath $p) { try { $w = ToTime ((Get-Content -LiteralPath $p -Raw | ConvertFrom-Json).written) } catch { } }
  $stale = ''
  if ($moved.Count -gt 0 -and (-not $w -or $now -gt $w.AddHours(2))) { $stale = "GIDC live has written nothing since $(Fmt $w), so it looks stopped" }
  Check 'GIDC live (the task itself)' '' $false '' $stale
}

# ---------------------------------------------------------------------
#  2 Separate scheduled tasks called "GIDC ...", switched on
# ---------------------------------------------------------------------
$running = 267009; $neverRan = 267011; $queued = 267045
foreach ($t in @(Get-ScheduledTask -TaskName 'GIDC *' -ErrorAction SilentlyContinue)) {
  if ($t.State -eq 'Disabled') { continue }
  $name = [string]$t.TaskName
  try { $info = Get-ScheduledTaskInfo -InputObject $t } catch { continue }
  $last = $info.LastRunTime
  if ($last -and $last.Year -lt 2000) { $last = $null }
  $code = [int64]$info.LastTaskResult
  $isRunning = ($t.State -eq 'Running')
  # Usual gap: the repeat interval of its triggers, else one day
  $gapMin = 24 * 60
  foreach ($tr in @($t.Triggers)) {
    $iv = [string]$tr.Repetition.Interval
    if ($iv) { try { $m = [Xml.XmlConvert]::ToTimeSpan($iv).TotalMinutes; if ($m -gt 0 -and $m -lt $gapMin) { $gapMin = $m } } catch { } }
  }
  $stale = ''
  if (-not $isRunning -and $last -and $now -gt $last.AddMinutes(2 * $gapMin + 15)) { $stale = "has not run since $(Fmt $last)" }
  $failed = -not ($code -eq 0 -or $code -eq $running -or $code -eq $neverRan -or $code -eq $queued)
  $key = if ($last -and -not $isRunning) { $last.ToString('s') } else { '' }
  # A task that has been up for half an hour is healthy: the PRLD robot runs all
  # the time, so waiting for a run to finish kept it 'not working' for good.
  if ($isRunning -and $last -and $now -gt $last.AddMinutes(30)) { (Item ("Task " + $name)).fails = 0 }
  Check ("Task " + $name) $key $failed ("code $code") $stale
}

# ---------------------------------------------------------------------
#  3 Email if anything changed, then save. When no email could go out, the
#    news is kept for the next run, so nothing is lost.
# ---------------------------------------------------------------------
function Save-State {
  $o = [pscustomobject]@{ written = $now.ToString('yyyy-MM-dd HH:mm:ss'); items = @($state.Values | Sort-Object name) }
  ConvertTo-Json -InputObject $o -Depth 4 | Set-Content -LiteralPath ($StateFile + '.tmp') -Encoding UTF8
  Move-Item -LiteralPath ($StateFile + '.tmp') -Destination $StateFile -Force
}
function Not-Sent([string] $why) {
  foreach ($it in $wentDown) { $it.down = $false; $it.why = '' }
  foreach ($x in $cameUp) { $x[0].down = $true; $x[0].why = $x[1] }
  Save-State
  Say ($why + ' No email was sent; it will be tried again next run.')
}

$down = @($state.Values | Where-Object { $_.down } | ForEach-Object { "$($_.name) : $($_.why)" })
if ($Test) { [void]$problems.Add('This is a test email from the server SVR-GDDC. Nothing is wrong unless listed below.') }
if ($problems.Count -eq 0 -and $fixed.Count -eq 0) { Save-State; Say ("Nothing new. Problems open: {0}" -f $down.Count); exit 0 }

$subject = if ($problems.Count -gt 0) { "GIDC server: something stopped working" } else { "GIDC server: fixed" }
if ($Test -and $wentDown.Count -eq 0 -and $cameUp.Count -eq 0) { $subject = "GIDC server: test email" }
$lines = @()
if ($problems.Count -gt 0) { $lines += 'NEW PROBLEMS'; $lines += $problems; $lines += '' }
if ($fixed.Count -gt 0)    { $lines += 'WORKING AGAIN'; $lines += $fixed; $lines += '' }
$still = @($down | Where-Object { $problems -notcontains $_ })
if ($still.Count -gt 0)    { $lines += 'STILL NOT WORKING'; $lines += $still; $lines += '' }
$lines += 'Full status on the server: C:\GIDC\status\STATUS.txt. Job logs: C:\GIDC\logs\jobs.'
$lines += 'Ask Claude in the GIDC project to look; it can read the server from GitHub.'
$text = $lines -join "`r`n"
Say ("{0}`r`n{1}" -f $subject, $text)

# Key and address saved by the nightly backup setup
$common = 'C:\GIDC\backup\gidc-backup-common.ps1'
if (-not (Test-Path -LiteralPath $common)) { Not-Sent 'No Resend key on this server yet (C:\GIDC\backup\1-SET-UP-NIGHTLY-BACKUP.bat).'; exit 0 }
. $common
$ErrorActionPreference = 'Stop'
$keys = Load-Keys
$settings = Load-Settings
if (-not $keys['ResendKey']) { Not-Sent 'No Resend key saved yet (C:\GIDC\backup\1-SET-UP-NIGHTLY-BACKUP.bat).'; exit 0 }
$to = [string]$settings['AlertEmail']; if (-not $to) { $to = $DefaultTo }
$h = @{ Authorization = 'Bearer ' + $keys['ResendKey'] }
$dom = [string]$settings['AlertFromDomain']
if (-not $dom) {
  try {
    $d = Invoke-RestMethod -Uri 'https://api.resend.com/domains' -Headers $h -TimeoutSec 60
    $dom = [string](@($d.data | Where-Object { $_.status -eq 'verified' })[0].name)
  } catch { }
}
if (-not $dom) { Not-Sent 'Resend has no verified domain to send from.'; exit 1 }
$body = @{ from = "GIDC Server <alerts@$dom>"; to = @($to); subject = $subject; text = $text } | ConvertTo-Json -Depth 4
try {
  Invoke-RestMethod -Method POST -Uri 'https://api.resend.com/emails' -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 60 | Out-Null
} catch { Not-Sent ('Resend refused: ' + $_.Exception.Message); exit 1 }
Save-State
Say "Email sent to $to."
exit 0
