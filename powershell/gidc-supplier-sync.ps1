# =====================================================================
#  GIDC  ·  Supplier Door Orders server program   (Tools 3.83, 22 Dec 2026)
#
#  Andrew, 22 Dec 2026: a tracker of every door order with Elmira. The
#  supplier enters and updates dates; ONLY a Grinyer admin approves them;
#  approving writes the new Arrival Date and, ticked, the Cut, Prime,
#  Paint and Packaging dates into Access.
#
#  This program does two things:
#   1. READS Access (Mode=Read) every $ReadSeconds: every order sold in the
#      last $DaysBack days with interior door lines (product type 1) that is
#      not Completed, Cancelled or Invoiced: P.O., order status, whether the
#      doors were sent to the supplier and received, the door dates
#      (Arrival 29, Schedule Cut 30, Prime 31, Paint 32, Packaging 33), the
#      install date and the door lines. Sent to Supabase when anything
#      changed (supplier-sync edge function, sup_access_load).
#   2. WRITES approved date moves into Access every $MoveSeconds, the way
#      Andrew asked on 16 Dec: the waiting moves are first downloaded in one
#      move and saved to a file on this server (C:\GIDC\supplier\incoming),
#      checked, and only then is Access opened by its LOCAL path on this
#      server's own disk and written in ONE transaction per order: every
#      ticked date or none. Each date is read back before the commit, and
#      again with Access opened fresh before Written is reported. A copy of
#      Grinyer_be.accdb is kept first (C:\GIDC\supplier\backups, one per
#      hour that has a write, last $KeepBackups). Every change is logged
#      with the old value (C:\GIDC\supplier\access-writes.csv).
#
#  WHAT IT WRITES, AND ONLY THIS
#    ProductsSelectedDetails rows of the order's door product (product type
#    1), details 29 Arrival Date, 30 Schedule Cut Date, 31 Scheduled Prime
#    Date, 32 Scheduled Paint Date, 33 Packaging Date: the DateTime value and
#    the Text value beside it, in the front end's own form (14-Jan-27).
#    It never adds a row: an order missing a date row is refused and
#    reported. It never touches the install date.
#
#  STATUS RULE (the same as Ordered Items, gidc-ordered-sync.ps1)
#    received  every door line Received or further, or the order In
#              Production or later
#    sent      a line Ordered or further, the order Order Sent or later, or
#              the order's Doors Ordered tick (SupplierOrderDoors)
#
#  START HERE. See what it would send, write nothing:
#      .\gidc-supplier-sync.ps1 -WhatIf -Once
#  Send, never write Access:
#      .\gidc-supplier-sync.ps1 -NoWrite
#  Test the writer on a COPY (never the live file):
#      .\gidc-supplier-sync.ps1 -TestDatabase "D:\...\TEST\Grinyer_be TEST.accdb" -MoveFile moves.json -Once
#  Needs GIDC_KPI_KEY like the other syncs, sql/supplier-orders.sql and the
#  supplier-sync edge function.
# =====================================================================
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database      = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",        # read
  [string] $WriteDatabase = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",   # write, local disk only
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $WorkDir = "C:\GIDC\supplier",
  [string] $LogDir  = "C:\GIDC\logs",
  [int] $DaysBack = 400,
  [int] $ReadSeconds = 120,
  [int] $MoveSeconds = 15,
  [int] $KeepBackups = 24,
  [string] $TestDatabase = "",   # read AND write this COPY of Access instead
  [string] $MoveFile = "",       # test: write the moves in this file, report nothing to Supabase
  [switch] $Once,
  [switch] $NoWrite,
  [string] $ShowPo = "",         # dry run: also print the order with this P.O.
  [switch] $ShowGdl,             # dry run: print every open sent GDL order in full (JSON)
  [switch] $Gdl                  # also send the Concept SGA (GDL) list; only once supplier-gdl.sql and the new supplier-sync function are in
)
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$dry = -not $PSCmdlet.ShouldProcess("Supabase and Access", "send and write")
if (-not $Key) { $Key = [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "Machine") }
if ($TestDatabase) { $Database = $TestDatabase; $WriteDatabase = $TestDatabase }

$OrderSkip  = 'complet|cancel|invoic'
$OrderLater = 'in production|ready to ship|received to warehouse|install booked|revisit|paid'
$OrderSent  = 'order sent'
$DETAIL = [ordered]@{ arrival = 29; cut = 30; prime = 31; paint = 32; pack = 33 }

