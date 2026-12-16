# =====================================================================
#  GIDC nightly backup, setup. Started by 1-SET-UP-NIGHTLY-BACKUP.bat.
#
#  Safe to run again at any time: it keeps what is already saved unless
#  you choose to replace it, and replaces the task rather than adding a
#  second one.
#
#    1 copies the backup scripts into C:\GIDC\backup
#    2 gets the PostgreSQL tools (pg_dump) if this server has none
#    3 asks for the keys, tests each one, and saves them encrypted
#    4 locks C:\GIDC\backups so only administrators, Windows itself and
#      the task's account can open it
#    5 makes the task "GIDC nightly backup", every night at 2:15 AM
#    6 offers to run the first backup straight away
#
#  MUST BE RUN AS ADMINISTRATOR.
# =====================================================================

param([string]$TaskName = "GIDC nightly backup", [string]$At = "02:15", [switch]$KeysOnly)

$here = $PSScriptRoot
. (Join-Path $here "gidc-backup-common.ps1")

function Fail($why) { Write-Host ""; Write-Host $why -ForegroundColor Red; exit 1 }
function Say($t, $c = "Gray") { Write-Host $t -ForegroundColor $c }
function Head($t) { Write-Host ""; Write-Host ("=" * 62) -ForegroundColor Cyan; Write-Host $t -ForegroundColor Cyan; Write-Host ("=" * 62) -ForegroundColor Cyan }
function Plain($ss) {
  $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss)
  try { return ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($b)).Trim() } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}
function Ask-Secret([string]$prompt) { return Plain (Read-Host $prompt -AsSecureString) }
function YesNo([string]$q, [bool]$default = $true) {
  $hint = "[Y/n]"; if (-not $default) { $hint = "[y/N]" }
  $a = Read-Host "$q $hint"
  if (-not $a) { return $default }
  return ($a.Trim().ToLower().StartsWith("y"))
}

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Fail "Run this as administrator: right click 1-SET-UP-NIGHTLY-BACKUP.bat and choose Run as administrator." }

Head "GIDC nightly backup setup"
Say "Paste a key with a right click in this window. Nothing shows while you paste or type a key; that is normal."

# ---------------------------------------------------------------------
#  1 Copy the scripts into C:\GIDC\backup
# ---------------------------------------------------------------------
Ensure-Dir $script:AppDir | Out-Null
Ensure-Dir $script:BackupRoot | Out-Null
Ensure-Dir $script:LogDir | Out-Null
$known = Ensure-Dir (Join-Path $script:AppDir "cloudflare-latest-known")
if ((Resolve-Path $here).Path.TrimEnd("\") -ne $script:AppDir) {
  foreach ($f in Get-ChildItem -LiteralPath $here -File) {
    if ($f.Extension -eq ".zip" -and $f.Name -like "site-*") { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $known $f.Name) -Force }
    elseif ($f.Extension -ne ".zip") { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $script:AppDir $f.Name) -Force }
  }
  Say "1. Backup scripts copied into $($script:AppDir)." Green
} else {
  foreach ($f in Get-ChildItem -LiteralPath $here -File -Filter "site-*.zip") { Move-Item -LiteralPath $f.FullName -Destination (Join-Path $known $f.Name) -Force }
  Say "1. Backup scripts are already in $($script:AppDir)." Green
}

Get-ChildItem -LiteralPath $script:AppDir -File | Unblock-File -ErrorAction SilentlyContinue

$settings = Load-Settings
$keys = Load-Keys

# ---------------------------------------------------------------------
#  2 PostgreSQL tools
# ---------------------------------------------------------------------
function Pg-Major([string]$bin) {
  $exe = Join-Path $bin "pg_dump.exe"
  if (-not (Test-Path -LiteralPath $exe)) { return -1 }
  try { $r = Run-Exe -Exe $exe -Arguments @("--version") } catch { return -2 }
  if ($r.Code -ne 0) { return -2 }
  $m = [regex]::Match($r.Out, '(\d+)\.\d+')
  if ($m.Success) { return [int]$m.Groups[1].Value }
  return -2
}

