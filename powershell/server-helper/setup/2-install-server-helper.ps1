# =====================================================================
#  GIDC server helper, one time setup on SVR-GDDC     (15 Dec 2026)
#
#  1. Copies the GIDC live / GIDC nightly scripts into C:\GIDC\jobs
#  2. Makes the tasks "GIDC live" (always running) and "GIDC nightly"
#     (3:30 AM). Both start EMPTY: no job is moved into them yet, so they
#     do nothing until Claude moves jobs over one at a time. Every existing
#     task is left exactly as it is.
#  3. Installs the GitHub runner as a Windows service, so Claude can install
#     and check things on this server from GitHub and read the results.
#
#  Safe to run twice. To take it all back off: 3-UNDO-SERVER-HELPER.bat
#  It asks for the password of the account the GIDC tasks run as. The
#  password goes straight to Windows and is not written down or logged.
# =====================================================================
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$repoUrl = 'https://github.com/andrewgrinyer/GIDC-Utilities'
$result = New-Object System.Collections.Generic.List[string]
function Say($t, $c = 'White') { Write-Host $t -ForegroundColor $c; $result.Add($t) }
function Fail($t) { Say $t 'Red'; Save-Result; Write-Host ''; Write-Host 'Take a photo of this window and send it to Claude.' -ForegroundColor Yellow; exit 1 }
function Save-Result {
  try {
    if (-not (Test-Path 'C:\GIDC\logs')) { New-Item -ItemType Directory 'C:\GIDC\logs' -Force | Out-Null }
    Set-Content -LiteralPath 'C:\GIDC\logs\server-helper-setup-result.txt' -Value $result -Encoding UTF8
  } catch { }
}

Write-Host ('=' * 66) -ForegroundColor Cyan
Write-Host ' GIDC server helper setup' -ForegroundColor Cyan
Write-Host ('=' * 66) -ForegroundColor Cyan
Say ("Server {0}, {1}, PowerShell {2}, {3}" -f $env:COMPUTERNAME, (Get-CimInstance Win32_OperatingSystem).Caption, $PSVersionTable.PSVersion, (Get-Date).ToString('yyyy-MM-dd HH:mm'))

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Fail 'This needs administrator rights. Double click 1-INSTALL-SERVER-HELPER.bat and choose Yes.' }
if (-not (Get-Command Register-ScheduledTask -ErrorAction SilentlyContinue)) { Fail 'This server has no ScheduledTasks module.' }
foreach ($f in @('gidc-jobs-common.ps1', 'gidc-live.ps1', 'gidc-nightly.ps1', 'gidc-job-switch.ps1', 'jobs.json', 'inventory.ps1', 'install-files.ps1')) {
  if (-not (Test-Path -LiteralPath (Join-Path $here $f))) { Fail "The file $f is missing beside this script. Unzip the whole zip into one folder first." }
}

# ---- the account (the one the GIDC tasks already use) --------------------
$known = $null
foreach ($n in @('GIDC KPI import', 'GIDC dealer sync', 'GIDC nightly backup', 'GIDC production board')) {
  $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
  if ($t -and $t.Principal.UserId -and $t.Principal.UserId -ne 'SYSTEM') { $known = $t.Principal.UserId; Say "The task '$n' runs as $known."; break }
}
$guess = if ($known) { $known } else { '{0}\{1}' -f [Environment]::UserDomainName, [Environment]::UserName }
if ($guess -notmatch '\\') { $guess = '{0}\{1}' -f [Environment]::UserDomainName, $guess }
Write-Host ''
Write-Host 'Which account should GIDC live, GIDC nightly and the GitHub runner run as?' -ForegroundColor Yellow
$who = Read-Host ("Press Enter for {0}" -f $guess)
if (-not $who) { $who = $guess }
if ($who -notmatch '\\') { $who = '{0}\{1}' -f [Environment]::UserDomainName, $who }

