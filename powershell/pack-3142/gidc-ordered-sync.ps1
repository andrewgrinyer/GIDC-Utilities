# =====================================================================
#  GIDC  ·  Ordered Items server program   (Tools 3.55, 20 Dec 2026)
#
#  Andrew, 20 Dec 2026: a dashboard of everything on order for jobs not yet
#  Shipped or Installed: Doors, Hardware, GDL (from Access, here), Paint and
#  Supplies (from the tools, in Supabase).
#
#  READ ONLY. Opens Access with Mode=Read every $ReadSeconds and NEVER writes
#  it. Sends every open line, already sorted into a status, to the
#  ordered-sync edge function when anything changed; a heartbeat otherwise.
#
#  RULES (Andrew 20 Dec 2026)
#   Open order: sold in the last $MonthsBack months, order status not
#     Completed, Cancelled or Invoiced. (Dealer orders Shipped in the portal
#     are left out by the page's database function.)
#   Doors (Interior Doors, product 1): vendor Elmira, listed by PO.
#     Reordered  line at QC Failed or Reordered
#     Received   line at Received or further, or the order is In Production
#                or later (In Production, Ready to ship, Received to
#                Warehouse, Install Booked, Revisit, Paid Ready to Ship)
#     Ordered    line at Ordered, or the order is Order Sent, or the order's
#                SupplierOrderDoors tick is on
#     To Be Ordered  the rest
#   GDL (GDL Wood 2, GDL Aluminum 3): vendor Concept SGA.
#     Reordered  QC Failed or Reordered
#     Received   line at Received or Ready for Install, or the line's door
#                order status is Complete
#     Ordered    line at Ordered, or the order's SupplierOrderSGA tick
#     To Be Ordered  the rest
#   Hardware (every line with a handle that is not Customer Supplied):
#     vendor = def_DoorHandles.DoorHandleSupplier (JRD).
#     Received   the line's door order status is Complete
#     Ordered    the order's SupplierOrderHardware tick
#     To Be Ordered  the rest
#
#  See what it would send without sending:  .\gidc-ordered-sync.ps1 -WhatIf -Once
#  Needs GIDC_KPI_KEY like the other syncs, sql/ordered-items.sql and the
#  ordered-sync edge function.
# =====================================================================
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $LogDir = "C:\GIDC\logs",
  [int] $MonthsBack = 24,
  [int] $ReadSeconds = 300,
  [switch] $Once
)
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$dry = -not $PSCmdlet.ShouldProcess("Supabase", "send")
if (-not $Key) { $Key = [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "Machine") }

$OrderSkip  = 'complet|cancel|invoic'
$OrderLater = 'in production|ready to ship|received to warehouse|install booked|revisit|paid'
$OrderSent  = 'order sent'

