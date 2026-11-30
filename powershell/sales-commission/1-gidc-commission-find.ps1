# =====================================================================
#  GIDC  .  sales commission: find how Access builds the summary
#
#  Andrew, 30 November: evaluate the sales commission summary that
#  Access builds, then a tool to pull payroll commissions by date range.
#
#  The back end (Grinyer_be.accdb) only holds tables. The commission
#  summary itself (its queries, the report and any code behind it) lives
#  in the front end file people open. Nothing in our repo has that yet,
#  so this finds it and writes out exactly how it works.
#
#  WHAT THIS DOES
#
#  1. Lists every column in the back end whose name reads as commission,
#     payroll, bonus or similar, with how many rows hold a value.
#  2. Finds the Access front end files (the share, C:\GIDC, desktops and
#     documents, every shared folder on this machine). It COPIES each one
#     into C:\GIDC\sales-commission\work and works only on the copy. The
#     real files are never opened.
#  3. From each copy: every query whose name or SQL mentions commission,
#     with its full SQL and every query it is built on.
#  4. If Access is installed here: exports the reports, forms, macros and
#     code modules of the copy as text, with VBA switched off, and writes
#     out the ones that mention commission or use a commission query.
#  5. Runs each commission SELECT query on the copy for last month and
#     reports its shape only: columns, row count, blanks, negatives and
#     repeated rows. No name, no dollar figure.
#  6. Saves what it found to C:\GIDC\sales-commission\settings.json so
#     the payroll tool knows which file and queries to use.
#
#  Read only. The back end is opened Mode=Read. Front ends are copied
#  first and only the copy is opened. Nothing is sent anywhere.
#
#      powershell -ExecutionPolicy Bypass -File .\1-gidc-commission-find.ps1
#
#  Saves gidc-commission-find-result.txt beside itself (or -OutFile).
#  Exit code 3 means no Access engine in this bitness; the .bat then
#  retries in 32 bit PowerShell.
# =====================================================================

[CmdletBinding()]
param(
  [string]   $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb",
  [string]   $WorkRoot = "C:\GIDC\sales-commission",
  [string[]] $FrontEnd = @(),
  [string]   $OutFile,
  [int]      $MaxFrontEnds = 4,
  [switch]   $NoAccessApp
)

$ErrorActionPreference = "Continue"
if (-not $OutFile) {
  $here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
  $OutFile = Join-Path $here "gidc-commission-find-result.txt"
}

$script:lines = New-Object System.Collections.Generic.List[string]
function Out2($text = "", $colour = "Gray") { Write-Host $text -ForegroundColor $colour; $script:lines.Add([string]$text) }
function Head($text) { Out2 ""; Out2 ("==== " + $text + " ====") "Cyan" }
function Save { try { $script:lines | Set-Content -LiteralPath $OutFile -Encoding UTF8 } catch { Write-Host ("Could not save: " + $_.Exception.Message) -ForegroundColor Red } }

# what counts as commission related, in a name, SQL or code
$PAT = '(?i)(commis|comm[^eu]|comm$|payroll|bonus|spiff|incentive|override)'
# columns never printed as values (shape only, ever)
$inv = [Globalization.CultureInfo]::InvariantCulture
$bits = if ([Environment]::Is64BitProcess) { "64 bit" } else { "32 bit" }

Out2 ("GIDC sales commission finder, {0}, {1} PowerShell" -f (Get-Date -Format "yyyy-MM-dd HH:mm"), $bits) "Cyan"
Out2 "Read only. Front ends are copied first; only the copies are opened."
New-Item -ItemType Directory -Force -Path $WorkRoot | Out-Null
$work = Join-Path $WorkRoot "work"
if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Force -Path $work | Out-Null

