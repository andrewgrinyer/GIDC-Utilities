# READ ONLY (Mode=Read). Concept SGA (GDL) supplier tool, 22 Dec 2026.
# Andrew: "build the GDL tool which has sent orders to Concept SGA".
# Finds what Access holds for GDL lines (product type 2 GDL Wood, 3 GDL
# Aluminum, or a type 0 line whose panel style is GDL):
#  - product types, product type details (names), production statuses
#  - the GDL styles and the supplier fields on them
#  - Orders / DoorOrders columns that mention supplier, GDL, order or ETA
#  - for each open order with GDL lines: status, ticks, every
#    ProductsSelected row (all product types) with its date details, and
#    the GDL lines with production status
#  - counts of which dates are filled on GDL orders, last 12 months
# Nothing is written. Customer names are cut to last name + number only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [int] $DaysBack = 400)
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return , $out }
function Cols($t) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from [$t]", $cn, 0, 1); $n = @($rs.Fields | ForEach-Object { $_.Name }); $rs.Close(); return $n }
function S($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([string]$v).Trim() } }
function N0($v) { if ($null -eq $v -or $v -is [DBNull] -or "$v" -eq "") { 0 } else { [int]$v } }
function D($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { try { ([datetime]$v).ToString("yyyy-MM-dd") } catch { "" } } }
$since = "#" + (Get-Date).Date.AddDays(-$DaysBack).ToString("MM/dd/yyyy") + "#"

"== def_ProductTypes"
foreach ($r in (Rows "select * from def_ProductTypes")) { "  " + (($r.Keys | Sort-Object | ForEach-Object { "$_=" + (S $r[$_]) }) -join "  ") }
"== def_ProductTypeDetails (names kept, printed in the first run)"
$dc = Cols "def_ProductTypeDetails"; "  columns: " + ($dc -join ", ")
$detName = @{}
foreach ($r in (Rows "select * from def_ProductTypeDetails")) { $detName[[int]$r.ProductTypeDetailID] = S $r.ProductTypeDetailName
  if ($false) { "  {0} | {1} | {2} | {3}" -f (S $r.ProductTypeDetailID), (S $r.ProductTypeID), (S $r.ProductTypeDetailName), (S $r.ProductTypeDetailInputFormat) } }
if ($false) {
"== def_DoorProductionStatus"
foreach ($r in (Rows "select * from def_DoorProductionStatus order by SortOrder")) { "  {0} {1} sort {2}" -f (S $r.DoorProductionStatusID), (S $r.DoorProductionStatusName), (S $r.SortOrder) }
"== def_OrderStatus"
foreach ($r in (Rows "select * from def_OrderStatus")) { "  {0} {1}" -f (S $r.OrderStatusID), (S $r.OrderStatusName) }
}
"== tables whose name mentions supplier, vendor or GDL"
$sch = $cn.OpenSchema(20); while (-not $sch.EOF) { $t = S $sch.Fields.Item("TABLE_NAME").Value; if ($sch.Fields.Item("TABLE_TYPE").Value -eq "TABLE" -and $t -match 'suppl|vendor|gdl|glis|sga|concept') { "  $t : " + ((Cols $t) -join ", ") }; $sch.MoveNext() }; $sch.Close()
"== Orders columns (supplier / order / eta / gdl)"
"  " + ((Cols "Orders" | Where-Object { $_ -match 'suppl|order|eta|gdl|glis|arriv|ship|po' }) -join ", ")
"== DoorOrders columns (supplier / order / eta / gdl / date)"
"  " + ((Cols "DoorOrders" | Where-Object { $_ -match 'suppl|eta|gdl|glis|arriv|ship|po|date|recei|status|frame|insert|colou?r' }) -join ", ")
"== def_DoorStyles GDL styles (product type 2 or 3), quiet"
$sc = Cols "def_DoorStyles"; "  columns: " + ($sc -join ", ")
$gdlStyle = @{}
foreach ($r in (Rows "select * from def_DoorStyles")) { $pt = N0 $r.DoorProductTypeID
  if ($pt -in @(2, 3)) { $gdlStyle[[int]$r.DoorStyleID] = $true
    if ($false) { ("  {0} {1} [{2}] pt={3} " -f (S $r.DoorStyleID), (S $r.DoorStyleMktgName), (S $r.DoorStyleMfgName), $pt) + (($sc | Where-Object { $_ -match 'suppl|mfg|vendor' } | ForEach-Object { "$_=" + (S $r[$_]) }) -join " ") } } }

