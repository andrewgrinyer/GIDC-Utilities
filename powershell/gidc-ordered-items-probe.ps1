# READ ONLY. Ordered items dashboard probe (Andrew 20 Dec 2026): where Access keeps
# vendors, hardware orders, GDL status and shipped/installed for open orders.
# Opens the back end with Mode=Read, writes nothing. Prints table/column names and counts only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
function Show($title, $sql) { "== $title"; try { Rows $sql | Format-Table -AutoSize | Out-String -Width 260 } catch { "  (failed: $($_.Exception.Message))" } }

# every table and its columns, for tables that could hold vendors, hardware, POs, shipping
$tabs = @(); $rs = $cn.OpenSchema(20); while (-not $rs.EOF) { if ($rs.Fields.Item("TABLE_TYPE").Value -eq "TABLE") { $tabs += $rs.Fields.Item("TABLE_NAME").Value }; $rs.MoveNext() }; $rs.Close()
"== ALL TABLES ($($tabs.Count))"; ($tabs | Sort-Object) -join ", "
$cols = @{}; $rs = $cn.OpenSchema(4); while (-not $rs.EOF) { $t = $rs.Fields.Item("TABLE_NAME").Value; if (-not $cols[$t]) { $cols[$t] = @() }; $cols[$t] += $rs.Fields.Item("COLUMN_NAME").Value; $rs.MoveNext() }; $rs.Close()
"== COLUMNS of tables matching vendor/supplier/manufacturer/hardware/purchase/PO/ship/paint/style/product/status"
foreach ($t in ($tabs | Sort-Object)) { if ($t -match '(?i)vend|supp|manuf|mfg|hard|purch|^po|_po|ship|paint|style|product|status|handle|hinge|track|order') { "  $t : " + ($cols[$t] -join ", ") } }
"== COLUMNS in any table with vendor/supplier/manufacturer/ship/received/ordered in the name"
foreach ($t in ($tabs | Sort-Object)) { $m = @($cols[$t] | Where-Object { $_ -match '(?i)vend|supp|manuf|mfg|ship|receiv|ordered|orderdate|PO' }); if ($m) { "  $t : " + ($m -join ", ") } }

Show "def_ProductTypes" "select * from def_ProductTypes"
Show "def_OrderStatus" "select * from def_OrderStatus"
Show "def_DoorProductionStatus" "select * from def_DoorProductionStatus order by ProductTypeID, SortOrder"
Show "def_DoorOrderStatus" "select * from def_DoorOrderStatus"
Show "def_DoorStyles: count per DoorStyleMfgName (top 40)" "select top 40 DoorStyleMfgName, count(*) as N from def_DoorStyles group by DoorStyleMfgName order by count(*) desc"

$open = "o.OrderStatusID not in (10,13)"
Show "Orders with door lines, by order status (sold last 2 years)" "select o.OrderStatusID as OS, count(*) as N from Orders o where o.SalesDate >= Date() - 730 and exists (select 1 from DoorOrders d where d.OrderID = o.OrderID) group by o.OrderStatusID"
Show "Open order door lines by product type x production status (sold last 2 years, order not Completed/Cancelled)" "select d.DoorProductTypeID as PT, d.DoorProductionStatusID as PS, count(*) as Lines, sum(d.DoorQuantity) as Doors from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where o.SalesDate >= Date() - 730 and $open group by d.DoorProductTypeID, d.DoorProductionStatusID"
Show "Open order door lines by order status x product type" "select o.OrderStatusID as OS, d.DoorProductTypeID as PT, count(*) as Lines from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where o.SalesDate >= Date() - 730 and $open group by o.OrderStatusID, d.DoorProductTypeID"
Show "Open order door lines by DoorOrderStatusID x product type" "select d.DoorOrderStatusID as DOS, d.DoorProductTypeID as PT, count(*) as Lines from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where o.SalesDate >= Date() - 730 and $open group by d.DoorOrderStatusID, d.DoorProductTypeID"
Show "Open order door lines per style maker (DoorStyleMfgName) x product type" "select s.DoorStyleMfgName as Mfg, d.DoorProductTypeID as PT, count(*) as Lines from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) left join def_DoorStyles s on s.DoorStyleID = d.DoorStyleID where o.SalesDate >= Date() - 730 and $open group by s.DoorStyleMfgName, d.DoorProductTypeID"
Show "Open order lines per handle type / finish (top 30)" "select top 30 d.DoorHandleTypeID as HT, d.DoorHandleFinishID as HF, count(*) as Lines from DoorOrders d inner join Orders o on o.OrderID = d.OrderID where o.SalesDate >= Date() - 730 and $open group by d.DoorHandleTypeID, d.DoorHandleFinishID order by count(*) desc"
foreach ($t in $tabs) { if ($t -match '(?i)hard|handle|vend|supp|purch|paint') { Show "sample $t (top 3, ids only shown as is)" "select top 3 * from [$t]" } }
"== DoorOrders columns"; $cols["DoorOrders"] -join ", "
"== Orders columns"; $cols["Orders"] -join ", "
$cn.Close()
