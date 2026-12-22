# READ ONLY. Supplier tracker probe 3 (22 Dec 2026). Door orders (product type 1)
# in Access versus the P.O.s on Andrew's supplier sheet: which open door orders
# are ordered but not on the sheet, which are not sent yet, and what became of
# sheet P.O.s. Same status rule as gidc-ordered-sync.ps1. Mode=Read. Prints
# P.O.s (last name + number, as on the sheet), order numbers, statuses, dates,
# and the door lines of one sample order.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [string] $Sample = "CDC JACOBS 9405")
$ErrorActionPreference = "Stop"
$sheet = @("LAFLEUR 1673","SFD KELLY 611","GILL 98","SFD ROACH 7615","CDC HANSON 1825","CDC LEBOYER 1492","CDC MIMMS REMAKE3 1614","CDC SUPERFINE 744","CDC MINETOS 1804","CDC BLAKEY 179","CDC SWASEY 1842","CDC BRUTZKUS 8704","CDC SHEFFIELD 3144","TURNER 556","MCIVER 1143","SFD ERDMAN 8764","CDC SILVER 985","CDC BINSFELD 1713","CDC KIDD 115","CDC OSHEA 225","CDC WALLS 513","CIN WINKELBACH 3663","CIN CARON 7060","OZDEMIR 17","LAROCHE 13","TITTEL 2111","STEFFAN 410","LAMACA 64","SHP00001","CIN BROOKBANK 1219","CDC MCDEVITT 333","DEL BONO 1701","THOMPSON 3600","MACDONALD 364","GUERTIN","CDC KELLER 144","CIN FRONCZEK 3044","CIN KIRCHGESSNER 7240","KENDALL 15","CDC NAYAK 57","CDC SIEGEL 1114","DRAKE 39","DRAKE 39","SITAL 716","STARRS 374","CDC PULVIRENTI 550","CDC PASAYE 1466","ASHNAEI 51","ASHNAEI 51","HECTOR 1425","CDC PEARSON 2524","ROY 587","TAWS 17378","CIN MAYER 9996","CIN HOSKINS 833","CIN WOO 250","CDC BIGUS 1850","CIN GLOSSNER 7858","COLQUHOUN 20","CASTONGUAY 2167","MCTAVISH 232","APPLEBY 329","APPLEBY 329","SUPPA 21")
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return $out }
function S($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([string]$v).Trim() } }
function D($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([datetime]$v).ToString("yyyy-MM-dd") } }
function Yes($v) { if ($null -eq $v -or $v -is [DBNull]) { return $false }; return [bool]$v }
function PoOf($last, $first, $addr) {
  if ($last -match '^[A-Za-z]{2,4}\s+\S' -and $first -match '^\d+[A-Za-z]?$') { return ("$last $first").ToUpperInvariant() }
  $n = if ($addr -match '^\s*(\d+)') { $Matches[1] } else { "" }
  return ((@($last, $n) | Where-Object { $_ }) -join " ").ToUpperInvariant()
}
$os = @{}; foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $os[[int]$r.OrderStatusID] = S $r.OrderStatusName }
$ps = @{}; $rank = @{}; foreach ($r in (Rows "select DoorProductionStatusID, DoorProductionStatusName, SortOrder from def_DoorProductionStatus")) { $ps[[int]$r.DoorProductionStatusID] = S $r.DoorProductionStatusName; $rank[[int]$r.DoorProductionStatusID] = [int]("0" + (S $r.SortOrder)) }
$recRank = ($rank.Keys | Where-Object { $ps[$_] -eq "Received" } | ForEach-Object { $rank[$_] } | Measure-Object -Minimum).Minimum
$det = @{}
foreach ($r in (Rows "select ps.EstimateID as E, d.ProductTypeDetailID as D, d.ProductTypeDetailValue_DateTime as V, d.ProductTypeDetailValue_Checkbox as C from ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID where ps.ProductTypeID = 1 and d.ProductTypeDetailID in (2,29,30)")) {
  $e = [int]$r.E; if (-not $det.ContainsKey($e)) { $det[$e] = @{} }; $det[$e][[int]$r.D] = $(if ([int]$r.D -eq 2) { S $r.C } else { $r.V }) }
$orders = @{}
foreach ($r in (Rows "select o.OrderID, o.OrderNo, o.EstimateID, o.OrderStatusID, o.SupplierOrderDoors, o.InstallBookedDate, o.SalesDate, e.LastName, e.FirstName, e.Address1 from Orders o left join Estimates e on e.EstimateID = o.EstimateID where o.SalesDate >= Date() - 400")) {
  $r.po = PoOf (S $r.LastName) (S $r.FirstName) (S $r.Address1); $r.st = $os[[int]("0" + (S $r.OrderStatusID))]; $orders[[int]$r.OrderID] = $r }
$lines = @{}
foreach ($r in (Rows "select d.OrderID as O, d.DoorOrderID as L, d.DoorProductionStatusID as P, (select count(*) from DoorOrderPanels p where p.DoorOrderID = d.DoorOrderID) as N from DoorOrders d where d.DoorProductTypeID = 1")) {
  $o = [int]$r.O; if (-not $orders.ContainsKey($o)) { continue }
  if (-not $lines.ContainsKey($o)) { $lines[$o] = @() }; $lines[$o] += $r }
