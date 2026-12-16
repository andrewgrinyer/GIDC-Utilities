# =====================================================================
#  GIDC nightly backup, shared pieces
#
#  Loaded by gidc-backup.ps1, gidc-backup-setup.ps1 and
#  gidc-backup-restore.ps1. Written for Windows PowerShell 5.1, the one
#  that comes with Windows Server, so nothing newer is used here.
#
#  Keys are kept in C:\GIDC\backup\keys.dat, encrypted by Windows (DPAPI,
#  machine scope) and readable only by administrators and the account the
#  task runs as. They are never written anywhere in plain text and never
#  printed or logged.
# =====================================================================

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$script:ProjectRef  = "baakegbtuygtldksmant"
$script:SupabaseUrl = "https://$($script:ProjectRef).supabase.co"
$script:MgmtApi     = "https://api.supabase.com/v1"
$script:CfApi       = "https://api.cloudflare.com/client/v4"
$script:ResendApi   = "https://api.resend.com"
$script:AppDir        = "C:\GIDC\backup"
$script:BackupRoot  = "C:\GIDC\backups"
$script:LogDir      = "C:\GIDC\logs"
$script:KeysFile    = Join-Path $script:AppDir "keys.dat"
$script:SettingsFile= Join-Path $script:AppDir "settings.json"
$script:Entropy     = [Text.Encoding]::UTF8.GetBytes("GIDC nightly backup keys")
$script:Utf8NoBom   = New-Object System.Text.UTF8Encoding($false)
$script:LogFile     = $null

function Write-Log([string]$text, [string]$colour = "Gray") {
  $line = "{0}  {1}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"), $text
  Write-Host $text -ForegroundColor $colour
  if ($script:LogFile) {
    try { [IO.File]::AppendAllText($script:LogFile, $line + "`r`n", $script:Utf8NoBom) } catch { }
  }
}

function Save-Text([string]$path, [string]$text) {
  $dir = Split-Path -Parent $path
  if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  [IO.File]::WriteAllText($path, $text, $script:Utf8NoBom)
}

