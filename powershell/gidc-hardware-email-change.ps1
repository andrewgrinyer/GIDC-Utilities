# =====================================================================
#  GIDC  ·  Hardware order email: JRD -> Elmira in a COPY of front end 2.9.4
#  (Andrew 21 Dec 2026: hardware orders went to sales@jrdsupply.com, must go
#   to mike@elmiradoorandtrim.com; the live front end is 2.9.4.)
#
#  Reads  Front End - Versions\2026-09-22 v2.9.4 PROD NP\Grinyer.accdb (only copied).
#  Writes a NEW folder  Front End - Versions\<OutName>\Grinyer.accdb  and nothing else.
#  In the copy it changes ONE code line:
#      sMailToAddress = "sales@jrdsupply.com"  ->  "mike@elmiradoorandtrim.com"
#  then compiles, and compares every module's code before and after so only
#  that line differs. The startup form / AutoExec are set aside while the copy
#  is open (so no screen or code runs) and put back exactly afterwards.
#  Safe to run twice: the output folder is made fresh from the source each time.
# =====================================================================
param(
  [string] $Root    = "D:\ServerFolders\GIDC Database",
  [string] $Source  = "Front End - Versions\2026-09-22 v2.9.4 PROD NP\Grinyer.accdb",
  [string] $OutName = "2026-12-21 v2.9.4 PROD NP Elmira hardware email",
  [string] $Old     = "sales@jrdsupply.com",
  [string] $New     = "mike@elmiradoorandtrim.com"
)
$ErrorActionPreference = "Stop"
$src = Join-Path $Root $Source
$outDir = Join-Path (Join-Path $Root "Front End - Versions") $OutName
$out = Join-Path $outDir "Grinyer.accdb"
if (-not (Test-Path -LiteralPath $src)) { throw "No source front end $src" }
"Source: $src  ($((Get-Item -LiteralPath $src).LastWriteTime))"
if (Test-Path -LiteralPath $outDir) { Remove-Item -LiteralPath $outDir -Recurse -Force }
New-Item -ItemType Directory -Path $outDir | Out-Null
Copy-Item -LiteralPath $src -Destination $out
"Copy:   $out"

