# READ ONLY. Shows the end of the supplier sync log and whether the program runs.
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*gidc-supplier-sync.ps1*' } | ForEach-Object { "running pid $($_.ProcessId): $($_.CommandLine)" }
$f = 'C:\GIDC\logs\supplier-sync.log'
if (Test-Path -LiteralPath $f) { Get-Content -LiteralPath $f -Tail 30 } else { "no log yet at $f" }
Get-ChildItem 'C:\GIDC\logs' -Filter '*live*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 | ForEach-Object { "== $($_.Name)"; Get-Content $_.FullName -Tail 15 | Select-String -Pattern 'supplier' }
