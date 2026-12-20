# READ ONLY. Ordered items dashboard probe 4 (20 Dec 2026): doors per maker (style is on DoorOrderPanels) and
# a status for each, open orders (not Completed, Cancelled, Invoiced). Mode=Read, counts only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
function Show($title, $sql) { "== $title"; try { Rows $sql | Format-Table -AutoSize | Out-String -Width 260 } catch { "  (failed: $($_.Exception.Message))" } }
$open = "o.OrderStatusID not in (10,13,14) and o.SalesDate >= Date() - 730"
Show "doors (panels) by product type x maker x order status x production status x doors tick" "select d.DoorProductTypeID as PT, st.DoorMfg as Mfg, o.OrderStatusID as OS, d.DoorProductionStatusID as PS, o.SupplierOrderDoors as DT, o.SupplierOrderSGA as ST, count(*) as Doors, count(*) as N2 from ((DoorOrderPanels p inner join DoorOrders d on d.DoorOrderID = p.DoorOrderID) inner join Orders o on o.OrderID = d.OrderID) left join def_DoorStyles st on st.DoorStyleID = p.DoorStyleID where $open group by d.DoorProductTypeID, st.DoorMfg, o.OrderStatusID, d.DoorProductionStatusID, o.SupplierOrderDoors, o.SupplierOrderSGA"
Show "handle lines by handle style x order status x hardware tick" "select d.DoorHandleStyleID as HS, o.OrderStatusID as OS, o.SupplierOrderHardware as H, count(*) as Lines, sum(d.DoorQuantity) as Doors from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where $open and d.DoorHandleID > 0 group by d.DoorHandleStyleID, o.OrderStatusID, o.SupplierOrderHardware"
Show "orders open" "select count(*) as N from Orders o where $open"
$cn.Close()
