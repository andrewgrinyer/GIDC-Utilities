# =====================================================================
#  GIDC  ·  Write To Access: the extras, on the TEST copy   (19 Dec 2026)
#
#  Andrew 19 Dec: "add the split parts, mixed styles and Glissade frame and
#  insert, router and stop and handles". This writes one made up order
#  "TST Extras" into the shared TEST back end with the real writer:
#    door 1  single swing, handle Passage / Schlage Residential / Latitude /
#            Camelot / Matte Black, Router and Stop ticked
#    door 2  3 door bypass, mixed styles (A Benton, B Rosario, C Kingston)
#    door 3  Glissade bypass, frame and insert from Access's own lists
#  then writes Part 2 of a split that moves door 2 to its own new job and
#  deletes it from the first job, and reads everything back.
#  Section 7 (20 Dec): Accept the Changes on a TEST job.
#
#  Only the TEST back end is opened. The live Grinyer_be.accdb is not touched.
# =====================================================================
param([string] $Target = "D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb")
$ErrorActionPreference = "Stop"
if ((Split-Path $Target -Leaf) -notmatch 'TEST') { throw "The target must be a TEST file: $Target" }
if (-not (Test-Path -LiteralPath $Target)) { throw "No TEST back end at $Target" }
$dir = "C:\GIDC\access-write\test"
New-Item -ItemType Directory -Path $dir -Force | Out-Null
. (Join-Path $PSScriptRoot "gidc-access-write.ps1") -NoRun -TestDatabase $Target -WorkDir $dir -KeepBackups 3
if ($WriteDatabase -ne $Target) { throw "The writer is not pointed at the TEST copy; stopping." }

$plans = Join-Path $PSScriptRoot "access-write-plans"
$base = Get-Content -LiteralPath (Join-Path $plans "plan-like-5211.json") -Raw -Encoding UTF8 | ConvertFrom-Json
$swing = (Get-Content -LiteralPath (Join-Path $plans "plan-like-5293.json") -Raw -Encoding UTF8 | ConvertFrom-Json).lines[0]
$byp = @($base.lines | Where-Object { [int]$_.typeId -eq 4 })[0]

# a Glissade style, frame and insert straight from Access's own lists
$cn = Open-Db $Target
try {
  $g = One $cn "select top 1 DoorStyleID, DoorStyleMktgName, DoorProductTypeID from def_DoorStyles where DoorProductTypeID in (2, 3) and DoorStyleMktgName is not null order by DoorStyleID"
  $gp = [int]$g["DoorProductTypeID"]
  $fr = One $cn "select top 1 DoorColourName from def_DoorColours where DoorProductTypeID = $gp and DoorFrameColour = true order by DoorColourID"
  $it = One $cn "select top 1 DoorColourName from def_DoorColours where DoorProductTypeID = $gp and DoorInsertType = true and DoorColourName = 'Lacobel'"
  if (-not $it) { $it = One $cn "select top 1 DoorColourName from def_DoorColours where DoorProductTypeID = $gp and DoorInsertType = true order by DoorColourID" }
  $ic = One $cn "select top 1 DoorColourName from def_DoorColours where DoorProductTypeID = $gp and DoorInsertColour = true and DoorColourName = 'White'"
  if (-not $ic) { $ic = One $cn "select top 1 DoorColourName from def_DoorColours where DoorProductTypeID = $gp and DoorInsertColour = true order by DoorColourID" }
} finally { $cn.Close() }
Write-Host ("Glissade for the test: style {0} '{1}' (product {2}), frame '{3}', insert '{4}' '{5}'" -f $g["DoorStyleID"], $g["DoorStyleMktgName"], $gp, $fr["DoorColourName"], $it["DoorColourName"], $ic["DoorColourName"]) -ForegroundColor Cyan

function Copy-Line($l) { return ($l | ConvertTo-Json -Depth 6 | ConvertFrom-Json) }
function Set-P($o, $k, $v) { if ($o.PSObject.Properties[$k]) { $o.$k = $v } else { $o | Add-Member -NotePropertyName $k -NotePropertyValue $v } }

$l1 = Copy-Line $swing
Set-P $l1 "opening" 1; Set-P $l1 "openingText" "1"
Set-P $l1 "handleType" "Passage"; Set-P $l1 "handleGroup" "Schlage Residential"; Set-P $l1 "handle" "Latitude"
Set-P $l1 "trim" "Camelot"; Set-P $l1 "handleFinish" "Matte Black"; Set-P $l1 "routerStop" $true

