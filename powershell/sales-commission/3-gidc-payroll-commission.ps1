# =====================================================================
#  GIDC  .  payroll commissions for a date range
#
#  Andrew, 30 November: a tool to pull the payroll commissions,
#  searchable by date range.
#
#  It runs the same commission query the Access summary uses, for the
#  dates you pick, and saves the result as a spreadsheet (CSV, opens in
#  Excel) in C:\GIDC\sales-commission\output, plus a second sheet with
#  one total line per salesperson when it can tell which column is the
#  salesperson and which is the commission.
#
#  The finder (1-gidc-commission-find.ps1) must have run once first. It
#  saves which front end file and which queries to use. The first time
#  this runs it asks which query is the payroll one (and, if the query
#  does not ask for dates itself, which date column decides the pay
#  period) and remembers the answers in settings.json.
#
#  Read only. It copies the front end to C:\GIDC\sales-commission\work
#  and runs the query on the copy. Nothing in Access is changed.
#
#      powershell -ExecutionPolicy Bypass -File .\3-gidc-payroll-commission.ps1
#      powershell -ExecutionPolicy Bypass -File .\3-gidc-payroll-commission.ps1 -From 2026-11-01 -To 2026-11-15
#      add -Reset to choose the query and date column again
# =====================================================================

[CmdletBinding()]
param(
  [string] $WorkRoot = "C:\GIDC\sales-commission",
  [string] $From,
  [string] $To,
  [switch] $Reset,
  [switch] $NoOpen
)

$ErrorActionPreference = "Continue"
$inv = [Globalization.CultureInfo]::InvariantCulture
$bits = if ([Environment]::Is64BitProcess) { "64 bit" } else { "32 bit" }
function Say($t, $c = "Gray") { Write-Host $t -ForegroundColor $c }
function Stop-Here($t, $code = 1) { Say $t "Red"; exit $code }

$setPath = Join-Path $WorkRoot "settings.json"
if (-not (Test-Path -LiteralPath $setPath)) { Stop-Here "Run 2-RUN-COMMISSION-FIND.bat first. It finds the Access file this needs." }
$set = Get-Content -LiteralPath $setPath -Raw | ConvertFrom-Json
if (-not $set.frontEnd -or -not (Test-Path -LiteralPath $set.frontEnd)) { Stop-Here ("Cannot see the Access file the finder chose: " + $set.frontEnd) }
function Prop($name) { if ($set.PSObject.Properties[$name]) { return $set.$name } else { return $null } }
function SetProp($name, $value) { if ($set.PSObject.Properties[$name]) { $set.$name = $value } else { $set | Add-Member -NotePropertyName $name -NotePropertyValue $value } }
if ($Reset) { SetProp "payrollQuery" ""; SetProp "dateColumn" "" }

# ---- open a fresh copy of the front end --------------------------------
$work = Join-Path $WorkRoot "work"
New-Item -ItemType Directory -Force -Path $work | Out-Null
$copy = Join-Path $work ("payroll-" + [IO.Path]::GetFileName($set.frontEnd))
try { Copy-Item -LiteralPath $set.frontEnd -Destination $copy -Force -ErrorAction Stop } catch { Stop-Here ("Could not copy the Access file: " + $_.Exception.Message) }
$dbe = $null
foreach ($p in @("DAO.DBEngine.120", "DAO.DBEngine.140", "DAO.DBEngine.160")) { try { $dbe = New-Object -ComObject $p; break } catch { } }
if (-not $dbe) { Say ("No Access engine in " + $bits + " PowerShell.") "Yellow"; exit 3 }
try { $db = $dbe.OpenDatabase($copy, $false, $true) } catch { Stop-Here ("Could not open the copy: " + $_.Exception.Message) }

# ---- which query ----------------------------------------------------------
$qname = Prop "payrollQuery"
if (-not $qname) {
  $cands = @($set.candidates)
  if (-not $cands.Count) { Stop-Here "The finder found no commission query to run. Send me its result file." }
  if ($cands.Count -eq 1) { $qname = $cands[0] }
  else {
    Say ""; Say "Which query is the commission summary payroll is paid from?" "Cyan"
    for ($i = 0; $i -lt $cands.Count; $i++) { Say ("  {0}. {1}" -f ($i + 1), $cands[$i]) }
    do { $a = Read-Host "Type its number" } until ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $cands.Count)
    $qname = $cands[[int]$a - 1]
  }
  SetProp "payrollQuery" $qname
}
$qd = $null
foreach ($q in $db.QueryDefs) { if ($q.Name -eq $qname) { $qd = $q } }
if (-not $qd) { Stop-Here ("The query [" + $qname + "] is no longer in the Access file. Run with -Reset.") }

