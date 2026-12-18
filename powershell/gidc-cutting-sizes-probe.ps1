# =====================================================================
#  GIDC  ·  cutting screen: how Access holds bifold, bypass and pivot sizes
#  (READ ONLY, 18 Dec 2026)
#  Prints the newest 15 lines of each door type with every size field, so
#  the cutting screen draws finished panels from the same numbers the office
#  and the dealer portal use. Order numbers and sizes only: no names, no prices.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [int] $Each = 15)
. "$PSScriptRoot\gidc-production-board-sync.ps1" -NoRun -Database $Database
Open-Access
try {
  $type = @{}; foreach ($r in (Rows "select DoorTypeID, DoorType from def_DoorTypes")) { $type[[int]$r["DoorTypeID"]] = Str $r["DoorType"] }
  $style = @{}; foreach ($r in (Rows "select DoorStyleID, DoorStyleMktgName from def_DoorStyles")) { $style[[int]$r["DoorStyleID"]] = Str $r["DoorStyleMktgName"] }
  foreach ($t in 3, 11, 4, 9, 10, 5, 6, 1, 2, 7, 8) {
    Say "== $($type[$t]) (type $t)" "Cyan"
    foreach ($l in (Rows "select top $Each d.*, o.OrderNo from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID where d.DoorTypeID = $t and d.DoorProductTypeID = 1 order by d.DoorOrderID desc")) {
      $p = Rows "select DoorOrderPanelID, DoorNumber, DoorPosition, DoorActive, DoorPin, DoorStyleID from DoorOrderPanels where DoorOrderID = $($l['DoorOrderID'])"
      Say ("job {0} op {1} qty {2} | open {3} x {4} | order {5} x {6} | resized {7} x {8} | panelcut {9} x {10} | manual {11} x {12} | overlap {13} | {14} {15} | restile {16} rerail {17} | bump {18} L {19} R {20} valance {21} | handle {22} bore {23} | ast {24} | status {25} | note {26}" -f `
        $l["OrderNo"], $l["DoorOpeningNumber"], $l["DoorQuantity"], $l["DoorOpeningWidth"], $l["DoorOpeningHeight"], $l["DoorOrderWidth"], $l["DoorOrderHeight"],
        $l["DoorResizedWidth"], $l["DoorResizedHeight"], $l["DoorPanelCutWidth"], $l["DoorPanelCutHeight"], $l["DoorWidthManual"], $l["DoorHeightManual"],
        $l["DoorOrderOverlap"], $l["DoorCore"], $l["DoorOrderThickness"], $l["DoorReStile"], $l["DoorReRail"], $l["DoorBumpStops"], $l["DoorBumpStopLength_L"],
        $l["DoorBumpStopLength_R"], $l["DoorValanceLength"], $l["DoorHandleTypeID"], $l["DoorBoreHandleHole"], $l["DoorAstragal"], $l["DoorProductionStatusID"], (Str $l["DoorNote"]))
      Say ("      panels: " + (($p | ForEach-Object { "{0} {1}{2}{3}{4} {5}" -f $_["DoorOrderPanelID"], $_["DoorNumber"], $_["DoorPosition"], $(if ($_["DoorActive"]) { " act" } else { "" }), $(if ($_["DoorPin"]) { " pin" } else { "" }), $style[[int]$_["DoorStyleID"]] }) -join " | ") + "  style list: " + (Str $l["DoorStyleModelList"]))
    }
  }
  Say "== 8598 as DoorOrderID" "Cyan"
  foreach ($d in (Rows "select d.DoorOrderID, d.DoorTypeID, d.DoorQuantity, d.DoorBumpStops, d.DoorValanceLength, d.DoorOpeningNumber, o.OrderNo from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID where d.DoorOrderID = 8598")) {
    Say ("   job {0} op {1} {2} qty {3} bump {4} valance {5}" -f $d["OrderNo"], $d["DoorOpeningNumber"], $type[[int]$d["DoorTypeID"]], $d["DoorQuantity"], $d["DoorBumpStops"], $d["DoorValanceLength"])
  }
  Say "== 15372's line" "Cyan"
  foreach ($d in (Rows "select p.DoorOrderID from DoorOrderPanels as p where p.DoorOrderPanelID = 15372")) { Say "   DoorOrderID $($d['DoorOrderID'])" }
} finally { Close-Access }
Say "Read only. Nothing was changed or sent." "Cyan"
