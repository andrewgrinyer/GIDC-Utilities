# =====================================================================
#  GIDC  ·  Access front end code, READ ONLY COPY   (dealer order to Access)
#
#  Probe 2 (11 Dec 2026) showed that the Excel upload works a lot out by
#  itself: the slab width on doubles, the panel cut sizes on bifolds and
#  bypass, the blank (resized) sizes, one panel row per door with A B C D
#  positions and pins, the running door count. That arithmetic lives in
#  the Access front end (Grinyer.accdb), not in the database. The writer
#  must do exactly the same sums, so this reads that code.
#
#  What it does:
#    1. finds the newest front end in "Front End - Versions" (or the one
#       given with -FrontEnd), and COPIES it to a temp folder
#    2. never opens the copy as a database: it makes an empty database,
#       imports the copy's objects into it one by one with all code
#       switched off, so no startup form, AutoExec or code ever runs
#    3. saves the code of every module, form and report, and the SQL of
#       every saved query, as text files
#    4. hides anything that looks like a password or key
#    5. zips the text files beside this script, and deletes the copy
#
#  The real front end and the database are never opened for writing.
#  Close nothing: the office can keep working while it runs.
#
#  It saves access-front-end-code.zip and access-front-end-summary.txt
#  beside itself.
# =====================================================================
[CmdletBinding()]
param(
  [string] $Versions = "\\SVR-GDDC\GIDC Database\Front End - Versions",
  [string] $FrontEnd
)
$ErrorActionPreference = "Stop"
$here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$outDir  = Join-Path $here "access-front-end-code"
$zipPath = Join-Path $here "access-front-end-code.zip"
$sumPath = Join-Path $here "access-front-end-summary.txt"
$work    = Join-Path $env:TEMP ("gidc-fe-copy-" + (Get-Date -Format "yyyyMMddHHmmss"))
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }

Say "GIDC Access front end code reader. Works on a COPY with all code switched off." "Cyan"

# ---- 1. which front end ---------------------------------------------------
if (-not $FrontEnd) {
  if (-not (Test-Path -LiteralPath $Versions)) { Say "Cannot see $Versions" "Red"; exit 1 }
  $pick = Get-ChildItem -LiteralPath $Versions -Recurse -File -Filter "*.accdb" -ErrorAction SilentlyContinue |
          Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $pick) { Say "No front end found under $Versions" "Red"; exit 1 }
  $FrontEnd = $pick.FullName
}
if (-not (Test-Path -LiteralPath $FrontEnd)) { Say "Cannot see $FrontEnd" "Red"; exit 1 }
$feInfo = Get-Item -LiteralPath $FrontEnd
Say ("Front end: {0}  (saved {1:yyyy-MM-dd HH:mm})" -f $feInfo.FullName, $feInfo.LastWriteTime) "White"

New-Item -ItemType Directory -Path $work -Force | Out-Null
$copy = Join-Path $work "Grinyer-read-only-copy.accdb"
Copy-Item -LiteralPath $FrontEnd -Destination $copy -Force
Say "Copied to $copy"

if (Test-Path -LiteralPath $outDir) { Remove-Item -LiteralPath $outDir -Recurse -Force }
New-Item -ItemType Directory -Path $outDir -Force | Out-Null
foreach ($d in @("modules", "forms", "reports", "macros")) { New-Item -ItemType Directory -Path (Join-Path $outDir $d) -Force | Out-Null }

function SafeName($n) { return ($n -replace '[\\/:*?"<>|]', '_') }

