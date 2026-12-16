# =====================================================================
#  GIDC nightly backup  :  setup with no typing (15 December 2026)
#
#  Andrew: "can you not do the server set up?"  Run by the "Server" GitHub
#  Action with backup_setup ticked, which hands this script the keys that
#  are already GitHub secrets (never written to the log):
#    SUPABASE_ACCESS_TOKEN   reads Supabase settings, functions, files
#    CLOUDFLARE_API_TOKEN    reads the Cloudflare setup
#    CF_ACCESS_CLIENT_ID/SECRET  (if set) lets the backup into tools.gidc.ca
#    RESEND_API_KEY          (if set) Resend copy + the warning emails
#  It makes its own database login, gidc_backup: it can read every table
#  and change nothing. Its password is made here, saved only in keys.dat
#  (encrypted by Windows), and set in Supabase through the access token.
#  So nobody needs the main database password, and it is never reset.
#
#  Also gets the PostgreSQL tools (pg_dump) the first time, and locks
#  C:\GIDC\backups and keys.dat to administrators, SYSTEM and the account
#  GIDC nightly runs as. Safe to run again: keeps what is there, renews the
#  gidc_backup password.
# =====================================================================
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "gidc-backup-common.ps1")
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Fail($m) { Say $m Red; exit 1 }

Ensure-Dir $script:AppDir | Out-Null
Ensure-Dir $script:BackupRoot | Out-Null
Ensure-Dir $script:LogDir | Out-Null
$settings = Load-Settings
$keys = Load-Keys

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

# ---- 1 keys from the GitHub secrets -----------------------------------
if (-not $env:SUPABASE_ACCESS_TOKEN) { Fail "The Action did not pass SUPABASE_ACCESS_TOKEN." }
$keys["SupabaseToken"] = $env:SUPABASE_ACCESS_TOKEN
$r = Supa-Get $keys "/projects/$($script:ProjectRef)"
if (-not (Http-Ok $r)) { Fail ("Supabase did not accept the access token (answer {0})." -f $r.Status) }
Say "1. Supabase access token works." Green
if ($env:CLOUDFLARE_API_TOKEN) { $keys["CloudflareToken"] = $env:CLOUDFLARE_API_TOKEN; Say "   Cloudflare token saved." Green }
if ($env:CF_ACCESS_CLIENT_ID -and $env:CF_ACCESS_CLIENT_SECRET) { $keys["CfAccessId"] = $env:CF_ACCESS_CLIENT_ID; $keys["CfAccessSecret"] = $env:CF_ACCESS_CLIENT_SECRET; Say "   Tools site pass saved." Green }
if ($env:RESEND_API_KEY) { $keys["ResendKey"] = $env:RESEND_API_KEY; Say "   Resend key saved." Green }
elseif (-not $keys["ResendKey"]) { Say "   No Resend key yet (GitHub secret RESEND_API_KEY): no Resend copy and no warning emails until it is added." Yellow }
if (-not $settings["AlertEmail"]) { $settings["AlertEmail"] = "andrew@grinyer.ca" }

# ---- 2 the read only database login -----------------------------------
$chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789".ToCharArray()
$rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
$buf = New-Object byte[] 40; $rng.GetBytes($buf)
$pw = -join ($buf | ForEach-Object { $chars[$_ % $chars.Length] })
$sql = @"
do `$`$ begin
  if not exists (select 1 from pg_roles where rolname = 'gidc_backup') then
    create role gidc_backup login bypassrls password '$pw';
  else
    alter role gidc_backup login bypassrls password '$pw';
  end if;
