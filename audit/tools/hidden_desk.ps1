# Запуск CardFlow на отдельном (невидимом) рабочем столе Windows для аудита.
# Позволяет не мешать пользователю: окно не появляется на активном столе.
param(
  [string]$DesktopName = "CardFlowAudit",
  [string]$Exe = "build\windows\x64\runner\Release\cardflow.exe",
  [int]$Width = 1920,
  [int]$Height = 1080
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public class HD {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct STARTUPINFO {
    public int cb; public string lpReserved; public string lpDesktop; public string lpTitle;
    public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
    public short wShowWindow, cbReserved2;
    public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
  }
  [StructLayout(LayoutKind.Sequential)]
  public struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }
  [StructLayout(LayoutKind.Sequential)]
  public struct RECT { public int Left, Top, Right, Bottom; }

  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern IntPtr CreateDesktop(string name, IntPtr dev, IntPtr devmode, int flags, uint access, IntPtr sa);
  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern IntPtr OpenDesktop(string name, int flags, bool inherit, uint access);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool CreateProcess(string app, string cmd, IntPtr pa, IntPtr ta, bool inherit,
      uint flags, IntPtr env, string cwd, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);

  public delegate bool EnumProc(IntPtr hwnd, IntPtr lparam);
  [DllImport("user32.dll")] public static extern bool EnumDesktopWindows(IntPtr desk, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hh, bool repaint);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);

  public static IntPtr Found = IntPtr.Zero;
  public static string Needle = "";
  public static bool Cb(IntPtr h, IntPtr l) {
    int len = GetWindowTextLength(h);
    var sb = new StringBuilder(len + 4);
    GetWindowText(h, sb, sb.Capacity);
    if (sb.ToString().IndexOf(Needle, StringComparison.OrdinalIgnoreCase) >= 0) { Found = h; return false; }
    return true;
  }
  public static IntPtr FindWindow(IntPtr desk, string needle) {
    Needle = needle; Found = IntPtr.Zero;
    EnumDesktopWindows(desk, new EnumProc(Cb), IntPtr.Zero);
    return Found;
  }

  public static IntPtr FindChild(IntPtr parent) {
    IntPtr found = IntPtr.Zero;
    EnumChildWindows(parent, new EnumProc((h, l) => { found = h; return false; }), IntPtr.Zero);
    return found;
  }

  public static IntPtr OpenOrCreate(string name) {
    IntPtr d = OpenDesktop(name, 0, false, 0x10000000);
    if (d == IntPtr.Zero) {
      d = CreateDesktop(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero);
    }
    return d;
  }

  public static PROCESS_INFORMATION Launch(string exe, string cwd, string desktopName) {
    var si = new STARTUPINFO();
    si.cb = Marshal.SizeOf(si);
    si.lpDesktop = desktopName;
    PROCESS_INFORMATION pi;
    bool ok = CreateProcess(exe, null, IntPtr.Zero, IntPtr.Zero, false, 0, IntPtr.Zero, cwd, ref si, out pi);
    if (!ok) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    return pi;
  }

  public static string Info(IntPtr h) {
    RECT w, c;
    GetWindowRect(h, out w);
    GetClientRect(h, out c);
    var sb = new StringBuilder(300);
    GetWindowText(h, sb, 300);
    var cls = new StringBuilder(200);
    GetClassName(h, cls, 200);
    return string.Format("hwnd={0} title='{1}' class='{2}' vis={3} outer={4}x{5} client={6}x{7} dpi={8}",
      h, sb, cls, IsWindowVisible(h), w.Right - w.Left, w.Bottom - w.Top,
      c.Right - c.Left, c.Bottom - c.Top, GetDpiForWindow(h));
  }

  public static void ClickChild(IntPtr child, int x, int y) {
    IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
    PostMessage(child, 0x0200, IntPtr.Zero, lp);
    System.Threading.Thread.Sleep(60);
    PostMessage(child, 0x0201, (IntPtr)1, lp);
    System.Threading.Thread.Sleep(90);
    PostMessage(child, 0x0202, IntPtr.Zero, lp);
  }
}
'@

$desk = [HD]::OpenOrCreate($DesktopName)
if ($desk -eq [IntPtr]::Zero) { throw "Не удалось создать рабочий стол" }
Write-Output ("desktop=" + $desk)

Get-Process cardflow -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 800

$exePath = Join-Path (Get-Location) $Exe
$cwd = Split-Path $exePath
$pi = [HD]::Launch($exePath, $cwd, $DesktopName)
Write-Output ("pid=" + $pi.dwProcessId)

$h = [IntPtr]::Zero
for ($i = 0; $i -lt 60; $i++) {
  Start-Sleep -Milliseconds 500
  $h = [HD]::FindWindow($desk, "cardflow")
  if ($h -ne [IntPtr]::Zero) { break }
}
if ($h -eq [IntPtr]::Zero) { throw "Окно не найдено на скрытом столе" }
Start-Sleep -Milliseconds 2000
[HD]::MoveWindow($h, 0, 0, $Width, $Height, $true) | Out-Null
Start-Sleep -Milliseconds 1200
Write-Output ([HD]::Info($h))

$child = [HD]::FindChild($h)
Write-Output ("child=" + $child + " " + [HD]::Info($child))

$cr = New-Object HD+RECT
[HD]::GetClientRect($h, [ref]$cr) | Out-Null
$w = $cr.Right - $cr.Left; $hh = $cr.Bottom - $cr.Top
$bmp = New-Object System.Drawing.Bitmap($w, $hh)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$hdc = $g.GetHdc()
$ok = [HD]::PrintWindow($h, $hdc, 3)
$g.ReleaseHdc($hdc); $g.Dispose()
New-Item -ItemType Directory -Force "audit\screenshots\_hidden" | Out-Null
$bmp.Save("audit\screenshots\_hidden\hidden_start.png", [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output ("printwindow=" + $ok + " saved " + $w + "x" + $hh)