$before = @(Get-Process MSACCESS -ErrorAction SilentlyContinue | ForEach-Object Id)
$acc = New-Object -ComObject Access.Application
$mine = @(Get-Process MSACCESS -ErrorAction SilentlyContinue | Where-Object { $before -notcontains $_.Id } | ForEach-Object Id)
# guard: if Access sits on a hidden dialog, end it after 6 minutes
$guard = Start-Job -ArgumentList (,$mine) -ScriptBlock { param($ids) Start-Sleep 360; foreach ($i in $ids) { Stop-Process -Id $i -Force -ErrorAction SilentlyContinue } }
$saved = @{}
try {
  $acc.Visible = $false
  $acc.AutomationSecurity = 3
  # ---- set startup aside (DAO, no code runs) ----
  $db = $acc.DBEngine.OpenDatabase($out, $true, $false)
  try {
    foreach ($p in @("StartUpForm","AllowBypassKey")) { try { $saved[$p] = $db.Properties.Item($p).Value } catch { } }
    if ($saved.ContainsKey("StartUpForm")) { $db.Properties.Delete("StartUpForm") }
    $hasAutoExec = $false
    foreach ($d in @($db.Containers.Item("Scripts").Documents)) { if ($d.Name -eq "AutoExec") { $hasAutoExec = $true } }
  } finally { $db.Close() }
  "Startup form was: $($saved['StartUpForm'])   AutoExec macro: $hasAutoExec"
  # no startup form and no AutoExec now, so nothing runs on open; code must be enabled for the editor and compile
  $acc.AutomationSecurity = 1
  $acc.OpenCurrentDatabase($out, $true)
  if ($hasAutoExec) { $acc.DoCmd.Rename("AutoExec_gidcoff", 4, "AutoExec") }   # 4 = acMacro
  "IsCompiled before: $($acc.IsCompiled)"
  $proj = G (G $acc "VBE") "ActiveVBProject"
  # VBIDE objects need late bound calls from PowerShell
  function G($o, $n, $a = @()) { [System.__ComObject].InvokeMember($n, [Reflection.BindingFlags]::GetProperty, $null, $o, $a) }
  function M($o, $n, $a = @()) { [System.__ComObject].InvokeMember($n, [Reflection.BindingFlags]::InvokeMethod, $null, $o, $a) }
  function Comps($proj) { $cs = G $proj "VBComponents"; $n = [int](G $cs "Count"); for ($i = 1; $i -le $n; $i++) { M $cs "Item" @($i) } }
  function Dump($proj) { $h = [ordered]@{}; foreach ($c in @(Comps $proj)) { $m = G $c "CodeModule"; $n = [int](G $m "CountOfLines"); $h[[string](G $c "Name")] = $(if ($n -gt 0) { [string](G $m "Lines" @(1, $n)) } else { "" }) }; $h }
  $b = Dump $proj
  "Modules: $($b.Count)"
  $hits = @()
  foreach ($c in @(Comps $proj)) {
    $m = G $c "CodeModule"; $cn = [string](G $c "Name"); $cnt = [int](G $m "CountOfLines")
    for ($i = 1; $i -le $cnt; $i++) {
      $l = [string](G $m "Lines" @($i, 1))
      if ($l -match [regex]::Escape($Old)) { $hits += [pscustomobject]@{ Comp = $cn; Line = $i; Text = $l; Mod = $m } }
    }
  }
  $hits | ForEach-Object { "Found  [$($_.Comp)] line $($_.Line): $($_.Text.Trim())" }
  $live = @($hits | Where-Object { $_.Text.Trim() -match '^sMailToAddress\s*=\s*"' + [regex]::Escape($Old) + '"' })
  if ($live.Count -ne 1) { throw "Expected exactly one active sMailToAddress line with $Old, found $($live.Count). Nothing saved." }
  $h = $live[0]
  $newText = $h.Text.Replace($Old, $New)
  M $h.Mod "ReplaceLine" @($h.Line, $newText) | Out-Null
  "Changed [$($h.Comp)] line $($h.Line) to: $($newText.Trim())"
  $acc.RunCommand(126)   # acCmdCompileAndSaveAllModules
  "IsCompiled after: $($acc.IsCompiled)"
  $a = Dump $proj
  # ---- compare ----
  $diff = 0
  foreach ($k in $b.Keys) {
    $x = $b[$k] -split "`r`n"; $y = $a[$k] -split "`r`n"
    if ($x.Count -ne $y.Count) { "DIFF [$k] line count $($x.Count) -> $($y.Count)"; $diff += 100; continue }
    for ($i = 0; $i -lt $x.Count; $i++) { if ($x[$i] -cne $y[$i]) { $diff++; "DIFF [$k] line $($i+1):`n   was: $($x[$i].Trim())`n   now: $($y[$i].Trim())" } }
  }
  if ($a.Count -ne $b.Count) { "DIFF module count"; $diff += 100 }
  "Lines changed in all code: $diff"
  if ($hasAutoExec) { $acc.DoCmd.Rename("AutoExec", 4, "AutoExec_gidcoff") }
  $acc.CloseCurrentDatabase()
  if ($diff -ne 1) { throw "More than the one line changed; the copy must not be used." }
  # ---- put startup back ----
  $db = $acc.DBEngine.OpenDatabase($out, $true, $false)
  try {
    if ($saved.ContainsKey("StartUpForm")) { $p = $db.CreateProperty("StartUpForm", 10, $saved["StartUpForm"]); $db.Properties.Append($p) }
    "Startup form now: $($db.Properties.Item('StartUpForm').Value)"
    $links = @($db.TableDefs | Where-Object { [string]$_.Connect -match '(?i);DATABASE=' } | ForEach-Object { ([string]$_.Connect -replace '(?i).*;DATABASE=', '') } | Sort-Object -Unique)
    "Table links point at: " + ($links -join " ; ")
  } finally { $db.Close() }
  "DONE: $out  ($((Get-Item -LiteralPath $out).Length) bytes)"
} catch {
  "FAILED: $($_.Exception.Message)  at line $($_.InvocationInfo.ScriptLineNumber)"
  throw
} finally {
  try { $acc.Quit() } catch { }
  [void][Runtime.InteropServices.Marshal]::ReleaseComObject($acc)
  Stop-Job $guard -ErrorAction SilentlyContinue; Remove-Job $guard -Force -ErrorAction SilentlyContinue
}
