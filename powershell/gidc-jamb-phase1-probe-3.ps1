# GIDC · Phase 1 jamb probe 3 (READ ONLY, 24 Dec 2026): tries the new retail
# backlog SQL beside the old one, and counts orders at 12 Revisit/Repair Booked
# with no install date (the ones Ordered Items will no longer call Received).
# Mode=Read, nothing written or sent. Counts only.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection; $ok = $false
foreach ($ver in @("16.0", "12.0")) { if ($ok) { break }; try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $ok = $true } catch { } }
if (-not $ok) { throw "Could not open read only" }
function One($sql) { $rs = $cn.Execute($sql); $v = $rs.Fields.Item(0).Value; $rs.Close(); return $v }
try {
  $base = "from (DoorOrders as dr inner join Orders as o on o.OrderID = dr.OrderID) inner join Estimates as e on e.EstimateID = o.EstimateID where dr.DoorProductTypeID = 1"
  "old backlog doors (all sale types): " + (One "select sum(dr.DoorQuantity) $base and o.OrderStatusID >= 1 and o.OrderStatusID <= 9")
  "new backlog doors (all sale types): " + (One "select sum(dr.DoorQuantity) $base and ((o.OrderStatusID >= 1 and o.OrderStatusID <= 9) or (o.OrderStatusID = 12 and o.InstallBookedDate is null))")
  "orders at 12 with no install date: " + (One "select count(*) from Orders where OrderStatusID = 12 and InstallBookedDate is null")
  "orders at 12 with an install date: " + (One "select count(*) from Orders where OrderStatusID = 12 and InstallBookedDate is not null")
} finally { $cn.Close() }
"Read only. Nothing was changed or sent."
