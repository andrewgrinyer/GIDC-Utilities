# =====================================================================
#  GIDC  ·  Hardware order email JRD -> Elmira on the 2.9.4.1 COPY, working
#  around the VBA project password (Andrew 21 Dec 2026: owns the software,
#  password unknown). Uses Access SaveAsText / LoadFromText, which read and
#  write a module's SOURCE through the Access object layer and do NOT open
#  the locked code editor, so no password is needed.
#
#  Rebuilds the 2.9.4.1 copy fresh from 2.9.4 each run (so a failed run leaves
#  a clean copy). The LIVE 2.9.4 is only read. Changes ONE line:
#      sMailToAddress = "sales@jrdsupply.com" -> "mike@elmiradoorandtrim.com"
#  Writes nothing unless exactly one active sMailToAddress line is found.
# =====================================================================
param(
  [string] $Root = "D:\ServerFolders\GIDC Database",
  [string] $Src  = "Front End - Versions\2026-09-22 v2.9.4 PROD NP\Grinyer.accdb",
  [string] $DstDir = "Front End - Versions\2026-12-21 v2.9.4.1 PROD NP",
  [string] $Old = "sales@jrdsupply.com",
  [string] $New = "mike@elmiradoorandtrim.com"
)
$ErrorActionPreference = "Stop"
$src = Join-Path $Root $Src
$dstDir = Join-Path $Root $DstDir
$out = Join-Path $dstDir "Grinyer.accdb"
$tmp = Join-Path $env:RUNNER_TEMP ("hdwemail_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
if (-not (Test-Path -LiteralPath $src)) { throw "No source $src" }
if (Test-Path -LiteralPath $dstDir) { Remove-Item -LiteralPath $dstDir -Recurse -Force }
New-Item -ItemType Directory -Path $dstDir | Out-Null
Copy-Item -LiteralPath $src -Destination $out
"Copy made: $out ($((Get-Item -LiteralPath $out).LastWriteTime))"

$acc = New-Object -ComObject Access.Application
$saved = $null
try {
  $acc.Visible = $false
  $acc.AutomationSecurity = 1
  # set the login startup form aside with DAO so nothing runs on open
  $db = $acc.DBEngine.OpenDatabase($out, $true, $false)
  try { try { $saved = $db.Properties.Item("StartUpForm").Value; $db.Properties.Delete("StartUpForm") } catch { } } finally { $db.Close() }
  "Startup form set aside: $saved"
  $acc.OpenCurrentDatabase($out, $false)

  # module names from the Access object layer (no VBE, so the password does not block it)
  $mods = @(); foreach ($m in @($acc.CurrentProject.AllModules)) { $mods += $m.Name }
  "Standard modules ($($mods.Count)): " + ($mods -join ", ")
  $forms = @(); foreach ($f in @($acc.CurrentProject.AllForms)) { $forms += $f.Name }
  $reports = @(); foreach ($r in @($acc.CurrentProject.AllReports)) { $reports += $r.Name }

  # export every module to text and find the one with the address
  $hit = $null
  foreach ($n in $mods) {
    $p = Join-Path $tmp ("mod_" + $n + ".txt")
    $acc.Application.SaveAsText(5, $n, $p)   # 5 = acModule
    if (Select-String -LiteralPath $p -SimpleMatch $Old -Quiet) { $hit = [pscustomobject]@{ Kind = 5; Name = $n; Path = $p }; "FOUND in module [$n]" }
  }
  if (-not $hit) {
    foreach ($n in $forms) { $p = Join-Path $tmp ("frm_" + $n + ".txt"); $acc.Application.SaveAsText(2, $n, $p); if (Select-String -LiteralPath $p -SimpleMatch $Old -Quiet) { $hit = [pscustomobject]@{ Kind = 2; Name = $n; Path = $p }; "FOUND in form [$n]" } }  # 2 = acForm
  }
  if (-not $hit) {
    foreach ($n in $reports) { $p = Join-Path $tmp ("rpt_" + $n + ".txt"); $acc.Application.SaveAsText(3, $n, $p); if (Select-String -LiteralPath $p -SimpleMatch $Old -Quiet) { $hit = [pscustomobject]@{ Kind = 3; Name = $n; Path = $p }; "FOUND in report [$n]" } }  # 3 = acReport
  }
  if (-not $hit) { throw "No object contains $Old" }

  $text = [IO.File]::ReadAllText($hit.Path)
  $lines = $text -split "`r`n"
  $active = @($lines | Where-Object { $_.Trim() -match ('^sMailToAddress\s*=\s*"' + [regex]::Escape($Old) + '"') })
  "Active sMailToAddress lines with $Old : $($active.Count)"
  $active | ForEach-Object { "   $($_.Trim())" }
  $allOld = @($lines | Where-Object { $_ -match [regex]::Escape($Old) })
  "All lines mentioning $Old : $($allOld.Count) (commented ones left as they are)"
  if ($active.Count -ne 1) { throw "Expected exactly one active sMailToAddress line, found $($active.Count). Nothing changed." }

  # replace only on that one active line
  $changed = 0
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i].Trim() -match ('^sMailToAddress\s*=\s*"' + [regex]::Escape($Old) + '"')) { $lines[$i] = $lines[$i].Replace($Old, $New); $changed++; "Changed line $($i+1): $($lines[$i].Trim())" }
  }
  if ($changed -ne 1) { throw "Changed $changed lines, expected 1." }
  $newText = $lines -join "`r`n"
  $editPath = Join-Path $tmp "edited.txt"
  [IO.File]::WriteAllText($editPath, $newText, (New-Object Text.UTF8Encoding($false)))

  # diff: only one line differs
  $d = 0; for ($i = 0; $i -lt $lines.Count; $i++) { if (($text -split "`r`n")[$i] -cne $lines[$i]) { $d++ } }
  "Lines differing in the module source: $d"
  if ($d -ne 1) { throw "More than one line differs." }

  $acc.Application.LoadFromText($hit.Kind, $hit.Name, $editPath)
  "LoadFromText done into [$($hit.Name)]"

  # verify from the reloaded object
  $check = Join-Path $tmp "verify.txt"
  $acc.Application.SaveAsText($hit.Kind, $hit.Name, $check)
  $vNew = (Select-String -LiteralPath $check -SimpleMatch $New).Count
  $vOldActive = @((Get-Content $check) | Where-Object { $_.Trim() -match ('^sMailToAddress\s*=\s*"' + [regex]::Escape($Old) + '"') }).Count
  "Verify: active lines now sending to $New = $vNew ; still to $Old = $vOldActive"
  if ($vNew -lt 1 -or $vOldActive -ne 0) { throw "Verify failed." }

  $acc.CloseCurrentDatabase()
  # put the startup form back
  if ($saved) { $db = $acc.DBEngine.OpenDatabase($out, $true, $false); try { $p = $db.CreateProperty("StartUpForm", 10, $saved); $db.Properties.Append($p) } finally { $db.Close() } ; "Startup form restored: $saved" }
  "DONE: $out  ($((Get-Item -LiteralPath $out).Length) bytes, $((Get-Item -LiteralPath $out).LastWriteTime))"
} catch {
  "FAILED: $($_.Exception.Message)  at line $($_.InvocationInfo.ScriptLineNumber)"
  throw
} finally {
  try { $acc.CloseCurrentDatabase() } catch { }
  try { $acc.Quit() } catch { }
  [void][Runtime.InteropServices.Marshal]::ReleaseComObject($acc)
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