# ---------------------------------------------------------------------
Head "1. Back end columns that read as commission or payroll"
# ---------------------------------------------------------------------
if (-not (Test-Path -LiteralPath $Database)) {
  Out2 ("Cannot see " + $Database) "Red"
} else {
  $cn = New-Object -ComObject ADODB.Connection
  $opened = $false
  foreach ($ver in @("16.0", "12.0")) {
    try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$Database;Mode=Read"); $opened = $true; break } catch { }
  }
  if (-not $opened) {
    Out2 ("No Access engine in " + $bits + " PowerShell.") "Yellow"
    Save
    exit 3
  }
  $hits = @()
  try {
    $rs = $cn.OpenSchema(4)
    while (-not $rs.EOF) {
      $t = [string]$rs.Fields.Item("TABLE_NAME").Value
      $c = [string]$rs.Fields.Item("COLUMN_NAME").Value
      if ($t -notlike "MSys*" -and ($c -match $PAT -or $t -match $PAT)) {
        $hits += [pscustomobject]@{ T = $t; C = $c; Ty = [int]$rs.Fields.Item("DATA_TYPE").Value }
      }
      $rs.MoveNext()
    }
    $rs.Close()
  } catch { Out2 ("Could not read the columns: " + $_.Exception.Message) "Red" }
  if (-not $hits.Count) { Out2 "  none" }
  foreach ($h in $hits) {
    $n = $null; $tot = $null
    try { $r = $cn.Execute("select count([" + $h.C + "]), count(*) from [" + $h.T + "]"); $n = $r.Fields.Item(0).Value; $tot = $r.Fields.Item(1).Value; $r.Close() } catch { }
    Out2 ("  {0}.{1}  type {2}  filled {3} of {4} rows" -f $h.T, $h.C, $h.Ty, $n, $tot)
  }
  try { $cn.Close() } catch { }
}

# ---------------------------------------------------------------------
Head "2. Access front end files"
# ---------------------------------------------------------------------
$found = @()
if ($FrontEnd.Count) {
  foreach ($f in $FrontEnd) { if (Test-Path -LiteralPath $f) { $found += Get-Item -LiteralPath $f } else { Out2 ("  not found: " + $f) "Yellow" } }
} else {
  $roots = New-Object System.Collections.Generic.List[string]
  $roots.Add((Split-Path -Parent $Database))
  foreach ($r in @("C:\GIDC", "C:\Users\Public\Desktop", "C:\Users\Public\Documents")) { $roots.Add($r) }
  try {
    Get-ChildItem "C:\Users" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
      $roots.Add((Join-Path $_.FullName "Desktop")); $roots.Add((Join-Path $_.FullName "Documents"))
      $roots.Add((Join-Path $_.FullName "OneDrive\Desktop")); $roots.Add((Join-Path $_.FullName "OneDrive\Documents"))
    }
  } catch { }
  try {
    Get-SmbShare -ErrorAction Stop | Where-Object { $_.Path -and $_.Name -notmatch '\$$' } | ForEach-Object { $roots.Add($_.Path) }
  } catch { }
  $seen = @{}
  foreach ($r in ($roots | Select-Object -Unique)) {
    if (-not (Test-Path -LiteralPath $r)) { continue }
    Out2 ("  looking in " + $r) "DarkGray"
    try {
      Get-ChildItem -LiteralPath $r -Recurse -Depth 4 -File -ErrorAction SilentlyContinue -Include *.accdb, *.accde, *.mdb, *.mde |
        Where-Object { $_.FullName -notlike ($work + "*") } |
        ForEach-Object { if (-not $seen.ContainsKey($_.FullName.ToLower())) { $seen[$_.FullName.ToLower()] = 1; $found += $_ } }
    } catch { }
  }
}
# a back end holds tables only, so it is never a front end
$beName = [IO.Path]::GetFileNameWithoutExtension($Database)
$found = @($found | Where-Object { $_.BaseName -notmatch '(?i)(_be$|_be_|backend|back end|_data$)' -and $_.BaseName -ne $beName -and $_.Length -lt 2GB })
if (-not $found.Count) {
  Out2 "  No front end found by searching. Pick it by hand." "Yellow"
  try {
    Add-Type -AssemblyName System.Windows.Forms | Out-Null
    $pick = New-Object System.Windows.Forms.OpenFileDialog
    $pick.Title = "Choose the Access file people open to print the commission summary"
    $pick.Filter = "Access (*.accdb;*.accde;*.mdb;*.mde)|*.accdb;*.accde;*.mdb;*.mde"
    $pick.Multiselect = $true
    if ($pick.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $found = @($pick.FileNames | ForEach-Object { Get-Item -LiteralPath $_ }) }
  } catch { }
}
if (-not $found.Count) { Out2 "Nothing to read. Stopping." "Red"; Save; exit 1 }
foreach ($f in ($found | Sort-Object LastWriteTime -Descending)) {
  Out2 ("  {0}  {1:N0} KB  changed {2}" -f $f.FullName, ($f.Length / 1KB), $f.LastWriteTime.ToString("yyyy-MM-dd HH:mm"))
}
# newest copy of each distinct file name, newest first
$pickList = @($found | Sort-Object LastWriteTime -Descending | Group-Object { $_.Name.ToLower() } | ForEach-Object { $_.Group[0] } |
              Sort-Object LastWriteTime -Descending | Select-Object -First $MaxFrontEnds)
