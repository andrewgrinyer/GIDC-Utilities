# READ ONLY. Find where Access keeps an email address (Andrew 21 Dec 2026: hardware
# orders go to sales@jrdsupply.com and must go to mike@elmiradoorandtrim.com).
# Opens every database with Mode=Read and writes nothing. Safe to run any number of times.
# Looks in: every text/memo column of every table in the back end and the newest
# front end, plus a raw byte search of the front end files (catches VBA, queries, macros).
param(
  [string] $Find = "jrdsupply",
  [string] $BackEnd = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $FrontDir = "\\SVR-GDDC\GIDC Database\Front End - Versions"
)
$ErrorActionPreference = "Stop"

function Scan-Db($path) {
  "==== TABLES IN $path"
  $cn = New-Object -ComObject ADODB.Connection
  try { $cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$path;Mode=Read;") } catch { "  (could not open: $($_.Exception.Message))"; return }
  $tabs = @(); $rs = $cn.OpenSchema(20)
  while (-not $rs.EOF) { if ($rs.Fields.Item("TABLE_TYPE").Value -eq "TABLE") { $tabs += $rs.Fields.Item("TABLE_NAME").Value }; $rs.MoveNext() }; $rs.Close()
  $cols = @{}; $rs = $cn.OpenSchema(4)
  while (-not $rs.EOF) {
    $t = $rs.Fields.Item("TABLE_NAME").Value; $dt = [int]$rs.Fields.Item("DATA_TYPE").Value
    if ($dt -eq 130 -or $dt -eq 129 -or $dt -eq 202 -or $dt -eq 203) { if (-not $cols[$t]) { $cols[$t] = @() }; $cols[$t] += $rs.Fields.Item("COLUMN_NAME").Value }
    $rs.MoveNext() }; $rs.Close()
  "  $($tabs.Count) local tables"
  $hits = 0
  foreach ($t in ($tabs | Sort-Object)) {
    foreach ($c in @($cols[$t])) {
      if (-not $c) { continue }
      try {
        $r = New-Object -ComObject ADODB.Recordset
        $r.Open("select * from [$t] where [$c] like '%$Find%'", $cn, 0, 1)
        while (-not $r.EOF) {
          $hits++
          $vals = @(); foreach ($f in $r.Fields) { $v = "$($f.Value)"; if ($v.Length -gt 120) { $v = $v.Substring(0,120) + "..." }; if ($v -ne "") { $vals += "$($f.Name)=$v" } }
          "  HIT table [$t] column [$c]: " + ($vals -join " | ")
          $r.MoveNext() }
        $r.Close()
      } catch { "  (skip [$t].[$c]: $($_.Exception.Message))" }
    }
  }
  "  $hits rows found"
  $cn.Close()
}

function Scan-Bytes($path) {
  $b = [IO.File]::ReadAllBytes($path)
  $a = [Text.Encoding]::ASCII.GetString($b); $u = [Text.Encoding]::Unicode.GetString($b)
  $u2 = [Text.Encoding]::Unicode.GetString($b, 1, $b.Length - 1)
  $n = 0
  foreach ($s in @($a, $u, $u2)) {
    foreach ($m in [regex]::Matches($s, "(?i)[A-Za-z0-9 ._@:;=""'-]{0,60}$Find[A-Za-z0-9 ._@:;=""'-]{0,60}")) { $n++; "  BYTES: $($m.Value)" }
  }
  "  $n byte matches in $path"
}

Scan-Db $BackEnd
"==== FRONT END FILES"
$fe = @(Get-ChildItem -Path $FrontDir -Recurse -Include *.accdb,*.accde,*.mdb,*.mde -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
$fe | Select-Object -First 8 | ForEach-Object { "  $($_.LastWriteTime)  $($_.Length)  $($_.FullName)" }
foreach ($f in ($fe | Select-Object -First 2)) { Scan-Db $f.FullName; Scan-Bytes $f.FullName }
"==== OTHER FILES IN \\SVR-GDDC\GIDC Database (top level, names only)"
Get-ChildItem "\\SVR-GDDC\GIDC Database" -ErrorAction SilentlyContinue | ForEach-Object { "  $($_.Name)" }
