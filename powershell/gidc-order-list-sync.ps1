# =====================================================================
#  GIDC  ·  Order Details list server program   (Tools 3.131, 23 Dec 2026)
#
#  Andrew, 23 Dec 2026: "the order board needs to have all orders, doors,
#  gdl's and closets...just not show the dealer orders". The Order Details
#  list used to read only the Cutting schedule (orders with a Schedule Cut
#  Date), so GDL only and closet only orders never showed. This sends every
#  RETAIL order sold in the last $MonthsBack months, open or finished, with
#  what it holds (Doors, GDL, Closets, Garage), to the order-list-sync edge
#  function (sql/order-page.sql (6b)).
#
#  DEALER ORDERS (probe 23 Dec, powershell/gidc-order-board-probe.ps1):
#  Estimates.SaleTypeID 4 "Deal Doors" is the dealer sale type (Andrew
#  confirmed it on 14 Oct for the KPI figures). Every order whose last name
#  starts with a dealer tag (CDC, CIN, CLE, IDC, PIT, SFD, JRD) is type 4,
#  and Orders.DealerID is set on most retail orders too, so it is NOT used.
#  An order is a dealer order when it is sale type 4, or its last name
#  starts with one of the tags and its first name is a house number. Only
#  the ORDER ID of a dealer order is sent (no name), so the list can also
#  keep it out of the Cutting rows it already has.
#
#  Andrew, 24 Dec 2026: "Orders screen needs to show all the doors and
#  closets if the order has them." Each OPEN retail order also carries its
#  door lines (every product type, GDL included), in the shape the Cutting
#  sync sends, without the cutting detail, so Order Details lists every
#  door before an order has a cut date.
#
#  READ ONLY. Opens Access with Mode=Read every $ReadSeconds and NEVER
#  writes it. Sends only when something changed, a heartbeat otherwise.
#
#  See what it would send without sending:  .\gidc-order-list-sync.ps1 -WhatIf -Once
#  (the dry run prints counts only, never a name).
#  Needs GIDC_KPI_KEY like the other syncs.
# =====================================================================
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $LogDir = "C:\GIDC\logs",
  [int] $MonthsBack = 24,
  [int] $ReadSeconds = 300,
  [int[]] $DealerSaleTypes = @(4),
  [string[]] $DealerTags = @("CDC", "CIN", "CLE", "IDC", "PIT", "SFD", "JRD"),
  [switch] $Once
)
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$dry = -not $PSCmdlet.ShouldProcess("Supabase", "send")
if (-not $Key) { $Key = [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "Machine") }
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Log($m) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "order-list-sync.log"
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Int0($v) { if (Blank $v) { return 0 }; try { return [int]$v } catch { return 0 } }
function Num0($v) { if (Blank $v) { return 0 }; try { return [double]$v } catch { return 0 } }
function Yes($v) { if (Blank $v) { return $false }; try { return [bool]$v } catch { return $false } }
function Day($v) { if (Blank $v) { return $null }; try { return ([datetime]$v).ToString("yyyy-MM-dd") } catch { return $null } }
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }
function Open-Db([string] $path) {
  if (-not (Test-Path -LiteralPath $path)) { throw "Cannot see the database at $path" }
  $c = New-Object -ComObject ADODB.Connection
  foreach ($ver in @("16.0", "12.0")) {
    try { $c.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$path;Mode=Read"); return $c } catch { $last = $_ }
  }
  throw "Could not open $path ($($last.Exception.Message))"
}
function Rows($cn, $sql) {
  $out = New-Object System.Collections.Generic.List[object]
  $rs = $cn.Execute($sql)
  while (-not $rs.EOF) {
    $h = @{}
    for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }
    $out.Add($h); $rs.MoveNext()
  }
  $rs.Close()
  return , $out
}
function Api([hashtable] $body, [int] $timeout = 90) {
  $json = $body | ConvertTo-Json -Depth 6 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $h = @{ apikey = $Anon; Authorization = "Bearer $Anon"; "x-gidc-key" = $Key }
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/order-list-sync" -Headers $h -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec $timeout
}
$tagRe = '^(' + (($DealerTags | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')\s'

function Read-Orders {
  $cn = Open-Db $Database
  try {
    $os = @{}; foreach ($r in (Rows $cn "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $os[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"] }
    $since = Lit ((Get-Date).Date.AddMonths(-$MonthsBack))
    $orders = Rows $cn "select o.OrderID, o.OrderNo, o.EstimateID, o.SalesDate, o.InstallBookedDate, o.OrderStatusID, o.CompletedDate,
                               e.LastName, e.FirstName, e.Address1, e.City, e.SaleTypeID
                          from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID
                         where o.SalesDate >= $since"
    # what was sold: the products ticked on the estimate (1 Doors, 2 Closets, 3 Grinyer Door Line, 4 Garage, 5 Grinyer Made Doors)
    $prod = @{}
    foreach ($r in (Rows $cn "select p.EstimateID, p.ProductTypeID from ProductsSelected as p inner join Orders as o on o.EstimateID = p.EstimateID
                               where o.SalesDate >= $since and p.Selected = True")) {
      $e = Int0 $r["EstimateID"]; if (-not $prod[$e]) { $prod[$e] = @{} }; $prod[$e][(Int0 $r["ProductTypeID"])] = $true }
    # and the door lines on the order (DoorProductTypeID 1 Interior Doors, 2 GDL Wood, 3 GDL Aluminum)
    $lines = @{}
    foreach ($r in (Rows $cn "select d.OrderID, d.DoorProductTypeID as PT, count(*) as N, sum(d.DoorQuantity) as Q from DoorOrders as d inner join Orders as o on o.OrderID = d.OrderID
                               where o.SalesDate >= $since group by d.OrderID, d.DoorProductTypeID")) {
      $o = Int0 $r["OrderID"]; if (-not $lines[$o]) { $lines[$o] = @{ door = 0; gdl = 0 } }
      $pt = Int0 $r["PT"]; $q = [int](Num0 $r["Q"])
      if ($pt -eq 1) { $lines[$o].door += $q } elseif ($pt -eq 2 -or $pt -eq 3) { $lines[$o].gdl += $q } }

    # every door line of the open orders (Andrew 24 Dec); a list that will not read is left out, never stops the read
    $doorLines = @{}
    try {
      $open = @{}; foreach ($o in $orders) { $sid = Int0 $o["OrderStatusID"]; if ((Blank $o["CompletedDate"]) -and ($os[$sid] -notmatch '(?i)complet|cancel|invoic')) { $open[(Int0 $o["OrderID"])] = $true } }
      $nm = @{}
      foreach ($q in @(@("type", "select DoorTypeID as I, DoorType as N from def_DoorTypes"),
                       @("htype", "select DoorHandleTypeID as I, DoorHandleType as N from def_DoorHandleTypes"),
                       @("hfin", "select DoorHandleFinishID as I, DoorHandleFinish as N from def_DoorHandleFinishes"),
                       @("hdl", "select DoorHandleID as I, DoorHandle as N from def_DoorHandles"),
                       @("prod", "select DoorProductTypeID as I, DoorProductType as N from def_DoorProductTypes"),
                       @("stat", "select DoorProductionStatusID as I, DoorProductionStatusName as N from def_DoorProductionStatus"))) {
        $m = @{}; try { foreach ($r in (Rows $cn $q[1])) { if (-not (Blank $r["I"])) { $m[[int]$r["I"]] = Str $r["N"] } } } catch { Log "door line list $($q[0]) did not read: $($_.Exception.Message)" }
        $nm[$q[0]] = $m
      }
      function Nm($l, $k, $list) { if (Blank $l[$k]) { return "" }; try { return $nm[$list][[int]$l[$k]] } catch { return "" } }
      $ids = @($open.Keys | Sort-Object)
      for ($i = 0; $i -lt $ids.Count; $i += 200) {
        $chunk = ($ids[$i..([Math]::Min($i + 199, $ids.Count - 1))]) -join ","
        foreach ($l in (Rows $cn "select * from DoorOrders where OrderID in ($chunk)")) {
          $oid = Int0 $l["OrderID"]; if (-not $doorLines[$oid]) { $doorLines[$oid] = New-Object System.Collections.ArrayList }
          $pt = Int0 $l["DoorProductTypeID"]
          [void]$doorLines[$oid].Add([ordered]@{
            id = Int0 $l["DoorOrderID"]; opening = Str $l["DoorOpeningNumber"]; location = Str $l["DoorLocation"]
            type_id = Int0 $l["DoorTypeID"]; type = (Nm $l "DoorTypeID" "type"); qty = Num0 $l["DoorQuantity"]
            product_id = $pt; product = (Nm $l "DoorProductTypeID" "prod"); gdl = ($pt -eq 2 -or $pt -eq 3)
            core = Str $l["DoorCore"]; thick = Str $l["DoorOrderThickness"]; style_list = Str $l["DoorStyleModelList"]
            colour = Str $l["DoorPaintColourName"]
            open_w = Num0 $l["DoorOpeningWidth"]; open_h = Num0 $l["DoorOpeningHeight"]
            order_w = Num0 $l["DoorOrderWidth"]; order_h = Num0 $l["DoorOrderHeight"]
            handle_type_id = Int0 $l["DoorHandleTypeID"]; handle_type = (Nm $l "DoorHandleTypeID" "htype")
            jamb = (Yes $l["DoorJamb"]); note = Str $l["DoorNote"]
            status_id = Int0 $l["DoorProductionStatusID"]; status = (Nm $l "DoorProductionStatusID" "stat")
            sheet = [ordered]@{ handle = (Nm $l "DoorHandleID" "hdl"); handle_finish = (Nm $l "DoorHandleFinishID" "hfin") }
          })
        }
      }
    } catch { Log ("door lines did not read: " + $_.Exception.Message); $doorLines = @{} }
  } finally { $cn.Close() }

  $out = New-Object System.Collections.ArrayList
  foreach ($o in $orders) {
    $oid = Int0 $o["OrderID"]; if (-not $oid) { continue }
    $last = Str $o["LastName"]; $first = Str $o["FirstName"]; $st = Int0 $o["SaleTypeID"]
    $dealer = ($DealerSaleTypes -contains $st) -or ($last -cmatch $tagRe -and $first -match '^\d+[A-Za-z]?$')
    if ($dealer) { [void]$out.Add([ordered]@{ order_id = $oid; dealer = $true }); continue }
    $p = $prod[(Int0 $o["EstimateID"])]; if (-not $p) { $p = @{} }
    $l = $lines[$oid]; if (-not $l) { $l = @{ door = 0; gdl = 0 } }
    $kinds = @()
    if ($p[1] -or $p[5] -or $l.door -gt 0) { $kinds += "doors" }
    if ($p[3] -or $l.gdl -gt 0) { $kinds += "gdl" }
    if ($p[2]) { $kinds += "closets" }
    if ($p[4]) { $kinds += "garage" }
    $sid = Int0 $o["OrderStatusID"]
    [void]$out.Add([ordered]@{
      order_id = $oid; dealer = $false; order_no = Str $o["OrderNo"]
      client = $(if ($last -and $first) { "$last, $first" } elseif ($last) { $last } else { $first })
      address = ((@((Str $o["Address1"]), (Str $o["City"])) | Where-Object { $_ }) -join ", ")
      status = $(if ($sid) { $os[$sid] } else { "" }); status_id = $sid
      sold = Day $o["SalesDate"]; install = Day $o["InstallBookedDate"]; completed = Day $o["CompletedDate"]
      sale_type = $st; kinds = @($kinds); doors = $l.door; gdl_doors = $l.gdl
      lines = @($(if ($doorLines[$oid]) { $doorLines[$oid] | Sort-Object { if ("$($_.opening)" -match '^\d+') { [int]$matches[0] } else { 0 } }, { $_.opening } } else { @() }))
    })
  }
  return , $out
}

$lastHash = ""; $lastBeat = [datetime]::MinValue
while ($true) {
  try {
    $t0 = Get-Date
    $rows = Read-Orders
    $json = $rows | ConvertTo-Json -Depth 6 -Compress
    $hash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$json))).Replace("-", "")
    $retail = @($rows | Where-Object { -not $_.dealer })
    $openR = @($retail | Where-Object { $_.status -notmatch '(?i)complet|cancel|invoic' })
    $nl = 0; foreach ($x in $retail) { if ($x.lines) { $nl += @($x.lines).Count } }
    $sum = "door lines $nl, retail $($retail.Count) (open $($openR.Count)), dealer $(@($rows | Where-Object { $_.dealer }).Count); open: " +
           ((@("doors", "gdl", "closets", "garage") | ForEach-Object { $k = $_; "$k " + @($openR | Where-Object { $_.kinds -contains $k }).Count }) -join ", ") +
           ", nothing ticked " + @($openR | Where-Object { $_.kinds.Count -eq 0 }).Count
    $read = [int]((Get-Date) - $t0).TotalSeconds
    if ($dry) { Say "Would send $($rows.Count) orders (read $read s): $sum" "Cyan" }
    elseif ($hash -ne $lastHash) {
      $r = Api @{ action = "load"; orders = @($rows) }
      $lastHash = $hash; $lastBeat = Get-Date
      Log "sent $($rows.Count) orders (read $read s, loaded $($r.loaded)): $sum"; Say "Sent: $sum" "Green"
    } elseif (((Get-Date) - $lastBeat).TotalMinutes -ge 15) {
      [void](Api @{ action = "heartbeat" }); $lastBeat = Get-Date
    }
  } catch {
    Log ("ERROR " + $_.Exception.Message); Say ("ERROR " + $_.Exception.Message) "Red"
    if ($Once) { exit 1 }
  }
  if ($Once) { break }
  Start-Sleep -Seconds $ReadSeconds
}
