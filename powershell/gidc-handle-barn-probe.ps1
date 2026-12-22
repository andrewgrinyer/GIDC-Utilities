# READ ONLY (Mode=Read). 22 Dec 2026: the five orders with Hardware Ordered =
# Yes but no handle picked. Every filled DoorOrders column of each line, the
# door type names, and the order's door product detail ticks.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [string] $Orders = "5216,5214,5159,5135,5130")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return $out }
$types = @{}; foreach ($r in (Rows "select DoorTypeID, DoorType from def_DoorTypes")) { $types["$($r.DoorTypeID)"] = $r.DoorType }
$ht = @{}; foreach ($r in (Rows "select DoorHandleTypeID, DoorHandleType from def_DoorHandleTypes")) { $ht["$($r.DoorHandleTypeID)"] = $r.DoorHandleType }
foreach ($no in $Orders.Split(',')) {
  $o = @(Rows "select o.OrderID, o.OrderNo, o.EstimateID, e.LastName from Orders o left join Estimates e on e.EstimateID = o.EstimateID where o.OrderNo = $no")
  if (-not $o) { "== $no not found"; continue }
  $o = $o[0]; "== order $no $($o.LastName)"
  foreach ($d in (Rows "select t.ProductTypeDetailName as N, d.ProductTypeDetailValue_Checkbox as C, d.ProductTypeDetailValue_Text as T, p.ProductTypeID as P from (ProductsSelectedDetails d inner join ProductsSelected p on p.ProductSelectedID = d.ProductSelectedID) inner join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where p.EstimateID = $($o.EstimateID) and d.ProductTypeDetailValue_Checkbox is not null")) {
    "  detail pt$($d.P) $($d.N) = $($d.C) $($d.T)" }
  foreach ($p in (Rows "select p.ProductTypeID, t.ProductTypeName from ProductsSelected p left join def_ProductTypes t on t.ProductTypeID = p.ProductTypeID where p.EstimateID = $($o.EstimateID)")) { "  product $($p.ProductTypeID) $($p.ProductTypeName)" }
  foreach ($l in (Rows "select * from DoorOrders where OrderID = $($o.OrderID) order by DoorOpeningNumber")) {
    $f = @(); foreach ($k in $l.Keys) { $v = $l[$k]; if ($null -ne $v -and -not ($v -is [DBNull]) -and "$v" -ne "" -and "$v" -ne "0" -and "$v" -ne "False") { $f += "$k=$v" } }
    "  line type=" + $types["$($l.DoorTypeID)"] + " handletype=" + $ht["$($l.DoorHandleTypeID)"] + " | " + ($f -join "; ")
  }
}
$cn.Close()
