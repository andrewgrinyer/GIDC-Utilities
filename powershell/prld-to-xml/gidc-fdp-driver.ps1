# GIDC PRLD robot: driving Prodim Factory Door Pro 3.0.3.
# Dot sourced by gidc-prld-robot.ps1. Must run inside a signed in Windows
# desktop (the GIDC Robot account), never as a background service: the
# program has to be on a screen to be clicked.
#
# WHY BY PICTURE
# Factory Door Pro is a Qt program that tells Windows nothing about its
# buttons (checked 16 Dec 2026: UI Automation, MSAA and child windows all
# empty). So the robot takes a picture of the window, finds a button by a
# small picture of it (powershell/prld-to-xml/buttons/*.png, cut from the
# robot's own screen in teach mode) and clicks the middle of it. The Windows
# Open, Save and Select Folder boxes the program opens ARE readable, so those
# are filled in properly by name, and the Save box's suggested file name is
# read back to prove the right project was picked.

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
if (-not ('GidcFdp' -as [type])) {
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class GidcFdp {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
  // 19 Dec: the robot sees and clicks Factory Door Pro at 100% (96 DPI), the
  // size the button pictures were taught at, whatever the screen's scaling.
  // Factory Door Pro is started DPI unaware (Start-Fdp), and this thread is
  // made unaware too, so window sizes, pictures and clicks all agree.
  [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr d, int id);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, System.Text.StringBuilder l);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc f, IntPtr l);
  static string Cls(IntPtr h){ var b = new System.Text.StringBuilder(64); GetClassName(h, b, 64); return b.ToString(); }
  // 19 Dec: in the robot's session the Open box's parts show to UI
  // Automation only as plain panes, so the file name box is reached the
  // old Windows way: control 1148 (or 1152) of the box, its Edit inside.
  public static IntPtr NameEdit(IntPtr dlg){
    foreach (int id in new int[]{ 1148, 1152 }){
      IntPtr c = GetDlgItem(dlg, id); if (c == IntPtr.Zero) continue;
      if (Cls(c) == "Edit") return c;
      IntPtr found = IntPtr.Zero;
      EnumChildWindows(c, (h, l) => { if (Cls(h) == "Edit"){ found = h; return false; } return true; }, IntPtr.Zero);
      if (found != IntPtr.Zero) return found;
    }
    // 19 Dec: a folder picker ("Export Project XML") has a "Folder:" box that
    // is not 1148/1152: take the last showing Edit inside a ComboBox (the
    // address bar's own Edit stays hidden until it is clicked).
    IntPtr last = IntPtr.Zero;
    EnumChildWindows(dlg, (h, l) => { if (Cls(h) == "Edit" && IsWindowVisible(h)){ var p = GetParent(h); if (p != IntPtr.Zero && Cls(p) == "ComboBox") last = h; } return true; }, IntPtr.Zero);
    return last;
  }
  [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
  public static bool SetName(IntPtr dlg, string text){ var e = NameEdit(dlg); if (e == IntPtr.Zero) return false; SendMessage(e, 0x000C, IntPtr.Zero, text); return true; }
  // 20 Dec: a name put in by WM_SETTEXT kept the box's own folder (Mayer's
  // XML landed in the last order's folder), so the path is typed into the
  // box's own Edit as characters, as a person would. A Windows Edit takes
  // posted characters without being in front.
  public static bool TypeName(IntPtr dlg, string text){
    var e = NameEdit(dlg); if (e == IntPtr.Zero) return false;
    SendMessage(e, 0x000C, IntPtr.Zero, "");
    foreach (char c in text){ PostMessage(e, 0x0102, (IntPtr)c, (IntPtr)1); System.Threading.Thread.Sleep(15); }
    System.Threading.Thread.Sleep(400);
    return true;
  }
  public static string GetName(IntPtr dlg){ var e = NameEdit(dlg); if (e == IntPtr.Zero) return null; var b = new System.Text.StringBuilder(1024); SendMessage(e, 0x000D, (IntPtr)1024, b); return b.ToString(); }
  public static void Command(IntPtr dlg, int id){ PostMessage(dlg, 0x0111, (IntPtr)id, IntPtr.Zero); }
  // 20 Dec: "Confirm Save As" is a task dialog (no button windows): TDM_CLICK_BUTTON presses Yes without the keyboard.
  public static void TaskButton(IntPtr dlg, int id){ PostMessage(dlg, 0x0466, (IntPtr)id, IntPtr.Zero); }
  public static void PostMessageClose(IntPtr h){ PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero); }
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
  [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
  // 19 Dec: Windows refused to bring Factory Door Pro to the front for the
  // robot (title bar grey, the click went nowhere). The usual ways round:
  // a tap of Alt, and borrowing the front window's input for a moment.
  public static bool Front(IntPtr h){
    if (IsIconic(h)) ShowWindow(h, 9);
    bool zoomed = IsZoomed(h);
    if (GetForegroundWindow() == h) return true;
    keybd_event(0x12, 0, 0, UIntPtr.Zero); keybd_event(0x12, 0, 2, UIntPtr.Zero);
    uint me = GetCurrentThreadId(), fg = GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero);
    bool att = fg != 0 && fg != me && AttachThreadInput(me, fg, true);
    BringWindowToTop(h); SetForegroundWindow(h);
    if (att) AttachThreadInput(me, fg, false);
    System.Threading.Thread.Sleep(200);
    if (GetForegroundWindow() == h) return true;
    // Still refused: no foreground lock for the robot's own login, then
    // minimise and maximise again (Windows activates a window it restores).
    SystemParametersInfo(0x2001, 0, IntPtr.Zero, 2);
    // 20 Dec: put it back the size it was (maximising the Export PDF box moved its Export button).
    ShowWindow(h, 6); System.Threading.Thread.Sleep(300); ShowWindow(h, zoomed ? 3 : 9); System.Threading.Thread.Sleep(300);
    SetForegroundWindow(h); System.Threading.Thread.Sleep(300);
    return GetForegroundWindow() == h;
  }
  [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint a, uint b, IntPtr c, uint d);
  public static bool IsFront(IntPtr h){ return GetForegroundWindow() == h; }
  // 19 Dec: when Windows will not put Factory Door Pro in front (the robot's
  // Remote Desktop minimised), tell Qt itself that its window is active, so
  // keys posted to the window reach the list that has focus. Qt only hands
  // keys to a focused widget in an active window.
  public static void FakeActive(IntPtr h){
    PostMessage(h, 0x0086, (IntPtr)1, IntPtr.Zero);      // WM_NCACTIVATE
    PostMessage(h, 0x0006, (IntPtr)1, IntPtr.Zero);      // WM_ACTIVATE, WA_ACTIVE
    PostMessage(h, 0x0007, IntPtr.Zero, IntPtr.Zero);    // WM_SETFOCUS
    System.Threading.Thread.Sleep(300);
  }
  public static void HideConsole(){ var c = GetConsoleWindow(); if (c != IntPtr.Zero) ShowWindow(c, 6); }
  [StructLayout(LayoutKind.Sequential)] public struct PT { public int X, Y; }
  [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr h, ref PT p);
  [DllImport("user32.dll")] static extern short VkKeyScan(char c);
  [DllImport("user32.dll")] static extern uint MapVirtualKey(uint c, uint t);
  // 19 Dec: in the robot's Remote Desktop session Windows would not let the
  // robot bring Factory Door Pro to the front, so real mouse clicks and
  // typing went nowhere. These send the click and the keys straight to the
  // program's window instead; it does not need to be in front.
  static IntPtr LP(int x, int y){ return (IntPtr)((y << 16) | (x & 0xFFFF)); }
  public static void PostClick(IntPtr h, int sx, int sy, bool dbl){
    Unaware(); var p = new PT{ X = sx, Y = sy }; ScreenToClient(h, ref p); var lp = LP(p.X, p.Y);
    PostMessage(h, 0x0200, IntPtr.Zero, lp); System.Threading.Thread.Sleep(60);
    PostMessage(h, 0x0201, (IntPtr)1, lp); System.Threading.Thread.Sleep(60);
    PostMessage(h, 0x0202, IntPtr.Zero, lp);
    if (dbl){ System.Threading.Thread.Sleep(60); PostMessage(h, 0x0203, (IntPtr)1, lp); System.Threading.Thread.Sleep(60); PostMessage(h, 0x0202, IntPtr.Zero, lp); }
  }
  static IntPtr KL(uint vk, bool up){ uint sc = MapVirtualKey(vk, 0); uint l = 1u | (sc << 16); if (up) l |= 0xC0000000u; return (IntPtr)(int)l; }
  public static void PostKey(IntPtr h, int vk){
    PostMessage(h, 0x0100, (IntPtr)vk, KL((uint)vk, false)); System.Threading.Thread.Sleep(40);
    PostMessage(h, 0x0101, (IntPtr)vk, KL((uint)vk, true)); System.Threading.Thread.Sleep(40);
  }
  // 20 Dec: Ctrl+A with Factory Door Pro not in front. Qt reads Ctrl from
  // the keyboard state of its own thread, so the robot joins that thread's
  // input for a moment, marks Ctrl as held, posts Ctrl+key, then lets go.
  [DllImport("user32.dll")] static extern bool GetKeyboardState(byte[] k);
  [DllImport("user32.dll")] static extern bool SetKeyboardState(byte[] k);
  public static bool PostCtrlKey(IntPtr h, int vk){
    uint me = GetCurrentThreadId(), them = GetWindowThreadProcessId(h, IntPtr.Zero);
    bool att = them != 0 && them != me && AttachThreadInput(me, them, true);
    var old = new byte[256]; GetKeyboardState(old);
    var k = (byte[])old.Clone(); k[0x11] |= 0x80; k[0xA2] |= 0x80; SetKeyboardState(k);
    PostMessage(h, 0x0100, (IntPtr)0x11, KL(0x11, false)); System.Threading.Thread.Sleep(40);
    PostMessage(h, 0x0100, (IntPtr)vk, KL((uint)vk, false)); System.Threading.Thread.Sleep(40);
    PostMessage(h, 0x0101, (IntPtr)vk, KL((uint)vk, true));
    System.Threading.Thread.Sleep(500);                      // Qt reads the state while it handles the key
    var up = (byte[])old.Clone(); up[0x11] &= 0x7F; up[0xA2] &= 0x7F; SetKeyboardState(up);
    PostMessage(h, 0x0101, (IntPtr)0x11, KL(0x11, true)); System.Threading.Thread.Sleep(100);
    if (att) AttachThreadInput(me, them, false);
    return att;
  }
  public static void PostText(IntPtr h, string text){
    foreach (char c in text){
      uint vk = (uint)(VkKeyScan(c) & 0xFF);
      PostMessage(h, 0x0100, (IntPtr)vk, KL(vk, false));
      PostMessage(h, 0x0102, (IntPtr)c, KL(vk, false));
      PostMessage(h, 0x0101, (IntPtr)vk, KL(vk, true));
      System.Threading.Thread.Sleep(40);
    }
  }
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  // Every showing top level window of a process, owned popups included
  // (UI Automation files owned boxes under their owner, so a search of the
  // desktop's children missed Factory Door Pro's own boxes; 19 Dec).
  public static IntPtr[] TopWindows(int pid){
    var list = new System.Collections.Generic.List<IntPtr>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == (uint)pid && IsWindowVisible(h)){ var c = Cls(h); if (c.IndexOf("ToolTip", StringComparison.OrdinalIgnoreCase) < 0 && c.IndexOf("DropShadow", StringComparison.OrdinalIgnoreCase) < 0 && c != "IME") list.Add(h); } return true; }, IntPtr.Zero);
    return list.ToArray();
  }
  public static void Unaware(){ try { SetThreadDpiAwarenessContext((IntPtr)(-1)); } catch { } }
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  public static int[] Rect(IntPtr h){ Unaware(); RECT r; GetWindowRect(h, out r); return new int[]{ r.L, r.T, r.R - r.L, r.B - r.T }; }
  public static Bitmap Capture(IntPtr h){
    var r = Rect(h); if (r[2] <= 0 || r[3] <= 0) return null;
    var bmp = new Bitmap(r[2], r[3], PixelFormat.Format32bppArgb);
    using (var g = Graphics.FromImage(bmp)) { var dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
    return bmp;
  }
  // 19 Dec: the middle row (window y) of the picked (blue, 51 153 255) row
  // in the column at window x, at or below window y "from"; -1 when none.
  // grey: an inactive window shows the picked row light grey (240 240 240).
  public static int SelectedRowY(Bitmap b, int x, int from){ return SelectedRowY(b, x, from, false); }
  public static int SelectedRowY(Bitmap b, int x, int from, bool grey){
    int start = -1, end = -1;
    for (int y = Math.Max(0, from); y < b.Height; y++){
      var c = b.GetPixel(x, y);
      bool blue = grey ? (Math.Abs(c.R - 240) <= 3 && Math.Abs(c.G - 240) <= 3 && Math.Abs(c.B - 240) <= 3)
                       : (Math.Abs(c.R - 51) < 30 && Math.Abs(c.G - 153) < 30 && c.B > 225);
      if (blue){ if (start < 0) start = y; end = y; } else if (start >= 0 && y - end > 2) break;
    }
    return (start < 0 || end - start < 8) ? -1 : (start + end) / 2;
  }
  public static void Click(int x, int y, bool dbl){
    Unaware(); SetCursorPos(x, y); System.Threading.Thread.Sleep(80);
    for (int i = 0; i < (dbl ? 2 : 1); i++){ mouse_event(2, 0, 0, 0, UIntPtr.Zero); mouse_event(4, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(60); }
  }
  static byte[] Gray(Bitmap b, int step, out int w, out int h){
    w = b.Width / step; h = b.Height / step; var g = new byte[w * h];
    var d = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
    int stride = d.Stride; var raw = new byte[stride * b.Height]; Marshal.Copy(d.Scan0, raw, 0, raw.Length); b.UnlockBits(d);
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++){
      int s = 0; for (int yy = 0; yy < step; yy++) for (int xx = 0; xx < step; xx++){
        int o = (y * step + yy) * stride + (x * step + xx) * 4; s += (raw[o] * 29 + raw[o + 1] * 150 + raw[o + 2] * 77) >> 8; }
      g[y * w + x] = (byte)(s / (step * step)); }
    return g;
  }
  static double Diff(byte[] a, int aw, byte[] t, int tw, int th, int ox, int oy, double stopAt){
    long s = 0; long limit = (long)(stopAt * tw * th);
    for (int y = 0; y < th; y++){ int ar = (oy + y) * aw + ox, tr = y * tw;
      for (int x = 0; x < tw; x++){ s += Math.Abs(a[ar + x] - t[tr + x]); } if (s > limit) return 999; }
    return (double)s / (tw * th);
  }
  // Where the template is in the picture: {x, y, score}; score is the mean
  // grey difference (0 = identical). Coarse at a quarter size, then exact.
  public static double[] Find(Bitmap img, Bitmap tpl){
    int aw, ah, tw, th, step = 4;
    // 19 Dec: for a small, thin picture (the list header text) the coarse pass
    // (every 4th pixel) ranked the wrong place first (39 there, 8 at the right
    // place), so small pictures are searched pixel by pixel everywhere.
    if (tpl.Width * tpl.Height <= 4000){
      var A0 = Gray(img, 1, out aw, out ah); var T0 = Gray(tpl, 1, out tw, out th);
      double b0 = 60; int x0 = -1, y0 = -1;
      for (int y = 0; y + th <= ah; y++) for (int x = 0; x + tw <= aw; x++){
        double d = Diff(A0, aw, T0, tw, th, x, y, b0); if (d < b0){ b0 = d; x0 = x; y0 = y; } }
      return x0 < 0 ? new double[]{ -1, -1, 999 } : new double[]{ x0, y0, b0 };
    }
    var a = Gray(img, step, out aw, out ah); var t = Gray(tpl, step, out tw, out th);
    double best = 999; int bx = -1, by = -1;
    for (int y = 0; y + th <= ah; y++) for (int x = 0; x + tw <= aw; x++){
      double d = Diff(a, aw, t, tw, th, x, y, Math.Min(best, 60)); if (d < best){ best = d; bx = x; by = y; } }
    if (bx < 0) return new double[]{ -1, -1, 999 };
    var A = Gray(img, 1, out aw, out ah); var T = Gray(tpl, 1, out tw, out th);
    double fb = 999; int fx = -1, fy = -1;
    for (int y = Math.Max(0, by * step - step); y <= Math.Min(ah - th, by * step + step); y++)
      for (int x = Math.Max(0, bx * step - step); x <= Math.Min(aw - tw, bx * step + step); x++){
        double d = Diff(A, aw, T, tw, th, x, y, fb); if (d < fb){ fb = d; fx = x; fy = y; } }
    return new double[]{ fx, fy, fb };
  }
}
'@
}

