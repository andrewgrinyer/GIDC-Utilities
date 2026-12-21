# Makes "Front End - Versions\2026-12-21 v2.9.4.1 PROD NP\Grinyer.accdb" as a plain file copy of 2.9.4
# (21 Dec 2026, hardware email to Elmira; Andrew edits the one code line by hand because the
# VBA project is password protected). Removes the earlier unchanged attempt folder.
# Only copies; the 2.9.4 source is not changed. Safe to run twice: an existing 2.9.4.1 file is kept.
$v = "D:\ServerFolders\GIDC Database\Front End - Versions"
$src = Join-Path $v "2026-09-22 v2.9.4 PROD NP\Grinyer.accdb"
$old = Join-Path $v "2026-12-21 v2.9.4 PROD NP Elmira hardware email"
$dir = Join-Path $v "2026-12-21 v2.9.4.1 PROD NP"
if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force; "removed $old" }
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$dst = Join-Path $dir "Grinyer.accdb"
if (-not (Test-Path -LiteralPath $dst)) { Copy-Item -LiteralPath $src -Destination $dst; "copied to $dst" } else { "kept existing $dst" }
Get-ChildItem -LiteralPath $dir | Select-Object Name, Length, LastWriteTime | Format-Table | Out-String
(Get-FileHash -LiteralPath $src).Hash + "  2.9.4"; (Get-FileHash -LiteralPath $dst).Hash + "  2.9.4.1"
