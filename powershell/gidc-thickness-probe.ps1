# READ ONLY. Distinct Order Slab Thickness values in DoorOrders by product type, and
# the list the screen offers (Andrew 20 Dec 2026: GDL must be 1 3/8). Values only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Show($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1)
  while (-not $rs.EOF) { $p = @(); foreach ($f in $rs.Fields) { $v = $f.Value; if ($null -eq $v) { $v = "NULL" }; $p += "[$v]" }; $p -join " | "; $rs.MoveNext() }; $rs.Close() }
"== product | thickness | lines | last sale"
Show "select d.DoorProductTypeID, d.DoorOrderThickness, count(*), max(o.SalesDate) from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where o.SalesDate >= #2026-06-01# group by d.DoorProductTypeID, d.DoorOrderThickness order by 1, 2"
$t = @(); $rs = $cn.OpenSchema(20); while (-not $rs.EOF) { $n = [string]$rs.Fields.Item("TABLE_NAME").Value; if ($n -match "hick") { $t += $n }; $rs.MoveNext() }; $rs.Close()
"== tables named like thickness: " + ($t -join ", ")
foreach ($n in $t) { "== $n"; Show "select * from [$n]" }
$cn.Close()
