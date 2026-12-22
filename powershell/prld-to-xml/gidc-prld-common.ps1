# GIDC PRLD robot: the parts that do not touch Factory Door Pro.
# Dot sourced by gidc-prld-robot.ps1. Reading the PRLD, finding the order in
# Access, finding (or making) the customer's order folder, and talking to the
# prld-robot edge function. Nothing here runs on its own.

Add-Type -AssemblyName System.IO.Compression

# ---- the PRLD file ---------------------------------------------------
# A .prld is Prodim's own format: blocks that each start with the 8 bytes
# 5F 3B A6 D2 BC A6 7F 33, then 01 00 01 00 01, then zlib data. Block 0 is
# the project summary: the project name ("WENland 7757") and then the name of
# every opening ("1", "2", ...), each written as 06, a two byte length, text.
# Found 16 Dec 2026 from the Wendland order; the robot only reads these names
# to check Factory Door Pro's output against, it never writes a PRLD.
function Read-PrldBlocks([byte[]] $bytes) {
  $mark = [byte[]](0x5F, 0x3B, 0xA6, 0xD2, 0xBC, 0xA6, 0x7F, 0x33)
  $starts = @()
  for ($i = 0; $i -le $bytes.Length - 8; $i++) {
    $hit = $true
    for ($k = 0; $k -lt 8; $k++) { if ($bytes[$i + $k] -ne $mark[$k]) { $hit = $false; break } }
    if ($hit) { $starts += $i; $i += 7 }
  }
  $blocks = @()
  for ($n = 0; $n -lt $starts.Count; $n++) {
    $from = $starts[$n] + 8 + 5 + 2          # marker, 01 00 01 00 01, zlib header 78 9C
    $to = if ($n + 1 -lt $starts.Count) { $starts[$n + 1] } else { $bytes.Length }
    if ($to -le $from) { continue }
    $part = [byte[]]($bytes[$from..($to - 1)])
    $ms = New-Object IO.MemoryStream(, $part)
    $ds = New-Object IO.Compression.DeflateStream($ms, [IO.Compression.CompressionMode]::Decompress)
    $out = New-Object IO.MemoryStream
    try { $ds.CopyTo($out) } catch { }
    $ds.Dispose()
    $blocks += , $out.ToArray()
  }
  return , $blocks
}
function Read-PrldStrings([byte[]] $b) {
  $list = New-Object System.Collections.Generic.List[string]
  for ($i = 0; $i -lt $b.Length - 3; $i++) {
    if ($b[$i] -ne 6 -or $b[$i + 1] -ne 0) { continue }
    $n = [int]$b[$i + 2]
    if ($n -lt 1 -or $i + 3 + $n -gt $b.Length) { continue }
    $ok = $true
    for ($k = 0; $k -lt $n; $k++) { $c = $b[$i + 3 + $k]; if ($c -lt 32 -or $c -gt 126) { $ok = $false; break } }
    if (-not $ok) { continue }
    $list.Add([Text.Encoding]::ASCII.GetString($b, $i + 3, $n)); $i += 2 + $n
  }
  return , $list
}
function Read-Prld([byte[]] $bytes) {
  $blocks = Read-PrldBlocks $bytes
  if ($blocks.Count -lt 1) { throw "Not a Proliner PRLD file (no Prodim blocks in it)" }
  $text = [Text.Encoding]::ASCII.GetString($blocks[0])
  if ($text -notmatch 'ProjectSumary') { throw "Not a Proliner PRLD file (no project summary)" }
  $s = Read-PrldStrings $blocks[0]
  if ($s.Count -lt 1) { throw "The PRLD has no project name in it" }
  return [pscustomobject]@{ Project = $s[0].Trim(); Openings = @($s | Select-Object -Skip 1 | ForEach-Object { $_.Trim() }) }
}

