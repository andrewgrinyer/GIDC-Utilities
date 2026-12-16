# =====================================================================
#  GIDC  ·  orders not closed out   (READ ONLY, 16 Dec 2026)
#
#  Andrew, 16 Dec: "orders that have a status of anything other than
#  complete or rebook required or revisit booked that has an install date
#  in the past... I'm concerned there are orders that have not been
#  closed out." Matched to def_OrderStatus as Completed,
#  Revisit/Repair Required and Revisit/Repair Booked (printed below).
#  Install date = Orders.InstallBookedDate before today.
#  Each order is marked Retail, Wholesale (Estimates.SaleTypeID 4) or
#  Dealer (Orders.DealerID set). Rep = def_Employees.CalendarName of
#  Orders.SalesAssociateSoldID.
#
#  READ ONLY (Mode=Read, nothing sent anywhere). Andrew asked for the
#  customer on the list, so names are printed: lines starting ROW|.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
. "$PSScriptRoot\gidc-production-board-sync.ps1" -NoRun -Database $Database

$closed = @("completed", "revisit/repair required", "revisit/repair booked")
Open-Access
try {
  $ostat = @{}
  Say "Order statuses in Access:" "Cyan"
  foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) {
    $ostat[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"]
    Say ("   {0}  {1}{2}" -f $r["OrderStatusID"], (Str $r["OrderStatusName"]), $(if ($closed -contains (Str $r["OrderStatusName"]).ToLower()) { "   (left out)" } else { "" }))
  }
  $today = Lit (Get-Date).Date
  $rows = Rows "select o.OrderNo, o.OrderStatusID, o.InstallBookedDate, o.SalesDate, o.DealerID, e.SaleTypeID,
                       e.LastName, e.FirstName, n.CalendarName
                  from ((Orders as o left join Estimates as e on e.EstimateID = o.EstimateID)
                        left join def_Employees as n on n.EmployeeID = o.SalesAssociateSoldID)
                 where o.InstallBookedDate is not null and o.InstallBookedDate < $today"
  $count = @{}; $n = 0
  foreach ($r in $rows) {
    $st = if (Blank $r["OrderStatusID"]) { "(no status)" } else { $ostat[[int]$r["OrderStatusID"]] }
    if (-not $st) { $st = "(status id " + (Str $r["OrderStatusID"]) + ")" }
    if ($closed -contains $st.ToLower()) { continue }
    $kind = if (-not (Blank $r["DealerID"])) { "Dealer" } elseif ((Str $r["SaleTypeID"]) -eq "4") { "Wholesale" } else { "Retail" }
    $last = Str $r["LastName"]; $first = Str $r["FirstName"]
    $cust = if ($last -and $first) { "$last, $first" } elseif ($last) { $last } else { $first }
    $count["$st|$kind"] = [int]$count["$st|$kind"] + 1; $n++
    Write-Host ("ROW|{0}|{1}|{2}|{3}|{4}|{5}|{6}" -f (Str $r["OrderNo"]), $cust, (Day $r["InstallBookedDate"]), $st, (Str $r["CalendarName"]), $kind, (Day $r["SalesDate"]))
  }
  Say ("Not closed out, install date before today: " + $n) "Cyan"
  foreach ($k in ($count.Keys | Sort-Object)) { Say ("   {0,5}  {1}" -f $count[$k], $k) }
} finally { Close-Access }
Say "Read only. Nothing was changed or sent." "Cyan"