$script:UIA = [System.Windows.Automation.AutomationElement]
$script:FdpPid = $null

function Log([string] $m) { $line = '{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $m; Write-Host $line; if ($script:LogFile) { Add-Content -LiteralPath $script:LogFile -Value $line } }

function Get-MySession { return (Get-Process -Id $PID).SessionId }
function Get-FdpProcess { Get-Process -Name 'Prodim Factory Door Pro' -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq (Get-MySession) } | Select-Object -First 1 }

# Top level windows of the program in this desktop, as UI Automation sees them
function Get-FdpWindows {
  $p = Get-FdpProcess; if (-not $p) { return @() }
  $out = @()
  foreach ($h in [GidcFdp]::TopWindows($p.Id)) { try { $out += [System.Windows.Automation.AutomationElement]::FromHandle($h) } catch { } }
  return $out
}
function Get-FdpMain {   # the biggest window with the program's name (a popup may carry the name too)
  Get-FdpWindows | Where-Object { $_.Current.Name -like 'Prodim Factory Door Pro*' } |
    Sort-Object { $r = $_.Current.BoundingRectangle; - ($r.Width * $r.Height) } | Select-Object -First 1
}
function Wait-FdpReady([int] $seconds = 60) {
  # busy shows as "(Not Responding)" in the title; ready = not busy for 2 s
  $stop = (Get-Date).AddSeconds($seconds); $calm = 0
  while ((Get-Date) -lt $stop) {
    $m = Get-FdpMain
    if ($m -and $m.Current.Name -notmatch 'Not Responding') { $calm++; if ($calm -ge 4) { return $m } } else { $calm = 0 }
    Start-Sleep -Milliseconds 500
  }
  throw "Factory Door Pro stayed busy for $seconds seconds"
}

