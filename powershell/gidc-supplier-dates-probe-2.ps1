# READ ONLY. Supplier tracker probe 2 (22 Dec 2026): for each P.O. on Andrew's
# current supplier sheet, the Access order it matches and its door dates
# (Arrival 29, Schedule Cut 30, Packaging 33, Install Booked). Mode=Read.
# Prints only the P.O.s already on the sheet, order numbers and dates.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$pos = @("OZDEMIR 17","LAROCHE 13","TITTEL 2111","STEFFAN 410","LAMACA 64","SHP00001","CIN BROOKBANK 1219","CDC MCDEVITT 333","DEL BONO 1701",
 "THOMPSON 3600","MACDONALD 364","GUERTIN","CDC KELLER 144","CIN FRONCZEK 3044","CIN KIRCHGESSNER 7240","KENDALL 15","CDC NAYAK 57","CDC SIEGEL 1114",
 "DRAKE 39","SITAL 716","STARRS 374","CDC PULVIRENTI 550","CDC PASAYE 1466","ASHNAEI 51","HECTOR 1425","CDC PEARSON 2524","ROY 587","TAWS 17378",
 "CIN MAYER 9996","CIN HOSKINS 833","CIN WOO 250","CDC BIGUS 1850","CIN GLOSSNER 7858","COLQUHOUN 20","CASTONGUAY 2167","MCTAVISH 232","APPLEBY 329","SUPPA 21")
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return $out }
function S($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([string]$v).Trim() } }
function D($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([datetime]$v).ToString("yyyy-MM-dd") } }
function PoOf($last, $first, $addr) {
  if ($last -match '^[A-Za-z]{2,4}\s+\S' -and $first -match '^\d+[A-Za-z]?$') { return ("$last $first").ToUpperInvariant() }
  $n = if ($addr -match '^\s*(\d+)') { $Matches[1] } else { "" }
  return ((@($last, $n) | Where-Object { $_ }) -join " ").ToUpperInvariant()
}
$os = @{}; foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $os[[int]$r.OrderStatusID] = S $r.OrderStatusName }
$det = @{}
foreach ($r in (Rows "select ps.EstimateID as E, d.ProductTypeDetailID as D, d.ProductTypeDetailValue_DateTime as V from ProductsSelectedDetails d inner join ProductsSelected ps on ps.ProductSelectedID = d.ProductSelectedID where ps.ProductTypeID = 1 and d.ProductTypeDetailID in (28,29,30,31,32,33) and d.ProductTypeDetailValue_DateTime is not null")) {
  $e = [int]$r.E; if (-not $det.ContainsKey($e)) { $det[$e] = @{} }; $det[$e][[int]$r.D] = $r.V }
$doors = @{}; foreach ($r in (Rows "select d.OrderID as O, count(*) as N from DoorOrderPanels p inner join DoorOrders d on d.DoorOrderID = p.DoorOrderID where d.DoorProductTypeID = 1 group by d.OrderID")) { $doors[[int]$r.O] = [int]$r.N }
$found = @{}
foreach ($r in (Rows "select o.OrderID, o.OrderNo, o.EstimateID, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, e.LastName, e.FirstName, e.Address1 from Orders o left join Estimates e on e.EstimateID = o.EstimateID where o.SalesDate >= Date() - 240")) {
  $po = PoOf (S $r.LastName) (S $r.FirstName) (S $r.Address1)
  $hit = $pos | Where-Object { $_ -eq $po -or ($_ -eq "GUERTIN" -and $po -like "GUERTIN*") }
  if (-not $hit) { continue }
  $x = $det[[int]$r.EstimateID]; if (-not $x) { $x = @{} }
  $line = "{0}|{1}|{2}|{3}|eta {4}|arrival {5}|cut {6}|prime {10}|paint {11}|pack {7}|install {8}|doors {9}" -f $hit, $po, (S $r.OrderNo), $os[[int]$r.OrderStatusID], (D $x[28]), (D $x[29]), (D $x[30]), (D $x[33]), (D $r.InstallBookedDate), $doors[[int]$r.OrderID], (D $x[31]), (D $x[32])
  $found[$hit] = 1; $line
}
"NOT FOUND: " + (($pos | Where-Object { -not $found[$_] }) -join ", ")
$cn.Close()
