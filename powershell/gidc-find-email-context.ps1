# READ ONLY. Shows the text around a word inside the newest Access front end file
# (21 Dec 2026, hardware order email). Reads bytes only, opens nothing in Access, writes nothing.
param([string] $Find = "jrdsupply", [string] $FrontDir = "\\SVR-GDDC\GIDC Database\Front End - Versions")
$f = Get-ChildItem -Path $FrontDir -Recurse -Filter Grinyer.accdb | Sort-Object LastWriteTime -Descending | Select-Object -First 1
"FILE $($f.FullName)"
$b = [IO.File]::ReadAllBytes($f.FullName)
$a = [Text.Encoding]::GetEncoding(1252).GetString($b)
$i = 0
while (($i = $a.IndexOf($Find, $i, [StringComparison]::OrdinalIgnoreCase)) -ge 0) {
  $s = [Math]::Max(0, $i - 2500); $t = $a.Substring($s, [Math]::Min(4000, $a.Length - $s))
  "---- at $i"; ($t -replace '[^\x20-\x7E\r\n\t]', '.') ; $i += $Find.Length
}
"---- other email addresses in the file"
[regex]::Matches($a, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}') | ForEach-Object { $_.Value } | Sort-Object -Unique
"---- mentions of Elmira, SendObject, Outlook"
foreach ($w in @("elmira","SendObject","Outlook.Application","sMailToAddress")) { "$w : " + ([regex]::Matches($a, [regex]::Escape($w), 'IgnoreCase')).Count }
