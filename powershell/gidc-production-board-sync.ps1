# =====================================================================
#  GIDC  ·  live production board sync   (Tools 3.18, 14 Dec 2026; wider window Tools 3.19)
#
#  Andrew, 14 Dec 2026: the paper Cut, Prime, Paint and Packaging
#  schedules on the shop board become a TV page on the tools site that
#  changes as soon as a date or a status is changed in Access, with the
#  installation schedule by truck beside them.
#
#  Access cannot tell anybody it changed, so this runs all the time and
#  reads Access every 20 seconds. When anything is different from the
#  last look it sends the whole window (4 weeks back to 8 weeks ahead
#  since Tools 3.19) to Supabase in one go, and the
#  TV redraws within a few seconds of that. When nothing changed it only
#  says "still here" every few minutes, so the TV can warn if this stops.
#
#  START HERE. See what it would send, without sending anything:
#
#      .\gidc-production-board-sync.ps1 -WhatIf
#
#  Send once and stop:
#
#      .\gidc-production-board-sync.ps1 -Once
#
#  Run for ever (what the server task does, set up by
#  gidc-schedule-production-board-sync.ps1):
#
#      .\gidc-production-board-sync.ps1
#
#  WHAT IT NEEDS
#    The same GIDC_KPI_KEY the KPI import, dealer sync and paint sync use.
#
#  WHERE THINGS LIVE IN ACCESS (found by gidc-production-schedule-probe.ps1
#  on 14 Dec 2026, and read off the front end's own report queries
#  q_DoorCutScheduleReport, q_DoorPrdnScheduleReport and
#  q_DoorPackagingScheduleReport, so the board counts what the paper did)
#    Dates      def_ProductTypeDetails names them (Schedule Cut Date 30,
#               Scheduled Prime Date 31, Scheduled Paint Date 32,
#               Packaging Date 33); ProductsSelectedDetails holds the value
#               per order in ProductTypeDetailValue_DateTime, on a
#               ProductsSelected row of product type 1 (doors).
#    Panels     one DoorOrderPanels row is one panel. Only door lines whose
#               door product type belongs to product type 1 count.
#    Doors      DoorOrders.DoorQuantity.
#    Colour     DoorOrders.DoorPaintColourName and DoorPaintColourCode,
#               as typed; the paper groups each day by these.
#    Client     Estimates LastName, FirstName, joined on Orders.EstimateID.
#    Status     DoorOrders.DoorProductionStatusID, per door LINE, names in
#               def_DoorProductionStatus. A door counts as done for a step
#               once its line is at that status or later (see $Done).
#    Trucks     Appointments rows whose ApptCalendarTableName is def_Trucks.
#               AutoApptID 4 is the install, 5 the revisit. The calendar
#               name is the truck (GMC Cube Van and so on, see $Trucks).
#
#  WHAT IT WILL NOT DO
#    It only ever reads Access, with Mode=Read, and opens and closes the
#    database on every look so it never holds it open. It sends no phone
#    numbers, emails, addresses or prices: client name, town and counts.
# =====================================================================

[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $LogDir = "C:\GIDC\logs",
  [int]    $Seconds = 20,
  [int]    $HeartbeatMinutes = 3,
  # Tools 3.19 (Andrew 15 Dec): the Schedule Viewer pages back and forward a
  # week at a time, so more than the board's two weeks is sent. The board
  # itself still shows only this week and next.
  [int]    $WeeksBack = 4,
  [int]    $WeeksAhead = 8,
  [switch] $Once,
  [switch] $NoRun      # load the functions only (used by the tests)
)

$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

