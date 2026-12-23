# =====================================================================
#  GIDC  ·  Supplier Handle Orders, the Access read   (22 Dec 2026)
#  Dot sourced by gidc-supplier-sync.ps1 (uses its helpers: Open-Db, Rows,
#  Names, Str, Int0, Num, Day, Lit, PoOf, $Database, $DaysBack, $OrderSkip).
#  READS ONLY. Nothing here writes Access.
#
#  Andrew, 22 Dec 2026 (thread "Build handle hardware supplier tool"):
#   * handles are split between Cedar Shoppe and Elmira order by order (not
#     by handle type); an admin picks the vendor on the staff page
#   * the handle order status is the "Hardware Ordered" radio button on the
#     order screen (door product detail 3: 1 Yes, 2 No, 3 N/A), never the
#     order status. N/A = no handles: the order is left out
#   * only orders with handles picked: a DoorOrders line with a handle that
#     is not Customer Supplied
#   * a job marked complete, or with its install date in the past, is left out
# =====================================================================
function Read-Handles {
  $cn = Open-Db $Database
  try {
    $os = Names $cn "select OrderStatusID, OrderStatusName from def_OrderStatus" "OrderStatusID" "OrderStatusName"
    $hTypes = Names $cn "select DoorHandleTypeID, DoorHandleType from def_DoorHandleTypes" "DoorHandleTypeID" "DoorHandleType"
    $hNames = Names $cn "select DoorHandleID, DoorHandle from def_DoorHandles" "DoorHandleID" "DoorHandle"
    $hFin = Names $cn "select DoorHandleFinishID, DoorHandleFinish from def_DoorHandleFinishes" "DoorHandleFinishID" "DoorHandleFinish"
    $since = Lit ((Get-Date).Date.AddDays(-$DaysBack))
    $orders = @{}
    foreach ($r in (Rows $cn "select o.OrderID, o.OrderNo, o.EstimateID, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, e.LastName, e.FirstName, e.Address1
                                from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID where o.SalesDate >= $since")) {
      $n = if (Blank $r["OrderStatusID"]) { "" } else { $os[[int]$r["OrderStatusID"]] }
      if ($n -match $OrderSkip) { continue }
      $inst = Day $r["InstallBookedDate"]
      if ($inst -and $inst -lt (Get-Date).ToString("yyyy-MM-dd")) { continue }
      $r["_status"] = $n; $orders[[int]$r["OrderID"]] = $r
    }
    $hw = @{}; $dates = @{}
    foreach ($r in (Rows $cn "select ps.EstimateID as E, d.ProductTypeDetailID as D, d.ProductTypeDetailValue_Checkbox as C, d.ProductTypeDetailValue_DateTime as V
                                from (ProductsSelectedDetails as d inner join ProductsSelected as ps on ps.ProductSelectedID = d.ProductSelectedID)
                                inner join Orders as o on o.EstimateID = ps.EstimateID
                               where ps.ProductTypeID = 1 and (d.ProductTypeDetailID = 3 or d.ProductTypeDetailID in (30, 33)) and o.SalesDate >= $since")) {
      $e = Int0 $r["E"]; $d = Int0 $r["D"]
      if ($d -eq 3) { $hw[$e] = Int0 $r["C"] } else { if (-not $dates.ContainsKey($e)) { $dates[$e] = @{} }; $dates[$e][$d] = Day $r["V"] }
    }
    $dl = Rows $cn "select d.OrderID, d.DoorOrderID, d.DoorOpeningNumber, d.DoorQuantity, d.DoorHandleID, d.DoorHandleTypeID, d.DoorHandleFinishID
                      from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID
                     where o.SalesDate >= $since and d.DoorHandleID > 0 order by d.OrderID, d.DoorOpeningNumber"
  } finally { $cn.Close() }

  $by = @{}
  foreach ($l in $dl) {
    $oid = Int0 $l["OrderID"]; if (-not $orders[$oid]) { continue }
    if ($hTypes[(Int0 $l["DoorHandleTypeID"])] -match 'Customer Supplied') { continue }
    if (-not $by.ContainsKey($oid)) { $by[$oid] = New-Object System.Collections.ArrayList }
    [void]$by[$oid].Add($l)
  }
  $out = New-Object System.Collections.ArrayList
  foreach ($oid in $by.Keys) {
    $o = $orders[$oid]; $e = Int0 $o["EstimateID"]; $v = $hw[$e]
    if ($v -eq 3) { continue }                         # N/A: no handles
    $x = $dates[$e]; if (-not $x) { $x = @{} }
    $lines = New-Object System.Collections.ArrayList; $n = 0
    foreach ($l in $by[$oid]) {
      $q = Num $l["DoorQuantity"]; if ($null -eq $q -or $q -le 0) { $q = 1 }; $n += [int]$q
      [void]$lines.Add([ordered]@{ opening = Str $l["DoorOpeningNumber"]; type = $hTypes[(Int0 $l["DoorHandleTypeID"])]
                                   handle = $hNames[(Int0 $l["DoorHandleID"])]; finish = $hFin[(Int0 $l["DoorHandleFinishID"])]; qty = [int]$q })
    }
    [void]$out.Add([ordered]@{
      order_no = Str $o["OrderNo"]; order_id = $oid; po = PoOf (Str $o["LastName"]) (Str $o["FirstName"]) (Str $o["Address1"])
      order_status = $o["_status"]; sent = ($v -eq 1); received = $false
      hw = $(switch ($v) { 1 { "Yes" } 2 { "No" } default { "" } })
      sales_date = Day $o["SalesDate"]; install = Day $o["InstallBookedDate"]; cut = $x[30]; pack = $x[33]
      doors = $n; lines = @($lines) })
  }
  return , $out
}