$l2 = Copy-Line $byp
Set-P $l2 "opening" 2; Set-P $l2 "openingText" "2"
$l2.panels[0].style = "Benton"
$l2.panels[1].style = "Rosario"; $l2.panels[1] | Add-Member -NotePropertyName styleIdHint -NotePropertyValue 47 -Force
$l2.panels[2].style = "Kingston"; $l2.panels[2] | Add-Member -NotePropertyName styleIdHint -NotePropertyValue 46 -Force
Set-P $l2 "note" "Door B: Rosario, Door C: Kingston"
Set-P $l2 "handleType" "Finger Pull Round"; Set-P $l2 "handleFinish" "Satin Nickel"

$l3 = Copy-Line $byp
Set-P $l3 "opening" 3; Set-P $l3 "openingText" "3"
Set-P $l3 "style" (Str $g["DoorStyleMktgName"]); Set-P $l3 "styleIdHint" ([int]$g["DoorStyleID"]); Set-P $l3 "productTypeId" $gp
Set-P $l3 "model" "9"; Set-P $l3 "core" "0"; Set-P $l3 "thickness" "0"; Set-P $l3 "paint" ""; Set-P $l3 "paintIdHint" 0
Set-P $l3 "frameColour" (Str $fr["DoorColourName"]); Set-P $l3 "insertType" (Str $it["DoorColourName"]); Set-P $l3 "insertColour" (Str $ic["DoorColourName"])
foreach ($pn in $l3.panels) { $pn.style = (Str $g["DoorStyleMktgName"]); $pn.model = "9" }

$plan = Copy-Line $base
Set-P $plan "kind" "new"; Set-P $plan "order" "00000000-0000-0000-0000-0000000e0001"; Set-P $plan "orderName" "Write TestExtras"
$plan.client.firstName = "1"; $plan.client.lastName = "TST Extras " + (Get-Date).ToString("HHmm")
$plan.client.clientName = "1 " + $plan.client.lastName
$plan.lines = @($l1, $l2, $l3); $plan.warnings = @(); $plan.problems = @()
# the jobs these plans name are TEST's own, so the writer must not look them up in live
Set-P $plan "testJobs" $true

Write-Host ""
Write-Host "== 1. New order with every extra" -ForegroundColor Cyan
$r = Write-Plan $plan 0 ""
Write-Host ("   writer: {0}  {1}" -f $r.status, $r.message) -ForegroundColor $(if ($r.status -eq "written") { "Green" } else { "Yellow" })
if ($r.status -ne "written") { exit 1 }
$first = $r.result
$ok = $true
function Check($what, $got, $want) {
  $g = "$got"; $w = "$want"
  if ($g -eq $w) { Write-Host "   ok   $what = $g" } else { Write-Host "   BAD  $what = $g (wanted $w)" -ForegroundColor Red; $script:ok = $false }
}
$cn = Open-Db $Target
try {
  $d1 = One $cn "select * from DoorOrders where OrderID = $($first.order_id) and DoorOpeningNumber = 1"
  # a dealer order: no hardware at all (Andrew 19 Dec)
  Check "dealer door 1 handle type" $d1["DoorHandleTypeID"] 0
  Check "dealer door 1 hinges" (Blank $d1["DoorHingeQuantity"]) $true
  Check "dealer door 1 Door Order Status (2 Ready to Order)" $d1["DoorOrderStatusID"] 2
  $d2 = One $cn "select * from DoorOrders where OrderID = $($first.order_id) and DoorOpeningNumber = 2"
  $ps = Rows $cn "select DoorPosition as P, DoorStyleID as S from DoorOrderPanels where DoorOrderID = $([int]$d2['DoorOrderID']) order by DoorOrderPanelID"
  Check "door 2 panel style ids (A Benton 57, B Rosario 47, C Kingston 46)" (($ps | ForEach-Object { "$($_['P']) $($_['S'])" }) -join ", ") "A 57, B 47, C 46"
  Check "dealer door 2 handle type" $d2["DoorHandleTypeID"] 0
  Check "dealer door 2 bump stops" $d2["DoorBumpStops"] $false
  Check "door 2 note" $d2["DoorNote"] "Door B: Rosario, Door C: Kingston"
  $d3 = One $cn "select * from DoorOrders where OrderID = $($first.order_id) and DoorOpeningNumber = 3"
  Check "door 3 style list" $d3["DoorStyleModelList"] ((Str $g["DoorStyleMktgName"]) + " 9")
  Check "door 3 frame set" ([int]$d3["DoorFrameColourID"] -gt 0) $true
  Check "door 3 insert type set" ([int]$d3["DoorInsertTypeID"] -gt 0) $true
  Check "door 3 insert colour set" ([int]$d3["DoorInsertColourID"] -gt 0) $true
  Check "door 3 core" $d3["DoorCore"] "0"
} finally { $cn.Close() }

