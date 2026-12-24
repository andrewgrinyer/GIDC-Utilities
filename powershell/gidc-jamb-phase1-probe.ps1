# =====================================================================
#  GIDC  ·  Phase 1 jamb install probe   (READ ONLY, 24 Dec 2026)
#
#  Andrew, 24 Dec: the office can only book a Phase 1 jamb install by
#  booking the whole install, which spoils the metrics. Before building a
#  "Phase 1 Jamb Install" booking, this answers:
#    1. def_AutoAppointments: which appointment types fill which Orders date
#       (TableName / FieldName), so we know a truck appointment with no
#       AutoApptID leaves Orders.InstallBookedDate alone.
#    2. Truck calendar appointments by type over the last 18 months.
#    3. How Phase 1 jamb installs are booked today: truck appointments whose
#       subject or note mentions jamb / phase / frame, and orders with more
#       than one install appointment on different days.
#
#  READ ONLY: Access opened with Mode=Read, nothing written, nothing sent.
#  Prints counts, ids, dates and keywords only: no names, addresses, prices.
# =====================================================================
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb", [int] $Months = 18)
$ErrorActionPreference = "Stop"
$inv = [Globalization.CultureInfo]::InvariantCulture
function Blank($v) { return ($null -eq $v -or $v -is [DBNull] -or "$v".Trim() -eq "") }
function Str($v) { if (Blank $v) { return "" }; return ([string]$v).Trim() }
function Lit($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }
function Day($v) { if (Blank $v) { return "" }; return ([datetime]$v).ToString("yyyy-MM-dd", $inv) }
$cn = New-Object -ComObject ADODB.Connection
$opened = $false
foreach ($ver in @("16.0", "12.0")) { if ($opened) { break }; try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true } catch { } }
if (-not $opened) { throw "Could not open $Database read only" }
function Rows($sql) {
  $out = New-Object System.Collections.Generic.List[object]
  $rs = $cn.Execute($sql)
  while (-not $rs.EOF) {
    $h = [ordered]@{}
    for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $h[$rs.Fields.Item($i).Name] = $rs.Fields.Item($i).Value }
    $out.Add($h); $rs.MoveNext()
  }
  $rs.Close(); return , $out
}
try {
  "== 1. def_AutoAppointments (every column)"
  foreach ($r in (Rows "select * from def_AutoAppointments")) { "   " + (($r.Keys | ForEach-Object { "$_=" + (Str $r[$_]) }) -join " | ") }

  "== Appointments columns"
  $rs = $cn.OpenSchema(4, @($null, $null, "Appointments", $null))
  $cols = @(); while (-not $rs.EOF) { $cols += $rs.Fields.Item("COLUMN_NAME").Value; $rs.MoveNext() }; $rs.Close()
  "   " + ($cols -join ", ")
  "== Orders date columns"
  $rs = $cn.OpenSchema(4, @($null, $null, "Orders", $null))
  $oc = @(); while (-not $rs.EOF) { $n = $rs.Fields.Item("COLUMN_NAME").Value; if ($n -match '(?i)date|install|revisit|phase|jamb') { $oc += $n }; $rs.MoveNext() }; $rs.Close()
  "   " + ($oc -join ", ")

  $from = (Get-Date).Date.AddMonths(-$Months); $to = (Get-Date).Date.AddDays(60)
  $appts = Rows "select a.ApptID, a.ApptTableName, a.ApptTableIDValue, a.AutoApptID, a.ApptSubject, a.ApptSubjectLineNote,
                        a.ApptDateTime, a.ApptCalendarName, a.ApptAction
                   from Appointments as a
                  where a.ApptCalendarTableName = 'def_Trucks' and a.ApptDateTime >= $(Lit $from) and a.ApptDateTime < $(Lit $to)"
  "== 2. truck appointments {0} to {1}: {2}" -f (Day $from), (Day $to), $appts.Count
  $appts | Group-Object { "auto=" + (Str $_["AutoApptID"]) + " calendar=" + (Str $_["ApptCalendarName"]) + " table=" + (Str $_["ApptTableName"]) } |
    Sort-Object Name | ForEach-Object { "   {0,5}  {1}" -f $_.Count, $_.Name }
  "   ApptAction values: " + (($appts | Group-Object { Str $_["ApptAction"] } | ForEach-Object { "'" + $_.Name + "'=" + $_.Count }) -join ", ")

  $ids = @($appts | Where-Object { (Str $_["ApptTableName"]) -eq "Orders" -and -not (Blank $_["ApptTableIDValue"]) } | ForEach-Object { [int]$_["ApptTableIDValue"] } | Sort-Object -Unique)
  $orders = @{}
  for ($i = 0; $i -lt $ids.Count; $i += 200) {
    $chunk = ($ids[$i..([Math]::Min($i + 199, $ids.Count - 1))]) -join ","
    foreach ($r in (Rows "select OrderID, OrderNo, InstallBookedDate, RevisitBookedDate, CompletedDate, OrderStatusID from Orders where OrderID in ($chunk)")) { $orders[[int]$r["OrderID"]] = $r }
  }

  "== 3a. truck appointments mentioning jamb / phase / frame / part 1"
  $re = '(?i)jamb|phase|frame|part\s*1|1st\s*visit|first\s*visit|pre\s*install'
  $hits = @($appts | Where-Object { ((Str $_["ApptSubject"]) + " " + (Str $_["ApptSubjectLineNote"])) -match $re })
  "   count: " + $hits.Count
  foreach ($a in ($hits | Sort-Object { [datetime]$_["ApptDateTime"] })) {
    $txt = (Str $a["ApptSubject"]) + " " + (Str $a["ApptSubjectLineNote"])
    $kw = @([regex]::Matches($txt, $re) | ForEach-Object { $_.Value.ToLower() } | Sort-Object -Unique) -join "/"
    $oid = if ((Str $a["ApptTableName"]) -eq "Orders") { [int](Str $a["ApptTableIDValue"]) } else { 0 }
    $o = if ($oid) { $orders[$oid] } else { $null }
    $others = if ($oid) { @($appts | Where-Object { (Str $_["ApptTableIDValue"]) -eq "$oid" -and $_["ApptID"] -ne $a["ApptID"] } | ForEach-Object { (Day $_["ApptDateTime"]) + " auto" + (Str $_["AutoApptID"]) }) -join ", " } else { "" }
    "   appt {0} {1} auto={2} {3} kw={4} order={5} installBooked={6} other truck appts: {7}" -f $a["ApptID"], (Day $a["ApptDateTime"]), (Str $a["AutoApptID"]), (Str $a["ApptCalendarName"]), $kw,
      $(if ($o) { Str $o["OrderNo"] } else { "-" }), $(if ($o) { Day $o["InstallBookedDate"] } else { "-" }), $others
  }

  "== 3b. orders with install appointments (auto 4) on 2+ different days"
  $multi = @($appts | Where-Object { (Str $_["AutoApptID"]) -eq "4" -and (Str $_["ApptTableName"]) -eq "Orders" } |
             Group-Object { Str $_["ApptTableIDValue"] } | Where-Object { @($_.Group | ForEach-Object { Day $_["ApptDateTime"] } | Sort-Object -Unique).Count -ge 2 })
  "   count: " + $multi.Count
  foreach ($g in ($multi | Select-Object -Last 40)) {
    $o = $orders[[int]$g.Name]
    $days = @($g.Group | Sort-Object { [datetime]$_["ApptDateTime"] } | ForEach-Object { (Day $_["ApptDateTime"]) + $(if (((Str $_["ApptSubject"]) + (Str $_["ApptSubjectLineNote"])) -match $re) { "*jamb" } else { "" }) + $(if ((Str $_["ApptAction"])) { "(" + (Str $_["ApptAction"]) + ")" } else { "" }) }) -join ", "
    "   order {0}: {1}  InstallBookedDate={2} Completed={3}" -f $(if ($o) { Str $o["OrderNo"] } else { $g.Name }), $days, $(if ($o) { Day $o["InstallBookedDate"] } else { "?" }), $(if ($o) { Day $o["CompletedDate"] } else { "?" })
  }

  "== 3c. truck appointments with NO AutoApptID linked to an order (last 40)"
  $none = @($appts | Where-Object { (Blank $_["AutoApptID"]) -and (Str $_["ApptTableName"]) -eq "Orders" })
  "   count: " + $none.Count
  foreach ($a in ($none | Sort-Object { [datetime]$_["ApptDateTime"] } | Select-Object -Last 40)) {
    $o = $orders[[int](Str $a["ApptTableIDValue"])]
    "   appt {0} {1} {2} order={3} installBooked={4} sameDay={5}" -f $a["ApptID"], (Day $a["ApptDateTime"]), (Str $a["ApptCalendarName"]),
      $(if ($o) { Str $o["OrderNo"] } else { "?" }), $(if ($o) { Day $o["InstallBookedDate"] } else { "?" }), $(if ($o) { (Day $o["InstallBookedDate"]) -eq (Day $a["ApptDateTime"]) } else { "?" })
  }
  "== 3d. truck appointments not linked to any order: " + @($appts | Where-Object { (Str $_["ApptTableName"]) -ne "Orders" }).Count
} finally { $cn.Close() }
""
"Read only. Nothing was changed or sent."
