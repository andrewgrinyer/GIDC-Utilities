# READ ONLY. Changes nothing on the server. Safe to run twice.
# Finds Prodim Factory Door Pro, what it is built with, where it keeps its projects,
# whether it has any command line options, who is signed in to the desktop,
# and samples the Customer Orders folder naming. Output goes to the run log.

$ErrorActionPreference = 'Continue'
function Head($t){ Write-Host ""; Write-Host "==== $t ====" }

Head 'Who and where'
Write-Host "User: $env:USERDOMAIN\$env:USERNAME  Machine: $env:COMPUTERNAME"
try { (quser 2>&1) | ForEach-Object { Write-Host "  $_" } } catch { Write-Host "  quser failed: $_" }

Head 'Installed programs matching Prodim / Factory / Proliner'
$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
$apps = Get-ItemProperty $keys -ErrorAction SilentlyContinue |
  Where-Object { "$($_.DisplayName) $($_.Publisher)" -match 'Prodim|Factory ?Door|Proliner' }
$apps | ForEach-Object { Write-Host "  $($_.DisplayName) | $($_.DisplayVersion) | $($_.Publisher) | $($_.InstallLocation) | $($_.UninstallString)" }

Head 'Shortcuts'
$lnkDirs = "$env:ProgramData\Microsoft\Windows\Start Menu", "$env:PUBLIC\Desktop",
           "C:\Users\*\Desktop", "C:\Users\*\AppData\Roaming\Microsoft\Windows\Start Menu"
$sh = New-Object -ComObject WScript.Shell
$targets = @()
Get-ChildItem $lnkDirs -Recurse -Filter *.lnk -ErrorAction SilentlyContinue |
  Where-Object { $_.Name -match 'Prodim|Factory Door|Proliner' } | ForEach-Object {
    $l = $sh.CreateShortcut($_.FullName)
    Write-Host "  $($_.FullName) -> $($l.TargetPath) $($l.Arguments)"
    if ($l.TargetPath) { $targets += $l.TargetPath }
  }

Head 'Program folders'
$dirs = @()
foreach ($a in $apps) { if ($a.InstallLocation) { $dirs += $a.InstallLocation } }
foreach ($t in $targets) { $dirs += (Split-Path $t -Parent) }
foreach ($root in 'C:\Program Files', 'C:\Program Files (x86)', 'D:\Program Files', 'D:\Program Files (x86)') {
  Get-ChildItem $root -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match 'Prodim|Factory|Proliner' } | ForEach-Object { $dirs += $_.FullName }
}
$dirs = $dirs | Where-Object { $_ } | Sort-Object -Unique
foreach ($d in $dirs) {
  Write-Host "  -- $d"
  Get-ChildItem $d -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 150 | ForEach-Object {
    Write-Host ("     {0,10}  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd'), $_.FullName.Substring($d.Length))
  }
}

Head 'Main programs: .NET or not, version, command line hints'
$exes = @()
foreach ($d in $dirs) { $exes += Get-ChildItem $d -Recurse -Filter *.exe -ErrorAction SilentlyContinue }
foreach ($e in ($exes | Sort-Object FullName -Unique)) {
  $vi = $e.VersionInfo
  $net = $false
  try { [Reflection.AssemblyName]::GetAssemblyName($e.FullName) | Out-Null; $net = $true } catch {}
  Write-Host "  $($e.FullName)  ver $($vi.FileVersion)  product '$($vi.ProductName)'  dotnet=$net"
  if ($e.Length -lt 60MB) {
    $bytes = [IO.File]::ReadAllBytes($e.FullName)
    $txt = [Text.Encoding]::Unicode.GetString($bytes) + [Text.Encoding]::ASCII.GetString($bytes)
    $hits = [regex]::Matches($txt, '(?i)(?:^|[^\w])((?:/|-{1,2})(?:export|xml|pdf|import|prld|silent|batch|auto|cmd|headless|project|file|open)\w*)') |
      ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique | Select-Object -First 40
    if ($hits) { Write-Host "     possible switches: $($hits -join '  ')" }
    $hits2 = [regex]::Matches($txt, '(?i)(GetCommandLineArgs|CommandLine|args\[)') | ForEach-Object { $_.Value } | Sort-Object -Unique
    if ($hits2) { Write-Host "     reads command line: $($hits2 -join ', ')" }
  }
}
Get-ChildItem ($dirs) -Recurse -Include *.config, *.ini, *.json, *.xml -File -ErrorAction SilentlyContinue |
  Where-Object { $_.Length -lt 20KB } | Select-Object -First 10 | ForEach-Object {
    Write-Host "  -- config $($_.FullName)"
    Get-Content $_.FullName -TotalCount 60 | ForEach-Object {
      $line = $_ -replace '(?i)(password|pwd|key|secret)\s*=\s*[^;"]+', '$1=HIDDEN'
      Write-Host "     $line"
    }
  }

Head 'Where projects are kept (data files)'
$dataRoots = "C:\ProgramData", "C:\Users\*\AppData\Local", "C:\Users\*\AppData\Roaming", "C:\Users\*\Documents"
foreach ($r in $dataRoots) {
  Get-ChildItem $r -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match 'Prodim|Factory|Proliner' } | ForEach-Object {
      Write-Host "  -- $($_.FullName)"
      Get-ChildItem $_.FullName -Recurse -File -ErrorAction SilentlyContinue |
        Sort-Object Length -Descending | Select-Object -First 25 | ForEach-Object {
          Write-Host ("     {0,12}  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm'), $_.FullName)
        }
    }
}

Head 'Running now'
Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'Prodim|Factory|Proliner|Door' } |
  ForEach-Object { Write-Host "  $($_.ProcessName) pid $($_.Id) session $($_.SessionId) $($_.Path)" }

Head 'Customer Orders folder naming'
$co = 'D:\ServerFolders\Customer Quotations and Designs\Customer Orders'
Get-ChildItem $co -Directory -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "  $($_.Name)" }
foreach ($y in '2025', '2026') {
  Get-ChildItem (Join-Path $co $y) -Directory -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "  $y\$($_.Name)" }
}
$dec = Join-Path $co '2026\12 December'
Write-Host "  -- $dec"
Get-ChildItem $dec -Directory -ErrorAction SilentlyContinue | Select-Object -First 80 | ForEach-Object { Write-Host "     $($_.Name)" }
Head 'What a finished order folder holds (Wendland, October)'
Get-ChildItem (Join-Path $co '2026\10 October') -Directory -Filter '*Wendland*' -ErrorAction SilentlyContinue | ForEach-Object {
  Get-ChildItem $_.FullName -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
    Write-Host ("     {0,10}  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm'), $_.FullName.Substring($co.Length))
  }
}
Head 'File types across December order folders'
Get-ChildItem $dec -Recurse -File -ErrorAction SilentlyContinue | Group-Object Extension |
  Sort-Object Count -Descending | ForEach-Object { Write-Host "  $($_.Name)  $($_.Count)" }
Write-Host ""
Write-Host "Done. Nothing was changed."
