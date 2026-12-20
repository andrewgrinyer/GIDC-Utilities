# READ ONLY. Which GDL lines carry a Panel Cut Height, by style (Andrew 20 Dec 2026:
# "some code must place it there"). Numbers and style names only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Show($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1)
  while (-not $rs.EOF) { $p = @(); foreach ($f in $rs.Fields) { $v = $f.Value; if ($null -eq $v) { $v = "NULL" }; $p += "$v" }; $p -join " | "; $rs.MoveNext() }; $rs.Close() }
"== GDL lines since 1 Jan 2026 by product, style list and whether Panel Cut Height is filled: product | style | filled | lines | first | last"
Show "select d.DoorProductTypeID, d.DoorStyleModelList, iif(d.DoorPanelCutHeight > 0, 'cut', 'blank'), count(*), min(o.SalesDate), max(o.SalesDate) from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where d.DoorProductTypeID in (2, 3) and o.SalesDate >= #2026-01-01# group by d.DoorProductTypeID, d.DoorStyleModelList, iif(d.DoorPanelCutHeight > 0, 'cut', 'blank') order by 1, 2, 3"
"== the cut lines: order height minus cut height, and opening height minus cut height"
Show "select d.DoorProductTypeID, d.DoorStyleModelList, d.DoorOrderHeight - d.DoorPanelCutHeight, d.DoorOpeningHeight - d.DoorPanelCutHeight, d.DoorPanelCutWidth, d.DoorProductionStatusID, count(*) from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where d.DoorProductTypeID in (2, 3) and d.DoorPanelCutHeight > 0 and o.SalesDate >= #2026-01-01# group by d.DoorProductTypeID, d.DoorStyleModelList, d.DoorOrderHeight - d.DoorPanelCutHeight, d.DoorOpeningHeight - d.DoorPanelCutHeight, d.DoorPanelCutWidth, d.DoorProductionStatusID"
$cn.Close()
