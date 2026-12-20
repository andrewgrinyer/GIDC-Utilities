# Read only: where does Access spell the door style "Rasario" (Andrew 20 Dec 2026:
# Rosario is right, Rasario is the typo; fix it everywhere). Opens the back end
# with Mode=Read and changes nothing. Counts rows per table and text column.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
$tables = @(); $rs = $cn.OpenSchema(20)
while (-not $rs.EOF) { if ($rs.Fields.Item("TABLE_TYPE").Value -eq "TABLE") { $tables += $rs.Fields.Item("TABLE_NAME").Value }; $rs.MoveNext() }; $rs.Close()
Write-Host "Tables: $($tables.Count)"
foreach ($t in $tables) {
  try {
    $r = $cn.Execute("select top 1 * from [$t]")
    $cols = @(); foreach ($f in $r.Fields) { if (@(129, 130, 200, 201, 202, 203) -contains $f.Type) { $cols += $f.Name } }; $r.Close()
    foreach ($c in $cols) {
      foreach ($w in @("rasario", "rosario")) {
        $q = $cn.Execute("select count(*) as n from [$t] where [$c] like '%$w%'"); $n = $q.Fields.Item(0).Value; $q.Close()
        if ($n -gt 0) { Write-Host ("{0}.{1}: {2} rows with {3}" -f $t, $c, $n, $w) }
      }
    }
  } catch { Write-Host "skip $t : $($_.Exception.Message)" }
}
Write-Host "def_DoorStyles rows:"
$q = $cn.Execute("select * from def_DoorStyles where DoorStyleMktgName like '%sario%' or DoorStyleMfgName like '%sario%' or DoorMfgDoorName like '%sario%'")
while (-not $q.EOF) { $s = @(); foreach ($f in $q.Fields) { $s += "$($f.Name)=$($f.Value)" }; Write-Host ($s -join "; "); $q.MoveNext() }; $q.Close()
$cn.Close()
