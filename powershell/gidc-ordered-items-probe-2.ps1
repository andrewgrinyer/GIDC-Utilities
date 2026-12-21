# READ ONLY. Ordered items dashboard probe 2 (20 Dec 2026): suppliers on styles and handles,
# Orders.SupplierOrder* fields for open orders. Mode=Read, writes nothing, counts and lookup names only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
function Show($title, $sql) { "== $title"; try { Rows $sql | Format-Table -AutoSize | Out-String -Width 260 } catch { "  (failed: $($_.Exception.Message))" } }
$open = "o.OrderStatusID not in (10,13) and o.SalesDate >= Date() - 730"
Show "field types Orders.SupplierOrder*, MaterialsOrdered (top 1 non null each)" "select top 5 SupplierOrderDoors, SupplierOrderHardware, SupplierOrderSGA, MaterialsOrdered, DealerID from Orders where SupplierOrderDoors is not null or SupplierOrderHardware is not null or SupplierOrderSGA is not null order by OrderID desc"
Show "open orders: SupplierOrderDoors filled? by order status" "select o.OrderStatusID as OS, iif(o.SupplierOrderDoors is null,'blank','set') as Doors, iif(o.SupplierOrderHardware is null,'blank','set') as Hdw, iif(o.SupplierOrderSGA is null,'blank','set') as SGA, iif(o.MaterialsOrdered is null,'blank',cstr(o.MaterialsOrdered)) as Mat, count(*) as N from Orders o where $open group by o.OrderStatusID, iif(o.SupplierOrderDoors is null,'blank','set'), iif(o.SupplierOrderHardware is null,'blank','set'), iif(o.SupplierOrderSGA is null,'blank','set'), iif(o.MaterialsOrdered is null,'blank',cstr(o.MaterialsOrdered))"
Show "open orders dealer vs retail by order status" "select o.OrderStatusID as OS, iif(nz(o.DealerID,0)=0,'retail','dealer') as K, count(*) as N from Orders o where $open group by o.OrderStatusID, iif(nz(o.DealerID,0)=0,'retail','dealer')"
Show "def_DoorStyles DoorSupplier / DoorMfg counts" "select DoorProductTypeID as PT, DoorSupplier, DoorMfg, count(*) as N from def_DoorStyles group by DoorProductTypeID, DoorSupplier, DoorMfg"
Show "open lines by product type x style supplier x production status" "select d.DoorProductTypeID as PT, s.DoorSupplier as Sup, d.DoorProductionStatusID as PS, count(*) as Lines, sum(d.DoorQuantity) as Doors from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) left join def_DoorStyles s on s.DoorStyleID = d.DoorStyleID where $open group by d.DoorProductTypeID, s.DoorSupplier, d.DoorProductionStatusID"
Show "open lines by order status x production status (type 1)" "select o.OrderStatusID as OS, d.DoorProductionStatusID as PS, count(*) as Lines from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where $open and d.DoorProductTypeID = 1 group by o.OrderStatusID, d.DoorProductionStatusID"
Show "open lines by order status x production status (type 3 GDL)" "select o.OrderStatusID as OS, d.DoorProductionStatusID as PS, count(*) as Lines from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where $open and d.DoorProductTypeID = 3 group by o.OrderStatusID, d.DoorProductionStatusID"
Show "def_DoorHandles all" "select DoorHandleID, DoorHandle, DoorHandleSupplier, Active from def_DoorHandles"
Show "def_DoorHandleTypes all" "select DoorHandleTypeID, DoorHandleType from def_DoorHandleTypes"
Show "def_DoorHandleStyles all" "select * from def_DoorHandleStyles"
Show "open lines with a handle, by handle supplier x order status" "select h.DoorHandleSupplier as Sup, o.OrderStatusID as OS, count(*) as Lines from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) inner join def_DoorHandles h on h.DoorHandleID = d.DoorHandleID where $open and nz(d.DoorHandleID,0) > 0 group by h.DoorHandleSupplier, o.OrderStatusID"
Show "def_DoorTrimStyles" "select * from def_DoorTrimStyles"
Show "def_DoorColours supplier counts" "select DoorSupplier, count(*) as N from def_DoorColours group by DoorSupplier"
Show "def_Dealers columns sample count" "select count(*) as N from def_Dealers"
$cn.Close()