Out2 ""
Out2 ("  Reading the newest copy of each name, up to {0}: {1}" -f $MaxFrontEnds, (($pickList | ForEach-Object { $_.Name }) -join ", "))

# ---------------------------------------------------------------------
#  engines
# ---------------------------------------------------------------------
$dbe = $null
foreach ($p in @("DAO.DBEngine.120", "DAO.DBEngine.140", "DAO.DBEngine.160")) {
  try { $dbe = New-Object -ComObject $p; break } catch { }
}
$app = $null
if (-not $NoAccessApp) {
  try {
    $app = New-Object -ComObject Access.Application
    $app.Visible = $false
    try { $app.AutomationSecurity = 3 } catch { }   # force disable VBA in anything opened
    Out2 "  Access is installed here, so reports and code can be read too." "Green"
  } catch { Out2 "  Access itself is not installed here. Queries can be read, reports and code cannot." "Yellow" }
}
if (-not $dbe -and -not $app) { Out2 ("No DAO engine in " + $bits + " PowerShell.") "Yellow"; Save; exit 3 }

$TYPES = @{ 0 = "select"; 16 = "crosstab"; 32 = "delete"; 48 = "update"; 64 = "append"; 80 = "make table"; 96 = "data definition"; 112 = "pass through"; 128 = "union" }
$settings = [ordered]@{ frontEnd = ""; candidates = @(); found = (Get-Date).ToString("yyyy-MM-dd HH:mm") }
$bestCount = -1

# last full month, for the test runs
$today = Get-Date
$mStart = (Get-Date -Year $today.Year -Month $today.Month -Day 1).Date.AddMonths(-1)
$mEnd = $mStart.AddMonths(1).AddDays(-1)

# which end of the date range a query parameter wants, from its name
function Param-Side($name, $type, $gotStart) {
  $leaf = ($name -split '!')[-1]
  if ($leaf -match '(?i)(start|from|begin|first|low|min)') { return "start" }
  if ($leaf -match '(?i)(end|\bto\b|to\]?$|thru|through|last|high|max)') { return "end" }
  if ($type -eq 8) { if ($gotStart) { return "end" } else { return "start" } }
  return ""
}

