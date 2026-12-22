# =====================================================================
#  GIDC  ·  keep the live production board sync running   (Tools 3.18)
#
#  Made from gidc-schedule-paint-sync.ps1, which is known to work on
#  SVR-GDDC. Makes the task that keeps gidc-production-board-sync.ps1
#  running all the time (it reads Access every 20 seconds), or replaces
#  it, so it is safe to run again. The task starts when the server starts
#  and is checked every 10 minutes: if the program has stopped for any
#  reason it is started again; if it is running, nothing happens.
#
#  MUST BE RUN AS ADMINISTRATOR. Right click PowerShell, Run as
#  administrator, then:
#
#      powershell -ExecutionPolicy Bypass -File "C:\GIDC\gidc-schedule-production-board-sync.ps1"
#
#  It asks, in this window, for the account to run as (no pop up box,
#  which on the server opened out of sight), for the same reason the KPI
#  task does: the sync reads the database over a network share, and a task
#  with no stored password cannot reach a share. Use the account the KPI
#  import task already runs as. The password goes straight to Windows
#  and is not written down, logged, or kept by this script.
#
#  TO SEE WHAT IT WOULD DO
#      ... -WhatIf
#  TO STOP IT LATER
#      Unregister-ScheduledTask -TaskName "GIDC production board" -Confirm:$false
# =====================================================================

param(
  [string] $TaskName = "GIDC production board",
  [string] $Script   = "",
  [int]    $CheckEveryMinutes = 10,
  [switch] $AsSystem,
  [switch] $WhatIf
)

$ErrorActionPreference = "Stop"
function Fail($why) { Write-Host $why -ForegroundColor Red; exit 1 }
Write-Host "Setting up the GIDC production board task. Checking this machine first..." -ForegroundColor Cyan

if (-not (Get-Command Register-ScheduledTask -ErrorAction SilentlyContinue)) {
  Fail "This machine has no ScheduledTasks module, so the task cannot be set up from here. Use Task Scheduler by hand."
}
$admin = ([Security.Principal.WindowsPrincipal] `
          [Security.Principal.WindowsIdentity]::GetCurrent()
         ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Fail "Run this as administrator. Right click PowerShell and choose Run as administrator." }

if (-not $Script) {
  $here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
  $Script = Join-Path $here "gidc-production-board-sync.ps1"
}
if (-not (Test-Path -LiteralPath $Script)) { Fail ("Cannot find the sync script at " + $Script + ". Pass -Script with its path.") }

# The key is read from the machine, not the person, because a scheduled
# task does not see a variable set only for whoever was signed in.
if (-not [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "Machine")) {
  Write-Host "GIDC_KPI_KEY is not set for the whole machine, so the task would run and send nothing." -ForegroundColor Yellow
  Write-Host "Set it the same way as for the KPI import, then run this again." -ForegroundColor Yellow
  if (-not $WhatIf) { exit 1 }
}

$argLine = '-ExecutionPolicy Bypass -NoProfile -File "{0}"' -f $Script
Write-Host ("=" * 62)
Write-Host "GIDC, keeping the production board sync running" -ForegroundColor Cyan
Write-Host ("=" * 62)
Write-Host ("  task      {0}" -f $TaskName)
Write-Host ("  runs      powershell {0}" -f $argLine)
Write-Host ("  when      at start up, and checked every {0} minutes" -f $CheckEveryMinutes)
Write-Host ""

$cred = $null
if (-not $AsSystem -and -not $WhatIf) {
  # The account the KPI import task already runs as (GDadmin when this
  # was written), since that one is
  # known to reach the share. If there is no such task, whoever is
  # signed in. Press Enter to take it.
  $kpi = Get-ScheduledTask -TaskName "GIDC KPI import" -ErrorAction SilentlyContinue
  $guess = if ($kpi -and $kpi.Principal.UserId -and $kpi.Principal.UserId -ne "SYSTEM") { $kpi.Principal.UserId }
           else { "{0}\{1}" -f [Environment]::UserDomainName, [Environment]::UserName }
  if ($kpi) { Write-Host ("The KPI import task runs as {0}." -f $kpi.Principal.UserId) -ForegroundColor Yellow }
  Write-Host "Which account should the task run as? Press Enter for the one shown." -ForegroundColor Yellow
  $who = Read-Host ("Account [{0}]" -f $guess)
  if (-not $who) { $who = $guess }
  $pw = Read-Host "Password for $who (nothing shows as you type)" -AsSecureString
  $cred = New-Object System.Management.Automation.PSCredential($who, $pw)
}

$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argLine `
            -WorkingDirectory (Split-Path -Parent $Script)
$startAt = (Get-Date).AddMinutes(1)
# At start up, and every few minutes after. IgnoreNew means a check while
# it is already running does nothing; a check after it stopped starts it.
$trigger = @(
  (New-ScheduledTaskTrigger -AtStartup),
  (New-ScheduledTaskTrigger -Once -At $startAt -RepetitionInterval (New-TimeSpan -Minutes $CheckEveryMinutes))
)
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable `
  -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries `
  -ExecutionTimeLimit ([TimeSpan]::Zero) `
  -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)

if ($WhatIf) {
  Write-Host "Nothing was changed. Remove -WhatIf to set it up." -ForegroundColor Yellow
  Write-Host "It would start now and at every start up."
  exit 0
}

if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
  Write-Host ("There is already a task called {0}. Replacing it." -f $TaskName) -ForegroundColor Yellow
  Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}
$desc = "Keeps the live production board on the tools site up to date: reads Access every 20 seconds."
try {
  if ($AsSystem) {
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
      -Settings $settings -User "SYSTEM" -RunLevel Highest -Description $desc | Out-Null
  } else {
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
      -Settings $settings -User $cred.UserName -Password $cred.GetNetworkCredential().Password `
      -RunLevel Highest -Description $desc | Out-Null
  }
} catch { Fail ("Windows would not take the task: " + $_.Exception.Message) }
$cred = $null

Write-Host "Set up. Starting it now..." -ForegroundColor Green
Start-ScheduledTask -TaskName $TaskName
Start-Sleep -Seconds 40
$t = Get-ScheduledTask -TaskName $TaskName
$log = "C:\GIDC\logs\production-board-sync.log"
if ($t.State -eq "Running") {
  Write-Host "  it is running, which is what it should be doing, all the time." -ForegroundColor Green
  if (Test-Path -LiteralPath $log) { Write-Host "  last lines of the log:"; Get-Content -LiteralPath $log -Tail 3 | ForEach-Object { Write-Host ("    " + $_) } }
} else {
  $i = $t | Get-ScheduledTaskInfo
  Write-Host ("  it is not running (last result {0})." -f $i.LastTaskResult) -ForegroundColor Red
  Write-Host "  Double click 3-TRY-IT-IN-A-WINDOW.bat to see the reason."
}
exit 0
