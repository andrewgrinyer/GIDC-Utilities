# READ ONLY. Safe to run twice. Clicks nothing, types nothing, changes nothing.
# Run on SVR-GDDC from a signed in desktop where Prodim Factory Door Pro is open.
# It reads what Windows can see of the program's screen (buttons, lists, names)
# so the robot knows what it can press. Two snapshots:
#   1. the Project List screen, as it is now
#   2. after you open any project yourself (the door list screen)
# Result: C:\GIDC\probe\factory-door-screen.txt (and a copy on your Desktop).

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$AE = [System.Windows.Automation.AutomationElement]
$out = New-Object System.Collections.Generic.List[string]
function Say($t){ Write-Host $t; $out.Add($t) }

function Patterns($el){
  try { ($el.GetSupportedPatterns() | ForEach-Object { $_.ProgrammaticName -replace 'PatternIdentifiers.Pattern','' }) -join ',' } catch { '' }
}
function Walk($el, $depth, $max){
  if ($depth -gt $max) { return }
  try {
    $c = $el.Current
    $r = $c.BoundingRectangle
    $line = ('  ' * $depth) + "[$($c.ControlType.ProgrammaticName -replace 'ControlType.','')] '$($c.Name)' id='$($c.AutomationId)' class='$($c.ClassName)' enabled=$($c.IsEnabled) rect=$([int]$r.X),$([int]$r.Y),$([int]$r.Width),$([int]$r.Height) patterns=$(Patterns $el)"
    Say $line
  } catch { Say (('  ' * $depth) + "(could not read: $_)"); return }
  $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $child = $walker.GetFirstChild($el); $n = 0
  while ($child -ne $null -and $n -lt 400) {
    Walk $child ($depth + 1) $max
    $child = $walker.GetNextSibling($child); $n++
  }
  if ($n -ge 400) { Say (('  ' * ($depth+1)) + '... more than 400 children, rest skipped') }
}
function Snapshot($title){
  Say ""; Say "==== $title  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===="
  $procs = Get-Process -Name 'Prodim Factory Door Pro' -ErrorAction SilentlyContinue |
    Where-Object { $_.SessionId -eq (Get-Process -Id $PID).SessionId }
  if (-not $procs) { Say 'Factory Door Pro is not open in this desktop. Open it and run this again.'; return $false }
  foreach ($p in $procs) {
    $cond = New-Object System.Windows.Automation.PropertyCondition($AE::ProcessIdProperty, $p.Id)
    $wins = $AE::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
    Say "Process $($p.Id), $($wins.Count) window(s)"
    foreach ($w in $wins) { Walk $w 0 12 }
  }
  return $true
}

Say "User $env:USERNAME, session $((Get-Process -Id $PID).SessionId), Windows sees these Factory Door Pro screens:"
if (Snapshot 'Snapshot 1: Project List') {
  Write-Host ""
  Write-Host "Now open any project in Factory Door Pro (double click it) so you see its door list."
  Read-Host  "Then come back to this window and press Enter"
  [void](Snapshot 'Snapshot 2: a project open')
}

$dir = 'C:\GIDC\probe'
try { New-Item -ItemType Directory -Force -Path $dir | Out-Null; $out | Set-Content (Join-Path $dir 'factory-door-screen.txt') -Encoding UTF8; Write-Host "Saved to $dir\factory-door-screen.txt" } catch { Write-Host "Could not save in $dir : $_" }
try { $out | Set-Content (Join-Path ([Environment]::GetFolderPath('Desktop')) 'factory-door-screen.txt') -Encoding UTF8; Write-Host 'Copy saved on your Desktop' } catch {}
Write-Host ""
Read-Host "Done, nothing was changed. Press Enter to close"
