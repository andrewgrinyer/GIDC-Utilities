# =====================================================================
#  GIDC · Exact stock probe (READ ONLY, 22 Dec 2026)
#  Andrew: hardware comes off stock on the install day; dealer orders have
#  no hardware; mag catches. This reads Access (Mode=Read) and prints:
#    1. DoorOrders columns about mag catches, catches, handles
#    2. what DoorMagCatch holds, by door type, on Grinyer (non dealer) orders
#       sold in the last year
#    3. how dealer orders can be told apart (Orders.DealerID, name pattern)
#    4. install dates on recent orders with hardware
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$c = New-Object -ComObject ADODB.Connection
foreach ($v in @("16.0", "12.0")) { try { $c.Open("Provider=Microsoft.ACE.OLEDB.$v;Data Source=$Database;Mode=Read"); break } catch { } }
function Rows($sql) { $rs = $c.Execute($sql); $out = @(); while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; return $out }
function Cols($t) { $rs = $c.Execute("select top 1 * from [$t]"); $o = @(); foreach ($f in $rs.Fields) { $o += $f.Name }; return $o }

"=== 1. DoorOrders columns (mag, catch, handle, hinge, dealer)"
$cols = Cols "DoorOrders"
($cols | Where-Object { $_ -match '(?i)mag|catch|handle|hinge|stop|pull|bolt|lock|knob' }) -join ", "
"Orders columns: " + ((Cols "Orders" | Where-Object { $_ -match '(?i)dealer|install|complete|status' }) -join ", ")

$since = (Get-Date).Date.AddDays(-365).ToString("MM/dd/yyyy")
$dealerWhere = "(o.DealerID is not null and o.DealerID <> 0)"

"=== 2. DoorMagCatch values, Grinyer orders (no DealerID) with an install in the last year"
if ($cols -contains "DoorMagCatch") {
  Rows "select d.DoorTypeID, d.DoorProductTypeID, d.DoorMagCatch as Mag, count(*) as Lines, sum(d.DoorQuantity) as Doors
          from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID
         where not $dealerWhere and o.InstallBookedDate >= #$since#
         group by d.DoorTypeID, d.DoorProductTypeID, d.DoorMagCatch
         order by d.DoorTypeID, d.DoorProductTypeID, d.DoorMagCatch" | Format-Table -AutoSize | Out-String -Width 200
  "Same, dealer orders:"
  Rows "select d.DoorMagCatch as Mag, count(*) as Lines from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID
         where $dealerWhere and o.OrderID > 0 group by d.DoorMagCatch" | Format-Table -AutoSize | Out-String -Width 200
} else { "No DoorMagCatch column." }
"Door types:"
try { Rows "select * from def_DoorTypes" | Format-Table -AutoSize | Out-String -Width 200 } catch { "no def_DoorTypes: $($_.Exception.Message)" }
foreach ($t in @("def_DoorMagCatch", "def_MagCatch", "def_DoorMagCatches")) { try { "Table ${t}:"; Rows "select * from [$t]" | Format-Table -AutoSize | Out-String -Width 200 } catch { } }

"=== 3. Dealer orders: DealerID filled vs name pattern, orders sold in the last 120 days"
$since2 = (Get-Date).Date.AddDays(-120).ToString("MM/dd/yyyy")
$rows = Rows "select o.OrderID, o.DealerID, o.InstallBookedDate, e.FirstName, e.LastName from Orders as o inner join Estimates as e on e.OrderID = o.OrderID
               where o.OrderID in (select distinct d.OrderID from DoorOrders as d) and o.OrderID > (select max(OrderID) - 600 from Orders)"
$a = 0; $b = 0; $both = 0; $codeOnly = 0; $idOnly = 0; $inst = 0
foreach ($r in $rows) {
  $byId = ("$($r.DealerID)" -ne "" -and "$($r.DealerID)" -ne "0")
  $byName = ("$($r.FirstName)".Trim() -match '^\d+[A-Za-z]?$') -and ("$($r.LastName)".Trim() -cmatch '^[A-Z]{2,5}\s')
  if ($byId) { $a++ }; if ($byName) { $b++ }; if ($byId -and $byName) { $both++ }
  if ($byName -and -not $byId) { $codeOnly++ }; if ($byId -and -not $byName) { $idOnly++ }
  if ($byId -and "$($r.InstallBookedDate)" -ne "") { $inst++ }
}
"last 600 orders with doors: $($rows.Count); DealerID filled $a; dealer name pattern $b; both $both; name only $codeOnly; DealerID only $idOnly; dealer with install date $inst"
"DealerID values:"; Rows "select DealerID, count(*) as n from Orders where OrderID > (select max(OrderID) - 600 from Orders) group by DealerID" | Format-Table -AutoSize | Out-String -Width 200
"Name only examples:"; $rows | Where-Object { ("$($_.FirstName)".Trim() -match '^\d+[A-Za-z]?$') -and ("$($_.LastName)".Trim() -cmatch '^[A-Z]{2,5}\s') -and -not ("$($_.DealerID)" -ne "" -and "$($_.DealerID)" -ne "0") } | Select-Object -First 8 | Format-Table -AutoSize | Out-String -Width 200
"DealerID only examples:"; $rows | Where-Object { ("$($_.DealerID)" -ne "" -and "$($_.DealerID)" -ne "0") -and -not (("$($_.FirstName)".Trim() -match '^\d+[A-Za-z]?$') -and ("$($_.LastName)".Trim() -cmatch '^[A-Z]{2,5}\s')) } | Select-Object -First 8 | Format-Table -AutoSize | Out-String -Width 200

"=== 4. Hardware on dealer orders (hinge qty, track length) last 600 orders"
Rows "select iif($dealerWhere, 'dealer', 'grinyer') as k, count(*) as Lines, sum(iif(d.DoorHingeQuantity > 0, 1, 0)) as WithHinges, sum(iif(d.DoorTypeID = 4, 1, 0)) as Bypass
        from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID where o.OrderID > (select max(OrderID) - 600 from Orders)
       group by iif($dealerWhere, 'dealer', 'grinyer')" | Format-Table -AutoSize | Out-String -Width 200
"Grinyer orders installed in the last 30 days, and the next 30: " + (Rows ("select count(*) as n from Orders as o where not $dealerWhere and o.InstallBookedDate >= #" + (Get-Date).Date.AddDays(-30).ToString("MM/dd/yyyy") + "# and o.InstallBookedDate < #" + (Get-Date).Date.AddDays(30).ToString("MM/dd/yyyy") + "#"))[0].n
$c.Close()
