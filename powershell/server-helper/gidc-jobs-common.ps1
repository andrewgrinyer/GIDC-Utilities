# =====================================================================
#  GIDC  :  shared pieces for "GIDC live" and "GIDC nightly"
#
#  jobs.json      every job the two tasks know about (comes from GitHub,
#                 replaced on every install)
#  switched.json  the names of the jobs that have been MOVED from their old
#                 scheduled task to these two tasks. Only gidc-job-switch.ps1
#                 writes it. A job not listed here never runs from here, so
#                 an install can never start a job twice.
# =====================================================================

$Global:GidcJobs   = if ($env:GIDC_JOBS_ROOT) { $env:GIDC_JOBS_ROOT } else { 'C:\GIDC\jobs' }
$Global:GidcLogs   = if ($env:GIDC_LOG_ROOT)  { $env:GIDC_LOG_ROOT }  else { 'C:\GIDC\logs\jobs' }
$Global:GidcStatus = if ($env:GIDC_STATUS_ROOT) { $env:GIDC_STATUS_ROOT } else { 'C:\GIDC\status' }
foreach ($d in @($GidcLogs, $GidcStatus)) { if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null } }

function Get-GidcJobs {
  $p = Join-Path $GidcJobs 'jobs.json'
  if (-not (Test-Path -LiteralPath $p)) { return @() }
  $j = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
  if ($j.jobs) { return @($j.jobs) } else { return @() }
}

function Get-GidcSwitched {
  $p = Join-Path $GidcJobs 'switched.json'
  if (-not (Test-Path -LiteralPath $p)) { return @() }
  $j = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
  if ($j.moved) { return @($j.moved) } else { return @() }
}

function Set-GidcSwitched([string[]] $names) {
  $p = Join-Path $GidcJobs 'switched.json'
  $o = [pscustomobject]@{ moved = @($names | Sort-Object -Unique); changed = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }
  ConvertTo-Json -InputObject $o -Depth 4 | Set-Content -LiteralPath $p -Encoding UTF8
}

# A job's log. If an old copy of the job still holds it open (20 Dec: two
# change syncs hung in a way even taskkill could not end, and every new start
# failed on the locked log for hours), the job writes to <job>-b.log instead.
function Get-GidcLogPath($job) {
  $base = Join-Path $GidcLogs ((($job.name) -replace '[^A-Za-z0-9\-]+', '-').Trim('-'))
  foreach ($p in @(($base + '.log'), ($base + '-b.log'))) { if (Test-GidcFileFree $p) { return $p } }
  # Both held (20 Dec 11:05 PM): a log just for this run, tidied after 7 days,
  # so stuck copies can never stop the next run from starting.
  try { Get-ChildItem -Path ($base + '-run-*.log') -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-7) } | Remove-Item -Force -ErrorAction SilentlyContinue } catch { }
  return $base + '-run-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.log'
}

function Test-GidcFileFree([string] $path) {
  if (-not (Test-Path -LiteralPath $path)) { return $true }
  try { $f = [System.IO.File]::Open($path, 'Append', 'Write', 'Read'); $f.Close(); return $true } catch { return $false }
}

# The file a job needs (its script). A missing script is reported, not run:
# on 25 Nov the scripts folder was emptied and three syncs stopped silently.
function Get-GidcJobProblem($job) {
  if ($job.checkFile -and -not (Test-Path -LiteralPath $job.checkFile)) { return "script missing: $($job.checkFile)" }
  if ($job.workdir -and -not (Test-Path -LiteralPath $job.workdir)) { return "folder missing: $($job.workdir)" }
  return $null
}

