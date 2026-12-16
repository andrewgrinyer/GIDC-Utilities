# =====================================================================
#  GIDC nightly backup, restore. Started by 3-RESTORE-FROM-BACKUP.bat.
#
#  1 Check a night's backup      reads it back and proves it is whole.
#                                Changes nothing anywhere.
#  2 Database into a NEW project copies the database from a night's
#                                backup into a new, empty Supabase project.
#  3 Files into a NEW project    uploads the Storage files into that new
#                                project.
#
#  It refuses to write into the live project (baakegbtuygtldksmant). A
#  live fix, such as putting back one deleted order, is done by hand with
#  help, using RESTORE-STEPS.txt.
# =====================================================================

param([string]$Night = "", [string]$Choice = "", [switch]$Newest)

. (Join-Path $PSScriptRoot "gidc-backup-common.ps1")
$keys = Load-Keys
$settings = Load-Settings
function Say($t, $c = "Gray") { Write-Host $t -ForegroundColor $c }
function Fail($why) { Write-Host ""; Write-Host $why -ForegroundColor Red; exit 1 }

function Pick-Night {
  $nights = @(Get-ChildItem -LiteralPath $script:BackupRoot -Directory | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}(_\d{4})?$' } | Sort-Object Name -Descending)
  if ($nights.Count -eq 0) { Fail "There are no finished backups in $($script:BackupRoot) yet." }
  if ($Night) { $n = $nights | Where-Object { $_.Name -eq $Night } | Select-Object -First 1; if ($n) { return $n.FullName } }
  if ($Newest) { return $nights[0].FullName }
  Say "Backups on this server, newest first:"
  for ($i = 0; $i -lt [math]::Min(30, $nights.Count); $i++) { Say ("  {0,2}  {1}" -f ($i + 1), $nights[$i].Name) }
  $a = Read-Host "Which one? [Enter for 1, the newest]"
  $k = 1; if ($a) { $k = [int]$a }
  return $nights[$k - 1].FullName
}

function Check-Night([string]$dir) {
  Say ""; Say ("Checking " + $dir) Cyan
  $pgRestore = Join-Path $settings["PgBin"] "pg_restore.exe"
  $dump = Join-Path $dir "1-supabase-database\gidc-database.backup"
  $bad = 0
  if (-not (Test-Path -LiteralPath $dump)) { Say "  Database: no gidc-database.backup in this night." Red; $bad++ }
  else {
    $tmp = Join-Path $env:TEMP "gidc-restore-check.sql"
    $r = Run-Exe -Exe $pgRestore -Arguments @("--data-only", "-f", $tmp, $dump)
    if ($r.Code -ne 0) { Say "  Database: pg_restore could not read the file. It is damaged." Red; $bad++ }
    else {
      $counts = Count-DumpRows $tmp
      Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
      $rows = 0; foreach ($v in $counts.Values) { $rows += $v }
      Say ("  Database: reads back cleanly. {0} tables, {1:N0} rows." -f $counts.Count, $rows) Green
      $rc = Join-Path $dir "1-supabase-database\row-counts.txt"
      if (Test-Path -LiteralPath $rc) {
        $diff = 0
        foreach ($ln in [IO.File]::ReadAllLines($rc)) {
          $m = [regex]::Match($ln, '^(\S.*?)\s+live\s+(\d+)\s+in backup\s+(\d+)')
          if (-not $m.Success) { continue }
          $name = $m.Groups[1].Value.Trim(); $want = [int64]$m.Groups[3].Value
          $have = 0; if ($counts.ContainsKey($name)) { $have = [int64]$counts[$name] }
          if ($have -ne $want) { $diff++; Say ("    {0}: expected {1}, found {2}" -f $name, $want, $have) Yellow }
        }
        if ($diff -eq 0) { Say "  Database: every table has exactly the rows recorded that night." Green } else { $bad++ }
      }
    }
  }
  $fl = Join-Path $dir "2-supabase-files\file-list.txt"
  if (Test-Path -LiteralPath $fl) {
    $lines = @([IO.File]::ReadAllLines($fl) | Where-Object { $_ -match '^(OK|MISSING)' })
    $miss = @($lines | Where-Object { $_ -like "MISSING*" }).Count
    if ($miss -eq 0) { Say ("  Storage files: all {0} were on this server that night." -f $lines.Count) Green }
    else { Say ("  Storage files: {0} of {1} were missing that night." -f $miss, $lines.Count) Yellow; $bad++ }
  } else { Say "  Storage files: no list in this night." Yellow }
  foreach ($sub in @("3-supabase-functions", "4-supabase-settings", "5-cloudflare", "6-resend")) {
    $p = Join-Path $dir $sub
    $n = 0; if (Test-Path -LiteralPath $p) { $n = @(Get-ChildItem -LiteralPath $p -Recurse -File).Count }
    $c = "Green"; if ($n -eq 0) { $c = "Yellow" }
    Say ("  {0}: {1} files." -f $sub, $n) $c
  }
  if ($bad -eq 0) { Say "This backup checks out." Green } else { Say "This backup has problems, see above." Red }
}

