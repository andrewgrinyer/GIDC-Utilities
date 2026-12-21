# READ ONLY. Status after the hardware email copy run (21 Dec 2026): Access processes, output folder.
"== MSACCESS processes"; Get-Process MSACCESS -EA 0 | Select-Object Id, StartTime, SessionId | Format-Table | Out-String
$d = "D:\ServerFolders\GIDC Database\Front End - Versions"
"== $d"; Get-ChildItem -LiteralPath $d | Select-Object Name, LastWriteTime | Format-Table | Out-String
"== output folder"; Get-ChildItem -LiteralPath (Join-Path $d "2026-12-21 v2.9.4 PROD NP Elmira hardware email") -EA 0 | Select-Object Name, Length, LastWriteTime | Format-Table | Out-String
"== runner diag (last lines)"; $g = Get-ChildItem "C:\GIDC\runner\_diag" -Filter "Runner_*.log" -EA 0 | Sort-Object LastWriteTime -Descending | Select-Object -First 2
foreach ($f in $g) { "-- $($f.Name)"; Get-Content $f.FullName -Tail 1500 | Select-String "20:2|20:3|Error|lost|Exit|restart" | Select-Object -Last 25 | ForEach-Object { $_.Line } }
