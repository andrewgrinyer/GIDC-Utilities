# =====================================================================
#  GIDC  ·  Access door lines export, READ ONLY   (dealer order to Access, step 4)
#
#  The Access side of the size check. Writes every door line and panel
#  row of the most recent dealer orders to two CSV files, so the dealer
#  portal's sizing rules can be run over the same orders and every
#  difference shown to Andrew before anything is written to Access.
#
#  Mode=Read. Writes nothing to Access. Door lines carry the location
#  ("Bed 1") and sizes only: no customer name, address, phone or price.
#
#  It saves access-door-lines.csv and access-door-panels.csv beside itself.
# =====================================================================
param(
  [string]   $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string[]] $Tags = @("SFD", "CIN", "CDC", "PIT", "GID", "GIDC"),
  [int]      $Orders = 120
)
$ErrorActionPreference = "Stop"
$here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }

if (-not (Test-Path -LiteralPath $Database)) { Say "Cannot see $Database" "Red"; exit 1 }
$cn = New-Object -ComObject ADODB.Connection
$opened = $false
foreach ($ver in @("16.0", "12.0")) {
  try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true; break } catch { }
}
if (-not $opened) { Say "Could not open the database read only." "Red"; exit 1 }
Say "Opened read only." "Green"

function ToCsv($sql, $file) {
  $rs = $cn.Execute($sql)
  $names = @(); for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $names += [string]$rs.Fields.Item($i).Name }
  $out = New-Object System.Collections.Generic.List[string]
  $out.Add(($names | ForEach-Object { '"' + $_ + '"' }) -join ",")
  $n = 0
  while (-not $rs.EOF) {
    $vals = @()
    for ($i = 0; $i -lt $rs.Fields.Count; $i++) {
      $v = $rs.Fields.Item($i).Value
      $s = if ($v -eq $null -or $v -is [System.DBNull]) { "" } elseif ($v -is [datetime]) { $v.ToString("yyyy-MM-dd HH:mm") } else { [string]$v }
      $vals += '"' + ($s -replace '"', '""' -replace "[\r\n]+", " ") + '"'
    }
    $out.Add($vals -join ",")
    $rs.MoveNext(); $n++
  }
  $rs.Close()
  [System.IO.File]::WriteAllLines((Join-Path $here $file), $out)
  Say ("  {0} rows saved to {1}" -f $n, $file)
}

# the recent orders that have door lines (dealer and Grinyer alike)
$ids = @()
$rs = $cn.Execute("select top $Orders o.OrderID from Orders as o where exists (select 1 from DoorOrders as d where d.OrderID = o.OrderID) order by o.OrderID desc")
while (-not $rs.EOF) { $ids += [string]$rs.Fields.Item(0).Value; $rs.MoveNext() }
$rs.Close()
if (-not $ids.Count) { Say "No orders with door lines found." "Yellow"; exit 0 }
$list = $ids -join ","
Say ("{0} recent orders with door lines" -f $ids.Count)

$cols = "d.DoorOrderID, d.OrderID, o.OrderNo, d.DoorOpeningNumber, d.DoorLocation, d.DoorProductTypeID, d.DoorTypeID, d.DoorCore, d.DoorQuantity, " +
        "d.DoorOpeningWidth, d.DoorOpeningHeight, d.DoorWidthManual, d.DoorHeightManual, d.DoorOrderWidth, d.DoorOrderHeight, d.DoorOrderThickness, d.DoorOrderOverlap, " +
        "d.DoorStyleModelList, d.DoorResizedWidth, d.DoorResizedHeight, d.DoorCutOnRouter, d.DoorBoreHandleHole, d.DoorPaintColourID, d.DoorPaintColourName, " +
        "d.DoorHingeQuantity, d.DoorHingeSize, d.DoorHingeRadius, d.DoorMagCatch, d.DoorAstragal, d.DoorFlushBolt, d.DoorPanelCutWidth, d.DoorPanelCutHeight, " +
        "d.DoorTrackNumber, d.DoorTrackLength, d.DoorValanceLength, d.DoorFloorGuideNumber, d.DoorFingerPullNumber, d.DoorRollerSetNumber, d.DoorBumpStops, " +
        "d.DoorHandleTypeID, d.DoorHandleFinishID, d.DoorHandleStyleID, d.DoorHandleID, d.DoorTrimStyleID, d.DoorBarnTrack, d.DoorOrderStatusID, d.DoorProductionStatusID, " +
        "d.DoorReviewed, d.CreatedBy, d.DoorJamb, d.DoorJambThickness, d.DoorRouterStop, d.DoorReRail, d.DoorReStile"
ToCsv "select $cols from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID where d.OrderID in ($list) order by d.OrderID desc, d.DoorOpeningNumber" "access-door-lines.csv"
ToCsv "select p.*, d.OrderID, d.DoorOpeningNumber from DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID where d.OrderID in ($list) order by d.OrderID desc, d.DoorOpeningNumber, p.DoorPosition" "access-door-panels.csv"

$cn.Close()
Say ""
Say "Done. Nothing in Access was changed. Send access-door-lines.csv and access-door-panels.csv back in the chat." "Green"