function Install-VcRuntime {
  Say "   Windows is missing the Microsoft C++ runtime the tools need. Installing it now..." Yellow
  $exe = Join-Path $env:TEMP "vc_redist.x64.exe"
  $d = Invoke-Http -Url "https://aka.ms/vs/17/release/vc_redist.x64.exe" -OutFile $exe -TimeoutSec 900
  if (-not (Http-Ok $d)) { Fail "Could not download the Microsoft C++ runtime. Install Microsoft Visual C++ Redistributable x64 by hand, then run this again." }
  $p = Start-Process -FilePath $exe -ArgumentList "/install /quiet /norestart" -Wait -PassThru
  Say ("   Microsoft C++ runtime installer finished (code {0})." -f $p.ExitCode)
}

if (-not $KeysOnly) {
  Head "2. PostgreSQL tools (pg_dump)"
  $bin = [string]$settings["PgBin"]
  $major = Pg-Major $bin
  if ($major -lt 17) {
    foreach ($d in (Get-ChildItem "C:\Program Files\PostgreSQL" -Directory -ErrorAction SilentlyContinue | Sort-Object { [int]($_.Name -replace '\D', '0') } -Descending)) {
      $b2 = Join-Path $d.FullName "bin"
      if ((Pg-Major $b2) -ge 17) { $bin = $b2; $major = Pg-Major $b2; break }
    }
  }
  if ($major -lt 17) {
    $bin = Join-Path $script:AppDir "pgsql\bin"
    $zip = Get-ChildItem -LiteralPath $script:AppDir -Filter "postgresql-*-windows-x64-binaries.zip" -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $zip) {
      Say "   Downloading the PostgreSQL 18 tools (about 300 MB, a few minutes)..."
      $target = Join-Path $script:AppDir "postgresql-18-windows-x64-binaries.zip"
      $urls = @(
        "https://get.enterprisedb.com/postgresql/postgresql-18.7-3-windows-x64-binaries.zip",
        "https://sbp.enterprisedb.com/getfile.jsp?fileid=1260779",
        "https://get.enterprisedb.com/postgresql/postgresql-17.12-3-windows-x64-binaries.zip",
        "https://sbp.enterprisedb.com/getfile.jsp?fileid=1260782"
      )
      foreach ($u in $urls) {
        try {
          $d = Invoke-Http -Url $u -OutFile $target -TimeoutSec 1800
          if ((Http-Ok $d) -and (Test-Path -LiteralPath $target) -and (Get-Item -LiteralPath $target).Length -gt 50MB) { $zip = Get-Item -LiteralPath $target; break }
        } catch { }
        Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
      }
      if (-not $zip) {
        Fail ("Could not download the PostgreSQL tools.`r`nOn this server open https://www.enterprisedb.com/download-postgresql-binaries , download the Windows x86 64 zip for version 18,`r`nput it in " + $script:AppDir + " and run 1-SET-UP-NIGHTLY-BACKUP.bat again.")
      }
    }
    Say "   Unpacking pg_dump, pg_restore and psql..."
    Ensure-Dir $bin | Out-Null
    $za = [IO.Compression.ZipFile]::OpenRead($zip.FullName)
    try {
      foreach ($e in $za.Entries) {
        $n = $e.FullName -replace '\\', '/'
        if ($n -like "pgsql/bin/*" -and $e.Name) {
          [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $bin $e.Name), $true)
        }
      }
    } finally { $za.Dispose() }
    $major = Pg-Major $bin
    if ($major -eq -2) { Install-VcRuntime; $major = Pg-Major $bin }
    if ($major -lt 17) { Fail "The PostgreSQL tools would not start on this server (pg_dump.exe in $bin)." }
    Remove-Item -LiteralPath $zip.FullName -Force -ErrorAction SilentlyContinue
  }
  $settings["PgBin"] = $bin
  Save-Settings $settings
  Say "   PostgreSQL $major tools ready in $bin." Green
}