# The four steps, the date that schedules each, and the door statuses that
# mean a door has got that far. Names, not numbers, because the same name
# exists under two product types (1 and 3) with different numbers.
$Steps = [ordered]@{
  cut     = "Schedule Cut Date"
  prime   = "Scheduled Prime Date"
  paint   = "Scheduled Paint Date"
  package = "Packaging Date"
}
$Done = @{
  cut     = @("Cut", "Initial Sanded", "Primed", "Final Sanded", "Painted", "Repaint (Doors Rejected)",
              "Final QC Completed", "Quality Hold", "Hardware Installed", "Ready for Install")
  prime   = @("Primed", "Final Sanded", "Painted", "Repaint (Doors Rejected)",
              "Final QC Completed", "Quality Hold", "Hardware Installed", "Ready for Install")
  # Repaint means the paint was rejected, so it is not painted.
  paint   = @("Painted", "Final QC Completed", "Quality Hold", "Hardware Installed", "Ready for Install")
  # There is no Packed status. Ready for Install is the nearest: a guess,
  # told to Andrew on 14 Dec 2026.
  package = @("Ready for Install")
}
# Access calendar name -> what the shop calls the truck, in board order.
$Trucks = [ordered]@{
  "GMC Cube Van"   = "GMC 1"
  "GMC 2 Cube Van" = "GMC 2"
  "Ford Cube Van"  = "Ford"
  "Muffin Van"     = "Muffin"
}

function Say($msg, $colour = "Gray") { Write-Host $msg -ForegroundColor $colour }
function Log($msg) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "production-board-sync.log"
    # keep the log small: start again past 2 MB
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $msg)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Day($v) { if (Blank $v) { return $null }; try { return ([datetime]$v).ToString("yyyy-MM-dd") } catch { return $null } }
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }

# ---- Access --------------------------------------------------------------------
$script:cn = $null
function Open-Access {
  if (-not (Test-Path -LiteralPath $Database)) { throw "Cannot see the database at $Database" }
  $c = New-Object -ComObject ADODB.Connection
  foreach ($ver in @("16.0", "12.0")) {
    try { $c.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $script:cn = $c; return } catch { }
  }
  $bits = if ([Environment]::Is64BitProcess) { "64 bit" } else { "32 bit" }
  throw "Could not open the database. This is $bits PowerShell and needs a $bits Access engine."
}
function Close-Access { try { if ($script:cn) { $script:cn.Close() } } catch { }; $script:cn = $null }
function Rows($sql) {
  $out = New-Object System.Collections.Generic.List[object]
  $rs = $script:cn.Execute($sql)
  while (-not $rs.EOF) {
    $h = @{}
    for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }
    $out.Add($h)
    $rs.MoveNext()
  }
  $rs.Close()
  return , $out
}
function InChunks($ids, [scriptblock] $each) {
  $ids = @($ids)
  for ($i = 0; $i -lt $ids.Count; $i += 200) {
    & $each (($ids[$i..([Math]::Min($i + 199, $ids.Count - 1))]) -join ",")
  }
}

# ---- the window: Monday $WeeksBack weeks ago to the Sunday $WeeksAhead weeks
#      after this week (Tools 3.19; it was this week and next only) -------------
function Window {
  $today = (Get-Date).Date
  $back = ([int]$today.DayOfWeek + 6) % 7          # Monday = 0
  $monday = $today.AddDays(-$back)
  $ahead = [Math]::Max(1, $WeeksAhead)             # the board always needs next week
  return @{ from = $monday.AddDays(-7 * [Math]::Max(0, $WeeksBack)); to = $monday.AddDays(7 * ($ahead + 1) - 1) }
}

