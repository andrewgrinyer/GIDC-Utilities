# READ ONLY. Safe to run twice. Prints the screen check results and the window pictures (base64) to the log.
$d = 'C:\GIDC\probe'
Get-ChildItem $d | Format-Table Name, Length, LastWriteTime -Auto | Out-String | Write-Host
Get-Content (Join-Path $d 'factory-door-screen-2.txt') -ErrorAction SilentlyContinue | Select-Object -First 1200 | ForEach-Object { Write-Host "T $_" }
foreach ($p in 'fdp-1.png', 'fdp-2.png') {
  $f = Join-Path $d $p
  if (Test-Path $f) { Write-Host "FILE $p"; [Convert]::ToBase64String([IO.File]::ReadAllBytes($f)) -split '(.{2000})' | Where-Object { $_ } | ForEach-Object { Write-Host "B64 $_" } }
}