function Run-Shape($db, $qname, $qd) {
  # fills date parameters with last month, any other parameter left blank
  $tmp = $null
  try {
    $tmp = $db.CreateQueryDef("", ("SELECT * FROM [" + $qname + "]"))
    $map = @(); $gotStart = $false
    for ($i = 0; $i -lt $tmp.Parameters.Count; $i++) {
      $p = $tmp.Parameters.Item($i)
      $side = Param-Side $p.Name $p.Type $gotStart
      if ($side -eq "start") { $p.Value = $mStart; $gotStart = $true; $map += ($p.Name + " = " + $mStart.ToString("yyyy-MM-dd")) }
      elseif ($side -eq "end") { $p.Value = $mEnd; $map += ($p.Name + " = " + $mEnd.ToString("yyyy-MM-dd")) }
      else { $map += ($p.Name + " = (blank)") }
    }
    if ($map.Count) { Out2 ("      test run with: " + ($map -join "; ")) }
    $rs = $tmp.OpenRecordset(4)
    $nf = $rs.Fields.Count
    $cols = @(); for ($i = 0; $i -lt $nf; $i++) { $cols += [pscustomobject]@{ N = $rs.Fields.Item($i).Name; T = [int]$rs.Fields.Item($i).Type; Blank = 0; Neg = 0; Zero = 0 } }
    $rows = 0; $sig = @{}; $dups = 0
    while (-not $rs.EOF -and $rows -lt 200000) {
      $parts = New-Object string[] $nf
      for ($i = 0; $i -lt $nf; $i++) {
        $v = $rs.Fields.Item($i).Value
        if ($null -eq $v -or $v -is [DBNull] -or ([string]$v) -eq "") { $cols[$i].Blank++ }
        elseif (@(2, 3, 4, 5, 6, 7, 16, 19, 20) -contains $cols[$i].T) { try { $d = [double]$v; if ($d -lt 0) { $cols[$i].Neg++ } elseif ($d -eq 0) { $cols[$i].Zero++ } } catch { } }
        $parts[$i] = [string]$v
      }
      $k = $parts -join [char]31
      if ($sig.ContainsKey($k)) { $dups++ } else { $sig[$k] = 1 }
      $rows++; $rs.MoveNext()
    }
    $rs.Close()
    Out2 ("      ran: {0} rows, {1} exact repeated rows" -f $rows, $dups) "Green"
    foreach ($c in $cols) { Out2 ("        {0,-32} type {1,-3} blank {2,-6} zero {3,-6} negative {4}" -f $c.N, $c.T, $c.Blank, $c.Zero, $c.Neg) }
  } catch { Out2 ("      could not run it: " + $_.Exception.Message) "Yellow" }
}

function Key-Lines($text) {
  # from an exported report or form: what it reads, how it groups and
  # filters, every calculated box, then its code
  $out = New-Object System.Collections.Generic.List[string]
  $inCode = $false; $name = ""
  foreach ($l in ($text -split "`r?`n")) {
    if ($inCode) { $out.Add($l); continue }
    if ($l -match '^CodeBehindForm') { $inCode = $true; $out.Add("  --- code behind ---"); continue }
    $t = $l.Trim()
    if ($t -match '^Name\s*=') { $name = $t }
    if ($t -match '^(RecordSource|Filter|FilterOn|OrderBy|OrderByOn|ControlSource|RowSource|GroupHeader|GroupFooter|GroupOn|GroupInterval|SortOrder|RunningSum|OnOpen|OnFormat|OnPrint|OnLoad|OnClick|DefaultValue|Format)\s*=') {
      if ($t -match '^ControlSource') { $out.Add(("  " + $name + "  " + $t)) } else { $out.Add(("  " + $t)) }
    }
  }
  return $out
}