# ---- one look at Access, as one snapshot ---------------------------------------
function Read-Snapshot {
  $w = Window
  $lo = Lit $w.from; $hi = Lit $w.to.AddDays(1)

  # which detail ids are which step
  $stepOf = @{}
  foreach ($s in $Steps.Keys) {
    $nm = $Steps[$s] -replace "'", "''"
    foreach ($r in (Rows "select ProductTypeDetailID from def_ProductTypeDetails where ProductTypeDetailName = '$nm'")) {
      $stepOf[[int]$r["ProductTypeDetailID"]] = $s
    }
  }
  if (-not $stepOf.Count) { throw "None of the four schedule dates are in def_ProductTypeDetails." }
  $idList = ($stepOf.Keys | Sort-Object) -join ","

  # every order and step with a date in the window (as the paper reports
  # do: door product type 1 only, and the date typed in)
  $sched = New-Object System.Collections.Generic.List[object]
  foreach ($r in (Rows "select ps.OrderID, d.ProductTypeDetailID, d.ProductTypeDetailValue_DateTime as Dt
                          from ProductsSelected as ps
                               inner join ProductsSelectedDetails as d on d.ProductSelectedID = ps.ProductSelectedID
                         where ps.ProductTypeID = 1
                           and d.ProductTypeDetailID in ($idList)
                           and d.ProductTypeDetailValue_Text <> ''
                           and d.ProductTypeDetailValue_DateTime >= $lo
                           and d.ProductTypeDetailValue_DateTime < $hi")) {
    $day = Day $r["Dt"]
    if (-not $day -or (Blank $r["OrderID"])) { continue }
    $sched.Add(@{ order = [int]$r["OrderID"]; step = $stepOf[[int]$r["ProductTypeDetailID"]]; day = $day })
  }

  # the trucks' appointments in the window
  $appts = Rows "select a.ApptID, a.ApptTableName, a.ApptTableIDValue, a.AutoApptID, a.ApptSubject,
                        a.ApptSubjectLineNote, a.ApptSiteAddress, a.ApptDateTime, a.ApptDuration,
                        a.ApptCalendarName, a.ApptAction, a.ApptTeamMembers
                   from Appointments as a
                  where a.ApptCalendarTableName = 'def_Trucks'
                    and a.ApptDateTime >= $lo and a.ApptDateTime < $hi"

  $orderIds = @(@($sched | ForEach-Object { $_.order }) +
                @($appts | Where-Object { (Str $_["ApptTableName"]) -eq "Orders" -and -not (Blank $_["ApptTableIDValue"]) } |
                           ForEach-Object { [int]$_["ApptTableIDValue"] }) | Sort-Object -Unique)

  $orders = @{}; $lines = New-Object System.Collections.Generic.List[object]; $panels = @{}
  $allLines = New-Object System.Collections.Generic.List[object]
  InChunks $orderIds {
    param($chunk)
    foreach ($r in (Rows "select o.OrderID, o.OrderNo, o.SalesDate, o.OrderStatusID, o.InstallBookedDate,
                                 o.RevisitBookedDate, e.LastName, e.FirstName
                            from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID
                           where o.OrderID in ($chunk)")) {
      $last = Str $r["LastName"]; $first = Str $r["FirstName"]
      $orders[[int]$r["OrderID"]] = @{
        no = Str $r["OrderNo"]; sold = Day $r["SalesDate"]; status = $r["OrderStatusID"]
        install = Day $r["InstallBookedDate"]; revisit = Day $r["RevisitBookedDate"]
        client = if ($last) { if ($first) { "$last, $first" } else { $last } } else { $first }
      }
    }
    foreach ($r in (Rows "select d.DoorOrderID, d.OrderID, d.DoorQuantity, d.DoorPaintColourName, d.DoorPaintColourCode,
                                 d.DoorProductionStatusID
                            from DoorOrders as d inner join def_DoorProductTypes as t on t.DoorProductTypeID = d.DoorProductTypeID
                           where t.ProductTypeID = 1 and d.OrderID in ($chunk)")) { $lines.Add($r) }
    # every line of the order, whatever the product, for the priority red:
    # the WHOLE order must be Ready for Install (Andrew 15 Dec)
    foreach ($r in (Rows "select d.OrderID, d.DoorQuantity, d.DoorProductionStatusID
                            from DoorOrders as d where d.OrderID in ($chunk)")) { $allLines.Add($r) }
    foreach ($r in (Rows "select p.DoorOrderID, count(*) as N
                            from DoorOrderPanels as p inner join DoorOrders as d on d.DoorOrderID = p.DoorOrderID
                           where d.OrderID in ($chunk) group by p.DoorOrderID")) { $panels[[int]$r["DoorOrderID"]] = [int]$r["N"] }
  }
  $orderStatus = @{}
  foreach ($r in (Rows "select OrderStatusID, OrderStatusName from def_OrderStatus")) {
    $orderStatus[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"]
  }
  foreach ($o in $orders.Values) { $o.statusName = if (Blank $o.status) { "" } else { $orderStatus[[int]$o.status] } }
  $statusName = @{}
  foreach ($r in (Rows "select DoorProductionStatusID, DoorProductionStatusName from def_DoorProductionStatus")) {
    $statusName[[int]$r["DoorProductionStatusID"]] = Str $r["DoorProductionStatusName"]
  }
  return Build-Snapshot $w $sched $orders $lines $panels $statusName $appts $allLines
}

# ---- turn what was read into what is sent --------------------------------------
# Kept apart from the reading so the tests can feed it made up rows.
function Build-Snapshot($w, $sched, $orders, $lines, $panels, $statusName, $appts, $allLines = $null) {
  # per order: its door lines grouped by colour, the way the paper does
  $byOrder = @{}
  # Board 1.7: per order, all its doors and how many are Ready for Install (an
  # order with an install booked and doors not all ready shows red)
  $orderDoors = @{}; $orderReady = @{}
  foreach ($l in $lines) {
    $oid = [int]$l["OrderID"]
    $qty = if (Blank $l["DoorQuantity"]) { 0 } else { [double]$l["DoorQuantity"] }
    $pn  = if ($panels.ContainsKey([int]$l["DoorOrderID"])) { $panels[[int]$l["DoorOrderID"]] } else { 0 }
    $st  = if (Blank $l["DoorProductionStatusID"]) { "" } else { $statusName[[int]$l["DoorProductionStatusID"]] }
    $col = Str $l["DoorPaintColourName"]; $code = Str $l["DoorPaintColourCode"]
    $k = $col.ToLower() + "|" + $code.ToLower()
    if (-not $byOrder.ContainsKey($oid)) { $byOrder[$oid] = [ordered]@{} }
    if (-not $byOrder[$oid].Contains($k)) {
      $byOrder[$oid][$k] = @{ colour = $col; code = $code; panels = 0; doors = 0.0; done = @{ cut = 0.0; prime = 0.0; paint = 0.0; package = 0.0 } }
    }
    $g = $byOrder[$oid][$k]
    $g.panels += $pn; $g.doors += $qty
    if ($null -eq $allLines) {
      $orderDoors[$oid] = [double]$orderDoors[$oid] + $qty
      if ($st -eq "Ready for Install") { $orderReady[$oid] = [double]$orderReady[$oid] + $qty }
    }
    foreach ($s in $Steps.Keys) { if ($st -and ($Done[$s] -contains $st)) { $g.done[$s] += $qty } }
  }

  # the whole order: every line on it, any product (Andrew 15 Dec)
  if ($null -ne $allLines) {
    foreach ($l in $allLines) {
      $oid = [int]$l["OrderID"]
      $qty = if (Blank $l["DoorQuantity"]) { 0 } else { [double]$l["DoorQuantity"] }
      $st  = if (Blank $l["DoorProductionStatusID"]) { "" } else { $statusName[[int]$l["DoorProductionStatusID"]] }
      $orderDoors[$oid] = [double]$orderDoors[$oid] + $qty
      if ($st -eq "Ready for Install") { $orderReady[$oid] = [double]$orderReady[$oid] + $qty }
    }
  }

  $out = New-Object System.Collections.ArrayList
  $seen = @{}
  foreach ($x in ($sched | Sort-Object { $_.day }, { $_.step }, { $_.order })) {
    $sk = "{0}|{1}|{2}" -f $x.step, $x.order, $x.day
    if ($seen.ContainsKey($sk)) { continue }; $seen[$sk] = 1
    if (-not $byOrder.ContainsKey($x.order)) { continue }      # no door lines: not on the paper either
    $o = $orders[$x.order]
    foreach ($g in $byOrder[$x.order].Values) {
      [void]$out.Add([ordered]@{
        step = $x.step; day = $x.day; order_id = $x.order
        order_no = if ($o) { $o.no } else { "" }; client = if ($o) { $o.client } else { "" }
        sales_date = if ($o) { $o.sold } else { $null }
        colour = $g.colour; colour_code = $g.code
        panels = $g.panels; doors = $g.doors; doors_done = $g.done[$x.step]
        order_status = if ($o) { $o.statusName } else { "" }
        install_date = if ($o -and $o.install) { $o.install } else { $null }
        order_doors = [double]$orderDoors[$x.order]; doors_ready = [double]$orderReady[$x.order]
      })
    }
  }

  $inst = New-Object System.Collections.ArrayList
  foreach ($a in ($appts | Sort-Object { [datetime]$_["ApptDateTime"] }, { [int]$_["ApptID"] })) {
    $truck = $Trucks[(Str $a["ApptCalendarName"])]
    if (-not $truck) { continue }                                # not one of the four
    if ((Str $a["ApptAction"]) -match '^(DEL|REM|CANC)') { continue }
    $at = [datetime]$a["ApptDateTime"]
    $oid = if ((Str $a["ApptTableName"]) -eq "Orders" -and -not (Blank $a["ApptTableIDValue"])) { [int]$a["ApptTableIDValue"] } else { 0 }
    $o = if ($oid) { $orders[$oid] } else { $null }
    $auto = if (Blank $a["AutoApptID"]) { 0 } else { [int]$a["AutoApptID"] }
    # An install or revisit that has been moved: only the one on the day
    # the order is booked for counts. Cancelled orders are left off.
    if ($o -and "$($o.status)" -eq "13") { continue }
    if ($auto -eq 4 -and $o -and $o.install -ne $at.ToString("yyyy-MM-dd")) { continue }
    if ($auto -eq 5 -and $o -and $o.revisit -ne $at.ToString("yyyy-MM-dd")) { continue }
    $subj = Str $a["ApptSubject"]
    $client = if ($subj -match '^(.*?)\s+-\s+') { $Matches[1] } else { $subj }
    $parts = @((Str $a["ApptSiteAddress"]) -split '\s*,\s*' | Where-Object { $_ })
    # "85 Sweeney Drive, North York, ON M4A 1T6": the town is the part
    # before the province. "Milton, ON": the first part.
    if ($parts.Count -and $parts[$parts.Count - 1] -match '^[A-Z]{2}(\s|$)') { $parts = @($parts | Select-Object -First ($parts.Count - 1)) }
    $town = if ($parts.Count -ge 2) { $parts[$parts.Count - 1] } elseif ($parts.Count -eq 1 -and $parts[0] -notmatch '\d') { $parts[0] } else { "" }
    $doors = $null
    if ($oid -and $byOrder.ContainsKey($oid)) { $doors = 0.0; foreach ($g in $byOrder[$oid].Values) { $doors += $g.doors } }
    [void]$inst.Add([ordered]@{
      appt_id = [int]$a["ApptID"]; truck = $truck
      kind = if ($auto -eq 5 -or $subj -match '(?i)revisit|repair') { "Revisit" } else { "Install" }
      starts_at = $at.ToString("yyyy-MM-ddTHH:mm:ss", $inv)
      minutes = if (Blank $a["ApptDuration"]) { $null } else { [int]$a["ApptDuration"] }
      order_id = if ($oid) { $oid } else { $null }; order_no = if ($o) { $o.no } else { "" }
      client = $client; town = $town; what = Str $a["ApptSubjectLineNote"]
      team = Str $a["ApptTeamMembers"]; doors = $doors
      order_status = if ($o) { $o.statusName } else { "" }
      doors_ready = if ($oid -and $orderDoors.ContainsKey($oid)) { [double]$orderReady[$oid] } else { $null }
      order_doors = if ($oid -and $orderDoors.ContainsKey($oid)) { [double]$orderDoors[$oid] } else { $null }
    })
  }

  return [ordered]@{
    from = $w.from.ToString("yyyy-MM-dd"); to = $w.to.ToString("yyyy-MM-dd")
    trucks = @($Trucks.Values)
    lines = $out; installs = $inst
  }
}

# ---- sending -----------------------------------------------------------------------
function Send($obj) {
  $body = $obj | ConvertTo-Json -Depth 6 -Compress
  $headers = @{ "apikey" = $Anon; "Authorization" = "Bearer $Anon"; "x-gidc-key" = $Key }
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/production-board-sync" -Headers $headers `
           -ContentType "application/json; charset=utf-8" -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 60
}
function Hash($text) {
  $sha = [Security.Cryptography.SHA256]::Create()
  return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text)))
}

if ($NoRun) { return }

# ---- -WhatIf: one look, shown, nothing sent ---------------------------------------
if ($WhatIfPreference) {
  Open-Access
  try { $snap = Read-Snapshot } finally { Close-Access }
  Say ("Window {0} to {1}" -f $snap.from, $snap.to) "Cyan"
  foreach ($s in $Steps.Keys) {
    Say ("  " + $s.ToUpper()) "Cyan"
    $snap.lines | Where-Object { $_.step -eq $s } | Group-Object { $_.day } | Sort-Object Name | ForEach-Object {
      # Lines are ordered hashtables; Windows PowerShell 5.1 Measure-Object cannot read
      # their keys (Andrew 14 Dec preview failed here), so add them up by hand.
      $p = 0; $d = 0; $x = 0
      foreach ($l in $_.Group) { $p += [double]$l.panels; $d += [double]$l.doors; $x += [double]$l.doors_done }
      $o = @($_.Group | ForEach-Object { $_.order_id } | Sort-Object -Unique).Count
      Say ("    {0}  {1,3} orders  {2,4} panels  {3,4} doors  {4,4} done" -f $_.Name, $o, $p, $d, $x)
    }
  }
  Say "  INSTALLS" "Cyan"
  $snap.installs | Group-Object { $_.starts_at.Substring(0, 10) } | Sort-Object Name | ForEach-Object {
    Say ("    {0}  " -f $_.Name + (($_.Group | ForEach-Object { "{0} {1} {2}" -f $_.truck, $_.starts_at.Substring(11, 5), $_.client }) -join "  |  "))
  }
  Say ""
  Say "This is what would be sent. Nothing has been." "Cyan"
  exit 0
}

if (-not $Key) { Say "No key. Set GIDC_KPI_KEY on this machine, or pass -Key. Use -WhatIf to look without one." "Red"; exit 1 }

# ---- the loop ----------------------------------------------------------------------
# Only one copy may run. Replacing the task does not stop a copy that is
# already running, so an older script kept sending its own board over the new
# one (14 Dec: the order statuses came and went). The newest copy stops the rest.
if (-not $Once) {
  try {
    Get-CimInstance Win32_Process -Filter "Name like 'powershell%' or Name like 'pwsh%'" -ErrorAction Stop |
      Where-Object { $_.ProcessId -ne $PID -and "$($_.CommandLine)" -like '*gidc-production-board-sync*' -and
                     "$($_.CommandLine)" -notmatch '-WhatIf|-Once|-NoRun' } |
      ForEach-Object {
        $old = $_.ProcessId
        try { Stop-Process -Id $old -Force -ErrorAction Stop; Log ("stopped an older copy (process {0})" -f $old); Say ("Stopped an older copy, process $old") "Yellow" }
        catch { Log ("could not stop an older copy (process {0}): {1}" -f $old, $_.Exception.Message) }
      }
  } catch { Log ("could not look for older copies: " + $_.Exception.Message) }
}
$lastHash = ""; $lastSent = [datetime]::MinValue; $lastFull = [datetime]::MinValue; $fails = 0
Say ("Watching Access every {0} seconds. Ctrl+C to stop." -f $Seconds) "Green"
Log "started"
while ($true) {
  try {
    Open-Access
    try { $snap = Read-Snapshot } finally { Close-Access }
    $text = $snap | ConvertTo-Json -Depth 6 -Compress
    $h = Hash $text
    if ($h -ne $lastHash) {
      $res = Send $snap
      $lastHash = $h; $lastSent = Get-Date; $lastFull = $lastSent
      $msg = "sent {0} lines, {1} installs ({2} to {3})" -f $snap.lines.Count, $snap.installs.Count, $snap.from, $snap.to
      if ($res.dropped) { $msg += "; dropped: " + ($res.dropped -join "; ") }
      Say ((Get-Date).ToString("HH:mm:ss") + "  " + $msg) "Green"; Log $msg
    } elseif (((Get-Date) - $lastSent).TotalMinutes -ge $HeartbeatMinutes) {
      [void](Send @{ heartbeat = $true }); $lastSent = Get-Date
    }
    $fails = 0
  } catch {
    $fails++
    $why = $_.Exception.Message
    Say ((Get-Date).ToString("HH:mm:ss") + "  could not update: " + $why) "Yellow"
    # one log line per problem, not one every 20 seconds
    if ($fails -eq 1 -or $fails % 30 -eq 0) { Log ("could not update ($fails in a row): " + $why) }
    Close-Access
  }
  if ($Once) { break }
  # Every hour, start from scratch so a change can never be missed.
  if (((Get-Date) - $lastFull).TotalMinutes -ge 60) { $lastHash = "" }
  Start-Sleep -Seconds $(if ($fails -gt 3) { [Math]::Min(300, $Seconds * $fails) } else { $Seconds })
}
