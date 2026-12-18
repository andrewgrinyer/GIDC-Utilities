# =====================================================================
#  GIDC  ·  cutting screen: what does a scanned barcode point at?   (READ ONLY, 18 Dec 2026)
#  Andrew scanned a sticker: 15372. Looks it up as a DoorOrderPanelID and as a
#  DoorOrderID and prints order number, door number, position, type and sizes.
#  Also prints the highest ids, so the range is known. No names, no prices.
# =====================================================================
param([string] $Codes = "15372", [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
. "$PSScriptRoot\gidc-production-board-sync.ps1" -NoRun -Database $Database
Open-Access
try {
  foreach ($r in (Rows "select max(DoorOrderPanelID) as P from DoorOrderPanels")) { Say "highest DoorOrderPanelID: $($r['P'])" }
  foreach ($r in (Rows "select max(DoorOrderID) as D from DoorOrders")) { Say "highest DoorOrderID: $($r['D'])" }
  foreach ($r in (Rows "select max(OrderID) as O from Orders")) { Say "highest OrderID: $($r['O'])" }
  $type = @{}; foreach ($r in (Rows "select DoorTypeID, DoorType from def_DoorTypes")) { $type[[int]$r["DoorTypeID"]] = Str $r["DoorType"] }
  foreach ($c in ($Codes -split ',')) {
    $id = [int]$c.Trim()
    Say "== $id as DoorOrderPanelID" "Cyan"
    foreach ($p in (Rows "select p.*, d.OrderID, d.DoorOpeningNumber, d.DoorTypeID, d.DoorQuantity, d.DoorOrderWidth, d.DoorOrderHeight, d.DoorCore, d.DoorBumpStops, d.DoorValanceLength, d.DoorProductionStatusID, o.OrderNo
                           from (DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID) inner join Orders as o on o.OrderID = d.OrderID where p.DoorOrderPanelID = $id")) {
      Say ("   order {0} (OrderID {1}) opening {2} door {3} position {4} active {5} pin {6} | {7} qty {8} {9} x {10} {11} | bump stops {12} valance {13} | status {14}" -f $p["OrderNo"], $p["OrderID"], $p["DoorOpeningNumber"], $p["DoorNumber"], $p["DoorPosition"], $p["DoorActive"], $p["DoorPin"], $type[[int]$p["DoorTypeID"]], $p["DoorQuantity"], $p["DoorOrderWidth"], $p["DoorOrderHeight"], $p["DoorCore"], $p["DoorBumpStops"], $p["DoorValanceLength"], $p["DoorProductionStatusID"])
      Say "   panels on that line:"
      foreach ($q in (Rows "select DoorOrderPanelID, DoorNumber, DoorPosition from DoorOrderPanels where DoorOrderID = $($p['DoorOrderID'])")) { Say "      $($q['DoorOrderPanelID']) door $($q['DoorNumber']) $($q['DoorPosition'])" }
    }
    Say "== $id as DoorOrderID" "Cyan"
    foreach ($d in (Rows "select d.OrderID, d.DoorOpeningNumber, d.DoorTypeID, d.DoorQuantity, o.OrderNo from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID where d.DoorOrderID = $id")) {
      Say ("   order {0} opening {1} {2} qty {3}" -f $d["OrderNo"], $d["DoorOpeningNumber"], $type[[int]$d["DoorTypeID"]], $d["DoorQuantity"])
    }
  }
} finally { Close-Access }
Say "Read only. Nothing was changed or sent." "Cyan"