# GDL lines of open orders
$os = @{}; foreach ($r in (Rows "select * from def_OrderStatus")) { $os[[int]$r.OrderStatusID] = S $r.OrderStatusName }
$ps = @{}; foreach ($r in (Rows "select * from def_DoorProductionStatus")) { $ps[[int]$r.DoorProductionStatusID] = S $r.DoorProductionStatusName }
$pan = @{}
foreach ($r in (Rows "select p.DoorOrderID as L, p.DoorStyleID as S from (DoorOrderPanels p inner join DoorOrders d on d.DoorOrderID = p.DoorOrderID) inner join Orders o on o.OrderID = d.OrderID where o.SalesDate >= $since")) {
  $l = N0 $r.L; if (-not $pan[$l]) { $pan[$l] = @() }; $pan[$l] += (N0 $r.S) }
$ocols = Cols "Orders"; $tickCols = @($ocols | Where-Object { $_ -match '^SupplierOrder' })
$sel = "o.OrderID, o.OrderNo, o.EstimateID, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, e.LastName, e.FirstName, e.Address1" + (($tickCols | ForEach-Object { ", o.$_" }) -join "")
$lines = Rows "select $sel, d.DoorOrderID, d.DoorOpeningNumber, d.DoorProductTypeID as PT, d.DoorTypeID, d.DoorQuantity, d.DoorProductionStatusID, d.DoorStyleModelList
                 from (DoorOrders d inner join Orders o on o.OrderID = d.OrderID) left join Estimates e on e.EstimateID = o.EstimateID
                where o.SalesDate >= $since order by o.OrderNo, d.DoorOpeningNumber"
$byOrder = [ordered]@{}
foreach ($l in $lines) {
  $g = ((N0 $l.PT) -in @(2, 3)) -or (@($pan[(N0 $l.DoorOrderID)] | Where-Object { $gdlStyle[[int]$_] }).Count -gt 0)
  $k = [string](N0 $l.OrderID)
  if (-not $byOrder.Contains($k)) { $byOrder[$k] = @{ o = $l; gdl = @(); door = 0 } }
  if ($g) { $byOrder[$k].gdl += $l } else { $byOrder[$k].door++ }
}
$gdlOrders = @($byOrder.Values | Where-Object { $_.gdl.Count })
"== orders sold in the last $DaysBack days with GDL lines: " + $gdlOrders.Count
$fill = @{}; $open = 0
foreach ($x in $gdlOrders) {
  $o = $x.o; $st = $os[(N0 $o.OrderStatusID)]
  $psel = Rows ("select ps.ProductSelectedID, ps.ProductTypeID from ProductsSelected ps where ps.EstimateID = " + (N0 $o.EstimateID))
  $dates = @()
  foreach ($p in $psel) {
    foreach ($d in (Rows ("select ProductTypeDetailID as I, ProductTypeDetailValue_DateTime as V, ProductTypeDetailValue_Checkbox as C, ProductTypeDetailValue_Text as T from ProductsSelectedDetails where ProductSelectedID = " + (N0 $p.ProductSelectedID)))) {
      $v = D $d.V
      if ((N0 $p.ProductTypeID) -eq 3 -and -not $v) { $t = S $d.T; $c = S $d.C; if ($t -or $c) { $key = "pt3:" + (S $d.I) + " " + $detName[(N0 $d.I)]; $fill[$key + " (text/tick)"] = 1 + [int]$fill[$key + " (text/tick)"]; $dates += "{0}=[{1}|{2}]" -f $key, $t, $c } }
      if ($v) { $key = "pt" + (S $p.ProductTypeID) + ":" + (S $d.I) + " " + $detName[(N0 $d.I)]; $fill[$key] = 1 + [int]$fill[$key]; $dates += "{0}={1}" -f $key, $v } } }
  if ($st -match 'complet|cancel|invoic') { continue }
  $open++
  $name = (S $o.LastName) + " " + ((S $o.FirstName) -replace '^(\D).*$', '$1.')
  $num = if ((S $o.Address1) -match '^\s*(\d+)') { $Matches[1] } else { "" }
  ""
  "ORDER {0} ({1} {2}) status {3}; sold {4}; install {5}; other door lines {6}; ticks {7}" -f (S $o.OrderNo), $name, $num, $st, (D $o.SalesDate), (D $o.InstallBookedDate), $x.door, (($tickCols | ForEach-Object { "$_=" + (S $o[$_]) }) -join " ")
  "  SGA tick " + (S $o.SupplierOrderSGA) + "; products: " + (($psel | ForEach-Object { "pt" + (S $_.ProductTypeID) }) -join ", ")
  "  dates: " + ($dates -join "; ")
  foreach ($l in $x.gdl) { "  GDL line {0}: pt {1} type {2} qty {3} status {4} styles {5}" -f (S $l.DoorOpeningNumber), (S $l.PT), (S $l.DoorTypeID), (S $l.DoorQuantity), $ps[(N0 $l.DoorProductionStatusID)], (S $l.DoorStyleModelList) }
}
""
"== open GDL orders: $open"
"== dates filled on GDL orders (all statuses, last $DaysBack days), count of orders: product type:detail name"
foreach ($k in ($fill.Keys | Sort-Object)) { "  {0}  {1}" -f $fill[$k], $k }
$cn.Close()