Write-Host ""
Write-Host "== 2. Part 2 of a Grinyer split: door 1 moves to its own job, with its handle" -ForegroundColor Cyan
$sp = Copy-Line $plan
Set-P $sp "kind" "split"; Set-P $sp "order" "00000000-0000-0000-0000-0000000e0002"; Set-P $sp "orderName" "Write TestExtras - 2"
Set-P $sp "parentAccessOrderId" ([int]$first.order_id); Set-P $sp "moveOpenings" @(1); Set-P $sp "house" $true
$sp.lines = @($l1)
$s = Write-Plan $sp 0 ""
Write-Host ("   writer: {0}  {1}" -f $s.status, $s.message) -ForegroundColor $(if ($s.status -eq "written") { "Green" } else { "Yellow" })
$cn = Open-Db $Target
try { Check "first job door count after the split" ([int](One $cn "select count(*) as N from DoorOrders where OrderID = $($first.order_id)")["N"]) $(if ($s.status -eq "written") { 2 } else { 3 }) } finally { $cn.Close() }
if ($s.status -ne "written") { exit 1 }
$cn = Open-Db $Target
try {
  $pe = One $cn "select e.ClientID as C, e.LastName as L from Estimates as e inner join Orders as o on o.EstimateID = e.EstimateID where o.OrderID = $($first.order_id)"
  $ne = One $cn "select e.ClientID as C, e.LastName as L from Estimates as e inner join Orders as o on o.EstimateID = e.EstimateID where o.OrderID = $($s.result.order_id)"
  Check "Part 2 same customer" ($pe["C"] -eq $ne["C"] -and $pe["L"] -eq $ne["L"]) $true
  Check "first job doors now" (((Rows $cn "select DoorOpeningNumber as N from DoorOrders where OrderID = $($first.order_id) order by DoorOpeningNumber").ToArray() | ForEach-Object { $_["N"] }) -join ",") "2,3"
  Check "Part 2 doors (door number 1 kept, not renumbered)" (((Rows $cn "select DoorOpeningNumber as N from DoorOrders where OrderID = $($s.result.order_id)").ToArray() | ForEach-Object { $_["N"] }) -join ",") "1"
  $p1 = One $cn "select * from DoorOrders where OrderID = $($s.result.order_id)"
  $h = One $cn "select DoorHandleType as T from def_DoorHandleTypes where DoorHandleTypeID = $([int]$p1['DoorHandleTypeID'])"
  Check "Grinyer door 1 handle type" $(if ($h) { $h["T"] } else { "" }) "Passage"
  Check "Grinyer door 1 handle style id (Schlage Residential)" $p1["DoorHandleStyleID"] 1
  Check "Grinyer door 1 handle finish id (Matte Black)" $p1["DoorHandleFinishID"] 1
  Check "Grinyer door 1 handle and trim set" ([int]$p1["DoorHandleID"] -gt 0 -and [int]$p1["DoorTrimStyleID"] -gt 0) $true
  Check "Grinyer door 1 Router and Stop" $p1["DoorRouterStop"] $true
  Check "Grinyer door 1 hinges" $p1["DoorHingeQuantity"] $l1.hingeQty
  Check "deleted copy kept" (Test-Path -LiteralPath $s.result.deleted_copy) $true
  Check "Part 2 product rows" ([int]$s.result.product_details -gt 0) $true
} finally { $cn.Close() }

