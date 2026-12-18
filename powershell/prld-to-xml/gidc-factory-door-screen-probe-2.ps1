# READ ONLY. Safe to run twice. Clicks nothing, types nothing, changes nothing.
# Second look at the Factory Door Pro screen. The first check found Windows UI
# Automation sees only the outer window. This one tries the other ways Windows
# can see inside a program (raw UI Automation tree, the older MSAA way, child
# windows) and takes a picture of the window so the robot can find its buttons.
# Result: C:\GIDC\probe\factory-door-screen-2.txt plus fdp-1.png, fdp-2.png.

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies Accessibility -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using Accessibility;
public static class GidcLook {
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc f, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  public static List<string> Children(IntPtr top){
    var r = new List<string>();
    EnumChildWindows(top, (h, l) => { var c = new StringBuilder(256); var t = new StringBuilder(256);
      GetClassName(h, c, 256); GetWindowText(h, t, 256); r.Add(h.ToString() + " class=" + c + " text=" + t); return true; }, IntPtr.Zero);
    return r;
  }
  public static List<string> Msaa(IntPtr h, int maxDepth){
    var r = new List<string>();
    Guid iid = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71"); object o;
    int hr = AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref iid, out o);
    if (hr != 0 || o == null){ r.Add("MSAA: no object, hr=" + hr); return r; }
    Walk((IAccessible)o, 0, maxDepth, r); return r;
  }
  static void Walk(IAccessible a, int d, int max, List<string> r){
    if (d > max || r.Count > 3000) return;
    string name = "", role = "", state = ""; int n = 0;
    try { name = a.get_accName(0); } catch {}
    try { role = Convert.ToString(a.get_accRole(0)); } catch {}
    try { state = Convert.ToString(a.get_accState(0)); } catch {}
    try { n = a.accChildCount; } catch {}
    int x=0,y=0,w=0,hh=0; try { a.accLocation(out x, out y, out w, out hh, 0); } catch {}
    r.Add(new string(' ', d*2) + "role=" + role + " name='" + name + "' kids=" + n + " rect=" + x + "," + y + "," + w + "," + hh);
    if (n <= 0) return;
    var kids = new object[n]; int got;
    try { AccessibleChildren(a, 0, n, kids, out got); } catch { return; }
    for (int i = 0; i < got; i++){
      var k = kids[i] as IAccessible;
      if (k != null) Walk(k, d+1, max, r);
      else { string nm = ""; try { nm = a.get_accName(kids[i]); } catch {} r.Add(new string(' ', (d+1)*2) + "item " + kids[i] + " name='" + nm + "'"); }
    }
  }
}
'@

$AE = [System.Windows.Automation.AutomationElement]
$out = New-Object System.Collections.Generic.List[string]
function Say($t){ Write-Host $t; $out.Add([string]$t) }
$dir = 'C:\GIDC\probe'
New-Item -ItemType Directory -Force -Path $dir -ErrorAction SilentlyContinue | Out-Null

function Snapshot($title, $png){
  Say ""; Say "==== $title  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===="
  $me = (Get-Process -Id $PID).SessionId
  $p = Get-Process -Name 'Prodim Factory Door Pro' -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $me } | Select-Object -First 1
  if (-not $p) { Say 'Factory Door Pro is not open in this desktop.'; return $false }
  $cond = New-Object System.Windows.Automation.PropertyCondition($AE::ProcessIdProperty, $p.Id)
  $wins = $AE::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
  foreach ($w in $wins) {
    $h = [IntPtr]$w.Current.NativeWindowHandle
    $r = $w.Current.BoundingRectangle
    Say "Window '$($w.Current.Name)' handle $h rect $([int]$r.X),$([int]$r.Y),$([int]$r.Width),$([int]$r.Height)"
    $all = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    Say "UI Automation descendants: $($all.Count)"
    $i = 0; foreach ($e in $all) { if ($i++ -ge 300) { break }; $c = $e.Current; $b = $c.BoundingRectangle
      Say "  [$($c.ControlType.ProgrammaticName -replace 'ControlType.','')] '$($c.Name)' class='$($c.ClassName)' rect=$([int]$b.X),$([int]$b.Y),$([int]$b.Width),$([int]$b.Height)" }
    $raw = [System.Windows.Automation.TreeWalker]::RawViewWalker.GetFirstChild($w)
    Say "Raw view first child: $(if ($raw) { $raw.Current.ControlType.ProgrammaticName + ' ' + $raw.Current.Name } else { 'none' })"
    Say "Child windows:"; [GidcLook]::Children($h) | Select-Object -First 100 | ForEach-Object { Say "  $_" }
    Say "MSAA tree:"; [GidcLook]::Msaa($h, 10) | Select-Object -First 1500 | ForEach-Object { Say "  $_" }
    try {
      $bmp = New-Object System.Drawing.Bitmap([int]$r.Width, [int]$r.Height)
      $g = [System.Drawing.Graphics]::FromImage($bmp); $dc = $g.GetHdc()
      [void][GidcLook]::PrintWindow($h, $dc, 2); $g.ReleaseHdc($dc); $g.Dispose()
      $bmp.Save((Join-Path $dir $png), [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
      Say "Picture saved $png"
    } catch { Say "Picture failed: $_" }
  }
  return $true
}

Say "User $env:USERNAME, session $((Get-Process -Id $PID).SessionId), screen $([System.Windows.Forms.Screen]::PrimaryScreen.Bounds)"
if (Snapshot 'Snapshot 1: Project List' 'fdp-1.png') {
  Write-Host ""
  Write-Host "Now open any project in Factory Door Pro (double click it) so you see its door list."
  Read-Host  "Then come back to this window and press Enter"
  [void](Snapshot 'Snapshot 2: a project open' 'fdp-2.png')
}
$out | Set-Content (Join-Path $dir 'factory-door-screen-2.txt') -Encoding UTF8
Write-Host "Saved in $dir"
Read-Host "Done, nothing was changed. Press Enter to close"
