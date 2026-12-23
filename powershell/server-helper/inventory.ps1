# =====================================================================
#  GIDC  :  READ ONLY picture of the server: every scheduled task (except
#  Windows' own), what each runs, when, as whom, its last result, and
#  whether the script it runs still exists; the GIDC folders; the GIDC
#  machine settings (names only, never values); GIDC live / nightly status.
#  Changes nothing.
# =====================================================================
$ErrorActionPreference = 'Continue'
function Show-Head($t) { Write-Host ''; Write-Host ('=' * 70); Write-Host $t; Write-Host ('=' * 70) }

Show-Head ("SERVER {0}   {1}   PowerShell {2}" -f $env:COMPUTERNAME, (Get-CimInstance Win32_OperatingSystem).Caption, $PSVersionTable.PSVersion)
Write-Host ("Time on server: {0}   time zone {1}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), [TimeZoneInfo]::Local.Id)
Write-Host ("Running as: {0}" -f [Security.Principal.WindowsIdentity]::GetCurrent().Name)

Show-Head 'SCHEDULED TASKS (not Microsoft)'
$tasks = Get-ScheduledTask | Where-Object { $_.TaskPath -notlike '\Microsoft\*' } | Sort-Object TaskPath, TaskName
foreach ($t in $tasks) {
  $i = $t | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue
  Write-Host ''
  Write-Host ("TASK  {0}{1}" -f $t.TaskPath, $t.TaskName)
  Write-Host ("  state {0}   runs as {1} ({2})   level {3}" -f $t.State, $t.Principal.UserId, $t.Principal.LogonType, $t.Principal.RunLevel)
  if ($i) { Write-Host ("  last run {0}   result {1}   next run {2}" -f $i.LastRunTime, $i.LastTaskResult, $i.NextRunTime) }
  foreach ($a in @($t.Actions)) {
    Write-Host ("  runs  {0} {1}" -f $a.Execute, $a.Arguments)
    if ($a.WorkingDirectory) { Write-Host ("  in    {0}" -f $a.WorkingDirectory) }
    $paths = @()
    if ($a.Arguments) { $paths += [regex]::Matches($a.Arguments, '[A-Za-z]:\\[^"]+?\.(ps1|bat|cmd|exe|vbs|py)') | ForEach-Object { $_.Value } }
    if ($a.Execute -match '\\') { $paths += $a.Execute.Trim('"') }
    foreach ($p in $paths | Sort-Object -Unique) {
      $ok = Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($p))
      Write-Host ("  file  {0}  {1}" -f $p, $(if ($ok) { 'exists' } else { '!! MISSING' }))
    }
  }
  foreach ($tr in @($t.Triggers)) {
    $kind = $tr.CimClass.CimClassName -replace '^MSFT_Task', '' -replace 'Trigger$', ''
    $rep = if ($tr.Repetition -and $tr.Repetition.Interval) { ' repeat ' + $tr.Repetition.Interval + $(if ($tr.Repetition.Duration) { ' for ' + $tr.Repetition.Duration } else { '' }) } else { '' }
    $days = if ($tr.DaysOfWeek) { ' days ' + $tr.DaysOfWeek } elseif ($tr.DaysInterval) { ' every ' + $tr.DaysInterval + ' day(s)' } else { '' }
    Write-Host ("  when  {0} start {1}{2}{3}{4}" -f $kind, $tr.StartBoundary, $days, $rep, $(if (-not $tr.Enabled) { ' (trigger off)' } else { '' }))
  }
  if ($t.Settings.ExecutionTimeLimit) { Write-Host ("  limit {0}   multiple {1}" -f $t.Settings.ExecutionTimeLimit, $t.Settings.MultipleInstances) }
}

Show-Head 'FOLDERS'
foreach ($root in @('C:\GIDC', 'D:\ServerFolders\Software\PowerShell Utilities')) {
  Write-Host ''
  Write-Host $root
  if (-not (Test-Path -LiteralPath $root)) { Write-Host '  !! does not exist'; continue }
  Get-ChildItem -LiteralPath $root -Force | Sort-Object { -not $_.PSIsContainer }, Name | ForEach-Object {
    if ($_.PSIsContainer) {
      $c = @(Get-ChildItem -LiteralPath $_.FullName -File -Recurse -ErrorAction SilentlyContinue).Count
      Write-Host ("  [{0}]  {1} files" -f $_.Name, $c)
    } else { Write-Host ("  {0,-48} {1,10:N0}  {2}" -f $_.Name, $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm')) }
  }
}

Show-Head 'GIDC MACHINE SETTINGS (names only)'
[Environment]::GetEnvironmentVariables('Machine').Keys | Where-Object { $_ -like 'GIDC*' -or $_ -like '*KPI*' } | Sort-Object | ForEach-Object { Write-Host "  $_ is set" }

Show-Head 'GIDC LIVE / NIGHTLY'
foreach ($f in @('C:\GIDC\status\STATUS.txt', 'C:\GIDC\jobs\switched.json')) {
  if (Test-Path -LiteralPath $f) { Write-Host "-- $f"; Get-Content -LiteralPath $f | ForEach-Object { Write-Host "  $_" } } else { Write-Host "-- $f not there yet" }
}
Show-Head 'RECENT LOG FILES (C:\GIDC\logs)'
if (Test-Path 'C:\GIDC\logs') {
  Get-ChildItem 'C:\GIDC\logs' -File -Recurse | Sort-Object LastWriteTime -Descending | Select-Object -First 30 | ForEach-Object {
    Write-Host ("  {0,-60} {1}" -f $_.FullName.Substring(13), $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
  }
}
exit 0
