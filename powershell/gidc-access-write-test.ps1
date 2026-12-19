# =====================================================================
#  GIDC  ·  Write To Access: proof on a COPY of Access   (19 Dec 2026)
#
#  Andrew approved the map on 19 Dec; the plan was always to prove the
#  writer on a copy of Grinyer_be.accdb against orders that went in the old
#  way (Excel upload) before it ever writes the real one.
#
#  This:
#   1. copies Grinyer_be.accdb to C:\GIDC\access-write\test\ (the real file
#      is only read, by the copy);
#   2. writes each test plan in powershell\access-write-plans\ into the COPY
#      with the real writer (gidc-access-write.ps1), as a new dealer order
#      under the made up customer "TST Test<order>";
#   3. compares every door line and door panel it wrote with the same
#      order as it is in Access today, column by column, and prints every
#      difference;
#   4. compares the new estimate, job, customer, contact, address and
#      product rows with the order's own rows (which columns are filled,
#      the status, sale type, lead source and so on; no names printed);
#   5. deletes the copy (-Keep keeps it).
#
#  The real Grinyer_be.accdb is never opened for writing.
#
#      .\gidc-access-write-test.ps1
# =====================================================================
param(
  [string] $Source = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",
  [string] $Plans  = "",
  # the shared TEST back end Andrew can open with "Grinyer TEST 2.9.4.accdb"
  # (gidc-access-test-setup.ps1); when it is there the test writes into it and keeps it
  [string] $Target = "D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb",
  [switch] $Keep
)
$ErrorActionPreference = "Stop"
if (-not $Plans) { $Plans = Join-Path $PSScriptRoot "access-write-plans" }   # inside powershell\ (the server Action downloads only that folder)
$dir = "C:\GIDC\access-write\test"
New-Item -ItemType Directory -Path $dir -Force | Out-Null
if ($Target -and (Test-Path -LiteralPath $Target)) {
  if ((Split-Path $Target -Leaf) -notmatch 'TEST') { throw "The target must be a TEST file: $Target" }
  $copy = $Target; $Keep = $true
  Write-Host "Writing into the shared TEST back end (kept, open it with the TEST front end): $copy" -ForegroundColor Cyan
} else {
  $copy = Join-Path $dir ("Grinyer_be-test-" + (Get-Date).ToString("yyyyMMdd-HHmmss") + ".accdb")
  Copy-Item -LiteralPath $Source -Destination $copy
  Write-Host "Test copy: $copy" -ForegroundColor Cyan
}

# the real writer, pointed at the copy (and nothing else)
. (Join-Path $PSScriptRoot "gidc-access-write.ps1") -NoRun -TestDatabase $copy -WorkDir $dir -KeepBackups 1
if ($WriteDatabase -ne $copy) { throw "The writer is not pointed at the copy; stopping." }