# ---------------------------------------------------------------------
#  3 Keys
# ---------------------------------------------------------------------
function Want-New([string]$name, [string]$label) {
  if ($keys[$name]) { return (YesNo "   A $label is already saved. Type a new one?" $false) }
  return $true
}

Head "3a. Supabase access token (lets the backup read settings, functions and files)"
if (Want-New "SupabaseToken" "Supabase access token") {
  for ($i = 1; $i -le 3; $i++) {
    $v = Ask-Secret "   Paste the Supabase access token (starts with sbp_)"
    if (-not $v) { if ($keys["SupabaseToken"]) { break } else { Fail "The Supabase access token is needed. Run this again when you have it." } }
    $keys["SupabaseToken"] = $v
    $r = Supa-Get $keys "/projects/$($script:ProjectRef)"
    if (Http-Ok $r) { Say ("   Works. Supabase project: " + (($r.Text | ConvertFrom-Json).name)) Green; break }
    Say ("   Supabase did not accept that token (answer {0}). Try again." -f $r.Status) Red
    $keys.Remove("SupabaseToken")
  }
  if (-not $keys["SupabaseToken"]) { Fail "No working Supabase access token, so setup stopped. Nothing was saved." }
}

Head "3b. Supabase database password"
$target = $null
try { $target = Get-DbTarget $keys $settings; Say ("   Database address: " + $target.Host) } catch { Fail $_.Exception.Message }
if (Want-New "DbPassword" "database password") {
  for ($i = 1; $i -le 3; $i++) {
    $v = Ask-Secret "   Type the Supabase database password"
    if (-not $v) { if ($keys["DbPassword"]) { break } else { Fail "The database password is needed. See step 3 in the steps file to reset it." } }
    $keys["DbPassword"] = $v
    $r = Run-Psql $keys $settings $target "select current_setting('server_version_num');"
    if ($r.Code -eq 0) { Say ("   Works. Database version " + $r.Out.Trim()) Green; break }
    $why = $r.Err.Trim(); if ($why -match "password authentication failed") { $why = "wrong password" }
    Say ("   Could not sign in to the database: " + $why) Red
    $keys.Remove("DbPassword")
  }
  if (-not $keys["DbPassword"]) { Fail "No working database password, so setup stopped. Nothing was saved." }
}
$sv = Run-Psql $keys $settings $target "select current_setting('server_version_num');"
if ($sv.Code -eq 0) {
  $serverMajor = [int]([int]$sv.Out.Trim() / 10000)
  $toolMajor = Pg-Major $settings["PgBin"]
  if ($toolMajor -gt 0 -and $serverMajor -gt $toolMajor) {
    Fail ("The database is PostgreSQL $serverMajor but the tools here are $toolMajor. Delete " + (Split-Path -Parent $settings["PgBin"]) + " and run this again to get newer tools.")
  }
}

Head "3c. Cloudflare API token (reads the Cloudflare setup: Pages, DNS, Access)"
Say "   Press Enter with nothing pasted to skip. The live site files are still copied without it."
if (Want-New "CloudflareToken" "Cloudflare token") {
  for ($i = 1; $i -le 3; $i++) {
    $v = Ask-Secret "   Paste the Cloudflare API token"
    if (-not $v) { Say "   Skipped." Yellow; break }
    $r = Invoke-Http -Url ($script:CfApi + "/accounts") -Headers @{ Authorization = "Bearer " + $v }
    if (Http-Ok $r) {
      $keys["CloudflareToken"] = $v
      Say ("   Works. Cloudflare account: " + ((@(($r.Text | ConvertFrom-Json).result) | ForEach-Object { $_.name }) -join ", ")) Green; break
    }
    Say ("   Cloudflare did not accept that token (answer {0}). Try again." -f $r.Status) Red
  }
}

