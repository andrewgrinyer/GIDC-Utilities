# =====================================================================
#  GIDC  ·  Phase 1 jamb status server program   (24 Dec 2026)
#
#  Andrew, 24 Dec 2026: the office books a Phase 1 jamb install in Access as
#  a Revisit / Repair on a truck calendar, with the note starting
#  "[Phase 1 Jambs]". Access then puts the order at 12 Revisit/Repair Booked,
#  which takes it out of the backlog while its doors are still being made.
#  "I think you could automatically change it back once the details have
#  been properly entered."
#
#  Runs all the time on SVR-GDDC. Every $Seconds it READS Access (Mode=Read)
#  and remembers each open order's status. When an order:
#    is at 12 Revisit/Repair Booked, and
#    has NO install date (Orders.InstallBookedDate empty), and
#    has a Revisit (AutoApptID 5) on a truck calendar on its RevisitBookedDate
#      whose note starts [Phase 1 Jambs], and
#    has no other Revisit from today on without that note (a real revisit),
#  it puts the order back to the status it had before the booking (the last
#  one this program saw), or, when it never saw one, works it out from the
#  door lines: In Production once any door line is Received or further,
#  else Order Sent when the doors are ordered, else To Be Ordered.
#
#  WHAT IT WRITES, AND ONLY THIS
#    Orders.OrderStatusID, from 12 to that status, only while it is still 12
#    (update ... where OrderStatusID = 12). Nothing else, ever. No order with
#    an install date is touched. At most $MaxPerPass orders a pass.
#  How (Andrew 16 Dec): Access opened by its LOCAL path on this server's own
#  disk, one transaction, read back on a fresh connection. A copy of
#  Grinyer_be.accdb before the first write of each hour (C:\GIDC\jamb-status\
#  backups, last 24) and every change logged with the old value
#  (C:\GIDC\jamb-status\access-writes.csv).
#
#  START HERE. See what it would do without writing:
#      .\gidc-jamb-status.ps1 -WhatIf -Once
#  Write a TEST copy of Access instead of the live one:
#      .\gidc-jamb-status.ps1 -TestDatabase "D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb" -Once
#  Prints order numbers and statuses only, never a name.
# =====================================================================
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $Database      = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",        # read
  [string] $WriteDatabase = "D:\ServerFolders\GIDC Database\Grinyer_be.accdb",   # write, local disk only
  [string] $WorkDir = "C:\GIDC\jamb-status",
  [string] $LogDir  = "C:\GIDC\logs",
  [int] $Seconds = 60,
  [int] $MonthsBack = 18,
  [int] $MaxPerPass = 10,
  [int] $KeepBackups = 24,
  [string] $TestDatabase = "",
  [switch] $Once,
  [switch] $NoRun,
  [switch] $Trace
)
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
if ($TestDatabase) { $WriteDatabase = $TestDatabase; $Database = $TestDatabase; if (-not $PSBoundParameters.ContainsKey("WorkDir")) { $WorkDir = Join-Path $WorkDir "test" } }
$dry = -not $PSCmdlet.ShouldProcess("Access", "write")

$Marker     = '^\s*\[\s*phase\s*1\s*jambs\s*\]'
$RevisitBkd = 12
$Skip       = @(9, 10, 11, 12, 13, 14, 15)   # never restored TO these (install booked or further, revisit, cancelled)
$Waiting    = @("Order Pending", "Ordered", "Reordered", "QC Failed")

function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }
function Log($m) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    $f = Join-Path $LogDir $(if ($TestDatabase) { "jamb-status-test.log" } else { "jamb-status.log" })
    if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 2MB) { Remove-Item -LiteralPath $f -Force }
    Add-Content -LiteralPath $f -Value ((Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + "  " + $m) -WhatIf:$false
  } catch { }
}
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Int0($v) { if (Blank $v) { return 0 }; try { return [int]$v } catch { return 0 } }
function Yes($v) { if (Blank $v) { return $false }; try { return [bool]$v } catch { return $false } }
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }
function Open-Db([string] $path, [switch] $Write) {
  if (-not (Test-Path -LiteralPath $path)) { throw "Cannot see the database at $path" }
  $c = New-Object -ComObject ADODB.Connection
  $mode = if ($Write) { "" } else { ";Mode=Read" }
  foreach ($ver in @("16.0", "12.0")) { try { $c.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$path$mode"); return $c } catch { $last = $_ } }
  throw "Could not open $path ($($last.Exception.Message))"
}
# ACE can crash powershell.exe as it exits (0xC0000005), which is why this runs
# all the time from GIDC live like the other Access programs, not once a minute.
function Close-Db($c) { try { $c.Close() } catch { }; try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($c) } catch { } }
function Rows($cn, $sql) {
  $out = New-Object System.Collections.Generic.List[object]
  $rs = $cn.Execute($sql)
  while (-not $rs.EOF) {
    $h = @{}; for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }
    $out.Add($h); $rs.MoveNext()
  }
  $rs.Close(); try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($rs) } catch { }; return , $out
}