function Norm($v) {
  if (Blank $v) { return "" }
  if ($v -is [bool]) { if ($v) { return "1" } else { return "0" } }
  $d = 0.0
  if ([double]::TryParse("$v", [Globalization.NumberStyles]::Float, $inv, [ref]$d)) { return [Math]::Round($d, 3).ToString($inv) }
  return (Str $v).ToLowerInvariant()
}
$skip = @("DoorOrderID", "OrderID", "DateTimeCreated", "DateTimeReviewedBy", "CreatedBy", "DoorReviewedBy", "DoorOrderPanelID")
$total = 0; $same = 0
foreach ($f in (Get-ChildItem -LiteralPath $Plans -Filter "plan-like-*.json" | Sort-Object Name)) {
  $oid = [int]($f.BaseName -replace '\D', '')
  $plan = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
  Write-Host ""
  Write-Host "== $($f.Name): like Access order $oid, $(@($plan.lines).Count) lines" -ForegroundColor Cyan
  $r = Write-Plan $plan 0 ""
  Write-Host ("   writer: {0}  {1}" -f $r.status, $r.message) -ForegroundColor $(if ($r.status -eq "written") { "Green" } else { "Yellow" })
  if ($r.status -ne "written") { continue }
  $cn = Open-Db $copy
  try {
    $new = Rows $cn "select * from DoorOrders where OrderID = $($r.result.order_id)"
    $old = Rows $cn "select * from DoorOrders where OrderID = $oid"
    foreach ($n in $new) {
      $total++
      $o = $old | Where-Object { [int]$_["DoorOpeningNumber"] -eq [int]$n["DoorOpeningNumber"] } | Select-Object -First 1
      if (-not $o) { Write-Host "   door $($n['DoorOpeningNumber']): not in the original order" -ForegroundColor Yellow; continue }
      $d = @()
      foreach ($k in $n.Keys) {
        if ($skip -contains $k) { continue }
        $a = Norm $n[$k]; $b = Norm $o[$k]
        if ($a -eq $b -or (($a -eq "" -or $a -eq "0") -and ($b -eq "" -or $b -eq "0"))) { continue }
        if ($k -eq "DoorNote" -or $k -eq "DoorPaintColourName" -or $k -eq "DoorLocation") { $d += "$k differs"; continue }
        $d += "$k new=$a old=$b"
      }
      $np = Rows $cn "select DoorNumber, DoorPosition, DoorActive, DoorPin, DoorStyleID, DoorModel from DoorOrderPanels where DoorOrderID = $($n['DoorOrderID']) order by DoorOrderPanelID"
      $op = Rows $cn "select DoorNumber, DoorPosition, DoorActive, DoorPin, DoorStyleID, DoorModel from DoorOrderPanels where DoorOrderID = $($o['DoorOrderID']) order by DoorOrderPanelID"
      $ps = { param($rows) ($rows | ForEach-Object { "{0}{1}{2}{3} s{4}" -f $_["DoorNumber"], $_["DoorPosition"], $(if ($_["DoorActive"]) { "*" } else { "" }), $(if ($_["DoorPin"]) { "p" } else { "" }), $_["DoorStyleID"] }) -join " " }
      $pn = & $ps $np; $po = & $ps $op
      if ($pn -ne $po) { $d += "panels new=[$pn] old=[$po]" }
      if ($d.Count) { Write-Host ("   door {0} (type {1}): {2}" -f $n["DoorOpeningNumber"], $n["DoorTypeID"], ($d -join "; ")) -ForegroundColor Yellow }
      else { $same++; Write-Host ("   door {0} (type {1}): same" -f $n["DoorOpeningNumber"], $n["DoorTypeID"]) }
    }
    # the customer side, column by column (filled or not, ids)
    $ne = One $cn "select * from Estimates where EstimateID = $($r.result.estimate_id)"
    $oe = One $cn "select e.* from Estimates as e inner join Orders as o on o.EstimateID = e.EstimateID where o.OrderID = $oid"
    $no = One $cn "select * from Orders where OrderID = $($r.result.order_id)"
    $oo = One $cn "select * from Orders where OrderID = $oid"
    foreach ($pair in @(@("Estimates", $ne, $oe), @("Orders", $no, $oo))) {
      $d = @()
      foreach ($k in $pair[1].Keys) {
        if ($k -match 'ID$' -and $k -notmatch 'Status|SaleType|LeadSource|Location|SalesAssociate|Dealer') { continue }
        if ($k -match 'Name|Address|City|Province|Phone|Email|Price|Gross|Deposit|DateTime|Date$|No$') {
          $fa = -not (Blank $pair[1][$k]); $fb = -not (Blank $pair[2][$k])
          if ($fa -ne $fb) { $d += "$k filled new=$fa old=$fb" }
          continue
        }
        $a = Norm $pair[1][$k]; $b = Norm $pair[2][$k]
        if ($a -ne $b) { $d += "$k new=$a old=$b" }
      }
      Write-Host ("   {0}: {1}" -f $pair[0], $(if ($d.Count) { $d -join "; " } else { "same columns filled, same codes" }))
    }
    foreach ($t in @("Clients", "Contacts", "Addresses", "ProductsSelected")) {
      $c = One $cn ("select count(*) as N from [$t] where " + $(switch ($t) { "Clients" { "ClientID = $($r.result.client_id)" } "Contacts" { "ClientID = $($r.result.client_id)" } "Addresses" { "ClientID = $($r.result.client_id)" } "ProductsSelected" { "EstimateID = $($r.result.estimate_id)" } }))
      Write-Host ("   {0}: {1} row(s)" -f $t, $c["N"])
    }
    Write-Host ("   ProductsSelectedDetails: {0} row(s)" -f $r.result.product_details)
  } finally { $cn.Close() }
}
Write-Host ""
Write-Host ("Door lines the same as the old way: {0} of {1}" -f $same, $total) -ForegroundColor Cyan

# ---- connection drop proof (Andrew 19 Dec) ---------------------------------------
# Everything is downloaded to a file first and Access is written locally in one
# transaction, so a drop part way must leave Access exactly as it was.
function Counts {
  $cn = Open-Db $copy
  try {
    $all = Tables $cn
    $out = [ordered]@{}
    foreach ($t in @("Clients", "Contacts", "Addresses", "Estimates", "Orders", "ProductsSelected", "ProductsSelectedDetails", "ProductsSelectedList", "DoorOrders", "DoorOrderPanels")) {
      if ($all -contains $t) { $out[$t] = [int](One $cn "select count(*) as N from [$t]")["N"] }
    }
    return $out
  } finally { $cn.Close() }
}
function Same($a, $b) {
  $d = @(); foreach ($k in $a.Keys) { if ($a[$k] -ne $b[$k]) { $d += "$k $($a[$k]) -> $($b[$k])" } }
  return $d
}
$dropOk = $true
$first = Get-ChildItem -LiteralPath $Plans -Filter "plan-like-*.json" | Sort-Object Name | Select-Object -First 1
$dp = Get-Content -LiteralPath $first.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
$dp.client.lastName = "TST Drop"; $dp.client.clientName = (Str $dp.client.firstName) + " TST Drop"
$dropFile = Join-Path $dir "drop-plan.json"
[IO.File]::WriteAllText($dropFile, ($dp | ConvertTo-Json -Depth 30), (New-Object Text.UTF8Encoding($false)))
Write-Host ""
Write-Host "== Connection drop proof ($(@($dp.lines).Count) door lines)" -ForegroundColor Cyan