function Ensure-Dir([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { New-Item -ItemType Directory -Path $path -Force | Out-Null }
  return $path
}

# ---------------------------------------------------------------------
#  Keys and settings
# ---------------------------------------------------------------------
function Load-Keys {
  $keys = @{}
  if (Test-Path -LiteralPath $script:KeysFile) {
    $enc = [IO.File]::ReadAllBytes($script:KeysFile)
    $raw = [Security.Cryptography.ProtectedData]::Unprotect($enc, $script:Entropy,
             [Security.Cryptography.DataProtectionScope]::LocalMachine)
    $obj = [Text.Encoding]::UTF8.GetString($raw) | ConvertFrom-Json
    foreach ($p in $obj.PSObject.Properties) { $keys[$p.Name] = [string]$p.Value }
  }
  return $keys
}

function Save-Keys([hashtable]$keys) {
  Ensure-Dir $script:AppDir | Out-Null
  $json = New-Object PSObject
  foreach ($k in $keys.Keys) { $json | Add-Member -NotePropertyName $k -NotePropertyValue ([string]$keys[$k]) }
  $raw = [Text.Encoding]::UTF8.GetBytes(($json | ConvertTo-Json -Compress))
  $enc = [Security.Cryptography.ProtectedData]::Protect($raw, $script:Entropy,
           [Security.Cryptography.DataProtectionScope]::LocalMachine)
  [IO.File]::WriteAllBytes($script:KeysFile, $enc)
}

function Load-Settings {
  $s = @{}
  if (Test-Path -LiteralPath $script:SettingsFile) {
    $obj = [IO.File]::ReadAllText($script:SettingsFile) | ConvertFrom-Json
    foreach ($p in $obj.PSObject.Properties) { $s[$p.Name] = $p.Value }
  }
  if (-not $s.ContainsKey("KeepDays"))    { $s["KeepDays"] = 30 }
  if (-not $s.ContainsKey("AlertEmail"))  { $s["AlertEmail"] = "" }
  if (-not $s.ContainsKey("PgBin"))       { $s["PgBin"] = (Join-Path $script:AppDir "pgsql\bin") }
  if (-not $s.ContainsKey("SiteSeeds")) {
    # Which known Cloudflare zip goes with which site. The zip's file list
    # tells the nightly copy every file name to ask the live site for,
    # including pictures the page only names in code.
    $s["SiteSeeds"] = @(
      @{ match = "measurement-app"; domain = "measurement.gidc.ca" },
      @{ match = "dealer-portal";   domain = "dealers.gidc.ca" },
      @{ match = "tools-site";      domain = "tools.gidc.ca" },
      @{ match = "final-measure";   domain = "finalmeasure.gidc.ca" },
      @{ match = "gidc-ca-page";    domain = "gidc.ca" }
    )
  }
  return $s
}

function Save-Settings([hashtable]$s) {
  Ensure-Dir $script:AppDir | Out-Null
  $obj = New-Object PSObject
  foreach ($k in $s.Keys) { $obj | Add-Member -NotePropertyName $k -NotePropertyValue $s[$k] }
  Save-Text $script:SettingsFile ($obj | ConvertTo-Json -Depth 6)
}

# ---------------------------------------------------------------------
#  HTTP. HttpWebRequest is used directly so that an error page still
#  comes back with its status and text instead of throwing, and so that
#  big files stream straight to disk.
# ---------------------------------------------------------------------
function Invoke-Http {
  param(
    [string]$Method = "GET",
    [string]$Url,
    [hashtable]$Headers = @{},
    [string]$Body = $null,
    [string]$ContentType = "application/json",
    [byte[]]$BodyBytes = $null,
    [string]$OutFile = $null,
    [int]$TimeoutSec = 120,
    [switch]$NoRedirect
  )
  $req = [Net.HttpWebRequest]::Create($Url)
  $req.Method = $Method
  $req.Timeout = $TimeoutSec * 1000
  $req.ReadWriteTimeout = $TimeoutSec * 1000
  $req.UserAgent = "GIDC nightly backup"
  $req.AllowAutoRedirect = -not $NoRedirect
  $req.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
  foreach ($k in $Headers.Keys) {
    if ($k -eq "Accept") { $req.Accept = $Headers[$k] }
    elseif ($k -eq "Content-Type") { $ContentType = $Headers[$k] }
    else { $req.Headers[$k] = $Headers[$k] }
  }
  if ($Body) { $BodyBytes = [Text.Encoding]::UTF8.GetBytes($Body) }
  if ($null -ne $BodyBytes) {
    $req.ContentType = $ContentType
    $req.ContentLength = $BodyBytes.Length
    $rs = $req.GetRequestStream(); $rs.Write($BodyBytes, 0, $BodyBytes.Length); $rs.Close()
  }
  $resp = $null
  try { $resp = $req.GetResponse() }
  catch [Net.WebException] {
    $resp = $_.Exception.Response
    if (-not $resp) {
      return [pscustomobject]@{ Status = 0; Text = $_.Exception.Message; ContentType = ""; FinalUrl = $Url; Bytes = $null; Location = "" }
    }
  }
  $status = [int]$resp.StatusCode
  $ctype  = [string]$resp.ContentType
  $final  = [string]$resp.ResponseUri
  $loc    = [string]$resp.Headers["Location"]
  $stream = $resp.GetResponseStream()
  $text = $null; $bytes = $null
  try {
    if ($OutFile -and $status -ge 200 -and $status -lt 300) {
      $dir = Split-Path -Parent $OutFile
      if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
      $fs = [IO.File]::Create($OutFile)
      try { $stream.CopyTo($fs) } finally { $fs.Close() }
    } else {
      $ms = New-Object IO.MemoryStream
      $stream.CopyTo($ms)
      $bytes = $ms.ToArray()
      $text = [Text.Encoding]::UTF8.GetString($bytes)
    }
  } finally { $stream.Close(); $resp.Close() }
  return [pscustomobject]@{ Status = $status; Text = $text; ContentType = $ctype; FinalUrl = $final; Bytes = $bytes; Location = $loc }
}

function Http-Ok($r) { return ($r.Status -ge 200 -and $r.Status -lt 300) }

# Hides anything that looks like a password, key or token before a
# settings file is written, so the backup holds names and settings only.
function Hide-Secrets($obj) {
  if ($null -eq $obj) { return $null }
  if ($obj -is [string] -or $obj -is [ValueType]) { return $obj }
  if ($obj -is [Array]) {
    $out = @(); foreach ($x in $obj) { $out += ,(Hide-Secrets $x) }; return ,$out
  }
  if ($obj -is [PSCustomObject]) {
    foreach ($p in $obj.PSObject.Properties) {
      if ($p.Value -is [string] -and $p.Value -ne "" -and
          $p.Name -match '(secret|password|passwd|_pass$|pass_|token|api_key|apikey|private|credential|signing|jwk|key$)') {
        $p.Value = "(hidden)"
      } else {
        $p.Value = Hide-Secrets $p.Value
      }
    }
  }
  return $obj
}

function Save-JsonHidden([string]$path, [string]$jsonText) {
  try {
    $obj = $jsonText | ConvertFrom-Json
    $obj = Hide-Secrets $obj
    Save-Text $path ($obj | ConvertTo-Json -Depth 30)
  } catch {
    Save-Text ($path + ".unreadable.txt") "The answer could not be read as JSON, so it was not saved (it might hold a secret)."
  }
}

# ---------------------------------------------------------------------
#  Running pg_dump, psql and friends. A plain .NET process with both
#  streams captured, because PowerShell 5.1 turns any line a program
#  writes to its error stream into a failure.
# ---------------------------------------------------------------------
function Quote-Arg([string]$a) {
  if ($a -eq "") { return '""' }
  if ($a -notmatch '[\s"]') { return $a }
  $a = $a -replace '(\\*)"', '$1$1\"'
  $a = $a -replace '(\\+)$', '$1$1'
  return '"' + $a + '"'
}

function Run-Exe {
  param([string]$Exe, [string[]]$Arguments, [hashtable]$Env = @{})
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = $Exe
  $psi.Arguments = ($Arguments | ForEach-Object { Quote-Arg $_ }) -join " "
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
  $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
  foreach ($k in $Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Env[$k] }
  $p = [Diagnostics.Process]::Start($psi)
  # Both streams are read at the same time so a chatty program cannot
  # fill one and stall.
  $outTask = $p.StandardOutput.ReadToEndAsync()
  $errTask = $p.StandardError.ReadToEndAsync()
  $p.WaitForExit()
  $out = $outTask.Result; $err = $errTask.Result
  $code = $p.ExitCode
  $p.Dispose()
  return [pscustomobject]@{ Code = $code; Out = $out; Err = $err }
}

# ---------------------------------------------------------------------
#  Supabase
# ---------------------------------------------------------------------
function Supa-Get([hashtable]$keys, [string]$path, [string]$accept = "application/json") {
  return Invoke-Http -Url ($script:MgmtApi + $path) -Headers @{ Authorization = "Bearer " + $keys["SupabaseToken"]; Accept = $accept } -TimeoutSec 180
}

# Works out the database address from the Supabase answer: the session
# pooler on port 5432, which every Windows machine can reach (the direct
# address is IPv6 only on newer projects).
function Get-DbTarget([hashtable]$keys, [hashtable]$settings) {
  $hostName = $null
  try {
    $r = Supa-Get $keys "/projects/$($script:ProjectRef)/config/database/pooler"
    if (Http-Ok $r) {
      $list = @(($r.Text | ConvertFrom-Json) | ForEach-Object { $_ })
      foreach ($c in $list) {
        if ($c.db_host -and ([string]$c.database_type -eq "" -or [string]$c.database_type -eq "PRIMARY")) { $hostName = [string]$c.db_host; break }
      }
    }
  } catch { }
  if (-not $hostName -and $settings["DbHost"]) { $hostName = [string]$settings["DbHost"] }
  if (-not $hostName) { throw "Could not work out the database address from Supabase. Check the Supabase access token." }
  # DbUser: "postgres" (password typed at setup) or "gidc_backup", the read only
  # backup login that gidc-backup-auto-setup.ps1 makes (15 Dec 2026).
  $u = if ($settings["DbUser"]) { [string]$settings["DbUser"] } else { "postgres" }
  return [pscustomobject]@{ Host = $hostName; Port = "5432"; User = "$u.$($script:ProjectRef)"; Db = "postgres" }
}

function Pg-Env([hashtable]$keys) {
  return @{ PGPASSWORD = $keys["DbPassword"]; PGSSLMODE = "require"; PGCLIENTENCODING = "UTF8"; PGCONNECT_TIMEOUT = "30" }
}

function Pg-Conn($t) { return @("-h", $t.Host, "-p", $t.Port, "-U", $t.User, "-d", $t.Db) }

function Run-Psql([hashtable]$keys, [hashtable]$settings, $target, [string]$sql, [string]$outFile = "") {
  $sqlFile = [IO.Path]::GetTempFileName()
  Save-Text $sqlFile $sql
  try {
    $psql = Join-Path $settings["PgBin"] "psql.exe"
    $a = (Pg-Conn $target) + @("-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-f", $sqlFile)
    if ($outFile) { $a += @("-o", $outFile) }
    return Run-Exe -Exe $psql -Arguments $a -Env (Pg-Env $keys)
  } finally { Remove-Item -LiteralPath $sqlFile -Force -ErrorAction SilentlyContinue }
}

# ---------------------------------------------------------------------
#  Counting rows inside a plain data file made by pg_restore, which is
#  the proof that the dump really holds the data.
# ---------------------------------------------------------------------
function Count-DumpRows([string]$dataSqlFile) {
  $counts = @{}
  $reader = New-Object IO.StreamReader($dataSqlFile, [Text.Encoding]::UTF8)
  try {
    $current = $null; $n = 0
    while (($line = $reader.ReadLine()) -ne $null) {
      if ($current) {
        if ($line -eq "\.") { $counts[$current] = $n; $current = $null }
        else { $n++ }
      } elseif ($line.StartsWith("COPY ")) {
        $m = [regex]::Match($line, '^COPY\s+(.+?)\s+(\(|FROM\s)')
        if ($m.Success) { $current = ($m.Groups[1].Value -replace '"', ''); $n = 0 }
      }
    }
  } finally { $reader.Close() }
  return $counts
}

function Safe-Segment([string]$s) {
  $s = $s -replace '[:\*\?"<>\|]', '_'
  $s = $s.TrimEnd(" ", ".")
  if ($s -eq "") { $s = "_" }
  return $s
}

function Safe-RelPath([string]$name) {
  return (($name -split '/') | Where-Object { $_ -ne "" } | ForEach-Object { Safe-Segment $_ }) -join "\"
}

function Hex-ToText([string]$hex) {
  $bytes = New-Object byte[] ($hex.Length / 2)
  for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = [Convert]::ToByte($hex.Substring($i * 2, 2), 16) }
  return [Text.Encoding]::UTF8.GetString($bytes)
}

function Encode-StoragePath([string]$name) {
  return (($name -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join "/"
}
