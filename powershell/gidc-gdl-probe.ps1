# READ ONLY. GDL door lines: product types, door types and bump stops in recent orders,
# for the Cutting screen (Andrew 20 Dec 2026: GDL doors stay off the cut list, their
# bump stops go on it). Opens Access read only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
"== def_ProductTypes"
Rows "select * from def_ProductTypes" | Format-Table -AutoSize | Out-String -Width 250
"== door lines by product type and door type, orders in the last 120 days, with bump stops"
Rows "select d.DoorProductTypeID as P, d.DoorTypeID as T, count(*) as N, sum(iif(d.DoorBumpStops, 1, 0)) as WithBump, sum(iif(d.DoorBumpStopLength_L > 0, 1, 0)) as WithLenL from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where o.OrderDate >= Date() - 120 group by d.DoorProductTypeID, d.DoorTypeID" | Format-Table -AutoSize | Out-String -Width 200
"== recent non product type 1 lines with bump stops"
Rows "select top 10 d.OrderID, d.DoorOpeningNumber, d.DoorProductTypeID, d.DoorTypeID, d.DoorBumpStops, d.DoorBumpStopLength_L, d.DoorBumpStopLength_R, d.DoorValanceLength from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where d.DoorProductTypeID <> 1 and (d.DoorBumpStops or d.DoorBumpStopLength_L > 0) order by o.OrderDate desc" | Format-Table -AutoSize | Out-String -Width 220
"== product type details named like Cut"
Rows "select ProductTypeDetailID, ProductTypeID, ProductTypeDetailName from def_ProductTypeDetails where ProductTypeDetailName like '%Cut%'" | Format-Table -AutoSize | Out-String -Width 200
$cn.Close()