function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Log($m) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "supplier-sync.log"
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Num($v) { if (Blank $v) { return $null }; try { return [double]$v } catch { return $null } }
function Int0($v) { $n = Num $v; if ($null -eq $n) { return 0 }; return [int]$n }
function Yes($v) { if (Blank $v) { return $false }; try { return [bool]$v } catch { return $false } }
# a date typed as text in a front end note: 21-Dec-26, 21-Dec-2026, 12/21/2026, 2026-12-21
function NoteDay($t, $v) {
  if (-not (Blank $v)) { return Day $v }
  $s = ([string]$t).Trim(); if (-not $s) { return $null }
  $ci = [System.Globalization.CultureInfo]::InvariantCulture; $d = [datetime]::MinValue
  if ([datetime]::TryParseExact($s, [string[]]@('dd-MMM-yy','d-MMM-yy','dd-MMM-yyyy','d-MMM-yyyy','M/d/yyyy','M/d/yy','yyyy-MM-dd'), $ci, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return $d.ToString("yyyy-MM-dd") }
  return $null
}
function Day($v) { if (Blank $v) { return $null }; try { return ([datetime]$v).ToString("yyyy-MM-dd") } catch { return $null } }
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }
function Open-Db([string] $path, [switch] $Write) {
  if (-not (Test-Path -LiteralPath $path)) { throw "Cannot see the database at $path" }
  $c = New-Object -ComObject ADODB.Connection
  $mode = if ($Write) { "" } else { ";Mode=Read" }
  foreach ($ver in @("16.0", "12.0")) {
    try { $c.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$path$mode"); return $c } catch { $last = $_ }
  }
  throw "Could not open $path ($($last.Exception.Message))"
}
function Rows($cn, $sql) {
  $out = New-Object System.Collections.Generic.List[object]
  $rs = $cn.Execute($sql)
  while (-not $rs.EOF) {
    $h = @{}
    for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }
    $out.Add($h); $rs.MoveNext()
  }
  $rs.Close()
  return , $out
}
function Names($cn, $sql, $id, $name) { $m = @{}; foreach ($r in (Rows $cn $sql)) { if (-not (Blank $r[$id])) { $m[[int]$r[$id]] = Str $r[$name] } }; return $m }
function Api([hashtable] $body, [int] $timeout = 90) {
  $json = $body | ConvertTo-Json -Depth 8 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $h = @{ apikey = $Anon; Authorization = "Bearer $Anon"; "x-gidc-key" = $Key }
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/supplier-sync" -Headers $h -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec $timeout
}
# P.O. the way Elmira prints it (Andrew 20 Dec): dealer code + last name + house
# number; a dealer job keeps the number in FirstName ("CDC Mukhopadhyaya", "1110").
function PoOf($last, $first, $addr) {
  if ($last -match '^[A-Za-z]{2,4}\s+\S' -and $first -match '^\d+[A-Za-z]?$') { return ("$last $first").ToUpperInvariant() }
  $n = if ($addr -match '^\s*(\d+)') { $Matches[1] } else { "" }
  return ((@($last, $n) | Where-Object { $_ }) -join " ").ToUpperInvariant()
}
# the front end's own text form of a date: 14-Jan-27
function FrontText([datetime] $d) { return $d.ToString("dd-MMM-yy", $inv) }

