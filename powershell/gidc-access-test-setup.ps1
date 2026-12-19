# =====================================================================
#  GIDC  ·  Make the shared TEST copy of Access   (19 Dec 2026)
#
#  Andrew 19 Dec: test writes must be visible in a front end, and the live
#  front end only shows the live back end. This makes, in
#      \\SVR-GDDC\GIDC Database\TEST\
#   * "Grinyer_be TEST.accdb"      a copy of the live back end (copied, then
#                                   compacted into this name, so a copy
#                                   taken while people work is repaired)
#   * "Grinyer TEST 2.9.4.accdb"   a copy of front end 2.9.4 (Andrew: 2.9.5
#                                   will not open) with EVERY table link that
#                                   pointed at Grinyer_be.accdb pointed at
#                                   the TEST back end instead, and its title
#                                   set to "GIDC TEST  NOT LIVE".
#
#  The live front end, the live back end and "Front End - Versions" are only
#  read (copied). Nothing is written there.
#  Used by Write To Access and Cutting / Finishing tests.
#
#  Safe to run twice: an existing TEST back end is KEPT (test orders stay)
#  unless -Fresh; the TEST front end is made again and relinked each time.
#
#      .\gidc-access-test-setup.ps1 [-Fresh] [-Version 2.9.4]
# =====================================================================
param(
  [string] $Root    = "D:\ServerFolders\GIDC Database",     # this server's own disk
  [string] $Share   = "\\SVR-GDDC\GIDC Database",           # how the office opens it
  [string] $Version = "2.9.4",
  [switch] $Fresh
)
$ErrorActionPreference = "Stop"
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }

$liveBe   = Join-Path $Root "Grinyer_be.accdb"
$versions = Join-Path $Root "Front End - Versions"
$testDir  = Join-Path $Root "TEST"
$testBe   = Join-Path $testDir "Grinyer_be TEST.accdb"
$testFe   = Join-Path $testDir "Grinyer TEST $Version.accdb"
$testBeShare = Join-Path (Join-Path $Share "TEST") "Grinyer_be TEST.accdb"

# ---- 0. the local folder is the share --------------------------------------------
if (-not (Test-Path -LiteralPath $liveBe)) { throw "No live back end at $liveBe" }
$a = Get-Item -LiteralPath $liveBe
$b = Get-Item -LiteralPath (Join-Path $Share "Grinyer_be.accdb")
if ($a.Length -ne $b.Length -or $a.LastWriteTimeUtc -ne $b.LastWriteTimeUtc) { throw "$Root does not look like the same folder as $Share; stopping." }
Say "Local folder $Root is the share $Share" "Green"

# ---- 1. front end version ----------------------------------------------------------
Say ""
Say "Front ends in Front End - Versions:" "Cyan"
$all = Get-ChildItem -LiteralPath $versions -Recurse -File | Where-Object { $_.Extension -match '^\.acc(db|de)$' }
$all | Sort-Object LastWriteTime | ForEach-Object { Say ("   {0}  {1}  {2:N0} KB" -f $_.LastWriteTime.ToString("yyyy-MM-dd HH:mm"), $_.FullName.Substring($versions.Length + 1), ($_.Length / 1KB)) }
$pick = @($all | Where-Object { $_.FullName -match [regex]::Escape($Version) -and $_.Extension -eq ".accdb" } | Sort-Object LastWriteTime -Descending)
if (-not $pick.Count) { throw "No .accdb front end with $Version in its name." }
$src = $pick[0]
Say "Using: $($src.FullName)" "Green"

New-Item -ItemType Directory -Path $testDir -Force | Out-Null

$acc = New-Object -ComObject Access.Application
try {
  $acc.Visible = $false
  $acc.AutomationSecurity = 3            # code stays off in what is opened here
  $dbe = $acc.DBEngine

  # ---- 2. TEST back end -----------------------------------------------------------
  Say ""
  if ((Test-Path -LiteralPath $testBe) -and -not $Fresh) {
    Say "TEST back end kept (test orders stay): $testBe" "Green"
  } else {
    if (Test-Path -LiteralPath $testBe) {
      $old = $testBe -replace '\.accdb$', (" old " + (Get-Date).ToString("yyyyMMdd-HHmmss") + ".accdb")
      Move-Item -LiteralPath $testBe -Destination $old
      Say "Old TEST back end moved to $old"
    }
    $raw = Join-Path $testDir "Grinyer_be TEST raw.accdb"
    Copy-Item -LiteralPath $liveBe -Destination $raw -Force
    $dbe.CompactDatabase($raw, $testBe)
    Remove-Item -LiteralPath $raw -Force
    Say "TEST back end made (copied and compacted): $testBe" "Green"
  }

  # ---- 3. TEST front end ------------------------------------------------------------
  Say ""
  if (Test-Path -LiteralPath $testFe) { Remove-Item -LiteralPath $testFe -Force }
  Copy-Item -LiteralPath $src.FullName -Destination $testFe
  $db = $dbe.OpenDatabase($testFe, $true, $false)        # exclusive, read write, no code runs
  $moved = 0; $other = @()
  try {
    foreach ($td in @($db.TableDefs)) {
      $c = [string]$td.Connect
      if (-not $c) { continue }
      if ($c -match '(?i);DATABASE=([^;]*)') {
        $target = $Matches[1]
        if ((Split-Path $target -Leaf) -ieq "Grinyer_be.accdb") {
          $td.Connect = [regex]::Replace($c, '(?i)(;DATABASE=)[^;]*', ('$1' + $testBeShare.Replace('$', '$$')))
          $td.RefreshLink()
          $moved++
          continue
        }
        $other += ("{0} -> {1}" -f $td.Name, (Split-Path $target -Leaf))
      } else { $other += ("{0} -> (not a file link)" -f $td.Name) }
    }
    # name it so nobody mistakes it for live
    $title = "GIDC TEST  NOT LIVE  (front end $Version)"
    try { $db.Properties.Item("AppTitle").Value = $title }
    catch { $p = $db.CreateProperty("AppTitle", 10, $title); $db.Properties.Append($p) }

    # check: nothing still points at the live back end
    $live = @($db.TableDefs | Where-Object { [string]$_.Connect -match '(?i)\\Grinyer_be\.accdb' })
    if ($live.Count) { throw ("Still linked to the LIVE back end: " + (($live | ForEach-Object { $_.Name }) -join ", ")) }
  } finally { $db.Close() }
  try { $acc.RefreshTitleBar() } catch { }
  Say "TEST front end made: $testFe" "Green"
  Say "   $moved table links now point at $testBeShare"
  if ($other.Count) { Say "   Other links left as they are:"; $other | ForEach-Object { Say "      $_" } }
} finally {
  try { $acc.Quit() } catch { }
  [void][Runtime.InteropServices.Marshal]::ReleaseComObject($acc)
}

Say ""
Say "Open from the office:  $(Join-Path (Join-Path $Share 'TEST') (Split-Path $testFe -Leaf))" "Cyan"
Say "It shows the TEST back end only. The live front end and back end were only copied." "Green"
Say "Note: if the front end relinks itself at start up, check its window says GIDC TEST before trusting it."
