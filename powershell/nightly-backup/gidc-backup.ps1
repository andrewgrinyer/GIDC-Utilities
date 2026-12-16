# =====================================================================
#  GIDC nightly backup
#
#  Run every night by the task "GIDC nightly backup" (set up by
#  1-SET-UP-NIGHTLY-BACKUP.bat), or by hand with 2-TEST-BACKUP-NOW.bat.
#
#  Each night makes one dated folder in C:\GIDC\backups holding:
#    1 supabase-database   full copy of the database (every table,
#                          logins included) as gidc-database.backup,
#                          the table layout as schema.sql, and
#                          row-counts.txt proving the copy holds the rows
#    2 supabase-files      list of every Storage file; the files
#                          themselves are kept in C:\GIDC\backups\storage-files
#                          and any file changed or deleted in Supabase
#                          is kept in that night's folder
#    3 supabase-functions  the code of every edge function
#    4 supabase-settings   sign in, email, API and database settings, and
#                          the NAMES of the secrets (never their values)
#    5 cloudflare          a copy of every file each live site serves,
#                          plus the Cloudflare setup (Pages projects,
#                          DNS records, Access rules, Workers)
#    6 resend              domains and their DNS records, templates,
#                          audiences, webhooks, API key names
#  and BACKUP-REPORT.txt saying what was saved and whether it checked out.
#
#  Keeps the last 30 nights. Read only against every service: nothing in
#  Supabase, Cloudflare or Resend is changed.
#
#  Exit code 0 = good (maybe with warnings), 1 = something important failed.
# =====================================================================

param([switch]$SkipFiles, [switch]$SkipSites)

. (Join-Path $PSScriptRoot "gidc-backup-common.ps1")

Ensure-Dir $script:LogDir | Out-Null
Ensure-Dir $script:BackupRoot | Out-Null
$script:LogFile = Join-Path $script:LogDir "nightly-backup.log"

$started = Get-Date
$stamp = $started.ToString("yyyy-MM-dd")
$finalDir = Join-Path $script:BackupRoot $stamp
if (Test-Path -LiteralPath $finalDir) { $finalDir = Join-Path $script:BackupRoot ($stamp + "_" + $started.ToString("HHmm")) }
$work = $finalDir + "-INCOMPLETE"
Ensure-Dir $work | Out-Null

$results = New-Object System.Collections.ArrayList
function Add-Result([string]$part, [string]$state, [string]$detail) {
  [void]$results.Add([pscustomobject]@{ Part = $part; State = $state; Detail = $detail })
  $c = "Green"; if ($state -eq "WARNING") { $c = "Yellow" } elseif ($state -eq "FAILED") { $c = "Red" }
  Write-Log ("  {0}: {1}. {2}" -f $part, $state, $detail) $c
}

Write-Log ("=" * 62) "Cyan"
Write-Log ("GIDC nightly backup starting, saving to " + $finalDir) "Cyan"

$keys = Load-Keys
$settings = Load-Settings
if (-not $keys["SupabaseToken"] -or -not $keys["DbPassword"]) {
  Add-Result "Setup" "FAILED" "The Supabase keys are not saved on this server. Run 1-SET-UP-NIGHTLY-BACKUP.bat."
}

# ---------------------------------------------------------------------
#  4 Supabase settings (done first: it also proves the token works)
# ---------------------------------------------------------------------
function Backup-SupabaseSettings {
  $dir = Ensure-Dir (Join-Path $work "4-supabase-settings")
  $ref = $script:ProjectRef
  $items = @(
    @("project.json",                     "/projects/$ref"),
    @("sign-in-and-email-settings.json",  "/projects/$ref/config/auth"),
    @("api-settings.json",                "/projects/$ref/postgrest"),
    @("database-settings.json",           "/projects/$ref/config/database/postgres"),
    @("database-connection-pooler.json",  "/projects/$ref/config/database/pooler"),
    @("storage-settings.json",            "/projects/$ref/config/storage"),
    @("network-restrictions.json",        "/projects/$ref/network-restrictions"),
    @("ssl-enforcement.json",             "/projects/$ref/ssl-enforcement"),
    @("custom-domain.json",               "/projects/$ref/custom-hostname"),
    @("supabase-own-daily-backups.json",  "/projects/$ref/database/backups"),
    @("edge-functions-list.json",         "/projects/$ref/functions")
  )
  $ok = 0; $bad = @()
  foreach ($it in $items) {
    $r = Supa-Get $keys $it[1]
    if (Http-Ok $r) { Save-JsonHidden (Join-Path $dir $it[0]) $r.Text; $ok++ }
    # 400 on custom-hostname = the project has no custom domain, nothing to save
    elseif (-not ($it[0] -eq "custom-domain.json" -and $r.Status -eq 400)) { $bad += ("{0} ({1})" -f $it[0], $r.Status) }
    if ($it[0] -eq "project.json" -and -not (Http-Ok $r)) {
      throw ("Supabase refused the access token (answer {0}). Make a new token and run 1-SET-UP-NIGHTLY-BACKUP.bat again." -f $r.Status)
    }
  }
  # Secret and key NAMES only. The values stay in Supabase.
  $r = Supa-Get $keys "/projects/$ref/secrets"
  if (Http-Ok $r) {
    $names = @(($r.Text | ConvertFrom-Json) | ForEach-Object { $_ }) | ForEach-Object { $_.name } | Sort-Object
    Save-Text (Join-Path $dir "secret-names.txt") ("Edge function secrets set in Supabase (names only, values are not backed up):`r`n" + ($names -join "`r`n") + "`r`n")
    $ok++
  } else { $bad += "secret names ($($r.Status))" }
  $r = Supa-Get $keys "/projects/$ref/api-keys"
  if (Http-Ok $r) {
    $lines = @(($r.Text | ConvertFrom-Json) | ForEach-Object { $_ }) | ForEach-Object { "{0}  ({1})" -f $_.name, $_.type }
    Save-Text (Join-Path $dir "api-key-names.txt") ("API keys in Supabase (names only):`r`n" + ($lines -join "`r`n") + "`r`n")
    $ok++
  } else { $bad += "api key names ($($r.Status))" }
  if ($bad.Count -eq 0) { Add-Result "Supabase settings" "OK" "$ok settings files saved." }
  else { Add-Result "Supabase settings" "WARNING" ("$ok saved; Supabase would not give: " + ($bad -join ", ")) }
}

