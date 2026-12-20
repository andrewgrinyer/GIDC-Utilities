# =====================================================================
#  GIDC  ·  Receiving: prove the Access writer on a throwaway copy (20 Dec 2026)
#
#  Copies the TEST back end to C:\GIDC\receiving\proof\, picks a real order
#  there with a single door line and a two door line waiting for doors,
#  receives them through gidc-receiving-sync.ps1 -SlipFile, and checks:
#    1. the single line goes to Received, the order to In Production
#       (only if it was Ordered or To Be Ordered)
#    2. a two door line with ONE door received is left alone (not in the file)
#    3. running the same file again changes nothing
#    4. a GDL line (product type 3) goes to the GDL Received status (17)
#    5. a damaged door's line goes to QC Failed; the replacement makes it Received
#  Then deletes the copy. Never touches the live Access or the TEST copy.
#  Also reads the live Access read only (-WhatIf -Once) to show how many
#  open orders it would send.
# =====================================================================
param([switch] $SkipLive)   # -SkipLive: never open the live Access (e.g. while it is being compacted)
$ErrorActionPreference = 'Stop'
$src = 'D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb'
$dir = 'C:\GIDC\receiving\proof'
$sync = Join-Path $PSScriptRoot 'gidc-receiving-sync.ps1'
if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$copy = Join-Path $dir 'proof.accdb'
Copy-Item -LiteralPath $src -Destination $copy
$bad = 0
function Check($what, $got, $want) { if ("$got" -eq "$want") { Write-Host "ok   $what ($got)" -ForegroundColor Green } else { Write-Host "FAIL $what got '$got' want '$want'" -ForegroundColor Red; $script:bad++ } }
function Q($sql) {
  $c = New-Object -ComObject ADODB.Connection; $c.Open("Provider=Microsoft.ACE.OLEDB.16.0;Data Source=$copy;Mode=Read")
  try { $rs = $c.Execute($sql); $out = @(); while (-not $rs.EOF) { $h = @{}; for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }; $out += $h; $rs.MoveNext() }; $rs.Close(); return , $out } finally { $c.Close() }
}
try {
  $ord = (Q "select DoorProductionStatusID as I from def_DoorProductionStatus where ProductTypeID = 1 and DoorProductionStatusName = 'Ordered'")[0].I
  $rec = (Q "select DoorProductionStatusID as I from def_DoorProductionStatus where ProductTypeID = 1 and DoorProductionStatusName = 'Received'")[0].I
  Write-Host "Ordered = $ord, Received = $rec"
  Write-Host "Order statuses:"; foreach ($r in (Q "select OrderStatusID as I, OrderStatusName as N, SortOrder as S from def_OrderStatus order by SortOrder")) { Write-Host ("  {0} {1} (sort {2})" -f $r.I, $r.N, $r.S) }
  # an order with a 1 door line and a 2 door line, both waiting
  $cands = Q "select d.OrderID as O, d.DoorOrderID as L, (select count(*) from DoorOrderPanels p where p.DoorOrderID = d.DoorOrderID) as N, d.DoorProductionStatusID as S
              from DoorOrders d where d.DoorProductTypeID = 1 and d.DoorProductionStatusID in (1, $ord) order by d.OrderID desc"
  $pick = $null
  foreach ($g in ($cands | Group-Object { $_.O })) {
    $one = $g.Group | Where-Object { $_.N -eq 1 } | Select-Object -First 1
    $two = $g.Group | Where-Object { $_.N -eq 2 } | Select-Object -First 1
    if ($one -and $two) { $pick = @{ o = [int]$g.Name; one = $one; two = $two }; break }
  }
  if (-not $pick) { throw 'No order in the copy with a waiting 1 door line and 2 door line' }
  $before = (Q "select OrderStatusID as S from Orders where OrderID = $($pick.o)")[0].S
  $bname = (Q "select OrderStatusName as N from def_OrderStatus where OrderStatusID = $([int]$before)")[0].N
  Write-Host "Order $($pick.o) is at '$bname'; line $($pick.one.L) (1 door) at $($pick.one.S), line $($pick.two.L) (2 doors) at $($pick.two.S)"
  $slips = @(@{ slip = 1; order_id = $pick.o; order_no = "$($pick.o)"; lines = @(@{ line = [int]$pick.one.L; target = 'Received' }); waiting = @([int]$pick.two.L) })
  $f = Join-Path $dir 'slips.json'; ConvertTo-Json -InputObject $slips -Depth 6 | Set-Content -LiteralPath $f -Encoding UTF8
  & $sync -TestDatabase $copy -SlipFile $f -WorkDir (Join-Path $dir 'work')
  Check 'single door line now Received' (Q "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $($pick.one.L)")[0].S $rec
  Check 'two door line untouched' (Q "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $($pick.two.L)")[0].S $pick.two.S
  $after = (Q "select o.OrderStatusID as S, s.OrderStatusName as N from Orders o left join def_OrderStatus s on s.OrderStatusID = o.OrderStatusID where o.OrderID = $($pick.o)")[0]
  if ($bname -in @('Order Sent', 'To Be Ordered')) { Check 'order now In Production' ($after.N -replace '\s', '').ToLower() 'inproduction' } else { Check "order left at $bname" $after.S $before }
  Write-Host 'Same file again (want nothing):'
  & $sync -TestDatabase $copy -SlipFile $f -WorkDir (Join-Path $dir 'work')
  Check 'still Received' (Q "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $($pick.one.L)")[0].S $rec
  # 4. a GDL line (product type 3: Order Pending 15, Ordered 16, Received 17) goes to GDL Received
  $grec = (Q "select DoorProductionStatusID as I from def_DoorProductionStatus where ProductTypeID = 3 and DoorProductionStatusName = 'Received'")[0].I
  $g = (Q "select top 1 d.OrderID as O, d.DoorOrderID as L, d.DoorProductionStatusID as S from DoorOrders d where d.DoorProductTypeID = 3 and (d.DoorProductionStatusID in (select DoorProductionStatusID from def_DoorProductionStatus where ProductTypeID = 3 and DoorProductionStatusName in ('Order Pending', 'Ordered')) or d.DoorProductionStatusID is null) order by d.OrderID desc")
  if (-not $g.Count) { Write-Host 'No waiting GDL line in the copy (GDL check skipped)' -ForegroundColor Yellow } else {
    $g = $g[0]; Write-Host "GDL: order $($g.O) line $($g.L) at $($g.S), GDL Received = $grec"
    $slips = @(@{ slip = 2; order_id = [int]$g.O; order_no = "$($g.O)"; lines = @(@{ line = [int]$g.L; target = 'Received' }); waiting = @() })
    $f2 = Join-Path $dir 'slips-gdl.json'; ConvertTo-Json -InputObject $slips -Depth 6 | Set-Content -LiteralPath $f2 -Encoding UTF8
    & $sync -TestDatabase $copy -SlipFile $f2 -WorkDir (Join-Path $dir 'work')
    Check 'GDL line now GDL Received' (Q "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $($g.L)")[0].S $grec
  }
  # 5. damaged (Andrew 20 Dec): the two door line goes to QC Failed, then its replacement makes it Received
  $qcf = (Q "select DoorProductionStatusID as I from def_DoorProductionStatus where ProductTypeID = 1 and DoorProductionStatusName = 'QC Failed'")[0].I
  $slips = @(@{ slip = 3; order_id = $pick.o; order_no = "$($pick.o)"; lines = @(@{ line = [int]$pick.two.L; target = 'QC Failed' }); waiting = @() })
  $f3 = Join-Path $dir 'slips-damaged.json'; ConvertTo-Json -InputObject $slips -Depth 6 | Set-Content -LiteralPath $f3 -Encoding UTF8
  & $sync -TestDatabase $copy -SlipFile $f3 -WorkDir (Join-Path $dir 'work')
  Check 'damaged line now QC Failed' (Q "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $($pick.two.L)")[0].S $qcf
  $slips = @(@{ slip = 4; order_id = $pick.o; order_no = "$($pick.o)"; lines = @(@{ line = [int]$pick.two.L; target = 'Received' }); waiting = @() })
  $f4 = Join-Path $dir 'slips-replacement.json'; ConvertTo-Json -InputObject $slips -Depth 6 | Set-Content -LiteralPath $f4 -Encoding UTF8
  & $sync -TestDatabase $copy -SlipFile $f4 -WorkDir (Join-Path $dir 'work')
  Check 'replacement makes it Received' (Q "select DoorProductionStatusID as S from DoorOrders where DoorOrderID = $($pick.two.L)")[0].S $rec
  if (-not $SkipLive) {
    Write-Host 'Live Access, read only (what it would send):'
    & $sync -WhatIf -Once
  }
} finally {
  Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
}
if ($bad) { Write-Host "$bad FAILED" -ForegroundColor Red; exit 1 } else { Write-Host 'all passed' -ForegroundColor Green; exit 0 }
