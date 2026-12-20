# =====================================================================
#  GIDC  ·  Glissade and GDL Wood names in Access, READ ONLY  (20 Dec 2026)
#
#  Andrew 20 Dec: map the blank Glissade fields to the names he sees on
#  the Access Door Order page. Prints the small lookup tables (product
#  types, door types, styles, production statuses, frame and insert
#  colours) and the most recent GDL door lines with their names.
#
#  Mode=Read. Writes nothing to Access. No customer names, addresses or
#  prices: door lines show only the job number, location and the fields
#  below. Safe to run any number of times.
# =====================================================================
param(
  [string] $Database = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",
  [int]    $Lines = 25
)
$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Database)) { $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb" }
if (-not (Test-Path -LiteralPath $Database)) { Write-Host "Cannot see the database"; exit 1 }
$cn = New-Object -ComObject ADODB.Connection
$opened = $false
foreach ($ver in @("16.0", "12.0")) {
  try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true; break } catch { }
}
if (-not $opened) { Write-Host "Could not open the database read only."; exit 1 }
Write-Host "Opened read only: $Database"

function Show($title, $sql) {
  Write-Host ""; Write-Host "== $title"
  try {
    $rs = $cn.Execute($sql)
    $names = @(); for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $names += [string]$rs.Fields.Item($i).Name }
    Write-Host ($names -join " | ")
    while (-not $rs.EOF) {
      $v = @(); for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $x = $rs.Fields.Item($i).Value; $v += $(if ($x -eq $null -or $x -is [System.DBNull]) { "" } else { ([string]$x) -replace "[\r\n]+", " " }) }
      Write-Host ($v -join " | ")
      $rs.MoveNext()
    }
    $rs.Close()
  } catch { Write-Host "  (could not read: $($_.Exception.Message))" }
}

Show "DOOR PRODUCT TYPES" "select * from def_DoorProductTypes"
Show "DOOR TYPES" "select * from def_DoorTypes"
Show "DOOR STYLES FOR GDL (product types 2 and 3)" "select * from def_DoorStyles where DoorProductTypeID in (2, 3)"
Show "DOOR PRODUCTION STATUSES" "select * from def_DoorProductionStatus"
Show "GDL COLOURS (frame, insert type, insert colour)" "select * from def_DoorColours where DoorProductTypeID in (2, 3)"
# the style and model live on the panel rows (DoorOrderPanels), not on the door line
$c = $cn.Execute("select top 1 * from DoorOrders")
$n = @(); for ($i = 0; $i -lt $c.Fields.Count; $i++) { $n += [string]$c.Fields.Item($i).Name }; $c.Close()
Write-Host ""; Write-Host "== DOOR ORDERS COLUMNS"; Write-Host ($n -join ", ")
$c = $cn.Execute("select top 1 * from DoorOrderPanels")
$n = @(); for ($i = 0; $i -lt $c.Fields.Count; $i++) { $n += [string]$c.Fields.Item($i).Name }; $c.Close()
Write-Host ""; Write-Host "== DOOR ORDER PANELS COLUMNS"; Write-Host ($n -join ", ")
Show "GDL LINE COUNTS BY PRODUCT AND TYPE" "select DoorProductTypeID, DoorTypeID, count(*) as N from DoorOrders where DoorProductTypeID in (2, 3) group by DoorProductTypeID, DoorTypeID"
Show "GDL PANEL COUNTS BY STYLE" "select d.DoorProductTypeID, p.DoorStyleID, count(*) as N from DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID where d.DoorProductTypeID in (2, 3) group by d.DoorProductTypeID, p.DoorStyleID"
Show "GDL QUANTITY BY PRODUCT AND TYPE" "select DoorProductTypeID, DoorTypeID, DoorQuantity, count(*) as N, min(DoorOpeningWidth) as MinW, max(DoorOpeningWidth) as MaxW from DoorOrders where DoorProductTypeID in (2, 3) group by DoorProductTypeID, DoorTypeID, DoorQuantity"
Show "GDL PANEL ROWS PER LINE (bifold)" "select d.DoorQuantity, d.DoorOpeningWidth, count(p.DoorOrderPanelID) as Panels from DoorOrders as d left join DoorOrderPanels as p on p.DoorOrderID = d.DoorOrderID where d.DoorProductTypeID in (2, 3) and d.DoorTypeID = 3 group by d.DoorOrderID, d.DoorQuantity, d.DoorOpeningWidth"
Show "RECENT GDL DOOR LINES" ("select top $Lines o.OrderNo, d.DoorOpeningNumber, d.DoorLocation, d.DoorQuantity, d.DoorProductTypeID, d.DoorTypeID, d.DoorCore, d.DoorOrderThickness, d.DoorProductionStatusID, d.DoorOrderStatusID, d.DoorStyleModelList from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID where d.DoorProductTypeID in (2, 3) order by d.DoorOrderID desc")
$cn.Close()
Write-Host ""; Write-Host "Done. Nothing was written."