end `$`$;
grant pg_read_all_data to gidc_backup;
comment on role gidc_backup is 'GIDC nightly backup on SVR-GDDC: reads everything, changes nothing (15 Dec 2026)';
select 1 as ok;
"@
$body = @{ query = $sql } | ConvertTo-Json -Compress
try {
  Invoke-RestMethod -Method POST -Uri ($script:MgmtApi + "/projects/$($script:ProjectRef)/database/query") `
    -Headers @{ Authorization = "Bearer " + $keys["SupabaseToken"] } -ContentType "application/json" -Body $body -TimeoutSec 120 | Out-Null
} catch {
  $msg = $_.Exception.Message
  try { $msg += " " + $_.ErrorDetails.Message.Replace($pw, "***") } catch { }
  Fail ("Supabase would not make the backup login: " + $msg)
}
$keys["DbPassword"] = $pw; $pw = $null
$settings["DbUser"] = "gidc_backup"
Say "2. Database login gidc_backup ready (reads everything, changes nothing)." Green

# ---- 3 PostgreSQL tools --------------------------------------------------
$bin = [string]$settings["PgBin"]
$major = Pg-Major $bin
if ($major -lt 17) {
  foreach ($d in (Get-ChildItem "C:\Program Files\PostgreSQL" -Directory -ErrorAction SilentlyContinue)) {
    $b2 = Join-Path $d.FullName "bin"; if ((Pg-Major $b2) -ge 17) { $bin = $b2; $major = Pg-Major $b2; break }
  }
}
if ($major -lt 17) {
  $bin = Join-Path $script:AppDir "pgsql\bin"
  $target = Join-Path $script:AppDir "postgresql-18-windows-x64-binaries.zip"
  Say "   Downloading the PostgreSQL 18 tools (about 300 MB)..."
  $zip = $null
  foreach ($u in @("https://get.enterprisedb.com/postgresql/postgresql-18.7-3-windows-x64-binaries.zip",
                   "https://sbp.enterprisedb.com/getfile.jsp?fileid=1260779",
                   "https://get.enterprisedb.com/postgresql/postgresql-17.12-3-windows-x64-binaries.zip",
                   "https://sbp.enterprisedb.com/getfile.jsp?fileid=1260782")) {
    try {
      $d = Invoke-Http -Url $u -OutFile $target -TimeoutSec 1800
      if ((Http-Ok $d) -and (Test-Path -LiteralPath $target) -and (Get-Item -LiteralPath $target).Length -gt 50MB) { $zip = Get-Item -LiteralPath $target; break }
    } catch { }
    Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
  }
  if (-not $zip) { Fail "Could not download the PostgreSQL tools." }
  Ensure-Dir $bin | Out-Null
  $za = [IO.Compression.ZipFile]::OpenRead($zip.FullName)
  try {
    foreach ($e in $za.Entries) {
      $n = $e.FullName -replace '\\', '/'
      if ($n -like "pgsql/bin/*" -and $e.Name) { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $bin $e.Name), $true) }
    }
  } finally { $za.Dispose() }
  $major = Pg-Major $bin
  if ($major -eq -2) { Install-VcRuntime; $major = Pg-Major $bin }
  if ($major -lt 17) { Fail "The PostgreSQL tools would not start on this server ($bin)." }
  Remove-Item -LiteralPath $zip.FullName -Force -ErrorAction SilentlyContinue
}
$settings["PgBin"] = $bin
Say "3. PostgreSQL $major tools ready in $bin." Green

# ---- 4 save, lock, test ----------------------------------------------------
Save-Keys $keys
Save-Settings $settings
$gn = Get-ScheduledTask -TaskName "GIDC nightly" -ErrorAction SilentlyContinue
$who = if ($gn -and $gn.Principal.UserId) { [string]$gn.Principal.UserId } else { "GD\GDadmin" }
$r = Run-Exe -Exe "icacls.exe" -Arguments @($script:BackupRoot, "/inheritance:r", "/grant:r", "*S-1-5-32-544:(OI)(CI)F", "/grant:r", "*S-1-5-18:(OI)(CI)F", "/grant:r", ($who + ":(OI)(CI)F"))
if ($r.Code -ne 0) { Say ("   Could not lock C:\GIDC\backups: " + $r.Err.Trim()) Yellow }
$r = Run-Exe -Exe "icacls.exe" -Arguments @($script:KeysFile, "/inheritance:r", "/grant:r", "*S-1-5-32-544:F", "/grant:r", "*S-1-5-18:F", "/grant:r", ($who + ":R"))
if ($r.Code -ne 0) { Say ("   Could not lock keys.dat: " + $r.Err.Trim()) Yellow }
Say "4. Keys saved encrypted in $($script:KeysFile), locked to administrators, SYSTEM and $who." Green

$t = Get-DbTarget $keys $settings
$r = Run-Psql $keys $settings $t "select count(*) from auth.users;"
if ($r.Code -ne 0) { Fail ("The backup login could not read the database: " + $r.Err.Trim()) }
Say ("5. Database test: the backup login reads it ({0} logins)." -f $r.Out.Trim()) Green
exit 0