# ---------------------------------------------------------------------
#  3 Edge functions
# ---------------------------------------------------------------------
function Save-MultipartFiles($resp, [string]$dir) {
  $m = [regex]::Match($resp.ContentType, 'boundary="?([^";]+)"?')
  if (-not $m.Success) { return 0 }
  $boundary = "--" + $m.Groups[1].Value
  $latin = [Text.Encoding]::GetEncoding(28591)
  $all = $latin.GetString($resp.Bytes)
  $parts = $all -split [regex]::Escape($boundary)
  $n = 0
  foreach ($part in $parts) {
    if ($part.StartsWith("--")) { continue }
    $p = $part
    if ($p.StartsWith("`r`n")) { $p = $p.Substring(2) }
    $split = $p.IndexOf("`r`n`r`n")
    if ($split -lt 0) { continue }
    $head = $p.Substring(0, $split)
    $body = $p.Substring($split + 4)
    if ($body.EndsWith("`r`n")) { $body = $body.Substring(0, $body.Length - 2) }
    $fname = $null
    $mp = [regex]::Match($head, '(?im)^Supabase-Path:\s*(.+)$')
    if ($mp.Success) { $fname = $mp.Groups[1].Value.Trim() }
    if (-not $fname) { $mf = [regex]::Match($head, 'filename="([^"]+)"'); if ($mf.Success) { $fname = $mf.Groups[1].Value } }
    if (-not $fname) { $mn = [regex]::Match($head, 'name="([^"]+)"'); if ($mn.Success) { $fname = $mn.Groups[1].Value + ".json" } }
    if (-not $fname) { $fname = "part$n.txt" }
    $fname = $fname -replace '^file://', '' -replace '^/+', ''
    $fname = [regex]::Replace($fname, '^.*?/functions/', '')
    $fname = [regex]::Replace($fname, '^.*?/source/', '')
    # 15 Dec 2026: some paths came back long enough to pass Windows' 260
    # character limit. Keep the last few folders only when that happens.
    $rel = Safe-RelPath $fname
    $segs = @($rel -split '[\\/]' | Where-Object { $_ })
    while (($dir.Length + $rel.Length) -gt 230 -and $segs.Count -gt 1) { $segs = @($segs | Select-Object -Skip 1); $rel = $segs -join '\' }
    if (($dir.Length + $rel.Length) -gt 230) { $rel = "part$n" + [IO.Path]::GetExtension($rel) }
    $out = Join-Path $dir $rel
    Ensure-Dir (Split-Path -Parent $out) | Out-Null
    [IO.File]::WriteAllBytes($out, $latin.GetBytes($body))
    $n++
  }
  return $n
}

function Backup-EdgeFunctions {
  $dir = Ensure-Dir (Join-Path $work "3-supabase-functions")
  $r = Supa-Get $keys "/projects/$($script:ProjectRef)/functions"
  if (-not (Http-Ok $r)) { Add-Result "Edge functions" "FAILED" ("Supabase would not list the functions (answer {0})." -f $r.Status); return }
  $list = @(($r.Text | ConvertFrom-Json) | ForEach-Object { $_ })
  $good = 0; $bad = @()
  foreach ($f in $list) {
    $slug = [string]$f.slug
    $fdir = Ensure-Dir (Join-Path $dir (Safe-Segment $slug))
    Save-Text (Join-Path $fdir "function-settings.json") ((Hide-Secrets $f) | ConvertTo-Json -Depth 10)
    $b = Supa-Get $keys "/projects/$($script:ProjectRef)/functions/$slug/body" "multipart/form-data"
    if (-not (Http-Ok $b)) { $bad += "$slug ($($b.Status))"; continue }
    $n = 0
    if ($b.ContentType -match "multipart") { $n = Save-MultipartFiles $b (Join-Path $fdir "code") }
    if ($n -eq 0) {
      # Older functions come back as one bundle file (eszip). It holds the
      # code and can be deployed again as it is.
      [IO.File]::WriteAllBytes((Join-Path $fdir "$slug.eszip"), $b.Bytes)
      $n = 1
    }
    $good++
  }
  if ($list.Count -eq 0) { Add-Result "Edge functions" "WARNING" "Supabase listed no functions." }
  elseif ($bad.Count -eq 0) { Add-Result "Edge functions" "OK" ("Code saved for all {0}: {1}." -f $good, (($list | ForEach-Object { $_.slug }) -join ", ")) }
  else { Add-Result "Edge functions" "WARNING" ("Saved $good, could not get: " + ($bad -join ", ")) }
}

# ---------------------------------------------------------------------
#  1 Database
# ---------------------------------------------------------------------
function Backup-Database {
  $dir = Ensure-Dir (Join-Path $work "1-supabase-database")
  $pgDump = Join-Path $settings["PgBin"] "pg_dump.exe"
  $pgRestore = Join-Path $settings["PgBin"] "pg_restore.exe"
  if (-not (Test-Path -LiteralPath $pgDump)) { throw "pg_dump.exe is missing from $($settings["PgBin"]). Run 1-SET-UP-NIGHTLY-BACKUP.bat again." }
  $t = Get-DbTarget $keys $settings
  $dump = Join-Path $dir "gidc-database.backup"
  $excl = New-Object System.Collections.ArrayList
  $r = $null
  for ($try = 1; $try -le 10; $try++) {
    $a = (Pg-Conn $t) + @("-Fc", "-Z", "6", "-f", $dump) + @($excl)
    $r = Run-Exe -Exe $pgDump -Arguments $a -Env (Pg-Env $keys)
    if ($r.Code -eq 0) { break }
    # Supabase keeps a few of its own internal tables out of reach. When
    # one stops the copy, leave that one out and go again, and say so.
    $added = $false
    $m = [regex]::Match($r.Err, 'permission denied for schema (\S+)')
    if ($m.Success) { [void]$excl.Add("--exclude-schema=" + $m.Groups[1].Value.Trim('"')); $added = $true }
    if (-not $added) { $m = [regex]::Match($r.Err, 'Query was: LOCK TABLE (\S+) IN'); if ($m.Success) { [void]$excl.Add("--exclude-table=" + $m.Groups[1].Value); $added = $true } }
    if (-not $added) { $m = [regex]::Match($r.Err, 'Query was: COPY (\S+)'); if ($m.Success) { [void]$excl.Add("--exclude-table-data=" + $m.Groups[1].Value); $added = $true } }
    if (-not $added) { $m = [regex]::Match($r.Err, 'row-level security policy for table "?([^"\s]+)"?'); if ($m.Success) { [void]$excl.Add("--exclude-table-data=*." + $m.Groups[1].Value); $added = $true } }
    if (-not $added) { break }
    Write-Log ("    left out of the copy, Supabase does not allow reading it: " + $excl[$excl.Count - 1]) "Yellow"
  }
  if ($r.Code -ne 0) {
    $why = (($r.Err -split "`n") | Where-Object { $_.Trim() } | Select-Object -Last 6) -join " | "
    if ($why -match "password authentication failed") { $why = "The database password is wrong. Run 1-SET-UP-NIGHTLY-BACKUP.bat and type it again. ($why)" }
    Add-Result "Database" "FAILED" ("pg_dump stopped: " + $why); return
  }
  $size = (Get-Item -LiteralPath $dump).Length

  # Prove the copy is whole: read it back with pg_restore, count every
  # row in it, and compare with a live count taken straight after.
  $lst = Run-Exe -Exe $pgRestore -Arguments @("--list", $dump)
  if ($lst.Code -ne 0) { Add-Result "Database" "FAILED" "The copy was made but pg_restore cannot read it back."; return }
  $tablesWithData = @(($lst.Out -split "`n") | Where-Object { $_ -match ' TABLE DATA ' }).Count
  [void](Run-Exe -Exe $pgRestore -Arguments @("--schema-only", "-f", (Join-Path $dir "schema.sql"), $dump))
  $dataSql = Join-Path $dir "data-check.tmp.sql"
  $dr = Run-Exe -Exe $pgRestore -Arguments @("--data-only", "-f", $dataSql, $dump)
  if ($dr.Code -ne 0) { Add-Result "Database" "FAILED" "pg_restore could not turn the copy back into data."; return }
  $inBackup = Count-DumpRows $dataSql
  Remove-Item -LiteralPath $dataSql -Force -ErrorAction SilentlyContinue

  $liveSql = @"
select n.nspname || '.' || c.relname,
       (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', n.nspname, c.relname), false, true, '')))[1]::text
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where c.relkind = 'r' and n.nspname in ('public', 'auth', 'storage')
  and has_table_privilege(c.oid, 'select')
order by 1;
"@
  $live = Run-Psql $keys $settings $t $liveSql
  $lines = @(); $problems = @(); $liveRows = 0; $backupRows = 0; $tables = 0
  if ($live.Code -ne 0) {
    $problems += "could not count the live rows to compare"
  } else {
    foreach ($ln in ($live.Out -split "`n")) {
      $ln = $ln.Trim(); if (-not $ln) { continue }
      $p = $ln.Split("|"); if ($p.Count -lt 2) { continue }
      $name = $p[0]; $lc = [int64]$p[1]; $tables++
      $bc = $null; if ($inBackup.ContainsKey($name)) { $bc = [int64]$inBackup[$name] }
      $liveRows += $lc; if ($bc -ne $null) { $backupRows += $bc }
      $note = ""
      if ($bc -eq $null) {
        if ($lc -gt 0) { $note = "NOT IN BACKUP"; if (-not (($excl -join " ") -match [regex]::Escape($name.Split(".")[1]))) { $problems += $name } else { $note = "left out, Supabase does not allow reading it" } }
        $bcText = "0"
      } else {
        $bcText = [string]$bc
        $diff = [math]::Abs($lc - $bc)
        if ($diff -gt 0) { $note = "changed while the copy was made" }
        if ($diff -gt [math]::Max(5, [math]::Ceiling($lc * 0.02))) { $note = "DIFFERENT"; $problems += $name }
      }
      $lines += ("{0,-55} live {1,10}   in backup {2,10}   {3}" -f $name, $lc, $bcText, $note)
    }
  }
  Save-Text (Join-Path $dir "row-counts.txt") ("Rows in each table: live in Supabase, and inside this night's backup file.`r`n`r`n" + ($lines -join "`r`n") + "`r`n")
  if ($excl.Count -gt 0) { Save-Text (Join-Path $dir "left-out.txt") ("Supabase internal parts the database account is not allowed to read, so they are not in the copy:`r`n" + ($excl -join "`r`n") + "`r`n") }
  $detail = "{0:N1} MB, {1} tables with data, {2:N0} rows in the backup against {3:N0} live." -f ($size / 1MB), $tablesWithData, $backupRows, $liveRows
  if ($problems.Count -gt 0) { Add-Result "Database" "WARNING" ($detail + " Check row-counts.txt for: " + ($problems -join ", ")) }
  elseif ($tables -eq 0) { Add-Result "Database" "WARNING" ($detail + " Could not count the live tables to compare.") }
  else { Add-Result "Database" "OK" ($detail + " Every table checked against the live count.") }
}

# ---------------------------------------------------------------------
#  2 Storage files
# ---------------------------------------------------------------------
function Get-StorageHeaders {
  $r = Supa-Get $keys "/projects/$($script:ProjectRef)/api-keys?reveal=true"
  if (-not (Http-Ok $r)) { throw ("Supabase would not give the storage key (answer {0})." -f $r.Status) }
  $list = @(($r.Text | ConvertFrom-Json) | ForEach-Object { $_ })
  $tries = @()
  foreach ($k in $list) { if ([string]$k.type -eq "secret" -and [string]$k.api_key -like "sb_secret_*") { $tries += ,@{ apikey = [string]$k.api_key }; $tries += ,@{ apikey = [string]$k.api_key; Authorization = "Bearer " + [string]$k.api_key } } }
  foreach ($k in $list) { if ([string]$k.name -eq "service_role" -and [string]$k.api_key -like "eyJ*") { $tries += ,@{ apikey = [string]$k.api_key; Authorization = "Bearer " + [string]$k.api_key } } }
  foreach ($h in $tries) {
    $t = Invoke-Http -Url ($script:SupabaseUrl + "/storage/v1/bucket") -Headers $h
    if (Http-Ok $t) { return @{ Headers = $h; Buckets = $t.Text } }
  }
  $seen = @($list | ForEach-Object { "{0}/{1}/{2}" -f $_.name, $_.type, $(if ([string]$_.api_key -match '[^\x21-\x7e]|\*') { "hidden" } elseif ($_.api_key) { "given" } else { "empty" }) }) -join ", "
  throw ("Supabase Storage did not accept any of the project's secret keys (" + $tries.Count + " tried; keys seen: " + $seen + ").")
}

function Backup-StorageFiles {
  $dir = Ensure-Dir (Join-Path $work "2-supabase-files")
  $mirror = Ensure-Dir (Join-Path $script:BackupRoot "storage-files")
  $manifestFile = Join-Path $mirror "_file-list.txt"
  $t = Get-DbTarget $keys $settings
  $listFile = Join-Path $dir "storage-list.tmp"
  $sql = @"
select bucket_id || '|' || encode(convert_to(name, 'UTF8'), 'hex') || '|' || coalesce(metadata->>'size', '') || '|' ||
       coalesce(metadata->>'eTag', '') || '|' || coalesce(to_char(updated_at, 'YYYY-MM-DD HH24:MI:SS'), '')
from storage.objects where name is not null order by bucket_id, name;
"@
  $r = Run-Psql $keys $settings $t $sql $listFile
  if ($r.Code -ne 0) { Add-Result "Storage files" "FAILED" ("Could not list the Storage files: " + $r.Err.Trim()); return }
  $objects = New-Object System.Collections.ArrayList
  foreach ($ln in [IO.File]::ReadAllLines($listFile, [Text.Encoding]::UTF8)) {
    $p = $ln.Trim().Split("|"); if ($p.Count -lt 5) { continue }
    $name = Hex-ToText $p[1]
    if ($name.EndsWith("/.emptyFolderPlaceholder")) { continue }
    [void]$objects.Add([pscustomobject]@{ Bucket = $p[0]; Hex = $p[1]; Name = $name; Size = $p[2]; ETag = $p[3]; Updated = $p[4]
                                   Local = (Join-Path (Safe-Segment $p[0]) (Safe-RelPath $name)) })
  }
  Remove-Item -LiteralPath $listFile -Force -ErrorAction SilentlyContinue

  $auth = Get-StorageHeaders
  Save-Text (Join-Path $dir "buckets.json") $auth.Buckets

  $prev = @{}
  if (Test-Path -LiteralPath $manifestFile) {
    foreach ($ln in [IO.File]::ReadAllLines($manifestFile)) {
      $p = $ln.Split("|"); if ($p.Count -ge 5) { $prev[$p[0] + "|" + $p[1]] = [pscustomobject]@{ Size = $p[2]; ETag = $p[3]; Local = $p[4] } }
    }
  }
  $newManifest = New-Object System.Collections.ArrayList
  $seen = @{}
  $got = 0; $kept = 0; $changed = 0; $failed = @(); $bytes = [int64]0
  foreach ($o in $objects) {
    $key = $o.Bucket + "|" + $o.Hex
    $seen[$key] = $true
    $local = Join-Path $mirror $o.Local
    $old = $prev[$key]
    $have = Test-Path -LiteralPath $local
    if ($have -and $old -and $old.ETag -eq $o.ETag -and $old.Size -eq $o.Size -and
        ($o.Size -eq "" -or (Get-Item -LiteralPath $local).Length -eq [int64]$o.Size)) {
      $kept++; [void]$newManifest.Add("$key|$($o.Size)|$($o.ETag)|$($o.Local)"); continue
    }
    try {
      if ($have) {
        # Changed in Supabase: keep tonight's old copy in the dated folder.
        $keepAt = Join-Path (Join-Path $dir "changed-files-old-copies") $o.Local
        Ensure-Dir (Split-Path -Parent $keepAt) | Out-Null
        Move-Item -LiteralPath $local -Destination $keepAt -Force
        $changed++
      }
      $url = $script:SupabaseUrl + "/storage/v1/object/" + [Uri]::EscapeDataString($o.Bucket) + "/" + (Encode-StoragePath $o.Name)
      $part = $local + ".part"
      $d = Invoke-Http -Url $url -Headers $auth.Headers -OutFile $part -TimeoutSec 600
      if (-not (Http-Ok $d)) { throw ("answer " + $d.Status) }
      Move-Item -LiteralPath $part -Destination $local -Force
      $got++; $bytes += (Get-Item -LiteralPath $local).Length
      [void]$newManifest.Add("$key|$($o.Size)|$($o.ETag)|$($o.Local)")
    } catch {
      $failed += ("{0}/{1} ({2})" -f $o.Bucket, $o.Name, $_.Exception.Message)
      Remove-Item -LiteralPath ($local + ".part") -Force -ErrorAction SilentlyContinue
    }
  }
  # Deleted in Supabase: move the copy into tonight's folder, so it is
  # kept for 30 more days and then goes with that folder.
  $deleted = 0
  foreach ($k in $prev.Keys) {
    if ($seen.ContainsKey($k)) { continue }
    $src = Join-Path $mirror $prev[$k].Local
    if (Test-Path -LiteralPath $src) {
      try {
        $dst = Join-Path (Join-Path $dir "deleted-files") $prev[$k].Local
        Ensure-Dir (Split-Path -Parent $dst) | Out-Null
        Move-Item -LiteralPath $src -Destination $dst -Force
        $deleted++
      } catch { }
    }
  }
  [IO.File]::WriteAllLines($manifestFile, [string[]]$newManifest)

  # Check: every file Supabase lists is on this server at the right size.
  $missing = 0; $totalBytes = [int64]0
  $listOut = New-Object System.Collections.ArrayList
  [void]$listOut.Add("Every file in Supabase Storage tonight. The files are in C:\GIDC\backups\storage-files\<bucket>.")
  [void]$listOut.Add("")
  foreach ($o in $objects) {
    $local = Join-Path $mirror $o.Local
    $okFile = $false
    if (Test-Path -LiteralPath $local) {
      $len = (Get-Item -LiteralPath $local).Length; $totalBytes += $len
      $okFile = ($o.Size -eq "" -or $len -eq [int64]$o.Size)
    }
    if (-not $okFile) { $missing++ }
    [void]$listOut.Add(("{0}  {1}/{2}  {3} bytes  {4}" -f ($(if ($okFile) { "OK     " } else { "MISSING" })), $o.Bucket, $o.Name, $o.Size, $o.Updated))
  }
  Save-Text (Join-Path $dir "file-list.txt") (($listOut -join "`r`n") + "`r`n")
  if ($failed.Count -gt 0) { Save-Text (Join-Path $dir "files-that-failed.txt") (($failed -join "`r`n") + "`r`n") }

  $detail = "{0} files ({1:N1} MB) all on this server. {2} new tonight, {3} unchanged, {4} changed (old copy kept), {5} deleted in Supabase (copy kept)." -f $objects.Count, ($totalBytes / 1MB), ($got - $changed), $kept, $changed, $deleted
  if ($missing -eq 0) { Add-Result "Storage files" "OK" $detail }
  elseif ($missing -le [math]::Max(3, [math]::Ceiling($objects.Count * 0.01))) { Add-Result "Storage files" "WARNING" ("$missing of $($objects.Count) files could not be fetched tonight, see files-that-failed.txt. Tomorrow tries again.") }
  else { Add-Result "Storage files" "FAILED" ("$missing of $($objects.Count) files could not be fetched, see files-that-failed.txt.") }
}

# ---------------------------------------------------------------------
#  5 Cloudflare
# ---------------------------------------------------------------------
function Cf-Get([string]$path) {
  return Invoke-Http -Url ($script:CfApi + $path) -Headers @{ Authorization = "Bearer " + $keys["CloudflareToken"] }
}

function Cf-List([string]$path) {
  # Reads every page of a Cloudflare list.
  $all = @(); $page = 1
  while ($page -le 50) {
    $sep = "?"; if ($path.Contains("?")) { $sep = "&" }
    # Pages lists refuse per_page (400), so they get the default page size
    $pp = if ($path -match '/pages/projects$') { "" } else { "&per_page=50" }
    $r = Cf-Get ("{0}{1}page={2}{3}" -f $path, $sep, $page, $pp)
    if (-not (Http-Ok $r)) {
      if ($page -eq 1) { return [pscustomobject]@{ Ok = $false; Status = $r.Status; Items = @() } }
      break
    }
    $j = $r.Text | ConvertFrom-Json
    $items = @($j.result)
    $all += $items
    $tp = 1
    if ($j.result_info -and $j.result_info.total_pages) { $tp = [int]$j.result_info.total_pages }
    if ($items.Count -eq 0 -or $page -ge $tp) { break }
    $page++
  }
  return [pscustomobject]@{ Ok = $true; Status = 200; Items = $all }
}

function Save-CfList([string]$file, $res) {
  Save-Text $file ((Hide-Secrets @($res.Items)) | ConvertTo-Json -Depth 30)
}

function Get-SeedNames([string]$domain) {
  $names = @()
  $known = Join-Path $script:AppDir "cloudflare-latest-known"
  if (-not (Test-Path -LiteralPath $known)) { return $names }
  foreach ($s in @($settings["SiteSeeds"])) {
    if ([string]$s.domain -ne $domain) { continue }
    foreach ($z in (Get-ChildItem -LiteralPath $known -Filter "*.zip" | Where-Object { $_.Name -like ("*" + $s.match + "*") })) {
      try {
        $zip = [IO.Compression.ZipFile]::OpenRead($z.FullName)
        try { foreach ($e in $zip.Entries) { if ($e.Name) { $names += ($e.FullName -replace '\\', '/') } } } finally { $zip.Dispose() }
      } catch { }
    }
  }
  return $names
}

function Resolve-SitePath([string]$base, [string]$ref) {
  $ref = ($ref -split '[?#]')[0]
  try { $ref = [Uri]::UnescapeDataString($ref) } catch { }
  if ($ref.StartsWith("/")) { $parts = @() } else {
    $parts = @(); $bd = $base
    if ($bd.Contains("/")) { $parts = @($bd.Substring(0, $bd.LastIndexOf("/")).Split("/")) }
  }
  foreach ($seg in $ref.Split("/")) {
    if ($seg -eq "" -or $seg -eq ".") { continue }
    if ($seg -eq "..") { if ($parts.Count -gt 0) { $parts = @($parts | Select-Object -First ($parts.Count - 1)) }; continue }
    $parts += $seg
  }
  return (@($parts | Where-Object { $_ -ne "" }) -join "/")
}

function Crawl-Site([string]$domain, [string]$outDir, [hashtable]$extraHeaders) {
  $listDir = Ensure-Dir (Join-Path $script:BackupRoot "cloudflare-site-file-lists")
  $listFile = Join-Path $listDir ($domain + ".txt")
  $queue = New-Object System.Collections.Queue
  $queued = @{}
  $add = {
    param($p)
    $k = $p.ToLowerInvariant()
    if (-not $queued.ContainsKey($k)) { $queued[$k] = $true; $queue.Enqueue($p) }
  }
  & $add ""
  foreach ($n in (Get-SeedNames $domain)) { & $add $n }
  if (Test-Path -LiteralPath $listFile) { foreach ($n in [IO.File]::ReadAllLines($listFile)) { if ($n) { & $add $n } } }
  $refRx = New-Object regex '(?<![A-Za-z0-9_\-./:%])((?:\.{1,2}/|/)?(?:[A-Za-z0-9_\-%]+/)*[A-Za-z0-9_\-%.]*[A-Za-z0-9_\-%]\.(?:html?|m?js|css|png|jpe?g|gif|svg|webp|ico|pdf|json|webmanifest|txt|xml|woff2?|ttf|otf|mp4|webm|csv|xlsx|docx))(?=[?#''"`)\s,;\]]|$)', 'IgnoreCase'
  $rootBytes = $null; $saved = 0; $bytes = [int64]0; $found = New-Object System.Collections.ArrayList; $tries = 0
  while ($queue.Count -gt 0 -and $tries -lt 5000) {
    $p = [string]$queue.Dequeue(); $tries++
    if ($p -match '(^|/)_(headers|redirects|routes\.json)$') { continue }
    $url = "https://$domain/" + (Encode-StoragePath $p)
    $r = Invoke-Http -Url $url -Headers $extraHeaders -TimeoutSec 120
    # Cloudflare Pages sends page.html to page with a 308, which Windows
    # PowerShell 5.1 does not follow by itself.
    $hops = 0
    while (($r.Status -eq 301 -or $r.Status -eq 302 -or $r.Status -eq 307 -or $r.Status -eq 308) -and $r.Location -and $hops -lt 4) {
      $next = New-Object Uri((New-Object Uri($r.FinalUrl)), $r.Location)
      $r = Invoke-Http -Url $next.AbsoluteUri -Headers $extraHeaders -TimeoutSec 120
      $hops++
    }
    $finalHost = ""; try { $finalHost = ([Uri]$r.FinalUrl).Host } catch { }
    if ($p -eq "") {
      if ($finalHost -and $finalHost -ne $domain -and $finalHost -notlike "*.$domain") {
        return [pscustomobject]@{ Blocked = $true; Saved = 0; Bytes = 0; Why = "the site sends visitors to $finalHost to sign in" }
      }
      if (-not (Http-Ok $r)) { return [pscustomobject]@{ Blocked = $true; Saved = 0; Bytes = 0; Why = "the site answered $($r.Status)" } }
      $rootBytes = $r.Bytes
    }
    if (-not (Http-Ok $r) -or $null -eq $r.Bytes) { continue }
    if ($finalHost -and $finalHost -ne $domain -and $finalHost -notlike "*.$domain") { continue }
    $ext = [IO.Path]::GetExtension($p).ToLowerInvariant()
    $isHtml = ($r.ContentType -match "text/html")
    # Cloudflare Pages answers an unknown address with the home page, so
    # that answer for anything that is not a page means "not there".
    if ($p -ne "" -and $isHtml -and $ext -ne ".html" -and $ext -ne ".htm") { continue }
    if ($p -ne "" -and $p -ne "index.html" -and $isHtml -and $null -ne $rootBytes -and $r.Bytes.Length -eq $rootBytes.Length -and
        [Convert]::ToBase64String($r.Bytes) -eq [Convert]::ToBase64String($rootBytes)) { continue }
    $rel = $p; if ($rel -eq "" ) { $rel = "index.html" } elseif ($rel.EndsWith("/")) { $rel = $rel + "index.html" }
    $out = Join-Path $outDir (Safe-RelPath $rel)
    Ensure-Dir (Split-Path -Parent $out) | Out-Null
    [IO.File]::WriteAllBytes($out, $r.Bytes)
    $saved++; $bytes += $r.Bytes.Length
    if ($p -ne "") { [void]$found.Add($p) }
    if (($isHtml -or $r.ContentType -match "javascript|css|json|xml|text/plain|manifest" -or $ext -match '^\.(js|mjs|css|json|webmanifest|html?)$') -and $r.Bytes.Length -lt 20MB) {
      $text = [Text.Encoding]::UTF8.GetString($r.Bytes)
      foreach ($m in $refRx.Matches($text)) {
        $np = Resolve-SitePath $rel $m.Groups[1].Value
        if ($np) { & $add $np }
      }
    }
  }
  [IO.File]::WriteAllLines($listFile, [string[]]@($found | Sort-Object -Unique))
  return [pscustomobject]@{ Blocked = $false; Saved = $saved; Bytes = $bytes; Why = "" }
}

function Backup-Cloudflare {
  $dir = Ensure-Dir (Join-Path $work "5-cloudflare")
  $domains = New-Object System.Collections.ArrayList
  $liveCommits = New-Object System.Collections.ArrayList
  foreach ($s in @($settings["SiteSeeds"])) { if (-not $domains.Contains([string]$s.domain)) { [void]$domains.Add([string]$s.domain) } }

  if (-not $keys["CloudflareToken"]) {
    Add-Result "Cloudflare setup" "WARNING" "No Cloudflare token saved, so the Cloudflare settings were not copied. The live site files still were."
  } else {
    $setDir = Ensure-Dir (Join-Path $dir "cloudflare-settings")
    $bad = @(); $saved = 0
    $acc = Cf-List "/accounts"
    if (-not $acc.Ok) {
      Add-Result "Cloudflare setup" "WARNING" ("Cloudflare refused the token (answer {0}). Make a new one and run setup again." -f $acc.Status)
    } else {
      foreach ($a in $acc.Items) {
        $aid = [string]$a.id
        $adir = Ensure-Dir (Join-Path $setDir ("account " + (Safe-Segment ([string]$a.name))))
        $pp = Cf-List "/accounts/$aid/pages/projects"
        if ($pp.Ok) {
          Save-CfList (Join-Path $adir "pages-projects.json") $pp; $saved++
          foreach ($proj in $pp.Items) {
            $pn = [string]$proj.name
            $d = Cf-Get "/accounts/$aid/pages/projects/$pn/deployments?per_page=10"
            if (Http-Ok $d) { Save-JsonHidden (Join-Path $adir ("pages-deployments " + (Safe-Segment $pn) + ".json")) $d.Text; $saved++ }
            if (Http-Ok $d) {
              try {
                $dd = ($d.Text | ConvertFrom-Json).result | Where-Object { $_.environment -eq "production" } | Select-Object -First 1
                if ($dd -and $dd.deployment_trigger.metadata.commit_hash) { [void]$liveCommits.Add("Pages $pn : GitHub commit " + [string]$dd.deployment_trigger.metadata.commit_hash) }
              } catch { }
            }
            foreach ($dom in @($proj.domains)) {
              $dn = [string]$dom
              if ($dn -and $dn -notlike "*.pages.dev" -and -not $domains.Contains($dn)) { [void]$domains.Add($dn) }
            }
          }
        } else { $bad += "Pages ($($pp.Status))" }
        $ws = Cf-List "/accounts/$aid/workers/scripts"
        if ($ws.Ok) {
          Save-CfList (Join-Path $adir "workers.json") $ws; $saved++
          foreach ($w in $ws.Items) {
            $wn = [string]$w.id
            $c = Invoke-Http -Url ($script:CfApi + "/accounts/$aid/workers/scripts/$wn/content/v2") -Headers @{ Authorization = "Bearer " + $keys["CloudflareToken"] }
            if (Http-Ok $c) { Save-Text (Join-Path $adir ("worker " + (Safe-Segment $wn) + ".js")) $c.Text; $saved++ }
            # The sites are Workers with static assets (measurement, tools, dealers). Keep each one's
            # settings and its deployments: the newest deployment's version tag is the GitHub commit
            # that is live, which the install Action records on every install.
            $st = Cf-Get "/accounts/$aid/workers/scripts/$wn/settings"
            if (Http-Ok $st) { Save-JsonHidden (Join-Path $adir ("worker settings " + (Safe-Segment $wn) + ".json")) $st.Text; $saved++ }
            $dp = Cf-Get "/accounts/$aid/workers/scripts/$wn/deployments"
            if (Http-Ok $dp) {
              Save-JsonHidden (Join-Path $adir ("worker deployments " + (Safe-Segment $wn) + ".json")) $dp.Text; $saved++
              try {
                $vid = [string](($dp.Text | ConvertFrom-Json).result.deployments[0].versions[0].version_id)
                if ($vid) {
                  $v = Cf-Get "/accounts/$aid/workers/scripts/$wn/versions/$vid"
                  if (Http-Ok $v) {
                    $tag = [string](($v.Text | ConvertFrom-Json).result.annotations.'workers/tag')
                    if ($tag) { [void]$liveCommits.Add("Worker $wn : GitHub commit $tag") }
                  }
                }
              } catch { }
            }
          }
          # Custom domains of the Workers (measurement.gidc.ca, tools.gidc.ca, dealers.gidc.ca),
          # so their live files are copied below like the Pages sites.
          $wd = Cf-List "/accounts/$aid/workers/domains"
          if ($wd.Ok) {
            Save-CfList (Join-Path $adir "workers-domains.json") $wd; $saved++
            foreach ($x in $wd.Items) {
              $dn = [string]$x.hostname
              if ($dn -and -not $domains.Contains($dn)) { [void]$domains.Add($dn) }
              if ($dn) { [void]$liveCommits.Add("  $dn is served by Worker " + [string]$x.service) }
            }
          } else { $bad += "Workers domains ($($wd.Status))" }
        } else { $bad += "Workers ($($ws.Status))" }
        foreach ($x in @(@("access/apps", "access-applications.json"), @("access/policies", "access-policies.json"),
                         @("access/groups", "access-groups.json"), @("access/service_tokens", "access-service-token-names.json"))) {
          $res = Cf-List "/accounts/$aid/$($x[0])"
          if ($res.Ok) { Save-CfList (Join-Path $adir $x[1]) $res; $saved++ }
          # Access groups are optional (none are used); the install token cannot read them
          elseif ($x[0] -ne "access/groups" -or $res.Status -ne 403) { $bad += "$($x[0]) ($($res.Status))" }
        }
      }
      $zones = Cf-List "/zones"
      if ($zones.Ok) {
        Save-CfList (Join-Path $setDir "zones.json") $zones; $saved++
        foreach ($z in $zones.Items) {
          $zid = [string]$z.id; $zn = Safe-Segment ([string]$z.name)
          $zdir = Ensure-Dir (Join-Path $setDir ("domain " + $zn))
          $ex = Cf-Get "/zones/$zid/dns_records/export"
          $dr = Cf-List "/zones/$zid/dns_records"
          if ($dr.Ok) { Save-CfList (Join-Path $zdir "dns-records.json") $dr; $saved++ }
          # The export file is a nicety: when the full record list was saved, a
          # refused export is not a problem (15 Dec 2026: the token may only list).
          if (Http-Ok $ex) { Save-Text (Join-Path $zdir "dns-records-bind-file.txt") $ex.Text; $saved++ }
          elseif (-not $dr.Ok) { $bad += "DNS $zn ($($ex.Status))" }
          $rs = Cf-Get "/zones/$zid/rulesets"
          if (Http-Ok $rs) { Save-JsonHidden (Join-Path $zdir "rules.json") $rs.Text; $saved++ }
          $pr = Cf-Get "/zones/$zid/pagerules"
          if (Http-Ok $pr) { Save-JsonHidden (Join-Path $zdir "page-rules.json") $pr.Text; $saved++ }
        }
      } else { $bad += "domains ($($zones.Status))" }
      if ($liveCommits.Count -gt 0) {
        Save-Text (Join-Path $dir "LIVE-COMMITS.txt") ("Which GitHub commit each live site was installed from (github.com/andrewgrinyer/GIDC-Utilities).`r`nThe exact source of every site is that commit; the copies in live-site-files are what the sites served tonight.`r`n`r`n" + ($liveCommits -join "`r`n") + "`r`n")
        $saved++
      }
      if ($bad.Count -eq 0) { Add-Result "Cloudflare setup" "OK" "$saved settings files saved (Pages projects, Workers and their domains, live commits, DNS records, Access rules)." }
      else { Add-Result "Cloudflare setup" "WARNING" ("$saved saved. The token is not allowed to read: " + ($bad -join ", ")) }
    }
  }

  if ($SkipSites) { return }
  $sitesDir = Ensure-Dir (Join-Path $dir "live-site-files")
  $extra = @{}
  if ($keys["CfAccessId"] -and $keys["CfAccessSecret"]) { $extra = @{ "CF-Access-Client-Id" = $keys["CfAccessId"]; "CF-Access-Client-Secret" = $keys["CfAccessSecret"] } }
  foreach ($dn in $domains) {
    try {
      $res = Crawl-Site $dn (Join-Path $sitesDir $dn) $extra
      if ($res.Blocked) {
        Add-Result "Site $dn" "WARNING" ("Not copied: " + $res.Why + ". The newest known zip for it is in C:\GIDC\backup\cloudflare-latest-known.")
      } else {
        Add-Result "Site $dn" "OK" ("{0} files ({1:N1} MB) copied from the live site." -f $res.Saved, ($res.Bytes / 1MB))
      }
    } catch { Add-Result "Site $dn" "WARNING" ("Copy stopped: " + $_.Exception.Message) }
  }
}

# ---------------------------------------------------------------------
#  6 Resend
# ---------------------------------------------------------------------
function Resend-Get([string]$path) {
  Start-Sleep -Milliseconds 600   # Resend allows two calls a second
  return Invoke-Http -Url ($script:ResendApi + $path) -Headers @{ Authorization = "Bearer " + $keys["ResendKey"] }
}

$script:VerifiedDomain = ""
function Backup-Resend {
  if (-not $keys["ResendKey"]) { Add-Result "Resend" "WARNING" "No Resend key saved, so Resend was not copied."; return }
  $dir = Ensure-Dir (Join-Path $work "6-resend")
  $saved = 0; $bad = @()
  $r = Resend-Get "/domains"
  if (-not (Http-Ok $r)) {
    $why = "answer $($r.Status)"; if ($r.Status -eq 401 -or $r.Status -eq 403) { $why = "the key is not allowed. It needs Full access" }
    Add-Result "Resend" "WARNING" ("Resend would not list the domains: $why."); return
  }
  Save-JsonHidden (Join-Path $dir "domains.json") $r.Text; $saved++
  foreach ($d in @(($r.Text | ConvertFrom-Json).data)) {
    $x = Resend-Get ("/domains/" + $d.id)
    if (Http-Ok $x) { Save-JsonHidden (Join-Path $dir ("domain " + (Safe-Segment ([string]$d.name)) + " with DNS records.json")) $x.Text; $saved++ }
    if (-not $script:VerifiedDomain -and [string]$d.status -eq "verified") { $script:VerifiedDomain = [string]$d.name }
  }
  $x = Resend-Get "/api-keys"
  if (Http-Ok $x) {
    $names = @(($x.Text | ConvertFrom-Json).data) | ForEach-Object { "{0}  (made {1})" -f $_.name, $_.created_at }
    Save-Text (Join-Path $dir "api-key-names.txt") ("Resend API keys (names only):`r`n" + ($names -join "`r`n") + "`r`n"); $saved++
  } else { $bad += "API key names" }
  foreach ($kind in @("templates", "audiences", "broadcasts", "webhooks", "segments", "topics", "contact-properties")) {
    $x = Resend-Get ("/" + $kind + "?limit=100")
    if (-not (Http-Ok $x)) { if ($x.Status -ne 404 -and $x.Status -ne 405) { $bad += $kind }; continue }
    Save-JsonHidden (Join-Path $dir ($kind + ".json")) $x.Text; $saved++
    if ($kind -eq "templates" -or $kind -eq "audiences" -or $kind -eq "broadcasts") {
      $sub = Ensure-Dir (Join-Path $dir $kind)
      foreach ($it in @(($x.Text | ConvertFrom-Json).data)) {
        if (-not $it.id) { continue }
        $label = Safe-Segment ([string]$(if ($it.name) { $it.name } else { $it.id }))
        $y = Resend-Get ("/" + $kind + "/" + $it.id)
        if (Http-Ok $y) { Save-JsonHidden (Join-Path $sub ($label + ".json")) $y.Text; $saved++ }
        if ($kind -eq "audiences") {
          $c = Resend-Get ("/audiences/" + $it.id + "/contacts")
          if (Http-Ok $c) { Save-JsonHidden (Join-Path $sub ($label + " contacts.json")) $c.Text; $saved++ }
        }
      }
    }
  }
  if ($bad.Count -eq 0) { Add-Result "Resend" "OK" "$saved files saved (domains and their DNS records, templates, audiences, webhooks, key names)." }
  else { Add-Result "Resend" "WARNING" ("$saved saved; Resend would not give: " + ($bad -join ", ")) }
}

# ---------------------------------------------------------------------
#  Run every part. One part failing never stops the others.
# ---------------------------------------------------------------------
$parts = @(
  @{ Name = "Supabase settings"; Run = { Backup-SupabaseSettings } },
  @{ Name = "Database";          Run = { Backup-Database } },
  @{ Name = "Storage files";     Run = { if ($SkipFiles) { Add-Result "Storage files" "WARNING" "Skipped this run." } else { Backup-StorageFiles } } },
  @{ Name = "Edge functions";    Run = { Backup-EdgeFunctions } },
  @{ Name = "Cloudflare";        Run = { Backup-Cloudflare } },
  @{ Name = "Resend";            Run = { Backup-Resend } }
)
if (@($results | Where-Object { $_.State -eq "FAILED" }).Count -eq 0) {
  foreach ($p in $parts) {
    Write-Log ("Backing up: " + $p.Name) "Cyan"
    try { & $p.Run } catch { Add-Result $p.Name "FAILED" $_.Exception.Message }
  }
}

# ---------------------------------------------------------------------
#  Report, rename the folder, tidy up old nights
# ---------------------------------------------------------------------
$failedCount = @($results | Where-Object { $_.State -eq "FAILED" }).Count
$warnCount = @($results | Where-Object { $_.State -eq "WARNING" }).Count
$overall = "GOOD"
if ($failedCount -gt 0) { $overall = "FAILED" } elseif ($warnCount -gt 0) { $overall = "GOOD WITH WARNINGS" }
$mins = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)
$rep = New-Object System.Collections.ArrayList
[void]$rep.Add("GIDC NIGHTLY BACKUP: $overall")
[void]$rep.Add(("Started {0}, took {1} minutes, on {2}." -f $started.ToString("dddd d MMMM yyyy h:mm tt"), $mins, $env:COMPUTERNAME))
[void]$rep.Add("Folder: $finalDir")
[void]$rep.Add("")
foreach ($x in $results) { [void]$rep.Add(("{0,-28} {1,-8} {2}" -f $x.Part, $x.State, $x.Detail)) }
[void]$rep.Add("")
[void]$rep.Add("How to put things back: RESTORE-STEPS.txt in C:\GIDC\backup.")
$repText = ($rep -join "`r`n") + "`r`n"
Save-Text (Join-Path $work "BACKUP-REPORT.txt") $repText

try { Rename-Item -LiteralPath $work -NewName (Split-Path -Leaf $finalDir) } catch { $finalDir = $work }
Save-Text (Join-Path $script:BackupRoot "LAST-BACKUP-RESULT.txt") $repText
Write-Log ("Backup " + $overall + ". Report: " + (Join-Path $finalDir "BACKUP-REPORT.txt")) $(if ($failedCount -gt 0) { "Red" } elseif ($warnCount -gt 0) { "Yellow" } else { "Green" })

# Keep the newest nights. Only after a good night, so a run of failures
# never eats the copies that still work.
if ($failedCount -eq 0) {
  $keep = [int]$settings["KeepDays"]
  $nights = @(Get-ChildItem -LiteralPath $script:BackupRoot -Directory | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}(_\d{4})?$' } | Sort-Object Name -Descending)
  $cut = (Get-Date).Date.AddDays(-$keep)
  for ($i = $keep; $i -lt $nights.Count; $i++) {
    $d = [datetime]::ParseExact($nights[$i].Name.Substring(0, 10), "yyyy-MM-dd", $null)
    if ($d -lt $cut) { Write-Log ("Removing old backup " + $nights[$i].Name); Remove-Item -LiteralPath $nights[$i].FullName -Recurse -Force -ErrorAction SilentlyContinue }
  }
  Get-ChildItem -LiteralPath $script:BackupRoot -Directory | Where-Object { $_.Name -like "*-INCOMPLETE" -and $_.LastWriteTime -lt (Get-Date).AddDays(-3) } |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
}

$free = $null
try { $free = (Get-PSDrive -Name ($script:BackupRoot.Substring(0, 1))).Free } catch { }
if ($free -ne $null -and $free -lt 5GB) { Write-Log ("Only {0:N1} GB free on the backup drive." -f ($free / 1GB)) "Yellow"; $repText += ("`r`nOnly {0:N1} GB free on the backup drive.`r`n" -f ($free / 1GB)) }

# Email a warning when a night is not clean.
$to = [string]$settings["AlertEmail"]
if (($failedCount -gt 0 -or $warnCount -gt 0 -or ($free -ne $null -and $free -lt 5GB)) -and $to -and $keys["ResendKey"]) {
  $dom = $script:VerifiedDomain; if (-not $dom) { $dom = [string]$settings["AlertFromDomain"] }
  if ($dom) {
    $body = @{ from = "GIDC Backup <backup@$dom>"; to = @($to); subject = "GIDC nightly backup: $overall"; text = $repText } | ConvertTo-Json -Depth 4
    $e = Invoke-Http -Method POST -Url ($script:ResendApi + "/emails") -Headers @{ Authorization = "Bearer " + $keys["ResendKey"] } -Body $body
    if (Http-Ok $e) { Write-Log "Warning email sent to $to." } else { Write-Log ("Could not send the warning email (answer {0})." -f $e.Status) "Yellow" }
  }
}

if ($failedCount -gt 0) { exit 1 } else { exit 0 }