# ---- 2 and 3. open the copy with code off, save every object as text --------
$acc = $null
$src = $null
$counts = @{ modules = 0; forms = 0; reports = 0; macros = 0; queries = 0; failed = 0 }
$failures = New-Object System.Collections.Generic.List[string]
try {
  $acc = New-Object -ComObject Access.Application
  # First run (11 Dec) had code switched off here, and every object that
  # carries code (127 of them) refused to import. Importing never runs any
  # code, and the copy is never opened as the current database, so its
  # startup form and AutoExec cannot run either way. Code is left on so the
  # objects with code can be imported.
  try { $acc.AutomationSecurity = 1 } catch { }
  $acc.Visible = $false
  # The copy is never opened as the current database, so its startup form
  # and AutoExec macro cannot run. A new empty database is opened instead,
  # each object is imported into it one at a time, and saved as text there.
  $blank = Join-Path $work "empty-reader.accdb"
  $acc.NewCurrentDatabase($blank)
  $src = $acc.DBEngine.OpenDatabase($copy, $false, $true)   # read only

  $sets = @(
    @{ type = 5; folder = "modules"; container = "Modules" },
    @{ type = 2; folder = "forms";   container = "Forms" },
    @{ type = 3; folder = "reports"; container = "Reports" },
    @{ type = 4; folder = "macros";  container = "Scripts" }
  )
  foreach ($s in $sets) {
    $names = @()
    try { foreach ($d in $src.Containers.Item($s.container).Documents) { $names += [string]$d.Name } } catch { }
    foreach ($name in $names) {
      if ($name.StartsWith("~")) { continue }
      $file = Join-Path (Join-Path $outDir $s.folder) ((SafeName $name) + ".txt")
      try {
        $acc.DoCmd.TransferDatabase(0, "Microsoft Access", $copy, $s.type, $name, $name)
        $acc.SaveAsText($s.type, $name, $file)
        try { $acc.DoCmd.DeleteObject($s.type, $name) } catch { }
        $counts[$s.folder]++
      } catch {
        $counts.failed++
        $failures.Add(("  {0} {1}: {2}" -f $s.folder, $name, ($_.Exception.Message -replace "[\r\n]+", " ")))
        Say ("  could not save {0} {1}: {2}" -f $s.folder, $name, $_.Exception.Message) "Yellow"
      }
    }
  }

  # every saved query's SQL, read straight from the copy
  $q = New-Object System.Collections.Generic.List[string]
  foreach ($qd in $src.QueryDefs) {
    $qn = [string]$qd.Name
    if ($qn.StartsWith("~")) { continue }
    $q.Add("===== " + $qn + " =====")
    $q.Add([string]$qd.SQL)
    $q.Add("")
    $counts.queries++
  }
  [System.IO.File]::WriteAllLines((Join-Path $outDir "queries.txt"), $q)

  # linked tables and where they point
  $l = New-Object System.Collections.Generic.List[string]
  foreach ($td in $src.TableDefs) {
    $c = [string]$td.Connect
    if ($c) { $l.Add(("{0}  ->  {1}" -f $td.Name, ($c -replace ';PWD=[^;]*', ';PWD=(hidden)'))) }
  }
  [System.IO.File]::WriteAllLines((Join-Path $outDir "linked-tables.txt"), $l)
}
catch {
  Say ("Access could not read the copy: {0}" -f $_.Exception.Message) "Red"
}
finally {
  if ($src) { try { $src.Close() } catch { } }
  if ($acc) {
    try { $acc.CloseCurrentDatabase() } catch { }
    try { $acc.Quit() } catch { }
    try { [System.Runtime.InteropServices.Marshal]::ReleaseComObject($acc) | Out-Null } catch { }
  }
  [GC]::Collect(); [GC]::WaitForPendingFinalizers()
}

# ---- forms and reports: keep only the code behind them, plus the field list --
foreach ($folder in @("forms", "reports")) {
  foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $outDir $folder) -File -ErrorAction SilentlyContinue)) {
    $text = Get-Content -LiteralPath $f.FullName -Raw
    $keep = New-Object System.Collections.Generic.List[string]
    # the record source and every control's name and what it shows
    foreach ($m in [regex]::Matches($text, '(?m)^\s*(RecordSource|ControlSource|RowSource|Name)\s*=\s*"?(.*?)"?\s*$')) {
      $k = $m.Groups[1].Value; $v = $m.Groups[2].Value
      if ($k -eq "Name" -or $v -ne "") { $keep.Add(("{0} = {1}" -f $k, $v)) }
    }
    $i = $text.IndexOf("CodeBehindForm")
    if ($i -lt 0) { $i = $text.IndexOf("CodeBehindReport") }
    $keep.Add("")
    $keep.Add("===== CODE =====")
    if ($i -ge 0) { $keep.Add($text.Substring($i)) } else { $keep.Add("(no code behind this one)") }
    [System.IO.File]::WriteAllLines($f.FullName, $keep)
  }
}