# A fresh start every job, so it is always on the Project List screen. Only
# the copy in this desktop is ever closed; one open in somebody's own
# remote session is left alone.
function Stop-Fdp {
  $p = Get-FdpProcess
  if ($p) { Log "Closing Factory Door Pro (pid $($p.Id))"; Stop-Process -Id $p.Id -Force; Start-Sleep -Seconds 2 }
  Close-CrashBoxes
}
# Andrew 19 Dec: when somebody else has Factory Door Pro open, starting it
# here shows a popup to take the dongle over, which a normal user may do.
# Teach mode saves a picture of that popup (0-takeover-popup.png); the robot
# then presses the button in buttons\takeover.png on it.
function Get-FdpPopups { @(Get-FdpWindows | Where-Object { $_.Current.Name -notlike 'Prodim Factory Door Pro*' -or ($_.Current.BoundingRectangle.Width -lt 700 -and $_.Current.BoundingRectangle.Height -lt 500) }) }
function Start-Fdp($cfg, [switch] $Teach) {
  Stop-Fdp
  Log 'Starting Factory Door Pro'
  # 19 Dec: from a Remote Desktop with display scaling (150%) Factory Door Pro
  # drew its words half again bigger and the button pictures (taught at
  # 100%) no longer matched. Pin the program to 100% whatever the screen:
  # its own Qt settings, only for this copy, nothing changes for people.
  # Qt's own "DPI unaware" switch, and Windows' compatibility setting
  # "Override high DPI scaling: System" for this account only (HKCU), which
  # wins over the program's manifest. Windows then draws it at 100% and
  # stretches the picture, exactly as it looked when taught.
  $env:QT_QPA_PLATFORM = 'windows:dpiawareness=0'; $env:QT_ENABLE_HIGHDPI_SCALING = '0'; $env:QT_AUTO_SCREEN_SCALE_FACTOR = '0'
  try {
    $k = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
    if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
    New-ItemProperty -Path $k -Name $cfg.FdpExe -Value '~ DPIUNAWARE' -PropertyType String -Force | Out-Null
  } catch { Log "Could not set the 100% setting for Factory Door Pro: $($_.Exception.Message)" }
  Start-Process -FilePath $cfg.FdpExe -WorkingDirectory (Split-Path $cfg.FdpExe -Parent) | Out-Null
  $stop = (Get-Date).AddSeconds(90); $took = $false
  while ((Get-Date) -lt $stop) {
    $pop = Get-FdpPopups | Select-Object -First 1
    if ($pop -and -not $took) {
      $h = [IntPtr]$pop.Current.NativeWindowHandle
      Start-Sleep -Seconds 1
      $name = $pop.Current.Name
      Log "Factory Door Pro shows a popup '$name' (dongle in use elsewhere?)"
      if ($Teach) {
        $b = [GidcFdp]::Capture($h); $f = Join-Path $script:TeachDir '0-takeover-popup.png'; $b.Save($f, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
        Set-Content -LiteralPath (Join-Path $script:TeachDir '0-takeover-popup.txt') -Value ("title: " + $name + "`r`nrect: " + (([GidcFdp]::Rect($h)) -join ','))
        Write-Host "  saved $f"
        Read-Host 'Now click the button on that popup that takes Factory Door Pro over, then come back here and press Enter'
      } else {
        $file = Join-Path $script:ButtonDir 'takeover.png'
        if (-not (Test-Path -LiteralPath $file)) { throw "Factory Door Pro is in use elsewhere and the robot has no picture of the take over button yet (teach mode)" }
        $tpl = [Drawing.Bitmap]::FromFile($file); $img = [GidcFdp]::Capture($h)
        $r = [GidcFdp]::Find($img, $tpl); $img.Dispose()
        if ($r[2] -gt $script:MatchLimit) { $tpl.Dispose(); $shot = Save-Shot 'popup'; throw "Factory Door Pro showed '$name' and the take over button is not on it. Picture: $shot" }
        $rect = [GidcFdp]::Rect($h)
        [void][GidcFdp]::SetForegroundWindow($h)
        [GidcFdp]::PostClick($h, $rect[0] + $r[0] + [int]($tpl.Width / 2), $rect[1] + $r[1] + [int]($tpl.Height / 2), $false)
        $tpl.Dispose()
        Log 'Took Factory Door Pro over from the other session'
      }
      $took = $true
    }
    $m = Get-FdpMain
    if ($m -and -not (Get-FdpPopups) -and $m.Current.BoundingRectangle.Width -ge 700) { break }
    Start-Sleep -Milliseconds 500
  }
  $m = Wait-FdpReady 90
  $h = [IntPtr]$m.Current.NativeWindowHandle
  [void][GidcFdp]::ShowWindow($h, 3)          # maximised, so the buttons sit where the pictures expect
  Start-Sleep -Seconds 2
  return $h
}
function Get-FdpHandle {
  $m = Wait-FdpReady 60; $h = [IntPtr]$m.Current.NativeWindowHandle
  # Andrew 19 Dec: it opened half screen. Maximise whenever it is not.
  if (-not [GidcFdp]::IsZoomed($h)) { [void][GidcFdp]::ShowWindow($h, 3); Start-Sleep -Milliseconds 1200 }
  [void][GidcFdp]::Front($h)          # nice to have; clicks and keys are sent straight to the window anyway
  Start-Sleep -Milliseconds 300; return $h
}

function Save-Shot([string] $why) {
  try {
    $m = Get-FdpMain; if (-not $m) { return '' }
    $dir = Join-Path $script:RobotDir 'shots'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $file = Join-Path $dir ('{0} {1}.png' -f (Get-Date).ToString('yyyy-MM-dd HHmmss'), ($why -replace '[^\w ]', ''))
    $b = [GidcFdp]::Capture([IntPtr]$m.Current.NativeWindowHandle); $b.Save($file, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    return $file
  } catch { return '' }
}

# Find a button picture on the program's window and click its middle.
# Some pictures need a closer match: a greyed out (disabled) Export PDF is
# only about 13 away from the live one, so it gets its own limit.
$script:ButtonLimits = @{ 'export-pdf' = 7 }
function Find-Button([string] $name, [int] $seconds = 15) {
  $limit = if ($script:ButtonLimits.ContainsKey($name)) { [double]$script:ButtonLimits[$name] } else { $script:MatchLimit }
  $file = Join-Path $script:ButtonDir ($name + '.png')
  if (-not (Test-Path -LiteralPath $file)) { throw "The robot has no picture of '$name' yet (teach mode)" }
  $tpl = [Drawing.Bitmap]::FromFile($file)
  try {
    $stop = (Get-Date).AddSeconds($seconds)
    do {
      $h = Get-FdpHandle
      $img = [GidcFdp]::Capture($h)
      $r = [GidcFdp]::Find($img, $tpl); $img.Dispose()
      if ($r[2] -le $limit) {
        $rect = [GidcFdp]::Rect($h)
        return [pscustomobject]@{ X = $rect[0] + $r[0] + [int]($tpl.Width / 2); Y = $rect[1] + $r[1] + [int]($tpl.Height / 2); Score = $r[2]; H = $h; W = $tpl.Width; Ht = $tpl.Height }
      }
      Assert-NoSurprise "looking for '$name'"     # an error box in the way: stop now, not after the wait
      Start-Sleep -Milliseconds 700
    } while ((Get-Date) -lt $stop)
    throw "Could not find '$name' on the Factory Door Pro screen (best difference $([math]::Round($r[2],1)))"
  } finally { $tpl.Dispose() }
}
function Click-Button([string] $name, [int] $dx = 0, [int] $dy = 0, [switch] $Double) {
  $b = Find-Button $name
  [void][GidcFdp]::Front($b.H)
  Log ("Click {0}{1} at {2},{3} (difference {4:N1})" -f $name, $(if ($dx -or $dy) { " +$dx,$dy" } else { '' }), ($b.X + $dx), ($b.Y + $dy), $b.Score)
  [GidcFdp]::PostClick($b.H, $b.X + $dx, $b.Y + $dy, [bool]$Double)
  Start-Sleep -Milliseconds 600
}
# Click the first row under a list header picture (rows are 30 high, so the
# middle of the first row is 16 below the bottom of the header).
function Click-RowBelow([string] $name) {
  $b = Find-Button $name
  $y = $b.Y - [int]($b.Ht / 2) + $b.Ht + $script:RowGap
  Log ("Click first row under {0} at {1},{2}" -f $name, $b.X, $y)
  # A real click also brings Factory Door Pro to the front (typing needs it);
  # when the screen is not live it goes nowhere, so post the click as well.
  [GidcFdp]::Click($b.X, $y, $false); Start-Sleep -Milliseconds 400
  if (-not [GidcFdp]::IsFront($b.H)) { [GidcFdp]::PostClick($b.H, $b.X, $y, $false) }
  Start-Sleep -Milliseconds 600
}
# Andrew 19 Dec: a project opens with a double click on its row (Enter does
# nothing). Find the picked (blue) row under the list header and double click it.
function Open-PickedRow([string] $name) {
  $b = $null
  try { $b = Find-Button $name 5 } catch { }
  if (-not $b) {   # no header picture: scan from below the toolbar, in the name column
    $h = Get-FdpHandle; $rr = [GidcFdp]::Rect($h)
    $b = [pscustomobject]@{ H = $h; X = $rr[0] + 20; Y = $rr[1] + 160; Ht = 0 }
    Log 'No list header picture; looking for the picked row from the top of the list'
  }
  [void][GidcFdp]::Front($b.H); Start-Sleep -Milliseconds 600   # active window = blue picked row
  $rect = [GidcFdp]::Rect($b.H)
  $x = $b.X - $rect[0] + 100                    # inside the Project Name column
  $top = ($b.Y - $rect[1]) + [int]($b.Ht / 2)
  $img = [GidcFdp]::Capture($b.H)
  try {
    $y = [GidcFdp]::SelectedRowY($img, $x, $top)
    if ($y -lt 0) { $y = [GidcFdp]::SelectedRowY($img, $x, $top, $true); if ($y -ge 0) { Log 'Picked row shows grey (Factory Door Pro not in front)' } }
  } finally { $img.Dispose() }
  if ($y -lt 0) { throw 'No project is picked on the Project List, so there is nothing to open' }
  $sx = $rect[0] + $x; $sy = $rect[1] + $y
  if ([GidcFdp]::IsFront($b.H)) {
    Log ("Double click the picked row at {0},{1} (window {2},{3} at {4},{5}), real mouse" -f $sx, $sy, $x, $y, $rect[0], $rect[1])
    [GidcFdp]::Click($sx, $sy, $true)
  } else {
    Log ("Double click the picked row at {0},{1} (window {2},{3} at {4},{5}), posted" -f $sx, $sy, $x, $y, $rect[0], $rect[1])
    [GidcFdp]::FakeActive($b.H)
    [GidcFdp]::PostClick($b.H, $sx, $sy, $true)
  }
  Start-Sleep -Milliseconds 1500
  [void](Save-Shot 'after double click')
}
# 19 Dec: Factory Door Pro's lists ignore keys sent straight to its window,
# so typing uses the real keyboard, with Factory Door Pro in front (it needs
# a live screen: the robot's session on the console, or an open Remote Desktop).
function Type-Keys([string] $keys, [string] $plain, [switch] $Slow) {
  $h = Get-FdpHandle
  if (-not [GidcFdp]::IsFront($h)) { [void][GidcFdp]::Front($h) }
  if ([GidcFdp]::IsFront($h)) {
    if ($Slow) { foreach ($ch in $plain.ToCharArray()) { [System.Windows.Forms.SendKeys]::SendWait((Escape-Keys ([string]$ch))); Start-Sleep -Milliseconds 120 } }
    else { [System.Windows.Forms.SendKeys]::SendWait($keys) }
    Start-Sleep -Milliseconds 400; return
  }
  # Not in front (Remote Desktop minimised): make Qt think it is active, then
  # post the keys straight to the window.
  Log 'Factory Door Pro is not in front; posting the keys to it instead'
  [GidcFdp]::FakeActive($h)
  if ($keys -eq '{ENTER}') { [GidcFdp]::PostKey($h, 0x0D) }
  elseif ($plain -eq 'CTRLA') { $j = [GidcFdp]::PostCtrlKey($h, 0x41); Log ("Ctrl+A posted (joined Factory Door Pro's input: {0})" -f $j) }
  else { [GidcFdp]::PostText($h, $plain) }
  Start-Sleep -Milliseconds 600
}
function Send-Keys([string] $keys) { [System.Windows.Forms.SendKeys]::SendWait($keys); Start-Sleep -Milliseconds 300 }
function Escape-Keys([string] $text) { return ($text -replace '([+^%~(){}\[\]])', '{$1}') }

# ---- the ordinary Windows boxes the program opens --------------------------
function Wait-Dialog([string] $titleLike, [int] $seconds = 30) {
  $stop = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $stop) {
    $all = @(Get-FdpWindows)
    $d = $all | Where-Object { $_.Current.Name -like $titleLike -and $_.Current.Name -notlike 'Prodim Factory Door Pro*' } | Select-Object -First 1
    # 19 Dec: a Windows file or folder box (class #32770) may carry another title
    if (-not $d -and $titleLike -in @('*Save*', '*Open*', '*Folder*')) { $d = $all | Where-Object { $_.Current.ClassName -eq '#32770' } | Select-Object -First 1 }
    if (-not $d) {   # a native dialog can also sit under the main window
      $m = Get-FdpMain
      if ($m) {
        $cond = New-Object System.Windows.Automation.PropertyCondition($script:UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)
        $d = @($m.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) | Where-Object { $_.Current.Name -like $titleLike } | Select-Object -First 1
      }
    }
    if ($d) { Start-Sleep -Milliseconds 400; return $d }
    Start-Sleep -Milliseconds 400
  }
  $seen = @(Get-FdpWindows | ForEach-Object { "'{0}' ({1})" -f $_.Current.Name, $_.Current.ClassName }) -join ', '
  throw "The '$titleLike' box did not open within $seconds seconds (Factory Door Pro windows: $seen)"
}
# The box can take a few seconds to be filled in after the window shows
# (19 Dec, first real run): keep looking for up to 15 s.
function Get-DialogNameBox($dlg, [int] $seconds = 15) {
  $stop = (Get-Date).AddSeconds($seconds)
  do {
    $all = $dlg.FindAll([System.Windows.Automation.TreeScope]::Descendants,
      (New-Object System.Windows.Automation.PropertyCondition($script:UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit)))
    foreach ($e in $all) { if ($e.Current.AutomationId -in '1148', '1152') { return $e } }
    foreach ($e in $all) { if ($e.Current.Name -match '^(File name|Folder)') { return $e } }
    Start-Sleep -Milliseconds 500
  } while ((Get-Date) -lt $stop)
  $kinds = @($dlg.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) |
    Select-Object -First 60 | ForEach-Object { "$($_.Current.ControlType.ProgrammaticName -replace 'ControlType\.', '')/$($_.Current.AutomationId)/$($_.Current.Name)" })
  Log ("Parts of '{0}': {1}" -f $dlg.Current.Name, ($kinds -join '; '))
  throw "Could not find the file name box in '$($dlg.Current.Name)'"
}
function Get-DialogText($dlg) {
  $h = [IntPtr]$dlg.Current.NativeWindowHandle
  $stop = (Get-Date).AddSeconds(15)
  do { $t = [GidcFdp]::GetName($h); if ($null -ne $t) { return $t }; Start-Sleep -Milliseconds 500 } while ((Get-Date) -lt $stop)
  $b = Get-DialogNameBox $dlg 2; return $b.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value
}
function Set-DialogText($dlg, [string] $text) {
  $h = [IntPtr]$dlg.Current.NativeWindowHandle
  $stop = (Get-Date).AddSeconds(15)
  do {
    if ([GidcFdp]::SetName($h, $text)) {
      Start-Sleep -Milliseconds 300
      if ([GidcFdp]::GetName($h) -eq $text) { return }
    }
    Start-Sleep -Milliseconds 500
  } while ((Get-Date) -lt $stop)
  $b = Get-DialogNameBox $dlg 2
  $b.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text)
  Start-Sleep -Milliseconds 300
}
function Press-DialogButton($dlg, [string[]] $ids, [string[]] $names) {
  $all = $dlg.FindAll([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition($script:UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)))
  $btn = $null
  foreach ($e in $all) { if ($ids -contains $e.Current.AutomationId) { $btn = $e; break } }
  if (-not $btn) { foreach ($e in $all) { if ($names -contains $e.Current.Name) { $btn = $e; break } } }
  if (-not $btn) {
    # the old Windows way: OK = 1, Cancel = 2, Yes = 6, No = 7 (same 19 Dec reason as the name box)
    $num = @($ids | Where-Object { $_ -match '^\d+$' } | Select-Object -First 1)
    if ($num.Count) { [GidcFdp]::Command([IntPtr]$dlg.Current.NativeWindowHandle, [int]$num[0]); Start-Sleep -Milliseconds 600; return }
    throw "No '$($names -join '/')' button in '$($dlg.Current.Name)'"
  }
  $btn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  Start-Sleep -Milliseconds 600
}
# 19 Dec: a closed box can still answer UI Automation with an empty name,
# so ask Windows whether its window is still there and showing.
function Wait-Gone($dlg, [int] $seconds = 30) {
  $name = ''; $h = [IntPtr]::Zero
  try { $name = $dlg.Current.Name; $h = [IntPtr]$dlg.Current.NativeWindowHandle } catch { return }
  $stop = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $stop) {
    if ($h -eq [IntPtr]::Zero -or -not [GidcFdp]::IsWindow($h) -or -not [GidcFdp]::IsWindowVisible($h)) { return }
    Start-Sleep -Milliseconds 400
  }
  throw "The '$name' box did not close"
}
# ---- error boxes ------------------------------------------------------------
# Andrew 19 Dec: handle any box Factory Door Pro may pop up. A box the robot
# did not ask for is never guessed at: the robot reads what it can (title, and
# the text of an ordinary Windows message box), takes a picture, closes it
# (OK, Close, Cancel, No, else the window's own close, else Escape), stops
# that order and reports it. The order is tried again next round; after the
# third failed try Andrew gets an email with the box's words and picture.
# Boxes the robot expects (Open, Save, Select Folder, Export PDF, the replace
# question) are handled where they are asked for and never reach here.
function Get-BoxText($w) {
  $t = @()
  try {
    $all = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants,
      (New-Object System.Windows.Automation.PropertyCondition($script:UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::Text)))
    foreach ($e in $all) { $n = $e.Current.Name; if ($n -and $n.Trim()) { $t += $n.Trim() } }
  } catch { }
  return (($t | Select-Object -Unique) -join ' ')
}
function Close-Box($w) {
  try { Press-DialogButton $w @('2', '1', '7') @('OK', 'Ok', 'Close', 'Cancel', 'No'); return 'pressed a button' } catch { }
  try { $w.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close(); Start-Sleep -Milliseconds 600; return 'closed the window' } catch { }
  try { [GidcFdp]::PostKey([IntPtr]$w.Current.NativeWindowHandle, 0x1B); Start-Sleep -Milliseconds 500; return 'pressed Escape' } catch { }
  return 'could not close it'
}
# Windows' own "has stopped working" box after a crash (WerFault) belongs to
# another program; the robot closes its own session's copies.
function Close-CrashBoxes {
  foreach ($p in @(Get-Process -Name WerFault, WerFaultSecure -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq (Get-MySession) })) {
    if ($p.MainWindowTitle -like '*Prodim*' -or $p.MainWindowTitle -like '*Factory Door*') {
      Log "Closing Windows crash box '$($p.MainWindowTitle)'"; try { Stop-Process -Id $p.Id -Force } catch { }
    }
  }
}
function Assert-NoSurprise([string] $after) {
  $odd = @(Get-FdpWindows | Where-Object { $_.Current.Name -notlike 'Prodim Factory Door Pro*' })
  $p = Get-FdpProcess
  if (-not $p) { Close-CrashBoxes; throw "Factory Door Pro closed by itself while $after (crashed?)" }
  if (-not $odd.Count) { return }
  $shot = Save-Shot "box while $after"
  $words = @()
  foreach ($w in $odd) {
    $title = $w.Current.Name; $text = Get-BoxText $w
    $how = Close-Box $w
    $words += ("'{0}'{1} ({2})" -f $title, $(if ($text) { ' saying "' + $text + '"' } else { '' }), $how)
    Log ("Box while {0}: '{1}' {2}; {3}" -f $after, $title, $text, $how)
  }
  $script:LastShot = $shot
  throw ("While {0} Factory Door Pro showed {1}. Picture: {2}" -f $after, ($words -join ', '), $shot)
}

