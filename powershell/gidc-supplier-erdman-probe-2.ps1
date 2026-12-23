# READ ONLY. Supplier tracker probe 6 (22 Dec 2026). SFD Erdman 8764 is Access
# order 5181 (OrderID 5183, Order Sent) but probe 3 did not list it with the
# door orders. Shows its door lines' product type, door type, status, style
# and the door dates rows, to see why. Mode=Read.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [int] $OrderID = 5183)
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return $out }
function S($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([string]$v).Trim() } }
"== door lines by product type / door type / production status"
foreach ($r in (Rows "select DoorProductTypeID as PT, DoorTypeID as T, DoorProductionStatusID as P, count(*) as N from DoorOrders where OrderID = $OrderID group by DoorProductTypeID, DoorTypeID, DoorProductionStatusID")) {
  "  product type {0} door type {1} status {2}: {3} lines" -f (S $r.PT), (S $r.T), (S $r.P), (S $r.N) }
"== ProductsSelected rows of its estimate"
foreach ($r in (Rows "select ps.ProductSelectedID, ps.ProductTypeID from ProductsSelected ps inner join Orders o on o.EstimateID = ps.EstimateID where o.OrderID = $OrderID")) {
  "  ProductSelectedID {0} type {1}" -f (S $r.ProductSelectedID), (S $r.ProductTypeID)
  foreach ($d in (Rows ("select ProductTypeDetailID, ProductTypeDetailValue_DateTime, ProductTypeDetailValue_Text from ProductsSelectedDetails where ProductSelectedID = " + [int]$r.ProductSelectedID + " and ProductTypeDetailID in (28,29,30,31,32,33)"))) {
    "     detail {0}: {1} / {2}" -f (S $d.ProductTypeDetailID), (S $d.ProductTypeDetailValue_DateTime), (S $d.ProductTypeDetailValue_Text) } }
"== order"
foreach ($r in (Rows "select OrderNo, OrderStatusID, SalesDate, SupplierOrderDoors, InstallBookedDate from Orders where OrderID = $OrderID")) { "  " + (($r.Keys | ForEach-Object { "$_=" + (S $r[$_]) }) -join "; ") }
$cn.Close()