$n = 0
foreach ($fe in $pickList) {
  $n++
  Head ("3." + $n + "  " + $fe.FullName)
  $copy = Join-Path $work ("{0}-{1}" -f $n, $fe.Name)
  try { Copy-Item -LiteralPath $fe.FullName -Destination $copy -Force -ErrorAction Stop } catch { Out2 ("  Could not copy it (open in exclusive mode?): " + $_.Exception.Message) "Red"; continue }
  $isCompiled = $fe.Extension -match '(?i)\.(accde|mde)$'
  if ($isCompiled) { Out2 "  This is a compiled file (accde/mde): its code cannot be read, only its queries. The accdb it was made from is what we want." "Yellow" }

  $db = $null
  try {
    if ($dbe) { $db = $dbe.OpenDatabase($copy, $false, $true) }
    elseif ($app) { $db = $app.DBEngine.OpenDatabase($copy, $false, $true) }
  } catch { Out2 ("  Could not open the copy: " + $_.Exception.Message) "Red"; continue }

  # where its tables come from
  $links = @{}; $local = 0
  foreach ($td in $db.TableDefs) {
    if ($td.Name -like "MSys*" -or $td.Name -like "~*") { continue }
    if ($td.Connect) { $c = ($td.Connect -replace '(?i);?PWD=[^;]*', ''); if (-not $links.ContainsKey($c)) { $links[$c] = 0 }; $links[$c]++ } else { $local++ }
  }
  Out2 ("  tables kept in this file: {0}" -f $local)
  foreach ($k in $links.Keys) { Out2 ("  linked tables: {0} from {1}" -f $links[$k], $k) }

  # every query, then the commission ones and everything they are built on
  $allQ = @{}
  foreach ($q in $db.QueryDefs) { $allQ[$q.Name] = $q }
  $direct = @($allQ.Keys | Where-Object { $_ -match $PAT -or ([string]$allQ[$_].SQL) -match $PAT })
  Out2 ("  queries in this file: {0}; mention commission: {1}" -f $allQ.Count, $direct.Count)

  $want = New-Object System.Collections.Generic.List[string]
  foreach ($d in $direct) { if (-not $want.Contains($d)) { $want.Add($d) } }
  for ($pass = 0; $pass -lt 4; $pass++) {
    foreach ($w in @($want)) {
      $sql = [string]$allQ[$w].SQL
      foreach ($other in $allQ.Keys) {
        if ($want.Contains($other) -or $other -like "~*") { continue }
        if ($sql -match ('(?i)(\[' + [regex]::Escape($other) + '\]|\b' + [regex]::Escape($other) + '\b)')) { $want.Add($other) }
      }
    }
  }

  $exports = @{}
  if ($app -and -not $isCompiled) {
    $exp = Join-Path $work ("{0}-export" -f $n)
    New-Item -ItemType Directory -Force -Path $exp | Out-Null
    try {
      $app.OpenCurrentDatabase($copy, $false)
      $proj = $app.CurrentProject
      $groups = @(
        @{ Kind = "report"; Code = 3; Items = $proj.AllReports },
        @{ Kind = "form";   Code = 2; Items = $proj.AllForms },
        @{ Kind = "macro";  Code = 4; Items = $proj.AllMacros },
        @{ Kind = "module"; Code = 5; Items = $proj.AllModules }
      )
      foreach ($g in $groups) {
        $cnt = 0
        foreach ($o in $g.Items) {
          $safe = ($o.Name -replace '[\\/:*?"<>|]', '_')
          $path = Join-Path $exp ("{0}-{1}.txt" -f $g.Kind, $safe)
          try { $app.SaveAsText($g.Code, $o.Name, $path); $exports[$g.Kind + "|" + $o.Name] = $path; $cnt++ } catch { }
        }
        Out2 ("  exported {0} {1}s" -f $cnt, $g.Kind)
      }
    } catch { Out2 ("  Access could not open the copy: " + $_.Exception.Message) "Yellow" }
    finally { try { $app.CloseCurrentDatabase() } catch { } }
  }

  # reports and forms that mention commission or use a commission query
  $hitObjs = @()
  foreach ($k in $exports.Keys) {
    $txt = ""
    try { $txt = [IO.File]::ReadAllText($exports[$k]) } catch { continue }
    $uses = @($want | Where-Object { $txt -match ('(?i)(\[' + [regex]::Escape($_) + '\]|"' + [regex]::Escape($_) + '"|\b' + [regex]::Escape($_) + '\b)') })
    if ($txt -match $PAT -or $uses.Count -or ($k -split '\|')[1] -match $PAT) { $hitObjs += [pscustomobject]@{ K = $k; Text = $txt; Uses = $uses } }
  }
  # queries those objects name (a report can pull in a query with no commission in its own name)
  foreach ($h in $hitObjs) {
    foreach ($other in $allQ.Keys) {
      if ($want.Contains($other) -or $other -like "~*") { continue }
      if ($h.Text -match ('(?i)(\[' + [regex]::Escape($other) + '\]|"' + [regex]::Escape($other) + '"|RecordSource\s*=\s*"?' + [regex]::Escape($other) + ')')) { $want.Add($other) }
    }
  }
  # and the hidden queries Access keeps for those reports' and forms' own SQL
  foreach ($k in $allQ.Keys) { if ($k -like "~sq_*" -and -not $want.Contains($k) -and ([string]$allQ[$k].SQL) -match $PAT) { $want.Add($k) } }

  Out2 ""
  Out2 ("  ---- commission queries and what they are built on ({0}) ----" -f $want.Count) "Cyan"
  $selectHits = @()
  foreach ($w in $want) {
    $q = $allQ[$w]
    $ty = [int]$q.Type
    $tn = if ($TYPES.ContainsKey($ty)) { $TYPES[$ty] } else { [string]$ty }
    $why = if ($direct -contains $w) { "mentions commission" } else { "used by one above" }
    Out2 ""
    Out2 ("  QUERY [{0}]  ({1}, {2}, changed {3})" -f $w, $tn, $why, ([datetime]$q.LastUpdated).ToString("yyyy-MM-dd"))
    $ps = @(); try { for ($i = 0; $i -lt $q.Parameters.Count; $i++) { $ps += ("{0} (type {1})" -f $q.Parameters.Item($i).Name, $q.Parameters.Item($i).Type) } } catch { }
    if ($ps.Count) { Out2 ("    asks for: " + ($ps -join "; ")) }
    foreach ($l in ([string]$q.SQL -split "`r?`n")) { if ($l.Trim()) { Out2 ("    " + $l) } }
    if (@(0, 16, 128) -contains $ty -and $direct -contains $w -and $w -notlike "~*") { $selectHits += $w }
  }

  Out2 ""
  Out2 ("  ---- reports, forms, macros and code that touch commission ({0}) ----" -f $hitObjs.Count) "Cyan"
  foreach ($h in ($hitObjs | Sort-Object K)) {
    $kind, $nm = $h.K -split '\|', 2
    Out2 ""
    Out2 ("  {0} [{1}]{2}" -f $kind.ToUpper(), $nm, $(if ($h.Uses.Count) { "  uses " + ($h.Uses -join ", ") } else { "" }))
    if ($kind -eq "module" -or $kind -eq "macro") {
      $ls = $h.Text -split "`r?`n"
      $cap = 900
      $ls | Select-Object -First $cap | ForEach-Object { Out2 ("    " + $_) }
      if ($ls.Count -gt $cap) { Out2 ("    ... {0} more lines not shown" -f ($ls.Count - $cap)) }
    } else {
      $kl = Key-Lines $h.Text
      $kl | Select-Object -First 900 | ForEach-Object { Out2 ("  " + $_) }
    }
  }

  Out2 ""
  Out2 ("  ---- test runs, last month {0} to {1}, shape only ----" -f $mStart.ToString("yyyy-MM-dd"), $mEnd.ToString("yyyy-MM-dd")) "Cyan"
  foreach ($w in $selectHits) { Out2 ("    [" + $w + "]"); Run-Shape $db $w $allQ[$w] }
  if (-not $selectHits.Count) { Out2 "    no commission SELECT query to run" }

  if ($selectHits.Count -gt $bestCount) { $bestCount = $selectHits.Count; $settings.frontEnd = $fe.FullName; $settings.candidates = @($selectHits) }
  try { $db.Close() } catch { }
}

if ($app) { try { $app.Quit() } catch { }; try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($app) } catch { } }

Head "4. Saved for the payroll tool"
try {
  ($settings | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath (Join-Path $WorkRoot "settings.json") -Encoding UTF8
  Out2 ("  front end: " + $settings.frontEnd)
  Out2 ("  commission queries: " + (($settings.candidates) -join ", "))
} catch { Out2 ("  could not save settings: " + $_.Exception.Message) "Red" }

Out2 ""
Out2 "Done. Nothing was changed. The copies are in C:\GIDC\sales-commission\work and can be deleted."
Save
exit 0