# ---- what was seen before: OrderID -> last status that was not 12 ----------------
$SeenFile = Join-Path $WorkDir "last-status.json"
function Load-Seen {
  $h = @{}
  if (Test-Path -LiteralPath $SeenFile) {
    try { $j = Get-Content -LiteralPath $SeenFile -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $h[[int]$p.Name] = [int]$p.Value } } catch { Log "last-status.json unreadable, starting fresh" }
  }
  return $h
}
function Save-Seen($h) {
  if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force -WhatIf:$false | Out-Null }
  $o = [ordered]@{}; foreach ($k in ($h.Keys | Sort-Object)) { $o["$k"] = $h[$k] }
  $tmp = "$SeenFile.tmp"
  [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $o -Compress), (New-Object Text.UTF8Encoding($false)))
  Move-Item -LiteralPath $tmp -Destination $SeenFile -Force -WhatIf:$false   # its own memory, kept in a dry run too
}

# ---- one pass: read, decide ---------------------------------------------------------
function Plan-Pass($seen) {
  if ($Trace) { Log "opening $Database" }
  $cn = Open-Db $Database
  if ($Trace) { Log "open" }
  try {
    $names = @{}; foreach ($r in (Rows $cn "select OrderStatusID, OrderStatusName from def_OrderStatus")) { $names[[int]$r["OrderStatusID"]] = Str $r["OrderStatusName"] }
    if ($names[$RevisitBkd] -notmatch '(?i)revisit') { throw "Order status $RevisitBkd is '$($names[$RevisitBkd])', not Revisit/Repair Booked: stopping" }
    $since = Lit ((Get-Date).Date.AddMonths(-$MonthsBack))
    $orders = Rows $cn "select OrderID, OrderNo, OrderStatusID, InstallBookedDate, RevisitBookedDate, SupplierOrderDoors
                          from Orders where SalesDate >= $since and OrderStatusID is not null and OrderStatusID not in (10, 13)"
    if ($Trace) { Log ("orders read: " + $orders.Count) }
    foreach ($o in $orders) { $s = Int0 $o["OrderStatusID"]; if ($s -and $s -ne $RevisitBkd) { $seen[[int]$o["OrderID"]] = $s } }
    $cand = @($orders | Where-Object { (Int0 $_["OrderStatusID"]) -eq $RevisitBkd -and (Blank $_["InstallBookedDate"]) -and -not (Blank $_["RevisitBookedDate"]) })
    $plan = New-Object System.Collections.ArrayList
    foreach ($o in $cand) {
      $oid = [int]$o["OrderID"]; $rday = ([datetime]$o["RevisitBookedDate"]).Date
      $appts = Rows $cn "select ApptID, ApptDateTime, ApptSubjectLineNote, ApptAction from Appointments
                          where ApptTableName = 'Orders' and ApptTableIDValue = $oid and AutoApptID = 5 and ApptCalendarTableName = 'def_Trucks'"
      $live = @($appts | Where-Object { (Str $_["ApptAction"]) -notmatch '^(DEL|REM|CANC)' })
      $jamb = @($live | Where-Object { ([datetime]$_["ApptDateTime"]).Date -eq $rday -and (Str $_["ApptSubjectLineNote"]) -match $Marker })
      if (-not $jamb.Count) { continue }
      $real = @($live | Where-Object { ([datetime]$_["ApptDateTime"]).Date -ge (Get-Date).Date -and (Str $_["ApptSubjectLineNote"]) -notmatch $Marker })
      if ($real.Count) { Log "order $(Str $o["OrderNo"]): Phase 1 jambs and a real revisit too, left at Revisit/Repair Booked"; continue }
      $to = if ($seen.ContainsKey($oid) -and $Skip -notcontains $seen[$oid]) { $seen[$oid] } else { 0 }
      $why = "status before the booking"
      if (-not $to) {
        $lines = Rows $cn "select d.DoorProductionStatusID as S, s.DoorProductionStatusName as N
                             from DoorOrders as d left join def_DoorProductionStatus as s on s.DoorProductionStatusID = d.DoorProductionStatusID
                            where d.OrderID = $oid"
        $arrived = @($lines | Where-Object { -not (Blank $_["S"]) -and $Waiting -notcontains (Str $_["N"]) }).Count
        $to = if ($arrived) { 6 } elseif ((Yes $o["SupplierOrderDoors"]) -or @($lines | Where-Object { (Str $_["N"]) -eq "Ordered" }).Count) { 5 } else { 4 }
        $why = "worked out from the doors"
      }
      if ($names[$to] -eq $null) { Log "order $(Str $o["OrderNo"]): status $to unknown, left alone"; continue }
      [void]$plan.Add(@{ order_id = $oid; order_no = (Str $o["OrderNo"]); appt = [int]$jamb[0]["ApptID"]; from = $RevisitBkd; to = $to; to_name = $names[$to]; why = $why })
      if ($plan.Count -ge $MaxPerPass) { Log "more than $MaxPerPass to put back: the rest wait for the next pass"; break }
    }
    if ($Trace) { Log ("planned: " + $plan.Count) }
    return , $plan
  } finally { Close-Db $cn; if ($Trace) { Log "closed" } }
}