Head "3d. Cloudflare Access service token (only to copy the tools site, which needs a sign in)"
Say "   Press Enter with nothing pasted to skip."
if (Want-New "CfAccessId" "tools site service token") {
  $id = Ask-Secret "   Paste the Client ID (ends in .access)"
  if ($id) {
    $sec = Ask-Secret "   Paste the Client Secret"
    $r = Invoke-Http -Url "https://tools.gidc.ca/" -Headers @{ "CF-Access-Client-Id" = $id; "CF-Access-Client-Secret" = $sec }
    $h = ""; try { $h = ([Uri]$r.FinalUrl).Host } catch { }
    if ((Http-Ok $r) -and $h -eq "tools.gidc.ca") { $keys["CfAccessId"] = $id; $keys["CfAccessSecret"] = $sec; Say "   Works. The tools site let the backup in." Green }
    else {
      Say "   Saved, but the tools site still asks for a sign in. Check the policy in step 5 of the steps file, then run 2-TEST-BACKUP-NOW.bat." Yellow
      $keys["CfAccessId"] = $id; $keys["CfAccessSecret"] = $sec
    }
  } else { Say "   Skipped." Yellow }
}

Head "3e. Resend API key (Full access; reads domains and templates, and sends the warning email)"
Say "   Press Enter with nothing pasted to skip."
if (Want-New "ResendKey" "Resend key") {
  for ($i = 1; $i -le 3; $i++) {
    $v = Ask-Secret "   Paste the Resend API key (starts with re_)"
    if (-not $v) { Say "   Skipped." Yellow; break }
    $r = Invoke-Http -Url ($script:ResendApi + "/domains") -Headers @{ Authorization = "Bearer " + $v }
    if (Http-Ok $r) {
      $keys["ResendKey"] = $v
      $doms = @(($r.Text | ConvertFrom-Json).data)
      $ver = @($doms | Where-Object { $_.status -eq "verified" })
      if ($ver.Count -gt 0) { $settings["AlertFromDomain"] = [string]$ver[0].name }
      Say ("   Works. Resend domains: " + (($doms | ForEach-Object { "{0} ({1})" -f $_.name, $_.status }) -join ", ")) Green; break
    }
    if ($r.Status -eq 401 -or $r.Status -eq 403) { Say "   That key is not allowed to read. It must be a Full access key. Try again." Red }
    else { Say ("   Resend did not accept that key (answer {0}). Try again." -f $r.Status) Red }
  }
}

Head "3f. Who gets an email if a night's backup has a problem"
$cur = [string]$settings["AlertEmail"]
$e = Read-Host ("   Email address" + $(if ($cur) { " [Enter keeps $cur]" } else { " (Enter to skip)" }))
if ($e) { $settings["AlertEmail"] = $e.Trim() }
if ($settings["AlertEmail"] -and -not $keys["ResendKey"]) { Say "   Note: warning emails need the Resend key from 3e." Yellow }

Save-Keys $keys
Save-Settings $settings
Say ""
Say "Keys saved, encrypted, in $($script:KeysFile)." Green

if ($KeysOnly) { exit 0 }

# ---------------------------------------------------------------------
#  4 and 5 The task, and who may open the backups
# ---------------------------------------------------------------------
Head "4. Nightly task"
# 15 Dec 2026: when the server helper is installed, the backup runs as a job of
# "GIDC nightly" (C:\GIDC\jobs\jobs.json, job "nightly backup"), so no task of its
# own and no Windows password is needed here.
$gn = Get-ScheduledTask -TaskName "GIDC nightly" -ErrorAction SilentlyContinue
if ($gn -and $gn.Principal.UserId) {
  $who = [string]$gn.Principal.UserId
  foreach ($pth in @($script:BackupRoot)) {
    $r = Run-Exe -Exe "icacls.exe" -Arguments @($pth, "/inheritance:r", "/grant:r", "*S-1-5-32-544:(OI)(CI)F", "/grant:r", "*S-1-5-18:(OI)(CI)F", "/grant:r", ($who + ":(OI)(CI)F"))
    if ($r.Code -ne 0) { Say ("   Could not lock " + $pth + ": " + $r.Out.Trim() + " " + $r.Err.Trim()) Yellow }
  }
  $r = Run-Exe -Exe "icacls.exe" -Arguments @($script:KeysFile, "/inheritance:r", "/grant:r", "*S-1-5-32-544:F", "/grant:r", "*S-1-5-18:F", "/grant:r", ($who + ":R"))
  if ($r.Code -ne 0) { Say ("   Could not lock the keys file: " + $r.Out.Trim() + " " + $r.Err.Trim()) Yellow }
  Say "   C:\GIDC\backups and the keys file locked to administrators, SYSTEM and $who." Green
  Say "   The backup runs inside GIDC nightly (as $who), so no separate task is made." Green
  Head "5. First backup"
  Say "   Claude starts the first backup from GitHub once these keys are saved. You can close this window." Cyan
  exit 0
}
$kpi = Get-ScheduledTask -TaskName "GIDC KPI import" -ErrorAction SilentlyContinue
$guess = if ($kpi -and $kpi.Principal.UserId -and $kpi.Principal.UserId -ne "SYSTEM") { $kpi.Principal.UserId } else { "{0}\{1}" -f [Environment]::UserDomainName, [Environment]::UserName }
if ($kpi) { Say ("   The KPI import task runs as {0}. Using the same account is simplest." -f $kpi.Principal.UserId) Yellow }
$who = Read-Host ("   Account the backup runs as [Enter for {0}]" -f $guess)
if (-not $who) { $who = $guess }
$pw = Read-Host "   Windows password for $who (nothing shows as you type)" -AsSecureString
$cred = New-Object System.Management.Automation.PSCredential($who, $pw)