function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Log($m) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "ordered-sync.log"
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Num($v) { if (Blank $v) { return $null }; try { return [double]$v } catch { return $null } }
function Int0($v) { if (Blank $v) { return 0 }; try { return [int]$v } catch { return 0 } }
function Yes($v) { if (Blank $v) { return $false }; try { return [bool]$v } catch { return $false } }
function Day($v) { if (Blank $v) { return $null }; try { return ([datetime]$v).ToString("yyyy-MM-dd") } catch { return $null } }
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }
function Size($v) { $n = Num $v; if ($null -eq $n) { return "" }; return $n.ToString("0.###", $inv) }
function Open-Db([string] $path) {
  if (-not (Test-Path -LiteralPath $path)) { throw "Cannot see the database at $path" }
  $c = New-Object -ComObject ADODB.Connection
  foreach ($ver in @("16.0", "12.0")) {
    try { $c.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$path;Mode=Read"); return $c } catch { $last = $_ }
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
  $json = $body | ConvertTo-Json -Depth 6 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $h = @{ apikey = $Anon; Authorization = "Bearer $Anon"; "x-gidc-key" = $Key }
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/ordered-sync" -Headers $h -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec $timeout
}
# P.O. the way Elmira prints it (Andrew 20 Dec): dealer code + last name + house
# number; a dealer job keeps the number in FirstName ("CDC Mukhopadhyaya", "1110").
function PoOf($last, $first, $addr) {
  if ($last -match '^[A-Za-z]{2,4}\s+\S' -and $first -match '^\d+[A-Za-z]?$') { return ("$last $first").ToUpperInvariant() }
  $n = if ($addr -match '^\s*(\d+)') { $Matches[1] } else { "" }
  return ((@($last, $n) | Where-Object { $_ }) -join " ").ToUpperInvariant()
}

function Read-Lines {
  $cn = Open-Db $Database
  try {
    $ps  = Names $cn "select DoorProductionStatusID, DoorProductionStatusName from def_DoorProductionStatus" "DoorProductionStatusID" "DoorProductionStatusName"
    $psRank = @{}; foreach ($r in (Rows $cn "select DoorProductionStatusID, SortOrder from def_DoorProductionStatus")) { $psRank[[int]$r["DoorProductionStatusID"]] = Int0 $r["SortOrder"] }
    $os  = Names $cn "select OrderStatusID, OrderStatusName from def_OrderStatus" "OrderStatusID" "OrderStatusName"
    $dos = Names $cn "select DoorOrderStatusID, DoorOrderStatusName from def_DoorOrderStatus" "DoorOrderStatusID" "DoorOrderStatusName"
    $types = Names $cn "select DoorTypeID, DoorType from def_DoorTypes" "DoorTypeID" "DoorType"
    $hTypes = Names $cn "select DoorHandleTypeID, DoorHandleType from def_DoorHandleTypes" "DoorHandleTypeID" "DoorHandleType"
    $hFin = Names $cn "select DoorHandleFinishID, DoorHandleFinish from def_DoorHandleFinishes" "DoorHandleFinishID" "DoorHandleFinish"
    $handles = @{}; foreach ($r in (Rows $cn "select DoorHandleID, DoorHandle, DoorHandleSupplier from def_DoorHandles")) {
      $handles[[int]$r["DoorHandleID"]] = @{ name = Str $r["DoorHandle"]; supplier = Str $r["DoorHandleSupplier"] } }
    $receivedRank = ($psRank.Keys | Where-Object { $ps[$_] -eq "Received" -and $psRank[$_] } | ForEach-Object { $psRank[$_] } | Measure-Object -Minimum).Minimum
    $since = Lit ((Get-Date).Date.AddMonths(-$MonthsBack))
    $orders = @{}
    foreach ($r in (Rows $cn "select o.OrderID, o.OrderNo, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, o.SupplierOrderDoors, o.SupplierOrderHardware, o.SupplierOrderSGA,
                                     e.LastName, e.FirstName, e.Address1
                                from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID
                               where o.SalesDate >= $since")) {
      $n = if (Blank $r["OrderStatusID"]) { "" } else { $os[[int]$r["OrderStatusID"]] }
      if ($n -match $OrderSkip) { continue }
      $r["_status"] = $n; $orders[[int]$r["OrderID"]] = $r
    }
    $panels = @{}
    foreach ($r in (Rows $cn "select p.DoorOrderID, count(*) as N from (DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID)
                                inner join Orders as o on o.OrderID = d.OrderID where o.SalesDate >= $since group by p.DoorOrderID")) {
      $panels[[int]$r["DoorOrderID"]] = Int0 $r["N"] }
    $dl = Rows $cn "select d.* from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID where o.SalesDate >= $since"
  } finally { $cn.Close() }

  $out = New-Object System.Collections.ArrayList
  foreach ($l in $dl) {
    $oid = Int0 $l["OrderID"]; $o = $orders[$oid]; if (-not $o) { continue }
    $lid = Int0 $l["DoorOrderID"]; if (-not $lid) { continue }
    $pt = Int0 $l["DoorProductTypeID"]
    $psId = Int0 $l["DoorProductionStatusID"]; $psName = if ($psId) { $ps[$psId] } else { "" }
    $dosName = if (Blank $l["DoorOrderStatusID"]) { "" } else { $dos[[int]$l["DoorOrderStatusID"]] }
    # A Revisit booked before the install (a Phase 1 jamb install, Andrew 24 Dec)
    # says nothing about the doors having arrived: only a revisit on an order
    # with an install date counts as later.
    $later = ($o["_status"] -match $OrderLater) -and -not ($o["_status"] -match 'revisit' -and (Blank $o["InstallBookedDate"]))
    $last = Str $o["LastName"]; $first = Str $o["FirstName"]
    $base = [ordered]@{
      line_id = $lid; order_id = $oid; order_no = Str $o["OrderNo"]; po = PoOf $last $first (Str $o["Address1"])
      client = $(if ($last -and $first) { "$last, $first" } elseif ($last) { $last } else { $first })
      order_status = $o["_status"]; sales_date = Day $o["SalesDate"]; install_date = Day $o["InstallBookedDate"]; line_status = $psName
    }
    $open = "Opening " + (Str $l["DoorOpeningNumber"])
    $tid = Int0 $l["DoorTypeID"]
    $size = ((@((Size $l["DoorOpeningWidth"]), (Size $l["DoorOpeningHeight"])) | Where-Object { $_ }) -join " x ")
    $desc = ((@($open, $types[$tid], $size) | Where-Object { $_ }) -join ", ")
    $qty = if ($panels[$lid]) { $panels[$lid] } else { [double](Num $l["DoorQuantity"]) }

    if ($pt -eq 1) {
      $st = if ($psName -match 'QC Failed|Reordered') { "reordered" }
            elseif ($psId -and $receivedRank -and $psRank[$psId] -ge $receivedRank) { "received" }
            elseif ($later) { "received" }
            elseif ($psName -eq "Ordered" -or $o["_status"] -match $OrderSent -or (Yes $o["SupplierOrderDoors"])) { "ordered" }
            else { "to_order" }
      $x = [ordered]@{ kind = "doors"; vendor = "Elmira Door + Trim"; item = $desc; qty = $qty; status = $st }
      foreach ($k in $base.Keys) { $x[$k] = $base[$k] }; [void]$out.Add($x)
    } elseif ($pt -eq 2 -or $pt -eq 3) {
      $st = if ($psName -match 'QC Failed|Reordered') { "reordered" }
            elseif ($psName -match '^Received$|Ready for Install' -or $dosName -eq "Complete") { "received" }
            elseif ($psName -eq "Ordered" -or (Yes $o["SupplierOrderSGA"])) { "ordered" }
            else { "to_order" }
      $q = Num $l["DoorQuantity"]; if ($null -eq $q) { $q = $qty }
      $x = [ordered]@{ kind = "gdl"; vendor = "Concept SGA"; item = $desc; qty = $q; status = $st }
      foreach ($k in $base.Keys) { $x[$k] = $base[$k] }; [void]$out.Add($x)
    }
    $hid = Int0 $l["DoorHandleID"]; $htid = Int0 $l["DoorHandleTypeID"]
    if ($hid -gt 0 -and $hTypes[$htid] -notmatch 'Customer Supplied') {
      $h = $handles[$hid]
      $st = if ($dosName -eq "Complete") { "received" } elseif (Yes $o["SupplierOrderHardware"]) { "ordered" } else { "to_order" }
      $hdesc = ((@($open, $hTypes[$htid], $(if ($h) { $h.name } else { "" }), $hFin[(Int0 $l["DoorHandleFinishID"])]) | Where-Object { $_ }) -join ", ")
      $x = [ordered]@{ kind = "hardware"; vendor = $(if ($h -and $h.supplier) { $h.supplier } else { "JRD" }); item = $hdesc
                       qty = $(if ($null -ne (Num $l["DoorQuantity"])) { Num $l["DoorQuantity"] } else { 1 }); status = $st }
      foreach ($k in $base.Keys) { $x[$k] = $base[$k] }; $x.line_status = $dosName; [void]$out.Add($x)
    }
  }
  return , $out
}

$lastHash = ""; $lastBeat = [datetime]::MinValue
while ($true) {
  try {
    $t0 = Get-Date
    $lines = Read-Lines
    $json = $lines | ConvertTo-Json -Depth 4 -Compress
    $hash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$json))).Replace("-", "")
    $sum = @($lines | Group-Object { $_.kind + " " + $_.status } | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ", "
    $read = [int]((Get-Date) - $t0).TotalSeconds
    if ($dry) {
      Say "Would send $($lines.Count) lines (read $read s): $sum" "Cyan"
      $lines | Select-Object -First 8 | ForEach-Object { Say ("  " + ($_ | ConvertTo-Json -Compress)) }
    } elseif ($hash -ne $lastHash) {
      $r = Api @{ action = "load"; lines = @($lines) }
      $lastHash = $hash; $lastBeat = Get-Date
      Log "sent $($lines.Count) lines (read $read s, loaded $($r.loaded)): $sum"; Say "Sent $($lines.Count) lines: $sum" "Green"
    } elseif (((Get-Date) - $lastBeat).TotalMinutes -ge 15) {
      [void](Api @{ action = "heartbeat" }); $lastBeat = Get-Date
    }
  } catch {
    Log ("ERROR " + $_.Exception.Message); Say ("ERROR " + $_.Exception.Message) "Red"
    if ($Once) { exit 1 }
  }
  if ($Once) { break }
  Start-Sleep -Seconds $ReadSeconds
}
