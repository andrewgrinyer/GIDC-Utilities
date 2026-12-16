# =====================================================================
#  GIDC  ·  doors never marked forward   (READ ONLY, 15 Dec 2026)
#
#  Andrew, 15 Dec: the red installs on the board are orders whose doors
#  were never marked complete in Access. This lists every order whose
#  order status says the job is done or back for a revisit, with an
#  install date, where door lines are still short of Ready for Install,
#  so the office can move them forward. Also lists every door production
#  status name, to see what "complete" can be.
#
#  READ ONLY (Mode=Read, nothing sent). Order numbers, dates, statuses and
#  counts only: no names, addresses or prices. Output lines starting with
#  CSV| are the list.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
. "$PSScriptRoot\gidc-production-board-sync.ps1" -NoRun -Database $Database

Open-Access
try {
  $names = @{}
  Say "Door production statuses (id, product type, name):" "Cyan"
  foreach ($r in (Rows "select * from def_DoorProductionStatus")) {
    $names[[int]$r["DoorProductionStatusID"]] = Str $r["DoorProductionStatusName"]
    $cols = @($r.Keys | Where-Object { $_ -ne "DoorProductionStatusName" } | ForEach-Object { "$_=" + (Str $r[$_]) }) -join " "
    Say ("   {0}   {1}" -f (Str $r["DoorProductionStatusName"]), $cols)
  }
  $ostat = @{}
  foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $ostat[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"] }
  $doneish = @("completed", "invoiced, awaiting payment", "revisit/repair required", "revisit/repair booked", "paid, ready to ship")
  $ids = @($ostat.Keys | Where-Object { $doneish -contains $ostat[$_].ToLower() })
  $idList = $ids -join ","
  $orders = Rows "select OrderID, OrderNo, OrderStatusID, InstallBookedDate from Orders
                   where OrderStatusID in ($idList) and InstallBookedDate is not null"
  $byOrder = @{}
  foreach ($o in $orders) { $byOrder[[int]$o["OrderID"]] = @{ no = Str $o["OrderNo"]; st = $ostat[[int]$o["OrderStatusID"]]; inst = Day $o["InstallBookedDate"]; by = [ordered]@{}; all = 0.0; ready = 0.0 } }
  InChunks @($byOrder.Keys) {
    param($chunk)
    foreach ($l in (Rows "select OrderID, DoorQuantity, DoorProductionStatusID from DoorOrders where OrderID in ($chunk)")) {
      $x = $byOrder[[int]$l["OrderID"]]
      $q = if (Blank $l["DoorQuantity"]) { 0.0 } else { [double]$l["DoorQuantity"] }
      $st = if (Blank $l["DoorProductionStatusID"]) { "(no status)" } else { $names[[int]$l["DoorProductionStatusID"]] }
      if (-not $st) { $st = "(status id " + (Str $l["DoorProductionStatusID"]) + ")" }
      if ($null -eq $x) { continue }
      $x.by[$st] = [double]$x.by[$st] + $q; $x.all += $q
      if ($st -eq "Ready for Install") { $x.ready += $q }
    }
  }
  Say ("Orders with a done or revisit status and an install date: " + $byOrder.Count) "Cyan"
  $behind = @($byOrder.Values | Where-Object { $_.all -gt 0 -and $_.ready -lt $_.all } | Sort-Object { $_.inst } -Descending)
  $sum = 0.0; foreach ($x in $behind) { $sum += $x.all }
  Say ("Of those, doors short of Ready for Install: " + $behind.Count + " orders, " + $sum + " doors") "Cyan"
  $tally = @{}
  foreach ($x in $behind) {
    $parts = @($x.by.Keys | ForEach-Object { "{0} {1}" -f $x.by[$_], $_ }) -join "; "
    foreach ($k in $x.by.Keys) { $tally[$k] = [double]$tally[$k] + $x.by[$k] }
    Write-Host ("CSV|{0}|{1}|{2}|{3}|{4}|{5}" -f $x.no, $x.st, $x.inst, $x.all, $x.ready, $parts)
  }
  Say "Doors on those orders, by status:" "Cyan"
  foreach ($k in ($tally.Keys | Sort-Object)) { Say ("   {0,6} doors  {1}" -f $tally[$k], $k) }
} finally { Close-Access }
Say "Read only. Nothing was changed or sent." "Cyan"
