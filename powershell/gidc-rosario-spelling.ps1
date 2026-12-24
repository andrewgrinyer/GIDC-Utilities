# Rasario -> Rosario in Access (Andrew 20 Dec 2026: "Rosario" is right, "Rasario" is the typo,
# fix the spelling everywhere). Safe to run twice: a second run finds nothing left to change.
#
#   -WhatIf   read only: lists what would change, changes nothing (default)
#   -Write    makes the change: backup copy first, local disk path only, one transaction,
#             read back before commit, a CSV of every changed row (old and new text)
#
# Changes: def_DoorStyles row 47 (DoorStyleMktgName, DoorStyleMfgName, DoorMfgDoorName)
#          DoorOrders.DoorStyleModelList on every line that says Rasario
param(
  [switch] $Write,
  [string] $Database = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",
  [string] $WorkDir = "C:\GIDC\rosario-spelling"
)
$ErrorActionPreference = "Stop"
if ($Write -and $Database -like "\\*") { throw "Write only to a path on this server's own disk, not $Database" }
if (-not (Test-Path -LiteralPath $Database)) { throw "Cannot see the database at $Database" }
if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
$stamp = (Get-Date).ToString("yyyyMMdd-HHmmss")

function Open-Db([switch] $W) {
  $c = New-Object -ComObject ADODB.Connection
  $mode = if ($W) { "" } else { ";Mode=Read" }
  foreach ($ver in @("16.0", "12.0")) { try { $c.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database$mode"); return $c } catch { $last = $_ } }
  throw "Could not open $Database ($($last.Exception.Message))"
}
function Rows($cn, $sql) { $rs = $cn.Execute($sql); $out = @(); while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return ,$out }
function Fix([string] $s) { return [regex]::Replace($s, "rasario", { param($m) if ($m.Value -ceq "RASARIO") { "ROSARIO" } elseif ($m.Value -ceq "rasario") { "rosario" } else { "Rosario" } }, "IgnoreCase") }
function Exec($cn, $sql, $vals) {
  $cmd = New-Object -ComObject ADODB.Command; $cmd.ActiveConnection = $cn; $cmd.CommandText = $sql
  foreach ($v in $vals) { if ($v -is [int]) { [void]$cmd.Parameters.Append($cmd.CreateParameter("p", 3, 1, 4, $v)) } else { [void]$cmd.Parameters.Append($cmd.CreateParameter("p", 202, 1, [Math]::Max(1, $v.Length), $v)) } }
  $n = $null; [void]$cmd.Execute([ref]$n); return $n
}

$cn = Open-Db -W:$Write
try {
  $styles = Rows $cn "select DoorStyleID, DoorStyleMktgName, DoorStyleMfgName, DoorMfgDoorName from def_DoorStyles where DoorStyleMktgName like '%rasario%' or DoorStyleMfgName like '%rasario%' or DoorMfgDoorName like '%rasario%'"
  $lines = Rows $cn "select DoorOrderID, DoorStyleModelList from DoorOrders where DoorStyleModelList like '%rasario%'"
  Write-Host ("Found: {0} door style row(s), {1} door line(s) that say Rasario" -f $styles.Count, $lines.Count)
  foreach ($s in $styles) { Write-Host ("  style {0}: {1} / {2} / {3}" -f $s.DoorStyleID, $s.DoorStyleMktgName, $s.DoorStyleMfgName, $s.DoorMfgDoorName) }
  $lines | Select-Object -First 5 | ForEach-Object { Write-Host ("  line {0}: '{1}' -> '{2}'" -f $_.DoorOrderID, $_.DoorStyleModelList, (Fix $_.DoorStyleModelList)) }
  if (-not $Write) { Write-Host "Read only run (-WhatIf): nothing changed."; return }
  if (-not $styles.Count -and -not $lines.Count) { Write-Host "Nothing left to change."; return }

  $cn.Close(); $cn = $null
  $bak = Join-Path $WorkDir "Grinyer_be-before-rosario-$stamp.accdb"
  Copy-Item -LiteralPath $Database -Destination $bak
  Write-Host ("Backup copy: {0} ({1} MB)" -f $bak, [int]((Get-Item -LiteralPath $bak).Length / 1MB))
  $cn = Open-Db -W
  $log = @("time,table,id,field,old,new")
  $cn.BeginTrans() | Out-Null
  try {
    foreach ($s in $styles) {
      foreach ($f in @("DoorStyleMktgName", "DoorStyleMfgName", "DoorMfgDoorName")) {
        $old = [string]$s[$f]; if ($old -notmatch "(?i)rasario") { continue }
        $new = Fix $old
        [void](Exec $cn "update def_DoorStyles set [$f] = ? where DoorStyleID = ?" @($new, [int]$s.DoorStyleID))
        $log += ('{0},def_DoorStyles,{1},{2},"{3}","{4}"' -f (Get-Date).ToString("s"), $s.DoorStyleID, $f, $old, $new)
      }
    }
    foreach ($l in $lines) {
      $old = [string]$l.DoorStyleModelList; $new = Fix $old
      $n = Exec $cn "update DoorOrders set DoorStyleModelList = ? where DoorOrderID = ? and DoorStyleModelList = ?" @($new, [int]$l.DoorOrderID, $old)
      if ($n -ne 1) { throw "Door line $($l.DoorOrderID) changed while this ran; nothing written" }
      $log += ('{0},DoorOrders,{1},DoorStyleModelList,"{2}","{3}"' -f (Get-Date).ToString("s"), $l.DoorOrderID, $old.Replace('"', '""'), $new.Replace('"', '""'))
    }
    $left = (Rows $cn "select count(*) as n from DoorOrders where DoorStyleModelList like '%rasario%'")[0].n +
            (Rows $cn "select count(*) as n from def_DoorStyles where DoorStyleMktgName like '%rasario%' or DoorStyleMfgName like '%rasario%' or DoorMfgDoorName like '%rasario%'")[0].n
    if ($left -ne 0) { throw "Read back still finds $left row(s) with Rasario; nothing written" }
    $cn.CommitTrans() | Out-Null
  } catch { try { $cn.RollbackTrans() | Out-Null } catch { }; throw }
  $csv = Join-Path $WorkDir "changes-$stamp.csv"; $log | Set-Content -LiteralPath $csv -Encoding UTF8
  Write-Host ("Written: {0} change(s). Log {1}" -f ($log.Count - 1), $csv)
  $chk = Rows $cn "select DoorStyleID, DoorStyleMktgName, DoorStyleMfgName, DoorMfgDoorName from def_DoorStyles where DoorStyleID = 47"
  foreach ($s in $chk) { Write-Host ("  style 47 now: {0} / {1} / {2}" -f $s.DoorStyleMktgName, $s.DoorStyleMfgName, $s.DoorMfgDoorName) }
} finally { if ($cn) { try { $cn.Close() } catch { } } }