Write-Host ""
Write-Host "== 3. A Grinyer order into a job that already has doors (TEST copy beside it)" -ForegroundColor Cyan
$dp = Copy-Line $plan
Set-P $dp "kind" "doors"; Set-P $dp "order" "00000000-0000-0000-0000-0000000e0003"; Set-P $dp "accessOrderId" ([int]$first.order_id); Set-P $dp "house" $true
$dp.lines = @($l1)
$t = Write-Plan $dp 0 ""
Write-Host ("   writer: {0}  {1}" -f $t.status, $t.message) -ForegroundColor $(if ($t.status -eq "written") { "Green" } else { "Yellow" })
Check "written beside it" $t.status "written"
if ($t.status -eq "written") {
  $cn = Open-Db $Target
  try {
    Check "first job untouched (2 lines)" ([int](One $cn "select count(*) as N from DoorOrders where OrderID = $($first.order_id)")["N"]) 2
    $ce = One $cn "select e.LastName as L from Estimates as e inner join Orders as o on o.EstimateID = e.EstimateID where o.OrderID = $($t.result.order_id)"
    Check "copy's Last Name starts with TST TST" ((Str $ce["L"]).StartsWith("TST TST")) $true
    Check "copy job has 1 line" ([int](One $cn "select count(*) as N from DoorOrders where OrderID = $($t.result.order_id)")["N"]) 1
  } finally { $cn.Close() }
}

Write-Host ""
Write-Host "== 4. The same dealer order accepted again, twice (TST, then TST2)" -ForegroundColor Cyan
$a1 = Write-Plan $plan 0 ""
Write-Host ("   writer: {0}  {1}" -f $a1.status, $a1.message)
Check "second accept written" $a1.status "written"
Check "second accept named TST (or TST2 when a TST copy exists)" ($a1.message -match "beside it as TST") $true
$a2 = Write-Plan $plan 0 ""
Write-Host ("   writer: {0}  {1}" -f $a2.status, $a2.message)
Check "third accept written" $a2.status "written"
Check "third accept gets the next TST number" ($a2.message -match "beside it as TST\d+ ") $true

Write-Host ""
Write-Host "== 5. A dealer order already linked to Access (CIN Mayer): TEST copy gets TST" -ForegroundColor Cyan
$lp = Copy-Line $plan
Set-P $lp "order" "00000000-0000-0000-0000-0000000e0005"; Set-P $lp "testOnly" $true; Set-P $lp "linkedOrderNo" "9999"
$lp.client.lastName = "Linked " + (Get-Date).ToString("HHmmss"); $lp.client.clientName = "1 " + $lp.client.lastName
$lr = Write-Plan $lp 0 ""
Write-Host ("   writer: {0}  {1}" -f $lr.status, $lr.message)
Check "linked order written" $lr.status "written"
Check "linked order named TST" ($lr.message -match "already in Access as job 9999, so written beside it as TST Linked") $true

Write-Host ""
Write-Host "== 6. A Grinyer job made in live after the TEST copy (TST TEST5201): customer copied from live" -ForegroundColor Cyan
$lv = Open-Db $LiveRead
try {
  $lo = One $lv "select top 1 o.OrderID, o.OrderNo, e.FirstName, e.LastName from Orders as o inner join Estimates as e on e.EstimateID = o.EstimateID order by o.OrderID desc"
} finally { $lv.Close() }
$fp = Copy-Line $plan
Set-P $fp "kind" "doors"; Set-P $fp "order" "00000000-0000-0000-0000-0000000e0006"; Set-P $fp "accessOrderId" ([int]$lo["OrderID"]); Set-P $fp "house" $true
$fp.testJobs = $false
$fp.lines = @($l1)
$fr = Write-Plan $fp 0 ""
Write-Host ("   writer: {0}  {1}" -f $fr.status, ($fr.message -creplace "[a-z]", "x"))
Check "live job written into TEST" $fr.status "written"
if ($fr.status -eq "written") {
  Check "message says copied from live" ($fr.message -match "copied from live") $true
  $cn = Open-Db $Target
  try {
    $ce = One $cn "select e.FirstName as F, e.LastName as L from Estimates as e inner join Orders as o on o.EstimateID = e.EstimateID where o.OrderID = $($fr.result.order_id)"
    Check "TEST Last Name = TST + live Last Name" ((Str $ce["L"]) -eq ("TST " + (Str $lo["LastName"]))) $true
    Check "TEST First Name = live First Name" ((Str $ce["F"]) -eq (Str $lo["FirstName"])) $true
  } finally { $cn.Close() }
}

