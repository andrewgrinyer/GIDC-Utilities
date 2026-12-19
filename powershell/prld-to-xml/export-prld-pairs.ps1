# READ ONLY. Safe to run twice. Copies every 2026 .prld that has Factory Door Pro's .xml beside it
# into one zip in the runner's temp folder and prints it (base64) to the log, so the PRLD converter
# can be checked against Factory Door Pro on real orders. Nothing in the order folders changes.
param([string] $Root = 'D:\ServerFolders\Customer Quotations and Designs\Customer Orders\2026', [int] $Max = 800)
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$zipPath = Join-Path $env:TEMP 'gidc-prld-pairs.zip'
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
$z = [IO.Compression.ZipFile]::Open($zipPath, 'Create')
$n = 0
foreach ($f in Get-ChildItem $Root -Recurse -Filter *.prld -ErrorAction SilentlyContinue) {
  $x = Join-Path $f.DirectoryName ($f.BaseName + '.xml')
  if (-not (Test-Path -LiteralPath $x)) { continue }
  $n++; if ($n -gt $Max) { break }
  [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $f.FullName, ('{0:D4}/{1}' -f $n, $f.Name))
  [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $x, ('{0:D4}/{1}' -f $n, ($f.BaseName + '.xml')))
}
$z.Dispose()
Write-Host "PAIRS $n, zip $((Get-Item $zipPath).Length) bytes"
[Convert]::ToBase64String([IO.File]::ReadAllBytes($zipPath)) -split '(.{4000})' | Where-Object { $_ } | ForEach-Object { Write-Host "B64 $_" }
Remove-Item $zipPath -Force