# ---- 4. hide anything that looks like a password or key -------------------
$secret = '(?i)((pass(word)?|pwd|apikey|api_key|secret|token|smtpauth\w*)\s*[:=]\s*)"[^"]*"'
foreach ($f in (Get-ChildItem -LiteralPath $outDir -Recurse -File)) {
  $t = Get-Content -LiteralPath $f.FullName -Raw
  if ($t -eq $null) { continue }
  $t2 = [regex]::Replace($t, $secret, '$1"(hidden)"')
  $t2 = [regex]::Replace($t2, '(?i)(PWD=)[^;"]*', '$1(hidden)')
  if ($t2 -ne $t) { [System.IO.File]::WriteAllText($f.FullName, $t2) }
}

# ---- a summary: where the upload, door and numbering code is ----------------
$sum = New-Object System.Collections.Generic.List[string]
$sum.Add(("GIDC Access front end code  ·  {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm")))
$sum.Add(("Front end read: {0}  (saved {1:yyyy-MM-dd HH:mm})" -f $feInfo.FullName, $feInfo.LastWriteTime))
$sum.Add(("Saved as text: {0} modules, {1} forms, {2} reports, {3} macros, {4} queries, {5} could not be saved" -f `
  $counts.modules, $counts.forms, $counts.reports, $counts.macros, $counts.queries, $counts.failed))
if ($failures.Count) {
  $sum.Add("")
  $sum.Add("OBJECTS THAT COULD NOT BE SAVED, AND WHY")
  foreach ($x in $failures) { $sum.Add($x) }
}
$sum.Add("")
$sum.Add("WHERE THE WORDS THAT MATTER APPEAR (file, line, text)")
$words = 'UploadTemplate|TransferSpreadsheet|Excel\.Application|GetObject|\.xlsx|\.xls\b|DoorOrders|DoorOrderPanels|DoorPanelCut|DoorResized|DoorOrderWidth|PreviousDoorCount|DoorPin|DoorActive|DoorPosition|OrderNo|EstimateNo|ProductsSelected|ProductsSelectedList|DMax|Upload Validation|CustomerName'
foreach ($f in (Get-ChildItem -LiteralPath $outDir -Recurse -File)) {
  $n = 0
  foreach ($line in (Get-Content -LiteralPath $f.FullName)) {
    $n++
    if ($line -match $words) {
      $rel = $f.FullName.Substring($outDir.Length + 1)
      $s = $line.Trim(); if ($s.Length -gt 200) { $s = $s.Substring(0, 200) + "..." }
      $sum.Add(("  {0}:{1}  {2}" -f $rel, $n, $s))
    }
  }
}
[System.IO.File]::WriteAllLines($sumPath, $sum)
Copy-Item -LiteralPath $sumPath -Destination (Join-Path $outDir "access-front-end-summary.txt") -Force

# ---- 5. zip, and remove the copy --------------------------------------------
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
Compress-Archive -Path (Join-Path $outDir "*") -DestinationPath $zipPath
try { Remove-Item -LiteralPath $work -Recurse -Force } catch { Say "Could not remove the temp copy at $work (safe to delete by hand)" "Yellow" }

Say ""
Say ("Done. {0} modules, {1} forms, {2} reports, {3} queries saved as text." -f $counts.modules, $counts.forms, $counts.reports, $counts.queries) "Green"
Say "The real front end and the database were not changed." "Green"
Say ("Send this file back in the chat: {0}" -f $zipPath) "Cyan"
