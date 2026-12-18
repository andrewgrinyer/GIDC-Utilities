# =====================================================================
#  GIDC  ·  cutting screen probe 2   (READ ONLY, 18 Dec 2026)
#
#  Probe 1 found no barcode column in the back end, so the barcode on the
#  door stickers must be made by the Access FRONT END when it prints them
#  (most likely from DoorOrderPanelID or DoorOrderID). This reads the
#  newest front end, Mode=Read, and prints every saved query whose SQL
#  mentions a barcode, label, sticker or the panel id, plus the names of
#  its reports, so the sticker report and its barcode expression can be
#  found. It also lists the files in the NEWman order folder (the sample
#  Andrew sent) with the folder's own name hidden, since it holds an address.
#
#  READ ONLY. Nothing is changed or sent. Query SQL holds no customer data.
# =====================================================================
param(
  [string] $FrontEnds = "\\SVR-GDDC\GIDC Database\Front End - Versions",
  [string] $OrdersRoot = "D:\ServerFolders\Customer Quotations and Designs\Customer Orders"
)
$ErrorActionPreference = "Stop"
function Say($m, $c = "Gray") { Write-Host $m -ForegroundColor $c }

$fe = Get-ChildItem -LiteralPath $FrontEnds -Recurse -Include *.accdb, *.accde, *.mdb -ErrorAction SilentlyContinue |
      Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $fe) { Say "No front end found under $FrontEnds" "Red" } else {
  Say ("Front end: {0} ({1:yyyy-MM-dd})" -f $fe.Name, $fe.LastWriteTime) "Cyan"
  $tmp = Join-Path $env:TEMP ("gidc-fe-copy-" + [guid]::NewGuid().ToString("N") + $fe.Extension)
  Copy-Item -LiteralPath $fe.FullName -Destination $tmp      # read a copy, so the real file is never opened
  $cn = New-Object -ComObject ADODB.Connection
  $ok = $false
  foreach ($ver in "16.0", "12.0") { try { $cn.Open("Provider=Microsoft.ACE.OLEDB.$ver;Data Source=$tmp;Mode=Read"); $ok = $true; break } catch { } }
  if (-not $ok) { Say "Could not open the front end copy" "Red" } else {
    try {
      $pat = '(?i)bar.?code|label|sticker|DoorOrderPanelID|code128|code39|\"\*\"|''\*'''
      foreach ($kind in @(@(23, "VIEW_DEFINITION"), @(16, "PROCEDURE_DEFINITION"))) {
        try {
          $rs = $cn.OpenSchema($kind[0])
          while (-not $rs.EOF) {
            $nm = "" + $rs.Fields.Item($(if ($kind[0] -eq 23) { "TABLE_NAME" } else { "PROCEDURE_NAME" })).Value
            $sql = "" + $rs.Fields.Item($kind[1]).Value
            if ($nm -match '(?i)bar|label|sticker|cut|panel' -or $sql -match $pat) {
              Say "-- query $nm" "Green"
              Say ($sql -replace '\s+', ' ')
            }
            $rs.MoveNext()
          }
          $rs.Close()
        } catch { Say "schema $($kind[0]): $($_.Exception.Message)" "Yellow" }
      }
      try {
        $rs = $cn.Execute("select Name, Type from MSysObjects where Type in (-32764, -32768, -32761) order by Type, Name")
        $names = @(); while (-not $rs.EOF) { $names += ("{0}:{1}" -f $rs.Fields.Item(1).Value, $rs.Fields.Item(0).Value); $rs.MoveNext() }; $rs.Close()
        Say "-- reports (-32764), forms (-32768), modules (-32761):" "Green"
        Say ($names -join ", ")
      } catch { Say "MSysObjects: $($_.Exception.Message)" "Yellow" }
    } finally { $cn.Close() }
  }
  Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
}

Say ""; Say "== NEWman sample folder ==" "Cyan"
$hits = @(Get-ChildItem -LiteralPath (Join-Path $OrdersRoot "2026") -Directory -ErrorAction SilentlyContinue |
          ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue } |
          Where-Object { $_.Name -match '(?i)newman' })
Say "folders matching: $($hits.Count)"
foreach ($h in $hits) {
  Say ("in month folder: " + $h.Parent.Name)
  foreach ($f in (Get-ChildItem -LiteralPath $h.FullName -Recurse -File -ErrorAction SilentlyContinue)) {
    Say ("   <order folder>" + $f.FullName.Substring($h.FullName.Length) + ("   {0:N0} bytes {1:yyyy-MM-dd HH:mm}" -f $f.Length, $f.LastWriteTime))
  }
}
Say ""; Say "Read only. Nothing was changed or sent." "Cyan"