# Only administrators, Windows itself (which Datto runs as) and the task's
# account may open the backups: they hold every customer record and login.
foreach ($pth in @($script:BackupRoot)) {
  $r = Run-Exe -Exe "icacls.exe" -Arguments @($pth, "/inheritance:r", "/grant:r", "*S-1-5-32-544:(OI)(CI)F", "/grant:r", "*S-1-5-18:(OI)(CI)F", "/grant:r", ($who + ":(OI)(CI)F"))
  if ($r.Code -ne 0) { Say ("   Could not lock " + $pth + ": " + $r.Out.Trim() + " " + $r.Err.Trim()) Yellow }
}
$r = Run-Exe -Exe "icacls.exe" -Arguments @($script:KeysFile, "/inheritance:r", "/grant:r", "*S-1-5-32-544:F", "/grant:r", "*S-1-5-18:F", "/grant:r", ($who + ":R"))
if ($r.Code -ne 0) { Say ("   Could not lock the keys file: " + $r.Out.Trim() + " " + $r.Err.Trim()) Yellow }
Say "   C:\GIDC\backups and the keys file locked to administrators, SYSTEM and $who." Green

$backupScript = Join-Path $script:AppDir "gidc-backup.ps1"
$argLine = '-ExecutionPolicy Bypass -NoProfile -File "{0}"' -f $backupScript
$atTime = [datetime]::ParseExact($At, "HH:mm", $null)
$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argLine -WorkingDirectory $script:AppDir
$trigger = New-ScheduledTaskTrigger -Daily -At $atTime
$set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries `
         -ExecutionTimeLimit (New-TimeSpan -Hours 6) -RestartCount 1 -RestartInterval (New-TimeSpan -Minutes 30)
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false }
try {
  Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $set `
    -User $cred.UserName -Password $cred.GetNetworkCredential().Password -RunLevel Highest `
    -Description "Copies the Supabase database and files, edge functions, Cloudflare sites and Resend setup into C:\GIDC\backups every night. Keeps 30 nights." | Out-Null
} catch { Fail ("Windows would not take the task (often a mistyped password): " + $_.Exception.Message) }
$cred = $null
Say ("   Task ""{0}"" set: every night at {1}, as {2}." -f $TaskName, $atTime.ToString("h:mm tt"), $who) Green

Head "5. First backup"
if (YesNo "   Run the first backup now, in this window? It can take a while the first time" $true) {
  & powershell.exe -ExecutionPolicy Bypass -NoProfile -File $backupScript
  Say ""
  Say "Done. The report is C:\GIDC\backups\LAST-BACKUP-RESULT.txt" Cyan
} else {
  Say "   Run 2-TEST-BACKUP-NOW.bat when you are ready." Yellow
}
exit 0
