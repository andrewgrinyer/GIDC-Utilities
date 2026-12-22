# READ ONLY (Mode=Read). Handle supplier tool, 22 Dec 2026: every order note about
# hardware / handles on the open handle orders, with its date and who wrote it.
param([string] $Database = "\\SVR-GDDC\GIDC Database\Grinyer_be.accdb")
$ErrorActionPreference = "Stop"
$cn = New-Object -ComObject ADODB.Connection
$cn.Open("Provider=Microsoft.ACE.OLEDB.12.0;Data Source=$Database;Mode=Read;")
function Rows($sql) { $rs = New-Object -ComObject ADODB.Recordset; $rs.Open($sql, $cn, 0, 1); $out = @()
  while (-not $rs.EOF) { $h = [ordered]@{}; foreach ($f in $rs.Fields) { $h[$f.Name] = $f.Value }; $out += [pscustomobject]$h; $rs.MoveNext() }; $rs.Close(); return $out }
$ids = '4719,4870,5034,5071,5108,5123,5134,5153,5154,5158,5168,5169,5177,5178,5187,5189,5190,5191,5196,5207,5209,5210,5219,5235,5245,5249,5256,5262,5296'
"== OrderNotes columns"
(Rows "select top 1 * from OrderNotes")[0].PSObject.Properties.Name -join ', '
"== hardware / handle notes"
foreach ($r in (Rows "select * from OrderNotes where OrderID in ($ids) and (OrderNote alike '%hardware%' or OrderNote alike '%handle%' or OrderNote alike '%cedar%' or OrderNote alike '%jrd%')")) {
  "N " + ($r | ConvertTo-Json -Compress) }
"== def_AutoEmail"
Rows "select * from def_AutoEmail" | Format-List | Out-String -Width 300
"== ChangeHistory columns"
try { (Rows "select top 1 * from ChangeHistory")[0].PSObject.Properties.Name -join ', ' } catch { $_.Exception.Message }
"END"
$cn.Close()
