# =====================================================================
#  GIDC  ·  Access door option fields, read only   (Final Measure 1.26)
#
#  Andrew, 16 Dec 2026: Final Measure gets bypass bump stops (left and
#  right length) and valance width, bifold trim (left and right length)
#  and top mini valance, barn ledger board length. "Their fields already
#  exist in Access." This finds them.
#
#  Prints every column of DoorOrders and DoorOrderPanels with its type,
#  marks the ones whose name looks like an option (bump, stop, valance,
#  ledger, trim, header, length...), and for those shows how many recent
#  door lines have a value and a few sample values. Also lists any
#  def_ lookup table with those words. Numbers only, no customer names.
#  It only reads Access (Mode=Read).
# =====================================================================
param(
  [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [int]    $Recent = 3000
)
$ErrorActionPreference = "Stop"
function Say($msg) { Write-Host $msg }
$words = 'bump|stop|valanc|valenc|ledger|trim|header|length|len$|casing|track|build|mini|bifoldtrim|jamb'

Say ("GIDC Access door option fields, read only, {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm"))
if (-not (Test-Path -LiteralPath $Database)) { Say "Cannot see the database at $Database"; exit 1 }
$cn = New-Object -ComObject ADODB.Connection
$opened = $false
foreach ($ver in @("16.0", "12.0")) {
  try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true; break } catch { }
}
if (-not $opened) { Say "Could not open the database read only."; exit 1 }

$tables = @()
$rs = $cn.OpenSchema(20)
while (-not $rs.EOF) {
  if ([string]$rs.Fields.Item("TABLE_TYPE").Value -eq "TABLE") { $tables += [string]$rs.Fields.Item("TABLE_NAME").Value }
  $rs.MoveNext()
}
$rs.Close()

function Cols($t) {
  $r = $cn.Execute("select * from [$t] where 1=0")
  $out = @()
  for ($i = 0; $i -lt $r.Fields.Count; $i++) { $f = $r.Fields.Item($i); $out += [pscustomobject]@{ Name = [string]$f.Name; Type = [int]$f.Type; Size = [int]$f.DefinedSize } }
  $r.Close(); return $out
}

foreach ($t in @("DoorOrders", "DoorOrderPanels")) {
  if ($tables -notcontains $t) { Say "No table $t"; continue }
  $cols = Cols $t
  $id = $cols[0].Name
  Say ""
  Say "===== $t : all columns (name, ADO type, size) ====="
  foreach ($c in $cols) { $mark = if ($c.Name -match $words) { "  <== option?" } else { "" }; Say ("  {0} ({1},{2}){3}" -f $c.Name, $c.Type, $c.Size, $mark) }
  $hits = @($cols | Where-Object { $_.Name -match $words })
  foreach ($c in $hits) {
    Say ""
    Say ("--- $t.[{0}] in the newest $Recent lines ---" -f $c.Name)
    try {
      $r = $cn.Execute("select [" + $c.Name + "] as v from (select top $Recent [" + $c.Name + "] from [$t] order by [$id] desc)")
      $n = 0; $set = 0; $vals = @{}
      while (-not $r.EOF) {
        $v = $r.Fields.Item(0).Value; $n++
        if ($v -ne $null -and -not ($v -is [System.DBNull]) -and [string]$v -ne "" -and [string]$v -ne "0" -and [string]$v -ne "False") {
          $set++; $s = ([string]$v) -replace "[\r\n|]+", " "; if ($s.Length -gt 40) { $s = $s.Substring(0, 40) }
          if ($vals.ContainsKey($s)) { $vals[$s]++ } else { $vals[$s] = 1 }
        }
        $r.MoveNext()
      }
      $r.Close()
      Say ("  {0} of {1} lines have a value" -f $set, $n)
      $vals.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 12 | ForEach-Object { Say ("    {0}  x{1}" -f $_.Key, $_.Value) }
    } catch { Say "  could not read: $($_.Exception.Message)" }
  }
}

Say ""
Say "===== other tables with option words ====="
foreach ($t in ($tables | Sort-Object)) {
  if ($t -match $words) { Say "  table $t" }
  elseif ($t -match 'Door|Order') {
    try { $hit = @(Cols $t | Where-Object { $_.Name -match $words } | ForEach-Object { $_.Name }); if ($hit.Count) { Say ("  $t : " + ($hit -join ", ")) } } catch { }
  }
}
foreach ($t in ($tables | Where-Object { $_ -match '^def_' -and $_ -match $words } | Sort-Object)) {
  Say ""; Say "===== $t ====="
  $r = $cn.Execute("select * from [$t]"); $k = 0
  while (-not $r.EOF -and $k -lt 60) { $vals = @(); for ($i = 0; $i -lt $r.Fields.Count; $i++) { $vals += [string]$r.Fields.Item($i).Value }; Say ("  " + ($vals -join " | ")); $r.MoveNext(); $k++ }
  $r.Close()
}
$cn.Close()
Say ""
Say "Done."
