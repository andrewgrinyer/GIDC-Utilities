# =====================================================================
#  GIDC  ·  revisit door status probe   (READ ONLY, 15 Dec 2026)
#
#  Andrew, 15 Dec: "for the revisits what status do the doors have that's
#  pulling the red?" For every truck revisit in the board's window, this
#  lists the order number, its order status and how many doors sit at each
#  door production status. Anything not at Ready for Install is what makes
#  the board and the Schedule Viewer show red.
#
#  READ ONLY: Access is opened with Mode=Read (the board sync's own
#  Open-Access) and nothing is sent anywhere. Prints order numbers, statuses
#  and counts only: no names, addresses or prices.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
. "$PSScriptRoot\gidc-production-board-sync.ps1" -NoRun -Database $Database

Open-Access
try {
  $w = Window
  $lo = Lit $w.from; $hi = Lit $w.to.AddDays(1)
  $names = @{}
  foreach ($r in (Rows "select DoorProductionStatusID, DoorProductionStatusName from def_DoorProductionStatus")) { $names[[int]$r["DoorProductionStatusID"]] = Str $r["DoorProductionStatusName"] }
  $ostat = @{}
  foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $ostat[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"] }

  $appts = Rows "select a.ApptTableName, a.ApptTableIDValue, a.AutoApptID, a.ApptSubject, a.ApptDateTime, a.ApptCalendarName
                   from Appointments as a
                  where a.ApptCalendarTableName = 'def_Trucks' and a.ApptDateTime >= $lo and a.ApptDateTime < $hi"
  $rev = @($appts | Where-Object { (Str $_["ApptTableName"]) -eq "Orders" -and -not (Blank $_["ApptTableIDValue"]) -and
                                   ((Str $_["AutoApptID"]) -eq "5" -or (Str $_["ApptSubject"]) -match '(?i)revisit|repair') })
  Say ("Revisits on the trucks from {0:yyyy-MM-dd} to {1:yyyy-MM-dd}: {2}" -f $w.from, $w.to, $rev.Count) "Cyan"
  Say ""
  $tally = @{}
  foreach ($a in ($rev | Sort-Object { [datetime]$_["ApptDateTime"] })) {
    $oid = [int]$a["ApptTableIDValue"]
    $o = @(Rows "select OrderNo, OrderStatusID, InstallBookedDate from Orders where OrderID = $oid")
    $no = if ($o.Count) { Str $o[0]["OrderNo"] } else { "?" }
    $os = if ($o.Count -and -not (Blank $o[0]["OrderStatusID"])) { $ostat[[int]$o[0]["OrderStatusID"]] } else { "" }
    $inst = if ($o.Count) { Day $o[0]["InstallBookedDate"] } else { $null }
    $by = [ordered]@{}; $all = 0.0; $ready = 0.0
    foreach ($l in (Rows "select DoorQuantity, DoorProductionStatusID from DoorOrders where OrderID = $oid")) {
      $q = if (Blank $l["DoorQuantity"]) { 0.0 } else { [double]$l["DoorQuantity"] }
      $st = if (Blank $l["DoorProductionStatusID"]) { "(no status)" } else { $names[[int]$l["DoorProductionStatusID"]] }
      $by[$st] = [double]$by[$st] + $q; $all += $q
      if ($st -eq "Ready for Install") { $ready += $q }
      $tally[$st] = [double]$tally[$st] + $q
    }
    $red = [bool]$inst -and $all -gt 0 -and $ready -lt $all
    Say ("{0:ddd MMM d}  {1,-14} order {2,-6} status: {3}  install date: {4}  {5}" -f [datetime]$a["ApptDateTime"], (Str $a["ApptCalendarName"]), $no, $os, $(if ($inst) { $inst } else { "none" }), $(if ($red) { "RED" } else { "not red" })) $(if ($red) { "Red" } else { "Gray" })
    foreach ($k in $by.Keys) { Say ("      {0,5} doors  {1}" -f $by[$k], $k) }
  }
  Say ""
  Say "All revisit orders together, doors at each status:" "Cyan"
  foreach ($k in ($tally.Keys | Sort-Object)) { Say ("      {0,5} doors  {1}" -f $tally[$k], $k) }
} finally { Close-Access }
Say ""
Say "Read only. Nothing was changed or sent." "Cyan"
