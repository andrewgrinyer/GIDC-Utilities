# =====================================================================
#  Install the GIDC PRLD robot on SVR-GDDC (Andrew said yes 19 Dec 2026)
#  Run by the Server Action (as GDadmin). Safe to run again: it copies the
#  robot's files over the old ones and remakes the task.
#
#   1. copies the robot scripts and button pictures to C:\GIDC\prld-robot
#   2. puts the PAUSE file there FIRST, so the robot touches no order until
#      Andrew is watching (delete C:\GIDC\prld-robot\PAUSE to start it)
#   3. settings.json made only if missing (From = today)
#   4. lets the GIDCRobot account write its folder, its log folder and its
#      status file (and nothing else)
#   5. task "GIDC PRLD robot": starts the robot when GIDCRobot signs in, on
#      that desktop (it needs a screen for Factory Door Pro). No password
#      kept: an "interactive only" task.
#  -Unpause takes the PAUSE file away (only with Andrew watching).
# =====================================================================
param([switch] $Unpause, [string] $Only = '', [string] $From = '')
$ErrorActionPreference = 'Stop'
$dst = 'C:\GIDC\prld-robot'
$src = $PSScriptRoot

# SVR-GDDC is the domain controller, so the account is a domain one (GD\GIDCRobot)
$acct = $null
foreach ($c in "$env:USERDOMAIN\GIDCRobot", 'GD\GIDCRobot', "$env:COMPUTERNAME\GIDCRobot") {
  try { [void](New-Object Security.Principal.NTAccount($c)).Translate([Security.Principal.SecurityIdentifier]); $acct = $c; break } catch { }
}
if (-not $acct) { throw 'Could not find the robot account GIDCRobot' }
Write-Host "Robot account: $acct"

New-Item -ItemType Directory -Force -Path $dst, (Join-Path $dst 'buttons'), 'C:\GIDC\logs\prld-robot', 'C:\GIDC\status' | Out-Null
if ($Unpause) {
  # -Only "5296": the robot works on that job number only (comma separated list); -Only all clears it
  $set = Join-Path $dst 'settings.json'
  if ($Only -and (Test-Path -LiteralPath $set)) {
    $c = Get-Content -LiteralPath $set -Raw | ConvertFrom-Json
    $list = if ($Only -eq 'all') { @() } else { @($Only -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    $c | Add-Member -NotePropertyName Only -NotePropertyValue $list -Force
    if ($From) { $c.From = $From; Write-Host "From: $From" }
    $c | ConvertTo-Json | Set-Content -LiteralPath $set -Encoding UTF8
    Write-Host ("Only: " + $(if ($list.Count) { $list -join ', ' } else { 'every order' }))
  }
  Remove-Item -LiteralPath (Join-Path $dst 'PAUSE') -Force -ErrorAction SilentlyContinue
  Write-Host 'PAUSE removed: the robot works on its next look (about a minute).'
  exit 0
}
if (-not (Test-Path -LiteralPath (Join-Path $dst 'PAUSE'))) {
  Set-Content -LiteralPath (Join-Path $dst 'PAUSE') -Value "Paused at install $(Get-Date -Format 'yyyy-MM-dd HH:mm'). Delete this file to let the robot work."
}
foreach ($f in 'gidc-prld-robot.ps1', 'gidc-prld-common.ps1', 'gidc-fdp-driver.ps1') {
  Copy-Item -LiteralPath (Join-Path $src $f) -Destination (Join-Path $dst $f) -Force
  Write-Host "copied $f"
}
foreach ($b in Get-ChildItem -LiteralPath (Join-Path $src 'buttons') -Filter *.png) {
  Copy-Item -LiteralPath $b.FullName -Destination (Join-Path $dst "buttons\$($b.Name)") -Force
  Write-Host "copied buttons\$($b.Name)"
}
$set = Join-Path $dst 'settings.json'
if (-not (Test-Path -LiteralPath $set)) {
  [ordered]@{
    From       = (Get-Date).ToString('yyyy-MM-dd')
    OrdersRoot = 'D:\ServerFolders\Customer Quotations and Designs\Customer Orders'
    Database   = '\\SVR-GDDC\GIDC Database\Grinyer_be.accdb'
    FdpExe     = 'C:\Program Files\Prodim\Prodim Factory Door Pro\Prodim Factory Door Pro.exe'
    Url        = 'https://baakegbtuygtldksmant.supabase.co'
    Anon       = 'sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj'
    Seconds    = 60
    MatchLimit = 14
    RowGap     = 16
  } | ConvertTo-Json | Set-Content -LiteralPath $set -Encoding UTF8
  Write-Host 'settings.json made'
} else { Write-Host 'settings.json kept' }
$st = 'C:\GIDC\status\prld-robot.txt'
if (-not (Test-Path -LiteralPath $st)) { Set-Content -LiteralPath $st -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  Installed, paused" }

& icacls $dst /grant "${acct}:(OI)(CI)M" /T /Q | Out-Null
& icacls 'C:\GIDC\logs\prld-robot' /grant "${acct}:(OI)(CI)M" /T /Q | Out-Null
& icacls $st /grant "${acct}:M" /Q | Out-Null
Write-Host "write rights given to $acct on $dst, C:\GIDC\logs\prld-robot, $st"

$name = 'GIDC PRLD robot'
$act = New-ScheduledTaskAction -Execute 'powershell.exe' -WorkingDirectory $dst `
  -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File `"$dst\gidc-prld-robot.ps1`""
$trg = New-ScheduledTaskTrigger -AtLogOn -User $acct
$pri = New-ScheduledTaskPrincipal -UserId $acct -LogonType Interactive -RunLevel Limited
$cfg = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew `
  -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $name -Action $act -Trigger $trg -Principal $pri -Settings $cfg -Force | Out-Null
$t = Get-ScheduledTask -TaskName $name
Write-Host ("task '{0}': {1}, runs as {2} ({3})" -f $name, $t.State, $t.Principal.UserId, $t.Principal.LogonType)
Write-Host 'Installed, PAUSED. The robot starts at the next GIDCRobot sign in (or Start-ScheduledTask while signed in).'