function Param-Side($name, $type, $gotStart) {
  $leaf = ($name -split '!')[-1]
  if ($leaf -match '(?i)(start|from|begin|first|low|min)') { return "start" }
  if ($leaf -match '(?i)(end|\bto\b|to\]?$|thru|through|last|high|max)') { return "end" }
  if ($type -eq 8) { if ($gotStart) { return "end" } else { return "start" } }
  return ""
}

# does the query take the dates itself?
$probe = $db.CreateQueryDef("", ("SELECT * FROM [" + $qname + "]"))
$dateParams = 0; $g = $false
for ($i = 0; $i -lt $probe.Parameters.Count; $i++) { $s = Param-Side $probe.Parameters.Item($i).Name $probe.Parameters.Item($i).Type $g; if ($s) { $dateParams++; if ($s -eq "start") { $g = $true } } }

$dcol = Prop "dateColumn"
if ($dateParams -lt 2 -and -not $dcol) {
  $dates = @(); foreach ($f in $qd.Fields) { if ([int]$f.Type -eq 8) { $dates += $f.Name } }
  if (-not $dates.Count) { Stop-Here ("[" + $qname + "] has no date column and does not ask for dates, so it cannot be cut by date. Send me the finder result.") }
  Say ""; Say "Which date decides the pay period?" "Cyan"
  for ($i = 0; $i -lt $dates.Count; $i++) { Say ("  {0}. {1}" -f ($i + 1), $dates[$i]) }
  do { $a = Read-Host "Type its number" } until ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $dates.Count)
  $dcol = $dates[[int]$a - 1]
  SetProp "dateColumn" $dcol
}
try { ($set | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $setPath -Encoding UTF8 } catch { }

# ---- dates ----------------------------------------------------------------
function Read-Day($s) {
  foreach ($fmt in @("yyyy-MM-dd", "yyyy/MM/dd", "MM/dd/yyyy", "M/d/yyyy", "dd/MM/yyyy", "yyyyMMdd")) {
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact($s, $fmt, $inv, [Globalization.DateTimeStyles]::None, [ref]$d)) { return $d.Date }
  }
  return $null
}
$start = $null; $end = $null
if ($From) { $start = Read-Day $From }
if ($To) { $end = Read-Day $To }
if (-not $start -or -not $end) {
  try {
    Add-Type -AssemblyName System.Windows.Forms | Out-Null
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "Payroll commissions"; $f.Width = 380; $f.Height = 210; $f.StartPosition = "CenterScreen"; $f.TopMost = $true
    $f.FormBorderStyle = "FixedDialog"; $f.MaximizeBox = $false
    $l1 = New-Object System.Windows.Forms.Label; $l1.Text = "From"; $l1.Left = 20; $l1.Top = 25; $l1.Width = 60
    $l2 = New-Object System.Windows.Forms.Label; $l2.Text = "To"; $l2.Left = 20; $l2.Top = 65; $l2.Width = 60
    $d1 = New-Object System.Windows.Forms.DateTimePicker; $d1.Left = 90; $d1.Top = 20; $d1.Width = 240; $d1.Format = "Long"
    $d2 = New-Object System.Windows.Forms.DateTimePicker; $d2.Left = 90; $d2.Top = 60; $d2.Width = 240; $d2.Format = "Long"
    $t = (Get-Date).Date
    $d1.Value = (Get-Date -Year $t.Year -Month $t.Month -Day 1).Date.AddMonths(-1)
    $d2.Value = (Get-Date -Year $t.Year -Month $t.Month -Day 1).Date.AddDays(-1)
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = "Pull commissions"; $ok.Left = 90; $ok.Top = 110; $ok.Width = 150
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK; $f.AcceptButton = $ok
    $f.Controls.AddRange(@($l1, $l2, $d1, $d2, $ok))
    if ($f.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { Stop-Here "Cancelled." 0 }
    $start = $d1.Value.Date; $end = $d2.Value.Date
  } catch {
    do { $start = Read-Day (Read-Host "From date, like 2026-11-01") } until ($start)
    do { $end = Read-Day (Read-Host "To date, like 2026-11-30") } until ($end)
  }
}
if ($end -lt $start) { $x = $start; $start = $end; $end = $x }
Say ("Commissions from {0} to {1}, both days included, from [{2}]" -f $start.ToString("yyyy-MM-dd"), $end.ToString("yyyy-MM-dd"), $qname) "Cyan"

# ---- run it ---------------------------------------------------------------
function AccDate($d) { return "#" + $d.ToString("MM/dd/yyyy", $inv) + "#" }
$sql = "SELECT * FROM [" + $qname + "]"
if ($dateParams -lt 2) { $sql += (" WHERE [" + $dcol + "] >= " + (AccDate $start) + " AND [" + $dcol + "] < " + (AccDate $end.AddDays(1))) }
$run = $db.CreateQueryDef("", $sql)
$g = $false
for ($i = 0; $i -lt $run.Parameters.Count; $i++) {
  $p = $run.Parameters.Item($i)
  $s = Param-Side $p.Name $p.Type $g
  if ($s -eq "start") { $p.Value = $start; $g = $true; Say ("  " + $p.Name + " = " + $start.ToString("yyyy-MM-dd")) }
  elseif ($s -eq "end") { $p.Value = $end; Say ("  " + $p.Name + " = " + $end.ToString("yyyy-MM-dd")) }
  else { $v = Read-Host ("Value for " + $p.Name + " (Enter for none)"); if ($v) { $p.Value = $v } }
}
try { $rs = $run.OpenRecordset(4) } catch { Stop-Here ("The query would not run: " + $_.Exception.Message) }

$cols = @(); for ($i = 0; $i -lt $rs.Fields.Count; $i++) { $cols += [pscustomobject]@{ N = $rs.Fields.Item($i).Name; T = [int]$rs.Fields.Item($i).Type } }
$NUM = @(2, 3, 4, 5, 6, 7, 16, 19, 20)
$rows = New-Object System.Collections.Generic.List[object]
while (-not $rs.EOF) {
  $o = [ordered]@{}
  for ($i = 0; $i -lt $cols.Count; $i++) {
    $v = $rs.Fields.Item($i).Value
    if ($null -eq $v -or $v -is [DBNull]) { $v = "" }
    elseif ($v -is [datetime]) { $v = $v.ToString("yyyy-MM-dd") }
    $o[$cols[$i].N] = $v
  }
  $rows.Add([pscustomobject]$o); $rs.MoveNext()
}
$rs.Close(); $db.Close()

$out = Join-Path $WorkRoot "output"
New-Item -ItemType Directory -Force -Path $out | Out-Null
$stem = "payroll-commission-{0}-to-{1}" -f $start.ToString("yyyy-MM-dd"), $end.ToString("yyyy-MM-dd")
$file = Join-Path $out ($stem + ".csv")
if ($rows.Count) { $rows | Export-Csv -LiteralPath $file -NoTypeInformation -Encoding UTF8 }
else { ('"' + (($cols | ForEach-Object { $_.N }) -join '","') + '"') | Set-Content -LiteralPath $file -Encoding UTF8 }
Say ("{0} lines saved to {1}" -f $rows.Count, $file) "Green"

# ---- one line per salesperson -------------------------------------------
$repCol = @($cols | Where-Object { $NUM -notcontains $_.T -and $_.N -match '(?i)(sales\s*(rep|person|associate|assoc)|rep\b|^rep|employee|associate|salesman|designer|consultant)' } | Select-Object -First 1)
$moneyCols = @($cols | Where-Object { $NUM -contains $_.T -and $_.N -match $('(?i)(commis|comm[^eu]|comm$|payroll|bonus|spiff|incentive|override)') })
if ($repCol.Count -and $moneyCols.Count -and $rows.Count) {
  $sum = foreach ($grp in ($rows | Group-Object { [string]$_.($repCol[0].N) } | Sort-Object Name)) {
    $o = [ordered]@{ ($repCol[0].N) = $grp.Name; "Lines" = $grp.Count }
    foreach ($m in $moneyCols) { $tot = 0.0; foreach ($r in $grp.Group) { try { if ($r.($m.N) -ne "") { $tot += [double]$r.($m.N) } } catch { } }; $o[$m.N] = [math]::Round($tot, 2) }
    [pscustomobject]$o
  }
  $sfile = Join-Path $out ($stem + "-totals.csv")
  $sum | Export-Csv -LiteralPath $sfile -NoTypeInformation -Encoding UTF8
  Say ("Totals by {0} saved to {1}" -f $repCol[0].N, $sfile) "Green"
  if (-not $NoOpen) { try { Start-Process $sfile } catch { } }
}
if (-not $NoOpen) { try { Start-Process $file } catch { } }
exit 0