# ---- 1. read ---------------------------------------------------------------------------
function Read-Orders {
  $cn = Open-Db $Database
  try {
    $ps  = Names $cn "select DoorProductionStatusID, DoorProductionStatusName from def_DoorProductionStatus" "DoorProductionStatusID" "DoorProductionStatusName"
    $psRank = @{}; foreach ($r in (Rows $cn "select DoorProductionStatusID, SortOrder from def_DoorProductionStatus")) { $psRank[[int]$r["DoorProductionStatusID"]] = Int0 $r["SortOrder"] }
    $receivedRank = ($psRank.Keys | Where-Object { $ps[$_] -eq "Received" -and $psRank[$_] } | ForEach-Object { $psRank[$_] } | Measure-Object -Minimum).Minimum
    $orderedRank  = ($psRank.Keys | Where-Object { $ps[$_] -eq "Ordered" -and $psRank[$_] } | ForEach-Object { $psRank[$_] } | Measure-Object -Minimum).Minimum
    $os  = Names $cn "select OrderStatusID, OrderStatusName from def_OrderStatus" "OrderStatusID" "OrderStatusName"
    $types = Names $cn "select DoorTypeID, DoorType from def_DoorTypes" "DoorTypeID" "DoorType"
    $styles = @{}; foreach ($r in (Rows $cn "select * from def_DoorStyles")) {
      $n = Str $r["DoorStyleMktgName"]; if (-not $n) { $n = Str $r["DoorStyleMfgName"] }
      $m = Str $r["DoorMfgDoorName"]
      $styles[[int]$r["DoorStyleID"]] = @{ name = $n; maker = $m; pt = (Int0 $r["DoorProductTypeID"]) } }
    $since = Lit ((Get-Date).Date.AddDays(-$DaysBack))
    $orders = @{}
    foreach ($r in (Rows $cn "select o.OrderID, o.OrderNo, o.EstimateID, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, o.SupplierOrderDoors,
                                     e.LastName, e.FirstName, e.Address1
                                from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID
                               where o.SalesDate >= $since")) {
      $n = if (Blank $r["OrderStatusID"]) { "" } else { $os[[int]$r["OrderStatusID"]] }
      if ($n -match $OrderSkip) { continue }
      $r["_status"] = $n; $orders[[int]$r["OrderID"]] = $r
    }
    # interior door lines: product type 1, and lines with no product type at all
    # (SFD Erdman 8764, order 5181: all 26 lines have DoorProductTypeID 0, so
    # probe 3 did not see it, 22 Dec). GDL (3) and GDL Wood (2) stay out.
    $DoorLine = "(d.DoorProductTypeID = 1 or d.DoorProductTypeID = 0 or d.DoorProductTypeID is null)"
    $det = @{}
    # detail 2 = the door product's Ordered note, the day the doors were ordered as text (21-Dec-26) (Andrew 22 Dec)
    foreach ($r in (Rows $cn "select ps.EstimateID as E, d.ProductTypeDetailID as D, d.ProductTypeDetailValue_DateTime as V, d.ProductTypeDetailValue_Text as T
                                from (ProductsSelectedDetails as d inner join ProductsSelected as ps on ps.ProductSelectedID = d.ProductSelectedID)
                                inner join Orders as o on o.EstimateID = ps.EstimateID
                               where ps.ProductTypeID = 1 and (d.ProductTypeDetailID = 2 or d.ProductTypeDetailID between 29 and 33) and o.SalesDate >= $since")) {
      $e = Int0 $r["E"]; if (-not $det.ContainsKey($e)) { $det[$e] = @{} }
      $det[$e][[int]$r["D"]] = if ([int]$r["D"] -eq 2) { NoteDay $r["T"] $r["V"] } else { Day $r["V"] } }
    $panels = @{}
    foreach ($r in (Rows $cn "select p.DoorOrderID as L, p.DoorStyleID as S from (DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID)
                                inner join Orders as o on o.OrderID = d.OrderID where o.SalesDate >= $since and $DoorLine")) {
      $l = Int0 $r["L"]; if (-not $panels.ContainsKey($l)) { $panels[$l] = New-Object System.Collections.ArrayList }; [void]$panels[$l].Add((Int0 $r["S"])) }
    $dl = Rows $cn "select d.DoorOrderID, d.OrderID, d.DoorOpeningNumber, d.DoorTypeID, d.DoorOrderWidth, d.DoorOrderHeight, d.DoorOrderThickness,
                           d.DoorCore, d.DoorQuantity, d.DoorProductionStatusID, d.DoorProductTypeID
                      from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID
                     where o.SalesDate >= $since and $DoorLine order by d.OrderID, d.DoorOpeningNumber"
  } finally { $cn.Close() }

  $by = @{}
  foreach ($l in $dl) {
    $oid = Int0 $l["OrderID"]; $o = $orders[$oid]; if (-not $o) { continue }
    if (-not $by.ContainsKey($oid)) { $by[$oid] = New-Object System.Collections.ArrayList }
    [void]$by[$oid].Add($l)
  }
  $out = New-Object System.Collections.ArrayList
  foreach ($oid in $by.Keys) {
    $o = $orders[$oid]; $later = $o["_status"] -match $OrderLater
    $x = $det[(Int0 $o["EstimateID"])]; if (-not $x) { $x = @{} }
    $lines = New-Object System.Collections.ArrayList; $doors = 0; $allRec = $true; $anyOrd = $false
    foreach ($l in $by[$oid]) {
      $lid = Int0 $l["DoorOrderID"]; $pid2 = Int0 $l["DoorProductionStatusID"]
      $p = $panels[$lid]
      # a line with no product type whose door style is a GDL style (product type 2 or 3) is GDL: never shown (Andrew 22 Dec)
      if ($p -and @($p | Where-Object { $styles[[int]$_] -and $styles[[int]$_].pt -in @(2, 3) }).Count) { continue }
      $rank = if ($pid2) { $psRank[$pid2] } else { 0 }
      $rec = ($receivedRank -and $rank -ge $receivedRank -and $ps[$pid2] -notmatch 'QC Failed|Reordered') -or $later
      if (-not $rec) { $allRec = $false }
      if ($orderedRank -and $rank -ge $orderedRank) { $anyOrd = $true }
      $qty = if ($p) { $p.Count } else { Int0 $l["DoorQuantity"] }
      $doors += $qty
      $sn = @(); if ($p) { foreach ($s in ($p | Select-Object -Unique)) { $st = $styles[[int]$s]; if ($st) { $sn += $st.name } } }
      [void]$lines.Add([ordered]@{
        opening = Str $l["DoorOpeningNumber"]; type = $types[(Int0 $l["DoorTypeID"])]; style = (($sn | Select-Object -Unique) -join " / ")
        w = Num $l["DoorOrderWidth"]; h = Num $l["DoorOrderHeight"]; thick = Str $l["DoorOrderThickness"]; core = Str $l["DoorCore"]
        qty = $qty; status = $ps[$pid2]; pt = (Int0 $l["DoorProductTypeID"]); rec = [bool]$rec })
    }
    if ($lines.Count -eq 0) { continue }   # only GDL doors: not an Elmira order
    $sent = $anyOrd -or $later -or ($o["_status"] -match $OrderSent) -or (Yes $o["SupplierOrderDoors"])
    [void]$out.Add([ordered]@{
      order_no = Str $o["OrderNo"]; order_id = $oid; po = PoOf (Str $o["LastName"]) (Str $o["FirstName"]) (Str $o["Address1"])
      order_status = $o["_status"]; sent = [bool]$sent; received = [bool]($allRec -and $lines.Count -gt 0)
      sales_date = Day $o["SalesDate"]; install = Day $o["InstallBookedDate"]; ordered_on = $x[2]
      arrival = $x[29]; cut = $x[30]; prime = $x[31]; paint = $x[32]; pack = $x[33]
      doors = $doors; lines = @($lines) })
  }
  return , $out
}

# ---- 1b. read GDL orders for Concept SGA (22 Dec 2026) --------------------------------------
# Andrew: "the GDL tool which has sent orders to Concept SGA". Same page and
# rules as Elmira, GDL lines only (kind gdl). From Access (read only probe
# gidc-concept-sga-probe.ps1, 22 Dec):
#   sent      the order's SGA ordered tick (Orders.SupplierOrderSGA), the
#             Grinyer Door Line product's Ordered box ticked, or a GDL line
#             Ordered or further
#   received  every GDL line Received or further (the Receiving app writes it
#             from SGA packing slips), or the order In Production or later
#   arrival   the Grinyer Door Line product's Delivery Date (product type 3,
#             detail 14): SGA's delivery date
#   sga_order its PO Number (detail 13, SGA's own order number)
#   ordered_on its Ordered box (detail 12, a typed date)
#   cut, prime, paint, pack: the order's door dates, for the Need By date
# A GDL line: product type 2 (GDL Wood) or 3 (GDL Aluminum), or a line with
# no product type whose panel style is a GDL style.
# a colour / insert name from def_DoorColours; "N/A" and blanks read as nothing
function Col($names, $id) { if (Blank $id) { return "" }; $n = [string]$names[[int]$id]; if ($n -match '^\s*N/?A\s*$') { return "" }; return $n }
function Read-Gdl {
  $cn = Open-Db $Database
  try {
    $ps  = Names $cn "select DoorProductionStatusID, DoorProductionStatusName from def_DoorProductionStatus" "DoorProductionStatusID" "DoorProductionStatusName"
    $psRank = @{}; foreach ($r in (Rows $cn "select DoorProductionStatusID, SortOrder from def_DoorProductionStatus")) { $psRank[[int]$r["DoorProductionStatusID"]] = Int0 $r["SortOrder"] }
    $receivedRank = ($psRank.Keys | Where-Object { $ps[$_] -eq "Received" -and $psRank[$_] } | ForEach-Object { $psRank[$_] } | Measure-Object -Minimum).Minimum
    $orderedRank  = ($psRank.Keys | Where-Object { $ps[$_] -eq "Ordered" -and $psRank[$_] } | ForEach-Object { $psRank[$_] } | Measure-Object -Minimum).Minimum
    $os  = Names $cn "select OrderStatusID, OrderStatusName from def_OrderStatus" "OrderStatusID" "OrderStatusName"
    $types = Names $cn "select DoorTypeID, DoorType from def_DoorTypes" "DoorTypeID" "DoorType"
    $colour = Names $cn "select DoorColourID, DoorColourName from def_DoorColours" "DoorColourID" "DoorColourName"
    $gdlStyle = @{}; $styleName = @{}
    foreach ($r in (Rows $cn "select DoorStyleID, DoorProductTypeID, DoorStyleMktgName from def_DoorStyles")) {
      $styleName[[int]$r["DoorStyleID"]] = Str $r["DoorStyleMktgName"]
      if ((Int0 $r["DoorProductTypeID"]) -in @(2, 3)) { $gdlStyle[[int]$r["DoorStyleID"]] = $true } }
    $since = Lit ((Get-Date).Date.AddDays(-$DaysBack))
    $orders = @{}
    foreach ($r in (Rows $cn "select o.OrderID, o.OrderNo, o.EstimateID, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, o.SupplierOrderSGA,
                                     e.LastName, e.FirstName, e.Address1
                                from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID
                               where o.SalesDate >= $since")) {
      $n = if (Blank $r["OrderStatusID"]) { "" } else { $os[[int]$r["OrderStatusID"]] }
      if ($n -match $OrderSkip) { continue }
      $r["_status"] = $n; $orders[[int]$r["OrderID"]] = $r
    }
    $det = @{}   # estimate -> { "1:29" = date, "3:14" = date, "3:13" = text, "3:12" = text, "3:12c" = tick }
    foreach ($r in (Rows $cn "select ps.EstimateID as E, ps.ProductTypeID as P, d.ProductTypeDetailID as D, d.ProductTypeDetailValue_DateTime as V,
                                     d.ProductTypeDetailValue_Text as T, d.ProductTypeDetailValue_Checkbox as C
                                from (ProductsSelectedDetails as d inner join ProductsSelected as ps on ps.ProductSelectedID = d.ProductSelectedID)
                                inner join Orders as o on o.EstimateID = ps.EstimateID
                               where o.SalesDate >= $since and ((ps.ProductTypeID = 1 and d.ProductTypeDetailID between 29 and 33)
                                     or (ps.ProductTypeID = 3 and d.ProductTypeDetailID between 12 and 14))")) {
      $e = Int0 $r["E"]; if (-not $det.ContainsKey($e)) { $det[$e] = @{} }
      $k = "{0}:{1}" -f (Int0 $r["P"]), (Int0 $r["D"])
      $det[$e][$k] = Day $r["V"]; $det[$e][$k + "t"] = Str $r["T"]; $det[$e][$k + "c"] = Int0 $r["C"] }
    $panels = @{}
    foreach ($r in (Rows $cn "select p.DoorOrderID as L, p.DoorStyleID as S from (DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID)
                                inner join Orders as o on o.OrderID = d.OrderID where o.SalesDate >= $since")) {
      $l = Int0 $r["L"]; if (-not $panels.ContainsKey($l)) { $panels[$l] = New-Object System.Collections.ArrayList }; [void]$panels[$l].Add((Int0 $r["S"])) }
    $dl = Rows $cn "select d.DoorOrderID, d.OrderID, d.DoorOpeningNumber, d.DoorTypeID, d.DoorOpeningWidth, d.DoorOpeningHeight, d.DoorQuantity,
                           d.DoorProductionStatusID, d.DoorProductTypeID, d.DoorStyleModelList,
                           d.DoorLocation, d.DoorOrderWidth, d.DoorOrderHeight, d.DoorPanelCutHeight, d.DoorFrameColourID, d.DoorInsertTypeID,
                           d.DoorInsertColourID, d.DoorNote, d.DoorBumpStops, d.DoorBumpStopLength_L, d.DoorBumpStopLength_R, d.DoorValanceLength,
                           d.DoorTrackNumber, d.DoorTrackLength, d.DoorRollerSetNumber, d.DoorFloorGuideNumber, d.DoorFingerPullNumber
                      from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID
                     where o.SalesDate >= $since order by d.OrderID, d.DoorOpeningNumber"
  } finally { $cn.Close() }

  $by = @{}; $others = @{}
  foreach ($l in $dl) {
    $oid = Int0 $l["OrderID"]; if (-not $orders[$oid]) { continue }
    $pt = Int0 $l["DoorProductTypeID"]; $p = $panels[(Int0 $l["DoorOrderID"])]
    $isGdl = $pt -in @(2, 3) -or ($pt -eq 0 -and $p -and @($p | Where-Object { $gdlStyle[[int]$_] }).Count)
    if (-not $isGdl) { $others[$oid] = 1 + [int]$others[$oid]; continue }
    if (-not $by.ContainsKey($oid)) { $by[$oid] = New-Object System.Collections.ArrayList }
    [void]$by[$oid].Add($l)
  }
  $out = New-Object System.Collections.ArrayList
  foreach ($oid in $by.Keys) {
    $o = $orders[$oid]; $later = $o["_status"] -match $OrderLater
    $x = $det[(Int0 $o["EstimateID"])]; if (-not $x) { $x = @{} }
    $lines = New-Object System.Collections.ArrayList; $doors = 0; $allRec = $true; $anyOrd = $false
    foreach ($l in $by[$oid]) {
      $pid2 = Int0 $l["DoorProductionStatusID"]; $rank = if ($pid2) { $psRank[$pid2] } else { 0 }
      $rec = ($receivedRank -and $rank -ge $receivedRank -and $ps[$pid2] -notmatch 'QC Failed|Reordered') -or $later
      if (-not $rec) { $allRec = $false }
      if ($orderedRank -and $rank -ge $orderedRank) { $anyOrd = $true }
      $qty = Int0 $l["DoorQuantity"]; if ($qty -lt 1) { $qty = 1 }
      $doors += $qty
      # "Glassade Square 9" in Access (its own spelling) reads Glissade Square 9 here
      $style = (Str $l["DoorStyleModelList"]) -replace '^Glassade\b', 'Glissade'
      if (-not $style) { $p = $panels[(Int0 $l["DoorOrderID"])]; if ($p) { $style = (@($p | Select-Object -Unique | ForEach-Object { $styleName[[int]$_] }) -join " / ") } }
      [void]$lines.Add([ordered]@{
        opening = Str $l["DoorOpeningNumber"]; type = $types[(Int0 $l["DoorTypeID"])]; style = $style
        w = Num $l["DoorOpeningWidth"]; h = Num $l["DoorOpeningHeight"]; thick = ""; core = ""
        qty = $qty; status = $ps[$pid2]; pt = (Int0 $l["DoorProductTypeID"]); rec = [bool]$rec
        # what SGA makes (Andrew 22 Dec: "add more detail to the GDL door order page"); blanks left empty
        location = Str $l["DoorLocation"]; panels = [int]@($panels[(Int0 $l["DoorOrderID"])]).Count
        ow = Num $l["DoorOrderWidth"]; oh = Num $l["DoorOrderHeight"]; cut_h = Num $l["DoorPanelCutHeight"]
        frame = Col $colour $l["DoorFrameColourID"]; insert = Col $colour $l["DoorInsertTypeID"]; insert_colour = Col $colour $l["DoorInsertColourID"]
        note = Str $l["DoorNote"]; bump = [bool](Yes $l["DoorBumpStops"]); bump_l = Num $l["DoorBumpStopLength_L"]; bump_r = Num $l["DoorBumpStopLength_R"]
        valance = Num $l["DoorValanceLength"]; track = Num $l["DoorTrackNumber"]; track_len = Num $l["DoorTrackLength"]
        rollers = Num $l["DoorRollerSetNumber"]; guides = Num $l["DoorFloorGuideNumber"]; pulls = Num $l["DoorFingerPullNumber"] })
    }
    $sent = [bool]((Yes $o["SupplierOrderSGA"]) -or $x["3:12c"] -eq 1 -or $anyOrd)
    $orderedOn = $null; $t = $x["3:12t"]
    if ($t) { try { $orderedOn = ([datetime]::Parse($t, $inv)).ToString("yyyy-MM-dd") } catch { $orderedOn = $null } }
    [void]$out.Add([ordered]@{
      vendor = "Concept SGA"
      order_no = Str $o["OrderNo"]; order_id = $oid; po = PoOf (Str $o["LastName"]) (Str $o["FirstName"]) (Str $o["Address1"])
      order_status = $o["_status"]; sent = $sent; received = [bool]($allRec -and $lines.Count -gt 0)
      sales_date = Day $o["SalesDate"]; install = Day $o["InstallBookedDate"]
      arrival = $x["3:14"]; cut = $x["1:30"]; prime = $x["1:31"]; paint = $x["1:32"]; pack = $x["1:33"]
      sga_order = $x["3:13t"]; ordered_on = $orderedOn; other_doors = [int]$others[$oid]
      doors = $doors; lines = @($lines) })
  }
  return , $out
}
# handle orders (Cedar Shoppe / Elmira), their own file so the door read stays as it is
. (Join-Path $PSScriptRoot "gidc-supplier-handles.ps1")

# ---- 2. write approved moves -------------------------------------------------------------
function Backup-Hour {
  $dir = Join-Path $WorkDir "backups"
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $to = Join-Path $dir ("Grinyer_be-" + (Get-Date).ToString("yyyy-MM-dd-HH") + ".accdb")
  if (Test-Path -LiteralPath $to) { return }
  $t0 = Get-Date
  Copy-Item -LiteralPath $WriteDatabase -Destination $to
  Log ("backup copy: {0} ({1} MB in {2:0.0} s)" -f $to, [int]((Get-Item -LiteralPath $to).Length / 1MB), ((Get-Date) - $t0).TotalSeconds)
  Get-ChildItem -LiteralPath $dir -Filter "Grinyer_be-*.accdb" | Sort-Object Name -Descending | Select-Object -Skip $KeepBackups |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
}
# the order's door product row and its five date rows; refuses anything unusual
# GDL (kind gdl, Concept SGA, 22 Dec 2026): only the Grinyer Door Line
# product's Delivery Date (product type 3, detail 14) is ever written (Andrew:
# "Yes", only the GDL Delivery Date changes; cut, prime, paint, packaging stay).
$GDL_DETAIL = [ordered]@{ arrival = 14 }
function Date-Rows($cn, [string] $orderNo, [string] $kind = "doors") {
  if ($orderNo -notmatch '^\d+$') { throw "Order number $orderNo is not a number" }
  $o = Rows $cn "select OrderID, EstimateID from Orders where OrderNo = $orderNo"
  if ($o.Count -ne 1) { throw "Access has $($o.Count) orders numbered $orderNo" }
  $pt = if ($kind -eq "gdl") { 3 } else { 1 }
  $span = if ($kind -eq "gdl") { "ProductTypeDetailID = 14" } else { "ProductTypeDetailID between 29 and 33" }
  $p = Rows $cn "select ProductSelectedID as P from ProductsSelected where EstimateID = $(Int0 $o[0]['EstimateID']) and ProductTypeID = $pt"
  if ($p.Count -ne 1) { throw "Order $orderNo has $($p.Count) $(if ($kind -eq 'gdl') { 'Grinyer Door Line' } else { 'door' }) product rows, expected 1" }
  $rows = @{}
  foreach ($r in (Rows $cn "select ProductSelectedDetailID as I, ProductTypeDetailID as D, ProductTypeDetailValue_DateTime as V, ProductTypeDetailValue_Text as T
                             from ProductsSelectedDetails where ProductSelectedID = $(Int0 $p[0]['P']) and $span")) {
    $d = Int0 $r["D"]
    if ($rows.ContainsKey($d)) { throw "Order $orderNo has two rows for date $d" }
    $rows[$d] = @{ id = Int0 $r["I"]; value = Day $r["V"]; text = Str $r["T"] }
  }
  return $rows
}
function Write-Moves($moves) {
  # 1. the move: everything to a file on this server first, read back whole
  $in = Join-Path $WorkDir "incoming"
  if (-not (Test-Path -LiteralPath $in)) { New-Item -ItemType Directory -Path $in -Force | Out-Null }
  $file = Join-Path $in ("moves-" + (Get-Date).ToString("yyyyMMdd-HHmmss-fff") + ".json")
  $text = ConvertTo-Json -InputObject @($moves) -Depth 6
  $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($text)
  [IO.File]::WriteAllBytes($file, $bytes)
  $sha = [BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($bytes))
  $back = [IO.File]::ReadAllBytes($file)
  if ([BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($back)) -ne $sha) { throw "The moves file did not read back whole: $file" }
  $moves = @([Text.Encoding]::UTF8.GetString($back) | ConvertFrom-Json | ForEach-Object { $_ })

  $results = New-Object System.Collections.ArrayList
  if ($NoWrite) {
    foreach ($m in $moves) { Say ("Not written (-NoWrite): order {0} {1}" -f $m.order_no, ($m.dates | ConvertTo-Json -Compress)) "Yellow" }
    return , $results
  }
  if ($WriteDatabase -like "\\*") { throw "WriteDatabase must be a path on this server's own disk, not $WriteDatabase" }
  if (-not $TestDatabase) { Backup-Hour }
  $csv = Join-Path $WorkDir "access-writes.csv"
  foreach ($m in $moves) {
    $res = @{ id = [long]$m.id; ok = $false; before = $null; error = $null }
    try {
      $kind = if ([string]$m.kind -eq "gdl") { "gdl" } else { "doors" }
      $map = if ($kind -eq "gdl") { $GDL_DETAIL } else { $DETAIL }
      # GDL: only the Delivery Date, ever (Andrew 22 Dec); anything else refuses the whole move
      if ($kind -eq "gdl") { foreach ($pn in @($m.dates.PSObject.Properties | ForEach-Object { $_.Name })) { if ($pn -ne "arrival") { throw "A GDL move may only carry the Delivery Date, not $pn" } } }
      $want = [ordered]@{}
      foreach ($k in $map.Keys) {
        $v = $m.dates.$k
        if (-not (Blank $v)) {
          $d = [datetime]::ParseExact([string]$v, "yyyy-MM-dd", $inv)
          if ($d -lt (Get-Date).Date.AddDays(-30) -or $d -gt (Get-Date).Date.AddDays(400)) { throw "The $k date $v looks wrong" }
          $want[$k] = $d
        }
      }
      if (-not $want.Count) { throw "No dates to write" }
      $cn = Open-Db $WriteDatabase -Write
      $logRows = @()
      try {
        $rows = Date-Rows $cn ([string]$m.order_no) $kind
        $before = [ordered]@{}
        foreach ($k in $want.Keys) {
          $d = $map[$k]
          if (-not $rows.ContainsKey($d)) { throw "Order $($m.order_no) has no $k row in Access (nothing added)" }
          $before[$k] = $rows[$d].value
        }
        $res.before = $before
        $cn.BeginTrans() | Out-Null
        try {
          foreach ($k in $want.Keys) {
            $r = $rows[$map[$k]]; $d = $want[$k]
            [void]$cn.Execute(("update ProductsSelectedDetails set ProductTypeDetailValue_DateTime = {0}, ProductTypeDetailValue_Text = '{1}' where ProductSelectedDetailID = {2}" -f (Lit $d), (FrontText $d), $r.id))
            $chk = Rows $cn "select ProductTypeDetailValue_DateTime as V, ProductTypeDetailValue_Text as T from ProductsSelectedDetails where ProductSelectedDetailID = $($r.id)"
            if ($chk.Count -ne 1 -or (Day $chk[0]["V"]) -ne $d.ToString("yyyy-MM-dd") -or (Str $chk[0]["T"]) -ne (FrontText $d)) { throw "Read back failed on the $k date of order $($m.order_no)" }
            $logRows += ('{0},{1},{2},{3},{4},{5}' -f (Get-Date).ToString("s"), $m.id, $m.order_no, $(if ($kind -eq 'gdl') { "gdl $k" } else { $k }), $r.value, $d.ToString("yyyy-MM-dd"))
          }
          $cn.CommitTrans() | Out-Null
        } catch { try { $cn.RollbackTrans() | Out-Null } catch { }; throw }
      } finally { $cn.Close() }
      # 3. read again with Access opened fresh, read only, before reporting Written
      $ro = Open-Db $WriteDatabase
      try {
        $rows2 = Date-Rows $ro ([string]$m.order_no) $kind
        foreach ($k in $want.Keys) { if ($rows2[$map[$k]].value -ne $want[$k].ToString("yyyy-MM-dd")) { throw "Second read back failed on the $k date of order $($m.order_no)" } }
      } finally { $ro.Close() }
      if (-not (Test-Path -LiteralPath $csv)) { Set-Content -LiteralPath $csv -Value "time,move,order,date,old,new" }
      Add-Content -LiteralPath $csv -Value $logRows
      $res.ok = $true
      Log ("move {0}: order {1} written {2}" -f $m.id, $m.order_no, (($want.Keys | ForEach-Object { "$_ " + $want[$_].ToString("yyyy-MM-dd") }) -join ", "))
    } catch {
      $res.error = $_.Exception.Message
      Log ("move {0}: order {1} NOT written: {2}" -f $m.id, $m.order_no, $res.error)
    }
    [void]$results.Add($res)
  }
  return , $results
}

# ---- run ---------------------------------------------------------------------------------
if (-not $Key -and -not $dry -and -not $MoveFile) { throw "No GIDC_KPI_KEY on this machine" }
$lastHash = ""; $lastGdlHash = ""; $lastBeat = [datetime]::MinValue; $lastRead = [datetime]::MinValue; $told = @{}; $lastHandleHash = ""
while ($true) {
  try {
    if ($MoveFile) {
      $moves = @(Get-Content -LiteralPath $MoveFile -Raw | ConvertFrom-Json | ForEach-Object { $_ })
      $res = Write-Moves $moves
      foreach ($r in $res) { Say ("move {0}: {1} {2}" -f $r.id, $(if ($r.ok) { "WRITTEN" } else { "NOT WRITTEN" }), $(if ($r.error) { $r.error } else { ($r.before | ConvertTo-Json -Compress) })) $(if ($r.ok) { "Green" } else { "Red" }) }
      break
    }
    if (((Get-Date) - $lastRead).TotalSeconds -ge $ReadSeconds) {
      $t0 = Get-Date
      $orders = Read-Orders
      $lastRead = Get-Date
      $json = $orders | ConvertTo-Json -Depth 6 -Compress
      $hash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$json))).Replace("-", "")
      $sum = "{0} orders, {1} sent, {2} received" -f $orders.Count, @($orders | Where-Object { $_.sent }).Count, @($orders | Where-Object { $_.received }).Count
      $read = [int]((Get-Date) - $t0).TotalSeconds
      if ($dry) {
        Say "Would send $sum (read $read s)" "Cyan"
        $orders | Select-Object -First 5 | ForEach-Object { Say ("  " + ($_ | ConvertTo-Json -Compress -Depth 5)) }
        if ($ShowPo) { $orders | Where-Object { $_.po -like ("*" + $ShowPo.ToUpperInvariant() + "*") } | ForEach-Object { Say ("  SHOW " + ($_ | ConvertTo-Json -Compress -Depth 5)) } }
      } elseif ($hash -ne $lastHash) {
        $r = Api @{ action = "load"; orders = @($orders) }
        $lastHash = $hash; $lastBeat = Get-Date
        Log "sent $sum (read $read s, loaded $($r.loaded))"; Say "Sent $sum" "Green"
      } elseif (((Get-Date) - $lastBeat).TotalMinutes -ge 1.5) {   # every quiet read still says "read, nothing changed" (page shows the last read)
        [void](Api @{ action = "heartbeat" }); $lastBeat = Get-Date
      }
      # GDL orders for Concept SGA: their own list (kind gdl), only sent when they change.
      # Off unless -Gdl: an older supplier-sync function ignores kind and would load them as doors.
      if ($Gdl) {
        try {
          $gOrders = Read-Gdl
          $gjson = $gOrders | ConvertTo-Json -Depth 6 -Compress
          $ghash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$gjson))).Replace("-", "")
          $gsum = "{0} GDL orders, {1} sent to SGA, {2} received" -f $gOrders.Count, @($gOrders | Where-Object { $_.sent }).Count, @($gOrders | Where-Object { $_.received }).Count
          if ($dry) {
            Say "Would send $gsum" "Cyan"
            if ($ShowGdl) { Say ("GDLJSON " + (@($gOrders | Where-Object { $_.sent -and -not $_.received }) | ConvertTo-Json -Depth 6 -Compress)) }
            $gOrders | Where-Object { $_.sent -and -not $_.received } | ForEach-Object { Say ("  GDL " + ($_ | ConvertTo-Json -Compress -Depth 5)) }
          } elseif ($ghash -ne $lastGdlHash) {
            $r = Api @{ action = "load"; kind = "gdl"; orders = @($gOrders) }
            $lastGdlHash = $ghash
            Log "sent $gsum (loaded $($r.loaded))"; Say "Sent $gsum" "Green"
          }
        } catch { Log ("GDL ERROR " + $_.Exception.Message); Say ("GDL ERROR " + $_.Exception.Message) "Red" }
      }
      # handles: read and sent on their own, so a handle problem never stops the door list
      try {
        $hs = Read-Handles
        $hj = $hs | ConvertTo-Json -Depth 6 -Compress
        $hh = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$hj))).Replace("-", "")
        $hsum = "{0} handle orders, {1} ordered" -f $hs.Count, @($hs | Where-Object { $_.sent }).Count
        if ($dry) { Say "Would send $hsum" "Cyan"; $hs | Select-Object -First 3 | ForEach-Object { Say ("  " + ($_ | ConvertTo-Json -Compress -Depth 5)) } }
        elseif ($hh -ne $lastHandleHash) {
          $r = Api @{ action = "load"; kind = "handles"; orders = @($hs) }
          $lastHandleHash = $hh; Log "sent $hsum (loaded $($r.loaded))"
        }
      } catch { Log ("ERROR handles " + $_.Exception.Message); Say ("ERROR handles " + $_.Exception.Message) "Red" }
    }
    if (-not $dry -and $NoWrite) {
      # -NoWrite: approved moves stay waiting on the tools page; say so once each
      $q = @(Api @{ action = "moves" } | ForEach-Object { $_ })
      foreach ($m in $q) { if (-not $told.ContainsKey([string]$m.id)) { $told[[string]$m.id] = 1; Log ("waiting, not written (-NoWrite): move {0} order {1} {2}" -f $m.id, $m.order_no, ($m.dates | ConvertTo-Json -Compress)) } }
    } elseif (-not $dry) {
      $q = @(Api @{ action = "moves" } | ForEach-Object { $_ })
      if ($q.Count) {
        $res = Write-Moves $q
        foreach ($r in $res) { [void](Api @{ action = "done"; id = $r.id; ok = $r.ok; before = $r.before; error = $r.error }) }
        if ($res.Count) { $lastRead = [datetime]::MinValue }   # read Access again straight away
      }
    }
  } catch {
    Log ("ERROR " + $_.Exception.Message); Say ("ERROR " + $_.Exception.Message) "Red"
    if ($Once) { exit 1 }
  }
  if ($Once) { break }
  Start-Sleep -Seconds $MoveSeconds
}
