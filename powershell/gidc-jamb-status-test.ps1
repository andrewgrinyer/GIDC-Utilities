# =====================================================================
#  GIDC  ·  Phase 1 jamb status: proof on a COPY of the TEST Access (24 Dec 2026)
#  Copies "Grinyer_be TEST.accdb" to a scratch folder on this server's disk,
#  sets up five orders in the COPY, runs gidc-jamb-status.ps1 on the copy and
#  checks what it did. The live database and the TEST database are never
#  written; the copy is deleted at the end. Prints order numbers only.
#    A  seen at a status, booked Phase 1 (marker)     -> back to that status
#    B  Revisit without the marker (a real revisit)   -> stays 12
#    C  marker but the install is booked              -> stays 12
#    D  never seen, marker                            -> worked out from doors
#    E  marker and a real revisit later too           -> stays 12
#  and every other order's status is unchanged.
# =====================================================================
param([string] $TestDb = "D:\ServerFolders\GIDC Database\TEST\Grinyer_be TEST.accdb")
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
Get-ChildItem "C:\GIDC\jamb-status" -Directory -Filter "proof-*" -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }   # a run cut off earlier
$work = "C:\GIDC\jamb-status\proof-" + (Get-Date -Format "yyyyMMddHHmmss")
New-Item -ItemType Directory -Path $work -Force | Out-Null
$copy = Join-Path $work "Grinyer_be COPY.accdb"
Remove-Item -LiteralPath "C:\GIDC\jamb-status\proof-steps.log" -ErrorAction SilentlyContinue
Copy-Item -LiteralPath $TestDb -Destination $copy
Write-Host "copy made: $copy"
$writer = Join-Path $PSScriptRoot "gidc-jamb-status.ps1"
$steps = "C:\GIDC\jamb-status\proof-steps.log"
function Step($m) { $l = (Get-Date).ToString("HH:mm:ss") + "  " + $m; Write-Host $l; Add-Content -LiteralPath $steps -Value $l }
# the writer runs in its own PowerShell with a 3 minute limit, so nothing can hang this run
function Writer([string[]] $more) {
  $out = Join-Path $work ("writer-" + (Get-Date -Format "HHmmssfff") + ".txt")
  $a = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$writer`"", "-TestDatabase", "`"$copy`"", "-WorkDir", "`"$work`"", "-Once") + $more
  $p = Start-Process -FilePath "powershell.exe" -ArgumentList $a -PassThru -NoNewWindow -RedirectStandardOutput $out -RedirectStandardError "$out.err"
  if (-not $p.WaitForExit(180000)) { try { $p.Kill() } catch { }; Step "writer did not finish in 3 minutes, stopped"; throw "writer hung" }
  Step "writer finished"
  foreach ($f in $out, "$out.err") { if (Test-Path $f) { Get-Content $f | ForEach-Object { Step ("   " + $_) } } }
}
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy HH:mm", $inv) + "#" }
function Open-W { $c = New-Object -ComObject ADODB.Connection; foreach ($v in "16.0","12.0") { try { $c.Open("Provider=Microsoft.ACE.OLEDB.$v;Data Source=$copy"); return $c } catch { } }; throw "cannot open copy" }
function Rows($cn, $sql) { $o = New-Object System.Collections.Generic.List[object]; $rs = $cn.Execute($sql)
  while (-not $rs.EOF) { $h = @{}; for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }; $o.Add($h); $rs.MoveNext() }; $rs.Close(); return , $o }
