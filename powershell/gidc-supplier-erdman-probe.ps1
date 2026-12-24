# READ ONLY. Supplier tracker probe 5 (22 Dec 2026). Andrew: "SFD erdman 8764
# would be doors ordered for South Florida Doors and should have an order in
# Access to match". Looks in every status, any age, for Erdman spelled any
# way (Erdman, Erdmann, Erdmen, Ertman, Herdman), for 8764 alone in the name
# or address, and for SFD jobs sold since September. Also lists the DoorOrders
# columns about mag catches, handles and tracks (Elmira Hardware tab).
# Mode=Read. Prints customer last names, numbers, statuses and dates only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = @{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return $out }
function S($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([string]$v).Trim() } }
function D($v) { if ($null -eq $v -or $v -is [DBNull]) { "" } else { ([datetime]$v).ToString("yyyy-MM-dd") } }
$os = @{}; foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $os[[int]$r.OrderStatusID] = S $r.OrderStatusName }
function Show($title, $where) {
  "== $title"
  $rows = Rows ("select e.EstimateID, e.EstimateNo, e.LastName, e.FirstName, e.Address1, e.City, o.OrderID, o.OrderNo, o.OrderStatusID, o.SalesDate, " +
                "(select count(*) from DoorOrders d where d.OrderID = o.OrderID) as Lines " +
                "from Estimates e left join Orders o on o.EstimateID = e.EstimateID where $where")
  if (-not $rows) { "  none"; return }
  foreach ($r in $rows) {
    "  est {0} ({1}) | {2} / {3} | {4}, {5} | order {6} no {7} {8} sold {9} | door lines {10}" -f (S $r.EstimateID), (S $r.EstimateNo), (S $r.LastName), (S $r.FirstName), (S $r.Address1), (S $r.City),
      (S $r.OrderID), (S $r.OrderNo), $os[[int]("0" + (S $r.OrderStatusID))], (D $r.SalesDate), (S $r.Lines) }
}
Show "Erdman any spelling" "(e.LastName like '%ERDM%' or e.LastName like '%ERTM%' or e.LastName like '%RDMAN%' or e.FirstName like '%ERDM%' or e.Address1 like '%ERDM%')"
Show "8764 in first name, last name or address" "(e.FirstName like '%8764%' or e.LastName like '%8764%' or e.Address1 like '%8764%')"
Show "SFD jobs sold since 1 Sep 2026" "(e.LastName like 'SFD %' and o.SalesDate >= #2026-09-01#)"
"== Orders numbered 8764 or with project name like Erdman"
try { foreach ($r in (Rows "select OrderID, OrderNo, OrderStatusID, SalesDate from Orders where OrderNo = 8764")) { "  order {0} no {1} {2} {3}" -f (S $r.OrderID), (S $r.OrderNo), $os[[int]("0" + (S $r.OrderStatusID))], (D $r.SalesDate) } } catch { "  " + $_.Exception.Message }
"== DoorOrders columns about mag catches, handles, tracks, hardware"
$rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from DoorOrders", $cn, 0, 1)
foreach ($f in $rs.Fields) { if ($f.Name -match 'Mag|Handle|Track|Hardware|Catch|Roller|Guide|Pull|Bolt') { "  " + $f.Name } }; $rs.Close()
"== Orders columns about hardware"
$rs = New-Object -ComObject ADODB.Recordset; $rs.Open("select top 1 * from Orders", $cn, 0, 1)
foreach ($f in $rs.Fields) { if ($f.Name -match 'Hardware|Supplier|Mag|Handle') { "  " + $f.Name } }; $rs.Close()
$cn.Close()
