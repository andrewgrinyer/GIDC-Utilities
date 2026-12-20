# READ ONLY. Runs the front end code reader (gidc-access-front-end-code.ps1: a COPY,
# objects imported into an empty database, nothing of the front end runs), keeps the
# text in C:\GIDC\front-end-code, then prints every line that mentions -Pattern,
# with a little context, so the office's own sums can be read (Andrew 20 Dec 2026:
# what fills DoorPanelCutHeight on GDL lines, and does the supplier order email use it).
param([string] $Pattern = "PanelCut", [int] $Context = 6, [string] $FrontEnd = "", [switch] $Reuse)
$ErrorActionPreference = "Stop"
$keep = "C:\GIDC\front-end-code"
if (-not $Reuse -or -not (Test-Path -LiteralPath $keep)) {
  $tmp = Join-Path $env:TEMP ("gidc-fe-run-" + (Get-Date -Format "yyyyMMddHHmmss"))
  New-Item -ItemType Directory -Path $tmp -Force | Out-Null
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot "gidc-access-front-end-code.ps1") -Destination $tmp
  $a = @{}; if ($FrontEnd) { $a.FrontEnd = $FrontEnd }
  & (Join-Path $tmp "gidc-access-front-end-code.ps1") @a
  if (Test-Path -LiteralPath $keep) { Remove-Item -LiteralPath $keep -Recurse -Force }
  Copy-Item -LiteralPath (Join-Path $tmp "access-front-end-code") -Destination $keep -Recurse
  if (Test-Path (Join-Path $tmp "access-front-end-summary.txt")) { Get-Content (Join-Path $tmp "access-front-end-summary.txt") | Select-Object -First 40 }
}
"== files: " + (Get-ChildItem -LiteralPath $keep -Recurse -File).Count
foreach ($f in Get-ChildItem -LiteralPath $keep -Recurse -File) {
  $lines = Get-Content -LiteralPath $f.FullName
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match $Pattern) {
      "---- " + $f.FullName.Substring($keep.Length + 1) + " line " + ($i + 1)
      $lo = [Math]::Max(0, $i - $Context); $hi = [Math]::Min($lines.Count - 1, $i + $Context)
      for ($k = $lo; $k -le $hi; $k++) { "{0,5}: {1}" -f ($k + 1), $lines[$k] }
    }
  }
}
