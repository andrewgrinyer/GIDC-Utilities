# READ ONLY. Ordered items dashboard probe 3 (20 Dec 2026): the Yes/No ticks Orders.SupplierOrderDoors,
# SupplierOrderHardware, SupplierOrderSGA, MaterialsOrdered for open orders; handle lines by style. Mode=Read, counts only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
function Show($title, $sql) { "== $title"; try { Rows $sql | Format-Table -AutoSize | Out-String -Width 260 } catch { "  (failed: $($_.Exception.Message))" } }
$open = "o.OrderStatusID not in (10,13) and o.SalesDate >= Date() - 730"
Show "open orders ticks by order status (dealer = DealerID > 0)" "select o.OrderStatusID as OS, iif(o.DealerID > 0,'dealer','retail') as K, o.SupplierOrderDoors as D, o.SupplierOrderHardware as H, o.SupplierOrderSGA as S, o.MaterialsOrdered as M, count(*) as N from Orders o where $open group by o.OrderStatusID, iif(o.DealerID > 0,'dealer','retail'), o.SupplierOrderDoors, o.SupplierOrderHardware, o.SupplierOrderSGA, o.MaterialsOrdered"
Show "open orders: has handle lines / GDL lines vs ticks" "select iif(exists(select 1 from DoorOrders d where d.OrderID=o.OrderID and d.DoorHandleID > 0),'hdl','no hdl') as Hd, iif(exists(select 1 from DoorOrders d where d.OrderID=o.OrderID and d.DoorProductTypeID=3),'gdl','no gdl') as G, o.SupplierOrderHardware as H, o.SupplierOrderSGA as S, count(*) as N from Orders o where $open group by iif(exists(select 1 from DoorOrders d where d.OrderID=o.OrderID and d.DoorHandleID > 0),'hdl','no hdl'), iif(exists(select 1 from DoorOrders d where d.OrderID=o.OrderID and d.DoorProductTypeID=3),'gdl','no gdl'), o.SupplierOrderHardware, o.SupplierOrderSGA"
Show "open handle lines by handle style x hardware tick" "select d.DoorHandleStyleID as HS, o.SupplierOrderHardware as H, count(*) as Lines, sum(d.DoorQuantity) as Doors from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where $open and d.DoorHandleID > 0 group by d.DoorHandleStyleID, o.SupplierOrderHardware"
Show "open lines product 1 by style supplier/mfg x production status" "select st.DoorMfg as Mfg, d.DoorProductionStatusID as PS, count(*) as Lines from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) left join def_DoorStyles st on st.DoorStyleID = d.DoorStyleID where $open group by st.DoorMfg, d.DoorProductionStatusID"
Show "open type 1 lines: doors tick x production status" "select o.SupplierOrderDoors as D, d.DoorProductionStatusID as PS, count(*) as Lines from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where $open and d.DoorProductTypeID = 1 group by o.SupplierOrderDoors, d.DoorProductionStatusID"
$cn.Close()
