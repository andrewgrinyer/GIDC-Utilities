# READ ONLY. What Access holds for each GDL door on the open Concept SGA orders
# (Andrew 22 Dec 2026: "add more detail to the GDL door order page"). Prints every
# non blank DoorOrders column of each GDL line, its DoorOrderPanels rows, and the
# ProductsSelectedDetails of the Grinyer Door Line product. Nothing is written.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [string] $Orders = "5176,5186,5135,5214,5223,5173,5193,5244,5215,5196")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += , $h; $rs.MoveNext() }; $rs.Close(); return , $out }
function Blank($v) { return $null -eq $v -or $v -is [DBNull] -or ([string]$v).Trim() -eq "" -or ([string]$v) -eq "0" -or ([string]$v) -eq "False" }
function Line($h, $skip) { ($h.Keys | Where-Object { $_ -notin $skip -and -not (Blank $h[$_]) } | ForEach-Object { "$_=" + $h[$_] }) -join " | " }
$names = @{}
foreach ($t in @(@("def_DoorColours", "DoorColourID", "DoorColourName"), @("def_DoorTypes", "DoorTypeID", "DoorType"), @("def_DoorStyles", "DoorStyleID", "DoorStyleMktgName"))) {
  try { foreach ($r in (Rows "select $($t[1]) as I, $($t[2]) as N from $($t[0])")) { $names["$($t[0]):$($r.I)"] = [string]$r.N } } catch { "lookup $($t[0]): $($_.Exception.Message)" } }
"== lookup tables that look like GDL options"
$sch = $cn.OpenSchema(20); $tabs = @(); while (-not $sch.EOF) { $n = [string]$sch.Fields.Item("TABLE_NAME").Value; if ($n -match '^def_' -and $n -match 'Door|Track|Insert|Frame|Glis|GDL|Bump|Roller|Panel') { $tabs += $n }; $sch.MoveNext() }; $sch.Close()
$tabs -join ", "
"== DoorOrderPanels columns"
((Rows "select top 1 * from DoorOrderPanels")[0].Keys) -join ", "
foreach ($no in ($Orders -split ',')) {
  $o = Rows "select OrderID, OrderNo, EstimateID from Orders where OrderNo = $no"
  if (-not $o.Count) { "== order $no not found"; continue }
  $oid = $o[0].OrderID; $eid = $o[0].EstimateID
  "=================== order $no (OrderID $oid)"
  foreach ($d in (Rows "select * from DoorOrders where OrderID = $oid order by DoorOpeningNumber")) {
    $pt = [int]("0" + $d.DoorProductTypeID)
    if ($pt -notin @(2, 3)) { "  door line $($d.DoorOpeningNumber): product type $pt (not GDL)"; continue }
    "  -- opening $($d.DoorOpeningNumber) type " + $names["def_DoorTypes:$($d.DoorTypeID)"] + " frame " + $names["def_DoorColours:$($d.DoorFrameColourID)"] + " insert type " + $names["def_DoorColours:$($d.DoorInsertTypeID)"] + " insert colour " + $names["def_DoorColours:$($d.DoorInsertColourID)"]
    "     " + (Line $d @("OrderID", "EstimateID"))
    foreach ($p in (Rows "select * from DoorOrderPanels where DoorOrderID = $($d.DoorOrderID)")) { "     panel: " + (Line $p @("DoorOrderID")) + " style " + $names["def_DoorStyles:$($p.DoorStyleID)"] }
  }
  foreach ($r in (Rows "select d.ProductTypeDetailID, t.ProductTypeDetailName, d.ProductTypeDetailValue_Text, d.ProductTypeDetailValue_Checkbox from (ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID) left join def_ProductTypeDetails t on t.ProductTypeDetailID = d.ProductTypeDetailID where ps.EstimateID = $eid and ps.ProductTypeID = 3")) {
    if (-not (Blank $r.ProductTypeDetailValue_Text) -or -not (Blank $r.ProductTypeDetailValue_Checkbox)) { "  gdl detail $($r.ProductTypeDetailID) $($r.ProductTypeDetailName) = $($r.ProductTypeDetailValue_Text) tick $($r.ProductTypeDetailValue_Checkbox)" } }
}
$cn.Close()
