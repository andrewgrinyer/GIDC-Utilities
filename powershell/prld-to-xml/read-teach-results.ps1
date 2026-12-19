# READ ONLY. Safe to run twice. Prints what teach mode saved (pictures as base64) and the robot's log.
$dirs = @(Get-ChildItem 'C:\Users' -Directory -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'prld-robot' } | Where-Object { Test-Path $_ })
$dirs += 'C:\GIDC\prld-robot'
foreach ($d in $dirs) {
  Write-Host "DIR $d"
  Get-ChildItem $d -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ("  {0,9}  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $_.FullName) }
  Get-ChildItem $d -Recurse -Include *.log, *.txt -File -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "TEXT $($_.FullName)"; Get-Content $_.FullName -Tail 60 | ForEach-Object { Write-Host "T $_" } }
  Get-ChildItem $d -Recurse -Filter *.png -File -ErrorAction SilentlyContinue | ForEach-Object {
    Write-Host "FILE $($_.Name)"
    [Convert]::ToBase64String([IO.File]::ReadAllBytes($_.FullName)) -split '(.{4000})' | Where-Object { $_ } | ForEach-Object { Write-Host "B64 $_" }
  }
}
quser 2>&1 | ForEach-Object { Write-Host "Q $_" }
Get-Process -Name 'Prodim Factory Door Pro' -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "FDP pid $($_.Id) session $($_.SessionId)" }
