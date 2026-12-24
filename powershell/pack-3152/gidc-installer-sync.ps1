# =====================================================================
#  GIDC  ·  Installer App server program   (Tools 3.115, 23 Dec 2026)
#
#  Andrew, 23 Dec 2026: "The installers schedule will pull from which
#  trucks calendar it's been built in." Each truck (GMC 1, GMC 2, Ford,
#  Muffin) has its own calendar in Access: Appointments rows whose
#  ApptCalendarTableName is def_Trucks, the same calendars the Production
#  Board reads. This sends every truck appointment from yesterday to two
#  weeks ahead to the install-sync edge function, WITH the customer's
#  address, phone and email, which the installer app needs (call, navigate,
#  the On Our Way email). In Supabase only can_use_installer() and
#  can_see_install_office() can read them (sql/installer.sql).
#
#  READ ONLY. Opens Access with Mode=Read every $ReadSeconds, closes it
#  again, and NEVER writes it. Sends only when something changed, a
#  heartbeat otherwise.
#
#  See what it would send without sending:  .\gidc-installer-sync.ps1 -WhatIf -Once
#  (the dry run prints counts and towns, never a name, phone or email).
#  Needs GIDC_KPI_KEY like the other syncs, sql/installer.sql and the
#  install-sync edge function.
# =====================================================================
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string] $Url  = "https://baakegbtuygtldksmant.supabase.co",
  [string] $Anon = "sb_publishable_CSwwslH9Jt60-WK2fEJORw_k-R9n8Vj",
  [string] $Key  = $env:GIDC_KPI_KEY,
  [string] $LogDir = "C:\GIDC\logs",
  [int] $DaysAhead = 13,
  [int] $ReadSeconds = 60,
  [int] $HeartbeatMinutes = 10,
  [string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders",
  [int] $ClosetMinutes = 10,
  [switch] $Once
)
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$dry = -not $PSCmdlet.ShouldProcess("Supabase", "send")
if (-not $Key) { $Key = [Environment]::GetEnvironmentVariable("GIDC_KPI_KEY", "Machine") }

# the truck calendars, named as the Production Board names them
$Trucks = [ordered]@{
  "GMC Cube Van"   = "GMC 1"
  "GMC 2 Cube Van" = "GMC 2"
  "Ford Cube Van"  = "Ford"
  "Muffin Van"     = "Muffin"
}

function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Log($m) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir "installer-sync.log"
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m)
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Num($v) { if (Blank $v) { return $null }; try { return [double]$v } catch { return $null } }
function Int0($v) { if (Blank $v) { return 0 }; try { return [int]$v } catch { return 0 } }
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
  return Invoke-RestMethod -Method Post -Uri "$Url/functions/v1/install-sync" -Headers $h -ContentType "application/json; charset=utf-8" -Body $bytes -TimeoutSec $timeout
}
# Estimates can hold several phones or emails in one box: the first one.
function First($v, $re) { foreach ($p in ((Str $v) -split '[;,/\r\n]+')) { $p = $p.Trim(); if ($p -match $re) { return $p } }; return "" }

