# READ ONLY. GDL (DoorProductTypeID 3) lines for the Receiving tool (Andrew 20 Dec 2026:
# Concept SGA packing slips mark GDL doors received). Opens Access read only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
"== def_DoorProductionStatus (all product types)"
Rows "select * from def_DoorProductionStatus order by ProductTypeID, SortOrder" | Format-Table -AutoSize | Out-String -Width 250
"== GDL lines per status, orders sold in the last 365 days"
Rows "select d.DoorProductionStatusID as S, count(*) as N from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where d.DoorProductTypeID = 3 and o.SalesDate >= Date() - 365 group by d.DoorProductionStatusID" | Format-Table -AutoSize | Out-String -Width 200
"== GDL panels per line (count of DoorOrderPanels rows), last 365 days"
Rows "select n as Panels, count(*) as Lines from (select d.DoorOrderID, count(p.DoorOrderPanelID) as n from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) left join DoorOrderPanels p on p.DoorOrderID = d.DoorOrderID where d.DoorProductTypeID = 3 and o.SalesDate >= Date() - 365 group by d.DoorOrderID) group by n" | Format-Table -AutoSize | Out-String -Width 200
"== GDL lines not yet received, by order status (orders sold last 365 days)"
Rows "select o.OrderStatusID as OS, count(*) as N from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where d.DoorProductTypeID = 3 and d.DoorProductionStatusID in (15,16) and o.SalesDate >= Date() - 365 group by o.OrderStatusID" | Format-Table -AutoSize | Out-String -Width 200
"== order SHAMS (the sample slip)"
Rows "select o.OrderID, o.OrderNo, o.OrderStatusID, e.LastName, e.FirstName, e.Address1 from (Orders o inner join Estimates e on e.EstimateID = o.EstimateID) where e.LastName like '%Shams%'" | Format-Table -AutoSize | Out-String -Width 220
"== recent GDL lines (sizes)"
$cols = "OrderNo","OS","LastName","DoorOpeningNumber","DoorTypeID","DoorStyleID","DoorQuantity","DoorOpeningWidth","DoorOpeningHeight","DoorWidthManual","DoorHeightManual","DoorOrderWidth","DoorOrderHeight","DoorProductionStatusID"
Rows "select top 40 o.OrderNo, o.OrderStatusID as OS, e.LastName, d.* from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) inner join Estimates e on e.EstimateID = o.EstimateID where d.DoorProductTypeID = 3 and e.LastName not like 'TST%' order by o.SalesDate desc" | Select-Object $cols | Format-Table -AutoSize | Out-String -Width 260
#Rows "select top 40 o.OrderNo, o.OrderStatusID as OS, e.LastName, d.DoorOpeningNumber as N, d.DoorTypeID as T, d.DoorStyleID as St, d.DoorQuantity as Q, d.DoorOpeningWidth as OW, d.DoorOpeningHeight as OH, d.DoorWidthManual as MW, d.DoorHeightManual as MH, d.DoorOrderWidth as W, d.DoorOrderHeight as H, d.DoorProductionStatusID as S from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) inner join Estimates e on e.EstimateID = o.EstimateID where d.DoorProductTypeID = 3 and e.LastName not like 'TST%' order by o.SalesDate desc" | Format-Table -AutoSize | Out-String -Width 260

"== SHAMS GDL lines"
Rows "select o.OrderNo, d.* from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) inner join Estimates e on e.EstimateID = o.EstimateID where e.LastName like '%Shams%'" | Select-Object ($cols | Where-Object { $_ -notin 'OS','LastName' }) | Format-Table -AutoSize | Out-String -Width 220
#Rows "select o.OrderNo, d.DoorOpeningNumber as N, d.DoorTypeID as T, d.DoorQuantity as Q, d.DoorOpeningWidth as OW, d.DoorOpeningHeight as OH, d.DoorWidthManual as MW, d.DoorHeightManual as MH, d.DoorOrderWidth as W, d.DoorOrderHeight as H, d.DoorProductionStatusID as S from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) inner join Estimates e on e.EstimateID = o.EstimateID where e.LastName like '%Shams%'" | Format-Table -AutoSize | Out-String -Width 220
"== dealer GDL lines (LastName with a space, like CDC Name), last 365 days"
Rows "select count(*) as N from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) inner join Estimates e on e.EstimateID = o.EstimateID where d.DoorProductTypeID = 3 and o.SalesDate >= Date() - 365 and e.LastName like '___ %'" | Format-Table -AutoSize | Out-String -Width 200
$cn.Close()
