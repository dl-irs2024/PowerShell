<#
.SYNOPSIS
    Shows the open windows on each screen (radial menus, numbered dock) and cascades them.
.DESCRIPTION
    WPF app for Windows PowerShell 5.1 and PowerShell 7.x. See WpfWindowsCascade.md.
.PARAMETER SelfTest
    Checks layout math, the native layer and the XAML without showing any window.
.PARAMETER NoRun
    Loads the functions without starting the app (for dot-sourcing in tests).
#>
[CmdletBinding()]
param(
    [switch]$SelfTest,
    [switch]$NoRun,
    [string]$SettingsPath
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    throw 'WPF needs an STA thread. Start with: powershell.exe -STA -File WpfWindowsCascade.ps1'
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Drawing

#region Native layer

$nativeSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace WinCascadeV1
{
    public class Screen
    {
        public string Device;
        public int Number, Dpi, X, Y, Width, Height, WorkX, WorkY, WorkWidth, WorkHeight;
        public bool Primary;
    }

    public class Win
    {
        public IntPtr Handle;
        public string Title, Path, ProcessName, Device;
        public int ProcessId, X, Y, Width, Height;
        public bool Minimized, Maximized, Elevated;
    }

    public class Snapshot
    {
        public IntPtr Handle;
        public int X, Y, Width, Height;
        public bool Minimized, Maximized;
        public Native.WINDOWPLACEMENT Placement;
    }

    public static class Native
    {
        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
        [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
        [StructLayout(LayoutKind.Sequential)]
        public struct WINDOWPLACEMENT { public int length, flags, showCmd; public POINT ptMin, ptMax; public RECT rcNormal; }
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct MONITORINFOEX { public int cbSize; public RECT rcMonitor, rcWork; public uint dwFlags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string szDevice; }
        [StructLayout(LayoutKind.Sequential)]
        struct APPBARDATA { public int cbSize; public IntPtr hWnd; public uint uCallbackMessage, uEdge; public RECT rc; public IntPtr lParam; }
        [StructLayout(LayoutKind.Sequential)]
        struct WINDOWPOS { public IntPtr hwnd, hwndInsertAfter; public int x, y, cx, cy; public uint flags; }

        delegate bool MonitorEnumProc(IntPtr monitor, IntPtr hdc, IntPtr rect, IntPtr data);
        delegate bool WindowEnumProc(IntPtr hwnd, IntPtr data);
        delegate IntPtr SubclassProc(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam, IntPtr id, IntPtr data);

        [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
        [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnumProc callback, IntPtr data);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfo(IntPtr monitor, ref MONITORINFOEX info);
        [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint flags);
        [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint x, out uint y);
        [DllImport("user32.dll")] static extern bool EnumWindows(WindowEnumProc callback, IntPtr data);
        [DllImport("user32.dll")] static extern bool IsWindow(IntPtr hwnd);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
        [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hwnd);
        [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr hwnd);
        [DllImport("user32.dll")] static extern bool IsHungAppWindow(IntPtr hwnd);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int max);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder text, int max);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] static extern int GetWindowLong(IntPtr hwnd, int index);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongW")] static extern int SetWindowLong(IntPtr hwnd, int index, int value);
        [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr hwnd, uint command);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
        [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
        [DllImport("user32.dll")] static extern bool GetWindowPlacement(IntPtr hwnd, ref WINDOWPLACEMENT placement);
        [DllImport("user32.dll")] static extern bool SetWindowPlacement(IntPtr hwnd, ref WINDOWPLACEMENT placement);
        [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
        [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hwnd, int command);
        [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr hwnd, int command);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hwnd);
        [DllImport("user32.dll")] static extern void SwitchToThisWindow(IntPtr hwnd, bool altTab);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT point);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
        [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr hwnd, int attribute, out int value, int size);
        [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);
        [DllImport("user32.dll", EntryPoint = "GetClassLongPtrW")] static extern IntPtr GetClassLongPtr64(IntPtr hwnd, int index);
        [DllImport("user32.dll", EntryPoint = "GetClassLongW")] static extern IntPtr GetClassLong32(IntPtr hwnd, int index);
        [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
        [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder name, ref int size);
        [DllImport("advapi32.dll")] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
        [DllImport("advapi32.dll")] static extern bool GetTokenInformation(IntPtr token, int infoClass, out int info, int length, out int returned);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SetCurrentProcessExplicitAppUserModelID(string id);
        [DllImport("shell32.dll")] static extern IntPtr SHAppBarMessage(uint msg, ref APPBARDATA data);
        [DllImport("comctl32.dll")] static extern bool SetWindowSubclass(IntPtr hwnd, SubclassProc proc, IntPtr id, IntPtr data);
        [DllImport("comctl32.dll")] static extern bool RemoveWindowSubclass(IntPtr hwnd, SubclassProc proc, IntPtr id);
        [DllImport("comctl32.dll")] static extern IntPtr DefSubclassProc(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string name);

        // Every coordinate the app reads or writes is in physical pixels, so mixed-scaling screens stay consistent.
        public static void EnablePerMonitorDpi()
        {
            try { SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch (EntryPointNotFoundException) { }
        }

        public static void SetAppId(string id) { SetCurrentProcessExplicitAppUserModelID(id); }

        public static List<Screen> GetScreens()
        {
            var list = new List<Screen>();
            MonitorEnumProc callback = delegate (IntPtr monitor, IntPtr hdc, IntPtr rect, IntPtr data)
            {
                var info = new MONITORINFOEX();
                info.cbSize = Marshal.SizeOf(typeof(MONITORINFOEX));
                if (!GetMonitorInfo(monitor, ref info)) return true;
                var s = new Screen();
                s.Device = info.szDevice;
                string digits = "";
                foreach (char c in info.szDevice) if (char.IsDigit(c)) digits += c;
                if (!int.TryParse(digits, out s.Number)) s.Number = list.Count + 1;
                uint dx = 96, dy = 96;
                try { if (GetDpiForMonitor(monitor, 0, out dx, out dy) != 0) dx = 96; } catch (Exception) { dx = 96; }
                s.Dpi = (int)dx;
                s.X = info.rcMonitor.Left; s.Y = info.rcMonitor.Top;
                s.Width = info.rcMonitor.Right - s.X; s.Height = info.rcMonitor.Bottom - s.Y;
                s.WorkX = info.rcWork.Left; s.WorkY = info.rcWork.Top;
                s.WorkWidth = info.rcWork.Right - s.WorkX; s.WorkHeight = info.rcWork.Bottom - s.WorkY;
                s.Primary = (info.dwFlags & 1) != 0;
                list.Add(s);
                return true;
            };
            EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, callback, IntPtr.Zero);
            GC.KeepAlive(callback);
            list.Sort(delegate (Screen a, Screen b) { return a.Number.CompareTo(b.Number); });
            return list;
        }

        static string DeviceOf(IntPtr hwnd)
        {
            var info = new MONITORINFOEX();
            info.cbSize = Marshal.SizeOf(typeof(MONITORINFOEX));
            return GetMonitorInfo(MonitorFromWindow(hwnd, 2), ref info) ? info.szDevice : "";
        }

        static bool IsElevated(uint pid)
        {
            IntPtr process = OpenProcess(0x1000, false, pid);
            if (process == IntPtr.Zero) return true;
            try
            {
                IntPtr token;
                if (!OpenProcessToken(process, 8, out token)) return true;
                try
                {
                    int elevated, length;
                    return GetTokenInformation(token, 20, out elevated, 4, out length) && elevated != 0;
                }
                finally { CloseHandle(token); }
            }
            finally { CloseHandle(process); }
        }

        static string ImagePath(uint pid)
        {
            IntPtr process = OpenProcess(0x1000, false, pid);
            if (process == IntPtr.Zero) return "";
            try
            {
                var name = new StringBuilder(1024);
                int size = name.Capacity;
                return QueryFullProcessImageName(process, 0, name, ref size) ? name.ToString() : "";
            }
            finally { CloseHandle(process); }
        }

        // Top-level application windows in z-order (topmost first), like the taskbar would list them.
        public static List<Win> GetWindows(int ownProcessId)
        {
            var list = new List<Win>();
            IntPtr console = GetConsoleWindow();
            bool selfElevated = IsElevated((uint)ownProcessId);
            WindowEnumProc callback = delegate (IntPtr hwnd, IntPtr data)
            {
                if (hwnd == console || !IsWindowVisible(hwnd)) return true;
                int ex = GetWindowLong(hwnd, -20);
                if ((ex & 0x80) != 0) return true;
                if ((ex & 0x40000) == 0 && ((ex & 0x08000000) != 0 || GetWindow(hwnd, 4) != IntPtr.Zero)) return true;
                int cloaked;
                if (DwmGetWindowAttribute(hwnd, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
                var title = new StringBuilder(512);
                if (GetWindowText(hwnd, title, title.Capacity) == 0) return true;
                var cls = new StringBuilder(128);
                GetClassName(hwnd, cls, cls.Capacity);
                string c = cls.ToString();
                if (c == "Progman" || c == "WorkerW" || c == "Shell_TrayWnd" || c == "Shell_SecondaryTrayWnd") return true;
                uint pid;
                GetWindowThreadProcessId(hwnd, out pid);
                if (pid == (uint)ownProcessId) return true;

                var w = new Win();
                w.Handle = hwnd; w.Title = title.ToString(); w.ProcessId = (int)pid;
                w.Minimized = IsIconic(hwnd); w.Maximized = IsZoomed(hwnd);
                RECT r;
                GetWindowRect(hwnd, out r);
                w.X = r.Left; w.Y = r.Top; w.Width = r.Right - r.Left; w.Height = r.Bottom - r.Top;
                if (!w.Minimized && (w.Width < 2 || w.Height < 2)) return true;
                w.Device = DeviceOf(hwnd);
                w.Path = ImagePath(pid);
                w.ProcessName = w.Path.Length > 0 ? System.IO.Path.GetFileNameWithoutExtension(w.Path) : "";
                w.Elevated = !selfElevated && IsElevated(pid);
                list.Add(w);
                return true;
            };
            EnumWindows(callback, IntPtr.Zero);
            GC.KeepAlive(callback);
            return list;
        }

        public static IntPtr GetIcon(IntPtr hwnd)
        {
            IntPtr result;
            foreach (int kind in new int[] { 1, 2, 0 })
                if (SendMessageTimeout(hwnd, 0x7F, new IntPtr(kind), IntPtr.Zero, 2, 100, out result) != IntPtr.Zero && result != IntPtr.Zero)
                    return result;
            return IntPtr.Size == 8 ? GetClassLongPtr64(hwnd, -14) : GetClassLong32(hwnd, -14);
        }

        public static Snapshot Capture(IntPtr hwnd)
        {
            if (!IsWindow(hwnd)) return null;
            var s = new Snapshot();
            s.Handle = hwnd; s.Minimized = IsIconic(hwnd); s.Maximized = IsZoomed(hwnd);
            s.Placement.length = Marshal.SizeOf(typeof(WINDOWPLACEMENT));
            GetWindowPlacement(hwnd, ref s.Placement);
            RECT r;
            GetWindowRect(hwnd, out r);
            s.X = r.Left; s.Y = r.Top; s.Width = r.Right - r.Left; s.Height = r.Bottom - r.Top;
            return s;
        }

        public static bool Restore(Snapshot s)
        {
            if (!IsWindow(s.Handle) || IsHungAppWindow(s.Handle)) return false;
            if (s.Minimized || s.Maximized)
            {
                // Go to the old normal position first so that maximize lands on the original screen.
                var normal = s.Placement;
                normal.showCmd = 4;
                SetWindowPlacement(s.Handle, ref normal);
                return SetWindowPlacement(s.Handle, ref s.Placement);
            }
            if (IsIconic(s.Handle) || IsZoomed(s.Handle)) ShowWindow(s.Handle, 4);
            return SetWindowPos(s.Handle, IntPtr.Zero, s.X, s.Y, s.Width, s.Height, 0x4014);
        }

        public static bool Move(IntPtr hwnd, int x, int y, int width, int height, bool raise)
        {
            if (!IsWindow(hwnd) || IsHungAppWindow(hwnd)) return false;
            if (IsIconic(hwnd) || IsZoomed(hwnd)) ShowWindow(hwnd, 4);
            // Position first: a per-monitor app rescales itself when it changes screens, then gets its final size.
            if (!SetWindowPos(hwnd, IntPtr.Zero, x, y, 0, 0, 0x4015)) return false;
            SetWindowPos(hwnd, IntPtr.Zero, x, y, width, height, 0x4014);
            if (raise && (GetWindowLong(hwnd, -20) & 8) == 0)
            {
                SetWindowPos(hwnd, new IntPtr(-1), 0, 0, 0, 0, 0x4013);
                SetWindowPos(hwnd, new IntPtr(-2), 0, 0, 0, 0, 0x4013);
            }
            return true;
        }

        public static void Maximize(IntPtr hwnd) { ShowWindowAsync(hwnd, 3); }

        public static void Activate(IntPtr hwnd)
        {
            if (!IsWindow(hwnd)) return;
            if (IsIconic(hwnd)) ShowWindowAsync(hwnd, 9);
            if (!SetForegroundWindow(hwnd) || GetForegroundWindow() != hwnd) SwitchToThisWindow(hwnd, true);
        }

        public static int[] Cursor()
        {
            POINT p;
            GetCursorPos(out p);
            return new int[] { p.X, p.Y };
        }

        public static bool ControlDown() { return (GetAsyncKeyState(0x11) & 0x8000) != 0; }

        public static void SetBounds(IntPtr hwnd, int x, int y, int width, int height)
        {
            SetWindowPos(hwnd, new IntPtr(-1), x, y, width, height, 0x10);
        }

        // Tool window that never takes focus: clicks act on the target window, and it stays out of Alt+Tab.
        public static void MakeNoActivate(IntPtr hwnd) { SetWindowLong(hwnd, -20, GetWindowLong(hwnd, -20) | 0x08000080); }

        // ----- AppBar (Reserve space) -----
        static SubclassProc barProc = BarProc;
        static IntPtr barHwnd = IntPtr.Zero;
        static RECT barRect;
        static uint barMessage;

        static IntPtr BarProc(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam, IntPtr id, IntPtr data)
        {
            if (msg == 0x46 && barRect.Right > barRect.Left)
            {
                // Windows 11 can push a new AppBar out of its own strip; keep it pinned there.
                var p = (WINDOWPOS)Marshal.PtrToStructure(lParam, typeof(WINDOWPOS));
                if ((p.flags & 2) == 0) { p.x = barRect.Left; p.y = barRect.Top; }
                if ((p.flags & 1) == 0) { p.cx = barRect.Right - barRect.Left; p.cy = barRect.Bottom - barRect.Top; }
                Marshal.StructureToPtr(p, lParam, false);
            }
            return DefSubclassProc(hwnd, msg, wParam, lParam);
        }

        static void Fit(ref RECT r, int edge, int thick)
        {
            if (edge == 0) r.Right = r.Left + thick;
            else if (edge == 1) r.Bottom = r.Top + thick;
            else if (edge == 2) r.Left = r.Right - thick;
            else r.Top = r.Bottom - thick;
        }

        static APPBARDATA BarData(IntPtr hwnd)
        {
            var d = new APPBARDATA();
            d.cbSize = Marshal.SizeOf(typeof(APPBARDATA));
            d.hWnd = hwnd;
            return d;
        }

        // Edge: 0 left, 1 top, 2 right, 3 bottom. Returns the reserved strip as x,y,width,height.
        public static int[] ReserveBar(IntPtr hwnd, Screen s, int edge, int thick)
        {
            var d = BarData(hwnd);
            if (barHwnd != hwnd)
            {
                RemoveBar();
                if (barMessage == 0) barMessage = RegisterWindowMessage("WpfWindowsCascade.AppBar");
                d.uCallbackMessage = barMessage;
                if (SHAppBarMessage(0, ref d) == IntPtr.Zero) return null;
                barHwnd = hwnd;
                SetWindowSubclass(hwnd, barProc, new IntPtr(1), IntPtr.Zero);
            }
            barRect = new RECT();
            d.uEdge = (uint)edge;
            d.rc.Left = s.X; d.rc.Top = s.Y; d.rc.Right = s.X + s.Width; d.rc.Bottom = s.Y + s.Height;
            Fit(ref d.rc, edge, thick);
            SHAppBarMessage(2, ref d);
            Fit(ref d.rc, edge, thick);
            SHAppBarMessage(3, ref d);
            barRect = d.rc;
            SetBounds(hwnd, d.rc.Left, d.rc.Top, d.rc.Right - d.rc.Left, d.rc.Bottom - d.rc.Top);
            return new int[] { d.rc.Left, d.rc.Top, d.rc.Right - d.rc.Left, d.rc.Bottom - d.rc.Top };
        }

        public static void RemoveBar()
        {
            if (barHwnd == IntPtr.Zero) return;
            var d = BarData(barHwnd);
            barRect = new RECT();
            RemoveWindowSubclass(barHwnd, barProc, new IntPtr(1));
            SHAppBarMessage(1, ref d);
            barHwnd = IntPtr.Zero;
        }
    }
}
'@

if (-not ('WinCascadeV1.Native' -as [type])) { Add-Type -TypeDefinition $nativeSource }
$Native = [WinCascadeV1.Native]
$Native::EnablePerMonitorDpi()

#endregion

#region State and settings

$script:AppName = 'WpfWindowsCascade'
$script:SettingsFile = if ($SettingsPath) { $SettingsPath } else { Join-Path $PSScriptRoot 'WpfWindowsCascade.Settings.json' }
$script:Cfg = @{
    DockEnabled = $false; DockMode = 'Overlay'; DockEdge = 'Bottom'; DockScreen = 1
    Uniform = $true; SizePercent = 60; BubbleEnabled = $true; BubbleX = $null; BubbleY = $null; HoverMs = 800
}
$script:ScreenColors = '#3B82F6', '#F59E0B', '#10B981', '#EC4899', '#8B5CF6', '#06B6D4'
$script:Edges = @{ Left = 0; Top = 1; Right = 2; Bottom = 3 }
$script:Numbers = @{}
$script:Selected = @{}
$script:IconCache = @{}
$script:Undo = New-Object System.Collections.Generic.Stack[object]
$script:Screens = @()
$script:Windows = @()
$script:Radials = New-Object System.Collections.ArrayList
$script:Identifiers = New-Object System.Collections.ArrayList
$script:Main = $null
$script:MainZoom = 0
$script:Ui = @{}
$script:Dock = $null
$script:Bubble = $null
$script:AppIcon = $null
$script:JumpPoint = $null
$script:Loading = $false
$script:Signature = ''
$script:ScreenSignature = ''
$script:CardSignature = ''

function Import-Settings {
    if (-not (Test-Path -LiteralPath $script:SettingsFile)) { return }
    try {
        $saved = Get-Content -LiteralPath $script:SettingsFile -Raw | ConvertFrom-Json
        foreach ($p in $saved.PSObject.Properties) {
            if ($script:Cfg.ContainsKey($p.Name)) { $script:Cfg[$p.Name] = $p.Value }
        }
    }
    catch { Write-Warning "Settings ignored: $($_.Exception.Message)" }
    if (-not $script:Edges.ContainsKey([string]$script:Cfg.DockEdge)) { $script:Cfg.DockEdge = 'Bottom' }
    if (@('Overlay', 'AutoHide', 'Reserve') -notcontains $script:Cfg.DockMode) { $script:Cfg.DockMode = 'Overlay' }
    $script:Cfg.SizePercent = [math]::Min(90, [math]::Max(30, [int]$script:Cfg.SizePercent))
    $script:Cfg.HoverMs = [math]::Min(3000, [math]::Max(300, [int]$script:Cfg.HoverMs))
}

function Export-Settings {
    try { $script:Cfg | ConvertTo-Json | Set-Content -LiteralPath $script:SettingsFile -Encoding UTF8 }
    catch { Write-Warning "Settings not saved: $($_.Exception.Message)" }
}

#endregion

#region Screens and windows

function Get-ScreenColor([int]$Number) { $script:ScreenColors[([math]::Max(1, $Number) - 1) % $script:ScreenColors.Count] }

# Numbers stay with a window while it is open; numbers of closed windows are reused.
function Update-WindowNumbers([object[]]$Windows) {
    $open = @{}
    foreach ($w in $Windows) { if ($w) { $open[[long]$w.Handle] = $true } }
    foreach ($key in @($script:Numbers.Keys)) {
        if (-not $open.ContainsKey($key)) { $script:Numbers.Remove($key); $script:Selected.Remove($key); $script:IconCache.Remove($key) }
    }
    $used = @{}
    foreach ($n in $script:Numbers.Values) { $used[$n] = $true }
    $next = 1
    for ($i = @($Windows).Count - 1; $i -ge 0; $i--) {
        if (-not $Windows[$i]) { continue }
        $key = [long]$Windows[$i].Handle
        if ($script:Numbers.ContainsKey($key)) { continue }
        while ($used.ContainsKey($next)) { $next++ }
        $script:Numbers[$key] = $next
        $used[$next] = $true
    }
}

function Update-State {
    $script:Screens = @($Native::GetScreens())
    $script:Windows = @($Native::GetWindows($PID))
    Update-WindowNumbers $script:Windows
}

function Get-WindowNumber($Window) { $script:Numbers[[long]$Window.Handle] }

function Get-ScreenOf($Window) {
    foreach ($s in $script:Screens) { if ($s.Device -eq $Window.Device) { return $s } }
    $script:Screens[0]
}

# Falls back to the primary screen when the number is not connected.
function Get-ScreenByNumber([int]$Number) {
    foreach ($s in $script:Screens) { if ($s.Number -eq $Number) { return $s } }
    foreach ($s in $script:Screens) { if ($s.Primary) { return $s } }
    $script:Screens[0]
}

function Get-ScreenAtPoint([int]$X, [int]$Y) {
    foreach ($s in $script:Screens) {
        if ($X -ge $s.X -and $X -lt $s.X + $s.Width -and $Y -ge $s.Y -and $Y -lt $s.Y + $s.Height) { return $s }
    }
    Get-ScreenByNumber 0
}

function Get-CurrentScreen {
    $p = $Native::Cursor()
    Get-ScreenAtPoint $p[0] $p[1]
}

function Get-ScreenWindows($Screen) {
    @($script:Windows | Where-Object { $_.Device -eq $Screen.Device } | Sort-Object { Get-WindowNumber $_ })
}

#endregion

#region Layout math (pure)

# Sizes: one @(width, height) per window, in the order they are placed (last ends up on top).
function Get-CascadeLayout {
    param($Area, [object[]]$Sizes, [int]$Step)
    $column = 0
    $row = 0
    foreach ($size in $Sizes) {
        $w = [math]::Min([int]$size[0], [int]$Area.Width)
        $h = [math]::Min([int]$size[1], [int]$Area.Height)
        if ($row -gt 0 -and ($row * $Step) + $h -gt $Area.Height) { $column++; $row = 0 }
        $dx = ($row * $Step) + ($column * $Step * 4)
        $maxX = [int]$Area.Width - $w
        if ($dx -gt $maxX) { $dx = if ($maxX -gt 0) { $dx % ($maxX + 1) } else { 0 } }
        $dy = [math]::Min($row * $Step, [int]$Area.Height - $h)
        [pscustomobject]@{ X = [int]$Area.X + $dx; Y = [int]$Area.Y + $dy; Width = $w; Height = $h }
        $row++
    }
}

# Same relative place and same apparent size (DPI adjusted) on another screen, clamped to its work area.
function Get-JumpRect {
    param($Rect, $From, $To)
    $ratio = $To.Dpi / $From.Dpi
    $w = [int][math]::Min($To.WorkWidth, [math]::Round($Rect.Width * $ratio))
    $h = [int][math]::Min($To.WorkHeight, [math]::Round($Rect.Height * $ratio))
    $fx = if ($From.WorkWidth -gt $Rect.Width) { ($Rect.X - $From.WorkX) / ($From.WorkWidth - $Rect.Width) } else { 0 }
    $fy = if ($From.WorkHeight -gt $Rect.Height) { ($Rect.Y - $From.WorkY) / ($From.WorkHeight - $Rect.Height) } else { 0 }
    $fx = [math]::Min(1, [math]::Max(0, $fx))
    $fy = [math]::Min(1, [math]::Max(0, $fy))
    [pscustomobject]@{
        X = [int]($To.WorkX + [math]::Round($fx * ($To.WorkWidth - $w)))
        Y = [int]($To.WorkY + [math]::Round($fy * ($To.WorkHeight - $h)))
        Width = $w; Height = $h
    }
}

#endregion

#region Cascade engine

function Save-UndoPoint([object[]]$Windows) {
    $snaps = @(foreach ($w in $Windows) { if ($w) { $s = $Native::Capture($w.Handle); if ($s) { $s } } })
    if ($snaps.Count) { $script:Undo.Push($snaps) }
}

# Minimized windows stay minimized, and windows of elevated processes cannot be moved by us.
function Select-Movable([object[]]$Windows) { @($Windows | Where-Object { $_ -and -not $_.Minimized -and -not $_.Elevated }) }

function Set-CascadeOnScreen([object[]]$Windows, $Screen) {
    $Windows = @($Windows | Where-Object { $_ })
    if (-not $Windows.Count) { return 0 }
    # GetWindows lists topmost first; place bottom-most first so the stacking order survives.
    $order = @{}
    for ($i = 0; $i -lt $script:Windows.Count; $i++) { $order[[long]$script:Windows[$i].Handle] = $i }
    $sorted = @($Windows | Sort-Object { $order[[long]$_.Handle] } -Descending)
    $area = @{ X = $Screen.WorkX; Y = $Screen.WorkY; Width = $Screen.WorkWidth; Height = $Screen.WorkHeight }
    $uniform = @([int]($Screen.WorkWidth * $script:Cfg.SizePercent / 100), [int]($Screen.WorkHeight * $script:Cfg.SizePercent / 100))
    $sizes = @(foreach ($w in $sorted) {
            if ($script:Cfg.Uniform -or $w.Maximized) { , $uniform }
            else {
                $from = Get-ScreenOf $w
                , @([int]($w.Width * $Screen.Dpi / $from.Dpi), [int]($w.Height * $Screen.Dpi / $from.Dpi))
            }
        })
    $rects = @(Get-CascadeLayout -Area $area -Sizes $sizes -Step ([int](34 * $Screen.Dpi / 96)))
    $moved = 0
    for ($i = 0; $i -lt $sorted.Count; $i++) {
        $r = $rects[$i]
        if ($Native::Move($sorted[$i].Handle, $r.X, $r.Y, $r.Width, $r.Height, $true)) { $moved++ }
    }
    $moved
}

function Write-Result([int]$Moved, [object[]]$Requested, [string]$What) {
    $skipped = @($Requested | Where-Object { $_ }).Count - $Moved
    $text = "$What : $Moved window(s)."
    if ($skipped -gt 0) { $text += " Skipped $skipped (minimized, running as administrator, or not responding)." }
    Set-Status $text
}

# Cascade the given windows on one screen; windows from other screens are moved there.
function Invoke-CascadeTo([object[]]$Windows, $Screen, [string]$What) {
    $movable = @(Select-Movable $Windows)
    Save-UndoPoint $movable
    Write-Result (Set-CascadeOnScreen $movable $Screen) $Windows $What
}

function Invoke-CascadeScreen($Screen) {
    Update-State
    $s = Get-ScreenByNumber $Screen.Number
    Invoke-CascadeTo (Get-ScreenWindows $s) $s "Cascade screen $($s.Number)"
}

function Invoke-CascadeEach {
    Update-State
    Save-UndoPoint (Select-Movable $script:Windows)
    $moved = 0
    foreach ($s in $script:Screens) { $moved += Set-CascadeOnScreen @(Select-Movable (Get-ScreenWindows $s)) $s }
    Write-Result $moved $script:Windows 'Cascade each screen'
}

function Invoke-Gather($Screen) {
    Update-State
    $s = Get-ScreenByNumber $Screen.Number
    Invoke-CascadeTo $script:Windows $s "Gather all to screen $($s.Number)"
}

function Get-SelectedWindows { @($script:Windows | Where-Object { $script:Selected.ContainsKey([long]$_.Handle) }) }

function Invoke-CascadeSelected($Screen) {
    Update-State
    $chosen = @(Get-SelectedWindows)
    if (-not $chosen.Count) { Set-Status 'No windows selected. Tick them in the list, or Ctrl+click dock icons.'; return }
    Invoke-CascadeTo $chosen (Get-ScreenByNumber $Screen.Number) 'Cascade selected'
}

function Invoke-UndoLast {
    if (-not $script:Undo.Count) { Set-Status 'Nothing to undo.'; return }
    $restored = 0
    foreach ($snap in $script:Undo.Pop()) { if ($Native::Restore($snap)) { $restored++ } }
    Set-Status "Undo : $restored window(s) restored."
}

# Moves one window to the next (or previous) screen, keeping it maximized if it was.
function Step-WindowScreen([IntPtr]$Handle, [int]$Direction = 1) {
    Update-State
    $w = $script:Windows | Where-Object { $_.Handle -eq $Handle } | Select-Object -First 1
    if (-not $w) { return $false }
    if ($script:Screens.Count -lt 2) { Set-Status 'Only one screen is connected.'; return $false }
    if ($w.Elevated) { Set-Status 'That window runs as administrator and cannot be moved.'; return $false }
    $from = Get-ScreenOf $w
    $count = $script:Screens.Count
    $index = 0
    for ($i = 0; $i -lt $count; $i++) { if ($script:Screens[$i].Device -eq $from.Device) { $index = $i } }
    $to = $script:Screens[(($index + $Direction) % $count + $count) % $count]
    Save-UndoPoint @($w)
    if ($w.Minimized) { $Native::Activate($w.Handle); Start-Sleep -Milliseconds 200 }
    $snap = $Native::Capture($w.Handle)
    $wasMaximized = $snap.Maximized
    $rect = if ($wasMaximized) {
        $n = $snap.Placement.rcNormal
        @{ X = $n.Left - $from.X + $from.WorkX; Y = $n.Top - $from.Y + $from.WorkY; Width = $n.Right - $n.Left; Height = $n.Bottom - $n.Top }
    }
    else { @{ X = $snap.X; Y = $snap.Y; Width = $snap.Width; Height = $snap.Height } }
    $r = Get-JumpRect -Rect $rect -From $from -To $to
    $ok = $Native::Move($w.Handle, $r.X, $r.Y, $r.Width, $r.Height, $true)
    if ($ok) {
        if ($wasMaximized) { $Native::Maximize($w.Handle) }
        Set-Status "Window $(Get-WindowNumber $w) moved to screen $($to.Number)."
    }
    $ok
}

#endregion

#region WPF helpers

$script:Resources = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style TargetType="Button">
    <Setter Property="Foreground" Value="#F1F5F9"/>
    <Setter Property="Background" Value="#334155"/>
    <Setter Property="Padding" Value="11,6"/>
    <Setter Property="Margin" Value="0,0,6,6"/>
    <Setter Property="Cursor" Value="Hand"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="B" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#2563EB"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.75"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="CheckBox">
    <Setter Property="Foreground" Value="#E2E8F0"/>
    <Setter Property="VerticalContentAlignment" Value="Center"/>
  </Style>
  <Style TargetType="ComboBox">
    <Setter Property="Margin" Value="4,0,8,6"/>
    <Setter Property="MinWidth" Value="90"/>
  </Style>
</ResourceDictionary>
'@

$script:MainXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Windows Cascade" Width="980" Height="700" MinWidth="640" MinHeight="420" Background="#0F172A"
        Foreground="#E2E8F0" FontFamily="Segoe UI" UseLayoutRounding="True">
  <Grid Margin="12">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <WrapPanel x:Name="Toolbar">
      <Button x:Name="RadialButton" Content="Radial menu"/>
      <Button x:Name="ShowAllButton" Content="Show all screens"/>
      <Button x:Name="IdentifyButton" Content="Identify screens"/>
      <Button x:Name="CurrentButton" Content="Cascade current screen"/>
      <Button x:Name="EachButton" Content="Cascade each screen"/>
      <Button x:Name="GatherButton" Content="Move all to current screen"/>
      <Button x:Name="SelectedButton" Content="Cascade selected"/>
      <Button x:Name="UndoButton" Content="Undo"/>
    </WrapPanel>
    <Canvas x:Name="Map" Grid.Row="1" Height="130" Margin="0,4,0,8"/>
    <ScrollViewer Grid.Row="2" VerticalScrollBarVisibility="Auto">
      <WrapPanel x:Name="Cards"/>
    </ScrollViewer>
    <WrapPanel Grid.Row="3" Margin="0,8,0,0">
      <CheckBox x:Name="UniformCheck" Content="Uniform size" Margin="0,0,8,6"/>
      <Slider x:Name="SizeSlider" Minimum="30" Maximum="90" TickFrequency="5" IsSnapToTickEnabled="True" Width="110" VerticalAlignment="Center"/>
      <TextBlock x:Name="SizeText" Width="40" Margin="4,0,14,6" VerticalAlignment="Center"/>
      <CheckBox x:Name="DockCheck" Content="Dock" Margin="0,0,8,6"/>
      <ComboBox x:Name="ModeCombo" ToolTip="Dock mode"/>
      <ComboBox x:Name="EdgeCombo" ToolTip="Dock edge"/>
      <ComboBox x:Name="ScreenCombo" ToolTip="Dock screen"/>
      <CheckBox x:Name="BubbleCheck" Content="Floating bubble" Margin="0,0,8,6"/>
    </WrapPanel>
    <TextBlock x:Name="StatusText" Grid.Row="4" Foreground="#94A3B8" TextTrimming="CharacterEllipsis"/>
  </Grid>
</Window>
'@

function New-Brush([string]$Color) {
    $b = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($Color))
    $b.Freeze()
    $b
}

function New-Text([string]$Text, [double]$Size = 12, [string]$Color = '#F1F5F9') {
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text
    $t.FontSize = $Size
    $t.Foreground = New-Brush $Color
    $t.TextTrimming = 'CharacterEllipsis'
    $t.HorizontalAlignment = 'Center'
    $t.VerticalAlignment = 'Center'
    $t
}

function New-Glyph([int]$Code, [double]$Size = 16) {
    $t = New-Text ([string][char]$Code) $Size
    $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Segoe MDL2 Assets'
    $t
}

function New-Button($Content, [string]$Tip, [scriptblock]$Click, $Tag) {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = $Content
    if ($Tip) { $b.ToolTip = $Tip }
    $b.Tag = $Tag
    $b.Add_Click($Click)
    $b
}

# Three stacked windows on a blue tile; used for the title bar and the taskbar.
function Get-AppIcon {
    if ($script:AppIcon) { return $script:AppIcon }
    $visual = New-Object System.Windows.Media.DrawingVisual
    $dc = $visual.RenderOpen()
    $dc.DrawRoundedRectangle((New-Brush '#1D4ED8'), $null, (New-Object System.Windows.Rect 0, 0, 64, 64), 12, 12)
    $edge = New-Object System.Windows.Media.Pen (New-Brush '#1E293B'), 2
    foreach ($o in 0, 1, 2) {
        $x = 8 + $o * 9
        $y = 9 + $o * 11
        $dc.DrawRectangle((New-Brush '#F8FAFC'), $edge, (New-Object System.Windows.Rect $x, $y, 30, 24))
        $dc.DrawRectangle((New-Brush '#F59E0B'), $null, (New-Object System.Windows.Rect ($x + 1), ($y + 1), 28, 6))
    }
    $dc.Close()
    $bitmap = New-Object System.Windows.Media.Imaging.RenderTargetBitmap 256, 256, 384, 384, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($visual)
    $bitmap.Freeze()
    $script:AppIcon = $bitmap
    $bitmap
}

function Get-WindowImage($Window) {
    $key = [long]$Window.Handle
    if ($script:IconCache.ContainsKey($key)) { return $script:IconCache[$key] }
    $image = $null
    try {
        $handle = $Native::GetIcon($Window.Handle)
        if ($handle -ne [IntPtr]::Zero) {
            $image = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($handle, [System.Windows.Int32Rect]::Empty, $null)
        }
        elseif ($Window.Path) {
            $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($Window.Path)
            $image = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($icon.Handle, [System.Windows.Int32Rect]::Empty, $null)
            $icon.Dispose()
        }
        if ($image) { $image.Freeze() }
    }
    catch { $image = $null }
    if (-not $image) { $image = Get-AppIcon }
    $script:IconCache[$key] = $image
    $image
}

function New-WindowImage($Window, [double]$Size) {
    $img = New-Object System.Windows.Controls.Image
    $img.Source = Get-WindowImage $Window
    $img.Width = $Size
    $img.Height = $Size
    $img
}

function Start-Fade($Element, [double]$From, [double]$To, [int]$Ms = 180, [int]$DelayMs = 0) {
    $a = New-Object System.Windows.Media.Animation.DoubleAnimation $From, $To, ([TimeSpan]::FromMilliseconds($Ms))
    $a.BeginTime = [TimeSpan]::FromMilliseconds($DelayMs)
    $Element.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)
}

# Scales and slides an element from an offset to its final place.
function Start-Pop($Element, [double]$FromX, [double]$FromY, [int]$DelayMs) {
    $scale = New-Object System.Windows.Media.ScaleTransform 0.2, 0.2
    $move = New-Object System.Windows.Media.TranslateTransform $FromX, $FromY
    $group = New-Object System.Windows.Media.TransformGroup
    $group.Children.Add($scale)
    $group.Children.Add($move)
    $Element.RenderTransformOrigin = New-Object System.Windows.Point 0.5, 0.5
    $Element.RenderTransform = $group
    $Element.Opacity = 0
    $ease = New-Object System.Windows.Media.Animation.BackEase
    $ease.Amplitude = 0.4
    $ease.EasingMode = 'EaseOut'
    $time = [TimeSpan]::FromMilliseconds(320)
    foreach ($item in @(
            @($scale, [System.Windows.Media.ScaleTransform]::ScaleXProperty, 0.2, 1),
            @($scale, [System.Windows.Media.ScaleTransform]::ScaleYProperty, 0.2, 1),
            @($move, [System.Windows.Media.TranslateTransform]::XProperty, $FromX, 0),
            @($move, [System.Windows.Media.TranslateTransform]::YProperty, $FromY, 0))) {
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation ([double]$item[2]), ([double]$item[3]), $time
        $a.BeginTime = [TimeSpan]::FromMilliseconds($DelayMs)
        $a.EasingFunction = $ease
        $item[0].BeginAnimation($item[1], $a)
    }
    Start-Fade $Element 0 1 220 $DelayMs
}

function Invoke-Safely([scriptblock]$Action) {
    try { & $Action }
    catch {
        Write-Warning "$($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"
        Set-Status "Error: $($_.Exception.Message)"
    }
}

function New-Overlay([string]$Title) {
    $w = New-Object System.Windows.Window
    $w.Title = $Title
    $w.WindowStyle = 'None'
    $w.ResizeMode = 'NoResize'
    $w.AllowsTransparency = $true
    $w.Background = [System.Windows.Media.Brushes]::Transparent
    $w.ShowInTaskbar = $false
    $w.Topmost = $true
    $w.FontFamily = New-Object System.Windows.Media.FontFamily 'Segoe UI'
    $w.Icon = Get-AppIcon
    $w.Resources = [System.Windows.Markup.XamlReader]::Parse($script:Resources)
    $w
}

function Get-Handle($Window) { (New-Object System.Windows.Interop.WindowInteropHelper $Window).EnsureHandle() }

# WPF renders at one DPI for the whole process; this is the extra zoom a screen needs on top of it.
function Get-ZoomFor($Window, $Screen) {
    $source = [System.Windows.Interop.HwndSource]::FromHwnd((Get-Handle $Window))
    ($Screen.Dpi / 96.0) / $source.CompositionTarget.TransformToDevice.M11
}

# Places an overlay in physical pixels and scales its content to that screen's DPI.
function Set-OverlayBounds($Window, $Screen, [int]$X, [int]$Y, [int]$Width, [int]$Height, [double]$Fit = 1) {
    $handle = Get-Handle $Window
    # PowerShell 7's WPF resizes a window that crosses to a screen with other scaling, so set the bounds
    # again once it is there, and only then read the render scale.
    $Native::SetBounds($handle, $X, $Y, $Width, $Height)
    $Native::SetBounds($handle, $X, $Y, $Width, $Height)
    $factor = (Get-ZoomFor $Window $Screen) * $Fit
    if ($Window.Content) { $Window.Content.LayoutTransform = New-Object System.Windows.Media.ScaleTransform $factor, $factor }
}

function Show-Overlay($Window, $Screen, [int]$X, [int]$Y, [int]$Width, [int]$Height) {
    $Window.Left = -20000
    $Window.Top = -20000
    Set-OverlayBounds $Window $Screen $X $Y $Width $Height
    $Window.Show()
    Set-OverlayBounds $Window $Screen $X $Y $Width $Height
}

#endregion

#region Number badge and mouse jump

# The round window-number overlay: hover to jump to the next screen.
function New-Badge($Window, [double]$Size = 24) {
    $grid = New-Object System.Windows.Controls.Grid
    $grid.Width = $Size
    $grid.Height = $Size
    $grid.Background = [System.Windows.Media.Brushes]::Transparent
    $circle = New-Object System.Windows.Shapes.Ellipse
    $circle.Fill = New-Brush (Get-ScreenColor (Get-ScreenOf $Window).Number)
    $grid.Children.Add($circle) | Out-Null
    $label = New-Text ([string](Get-WindowNumber $Window)) ($Size * 0.48) '#FFFFFF'
    $label.FontWeight = 'Bold'
    $grid.Children.Add($label) | Out-Null
    $ring = New-Object System.Windows.Shapes.Ellipse
    $ring.Stroke = New-Brush '#FFFFFF'
    $ring.StrokeThickness = 3
    $ring.Opacity = 0
    $length = [math]::PI * ($Size - 3) / 3
    $dash = New-Object System.Windows.Media.DoubleCollection
    $dash.Add($length)
    $dash.Add(1000)
    $ring.StrokeDashArray = $dash
    $grid.Children.Add($ring) | Out-Null

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds($script:Cfg.HoverMs)
    $timer.Tag = @{ Badge = $grid; Ring = $ring; Handle = $Window.Handle; Length = $length }
    $grid.Tag = $timer
    $timer.Add_Tick({
            param($sender, $e)
            $sender.Stop()
            $sender.Tag.Ring.Opacity = 0
            if ($sender.Tag.Badge.IsMouseOver) { Invoke-Jump $sender.Tag.Handle 1 }
        })
    $grid.Add_MouseEnter({
            param($sender, $e)
            # After a jump the icons can rearrange under a still mouse; wait until it really moves.
            if ($script:JumpPoint) {
                $p = $Native::Cursor()
                if ([math]::Abs($p[0] - $script:JumpPoint[0]) -lt 40 -and [math]::Abs($p[1] - $script:JumpPoint[1]) -lt 40) { return }
                $script:JumpPoint = $null
            }
            $t = $sender.Tag
            $t.Tag.Ring.Opacity = 1
            $a = New-Object System.Windows.Media.Animation.DoubleAnimation ([double]$t.Tag.Length), 0.0, $t.Interval
            $t.Tag.Ring.BeginAnimation([System.Windows.Shapes.Shape]::StrokeDashOffsetProperty, $a)
            $t.Start()
        })
    $grid.Add_MouseLeave({
            param($sender, $e)
            $sender.Tag.Stop()
            $sender.Tag.Tag.Ring.Opacity = 0
        })
    $grid
}

function Invoke-Jump([IntPtr]$Handle, [int]$Direction) {
    Invoke-Safely {
        $script:JumpPoint = $Native::Cursor()
        if (Step-WindowScreen $Handle $Direction) {
            # Window moves are asynchronous; give the target a moment before redrawing.
            Start-Sleep -Milliseconds 150
            Update-Views -Force
            Update-Radials
        }
    }
}

# Wheel = previous/next screen, middle-click = next screen. The element's Tag holds the window handle.
function Add-JumpGestures($Element) {
    $Element.Add_MouseWheel({
            param($sender, $e)
            $e.Handled = $true
            $direction = if ($e.Delta -gt 0) { -1 } else { 1 }
            Invoke-Jump $sender.Tag $direction
        })
    $Element.Add_MouseDown({
            param($sender, $e)
            if ($e.ChangedButton -eq 'Middle') { $e.Handled = $true; Invoke-Jump $sender.Tag 1 }
        })
}

#endregion

#region Screen checker

function Close-Identifiers {
    foreach ($w in @($script:Identifiers)) { $w.Close() }
    $script:Identifiers.Clear()
}

function New-IdentifierContent($Screen) {
    $border = New-Object System.Windows.Controls.Border
    $border.Background = New-Brush '#E60F172A'
    $border.BorderBrush = New-Brush (Get-ScreenColor $Screen.Number)
    $border.BorderThickness = 8
    $border.CornerRadius = 28
    $border.Margin = 10
    $stack = New-Object System.Windows.Controls.StackPanel
    $stack.VerticalAlignment = 'Center'
    $number = New-Text ([string]$Screen.Number) 150 (Get-ScreenColor $Screen.Number)
    $number.FontWeight = 'Bold'
    $stack.Children.Add($number) | Out-Null
    $primary = if ($Screen.Primary) { '  -  primary' } else { '' }
    $stack.Children.Add((New-Text "Screen $($Screen.Number)$primary" 20)) | Out-Null
    $count = @(Get-ScreenWindows $Screen).Count
    $stack.Children.Add((New-Text "$($Screen.Width) x $($Screen.Height) at $([int]($Screen.Dpi / 0.96))%  -  $count window(s)" 14 '#94A3B8')) | Out-Null
    $border.Child = $stack
    $border
}

function Show-ScreenNumbers {
    Update-State
    Close-Identifiers
    foreach ($s in $script:Screens) {
        $w = New-Overlay "Screen $($s.Number)"
        $w.ShowActivated = $false
        $w.Content = New-IdentifierContent $s
        $w.Add_MouseDown({ Close-Identifiers })
        $script:Identifiers.Add($w) | Out-Null
        $width = [int](360 * $s.Dpi / 96)
        $height = [int](320 * $s.Dpi / 96)
        Show-Overlay $w $s ($s.X + [int](($s.Width - $width) / 2)) ($s.Y + [int](($s.Height - $height) / 2)) $width $height
        Start-Pop $w.Content 0 0 0
    }
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromSeconds(3.5)
    $timer.Add_Tick({ param($sender, $e) $sender.Stop(); Close-Identifiers })
    $timer.Start()
}

#endregion

#region Radial menu

function Close-Radials {
    foreach ($r in @($script:Radials)) { $r.Window.Close() }
    $script:Radials.Clear()
}

# Level 'Screens' shows the screen ring; level 'Windows' shows the windows of one screen.
function Open-Radial {
    param($HostScreen, $Screen, [string]$Level = 'Screens', [IntPtr]$Highlight = [IntPtr]::Zero)
    $w = New-Overlay 'Window radial menu'
    $root = New-Object System.Windows.Controls.Canvas
    $root.Background = New-Brush '#B0020617'
    $w.Content = $root
    $target = if ($Screen) { $Screen } else { $HostScreen }
    $radial = @{ Window = $w; Host = $HostScreen.Device; Screen = $target.Device; Level = $Level; Page = 0; Highlight = $Highlight }
    $w.Tag = $radial
    $root.Add_MouseLeftButtonUp({ param($sender, $e) if ($e.OriginalSource -eq $sender) { Close-Radials } })
    $root.Add_MouseRightButtonUp({ Close-Radials })
    $w.Add_KeyDown({ param($sender, $e) if ($e.Key -eq 'Escape') { Close-Radials } })
    $w.Add_Closed({ param($sender, $e) $script:Radials.Remove($sender.Tag) })
    $script:Radials.Add($radial) | Out-Null
    Show-Overlay $w $HostScreen $HostScreen.X $HostScreen.Y $HostScreen.Width $HostScreen.Height
    Set-RadialContent $radial $true
    $w.Activate() | Out-Null
}

function Show-RadialMenu($HostScreen) {
    Update-State
    Close-Radials
    if (-not $HostScreen) { $HostScreen = Get-CurrentScreen }
    Open-Radial -HostScreen $HostScreen -Level 'Screens'
}

function Show-AllRadials {
    Update-State
    Close-Radials
    foreach ($s in $script:Screens) { Open-Radial -HostScreen $s -Screen $s -Level 'Windows' }
}

function Update-Radials {
    foreach ($radial in @($script:Radials)) { Set-RadialContent $radial $false }
}

function Add-RadialElement($Canvas, $Element, [double]$CenterX, [double]$CenterY, [double]$Width, [double]$Height) {
    $Element.Width = $Width
    $Element.Height = $Height
    [System.Windows.Controls.Canvas]::SetLeft($Element, $CenterX - $Width / 2)
    [System.Windows.Controls.Canvas]::SetTop($Element, $CenterY - $Height / 2)
    $Canvas.Children.Add($Element) | Out-Null
}

function New-RadialTile([string]$Border) {
    $tile = New-Object System.Windows.Controls.Border
    $tile.Background = New-Brush '#F21E293B'
    $tile.BorderBrush = New-Brush $Border
    $tile.BorderThickness = 2
    $tile.CornerRadius = 16
    $tile.Cursor = [System.Windows.Input.Cursors]::Hand
    $tile.Add_MouseEnter({ param($sender, $e) $sender.Background = New-Brush '#FF334155' })
    $tile.Add_MouseLeave({ param($sender, $e) $sender.Background = New-Brush '#F21E293B' })
    $tile
}

function Set-RadialContent($Radial, [bool]$Animate) {
    $canvas = $Radial.Window.Content
    $canvas.Children.Clear()
    $hostScreen = $script:Screens | Where-Object { $_.Device -eq $Radial.Host } | Select-Object -First 1
    $screen = $script:Screens | Where-Object { $_.Device -eq $Radial.Screen } | Select-Object -First 1
    if (-not $hostScreen -or -not $screen) { $Radial.Window.Close(); return }
    $scale = $hostScreen.Dpi / 96.0
    $width = $hostScreen.Width / $scale
    $height = $hostScreen.Height / $scale
    $cx = $width / 2
    $cy = $height / 2
    $radius = [math]::Min($width, $height) * 0.34
    $showWindows = $Radial.Level -eq 'Windows'

    if ($showWindows) { $items = @(Get-ScreenWindows $screen) } else { $items = @($script:Screens) }
    $perPage = 12
    $pages = [int][math]::Max(1, [math]::Ceiling($items.Count / $perPage))
    $Radial.Page = (($Radial.Page % $pages) + $pages) % $pages
    $shown = @($items | Select-Object -Skip ($Radial.Page * $perPage) -First $perPage)
    $tileWidth = 150
    if ($shown.Count -gt 1) { $tileWidth = [math]::Max(92, [math]::Min(150, 2 * [math]::PI * $radius / $shown.Count - 8)) }

    for ($i = 0; $i -lt $shown.Count; $i++) {
        $item = $shown[$i]
        $angle = -[math]::PI / 2 + 2 * [math]::PI * $i / $shown.Count
        $x = $cx + $radius * [math]::Cos($angle) * [math]::Min(1.5, $width / $height)
        $y = $cy + $radius * [math]::Sin($angle)
        $stack = New-Object System.Windows.Controls.StackPanel
        $stack.VerticalAlignment = 'Center'
        $stack.Margin = 6
        if ($showWindows) {
            $color = if ($item.Handle -eq $Radial.Highlight) { '#FFFFFF' } else { Get-ScreenColor $screen.Number }
            $tile = New-RadialTile $color
            $stack.Children.Add((New-WindowImage $item 32)) | Out-Null
            $title = New-Text $item.Title 12
            $title.Margin = '0,4,0,0'
            $stack.Children.Add($title) | Out-Null
            $state = if ($item.Minimized) { 'minimized' } elseif ($item.Elevated) { 'administrator' } else { $item.ProcessName }
            $stack.Children.Add((New-Text $state 10 '#94A3B8')) | Out-Null
            $grid = New-Object System.Windows.Controls.Grid
            $grid.Children.Add($stack) | Out-Null
            $badge = New-Badge $item 30
            $badge.HorizontalAlignment = 'Left'
            $badge.VerticalAlignment = 'Top'
            $badge.Margin = 4
            $grid.Children.Add($badge) | Out-Null
            $tile.Child = $grid
            if ($item.Minimized) { $grid.Opacity = 0.55 }
            $tile.ToolTip = "$($item.Title)`nClick: activate.  Hover the number, wheel or middle-click: move to another screen."
            $tile.Tag = $item.Handle
            $tile.Add_MouseLeftButtonUp({
                    param($sender, $e)
                    $e.Handled = $true
                    $handle = $sender.Tag
                    Close-Radials
                    $Native::Activate($handle)
                })
            Add-JumpGestures $tile
        }
        else {
            $tile = New-RadialTile (Get-ScreenColor $item.Number)
            $number = New-Text ([string]$item.Number) 44 (Get-ScreenColor $item.Number)
            $number.FontWeight = 'Bold'
            $stack.Children.Add($number) | Out-Null
            $stack.Children.Add((New-Text "$(@(Get-ScreenWindows $item).Count) window(s)" 12 '#94A3B8')) | Out-Null
            $tile.Child = $stack
            $tile.Tag = @{ Radial = $Radial; Device = $item.Device }
            $tile.Add_MouseLeftButtonUp({
                    param($sender, $e)
                    $e.Handled = $true
                    $r = $sender.Tag.Radial
                    $r.Screen = $sender.Tag.Device
                    $r.Level = 'Windows'
                    $r.Page = 0
                    Set-RadialContent $r $true
                })
        }
        Add-RadialElement $canvas $tile $x $y $tileWidth 108
        if ($Animate) { Start-Pop $tile ($cx - $x) ($cy - $y) (28 * $i) }
    }

    $hub = New-Object System.Windows.Controls.StackPanel
    $heading = if ($showWindows) { "Screen $($screen.Number)" } else { 'Screens' }
    $head = New-Text $heading 26 (Get-ScreenColor $screen.Number)
    $head.FontWeight = 'Bold'
    $hub.Children.Add($head) | Out-Null
    $sub = if ($showWindows) { "$($items.Count) window(s)" } else { 'Pick a screen' }
    if ($pages -gt 1) { $sub += "  -  page $($Radial.Page + 1) of $pages" }
    $hub.Children.Add((New-Text $sub 12 '#CBD5E1')) | Out-Null
    $buttons = New-Object System.Windows.Controls.WrapPanel
    $buttons.HorizontalAlignment = 'Center'
    $buttons.Margin = '0,8,0,0'
    $tag = @{ Radial = $Radial; Device = $screen.Device }
    $list = @()
    if ($showWindows) {
        if ($pages -gt 1) {
            $list += New-Button 'Previous' '' { param($s, $e) $s.Tag.Radial.Page--; Set-RadialContent $s.Tag.Radial $true } $tag
            $list += New-Button 'Next' '' { param($s, $e) $s.Tag.Radial.Page++; Set-RadialContent $s.Tag.Radial $true } $tag
        }
        $list += New-Button 'Cascade' 'Cascade the windows on this screen' {
            param($s, $e)
            $device = $s.Tag.Device
            Close-Radials
            Invoke-Safely { Invoke-CascadeScreen ($script:Screens | Where-Object { $_.Device -eq $device }) }
        } $tag
        $list += New-Button 'Gather here' 'Move all windows to this screen and cascade them' {
            param($s, $e)
            $device = $s.Tag.Device
            Close-Radials
            Invoke-Safely { Invoke-Gather ($script:Screens | Where-Object { $_.Device -eq $device }) }
        } $tag
        $list += New-Button 'Screens' 'Back to the screen ring' {
            param($s, $e) $s.Tag.Radial.Level = 'Screens'; $s.Tag.Radial.Page = 0; Set-RadialContent $s.Tag.Radial $true
        } $tag
    }
    else {
        $list += New-Button 'Cascade each' '' { Close-Radials; Invoke-Safely { Invoke-CascadeEach } } $tag
        $list += New-Button 'Show all' 'One radial on every screen' { Invoke-Safely { Show-AllRadials } } $tag
    }
    $list += New-Button 'Close' 'Esc' { Close-Radials } $tag
    foreach ($b in $list) { $buttons.Children.Add($b) | Out-Null }
    $hub.Children.Add($buttons) | Out-Null
    Add-RadialElement $canvas $hub $cx $cy 340 150
    if ($Animate) { Start-Fade $hub 0 1 250 }
}

#endregion

#region Dock

function Close-Dock {
    $Native::RemoveBar()
    if ($script:Dock) {
        $d = $script:Dock
        $script:Dock = $null
        $d.HideTimer.Stop()
        $d.Window.Close()
    }
}

function New-DockItem($Window) {
    $item = New-Object System.Windows.Controls.Grid
    $item.Width = 48
    $item.Height = 48
    $item.Margin = 2
    $item.Cursor = [System.Windows.Input.Cursors]::Hand
    $screen = Get-ScreenOf $Window
    $frame = New-Object System.Windows.Controls.Border
    $frame.CornerRadius = 9
    $frame.BorderThickness = 2
    $frame.Margin = 1
    $selected = $script:Selected.ContainsKey([long]$Window.Handle)
    $frame.BorderBrush = if ($selected) { New-Brush '#FFFFFF' } else { [System.Windows.Media.Brushes]::Transparent }
    $frame.Background = if ($selected) { New-Brush '#475569' } else { New-Brush '#01000000' }
    $item.Children.Add($frame) | Out-Null
    $image = New-WindowImage $Window 30
    if ($Window.Minimized) { $image.Opacity = 0.4 }
    $item.Children.Add($image) | Out-Null
    $bar = New-Object System.Windows.Controls.Border
    $bar.Height = 3
    $bar.Width = 22
    $bar.CornerRadius = 2
    $bar.VerticalAlignment = 'Bottom'
    $bar.Margin = '0,0,0,3'
    $bar.Background = New-Brush (Get-ScreenColor $screen.Number)
    $item.Children.Add($bar) | Out-Null
    $badge = New-Badge $Window 21
    $badge.HorizontalAlignment = 'Right'
    $badge.VerticalAlignment = 'Top'
    $item.Children.Add($badge) | Out-Null
    $item.ToolTip = "$(Get-WindowNumber $Window). $($Window.Title)`nScreen $($screen.Number)`nClick: activate.  Ctrl+click: select.  Right-click: radial menu.`nHover the number, wheel or middle-click: move to another screen."
    $item.Tag = $Window.Handle
    $item.Add_MouseLeftButtonUp({
            param($sender, $e)
            $e.Handled = $true
            $key = [long]$sender.Tag
            if ($Native::ControlDown()) {
                if ($script:Selected.ContainsKey($key)) { $script:Selected.Remove($key) } else { $script:Selected[$key] = $true }
                Invoke-Safely { Update-Views -Force }
            }
            else { $Native::Activate($sender.Tag) }
        })
    $item.Add_MouseRightButtonUp({
            param($sender, $e)
            $e.Handled = $true
            $handle = $sender.Tag
            Invoke-Safely {
                Update-State
                Close-Radials
                $win = $script:Windows | Where-Object { $_.Handle -eq $handle } | Select-Object -First 1
                if ($win) {
                    Open-Radial -HostScreen (Get-ScreenByNumber $script:Cfg.DockScreen) -Screen (Get-ScreenOf $win) -Level 'Windows' -Highlight $handle
                }
            }
        })
    Add-JumpGestures $item
    $item
}

function New-DockButton([int]$Glyph, [string]$Tip, [scriptblock]$Click) {
    $b = New-Button (New-Glyph $Glyph 16) $Tip $Click $null
    $b.Width = 36
    $b.Height = 36
    $b.Padding = 0
    $b.Margin = 2
    $b
}

function Open-Dock {
    Close-Dock
    $w = New-Overlay 'Windows Cascade dock'
    $w.ShowActivated = $false
    $border = New-Object System.Windows.Controls.Border
    $border.Background = New-Brush '#F20F172A'
    $border.BorderBrush = New-Brush '#475569'
    $border.BorderThickness = 1
    $panel = New-Object System.Windows.Controls.StackPanel
    $panel.HorizontalAlignment = 'Center'
    $panel.VerticalAlignment = 'Center'
    $border.Child = $panel
    $w.Content = $border
    $hide = New-Object System.Windows.Threading.DispatcherTimer
    $hide.Interval = [TimeSpan]::FromMilliseconds(900)
    $script:Dock = @{ Window = $w; Panel = $panel; Border = $border; HideTimer = $hide; Out = $false; Reserved = $null; Retries = 0 }
    $hide.Add_Tick({
            param($sender, $e)
            $sender.Stop()
            if ($script:Dock -and -not $script:Dock.Window.IsMouseOver) { $script:Dock.Out = $false; Set-DockPosition }
        })
    $w.Add_MouseEnter({
            if (-not $script:Dock -or $script:Cfg.DockMode -ne 'AutoHide') { return }
            $script:Dock.HideTimer.Stop()
            if (-not $script:Dock.Out) { $script:Dock.Out = $true; Set-DockPosition; Start-Fade $script:Dock.Panel 0 1 200 }
        })
    $w.Add_MouseLeave({ if ($script:Dock -and $script:Cfg.DockMode -eq 'AutoHide') { $script:Dock.HideTimer.Start() } })
    $Native::MakeNoActivate((Get-Handle $w))
    $w.Left = -20000
    $w.Top = -20000
    $w.Show()
    Set-DockContent
    Start-Fade $border 0 1 300
}

function Set-DockContent {
    if (-not $script:Dock) { return }
    $vertical = $script:Cfg.DockEdge -eq 'Left' -or $script:Cfg.DockEdge -eq 'Right'
    $panel = $script:Dock.Panel
    $panel.Children.Clear()
    $panel.Orientation = if ($vertical) { 'Vertical' } else { 'Horizontal' }

    $grip = New-Object System.Windows.Controls.Border
    $grip.Width = if ($vertical) { 40 } else { 18 }
    $grip.Height = if ($vertical) { 18 } else { 40 }
    $grip.Background = New-Brush '#01000000'
    $grip.Cursor = [System.Windows.Input.Cursors]::SizeAll
    $grip.ToolTip = 'Drag the dock to any edge of any screen'
    $grip.Child = New-Glyph 0xE700 12
    $grip.Add_MouseLeftButtonDown({ param($sender, $e) $sender.CaptureMouse() | Out-Null; $e.Handled = $true })
    $grip.Add_MouseLeftButtonUp({
            param($sender, $e)
            if (-not $sender.IsMouseCaptured) { return }
            $sender.ReleaseMouseCapture()
            Invoke-Safely { Move-DockToCursor }
        })
    $panel.Children.Add($grip) | Out-Null

    foreach ($win in @($script:Windows | Sort-Object { Get-WindowNumber $_ })) { $panel.Children.Add((New-DockItem $win)) | Out-Null }

    $separator = New-Object System.Windows.Controls.Border
    $separator.Width = if ($vertical) { 36 } else { 1 }
    $separator.Height = if ($vertical) { 1 } else { 36 }
    $separator.Margin = 5
    $separator.Background = New-Brush '#475569'
    $panel.Children.Add($separator) | Out-Null

    $buttons = @(
        New-DockButton 0xE737 'Cascade the selected windows here; with no selection, cascade each screen' {
            Invoke-Safely {
                if ($script:Selected.Count) { Invoke-CascadeSelected (Get-CurrentScreen) } else { Invoke-CascadeEach }
                Update-Views -Force
            }
        }
        New-DockButton 0xE8A0 'Move all windows to this screen' { Invoke-Safely { Invoke-Gather (Get-CurrentScreen); Update-Views -Force } }
        New-DockButton 0xEA3A 'Radial menu' { Invoke-Safely { Show-RadialMenu (Get-CurrentScreen) } }
        New-DockButton 0xE7F4 'Identify screens' { Invoke-Safely { Show-ScreenNumbers } }
        New-DockButton 0xE7A7 'Undo last move' { Invoke-Safely { Invoke-UndoLast; Update-Views -Force } }
        New-DockButton 0xE80F 'Open the main window' { Show-MainWindow }
        New-DockButton 0xE711 'Close the dock' { $script:Ui.DockCheck.IsChecked = $false }
    )
    foreach ($b in $buttons) { $panel.Children.Add($b) | Out-Null }
    Set-DockPosition
}

function Set-DockPosition {
    if (-not $script:Dock) { return }
    $d = $script:Dock
    $screen = Get-ScreenByNumber $script:Cfg.DockScreen
    $edge = [string]$script:Cfg.DockEdge
    $mode = [string]$script:Cfg.DockMode
    $vertical = $edge -eq 'Left' -or $edge -eq 'Right'
    $scale = $screen.Dpi / 96.0
    $needed = 30 + @($script:Windows).Count * 52 + 12 + 7 * 40 + 16
    $thick = [int](64 * $scale)
    $available = if ($vertical) { $screen.WorkHeight } else { $screen.WorkWidth }
    if ($mode -eq 'Reserve') { $available = if ($vertical) { $screen.Height } else { $screen.Width } }
    $fit = [math]::Min(1.0, $available / ($needed * $scale))
    $length = [int][math]::Min($available, $needed * $scale)

    $collapsed = $mode -eq 'AutoHide' -and -not $d.Out
    $d.Panel.Visibility = if ($collapsed) { 'Hidden' } else { 'Visible' }
    $d.Border.Background = if ($collapsed) { New-Brush '#FF3B82F6' } else { New-Brush '#F20F172A' }
    if ($collapsed) { $thick = [int][math]::Max(5, 6 * $scale) }

    $x = $screen.WorkX + [int](($screen.WorkWidth - $length) / 2)
    $y = $screen.WorkY + [int](($screen.WorkHeight - $length) / 2)
    switch ($edge) {
        'Left' { $x = $screen.WorkX; $width = $thick; $height = $length }
        'Right' { $x = $screen.WorkX + $screen.WorkWidth - $thick; $width = $thick; $height = $length }
        'Top' { $y = $screen.WorkY; $width = $length; $height = $thick }
        default { $y = $screen.WorkY + $screen.WorkHeight - $thick; $width = $length; $height = $thick }
    }

    if ($mode -eq 'Reserve') {
        # Re-registering is only needed when the strip itself changes.
        $key = "$($screen.Device)|$edge|$($screen.X),$($screen.Y),$($screen.Width),$($screen.Height)|$thick"
        if (-not $d.Reserved -or $d.Reserved.Key -ne $key) {
            $strip = $Native::ReserveBar((Get-Handle $d.Window), $screen, $script:Edges[$edge], $thick)
            if ($strip) { $d.Reserved = @{ Key = $key; Strip = $strip } }
            else { Set-Status 'Windows refused to reserve space; the dock is overlaid instead.' }
        }
        if ($d.Reserved) { $x, $y, $width, $height = $d.Reserved.Strip }
    }
    elseif ($d.Reserved) { $Native::RemoveBar(); $d.Reserved = $null }

    Set-OverlayBounds $d.Window $screen $x $y $width $height $fit
}

# Dropping the grip snaps the dock to the closest edge of the screen under the mouse.
function Move-DockToCursor {
    $p = $Native::Cursor()
    $s = Get-ScreenAtPoint $p[0] $p[1]
    $distance = @{
        Left = ($p[0] - $s.X) / $s.Width; Right = ($s.X + $s.Width - $p[0]) / $s.Width
        Top = ($p[1] - $s.Y) / $s.Height; Bottom = ($s.Y + $s.Height - $p[1]) / $s.Height
    }
    $script:Cfg.DockEdge = ($distance.GetEnumerator() | Sort-Object Value | Select-Object -First 1).Key
    $script:Cfg.DockScreen = $s.Number
    Export-Settings
    Sync-Controls
    Set-DockContent
}

# The taskbar or an Explorer restart can drop the reservation; register again, a limited number of times.
function Test-DockReservation {
    $d = $script:Dock
    if (-not $d -or -not $d.Reserved) { return }
    $screen = Get-ScreenByNumber $script:Cfg.DockScreen
    $x, $y, $w, $h = $d.Reserved.Strip
    $held = switch ($script:Cfg.DockEdge) {
        'Left' { $screen.WorkX -ge $x + $w }
        'Right' { $screen.WorkX + $screen.WorkWidth -le $x }
        'Top' { $screen.WorkY -ge $y + $h }
        default { $screen.WorkY + $screen.WorkHeight -le $y }
    }
    if ($held) { $d.Retries = 0; return }
    if ($d.Retries -ge 3) { return }
    $d.Retries++
    $Native::RemoveBar()
    $d.Reserved = $null
    Set-DockPosition
}

#endregion

#region Bubble

function Close-Bubble {
    if ($script:Bubble) {
        $script:Bubble.Window.Close()
        $script:Bubble = $null
    }
}

function Open-Bubble {
    Close-Bubble
    $w = New-Overlay 'Windows Cascade bubble'
    $w.ShowActivated = $false
    $grid = New-Object System.Windows.Controls.Grid
    $grid.Cursor = [System.Windows.Input.Cursors]::Hand
    $circle = New-Object System.Windows.Shapes.Ellipse
    $circle.Fill = New-Brush '#F21D4ED8'
    $circle.Stroke = New-Brush '#FFFFFF'
    $circle.StrokeThickness = 2
    $circle.Margin = 2
    $grid.Children.Add($circle) | Out-Null
    $count = New-Text ([string]@($script:Windows).Count) 20 '#FFFFFF'
    $count.FontWeight = 'Bold'
    $grid.Children.Add($count) | Out-Null
    $grid.ToolTip = "Click: radial menu.  Drag: move.`nRight-click: main window."
    $w.Content = $grid
    $script:Bubble = @{ Window = $w; Count = $count; Start = $null; Dragged = $false }
    $grid.Add_MouseLeftButtonDown({
            param($sender, $e)
            $snap = $Native::Capture((Get-Handle $script:Bubble.Window))
            $p = $Native::Cursor()
            $script:Bubble.Start = @($p[0], $p[1], $snap.X, $snap.Y, $snap.Width, $snap.Height)
            $script:Bubble.Dragged = $false
            $sender.CaptureMouse() | Out-Null
        })
    $grid.Add_MouseMove({
            param($sender, $e)
            if (-not $sender.IsMouseCaptured) { return }
            $s = $script:Bubble.Start
            $p = $Native::Cursor()
            $dx = $p[0] - $s[0]
            $dy = $p[1] - $s[1]
            if ([math]::Abs($dx) + [math]::Abs($dy) -gt 5) { $script:Bubble.Dragged = $true }
            if ($script:Bubble.Dragged) { $Native::SetBounds((Get-Handle $script:Bubble.Window), $s[2] + $dx, $s[3] + $dy, $s[4], $s[5]) }
        })
    $grid.Add_MouseLeftButtonUp({
            param($sender, $e)
            if (-not $sender.IsMouseCaptured) { return }
            $sender.ReleaseMouseCapture()
            Invoke-Safely {
                if ($script:Bubble.Dragged) {
                    $snap = $Native::Capture((Get-Handle $script:Bubble.Window))
                    $script:Cfg.BubbleX = $snap.X
                    $script:Cfg.BubbleY = $snap.Y
                    Export-Settings
                    Set-BubblePosition
                }
                else { Show-RadialMenu (Get-CurrentScreen) }
            }
        })
    $grid.Add_MouseRightButtonUp({ Show-MainWindow })
    $w.Left = -20000
    $w.Top = -20000
    $Native::MakeNoActivate((Get-Handle $w))
    $w.Show()
    Set-BubblePosition
    Start-Pop $grid 0 0 0
}

function Set-BubblePosition {
    if (-not $script:Bubble) { return }
    $x = $script:Cfg.BubbleX
    $y = $script:Cfg.BubbleY
    if ($null -eq $x -or $null -eq $y) {
        $s = Get-ScreenByNumber 0
        $x = $s.WorkX + $s.WorkWidth - [int](90 * $s.Dpi / 96)
        $y = $s.WorkY + [int]($s.WorkHeight * 0.7)
    }
    $screen = Get-ScreenAtPoint ([int]$x + 20) ([int]$y + 20)
    $size = [int](60 * $screen.Dpi / 96)
    # A saved position can be on a screen that is no longer connected.
    $x = [math]::Min($screen.WorkX + $screen.WorkWidth - $size, [math]::Max($screen.WorkX, [int]$x))
    $y = [math]::Min($screen.WorkY + $screen.WorkHeight - $size, [math]::Max($screen.WorkY, [int]$y))
    Set-OverlayBounds $script:Bubble.Window $screen $x $y $size $size
}

#endregion

#region Main window

function Set-Status([string]$Text) {
    if ($script:Ui.ContainsKey('StatusText')) { $script:Ui.StatusText.Text = $Text }
    else { Write-Verbose $Text }
}

function Show-MainWindow {
    if (-not $script:Main) { return }
    if ($script:Main.WindowState -eq 'Minimized') { $script:Main.WindowState = 'Normal' }
    $script:Main.Activate() | Out-Null
}

# Keeps the main window readable on screens whose scaling differs from the one WPF started with.
function Update-MainZoom {
    if (-not $script:Main -or -not $script:Screens.Count) { return }
    $snap = $Native::Capture((Get-Handle $script:Main))
    if (-not $snap -or $script:Main.WindowState -eq 'Minimized') { return }
    $screen = Get-ScreenAtPoint ($snap.X + [int]($snap.Width / 2)) ($snap.Y + [int]($snap.Height / 2))
    $zoom = Get-ZoomFor $script:Main $screen
    if ([math]::Abs($zoom - $script:MainZoom) -lt 0.01) { return }
    $script:MainZoom = $zoom
    $script:Main.Content.LayoutTransform = New-Object System.Windows.Media.ScaleTransform $zoom, $zoom
}

function Set-ScreenMap {
    $map = $script:Ui.Map
    $map.Children.Clear()
    $left = ($script:Screens | Measure-Object X -Minimum).Minimum
    $top = ($script:Screens | Measure-Object Y -Minimum).Minimum
    $right = ($script:Screens | ForEach-Object { $_.X + $_.Width } | Measure-Object -Maximum).Maximum
    $bottom = ($script:Screens | ForEach-Object { $_.Y + $_.Height } | Measure-Object -Maximum).Maximum
    $scale = [math]::Min(600 / ($right - $left), 126 / ($bottom - $top))
    foreach ($s in $script:Screens) {
        $tile = New-RadialTile (Get-ScreenColor $s.Number)
        $tile.CornerRadius = 6
        $tile.Width = [math]::Max(30, $s.Width * $scale - 3)
        $tile.Height = [math]::Max(24, $s.Height * $scale - 3)
        $label = New-Text "$($s.Number)   ($(@(Get-ScreenWindows $s).Count))" 16
        $label.FontWeight = 'Bold'
        $tile.Child = $label
        $tile.ToolTip = "Screen $($s.Number): $($s.Width) x $($s.Height). Click for its radial menu."
        $tile.Tag = $s.Device
        $tile.Add_MouseLeftButtonUp({
                param($sender, $e)
                $device = $sender.Tag
                Invoke-Safely {
                    Update-State
                    Close-Radials
                    $target = $script:Screens | Where-Object { $_.Device -eq $device }
                    Open-Radial -HostScreen (Get-CurrentScreen) -Screen $target -Level 'Windows'
                }
            })
        [System.Windows.Controls.Canvas]::SetLeft($tile, ($s.X - $left) * $scale)
        [System.Windows.Controls.Canvas]::SetTop($tile, ($s.Y - $top) * $scale)
        $map.Children.Add($tile) | Out-Null
    }
}

function New-WindowRow($Window) {
    $row = New-Object System.Windows.Controls.DockPanel
    $row.Margin = '0,2'
    $row.Background = [System.Windows.Media.Brushes]::Transparent
    $check = New-Object System.Windows.Controls.CheckBox
    $check.IsChecked = $script:Selected.ContainsKey([long]$Window.Handle)
    $check.Tag = [long]$Window.Handle
    $check.Margin = '0,0,6,0'
    $check.VerticalAlignment = 'Center'
    $check.Add_Click({
            param($sender, $e)
            if ($sender.IsChecked) { $script:Selected[$sender.Tag] = $true } else { $script:Selected.Remove($sender.Tag) }
            Invoke-Safely { Set-DockContent; $script:Signature = Get-Signature }
        })
    # Jump gestures sit on the number only, so the wheel still scrolls the list elsewhere.
    $hit = New-Object System.Windows.Controls.Border
    $hit.Child = New-Badge $Window 22
    $hit.Margin = '0,0,6,0'
    $hit.Tag = $Window.Handle
    $hit.ToolTip = 'Hover, wheel or middle-click: move to another screen'
    Add-JumpGestures $hit
    $image = New-WindowImage $Window 18
    $image.Margin = '0,0,6,0'
    foreach ($element in $check, $hit, $image) {
        [System.Windows.Controls.DockPanel]::SetDock($element, 'Left')
        $row.Children.Add($element) | Out-Null
    }
    $note = if ($Window.Minimized) { '  (minimized)' } elseif ($Window.Elevated) { '  (administrator)' } else { '' }
    $title = New-Text ($Window.Title + $note) 12
    $title.HorizontalAlignment = 'Left'
    $title.ToolTip = "$($Window.Title)`n$($Window.ProcessName)`nDouble-click: activate."
    if ($Window.Minimized) { $row.Opacity = 0.55 }
    $row.Children.Add($title) | Out-Null
    $row.Tag = $Window.Handle
    $row.Add_MouseLeftButtonDown({
            param($sender, $e)
            if ($e.ClickCount -eq 2) { $Native::Activate($sender.Tag) }
        })
    $row
}

function Set-Cards {
    $cards = $script:Ui.Cards
    $cards.Children.Clear()
    # Fade in only when windows appear, close or move; a title change redraws silently.
    $layout = (@($script:Windows | ForEach-Object { "$([long]$_.Handle):$($_.Device)" }) | Sort-Object) -join ';'
    $animate = $layout -ne $script:CardSignature
    $script:CardSignature = $layout
    $index = 0
    foreach ($s in @($script:Screens | Sort-Object X, Y)) {
        $card = New-Object System.Windows.Controls.Border
        $card.Width = 450
        $card.Margin = '0,0,10,10'
        $card.Padding = 10
        $card.CornerRadius = 10
        $card.Background = New-Brush '#1E293B'
        $card.BorderBrush = New-Brush (Get-ScreenColor $s.Number)
        $card.BorderThickness = '0,4,0,0'
        $card.VerticalAlignment = 'Top'
        $stack = New-Object System.Windows.Controls.StackPanel
        $primary = if ($s.Primary) { '  (primary)' } else { '' }
        $windows = @(Get-ScreenWindows $s)
        $head = New-Text "Screen $($s.Number)$primary  -  $($windows.Count) window(s)" 15
        $head.FontWeight = 'SemiBold'
        $head.HorizontalAlignment = 'Left'
        $stack.Children.Add($head) | Out-Null
        $bar = New-Object System.Windows.Controls.WrapPanel
        $bar.Margin = '0,6,0,2'
        $bar.Children.Add((New-Button 'Cascade' '' { param($b, $e) Invoke-Safely { Invoke-CascadeScreen (Get-ScreenByNumber $b.Tag) } } $s.Number)) | Out-Null
        $bar.Children.Add((New-Button 'Gather here' 'Move all windows to this screen' { param($b, $e) Invoke-Safely { Invoke-Gather (Get-ScreenByNumber $b.Tag) } } $s.Number)) | Out-Null
        $bar.Children.Add((New-Button 'Selected here' 'Cascade the ticked windows on this screen' { param($b, $e) Invoke-Safely { Invoke-CascadeSelected (Get-ScreenByNumber $b.Tag) } } $s.Number)) | Out-Null
        $stack.Children.Add($bar) | Out-Null
        foreach ($win in $windows) { $stack.Children.Add((New-WindowRow $win)) | Out-Null }
        $card.Child = $stack
        $cards.Children.Add($card) | Out-Null
        if ($animate) { Start-Fade $card 0 1 220 (60 * $index) }
        $index++
    }
}

function Get-ScreenSignature { ($script:Screens | ForEach-Object { "$($_.Device),$($_.X),$($_.Y),$($_.Width),$($_.Height),$($_.Dpi)" }) -join ';' }

function Get-Signature {
    $windows = $script:Windows | Sort-Object { Get-WindowNumber $_ } | ForEach-Object {
        "$([long]$_.Handle),$($_.Device),$($_.Minimized),$($_.Elevated),$($_.Title)"
    }
    (Get-ScreenSignature) + '|' + ($windows -join ';') + '|' + (($script:Selected.Keys | Sort-Object) -join ',')
}

function Update-Views([switch]$Force) {
    Update-State
    $screens = Get-ScreenSignature
    if ($screens -ne $script:ScreenSignature) {
        $first = -not $script:ScreenSignature
        $script:ScreenSignature = $screens
        if (-not $first) {
            Close-Radials
            Close-Identifiers
            Sync-Controls
            if ($script:Dock) { $script:Dock.Reserved = $null; $script:Dock.Retries = 0; $Native::RemoveBar() }
            Set-BubblePosition
            $script:MainZoom = 0
            Update-MainZoom
        }
    }
    $signature = Get-Signature
    if (-not $Force -and $signature -eq $script:Signature) { return }
    $script:Signature = $signature
    if ($script:Main) {
        Set-ScreenMap
        Set-Cards
    }
    Set-DockContent
    if ($script:Bubble) { $script:Bubble.Count.Text = [string]@($script:Windows).Count }
}

function Sync-Controls {
    $script:Loading = $true
    $combo = $script:Ui.ScreenCombo
    $combo.Items.Clear()
    foreach ($s in $script:Screens) { $combo.Items.Add("Screen $($s.Number)") | Out-Null }
    $combo.SelectedItem = "Screen $((Get-ScreenByNumber $script:Cfg.DockScreen).Number)"
    $script:Ui.ModeCombo.SelectedItem = $script:Cfg.DockMode
    $script:Ui.EdgeCombo.SelectedItem = $script:Cfg.DockEdge
    $script:Ui.UniformCheck.IsChecked = [bool]$script:Cfg.Uniform
    $script:Ui.SizeSlider.Value = $script:Cfg.SizePercent
    $script:Ui.SizeText.Text = "$($script:Cfg.SizePercent)%"
    $script:Ui.DockCheck.IsChecked = [bool]$script:Cfg.DockEnabled
    $script:Ui.BubbleCheck.IsChecked = [bool]$script:Cfg.BubbleEnabled
    $script:Loading = $false
}

function New-MainWindow {
    $w = [System.Windows.Markup.XamlReader]::Parse($script:MainXaml)
    $w.Resources = [System.Windows.Markup.XamlReader]::Parse($script:Resources)
    $w.Icon = Get-AppIcon
    foreach ($name in 'RadialButton', 'ShowAllButton', 'IdentifyButton', 'CurrentButton', 'EachButton', 'GatherButton',
        'SelectedButton', 'UndoButton', 'Map', 'Cards', 'UniformCheck', 'SizeSlider', 'SizeText', 'DockCheck', 'ModeCombo',
        'EdgeCombo', 'ScreenCombo', 'BubbleCheck', 'StatusText') {
        $script:Ui[$name] = $w.FindName($name)
    }
    foreach ($m in 'Overlay', 'AutoHide', 'Reserve') { $script:Ui.ModeCombo.Items.Add($m) | Out-Null }
    foreach ($m in 'Left', 'Top', 'Right', 'Bottom') { $script:Ui.EdgeCombo.Items.Add($m) | Out-Null }

    $script:Ui.RadialButton.Add_Click({ Invoke-Safely { Show-RadialMenu (Get-CurrentScreen) } })
    $script:Ui.ShowAllButton.Add_Click({ Invoke-Safely { Show-AllRadials } })
    $script:Ui.IdentifyButton.Add_Click({ Invoke-Safely { Show-ScreenNumbers } })
    $script:Ui.CurrentButton.Add_Click({ Invoke-Safely { Invoke-CascadeScreen (Get-CurrentScreen) } })
    $script:Ui.EachButton.Add_Click({ Invoke-Safely { Invoke-CascadeEach } })
    $script:Ui.GatherButton.Add_Click({ Invoke-Safely { Invoke-Gather (Get-CurrentScreen) } })
    $script:Ui.SelectedButton.Add_Click({ Invoke-Safely { Invoke-CascadeSelected (Get-CurrentScreen) } })
    $script:Ui.UndoButton.Add_Click({ Invoke-Safely { Invoke-UndoLast } })

    $script:Ui.UniformCheck.Add_Click({ $script:Cfg.Uniform = [bool]$script:Ui.UniformCheck.IsChecked; Export-Settings })
    $script:Ui.SizeSlider.Add_ValueChanged({
            if ($script:Loading) { return }
            $script:Cfg.SizePercent = [int]$script:Ui.SizeSlider.Value
            $script:Ui.SizeText.Text = "$($script:Cfg.SizePercent)%"
            Export-Settings
        })
    $dockToggled = {
        if ($script:Loading) { return }
        Invoke-Safely {
            $script:Cfg.DockEnabled = [bool]$script:Ui.DockCheck.IsChecked
            Export-Settings
            if ($script:Cfg.DockEnabled) { Open-Dock } else { Close-Dock }
        }
    }
    $script:Ui.DockCheck.Add_Checked($dockToggled)
    $script:Ui.DockCheck.Add_Unchecked($dockToggled)
    $dockChanged = {
        if ($script:Loading) { return }
        Invoke-Safely {
            $script:Cfg.DockMode = [string]$script:Ui.ModeCombo.SelectedItem
            $script:Cfg.DockEdge = [string]$script:Ui.EdgeCombo.SelectedItem
            if ($script:Ui.ScreenCombo.SelectedItem) { $script:Cfg.DockScreen = [int](([string]$script:Ui.ScreenCombo.SelectedItem) -replace '\D') }
            Export-Settings
            if ($script:Dock) { Open-Dock }
        }
    }
    foreach ($c in 'ModeCombo', 'EdgeCombo', 'ScreenCombo') { $script:Ui[$c].Add_SelectionChanged($dockChanged) }
    $script:Ui.BubbleCheck.Add_Click({
            Invoke-Safely {
                $script:Cfg.BubbleEnabled = [bool]$script:Ui.BubbleCheck.IsChecked
                Export-Settings
                if ($script:Cfg.BubbleEnabled) { Open-Bubble } else { Close-Bubble }
            }
        })
    $w
}

function Start-App {
    $created = $false
    $mutex = New-Object System.Threading.Mutex($true, "Local\$($script:AppName)", [ref]$created)
    if (-not $created) {
        [System.Windows.MessageBox]::Show('Windows Cascade is already running.', 'Windows Cascade') | Out-Null
        return
    }
    $script:Frame = New-Object System.Windows.Threading.DispatcherFrame
    $refresh = New-Object System.Windows.Threading.DispatcherTimer
    try {
        $Native::SetAppId('PowerShell.WpfWindowsCascade')
        Import-Settings
        Update-State
        $script:Main = New-MainWindow
        Sync-Controls
        Update-Views -Force
        $script:Main.Add_Closed({ $script:Frame.Continue = $false })
        $script:Main.Add_LocationChanged({ Invoke-Safely { Update-MainZoom } })
        $script:Main.Add_DpiChanged({ Invoke-Safely { Update-MainZoom } })
        $script:Main.Show()
        Update-MainZoom
        $script:Main.Activate() | Out-Null
        if ($script:Cfg.DockEnabled) { Open-Dock }
        if ($script:Cfg.BubbleEnabled) { Open-Bubble }
        $refresh.Interval = [TimeSpan]::FromMilliseconds(1500)
        $refresh.Add_Tick({
                # Do not rebuild while the user is clicking or pointing at the dock.
                if ([System.Windows.Input.Mouse]::LeftButton -eq 'Pressed') { return }
                if ($script:Dock -and $script:Dock.Window.IsMouseOver) { return }
                Invoke-Safely { Update-Views; Test-DockReservation }
            })
        $refresh.Start()
        [System.Windows.Threading.Dispatcher]::PushFrame($script:Frame)
    }
    finally {
        $refresh.Stop()
        Close-Radials
        Close-Identifiers
        Close-Dock
        Close-Bubble
        $script:Main = $null
        $mutex.ReleaseMutex()
        $mutex.Dispose()
    }
}

#endregion

#region Self test

function Invoke-SelfTest {
    $script:failures = 0
    function Assert([bool]$Condition, [string]$Name) {
        if ($Condition) { Write-Host "PASS  $Name" }
        else { Write-Host "FAIL  $Name" -ForegroundColor Red; $script:failures++ }
    }
    $area = @{ X = -981; Y = -1350; Width = 2400; Height = 1300 }
    $sizes = @(1..30 | ForEach-Object { , @(1440, 780) })
    $rects = @(Get-CascadeLayout -Area $area -Sizes $sizes -Step 34)
    $outside = @($rects | Where-Object { $_.X -lt $area.X -or $_.Y -lt $area.Y -or $_.X + $_.Width -gt $area.X + $area.Width -or $_.Y + $_.Height -gt $area.Y + $area.Height })
    Assert ($rects.Count -eq 30 -and $outside.Count -eq 0) 'cascade stays inside a work area with negative origin'
    Assert ($rects[1].X - $rects[0].X -eq 34 -and $rects[1].Y - $rects[0].Y -eq 34) 'cascade steps diagonally'
    Assert (@($rects | Where-Object { $_.Y -eq $area.Y }).Count -gt 1) 'cascade wraps into a new column'
    $big = @(Get-CascadeLayout -Area $area -Sizes @(, @(9000, 9000)) -Step 34)
    Assert ($big[0].Width -eq 2400 -and $big[0].Height -eq 1300) 'oversized window is clamped'

    $from = @{ Dpi = 96; WorkX = 0; WorkY = 0; WorkWidth = 1920; WorkHeight = 1040 }
    $to = @{ Dpi = 144; WorkX = -981; WorkY = -1350; WorkWidth = 2400; WorkHeight = 1300 }
    $j = Get-JumpRect -Rect @{ X = 1120; Y = 0; Width = 800; Height = 600 } -From $from -To $to
    Assert ($j.Width -eq 1200 -and $j.Height -eq 900) 'jump keeps apparent size across DPI'
    Assert ($j.X -eq -981 + 2400 - 1200 -and $j.Y -eq -1350) 'jump keeps relative position'

    Update-State
    Assert ($script:Screens.Count -ge 1) "screens found: $($script:Screens.Count)"
    foreach ($s in $script:Screens) { Write-Host "      screen $($s.Number): $($s.X),$($s.Y) $($s.Width)x$($s.Height) dpi $($s.Dpi)" }
    Write-Host "      windows found: $($script:Windows.Count)"
    $numbers = @($script:Windows | ForEach-Object { Get-WindowNumber $_ } | Sort-Object -Unique)
    Assert ($numbers.Count -eq $script:Windows.Count) 'window numbers are unique'
    Assert ([bool](Get-AppIcon)) 'window icon renders'
    Assert ([bool](New-MainWindow)) 'main window XAML loads'
    if ($script:failures) { Write-Host "$($script:failures) check(s) failed."; return 1 }
    Write-Host 'All checks passed.'
    0
}

#endregion

if ($NoRun) { return }
if ($SelfTest) { exit (Invoke-SelfTest) }
Start-App