function Read-Jobs {
  $from = (Get-Date).Date.AddDays(-1); $to = (Get-Date).Date.AddDays($DaysAhead)
  $cn = Open-Db $Database
  try {
    $os = @{}; foreach ($r in (Rows $cn "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $os[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"] }
    $appts = Rows $cn "select a.ApptID, a.ApptTableName, a.ApptTableIDValue, a.AutoApptID, a.ApptSubject,
                              a.ApptSubjectLineNote, a.ApptSiteAddress, a.ApptDateTime, a.ApptDuration,
                              a.ApptCalendarName, a.ApptAction, a.ApptTeamMembers
                         from Appointments as a
                        where a.ApptCalendarTableName = 'def_Trucks'
                          and a.ApptDateTime >= $(Lit $from) and a.ApptDateTime < $(Lit $to.AddDays(1))"
    $ids = @($appts | Where-Object { (Str $_["ApptTableName"]) -eq "Orders" -and -not (Blank $_["ApptTableIDValue"]) } |
             ForEach-Object { [int]$_["ApptTableIDValue"] } | Sort-Object -Unique)
    $orders = @{}; $doors = @{}
    for ($i = 0; $i -lt $ids.Count; $i += 200) {
      $chunk = ($ids[$i..([Math]::Min($i + 199, $ids.Count - 1))]) -join ","
      foreach ($r in (Rows $cn "select o.OrderID, o.OrderNo, o.OrderStatusID, o.InstallBookedDate, o.RevisitBookedDate, o.SalesDate,
                                       e.LastName, e.FirstName, e.Address1, e.City, e.PostalCode, e.PhoneNumbers, e.EmailAddresses
                                  from Orders as o left join Estimates as e on e.EstimateID = o.EstimateID
                                 where o.OrderID in ($chunk)")) { $orders[[int]$r["OrderID"]] = $r }
      foreach ($r in (Rows $cn "select d.OrderID, sum(d.DoorQuantity) as N
                                  from DoorOrders as d inner join def_DoorProductTypes as t on t.DoorProductTypeID = d.DoorProductTypeID
                                 where t.ProductTypeID = 1 and d.OrderID in ($chunk) group by d.OrderID")) { $doors[[int]$r["OrderID"]] = Num $r["N"] }
    }
  } finally { $cn.Close() }

  $out = New-Object System.Collections.ArrayList
  foreach ($a in ($appts | Sort-Object { [datetime]$_["ApptDateTime"] }, { [int]$_["ApptID"] })) {
    $truck = $Trucks[(Str $a["ApptCalendarName"])]
    if (-not $truck) { continue }
    if ((Str $a["ApptAction"]) -match '^(DEL|REM|CANC)') { continue }
    $at = [datetime]$a["ApptDateTime"]
    $oid = if ((Str $a["ApptTableName"]) -eq "Orders" -and -not (Blank $a["ApptTableIDValue"])) { [int]$a["ApptTableIDValue"] } else { 0 }
    $o = if ($oid) { $orders[$oid] } else { $null }
    $statusName = if ($o -and -not (Blank $o["OrderStatusID"])) { $os[[int]$o["OrderStatusID"]] } else { "" }
    if ($statusName -match 'cancel') { continue }
    $auto = Int0 $a["AutoApptID"]
    # Phase 1 jambs (Andrew 24 Dec): a note starting "[Phase 1 Jambs]" is always kept,
    # whatever the appointment type and whatever the order's booked dates say
    $phase1 = (Str $a["ApptSubjectLineNote"]) -match '^\s*[\[(]?\s*phase\s*(1|one)\s*[-:]?\s*jambs?'
    # moved installs: only the one on the day the order is booked for (as the board)
    if (-not $phase1 -and $auto -eq 4 -and $o -and -not (Blank $o["InstallBookedDate"]) -and ([datetime]$o["InstallBookedDate"]).Date -ne $at.Date) { continue }
    if (-not $phase1 -and $auto -eq 5 -and $o -and -not (Blank $o["RevisitBookedDate"]) -and ([datetime]$o["RevisitBookedDate"]).Date -ne $at.Date) { continue }
    $subj = Str $a["ApptSubject"]
    $client = if ($o -and (Str $o["LastName"])) { $(if (Str $o["FirstName"]) { "$(Str $o["LastName"]), $(Str $o["FirstName"])" } else { Str $o["LastName"] }) }
              elseif ($subj -match '^(.*?)\s+-\s+') { $Matches[1] } else { $subj }
    # the appointment's own site address first (it can differ from the estimate)
    $site = Str $a["ApptSiteAddress"]
    $addr = if ($site) { $site } elseif ($o) { ((@((Str $o["Address1"]), (Str $o["City"]), "ON", (Str $o["PostalCode"])) | Where-Object { $_ }) -join ", ") } else { "" }
    [void]$out.Add([ordered]@{
      appt_id = [int]$a["ApptID"]; truck = $truck
      kind = if ($auto -eq 5 -or $subj -match '(?i)revisit|repair') { "Revisit" } else { "Install" }
      starts_at = $at.ToString("yyyy-MM-ddTHH:mm:ss", $inv)
      minutes = if (Blank $a["ApptDuration"]) { $null } else { [int]$a["ApptDuration"] }
      order_id = if ($oid) { $oid } else { $null }; order_no = if ($o) { Str $o["OrderNo"] } else { "" }
      client = $client
      first_name = if ($o) { Str $o["FirstName"] } else { "" }; last_name = if ($o) { Str $o["LastName"] } else { "" }
      address = $addr; city = if ($o) { Str $o["City"] } else { "" }; postal = if ($o) { Str $o["PostalCode"] } else { "" }
      phone = if ($o) { First $o["PhoneNumbers"] '\d{3}' } else { "" }
      email = if ($o) { First $o["EmailAddresses"] '^[^\s@]+@[^\s@]+\.[^\s@]+$' } else { "" }
      notes = Str $a["ApptSubjectLineNote"]; team = Str $a["ApptTeamMembers"]
      doors = if ($oid -and $doors.ContainsKey($oid)) { $doors[$oid] } else { $null }
      order_status = $statusName
      sold = if ($o -and -not (Blank $o["SalesDate"])) { ([datetime]$o["SalesDate"]).ToString("yyyy-MM-dd", $inv) } else { "" }
    })
  }
  return @{ from = $from.ToString("yyyy-MM-dd"); to = $to.ToString("yyyy-MM-dd"); jobs = $out }
}

# ---- closet drawing PDFs (Andrew 23 Dec: "Customer order folder") ----------
# Customer Orders\<year>\<month number> <Month>\<Lastname, First ...>\, found
# by name in the sale month and the months either side, as Cutting does.
# Any PDF with "closet" in its name, or in a subfolder with "closet" in its
# name, goes up once (and again when it changes). Only read, never changed.
function Find-Folder($last, $first, $sold) {
  if (-not $last -or -not $sold) { return $null }
  $key = (('{0}, {1}' -f $last, $first) -replace '\s+', ' ').Trim().ToLowerInvariant()
  foreach ($m in 0, -1, 1, -2, 2) {
    $d = ([datetime]$sold).AddMonths($m)
    $dir = Join-Path (Join-Path $OrdersRoot $d.Year) ('{0} {1}' -f $d.Month, $d.ToString('MMMM', [Globalization.CultureInfo]::GetCultureInfo('en-US')))
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    $hits = @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Where-Object {
      $n = ($_.Name -replace '\s+', ' ').Trim().ToLowerInvariant(); $n -eq $key -or $n.StartsWith($key + ' ') })
    if ($hits.Count -eq 1) { return $hits[0].FullName }
    if ($hits.Count -gt 1) { return $null }       # two folders fit: none rather than the wrong one
  }
  return $null
}
function Find-Closets($folder) {
  if (-not $folder) { return @() }
  $out = @{}
  foreach ($f in @(Get-ChildItem -LiteralPath $folder -File -Filter *.pdf -Recurse -Depth 2 -ErrorAction SilentlyContinue)) {
    $rel = $f.FullName.Substring($folder.Length)
    if ($rel -notmatch '(?i)closet') { continue }
    # Andrew 24 Dec: closet DRAWINGS only, never pricing, forms or signed contracts (same rule as install-sync)
    $n = $f.Name
    if ($n -notmatch '(?i)closet' -or $n -notmatch '(?i)(design|drawing|layout|elevation|render)' -or
        $n -match '(?i)((?<![a-z])(sign|form|order|terms)|contract|agreement|quot|pric|invoice|estimate|receipt|deposit|payment)') { continue }
    $k = $f.Name.ToLowerInvariant()
    if (-not $out.ContainsKey($k) -or $f.LastWriteTime -gt $out[$k].LastWriteTime) { $out[$k] = $f }   # newest wins
  }
  return @($out.Values)
}
$script:closetAt = [datetime]::MinValue
function Send-Closets($jobs) {
  if (((Get-Date) - $script:closetAt).TotalMinutes -lt $ClosetMinutes) { return }
  $script:closetAt = Get-Date
  $have = @{}; $more = @()
  if (-not $dry) {
    $fl = Api @{ action = "files" }
    foreach ($f in @($fl.files)) { $have[[string]$f.sha] = 1 }
    # every open retail order with closets (Order Details, 24 Dec), after the installer jobs.
    # order_list client is "Last, First"; split at the first comma for the folder search.
    foreach ($o in @($fl.closet_orders)) {
      if (-not $o -or -not $o.order_id) { continue }
      $c = [string]$o.client; $i = $c.IndexOf(','); if ($i -lt 1) { continue }
      $more += [pscustomobject]@{ order_id = [int]$o.order_id; last_name = $c.Substring(0, $i).Trim(); first_name = $c.Substring($i + 1).Trim(); sold = $o.sold }
    }
  }
  $seen = @{}; $sent = 0; $found = 0; $folders = 0
  $checks = New-Object System.Collections.ArrayList
  foreach ($j in @($jobs) + @($more)) {
    if (-not $j.order_id -or $seen.ContainsKey($j.order_id)) { continue }
    $seen[$j.order_id] = 1
    $folder = $null; try { $folder = Find-Folder $j.last_name $j.first_name $j.sold } catch { }
    if ($folder) { $folders++ }
    $shas = New-Object System.Collections.ArrayList
    $ok = [bool]$folder
    $pdfs = @(); try { $pdfs = @(Find-Closets $folder) } catch { $ok = $false }
    foreach ($f in $pdfs) {
      $found++
      try { $bytes = [IO.File]::ReadAllBytes($f.FullName) } catch { $ok = $false; continue }   # unreadable: tidy nothing this time
      $sha = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace("-", "")).ToLowerInvariant()
      [void]$shas.Add($sha)
      if ($dry -or $have.ContainsKey($sha)) { continue }
      [void](Api @{ action = "file"; order_id = $j.order_id; name = $f.Name; sha = $sha; data = [Convert]::ToBase64String($bytes) } 180)
      $sent++
    }
    [void]$checks.Add([ordered]@{ order_id = [int]$j.order_id; found = $ok; shas = @($shas) })
  }
  # every order's checked time; a found folder also drops copies no longer in it (Andrew 24 Dec: DRAFT copy must not drift)
  $removed = 0
  if (-not $dry -and $checks.Count) { $removed = [int](Api @{ action = "checked"; orders = @($checks) } 120).removed }
  $m = "closets: $($seen.Count) orders, $folders folders found, $found closet PDFs, $sent sent, $removed removed"
  if ($dry) { Say "Would look: $m" "Cyan" } elseif ($sent -or $removed) { Log $m }
}

$lastHash = ""; $lastBeat = [datetime]::MinValue
while ($true) {
  try {
    $t0 = Get-Date
    $snap = Read-Jobs
    $json = $snap.jobs | ConvertTo-Json -Depth 4 -Compress
    $hash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes([string]"$($snap.from)$json"))).Replace("-", "")
    $sum = @($snap.jobs | Group-Object { $_.starts_at.Substring(0, 10) + " " + $_.truck } | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ", "
    $read = [int]((Get-Date) - $t0).TotalSeconds
    if ($dry) {
      Say "Would send $($snap.jobs.Count) appointments $($snap.from) to $($snap.to) (read $read s): $sum" "Cyan"
      $noEmail = @($snap.jobs | Where-Object { -not $_.email }).Count; $noPhone = @($snap.jobs | Where-Object { -not $_.phone }).Count
      Say "  without an email: $noEmail, without a phone: $noPhone, without an address: $(@($snap.jobs | Where-Object { -not $_.address }).Count)"
      # staff names only (who is invited), so the app's name matching can be checked
      Say ("  invited lists seen: " + ((@($snap.jobs | ForEach-Object { $_.team } | Where-Object { $_ } | Sort-Object -Unique) | Select-Object -First 15) -join "  |  "))
    } elseif ($hash -ne $lastHash) {
      $r = Api @{ from = $snap.from; to = $snap.to; jobs = @($snap.jobs) }
      $lastHash = $hash; $lastBeat = Get-Date
      Log "sent $($snap.jobs.Count) appointments (read $read s, loaded $($r.jobs)): $sum"; Say "Sent $($snap.jobs.Count) appointments" "Green"
    } elseif (((Get-Date) - $lastBeat).TotalMinutes -ge $HeartbeatMinutes) {
      [void](Api @{ heartbeat = $true }); $lastBeat = Get-Date
    }
  } catch {
    Log ("ERROR " + $_.Exception.Message); Say ("ERROR " + $_.Exception.Message) "Red"
    if ($Once) { exit 1 }
  }
  try { if ($snap) { Send-Closets $snap.jobs } } catch { Log ("ERROR closets " + $_.Exception.Message); Say ("ERROR closets " + $_.Exception.Message) "Red" }
  if ($Once) { break }
  Start-Sleep -Seconds $ReadSeconds
}
