# =====================================================================
#  GIDC  ·  dealer orders not closed out   (READ ONLY, 16 Dec 2026)
#
#  Andrew, 16 Dec: "the same thing for dealer orders that have a ship
#  date in the past". Dealer orders are found the way the dealer sync
#  finds them: the customer surname starts with a dealer tag (SFD, CIN,
#  CDC, PIT) as its own word. Ship date: the order's "Delivery Date"
#  (def_ProductTypeDetails) when typed, else the portal's estimate,
#  Packaging Date plus 4 days. Closed = Completed, Cancelled or
#  Invoiced, Awaiting Payment; every other status is listed.
#
#  READ ONLY (Mode=Read, nothing sent). Lines starting ROW| are the list.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
      [string[]] $Tags = @("SFD", "CIN", "CDC", "PIT"))
. "$PSScriptRoot\gidc-production-board-sync.ps1" -NoRun -Database $Database

$closed = @("completed", "cancelled", "invoiced, awaiting payment")
Open-Access
try {
  $ostat = @{}
  foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $ostat[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"] }
  $det = @{}
  foreach ($r in (Rows "select ProductTypeDetailID, ProductTypeDetailName from def_ProductTypeDetails where ProductTypeDetailName in ('Delivery Date','Packaging Date')")) {
    $det[[int]$r["ProductTypeDetailID"]] = Str $r["ProductTypeDetailName"]
  }
  Say ("Date fields: " + (($det.Keys | ForEach-Object { "$_ " + $det[$_] }) -join ", ")) "Cyan"
  $idList = ($det.Keys | Sort-Object) -join ","
  $tagWhere = ($Tags | ForEach-Object { "e.LastName like '$_%'" }) -join " or "
  $orders = Rows "select o.OrderID, o.OrderNo, o.OrderStatusID, o.SalesDate, e.LastName, e.FirstName
                    from Estimates as e inner join Orders as o on o.EstimateID = e.EstimateID
                   where $tagWhere"
  $by = @{}
  foreach ($o in $orders) {
    $last = Str $o["LastName"]; $tag = (@($last -split '\s+') | Select-Object -First 1).ToUpper()
    if ($Tags -notcontains $tag) { continue }
    $by[[int]$o["OrderID"]] = @{ no = Str $o["OrderNo"]; st = Str $o["OrderStatusID"]; sold = Day $o["SalesDate"]; tag = $tag
      cust = (($last, (Str $o["FirstName"])) | Where-Object { $_ }) -join ", "; delivery = $null; packed = $null }
  }
  Say ("Dealer orders in Access: " + $by.Count) "Cyan"
  InChunks @($by.Keys) {
    param($chunk)
    foreach ($r in (Rows "select ps.OrderID, d.ProductTypeDetailID, d.ProductTypeDetailValue_DateTime as Dt
                            from ProductsSelected as ps inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID
                           where ps.OrderID in ($chunk) and d.ProductTypeDetailID in ($idList) and d.ProductTypeDetailValue_DateTime is not null")) {
      $x = $by[[int]$r["OrderID"]]; if ($null -eq $x) { continue }
      $dt = Day $r["Dt"]; if (-not $dt) { continue }
      if ($det[[int]$r["ProductTypeDetailID"]] -eq "Delivery Date") { if (-not $x.delivery -or $dt -gt $x.delivery) { $x.delivery = $dt } }
      else { if (-not $x.packed -or $dt -gt $x.packed) { $x.packed = $dt } }
    }
  }
  $today = (Get-Date).ToString("yyyy-MM-dd")
  $count = @{}; $n = 0; $noDate = 0; $fut = @{}; $closedN = @{}
  foreach ($x in $by.Values) {
    $st = if (Blank $x.st) { "(no status)" } else { $ostat[[int]$x.st] }
    if (-not $st) { $st = "(status id $($x.st))" }
    if ($closed -contains $st.ToLower()) { $closedN[$st] = [int]$closedN[$st] + 1; continue }
    $ship = $x.delivery; $how = "Delivery Date"
    if (-not $ship -and $x.packed) { $ship = ([datetime]$x.packed).AddDays(4).ToString("yyyy-MM-dd"); $how = "Packaging Date + 4" }
    if (-not $ship) { $noDate++; Write-Host ("NODATE|{0}|{1}|{2}|{3}|{4}" -f $x.no, $x.tag, $x.cust, $st, $x.sold); continue }
    if ($ship -ge $today) { $fut["$st|$how"] = [int]$fut["$st|$how"] + 1; continue }
    $count[$st] = [int]$count[$st] + 1; $n++
    Write-Host ("ROW|{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}" -f $x.no, $x.tag, $x.cust, $ship, $how, $st, $x.packed, $x.sold)
  }
  Say ("Open dealer orders (not closed) with no ship or packaging date, so not checked: " + $noDate) "Cyan"
  Say ("Dealer orders not closed out, ship date before today: " + $n) "Cyan"
  Say "Closed dealer orders by status:" "Cyan"
  foreach ($k in ($closedN.Keys | Sort-Object)) { Say ("   {0,5}  {1}" -f $closedN[$k], $k) }
  Say "Open dealer orders with a ship date today or later:" "Cyan"
  foreach ($k in ($fut.Keys | Sort-Object)) { Say ("   {0,5}  {1}" -f $fut[$k], $k) }
  foreach ($k in ($count.Keys | Sort-Object)) { Say ("   {0,5}  {1}" -f $count[$k], $k) }
} finally { Close-Access }
Say "Read only. Nothing was changed or sent." "Cyan"
