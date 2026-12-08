# Управление окном CardFlow, вынесенным за пределы экрана (окно видимо,
# но не мешает пользователю). Скриншоты — PrintWindow; ввод — PostMessage.
Add-Type -AssemblyName System.Drawing

Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public class Off {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate bool EnumProc(IntPtr hwnd, IntPtr lparam);

  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int ht, bool repaint);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);

  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }

  public static IntPtr FindChild(IntPtr parent, string cls) {
    IntPtr found = IntPtr.Zero;
    EnumChildWindows(parent, new EnumProc((h, l) => {
      var sb = new StringBuilder(200);
      GetClassName(h, sb, 200);
      if (cls == null || sb.ToString() == cls) { found = h; return false; }
      return true;
    }), IntPtr.Zero);
    return found;
  }

  public static void Click(IntPtr view, int x, int y) {
    IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
    PostMessage(view, 0x0200, IntPtr.Zero, lp);
    System.Threading.Thread.Sleep(70);
    PostMessage(view, 0x0201, (IntPtr)1, lp);
    System.Threading.Thread.Sleep(120);
    PostMessage(view, 0x0202, IntPtr.Zero, lp);
  }

  public static void Move(IntPtr view, int x, int y) {
    IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
    PostMessage(view, 0x0200, IntPtr.Zero, lp);
  }

  public static void Wheel(IntPtr view, int delta, int x, int y) {
    IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
    PostMessage(view, 0x0200, IntPtr.Zero, lp);
    System.Threading.Thread.Sleep(50);
    PostMessage(view, 0x020A, (IntPtr)((delta << 16) & unchecked((int)0xFFFF0000)), lp);
  }

  public static void WheelScreen(IntPtr view, int delta, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y;
    ClientToScreen(view, ref p);
    IntPtr lp = (IntPtr)((p.Y << 16) | (p.X & 0xFFFF));
    PostMessage(view, 0x0200, IntPtr.Zero, lp);
    System.Threading.Thread.Sleep(50);
    PostMessage(view, 0x020A, (IntPtr)((delta << 16) & unchecked((int)0xFFFF0000)), lp);
  }

  public static void Key(IntPtr view, int vk) {
    PostMessage(view, 0x0100, (IntPtr)vk, (IntPtr)0x00010001);
    System.Threading.Thread.Sleep(40);
    PostMessage(view, 0x0101, (IntPtr)vk, (IntPtr)unchecked((int)0xC0010001));
  }

  public static void Char(IntPtr view, char c) {
    PostMessage(view, 0x0102, (IntPtr)c, (IntPtr)1);
  }

  public static void Chord(IntPtr view, int mod, int vk) {
    PostMessage(view, 0x0100, (IntPtr)mod, (IntPtr)0x00010001);
    System.Threading.Thread.Sleep(40);
    PostMessage(view, 0x0100, (IntPtr)vk, (IntPtr)0x00010001);
    System.Threading.Thread.Sleep(40);
    PostMessage(view, 0x0101, (IntPtr)vk, (IntPtr)unchecked((int)0xC0010001));
    System.Threading.Thread.Sleep(40);
    PostMessage(view, 0x0101, (IntPtr)mod, (IntPtr)unchecked((int)0xC0010001));
  }

  public static void Drag(IntPtr view, int x1, int y1, int x2, int y2) {
    IntPtr p1 = (IntPtr)((y1 << 16) | (x1 & 0xFFFF));
    IntPtr p2 = (IntPtr)((y2 << 16) | (x2 & 0xFFFF));
    PostMessage(view, 0x0200, IntPtr.Zero, p1);
    System.Threading.Thread.Sleep(60);
    PostMessage(view, 0x0201, (IntPtr)1, p1);
    System.Threading.Thread.Sleep(120);
    for (int i = 1; i <= 8; i++) {
      int x = x1 + (x2 - x1) * i / 8; int y = y1 + (y2 - y1) * i / 8;
      PostMessage(view, 0x0200, (IntPtr)1, (IntPtr)((y << 16) | (x & 0xFFFF)));
      System.Threading.Thread.Sleep(40);
    }
    PostMessage(view, 0x0202, IntPtr.Zero, p2);
  }
}
'@

$script:AppHandle = [IntPtr]::Zero
$script:ViewHandle = [IntPtr]::Zero

