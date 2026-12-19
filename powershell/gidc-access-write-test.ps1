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
#   2. writes each test plan in tests\fixtures\access-write\ into the COPY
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
  [switch] $Keep
)
$ErrorActionPreference = "Stop"
if (-not $Plans) { $Plans = Join-Path (Split-Path $PSScriptRoot -Parent) "tests\fixtures\access-write" }
$dir = "C:\GIDC\access-write\test"
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$copy = Join-Path $dir ("Grinyer_be-test-" + (Get-Date).ToString("yyyyMMdd-HHmmss") + ".accdb")
Copy-Item -LiteralPath $Source -Destination $copy
Write-Host "Test copy: $copy" -ForegroundColor Cyan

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
if (-not $Keep) { Remove-Item -LiteralPath $copy -Force; Get-ChildItem -LiteralPath $dir -Filter "*.accdb" -Recurse | Remove-Item -Force; Write-Host "Test copies deleted." }
Write-Host "The real Grinyer_be.accdb was only read (copied)." -ForegroundColor Green