function Backup-Hour {
  $dir = Join-Path $WorkDir "backups"
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $to = Join-Path $dir ("Grinyer_be-" + (Get-Date).ToString("yyyy-MM-dd-HH") + ".accdb")
  if (Test-Path -LiteralPath $to) { return }
  Copy-Item -LiteralPath $WriteDatabase -Destination $to
  Log "backup copy: $to"
  Get-ChildItem -LiteralPath $dir -Filter "Grinyer_be-*.accdb" | Sort-Object Name -Descending | Select-Object -Skip $KeepBackups | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
}

function Write-Plan($plan) {
  if ($WriteDatabase -like "\\*") { throw "WriteDatabase must be a path on this server's own disk, not $WriteDatabase" }
  Backup-Hour
  $cn = Open-Db $WriteDatabase -Write
  try {
    $cn.BeginTrans() | Out-Null
    try {
      foreach ($p in $plan) {
        [void]$cn.Execute("update Orders set OrderStatusID = $($p.to) where OrderID = $($p.order_id) and OrderStatusID = $($p.from) and InstallBookedDate is null")
      }
      $cn.CommitTrans() | Out-Null
    } catch { try { $cn.RollbackTrans() | Out-Null } catch { }; throw }
  } finally { Close-Db $cn }
  $ro = Open-Db $WriteDatabase
  $csv = Join-Path $WorkDir "access-writes.csv"
  if (-not (Test-Path -LiteralPath $csv)) { Add-Content -LiteralPath $csv -Value "time,order_id,order_no,appt_id,old_status,new_status,result" }
  $done = 0
  try {
    foreach ($p in $plan) {
      $g = Rows $ro "select OrderStatusID as S from Orders where OrderID = $($p.order_id)"
      $now = if ($g.Count) { Int0 $g[0]["S"] } else { 0 }
      $res = if ($now -eq $p.to) { $done++; "written" } elseif ($now -eq $p.from) { "not written" } else { "changed by someone else to $now" }
      Add-Content -LiteralPath $csv -Value ('{0},{1},{2},{3},{4},{5},{6}' -f (Get-Date).ToString("s"), $p.order_id, $p.order_no, $p.appt, $p.from, $p.to, $res)
      Log "order $($p.order_no): Revisit/Repair Booked -> $($p.to_name) ($($p.why)), $res"
      Say ("order {0}: Revisit/Repair Booked -> {1} ({2}), {3}" -f $p.order_no, $p.to_name, $p.why, $res) "Green"
    }
  } finally { Close-Db $ro }
  return $done
}

function Run-Once {
  $seen = Load-Seen
  $plan = Plan-Pass $seen
  Save-Seen $seen
  if ($Trace) { Log "seen saved" }
  if (-not $plan.Count) { return 0 }
  if ($dry) {
    foreach ($p in $plan) { Say ("WOULD put order {0} back to {1} ({2}), Phase 1 appointment {3}" -f $p.order_no, $p.to_name, $p.why, $p.appt) "Yellow" }
    return 0
  }
  return (Write-Plan $plan)
}

if ($NoRun) { return }
Log ("start " + $(if ($TestDatabase) { "TEST $TestDatabase" } else { "live" }) + $(if ($dry) { " (WhatIf)" } else { "" }))
do {
  try { [void](Run-Once) } catch { Log ("error: " + $_.Exception.Message); Say ("error: " + $_.Exception.Message) "Red"; if ($Once) { Stop-Process -Id $PID -Force } }
  if ($Once) { break }
  Start-Sleep -Seconds $Seconds
} while ($true)
# -Once (tests, dry runs): the work is done and logged. Access's driver can hang
# or crash powershell.exe as it shuts down, so this copy ends itself here.
Log "pass done"
Stop-Process -Id $PID -Force