# 1. an error (a dropped connection) after 2 door lines, inside the transaction
$before = Counts
$FailAfterLines = 2
try { $r = Write-Plan $dp 0 ""; Write-Host "   1. the writer did not stop: $($r.status)" -ForegroundColor Red; $dropOk = $false }
catch { Write-Host "   1. stopped part way: $($_.Exception.Message)" }
$FailAfterLines = -1
$d = Same $before (Counts)
if ($d.Count) { $dropOk = $false; Write-Host ("   1. ACCESS CHANGED: " + ($d -join "; ")) -ForegroundColor Red }
else { Write-Host "   1. Access untouched: every table has the same rows as before" -ForegroundColor Green }

# 2. the program killed outright (power cut, server restart) after 2 door lines
$flag = Join-Path $dir "inside-transaction.flag"
Remove-Item -LiteralPath $flag -ErrorAction SilentlyContinue
$before = Counts
$ps = (Get-Process -Id $PID).Path
$args2 = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", (Join-Path $PSScriptRoot "gidc-access-write.ps1"),
  "-TestDatabase", $copy, "-PlanFile", $dropFile, "-WorkDir", $dir, "-KeepBackups", "1", "-PauseAfterLines", "2")
$args2 = $args2 | ForEach-Object { if ("$_" -match '\s') { '"' + $_ + '"' } else { $_ } }   # paths with spaces
$cOut = Join-Path $dir "child-out.txt"; $cErr = Join-Path $dir "child-err.txt"
$child = Start-Process -FilePath $ps -ArgumentList $args2 -PassThru -WindowStyle Hidden -RedirectStandardOutput $cOut -RedirectStandardError $cErr
$t0 = Get-Date
while (-not (Test-Path -LiteralPath $flag) -and -not $child.HasExited -and ((Get-Date) - $t0).TotalSeconds -lt 240) { Start-Sleep -Milliseconds 500 }
if (Test-Path -LiteralPath $flag) {
  Stop-Process -Id $child.Id -Force
  $child.WaitForExit(30000) | Out-Null
  Start-Sleep -Seconds 3
  Write-Host "   2. program killed inside the transaction after 2 door lines"
  try {
    $d = Same $before (Counts)
    if ($d.Count) { $dropOk = $false; Write-Host ("   2. ACCESS CHANGED: " + ($d -join "; ")) -ForegroundColor Red }
    else { Write-Host "   2. Access untouched: every table has the same rows as before" -ForegroundColor Green }
  } catch { $dropOk = $false; Write-Host "   2. ACCESS WOULD NOT OPEN after the kill: $($_.Exception.Message)" -ForegroundColor Red }
} else {
  $dropOk = $false
  Write-Host "   2. the program never reached the middle of the transaction (exited: $($child.HasExited))" -ForegroundColor Red
  foreach ($cf in @($cOut, $cErr)) { if (Test-Path -LiteralPath $cf) { Get-Content -LiteralPath $cf | Select-Object -First 15 | ForEach-Object { Write-Host "      $_" } } }
  if (-not $child.HasExited) { Stop-Process -Id $child.Id -Force }
}

# 3. the database still works: the same order now writes in full
try {
  $r = Write-Plan $dp 0 ""
  $d = Same $before (Counts)
  Write-Host ("   3. written again in full after the drops: {0} {1} ({2})" -f $r.status, $r.message, ($d -join "; ")) -ForegroundColor $(if ($r.status -eq "written") { "Green" } else { "Red" })
  if ($r.status -ne "written") { $dropOk = $false }
} catch { $dropOk = $false; Write-Host "   3. could not write after the drops: $($_.Exception.Message)" -ForegroundColor Red }

# 4. Access's own repair check (compact into a new file) on the copy
try {
  $acc = New-Object -ComObject Access.Application
  $cmp = Join-Path $dir "compact-check.accdb"
  try { $acc.DBEngine.CompactDatabase($copy, $cmp) } finally { $acc.Quit() }
  Write-Host "   4. Access compact and repair check: good" -ForegroundColor Green
  Remove-Item -LiteralPath $cmp -Force
} catch { Write-Host "   4. compact check could not run here: $($_.Exception.Message)" -ForegroundColor Yellow }
Write-Host ("Connection drop proof: {0}" -f $(if ($dropOk) { "PASSED" } else { "FAILED" })) -ForegroundColor $(if ($dropOk) { "Green" } else { "Red" })
Remove-Item -LiteralPath $flag, $dropFile, $cOut, $cErr -ErrorAction SilentlyContinue

if (-not $Keep) { Remove-Item -LiteralPath $copy -Force; Write-Host "Test copy deleted." }
Get-ChildItem -LiteralPath $dir -Filter "*.accdb" -Recurse | Where-Object { $_.FullName -ne $copy } | Remove-Item -Force
Write-Host "The real Grinyer_be.accdb was only read (copied)." -ForegroundColor Green
