# READ ONLY. Lists Access's door production statuses and how many door lines
# sit at each (last 120 days of orders), for the Cutting, Finishing and
# Packing status writes (19 Dec 2026). Opens Access read only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
"== def_DoorProductionStatus (every column)"
Rows "select * from def_DoorProductionStatus order by 1" | Format-Table -AutoSize | Out-String -Width 250
"== door lines per status, orders made in the last 120 days"
Rows "select d.DoorProductionStatusID as S, count(*) as N from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where o.OrderDate >= Date() - 120 group by d.DoorProductionStatusID" | Format-Table -AutoSize | Out-String -Width 200
"== DoorOrders columns with Date or Status in the name"
$rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from DoorOrders", $cn, 0, 1)
foreach ($f in $rs.Fields) { if ($f.Name -match 'Date|Status|Prod|Paint|Prime|Pack|QC|Sand') { $f.Name } }
$rs.Close(); $cn.Close()