# ---- Access -----------------------------------------------------------
function Open-Access([string] $db) {
  if (-not (Test-Path -LiteralPath $db)) { throw "Cannot see the Access database at $db" }
  $cn = New-Object -ComObject ADODB.Connection
  foreach ($ver in '16.0', '12.0') { try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$db"); return $cn } catch { } }
  throw "Could not open the Access database (Access engine missing for this PowerShell)"
}
function Get-AccessOrder([string] $db, $orderId) {
  if (-not $orderId) { throw "This order is not linked to an Access job yet (no Access order on the portal order)" }
  $id = [int]$orderId
  $cn = Open-Access $db
  try {
    $rs = $cn.Execute("select o.OrderID, o.OrderNo, o.SalesDate, e.* from Estimates as e inner join Orders as o on o.OrderID = e.OrderID where o.OrderID = $id")
    if ($rs.EOF) { throw "Access has no order with OrderID $id" }
    $f = @{}
    foreach ($fld in $rs.Fields) { $f[$fld.Name] = $fld.Value }
    $rs.Close()
  } finally { $cn.Close() }
  $pick = { param($names) foreach ($n in $names) { if ($f.ContainsKey($n) -and "$($f[$n])".Trim()) { return "$($f[$n])".Trim() } }; return '' }
  $sold = $f['SalesDate']
  if (-not $sold -or "$sold" -eq '') { throw "Access order $id has no Sales Date, so the robot cannot tell the year and month folder" }
  return [pscustomobject]@{
    OrderID   = $id
    OrderNo   = [string]$f['OrderNo']
    SalesDate = [datetime]$sold
    LastName  = (& $pick @('e.LastName', 'LastName'))
    FirstName = (& $pick @('e.FirstName', 'FirstName'))
    Address   = (& $pick @('Address1', 'Address', 'StreetAddress', 'Street'))
    City      = (& $pick @('City', 'Town'))
    Province  = (& $pick @('Province', 'State', 'Prov'))
    Postal    = (& $pick @('PostalCode', 'Postal', 'ZipCode', 'Zip'))
  }
}

# ---- the order folder ---------------------------------------------------
# D:\ServerFolders\Customer Quotations and Designs\Customer Orders\2026\12 December\
#   retail   "Lastname, First - 329 Potts Terrace, Milton, ON L9T 0X6"
#   dealers  "CDC Allen, 1833 - 1833 Oakton St., Morton Grove, IL"
# The office makes these by hand, so they are found by their front part,
# "Lastname, First", in the sale month first, then anywhere in that year and
# the months either side. One match is used. None: the robot makes one in the
# sale month the same way. More than one: it stops and says so.
function Norm([string] $s) { return (($s -replace '\s+', ' ').Trim()).ToLowerInvariant() }
function Get-MonthFolder([string] $root, [datetime] $d) {
  $name = '{0} {1}' -f $d.Month, $d.ToString('MMMM', [Globalization.CultureInfo]::GetCultureInfo('en-US'))
  return Join-Path (Join-Path $root $d.Year) $name
}
function Find-OrderFolder([string] $root, $acc, [switch] $NoCreate) {
  $key = Norm ('{0}, {1}' -f $acc.LastName, $acc.FirstName)
  if (-not $acc.LastName) { throw "Access order $($acc.OrderID) has no last name" }
  $match = {
    param($dir)
    if (-not (Test-Path -LiteralPath $dir)) { return @() }
    return @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Where-Object {
      $n = Norm $_.Name
      $n -eq $key -or $n.StartsWith($key + ' -') -or $n.StartsWith($key + ' ')
    })
  }
  $home_ = Get-MonthFolder $root $acc.SalesDate
  $hits = & $match $home_
  if ($hits.Count -eq 0) {
    $near = @()
    foreach ($m in -1, 1, -2, 2) { $near += & $match (Get-MonthFolder $root $acc.SalesDate.AddMonths($m)) }
    $hits = @($near)
  }
  if ($hits.Count -gt 1) {
    throw ("More than one order folder fits '{0}, {1}': {2}. Rename or merge them so there is one." -f $acc.LastName, $acc.FirstName, (($hits | ForEach-Object { $_.FullName }) -join ' | '))
  }
  if ($hits.Count -eq 1) { return [pscustomobject]@{ Path = $hits[0].FullName; Made = $false } }
  $tail = (@($acc.Address, $acc.City) | Where-Object { $_ }) -join ', '
  if ($acc.Province) { $tail = ($tail + ', ' + $acc.Province).Trim(', ') }
  if ($acc.Postal) { $tail = ($tail + ' ' + $acc.Postal).Trim() }
  $name = '{0}, {1}' -f $acc.LastName, $acc.FirstName
  if ($tail) { $name += ' - ' + $tail }
  $name = ($name -replace '[\\/:*?"<>|]', ' ' -replace '\s+', ' ').Trim().TrimEnd('.')
  $path = Join-Path $home_ $name
  if (-not $NoCreate) { New-Item -ItemType Directory -Force -Path $path | Out-Null }
  return [pscustomobject]@{ Path = $path; Made = $true }
}

# Put the PRLD in the folder as "<project>.prld". The same file already there
# is left alone; a different one is kept, renamed "<project> replaced <date>".
function Save-PrldInFolder([string] $folder, [string] $project, [byte[]] $bytes) {
  $safe = ($project -replace '[\\/:*?"<>|]', ' ').Trim()
  $path = Join-Path $folder ($safe + '.prld')
  if (Test-Path -LiteralPath $path) {
    $old = [IO.File]::ReadAllBytes($path)
    if ($old.Length -eq $bytes.Length -and -not (Compare-Object $old $bytes -SyncWindow 0)) { return $path }
    $keep = Join-Path $folder ('{0} replaced {1}.prld' -f $safe, (Get-Date).ToString('yyyy-MM-dd HHmm'))
    Move-Item -LiteralPath $path -Destination $keep
  }
  [IO.File]::WriteAllBytes($path, $bytes)
  return $path
}

# ---- the Factory Door Pro XML: is it the right one -----------------------
function Test-FdpXml([string] $path, $prld, [string] $alsoName = '') {
  if (-not (Test-Path -LiteralPath $path)) { throw "Factory Door Pro did not save $path" }
  [xml] $x = Get-Content -LiteralPath $path -Raw
  $p = $x.ProlinerDoor.Project
  if (-not $p) { throw "$path is not a Proliner XML" }
  if ((Norm $p.Name) -ne (Norm $prld.Project) -and (-not $alsoName -or (Norm $p.Name) -ne (Norm $alsoName))) { throw "The XML is for project '$($p.Name)', not '$($prld.Project)'" }
  $names = @($x.SelectNodes('//Measurements/Measurement') | ForEach-Object { $_.GetAttribute('Name').Trim() })
  $missing = @($prld.Openings | Where-Object { $names -notcontains $_ })
  if ($missing.Count) { throw ("The XML is missing opening(s) " + ($missing -join ', ')) }
  return $names.Count
}

# ---- the prld-robot function ----------------------------------------------
function Invoke-RobotApi($cfg, [hashtable] $body) {
  $h = @{ apikey = $cfg.Anon; Authorization = 'Bearer ' + $cfg.Anon; 'x-gidc-key' = $cfg.Key }
  $json = $body | ConvertTo-Json -Depth 6 -Compress
  return Invoke-RestMethod -Method POST -Uri ($cfg.Url + '/functions/v1/prld-robot') -Headers $h `
    -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 120
}
