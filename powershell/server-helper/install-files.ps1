# =====================================================================
#  GIDC  :  copy files from GitHub onto the server, keeping a backup
#
#    -From  folder or file inside the repo (e.g. powershell/server-helper)
#    -To    folder on the server; only under C:\GIDC or
#           D:\ServerFolders\Software\PowerShell Utilities
#    -Files optional, comma separated file names to copy (default: all files
#           directly in -From, not sub folders)
#
#  Every file it replaces is first copied to
#  C:\GIDC\install-backups\<date time>\ so any install can be put back.
#  It never deletes a file. Run by the "Server" GitHub Action, which sets
#  GIDC_REPO to the downloaded branch.
# =====================================================================
param(
  [Parameter(Mandatory = $true)] [string] $From,
  [Parameter(Mandatory = $true)] [string] $To,
  [string] $Files = ''
)
$ErrorActionPreference = 'Stop'
$repo = if ($env:GIDC_REPO) { $env:GIDC_REPO } else { (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path }
$allowed = @('C:\GIDC', 'D:\ServerFolders\Software\PowerShell Utilities')
$dest = [IO.Path]::GetFullPath($To).TrimEnd('\')
if (-not ($allowed | Where-Object { $dest -eq $_ -or $dest.StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase) })) {
  Write-Host "Refused: $dest is not under C:\GIDC or the PowerShell Utilities folder." -ForegroundColor Red; exit 1
}
$src = Join-Path $repo ($From -replace '/', '\')
if (Test-Path -LiteralPath $src -PathType Leaf) { $items = @(Get-Item -LiteralPath $src) }
elseif (Test-Path -LiteralPath $src) { $items = @(Get-ChildItem -LiteralPath $src -File) }
else { Write-Host "Not in the branch: $From" -ForegroundColor Red; exit 1 }
if ($Files) {
  $want = $Files.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
  $items = @($items | Where-Object { $want -contains $_.Name })
  $missing = @($want | Where-Object { -not ($items.Name -contains $_) })
  if ($missing) { Write-Host ("Not in the branch: " + ($missing -join ', ')) -ForegroundColor Red; exit 1 }
}
if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
$backup = Join-Path 'C:\GIDC\install-backups' ((Get-Date).ToString('yyyy-MM-dd_HHmmss') + '\' + ($dest -replace '[:\\ ]+', '_'))
$n = 0
foreach ($f in $items) {
  $target = Join-Path $dest $f.Name
  if (Test-Path -LiteralPath $target) {
    if ((Get-FileHash -LiteralPath $target).Hash -eq (Get-FileHash -LiteralPath $f.FullName).Hash) { Write-Host "  same already  $($f.Name)"; continue }
    if (-not (Test-Path -LiteralPath $backup)) { New-Item -ItemType Directory -Path $backup -Force | Out-Null }
    Copy-Item -LiteralPath $target -Destination (Join-Path $backup $f.Name) -Force
    Write-Host "  replaced      $($f.Name)  (old copy in $backup)"
  } else { Write-Host "  new           $($f.Name)" }
  Copy-Item -LiteralPath $f.FullName -Destination $target -Force
  $n++
}
Write-Host "$n file(s) installed into $dest."
exit 0