function Get-OffWindow {
  $p = Get-Process cardflow -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $p) { throw "cardflow не запущен" }
  if ($p.MainWindowHandle -eq 0) {
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep -Milliseconds 300
      $p.Refresh()
      if ($p.MainWindowHandle -ne 0) { break }
    }
  }
  if ($p.MainWindowHandle -eq 0) { throw "Окно cardflow не найдено" }
  return $p.MainWindowHandle
}

# Вынести окно за пределы видимой области и (опционально) задать клиентский размер.
function Set-Offscreen {
  param(
    [IntPtr]$Handle,
    [int]$ClientWidth = 1920,
    [int]$ClientHeight = 1080,
    [int]$X = 3000,
    [int]$Y = 3000
  )
  if ([Off]::IsIconic($Handle)) { [Off]::ShowWindow($Handle, 4) | Out-Null; Start-Sleep -Milliseconds 500 }
  for ($i = 0; $i -lt 3; $i++) {
    $wr = New-Object Off+RECT; [Off]::GetWindowRect($Handle, [ref]$wr) | Out-Null
    $cr = New-Object Off+RECT; [Off]::GetClientRect($Handle, [ref]$cr) | Out-Null
    $ow = $wr.Right - $wr.Left; $oh = $wr.Bottom - $wr.Top
    $cw = $cr.Right - $cr.Left; $ch = $cr.Bottom - $cr.Top
    $fw = $ow + ($ClientWidth - $cw); $fh = $oh + ($ClientHeight - $ch)
    [Off]::MoveWindow($Handle, $X, $Y, $fw, $fh, $true) | Out-Null
    Start-Sleep -Milliseconds 300
  }
  [Off]::ShowWindow($Handle, 4) | Out-Null
  Start-Sleep -Milliseconds 500
}

function Get-OffView {
  param([IntPtr]$Handle)
  $v = [Off]::FindChild($Handle, "FLUTTERVIEW")
  if ($v -eq [IntPtr]::Zero) { throw "FLUTTERVIEW не найден" }
  return $v
}

function Save-OffShot {
  param([IntPtr]$Handle, [string]$Path)
  $cr = New-Object Off+RECT; [Off]::GetClientRect($Handle, [ref]$cr) | Out-Null
  $w = $cr.Right - $cr.Left; $h = $cr.Bottom - $cr.Top
  if ($w -le 0 -or $h -le 0) { throw "Пустая клиентская область: $w x $h" }
  $bmp = New-Object System.Drawing.Bitmap($w, $h)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $dc = $g.GetHdc()
  $ok = [Off]::PrintWindow($Handle, $dc, 3)
  $g.ReleaseHdc($dc); $g.Dispose()
  New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
  $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  return [PSCustomObject]@{ Path = $Path; Width = $w; Height = $h; PrintWindow = $ok }
}

function Invoke-OffClick {
  param([IntPtr]$View, [int]$X, [int]$Y, [int]$DelayMs = 700)
  [Off]::Click($View, $X, $Y)
  Start-Sleep -Milliseconds $DelayMs
}

function Invoke-OffWheel {
  param([IntPtr]$View, [int]$Delta = -120, [int]$X = 900, [int]$Y = 600, [int]$DelayMs = 600)
  [Off]::Wheel($View, $Delta, $X, $Y)
  Start-Sleep -Milliseconds $DelayMs
}

# Колесо с координатами экрана (для WM_MOUSEWHEEL): обойти ограничение Flutter.
function Invoke-OffWheelScreen {
  param([IntPtr]$View, [int]$Delta = -120, [int]$X = 900, [int]$Y = 600, [int]$DelayMs = 600)
  [Off]::WheelScreen($View, $Delta, $X, $Y)
  Start-Sleep -Milliseconds $DelayMs
}

function Send-OffKey {
  param([IntPtr]$View, [int]$Vk, [int]$DelayMs = 400)
  [Off]::Key($View, $Vk)
  Start-Sleep -Milliseconds $DelayMs
}

function Send-OffText {
  param([IntPtr]$View, [string]$Text, [int]$DelayMs = 300)
  foreach ($ch in $Text.ToCharArray()) { [Off]::Char($View, $ch); Start-Sleep -Milliseconds 35 }
  Start-Sleep -Milliseconds $DelayMs
}