# Starts one job in its own hidden process; its output goes to its own log.
function Start-GidcJob($job) {
  $log = Get-GidcLogPath $job
  if ((Test-Path -LiteralPath $log) -and ((Get-Item -LiteralPath $log).Length -gt 5MB)) {
    Move-Item -LiteralPath $log -Destination ($log + '.old') -Force
  }
  Add-Content -LiteralPath $log -Value ("===== {0}  started by {1}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $job.group)
  $exe = if ($job.execute) { $job.execute } else { 'powershell.exe' }
  $inner = '"{0}" {1} >> "{2}" 2>&1' -f $exe, $job.arguments, $log
  $wd = if ($job.workdir) { $job.workdir } else { $GidcJobs }
  if ($IsLinux) {   # only for testing these scripts off the server
    $psi = New-Object System.Diagnostics.ProcessStartInfo('/bin/sh'); $psi.WorkingDirectory = $wd; $psi.UseShellExecute = $false
    $psi.ArgumentList.Add('-c'); $psi.ArgumentList.Add(('{0} {1} >> "{2}" 2>&1' -f $exe, $job.arguments, $log))
    return [System.Diagnostics.Process]::Start($psi)
  }
  Start-Process -FilePath 'cmd.exe' -ArgumentList ('/s /c "' + $inner + '"') -WorkingDirectory $wd -WindowStyle Hidden -PassThru
}

function Stop-GidcTree([int] $procId) {
  if ($IsLinux) { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue; return }
  # Windows PowerShell 5.1 turns taskkill's error text into a stopping error
  # under ErrorActionPreference Stop (20 Dec: a process taskkill could not end
  # made GIDC live exit), so run it with Continue and ignore what it says.
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { & taskkill.exe /T /F /PID $procId 2>&1 | Out-Null } catch { } finally { $ErrorActionPreference = $old }
}

# Stops processes running this job's script that are older than its time
# limit. Matches the script path plus the job's own switches after it, so
# "measurement sync changes" (-Changes) never stops the hourly full sync.
# Returns "HH:mm pid" for each one stopped.
function Stop-GidcLeftovers($job, [double] $olderThanMinutes) {
  if ($IsLinux) { return }
  $m = [regex]::Match([string]$job.arguments, '-File\s+"?([^"]+?\.ps1)"?(.*)$')
  if (-not $m.Success) { return }
  $script = $m.Groups[1].Value; $rest = $m.Groups[2].Value.Trim()
  $cut = (Get-Date).AddMinutes(-$olderThanMinutes)
  foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue)) {
    $cl = [string]$p.CommandLine
    $i = $cl.IndexOf($script, [StringComparison]::OrdinalIgnoreCase)
    if ($i -lt 0 -or $p.CreationDate -gt $cut) { continue }
    if ($rest -and $cl.Substring($i + $script.Length).IndexOf($rest, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
    Stop-GidcTree ([int]$p.ProcessId)
    if (-not (Get-Process -Id $p.ProcessId -ErrorAction SilentlyContinue)) { "{0:HH:mm} {1}" -f $p.CreationDate, $p.ProcessId }
  }
}

function Read-GidcState([string] $which) {
  $p = Join-Path $GidcStatus ("status-{0}.json" -f $which)
  $h = @{}
  if (Test-Path -LiteralPath $p) {
    try { (Get-Content -LiteralPath $p -Raw | ConvertFrom-Json).jobs | ForEach-Object { $h[$_.name] = $_ } } catch { }
  }
  return $h
}

function Write-GidcState([string] $which, $state) {
  $p = Join-Path $GidcStatus ("status-{0}.json" -f $which)
  $o = [pscustomobject]@{ written = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); jobs = @($state.Values | Sort-Object name) }
  $tmp = $p + '.tmp'
  ConvertTo-Json -InputObject $o -Depth 4 | Set-Content -LiteralPath $tmp -Encoding UTF8
  Move-Item -LiteralPath $tmp -Destination $p -Force
  Write-GidcStatusText
}

# One plain page anyone can open: C:\GIDC\status\STATUS.txt
function Write-GidcStatusText {
  $lines = @("GIDC server jobs, written {0}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), '')
  foreach ($w in @('live', 'nightly')) {
    $p = Join-Path $GidcStatus ("status-{0}.json" -f $w)
    $lines += ("GIDC {0}" -f $w)
    if (-not (Test-Path -LiteralPath $p)) { $lines += '  not run yet'; $lines += ''; continue }
    try { $s = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json } catch { $lines += '  status file busy'; continue }
    if (-not $s.jobs) { $lines += '  no jobs moved here yet' }
    foreach ($j in @($s.jobs)) {
      $flag = if ($j.result -in @('ok', 'running', 'not moved here yet')) { '  ' } else { '!!' }
      $lines += ("{0}{1,-28} last start {2,-19}  result {3}" -f $flag, $j.name, $j.lastStart, $j.result)
    }
    $lines += ''
  }
  try { Set-Content -LiteralPath (Join-Path $GidcStatus 'STATUS.txt') -Value $lines -Encoding UTF8 } catch { }
}
