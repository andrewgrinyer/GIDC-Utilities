# READ ONLY. Safe to run twice. Checks the prld-to-xml scripts parse and their C# compiles. Runs nothing else.
$ErrorActionPreference = 'Continue'
Get-ChildItem $PSScriptRoot -Filter *.ps1 | ForEach-Object {
  $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$e)
  Write-Host "$($_.Name): parse errors $($e.Count)"; $e | ForEach-Object { Write-Host "   $_ (line $($_.Extent.StartLineNumber))" }
  $src = Get-Content $_.FullName -Raw
  $m = [regex]::Match($src, "(?s)-TypeDefinition @'\r?\n(.*?)\r?\n'@")
  if ($m.Success) {
    try { Add-Type -ReferencedAssemblies Accessibility, System.Drawing, System.Windows.Forms -TypeDefinition $m.Groups[1].Value -ErrorAction Stop; Write-Host "   C# compiled OK" }
    catch { Write-Host "   C# FAILED: $_" }
  }
}
