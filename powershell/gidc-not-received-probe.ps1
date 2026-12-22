# READ ONLY. Doors not received yet (22 Dec 2026, Andrew): every open order whose
# Schedule Cut Date (door product detail 30) is on or before -Until, with each
# door line not yet Received. Elmira doors (product type 1 / 0) and GDL lines
# (product type 2 / 3, Concept SGA) both listed, GDL marked. Mode=Read; changes
# nothing. Prints one JSON block between markers for the report.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [string] $Until = "2027-01-04", [int] $DaysBack = 400)
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Num($v) { if (Blank $v) { return $null }; try { return [double]$v } catch { return $null } }
function Int0($v) { $n = Num $v; if ($null -eq $n) { return 0 }; return [int]$n }
function Yes($v) { if (Blank $v) { return $false }; try { return [bool]$v } catch { return $false } }
function Day($v) { if (Blank $v) { return $null }; try { return ([datetime]$v).ToString("yyyy-MM-dd") } catch { return $null } }
function NoteDay($t, $v) {
  if (-not (Blank $v)) { return Day $v }
  $s = ([string]$t).Trim(); if (-not $s) { return $null }
  $d = [datetime]::MinValue
  if ([datetime]::TryParseExact($s, [string[]]@('dd-MMM-yy','d-MMM-yy','dd-MMM-yyyy','d-MMM-yyyy','M/d/yyyy','M/d/yy','yyyy-MM-dd'), $inv, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return $d.ToString("yyyy-MM-dd") }
  return $s
}
function PoOf($last, $first, $addr) {
  if ($last -match '^[A-Za-z]{2,4}\s+\S' -and $first -match '^\d+[A-Za-z]?$') { return ("$last $first").ToUpperInvariant() }
  $n = if ($addr -match '^\s*(\d+)') { $Matches[1] } else { "" }
  return ((@($last, $n) | Where-Object { $_ }) -join " ").ToUpperInvariant()
}
$cn = New-Object -ComObject ADODB.Connection
$opened = $false
foreach ($ver in @("16.0", "12.0")) { if (-not $opened) { try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true } catch { } } }
if (-not $opened) { throw "Could not open $Database" }
function Rows($sql) {
  $out = New-Object System.Collections.Generic.List[object]; $rs = $cn.Execute($sql)
  while (-not $rs.EOF) { $h = @{}; for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }; $out.Add($h); $rs.MoveNext() }
  $rs.Close(); return , $out }
function Names($sql, $id, $name) { $m = @{}; foreach ($r in (Rows $sql)) { if (-not (Blank $r[$id])) { $m[[int]$r[$id]] = Str $r[$name] } }; return $m }
$until = [datetime]::ParseExact($Until, "yyyy-MM-dd", $inv)
$since = "#" + (Get-Date).Date.AddDays(-$DaysBack).ToString("MM/dd/yyyy", $inv) + "#"
$ps = Names "select DoorProductionStatusID, DoorProductionStatusName from def_DoorProductionStatus" "DoorProductionStatusID" "DoorProductionStatusName"
$psRank = @{}; foreach ($r in (Rows "select DoorProductionStatusID, SortOrder from def_DoorProductionStatus")) { $psRank[[int]$r["DoorProductionStatusID"]] = Int0 $r["SortOrder"] }
$recRank = @{}; foreach ($k in $ps.Keys) { if ($ps[$k] -eq "Received") { } }
$receivedIds = @($ps.Keys | Where-Object { $ps[$_] -eq "Received" })
$os = Names "select OrderStatusID, OrderStatusName from def_OrderStatus" "OrderStatusID" "OrderStatusName"
$types = Names "select DoorTypeID, DoorType from def_DoorTypes" "DoorTypeID" "DoorType"
$styles = @{}; foreach ($r in (Rows "select * from def_DoorStyles")) {
  $n = Str $r["DoorStyleMktgName"]; if (-not $n) { $n = Str $r["DoorStyleMfgName"] }
  $styles[[int]$r["DoorStyleID"]] = @{ name = $n; maker = (Str $r["DoorMfg"]); pt = (Int0 $r["DoorProductTypeID"]) } }