Write-Host ""
Write-Host "== 7. Accept the Changes (Andrew 20 Dec): preview, rewrite, refuse once a door is cut" -ForegroundColor Cyan
$job7 = [int]$a1.result.order_id
$cp = Copy-Line $plan
Set-P $cp "kind" "replace"; Set-P $cp "order" "00000000-0000-0000-0000-0000000e0007"; Set-P $cp "accessOrderId" $job7; Set-P $cp "house" $false
$c1 = Copy-Line $l1; $w1 = [double]$c1.orderW + 1; Set-P $c1 "orderW" $w1
$c4 = Copy-Line $l1; Set-P $c4 "opening" 4; Set-P $c4 "openingText" "4"; Set-P $c4 "location" "Added Door"
$cp.lines = @($c1, $l2, $c4)
$lineNos = { param($id) $c = Open-Db $Target; try { return (((Rows $c "select DoorOpeningNumber as N from DoorOrders where OrderID = $id order by DoorOpeningNumber").ToArray() | ForEach-Object { $_["N"] }) -join ",") } finally { $c.Close() } }
Set-P $cp "preview" $true
$pv = Write-Plan $cp 0 ""
Write-Host ("   preview: {0}  {1}" -f $pv.status, $pv.message)
Check "preview status" $pv.status "previewed"
Check "preview finds 3 doors changed" @($pv.result.diff).Count 3
Check "preview changes (door 1 changed, 3 removed, 4 added)" ((@($pv.result.diff) | ForEach-Object { "$($_.opening) $($_.change)" }) -join ", ") "1 changed, 3 removed, 4 added"
Check "preview names Order Slab Width on door 1" ((@(@($pv.result.diff)[0].fields) | ForEach-Object { $_.label }) -contains "Order Slab Width") $true
Check "preview wrote nothing (doors still 1,2,3)" (& $lineNos $job7) "1,2,3"
foreach ($d in @($pv.result.diff)) { Write-Host ("      " + $d.text) }
Set-P $cp "preview" $false
$wr = Write-Plan $cp 0 ""
Write-Host ("   write: {0}  {1}" -f $wr.status, $wr.message)
Check "rewrite status" $wr.status "written"
Check "doors now 1,2,4 (numbers kept)" (& $lineNos $job7) "1,2,4"
Check "old lines copy kept" (Test-Path -LiteralPath $wr.result.deleted_copy) $true
Check "backup taken" (Test-Path -LiteralPath $wr.result.backup) $true
$cn = Open-Db $Target
try { Check "door 1 width rewritten" ([double](One $cn "select DoorOrderWidth as W from DoorOrders where OrderID = $job7 and DoorOpeningNumber = 1")["W"]) $w1 } finally { $cn.Close() }
Set-P $cp "preview" $true
$same = Write-Plan $cp 0 ""
Check "nothing changed now" $same.message "Access already matches the order"
# door 2 cut (TEST copy only), then another change is refused and listed
$cn = Open-Db $Target -Write
try {
  $cutId = [int](One $cn "select DoorProductionStatusID as I from def_DoorProductionStatus where ProductTypeID = 1 and DoorProductionStatusName = 'Cut'")["I"]
  [void]$cn.Execute("update DoorOrders set DoorProductionStatusID = $cutId where OrderID = $job7 and DoorOpeningNumber = 2")
} finally { $cn.Close() }
$c1b = Copy-Line $c1; Set-P $c1b "orderW" ($w1 + 1)
$cp.lines = @($c1b, $l2, $c4)
Set-P $cp "preview" $false
$bz = Write-Plan $cp 0 ""
Write-Host ("   with door 2 cut: {0}  {1}" -f $bz.status, $bz.message)
Check "refused once a door is cut" $bz.status "refused"
Check "says door 2 is Cut" ($bz.message -match "Door 2 is already Cut") $true
Check "lists the change for the office" ($bz.message -match "Order Slab Width") $true
$cn = Open-Db $Target
try { Check "door 1 width unchanged" ([double](One $cn "select DoorOrderWidth as W from DoorOrders where OrderID = $job7 and DoorOpeningNumber = 1")["W"]) $w1 } finally { $cn.Close() }
Check "doors still 1,2,4" (& $lineNos $job7) "1,2,4"

Write-Host ""
if ($ok) { Write-Host "EXTRAS TEST PASSED (TEST back end only)" -ForegroundColor Green } else { Write-Host "EXTRAS TEST HAD PROBLEMS" -ForegroundColor Red; exit 1 }
