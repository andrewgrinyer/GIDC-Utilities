# =====================================================================
#  Keep the PRLD robot's desktop live (Andrew said yes 19 Dec 2026)
#  Factory Door Pro needs a live screen. When Andrew's Remote Desktop to
#  the robot closes or his laptop sleeps, the robot's session goes
#  "Disconnected" and nothing can be clicked or typed. This moves that
#  session to the server's own console screen (what 2-LEAVE-ROBOT-SIGNED-IN
#  tried by hand; it needs SYSTEM rights). Run by the task
#  "GIDC PRLD robot to console" as SYSTEM every 2 minutes. It does nothing
#  while somebody is connected to the robot by Remote Desktop, or when the
#  robot is on the console already.
#  -Install makes that task (run once by the Server Action, as admin).
# =====================================================================
param([switch] $Install)
$ErrorActionPreference = 'Stop'
if ($Install) {
  $dst = 'C:\GIDC\prld-robot\gidc-robot-to-console.ps1'
  Copy-Item -LiteralPath $PSCommandPath -Destination $dst -Force
  $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dst`""
  $trg = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 2)
  $pri = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
  $set = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
  Register-ScheduledTask -TaskName 'GIDC PRLD robot to console' -Action $act -Trigger $trg -Principal $pri -Settings $set -Force | Out-Null
  Start-ScheduledTask -TaskName 'GIDC PRLD robot to console'
  Start-Sleep -Seconds 6
  Write-Host ('task: ' + (Get-ScheduledTask -TaskName 'GIDC PRLD robot to console').State)
  quser 2>&1 | ForEach-Object { Write-Host "Q $_" }
  exit 0
}
$log = 'C:\GIDC\logs\prld-robot\to-console.log'
$line = @(quser 2>&1 | Where-Object { "$_" -match '^\s*>?gidcrobot\s' }) | Select-Object -First 1
if (-not $line) { exit 0 }                                   # robot not signed in
$parts = ("$line".Trim() -replace '^>', '') -split '\s+'
# USERNAME SESSIONNAME ID STATE ...; SESSIONNAME is missing when disconnected
if ($parts[1] -match '^\d+$') { $id = $parts[1]; $state = $parts[2]; $where = '' } else { $id = $parts[2]; $state = $parts[3]; $where = $parts[1] }
if ($where -eq 'console') { exit 0 }                        # already on the server's screen
if ($state -eq 'Active') { exit 0 }                         # somebody is watching by Remote Desktop
& tscon.exe $id /dest:console 2>&1 | Out-Null
Add-Content -LiteralPath $log -Value ('{0}  session {1} was {2}, moved to the console (exit {3})' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $id, $state, $LASTEXITCODE)