"status names: " + (($ps.Keys | Sort-Object | ForEach-Object { "$_=" + $ps[$_] + "(" + $psRank[$_] + ")" }) -join ", ")
$orders = @{}
foreach ($r in (Rows "select o.OrderID, o.OrderNo, o.EstimateID, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, o.SupplierOrderDoors, o.SupplierOrderSGA,
                             e.LastName, e.FirstName, e.Address1, e.City
                        from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID where o.SalesDate >= $since")) {
  $n = if (Blank $r["OrderStatusID"]) { "" } else { $os[[int]$r["OrderStatusID"]] }
  if ($n -match 'complet|cancel|invoic') { continue }
  $r["_status"] = $n; $orders[[int]$r["OrderID"]] = $r }
$det = @{}
foreach ($r in (Rows "select ps.EstimateID as E, ps.ProductTypeID as P, d.ProductTypeDetailID as D, d.ProductTypeDetailValue_DateTime as V, d.ProductTypeDetailValue_Text as T
                        from (ProductsSelectedDetails as d inner join ProductsSelected as ps on ps.ProductSelectedID = d.ProductSelectedID)
                        inner join Orders as o on o.EstimateID = ps.EstimateID
                       where o.SalesDate >= $since and ((ps.ProductTypeID = 1 and (d.ProductTypeDetailID = 2 or d.ProductTypeDetailID between 28 and 33)) or (ps.ProductTypeID = 3 and d.ProductTypeDetailID between 12 and 14))")) {
  $e = Int0 $r["E"]; if (-not $det.ContainsKey($e)) { $det[$e] = @{} }
  $k = "{0}:{1}" -f (Int0 $r["P"]), (Int0 $r["D"])
  $det[$e][$k] = if ($k -eq "1:2") { NoteDay $r["T"] $r["V"] } elseif (Blank $r["V"]) { Str $r["T"] } else { Day $r["V"] } }
$panels = @{}
foreach ($r in (Rows "select p.DoorOrderID as L, p.DoorStyleID as S from (DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID)
                        inner join Orders as o on o.OrderID = d.OrderID where o.SalesDate >= $since")) {
  $l = Int0 $r["L"]; if (-not $panels.ContainsKey($l)) { $panels[$l] = New-Object System.Collections.ArrayList }; [void]$panels[$l].Add((Int0 $r["S"])) }
$dl = Rows "select d.* from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID where o.SalesDate >= $since order by d.OrderID, d.DoorOpeningNumber"
$cn.Close()
$by = @{}
foreach ($l in $dl) { $oid = Int0 $l["OrderID"]; if (-not $orders[$oid]) { continue }; if (-not $by.ContainsKey($oid)) { $by[$oid] = New-Object System.Collections.ArrayList }; [void]$by[$oid].Add($l) }
$out = New-Object System.Collections.ArrayList
$later = 'in production|ready to ship|received to warehouse|install booked|revisit|paid'
foreach ($oid in $by.Keys) {
  $o = $orders[$oid]; $x = $det[(Int0 $o["EstimateID"])]; if (-not $x) { $x = @{} }
  $cut = $x["1:30"]
  if (-not $cut) { continue }
  if ([datetime]::ParseExact($cut, "yyyy-MM-dd", $inv) -gt $until) { continue }
  $isLater = $o["_status"] -match $later
  $lines = New-Object System.Collections.ArrayList
  foreach ($l in $by[$oid]) {
    $pt = Int0 $l["DoorProductTypeID"]; $p = $panels[(Int0 $l["DoorOrderID"])]
    $gdl = $pt -in @(2, 3) -or ($p -and @($p | Where-Object { $styles[[int]$_] -and $styles[[int]$_].pt -in @(2, 3) }).Count)
    $pid2 = Int0 $l["DoorProductionStatusID"]; $pn = $ps[$pid2]
    $recR = @($receivedIds | Where-Object { $psRank[$_] } | ForEach-Object { $psRank[$_] } | Measure-Object -Minimum).Minimum
    $isRec = $pn -match 'Received|Ready for Install|Primed|Painted|Sanded|QC Completed|Cut' -and $pn -notmatch 'QC Failed|Reordered'
    if (-not $isRec -and $pid2 -and $recR -and $psRank[$pid2] -ge $recR -and $pn -notmatch 'QC Failed|Reordered') { $isRec = $true }
    $sn = @(); if ($p) { foreach ($s in ($p | Select-Object -Unique)) { $st = $styles[[int]$s]; if ($st) { $sn += $st.name } } }
    $style = ($sn | Select-Object -Unique) -join " / "; if ($gdl -and (Str $l["DoorStyleModelList"])) { $style = (Str $l["DoorStyleModelList"]) -replace '^Glassade\b', 'Glissade' }
    $qty = if ($p) { $p.Count } else { Int0 $l["DoorQuantity"] }
    [void]$lines.Add([ordered]@{ opening = Str $l["DoorOpeningNumber"]; type = $types[(Int0 $l["DoorTypeID"])]; style = $style
      w = Num $l["DoorOrderWidth"]; h = Num $l["DoorOrderHeight"]; ow = Num $l["DoorOpeningWidth"]; oh = Num $l["DoorOpeningHeight"]
      thick = Str $l["DoorOrderThickness"]; core = Str $l["DoorCore"]; qty = $qty; status = $pn; gdl = [bool]$gdl; rec = [bool]$isRec; orderLater = [bool]$isLater })
  }
  [void]$out.Add([ordered]@{ order_no = Str $o["OrderNo"]; po = PoOf (Str $o["LastName"]) (Str $o["FirstName"]) (Str $o["Address1"]); city = Str $o["City"]
    status = $o["_status"]; doors_tick = (Yes $o["SupplierOrderDoors"]); sga_tick = (Yes $o["SupplierOrderSGA"]); sales = Day $o["SalesDate"]; ordered_on = $x["1:2"]
    eta = $x["1:28"]; arrival = $x["1:29"]; cut = $cut; prime = $x["1:31"]; paint = $x["1:32"]; pack = $x["1:33"]; install = Day $o["InstallBookedDate"]
    gdl_dates = ("{0} | {1} | {2}" -f $x["3:12"], $x["3:13"], $x["3:14"]); lines = @($lines) })
}
"orders with cut on or before ${Until}: " + $out.Count
"===JSON START==="
$out | ConvertTo-Json -Depth 6 -Compress
"===JSON END==="