# ---- the steps ------------------------------------------------------------
# Import Project: Open box, the full path of the .prld, Open.
function Invoke-FdpImport([string] $prldPath) {
  Click-Button 'import-project'
  try { $dlg = Wait-Dialog '*Open*' 12 }
  catch { Log 'No Open box yet, clicking Import Project again'; Click-Button 'import-project'; $dlg = Wait-Dialog '*Open*' 30 }
  Set-DialogText $dlg $prldPath
  Press-DialogButton $dlg @('1') @('Open')
  Wait-Gone $dlg 30
  # Andrew 19 Dec: "<project> already exists, do you want to replace or
  # rename?" (box "Importing Project", Replace / Rename / Cancel): ALWAYS
  # Replace. Replace is the box's default button, so Enter answers it.
  $stop = (Get-Date).AddSeconds(10)
  while ((Get-Date) -lt $stop) {
    $q = Get-FdpWindows | Where-Object { $_.Current.Name -like 'Importing Project*' } | Select-Object -First 1
    if ($q) {
      $qh = [IntPtr]$q.Current.NativeWindowHandle
      Start-Sleep -Milliseconds 500
      [GidcFdp]::PostKey($qh, 0x0D)
      Log 'Project already in Factory Door Pro: Replace (Andrew: always replace)'
      Wait-Gone $q 20
      break
    }
    Start-Sleep -Milliseconds 400
  }
  [void](Wait-FdpReady 120)
  Assert-NoSurprise 'importing the PRLD'
}
# Pick the project on the Project List: click the first row, then type the
# name (a Qt list jumps to the row starting with what is typed). Proven
# afterwards by the name the Save box suggests.
function Select-FdpProject([string] $project, [switch] $Again) {
  # 19 Dec: after importing a NEW project Factory Door Pro scrolls to it and
  # picks it, and the header picture was not found then; type the name anyway
  # (the Save box name still proves the pick).
  try { Click-RowBelow 'project-list-header' } catch { Log ("No list header picture ({0}); typing the name into the list as it is" -f $_.Exception.Message); [void][GidcFdp]::Front((Get-FdpHandle)) }
  Start-Sleep -Milliseconds 600                       # let the list's type ahead forget any old letters
  if ($Again) {                                       # slower: one key at a time
    Type-Keys (Escape-Keys $project) $project -Slow
  } else { Type-Keys (Escape-Keys $project) $project }
  Start-Sleep -Milliseconds 800
  [void](Save-Shot 'after picking')
}
function Invoke-FdpExportXml([string] $project, [string] $xmlPath) {
  # 19 Dec: Export XML opens a Save box ("Export Project XML") whose file
  # name is the picked project: that proves the right row is picked. When it
  # is not, Cancel, pick again (up to 3 times), and only then give up.
  $want = Norm ($project -replace '[\\/:*?"<>|]', ' ')
  for ($try = 1; $try -le 4; $try++) {
    if ($try -eq 2) { Select-FdpProject $project }
    elseif ($try -gt 2) { Select-FdpProject $project -Again }
    $start = Get-Date
    Click-Button 'export-xml'
    $dlg = Wait-Dialog '*XML*' 30
    $suggested = [IO.Path]::GetFileNameWithoutExtension((Get-DialogText $dlg))
    if ((Norm $suggested) -ne $want) {
      Log "Picked '$suggested', not '$project' (try $try); Cancel and pick again"
      Press-DialogButton $dlg @('2') @('Cancel')
      try { Wait-Gone $dlg 10 } catch { }
      continue
    }
    # 19 Dec: the Save box ignored a path put in by WM_SETTEXT (it saved to
    # its own folder), so the path is typed with the keyboard, then Enter.
    $dh = [IntPtr]$dlg.Current.NativeWindowHandle
    [void][GidcFdp]::Front($dh)
    if ([GidcFdp]::IsFront($dh)) {
      [void][GidcFdp]::SetName($dh, '')
      [System.Windows.Forms.SendKeys]::SendWait((Escape-Keys $xmlPath)); Start-Sleep -Milliseconds 500
      Log ("Save box name now: " + [GidcFdp]::GetName($dh))
      [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
    } else {
      Log 'Save box is not in front; typing the path into its name box'
      [void][GidcFdp]::TypeName($dh, $xmlPath)
      $got = [GidcFdp]::GetName($dh)
      Log ("Save box name now: " + $got)
      if ($got -ne $xmlPath) { Set-DialogText $dlg $xmlPath; Log 'Typed path did not match; set it the old way' }
      Press-DialogButton $dlg @('1') @('Save')
    }
    # "already exists, replace it?" carries the Save box's own title (Andrew: XMLs are always redone)
    # Andrew 19 Dec: the robot sat on "Confirm Save As ... replace it?" (No
    # focused). Wait up to 20 s for it (the order folder is on D:), find it by
    # title as well as class, press Yes; carry on when the Save box just closes.
    $stop = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $stop) {
      $c = Get-FdpWindows | Where-Object { [IntPtr]$_.Current.NativeWindowHandle -ne $dh -and ($_.Current.Name -like 'Confirm*' -or $_.Current.ClassName -eq '#32770') } | Select-Object -First 1
      if ($c) {
        $ch = [IntPtr]$c.Current.NativeWindowHandle
        Log ("Replace box: " + (Get-BoxText $c) + "; Yes")
        # 20 Dec: the old WM_COMMAND did not press Yes on this box when the
        # robot screen was not in front. Try, in order: UI Automation Yes
        # button, the task dialog's own click message, WM_COMMAND, Alt+Y.
        $up = { [GidcFdp]::IsWindow($ch) -and [GidcFdp]::IsWindowVisible($ch) }
        try { Press-DialogButton $c @('CommandButton_6') @('Yes', '&Yes') } catch { Log ("No Yes button to UI Automation: " + $_.Exception.Message) }
        Start-Sleep -Milliseconds 600
        if (& $up) { Log 'Yes by task dialog message'; [GidcFdp]::TaskButton($ch, 6); Start-Sleep -Milliseconds 800 }
        if (& $up) { Log 'Yes by WM_COMMAND'; [GidcFdp]::Command($ch, 6); Start-Sleep -Milliseconds 800 }
        if (& $up) {
          [void][GidcFdp]::Front($ch); if ([GidcFdp]::IsFront($ch)) { [System.Windows.Forms.SendKeys]::SendWait('%y') } else { [GidcFdp]::PostKey($ch, 0x59) }
          Start-Sleep -Milliseconds 800
        }
        if (& $up) { Log 'Replace box still open after every way of pressing Yes' } else { Log 'Replace box answered Yes' }
        break
      }
      if (-not [GidcFdp]::IsWindow($dh) -or -not [GidcFdp]::IsWindowVisible($dh)) { break }
      Start-Sleep -Milliseconds 400
    }
    try { Wait-Gone $dlg 30 } catch { }
    [void](Wait-FdpReady 120)
    Assert-NoSurprise 'saving the XML'
    $stop = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $stop) {
      if ((Test-Path -LiteralPath $xmlPath) -and (Get-Item -LiteralPath $xmlPath).LastWriteTime -ge $start.AddSeconds(-2)) { return }
      Start-Sleep -Milliseconds 500
    }
    throw "Factory Door Pro did not write $xmlPath"
  }
  throw "Factory Door Pro would not pick project '$project' after 4 tries"
}
# Open the picked project (its door list), select every door, Export PDF to
# the order folder, All openings. Factory Door Pro makes a subfolder named
# after the project with one PDF per door.
function Invoke-FdpExportPdfs([string] $project, [string] $folder, [int] $doors) {
  $start = Get-Date
  Open-PickedRow 'project-list-header'                # a double click opens the picked project
  [void](Wait-FdpReady 60)
  [void](Find-Button 'door-list-header' 20)            # the door list is open
  Click-RowBelow 'door-list-header'                   # a door picked, list has focus
  Type-Keys '^a' 'CTRLA'                               # Andrew 19 Dec: Ctrl+A picks every opening first
  Start-Sleep -Milliseconds 500
  Click-Button 'export-pdf'
  # Andrew 19 Dec: the program's own "Export PDF" box has a Folder field (the
  # cursor starts in it), All openings already chosen, and an Export button.
  # Type the order folder (same place as the XML) and press Enter = Export.
  $q = Wait-Dialog 'Export PDF' 30
  $qh = [IntPtr]$q.Current.NativeWindowHandle
  [void][GidcFdp]::Front($qh); Start-Sleep -Milliseconds 400
  if ([GidcFdp]::IsFront($qh)) {
    [System.Windows.Forms.SendKeys]::SendWait('^a'); Start-Sleep -Milliseconds 200
    [System.Windows.Forms.SendKeys]::SendWait((Escape-Keys $folder)); Start-Sleep -Milliseconds 500
    Log "Export PDF box: folder $folder"
  } else {
    Log "Export PDF box not in front; posting the folder $folder"
    # 20 Dec: posted typing came out doubled in this box ("DD::\\"), so the
    # folder goes in by the clipboard: Ctrl+A, then Ctrl+V.
    [GidcFdp]::FakeActive($qh); Set-Clipboard -Value $folder
    [void][GidcFdp]::PostCtrlKey($qh, 0x41); [void][GidcFdp]::PostCtrlKey($qh, 0x56); Start-Sleep -Milliseconds 800
  }
  # Andrew 19 Dec: Enter does not press Export. Click the Export button: it
  # sits at the same place in the box every time (from Andrew's picture:
  # 67.5% across, 89% down, the left one of Export and Cancel). Posted click
  # first, then the real mouse; a picture of the box if it stays open.
  # 19 Dec: the box stays open while it exports, so new PDFs count as pressed too.
  $out = Join-Path $folder (($project -replace '[\\/:*?"<>|]', ' ').Trim())
  $gone = {
    $closed = -not ([GidcFdp]::IsWindow($qh) -and [GidcFdp]::IsWindowVisible($qh))
    $made = @(Get-ChildItem -LiteralPath $out -Filter *.pdf -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $start.AddSeconds(-2) }).Count -gt 0
    $closed -or $made
  }
  $r = [GidcFdp]::Rect($qh)
  # 20 Dec: the buttons sit at the box's bottom right whatever its size
  # (a maximised box put the old 67.5%/89% spot on empty space): Export is
  # 138 across and 32 up from the bottom right corner.
  $bx = $r[0] + $r[2] - 138; $by = $r[1] + $r[3] - 32
  Log ("Click Export at {0},{1} (box {2}x{3} at {4},{5})" -f $bx, $by, $r[2], $r[3], $r[0], $r[1])
  [GidcFdp]::PostClick($qh, $bx, $by, $false)
  $until = (Get-Date).AddSeconds(15); while ((Get-Date) -lt $until -and -not (& $gone)) { Start-Sleep -Milliseconds 500 }
  if (-not (& $gone)) { Log 'Box still open; real mouse click on Export'; [void][GidcFdp]::Front($qh); [GidcFdp]::Click($bx, $by, $false); $until = (Get-Date).AddSeconds(15); while ((Get-Date) -lt $until -and -not (& $gone)) { Start-Sleep -Milliseconds 500 } }
  if (-not (& $gone)) {
    $dir = Join-Path $script:RobotDir 'shots'
    $shot = Join-Path $dir ('{0} export pdf box.png' -f (Get-Date).ToString('yyyy-MM-dd HHmmss'))
    try { $img = [GidcFdp]::Capture($qh); $img.Save($shot, [Drawing.Imaging.ImageFormat]::Png); $img.Dispose(); $script:LastShot = $shot } catch { }
    throw "The Export PDF box did not press Export (picture: $shot)"
  }
  Log 'Export pressed'

  $out = Join-Path $folder (($project -replace '[\\/:*?"<>|]', ' ').Trim())
  $stop = (Get-Date).AddSeconds(60 + 15 * $doors)
  while ((Get-Date) -lt $stop) {
    $n = @(Get-ChildItem -LiteralPath $out -Filter *.pdf -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $start.AddSeconds(-2) }).Count
    if ($n -ge $doors -and $doors -gt 0) {
      # 20 Dec: the Export PDF box stays open while it works; give it time to
      # finish and close, and close it ourselves once every PDF is there.
      # 24 Dec: it never closes by itself, so 5 seconds (was 60), for the drafts to come back sooner
      $until = (Get-Date).AddSeconds(5)
      while ((Get-Date) -lt $until -and [GidcFdp]::IsWindow($qh) -and [GidcFdp]::IsWindowVisible($qh)) { Start-Sleep -Milliseconds 500 }
      if ([GidcFdp]::IsWindow($qh) -and [GidcFdp]::IsWindowVisible($qh)) {
        Log "All $n PDFs are there and the Export PDF box is still open; closing it"
        [GidcFdp]::PostMessageClose($qh); Start-Sleep -Seconds 2
      }
      Start-Sleep -Seconds 2; [void](Wait-FdpReady 120); Assert-NoSurprise 'the PDFs'
      return $n
    }
    Start-Sleep -Seconds 1
  }
  $n = @(Get-ChildItem -LiteralPath $out -Filter *.pdf -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $start.AddSeconds(-2) }).Count
  throw "Factory Door Pro made $n of $doors door PDFs in $out"
}