$later = 'In Production|Ready to ship|Received to Warehouse|Install Booked|Completed|Revisit|Invoiced|Paid'
$res = @()
foreach ($oid in $lines.Keys) {
  $o = $orders[$oid]; $x = $det[[int]$o.EstimateID]; if (-not $x) { $x = @{} }
  $c = @{ to_order = 0; ordered = 0; received = 0; reordered = 0 }
  foreach ($l in $lines[$oid]) {
    $pid2 = [int]("0" + (S $l.P)); $n = [int]$l.N; if ($n -lt 1) { $n = 1 }; $pn = $ps[$pid2]
    $st = if ($pn -match 'QC Failed|Reordered') { "reordered" } elseif ($pid2 -and $recRank -and $rank[$pid2] -ge $recRank) { "received" } elseif ($o.st -match $later) { "received" }
          elseif ($pn -eq "Ordered" -or $o.st -match 'Order Sent' -or (Yes $o.SupplierOrderDoors)) { "ordered" } else { "to_order" }
    $c[$st] += $n }
  $res += [pscustomobject]@{ po = $o.po; no = S $o.OrderNo; status = $o.st; sales = D $o.SalesDate; tick = (Yes $o.SupplierOrderDoors); ordDetail = $x[2]
    arrival = D $x[29]; cut = D $x[30]; install = D $o.InstallBookedDate; to_order = $c.to_order; ordered = $c.ordered; received = $c.received; reordered = $c.reordered; onSheet = ($sheet -contains $o.po) }
}
$closed = 'Completed|Cancelled|Invoiced'
"== A. OPEN, doors ordered (not all received), NOT on the sheet"
$res | Where-Object { -not $_.onSheet -and $_.status -notmatch $closed -and ($_.ordered + $_.reordered) -gt 0 } | Sort-Object sales | Format-Table po,no,status,sales,tick,ordDetail,arrival,cut,install,ordered,received,reordered -AutoSize | Out-String -Width 250
"== B. OPEN, doors NOT SENT yet (to order > 0)"
$res | Where-Object { $_.status -notmatch $closed -and $_.to_order -gt 0 } | Sort-Object sales | Format-Table po,no,status,sales,tick,ordDetail,arrival,cut,install,to_order,ordered,received,onSheet -AutoSize | Out-String -Width 250
"== C. ON THE SHEET: Access state"
foreach ($t in $sheet) { $m = @($res | Where-Object { $_.po -eq $t -or ($t -eq 'GUERTIN' -and $_.po -like 'GUERTIN *') })
  if (-not $m) { "  {0}: NOT FOUND" -f $t; continue }
  foreach ($r in $m) { "  {0}: {1} {2} | to_order {3} ordered {4} received {5} reordered {6} | arrival {7} cut {8} install {9}" -f $t, $r.no, $r.status, $r.to_order, $r.ordered, $r.received, $r.reordered, $r.arrival, $r.cut, $r.install } }
"== D. counts"
"  open orders with doors: " + @($res | Where-Object { $_.status -notmatch $closed }).Count
"== E. door lines of $Sample"
$so = $orders.Values | Where-Object { $_.po -eq $Sample } | Select-Object -First 1
if ($so) {
  $sty = @{}; foreach ($r in (Rows "select * from def_DoorStyles")) { $nm = @(); foreach ($k in $r.Keys) { if ($k -match 'Name' -and (S $r[$k])) { $nm += "$k=" + (S $r[$k]) } }; $sty[[int]$r.DoorStyleID] = ($nm -join "; ") }
  "  style fields example: " + ($sty.Values | Select-Object -First 1)
  $ty = @{}; foreach ($r in (Rows "select DoorTypeID, DoorType from def_DoorTypes")) { $ty[[int]$r.DoorTypeID] = S $r.DoorType }
  foreach ($l in (Rows "select * from DoorOrders where OrderID = $($so.OrderID) and DoorProductTypeID = 1 order by DoorOpeningNumber")) {
    $p = Rows "select DoorStyleID, DoorPosition from DoorOrderPanels where DoorOrderID = $($l.DoorOrderID)"
    $sn = (@($p | ForEach-Object { $sty[[int]("0"+(S $_.DoorStyleID))] }) | Select-Object -Unique) -join " / "
    "  opening " + (S $l.DoorOpeningNumber) + " | " + $ty[[int]("0"+(S $l.DoorTypeID))] + " | order " + (S $l.DoorOrderWidth) + " x " + (S $l.DoorOrderHeight) + " | opening " + (S $l.DoorOpeningWidth) + " x " + (S $l.DoorOpeningHeight) + " | thick " + (S $l.DoorOrderThickness) + " | core " + (S $l.DoorCore) + " | qty " + (S $l.DoorQuantity) + " | panels " + $p.Count + " | cut " + (S $l.DoorPanelCutWidth) + " x " + (S $l.DoorPanelCutHeight) + " | style " + $sn + " | status " + $ps[[int]("0"+(S $l.DoorProductionStatusID))]
  }
}
$cn.Close()