function Ask-NewProject {
  $ref = (Read-Host "Project ID of the NEW Supabase project (the letters after /project/ in its address)").Trim()
  if (-not $ref) { Fail "No project given." }
  if ($ref -eq $script:ProjectRef) { Fail "That is the LIVE project. This tool only restores into a new, empty project." }
  return $ref
}

function Restore-Database([string]$dir) {
  $dump = Join-Path $dir "1-supabase-database\gidc-database.backup"
  if (-not (Test-Path -LiteralPath $dump)) { Fail "No database file in that night." }
  $ref = Ask-NewProject
  $r = Supa-Get $keys "/projects/$ref/config/database/pooler"
  if (-not (Http-Ok $r)) { Fail "Supabase would not give that project's database address. Is it in the same Supabase account?" }
  $hostName = $null
  foreach ($c in @(($r.Text | ConvertFrom-Json) | ForEach-Object { $_ })) { if ($c.db_host) { $hostName = [string]$c.db_host; break } }
  $t = [pscustomobject]@{ Host = $hostName; Port = "5432"; User = "postgres.$ref"; Db = "postgres" }
  $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR((Read-Host "Database password of the NEW project" -AsSecureString))
  $pw = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b); [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b)
  $envs = @{ PGPASSWORD = $pw; PGSSLMODE = "require"; PGCLIENTENCODING = "UTF8" }

  $pgRestore = Join-Path $settings["PgBin"] "pg_restore.exe"
  $lst = Run-Exe -Exe $pgRestore -Arguments @("--list", $dump)
  if ($lst.Code -ne 0) { Fail "pg_restore cannot read the backup file." }
  $pub = @(); $authData = @(); $authTrig = @()
  foreach ($ln in ($lst.Out -split "`r?`n")) {
    $m = [regex]::Match($ln, '^\s*\d+;\s+\d+\s+\d+\s+(?<type>(?:[A-Z]+ )*?[A-Z]+) (?<schema>[a-z_\-"][^ ]*) (?<rest>.*)$')
    if (-not $m.Success) { continue }
    $type = $m.Groups["type"].Value; $schema = $m.Groups["schema"].Value.Trim('"'); $rest = $m.Groups["rest"].Value
    if ($schema -eq "public") { $pub += $ln }
    elseif ($type -eq "EXTENSION" -or ($type -eq "COMMENT" -and $rest -like "EXTENSION *")) { $pub += $ln }
    elseif (($schema -eq "auth") -and ($type -eq "TABLE DATA" -or $type -eq "SEQUENCE SET") -and $rest -notlike "schema_migrations *") { $authData += $ln }
    elseif (($schema -eq "storage") -and $type -eq "TABLE DATA" -and ($rest -like "buckets *" -or $rest -like "objects *")) { $authData += $ln }
    elseif (($schema -eq "auth" -or $schema -eq "storage") -and $type -eq "TRIGGER") { $authTrig += $ln }
  }
  $tmp = $env:TEMP
  $fPub = Join-Path $tmp "gidc-restore-public.list";  [IO.File]::WriteAllLines($fPub, [string[]]$pub)
  $fAuth = Join-Path $tmp "gidc-restore-auth.list";   [IO.File]::WriteAllLines($fAuth, [string[]]$authData)
  $fTrig = Join-Path $tmp "gidc-restore-trig.list";   [IO.File]::WriteAllLines($fTrig, [string[]]$authTrig)
  $conn = Pg-Conn $t
  $steps = @(
    @("Tables, views and functions",           @("-L", $fPub, "--section=pre-data")),
    @("Logins (auth) and Storage records",     @("-L", $fAuth, "--section=data")),
    @("Business data",                         @("-L", $fPub, "--section=data")),
    @("Keys, indexes, rules and triggers",     @("-L", $fPub, "--section=post-data")),
    @("Sign up triggers on logins",            @("-L", $fTrig, "--section=post-data"))
  )
  $logPath = Join-Path $script:LogDir ("restore-" + (Get-Date).ToString("yyyy-MM-dd-HHmm") + ".log")
  foreach ($s in $steps) {
    Say ("  " + $s[0] + "...") Cyan
    $a = $conn + @("--no-owner", "--verbose") + $s[1] + @($dump)
    $r = Run-Exe -Exe $pgRestore -Arguments $a -Env $envs
    [IO.File]::AppendAllText($logPath, "==== " + $s[0] + "`r`n" + $r.Err + "`r`n")
    $m = [regex]::Match($r.Err, 'errors ignored on restore: (\d+)')
    if ($m.Success) { Say ("    {0} items did not go in (often things a new project already has). Details: {1}" -f $m.Groups[1].Value, $logPath) Yellow }
    else { Say "    done." Green }
  }
  $pw = $null
  Say ""
  Say "Database restored into the new project. Compare: run option 1 on the same night, and in the new project's SQL editor count a few tables." Green
}