$plain = $null
for ($try = 1; $try -le 3 -and -not $plain; $try++) {
  $sec = Read-Host "Password for $who (nothing shows as you type)" -AsSecureString
  $p = (New-Object System.Management.Automation.PSCredential($who, $sec)).GetNetworkCredential().Password
  $ok = $null
  try {
    Add-Type -AssemblyName System.DirectoryServices.AccountManagement
    $dom, $usr = $who.Split('\', 2)
    $ctxType = if ($dom -ieq $env:COMPUTERNAME -or $dom -eq '.') { 'Machine' } else { 'Domain' }
    $ctx = New-Object System.DirectoryServices.AccountManagement.PrincipalContext($ctxType, $(if ($ctxType -eq 'Domain') { $dom } else { $env:COMPUTERNAME }))
    $ok = $ctx.ValidateCredentials($usr, $p)
  } catch { $ok = $null }
  if ($ok -eq $false) { Write-Host 'That password did not work. Try again.' -ForegroundColor Red } else { $plain = $p }
}
if (-not $plain) { Fail 'The password was not accepted three times. Nothing was changed.' }
Say "Account: $who"

# ---- 1. scripts into C:\GIDC\jobs ----------------------------------------
$jobs = 'C:\GIDC\jobs'
New-Item -ItemType Directory -Path $jobs -Force | Out-Null
foreach ($f in @('gidc-jobs-common.ps1', 'gidc-live.ps1', 'gidc-nightly.ps1', 'gidc-job-switch.ps1', 'inventory.ps1', 'install-files.ps1')) {
  Copy-Item -LiteralPath (Join-Path $here $f) -Destination (Join-Path $jobs $f) -Force
}
if (-not (Test-Path (Join-Path $jobs 'jobs.json'))) { Copy-Item -LiteralPath (Join-Path $here 'jobs.json') -Destination (Join-Path $jobs 'jobs.json') }
if (-not (Test-Path (Join-Path $jobs 'switched.json'))) { Set-Content -LiteralPath (Join-Path $jobs 'switched.json') -Value '{ "moved": [] }' -Encoding UTF8 }
Say '1. Scripts copied to C:\GIDC\jobs. No job is moved yet.' 'Green'

# ---- 2. the two tasks -----------------------------------------------------
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
$liveAction = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}\gidc-live.ps1"' -f $jobs) -WorkingDirectory $jobs
$liveTrig = @((New-ScheduledTaskTrigger -AtStartup), (New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5)))
$nightAction = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}\gidc-nightly.ps1"' -f $jobs) -WorkingDirectory $jobs
$nightTrig = New-ScheduledTaskTrigger -Daily -At '3:30 AM'
$nightSettings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 8)
try {
  foreach ($n in @('GIDC live', 'GIDC nightly')) {
    if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName $n -Confirm:$false }
  }
  Register-ScheduledTask -TaskName 'GIDC live' -Action $liveAction -Trigger $liveTrig -Settings $settings -User $who -Password $plain -RunLevel Highest `
    -Description 'Runs every frequent GIDC server job that has been moved here (C:\GIDC\jobs\jobs.json). Status C:\GIDC\status\STATUS.txt' | Out-Null
  Register-ScheduledTask -TaskName 'GIDC nightly' -Action $nightAction -Trigger $nightTrig -Settings $nightSettings -User $who -Password $plain -RunLevel Highest `
    -Description 'Runs every nightly GIDC server job that has been moved here, one after another (C:\GIDC\jobs\jobs.json).' | Out-Null
  Start-ScheduledTask -TaskName 'GIDC live'
} catch { Fail ('Windows would not make the tasks: ' + $_.Exception.Message) }
Say '2. Tasks GIDC live (always running) and GIDC nightly (3:30 AM) made. They are empty for now.' 'Green'

# ---- 3. the GitHub runner --------------------------------------------------
$runner = 'C:\GIDC\runner'
New-Item -ItemType Directory -Path $runner -Force | Out-Null
$svc = Get-Service -Name 'actions.runner.*' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($svc -and (Test-Path (Join-Path $runner '.runner'))) {
  if ($svc.Status -ne 'Running') { Start-Service $svc.Name }
  Say "3. The GitHub runner was already installed ($($svc.Name)), left as it is." 'Green'
} else {
  if (-not (Test-Path (Join-Path $runner 'config.cmd'))) {
    Write-Host 'Downloading the GitHub runner...'
    $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/actions/runner/releases/latest' -UseBasicParsing -Headers @{ 'User-Agent' = 'gidc-setup' }
    $asset = $rel.assets | Where-Object { $_.name -match '^actions-runner-win-x64-[\d\.]+\.zip$' } | Select-Object -First 1
    if (-not $asset) { Fail 'Could not find the GitHub runner download.' }
    $zip = Join-Path $env:TEMP $asset.name
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $runner)
    Say "   Runner $($rel.tag_name) downloaded to $runner"
  }
  Write-Host ''
  Write-Host 'Now GitHub needs to say this server is allowed to join. A page opens:' -ForegroundColor Yellow
  Write-Host "  $repoUrl/settings/actions/runners/new?arch=x64&os=win" -ForegroundColor Yellow
  Write-Host 'Sign in to GitHub if asked. Under Configure, the line starting ./config.cmd ends with' -ForegroundColor Yellow
  Write-Host '--token followed by a long code of capital letters and numbers. Copy that code' -ForegroundColor Yellow
  Write-Host '(or read it from your phone or computer) and paste or type it here.' -ForegroundColor Yellow
  try { Start-Process "$repoUrl/settings/actions/runners/new?arch=x64&os=win" } catch { }
  $token = (Read-Host 'Code').Trim()
  if ($token -match '--token\s+(\S+)') { $token = $Matches[1] }
  if ($token.Length -lt 20) { Fail 'That code looks too short. Run 1-INSTALL-SERVER-HELPER.bat again (steps 1 and 2 are kept).' }
  Push-Location $runner
  try {
    & .\config.cmd --unattended --url $repoUrl --token $token --name 'SVR-GDDC' --labels 'svr-gddc' --work '_work' `
      --runasservice --windowslogonaccount $who --windowslogonpassword $plain --replace
    $code = $LASTEXITCODE
  } finally { Pop-Location }
  if ($code -ne 0) { Fail "The GitHub runner setup stopped (code $code). The message above says why." }
  Start-Sleep -Seconds 5
  $svc = Get-Service -Name 'actions.runner.*' -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $svc -or $svc.Status -ne 'Running') { Fail 'The GitHub runner service is not running.' }
  Say "3. GitHub runner installed as the service $($svc.Name), running as $who." 'Green'
}
$plain = $null

Start-Sleep -Seconds 5
$live = Get-ScheduledTask -TaskName 'GIDC live'
Say ("GIDC live is {0}." -f $live.State)
Say 'All done. Nothing that was already on this server was changed.' 'Green'
Save-Result
Write-Host ''
Write-Host 'Take a photo of this window, or just tell Claude "done".' -ForegroundColor Yellow