function Statuses { $cn = Open-W; try { $h = @{}; foreach ($r in (Rows $cn "select OrderID, OrderStatusID from Orders")) { $h[[int]$r["OrderID"]] = "$($r["OrderStatusID"])" }; return $h } finally { $cn.Close() } }
function Appt($cn, $oid, $day, $note) {
  [void]$cn.Execute("insert into Appointments (ApptTableName, ApptTableIDName, ApptTableIDValue, AutoApptID, ApptSubject, ApptSubjectLineNote, ApptDateTime, ApptDuration, ApptCalendarTableName, ApptCalendarTableIDName, ApptCalendarName, ApptAction, DateTimeCreated, CreatedBy)
                     values ('Orders', 'OrderID', $oid, 5, 'PROOF revisit', '$note', $(Lit $day), 60, 'def_Trucks', 'TruckID', 'GMC Cube Van', 'ADD', Now(), 1)")
}
try {
  Step "opening the copy"
  $cn = Open-W
  Step "copy open"
  try {
    # any five orders the program looks at (sold in the last 18 months), put at In Production in the COPY
    $pick = Rows $cn "select top 5 OrderID, OrderNo from Orders where SalesDate >= DateAdd('m', -17, Date()) and OrderStatusID is not null and OrderStatusID not in (10, 13) order by OrderID desc"
    if ($pick.Count -lt 5) { $pick = Rows $cn "select top 5 OrderID, OrderNo from Orders where SalesDate >= DateAdd('m', -17, Date()) order by OrderID desc" }
    if ($pick.Count -lt 5) { throw "need 5 orders sold in the last 17 months in the copy, found $($pick.Count)" }
    foreach ($p in $pick) { [void]$cn.Execute("update Orders set OrderStatusID = 6 where OrderID = $([int]$p["OrderID"])") }
    $ids = @($pick | ForEach-Object { [int]$_["OrderID"] })
    Step ("orders used (in the COPY): " + (($pick | ForEach-Object { $_["OrderNo"] }) -join ", "))
    # every one In Production with no install date to start; D is set to 12 before the first pass so it is never seen
    foreach ($i in $ids) { [void]$cn.Execute("update Orders set InstallBookedDate = Null, RevisitBookedDate = Null where OrderID = $i") }
    [void]$cn.Execute("update Orders set OrderStatusID = 12, RevisitBookedDate = $(Lit (Get-Date).Date.AddDays(3)) where OrderID = $($ids[3])")
    Appt $cn $ids[3] (Get-Date).Date.AddDays(3).AddHours(8) '[Phase 1 Jambs] proof D'
  } finally { $cn.Close() }

  Step "pass 1 (seeds what each order was)"
  Writer @("-WhatIf")
  Step "reading statuses"; $before = Statuses; Step "booking in the copy"

  # the office books: Access puts each at 12 with a revisit date
  $cn = Open-W
  try {
    $day = (Get-Date).Date.AddDays(2)
    foreach ($k in 0, 1, 2, 4) { [void]$cn.Execute("update Orders set OrderStatusID = 12, RevisitBookedDate = $(Lit $day) where OrderID = $($ids[$k])") }
    Appt $cn $ids[0] $day.AddHours(8) '[Phase 1 Jambs] 6 openings'
    Appt $cn $ids[1] $day.AddHours(8) 'revisit hinge'
    Appt $cn $ids[2] $day.AddHours(8) '[phase 1 jambs]'
    [void]$cn.Execute("update Orders set InstallBookedDate = $(Lit $day.AddDays(20)) where OrderID = $($ids[2])")
    Appt $cn $ids[4] $day.AddHours(8) '[Phase 1 Jambs]'
    Appt $cn $ids[4] $day.AddDays(5).AddHours(8) 'repair'
  } finally { $cn.Close() }
  $booked = Statuses

  Step "pass 2 (writes the copy)"
  Writer @()
  $after = Statuses
  Step "pass 3 (nothing more to do)"
  Writer @()
  $again = Statuses

  $fail = 0
  function Check($name, $ok) { if ($ok) { "PASS $name" } else { "FAIL $name"; $script:fail++ } }
  Check "A back to In Production" ($after[$ids[0]] -eq "6")
  Check "B real revisit stays 12" ($after[$ids[1]] -eq "12")
  Check "C install booked stays 12" ($after[$ids[2]] -eq "12")
  Check "D never seen, worked out (4, 5 or 6)" (@("4", "5", "6") -contains $after[$ids[3]])
  Check "E real revisit later stays 12" ($after[$ids[4]] -eq "12")
  $other = @($booked.Keys | Where-Object { $ids -notcontains $_ -and $booked[$_] -ne $after[$_] }).Count
  Check "no other order changed ($other)" ($other -eq 0)
  $moved = @($after.Keys | Where-Object { $after[$_] -ne $again[$_] }).Count
  Check "pass 3 changed nothing ($moved)" ($moved -eq 0)
  "D was put at status " + $after[$ids[3]]
  if (Test-Path (Join-Path $work "access-writes.csv")) { "-- change log"; Get-Content (Join-Path $work "access-writes.csv") }
  if ($fail) { "SOME FAILED: $fail"; $script:bad = $true } else { "ALL PASSED" }
} finally {
  Start-Sleep -Seconds 2
  Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
  "copy deleted. Live and TEST Access were not written."
}
if ($script:bad) { exit 1 } else { exit 0 }