function Restore-Files([string]$dir) {
  $ref = Ask-NewProject
  $r = Supa-Get $keys "/projects/$ref/api-keys?reveal=true"
  if (-not (Http-Ok $r)) { Fail "Supabase would not give that project's keys. Is it in the same Supabase account?" }
  $headers = $null
  foreach ($k in @(($r.Text | ConvertFrom-Json) | ForEach-Object { $_ })) {
    if ([string]$k.type -eq "secret" -and [string]$k.api_key -like "sb_secret_*") { $headers = @{ apikey = [string]$k.api_key }; break }
  }
  if (-not $headers) { foreach ($k in @(($r.Text | ConvertFrom-Json) | ForEach-Object { $_ })) { if ([string]$k.name -eq "service_role") { $headers = @{ apikey = [string]$k.api_key; Authorization = "Bearer " + [string]$k.api_key } } } }
  $url = "https://$ref.supabase.co"
  $bj = Join-Path $dir "2-supabase-files\buckets.json"
  if (Test-Path -LiteralPath $bj) {
    foreach ($b in @([IO.File]::ReadAllText($bj) | ConvertFrom-Json)) {
      $body = @{ id = $b.id; name = $b.name; public = [bool]$b.public } | ConvertTo-Json
      [void](Invoke-Http -Method POST -Url ($url + "/storage/v1/bucket") -Headers $headers -Body $body)
    }
  }
  $mirror = Join-Path $script:BackupRoot "storage-files"
  $manifest = Join-Path $mirror "_file-list.txt"
  if (-not (Test-Path -LiteralPath $manifest)) { Fail "No Storage file list on this server." }
  $ok = 0; $bad = 0
  foreach ($ln in [IO.File]::ReadAllLines($manifest)) {
    $p = $ln.Split("|"); if ($p.Count -lt 5) { continue }
    $bucket = $p[0]; $name = Hex-ToText $p[1]; $local = Join-Path $mirror $p[4]
    if (-not (Test-Path -LiteralPath $local)) { $bad++; continue }
    $ext = [IO.Path]::GetExtension($local).ToLower()
    $ct = "application/octet-stream"
    switch ($ext) { ".pdf" { $ct = "application/pdf" } ".jpg" { $ct = "image/jpeg" } ".jpeg" { $ct = "image/jpeg" } ".png" { $ct = "image/png" }
                    ".webp" { $ct = "image/webp" } ".json" { $ct = "application/json" } ".xlsx" { $ct = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" } }
    $h = @{}; foreach ($k in $headers.Keys) { $h[$k] = $headers[$k] }; $h["x-upsert"] = "true"
    $u = $url + "/storage/v1/object/" + [Uri]::EscapeDataString($bucket) + "/" + (Encode-StoragePath $name)
    $x = Invoke-Http -Method POST -Url $u -Headers $h -BodyBytes ([IO.File]::ReadAllBytes($local)) -ContentType $ct -TimeoutSec 600
    if (Http-Ok $x) { $ok++ } else { $bad++; Say ("  could not upload {0}/{1} ({2})" -f $bucket, $name, $x.Status) Yellow }
    if (($ok + $bad) % 100 -eq 0) { Say ("  {0} done..." -f ($ok + $bad)) }
  }
  Say ("Uploaded {0} files, {1} could not go." -f $ok, $bad) $(if ($bad -eq 0) { "Green" } else { "Yellow" })
}

Say "GIDC backup restore" Cyan
Say "  1  Check a night's backup (changes nothing)"
Say "  2  Put the database into a NEW Supabase project"
Say "  3  Put the Storage files into a NEW Supabase project"
$c = $Choice; if (-not $c) { $c = Read-Host "Choose 1, 2 or 3 [Enter for 1]" }
if (-not $c) { $c = "1" }
$dir = Pick-Night
switch ($c.Trim()) {
  "1" { Check-Night $dir }
  "2" { Restore-Database $dir }
  "3" { Restore-Files $dir }
  default { Fail "Choose 1, 2 or 3." }
}
