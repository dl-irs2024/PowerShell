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
        [DllImport("user32.dll")] static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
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

        public static bool HideOutlookItems = true;

        class ProcInfo { public string Path; public bool Elevated; public DateTime When; }
        static readonly Dictionary<uint, ProcInfo> procCache = new Dictionary<uint, ProcInfo>();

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
                // Classic Outlook: item windows share the main window's class, but only the main one ends in "Outlook".
                if (HideOutlookItems && c == "rctrl_renwnd32" && !title.ToString().EndsWith("Outlook", StringComparison.OrdinalIgnoreCase)) return true;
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
                ProcInfo pi;
                if (!procCache.TryGetValue(pid, out pi) || (DateTime.UtcNow - pi.When).TotalSeconds > 30)
                {
                    pi = new ProcInfo();
                    pi.Path = ImagePath(pid);
                    pi.Elevated = !selfElevated && IsElevated(pid);
                    pi.When = DateTime.UtcNow;
                    procCache[pid] = pi;
                }
                w.Path = pi.Path;
                w.ProcessName = w.Path.Length > 0 ? System.IO.Path.GetFileNameWithoutExtension(w.Path) : "";
                w.Elevated = pi.Elevated;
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
        public static void Minimize(IntPtr hwnd) { ShowWindowAsync(hwnd, 6); }
        public static void RestoreWindow(IntPtr hwnd) { ShowWindowAsync(hwnd, 9); }
        public static void CloseWindow(IntPtr hwnd) { PostMessage(hwnd, 0x0010, IntPtr.Zero, IntPtr.Zero); }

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
    DockScale = 100; DockWidth = 0; DockCollapsed = @()
    CascadeMarginLeft = 24; CascadeMarginBottom = 24
    BubbleSize = 60; BubbleFollow = $false; BubbleAnimate = $true; BubbleFx = $null; BubbleFy = $null
    DockSelectedMode = 'Screen'; ShowCloseItem = $true; DockAccordion = $true; HideOutlookItems = $true
    BubbleHoverIdentify = $true; BubbleClickMode = 'Clicked'; BubbleRingStyle = 'Theme'; DockButtonsPinned = $false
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
$script:DockClicks = @{}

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
    $script:Cfg.DockScale = [math]::Min(200, [math]::Max(50, [int]$script:Cfg.DockScale))
    $script:Cfg.DockWidth = [math]::Min(400, [math]::Max(0, [int]$script:Cfg.DockWidth))
    $script:Cfg.CascadeMarginLeft = [math]::Min(300, [math]::Max(0, [int]$script:Cfg.CascadeMarginLeft))
    $script:Cfg.CascadeMarginBottom = [math]::Min(300, [math]::Max(0, [int]$script:Cfg.CascadeMarginBottom))
    $script:Cfg.BubbleSize = [math]::Min(160, [math]::Max(40, [int]$script:Cfg.BubbleSize))
    $script:Cfg.DockCollapsed = @(@($script:Cfg.DockCollapsed) | Where-Object { $null -ne $_ } | ForEach-Object { [int]$_ })
    $script:Cfg.BubbleFollow = [bool]$script:Cfg.BubbleFollow
    $script:Cfg.BubbleAnimate = [bool]$script:Cfg.BubbleAnimate
    if (@('Screen', 'Gather') -notcontains $script:Cfg.DockSelectedMode) { $script:Cfg.DockSelectedMode = 'Screen' }
    $script:Cfg.ShowCloseItem = [bool]$script:Cfg.ShowCloseItem
    $script:Cfg.DockAccordion = [bool]$script:Cfg.DockAccordion
    $script:Cfg.HideOutlookItems = [bool]$script:Cfg.HideOutlookItems
    $script:Cfg.BubbleHoverIdentify = [bool]$script:Cfg.BubbleHoverIdentify
    $script:Cfg.DockButtonsPinned = [bool]$script:Cfg.DockButtonsPinned
    if (@('Clicked', 'Mouse') -notcontains $script:Cfg.BubbleClickMode) { $script:Cfg.BubbleClickMode = 'Clicked' }
    if (@('Theme', 'Contrast', 'Screens', 'White') -notcontains $script:Cfg.BubbleRingStyle) { $script:Cfg.BubbleRingStyle = 'Theme' }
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
    $Native::HideOutlookItems = [bool]$script:Cfg.HideOutlookItems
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

# Windows of the same program share a process name (or, when it is unreadable, a process id).
function Get-AppKey($Window) { if ($Window.ProcessName) { ([string]$Window.ProcessName).ToLowerInvariant() } else { "pid$($Window.ProcessId)" } }

function Get-AppWindows($Window) {
    $key = Get-AppKey $Window
    @($script:Windows | Where-Object { (Get-AppKey $_) -eq $key })
}

function Set-AppSelection($Window, [bool]$On) {
    $all = @(Get-AppWindows $Window)
    foreach ($w in $all) { if ($On) { $script:Selected[[long]$w.Handle] = $true } else { $script:Selected.Remove([long]$w.Handle) } }
    $verb = if ($On) { 'selected' } else { 'deselected' }
    Set-Status "$($all.Count) $($Window.ProcessName) window(s) $verb."
}

function Set-ScreenSelection($Screen, [bool]$On) {
    foreach ($w in @(Get-ScreenWindows $Screen)) { if ($On) { $script:Selected[[long]$w.Handle] = $true } else { $script:Selected.Remove([long]$w.Handle) } }
}

#endregion

#region Layout math (pure)

# Sizes: one @(width, height) per window, listed front to back. The first window sits in the lower-left corner
# (inside the margins) and every next one steps up and to the right, behind the previous one, like Windows XP did.
# When the stack would run off the top, the whole column moves down so every caption stays readable;
# only the bottom of the front windows may then be clipped.
function Get-CascadeLayout {
    param($Area, [object[]]$Sizes, [int]$Step, [int]$MarginLeft = 0, [int]$MarginBottom = 0)
    $count = @($Sizes).Count
    if (-not $count) { return }
    $areaW = [int]$Area.Width
    $areaH = [int]$Area.Height
    $w = New-Object 'int[]' $count
    $h = New-Object 'int[]' $count
    for ($i = 0; $i -lt $count; $i++) {
        $w[$i] = [math]::Min([int]$Sizes[$i][0], $areaW)
        $h[$i] = [math]::Min([int]$Sizes[$i][1], $areaH)
    }
    $baseline = $areaH - $MarginBottom
    # Largest downward shift: the front window keeps at least its caption on screen.
    $slack = [math]::Max(0, $areaH - $Step)

    # Split into columns: add windows while the shift needed to show every caption stays allowed.
    $columns = New-Object System.Collections.ArrayList
    $current = New-Object System.Collections.ArrayList
    $shifts = New-Object System.Collections.ArrayList
    $minTop = [int]::MaxValue
    $first = 0
    for ($i = 0; $i -lt $count; $i++) {
        $row = $current.Count
        $top = $baseline - $row * $Step - $h[$i]
        $newMin = [math]::Min($minTop, $top)
        $frontTop = $baseline - $h[$first]
        $shift = [math]::Max(0, -$newMin)
        if ($current.Count -gt 0 -and $frontTop + $shift -gt $slack) {
            $columns.Add($current.ToArray()) | Out-Null
            $shifts.Add([math]::Max(0, -$minTop)) | Out-Null
            $current = New-Object System.Collections.ArrayList
            $minTop = [int]::MaxValue
            $first = $i
            $row = 0
            $top = $baseline - $h[$i]
            $newMin = $top
        }
        $current.Add($i) | Out-Null
        $minTop = $newMin
    }
    $columns.Add($current.ToArray()) | Out-Null
    $shifts.Add([math]::Max(0, -$minTop)) | Out-Null

    $result = New-Object 'object[]' $count
    for ($c = 0; $c -lt $columns.Count; $c++) {
        $members = $columns[$c]
        for ($row = 0; $row -lt $members.Count; $row++) {
            $i = $members[$row]
            $dx = $MarginLeft + $row * $Step + $c * $Step * 4
            $maxX = $areaW - $w[$i]
            if ($dx -gt $maxX) { $dx = if ($maxX -gt 0) { $dx % ($maxX + 1) } else { 0 } }
            $dy = $baseline - $row * $Step - $h[$i] + $shifts[$c]
            $result[$i] = [pscustomobject]@{ X = [int]$Area.X + $dx; Y = [int]$Area.Y + $dy; Width = $w[$i]; Height = $h[$i] }
        }
    }
    $result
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
    # GetWindows lists topmost first; the topmost window becomes the front one in the lower-left corner.
    $order = @{}
    for ($i = 0; $i -lt $script:Windows.Count; $i++) { $order[[long]$script:Windows[$i].Handle] = $i }
    $sorted = @($Windows | Sort-Object { $order[[long]$_.Handle] })
    $area = @{ X = $Screen.WorkX; Y = $Screen.WorkY; Width = $Screen.WorkWidth; Height = $Screen.WorkHeight }
    $uniform = @([int]($Screen.WorkWidth * $script:Cfg.SizePercent / 100), [int]($Screen.WorkHeight * $script:Cfg.SizePercent / 100))
    $sizes = @(foreach ($w in $sorted) {
            if ($script:Cfg.Uniform -or $w.Maximized) { , $uniform }
            else {
                $from = Get-ScreenOf $w
                , @([int]($w.Width * $Screen.Dpi / $from.Dpi), [int]($w.Height * $Screen.Dpi / $from.Dpi))
            }
        })
    $scale = $Screen.Dpi / 96.0
    $rects = @(Get-CascadeLayout -Area $area -Sizes $sizes -Step ([int](34 * $scale)) `
            -MarginLeft ([int]($script:Cfg.CascadeMarginLeft * $scale)) -MarginBottom ([int]($script:Cfg.CascadeMarginBottom * $scale)))
    $moved = 0
    # Raise from the back to the front so the first window ends on top and the rest sit behind it.
    for ($i = $sorted.Count - 1; $i -ge 0; $i--) {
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

# Cascade every window of one program on the screen of the clicked window.
function Invoke-CascadeApp($Window) {
    Update-State
    $win = $script:Windows | Where-Object { $_.Handle -eq $Window.Handle } | Select-Object -First 1
    if (-not $win) { return }
    $screen = Get-ScreenOf $win
    $name = if ($win.ProcessName) { $win.ProcessName } else { 'app' }
    Invoke-CascadeTo @(Get-AppWindows $win) $screen "Cascade $name"
}

# Dock "Cascade selected": 'Screen' cascades each screen's selected windows in place, 'Gather' pulls them to one screen first.
function Invoke-CascadeSelectedMode($Window) {
    Update-State
    $chosen = @(Get-SelectedWindows)
    if (-not $chosen.Count) { Set-Status 'No windows selected. Tick them in the list, or Ctrl+click dock icons.'; return }
    if ($script:Cfg.DockSelectedMode -eq 'Gather') {
        $win = $script:Windows | Where-Object { $_.Handle -eq $Window.Handle } | Select-Object -First 1
        $target = if ($win) { Get-ScreenOf $win } else { Get-ScreenByNumber $script:Cfg.DockScreen }
        Invoke-CascadeTo $chosen $target 'Cascade selected'
        return
    }
    $movable = @(Select-Movable $chosen)
    Save-UndoPoint $movable
    $moved = 0
    foreach ($s in $script:Screens) {
        $moved += Set-CascadeOnScreen @($movable | Where-Object { (Get-ScreenOf $_).Device -eq $s.Device }) $s
    }
    Write-Result $moved $chosen 'Cascade selected (each screen)'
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
    <ScrollViewer Grid.Row="2" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
      <StackPanel x:Name="Cards" Orientation="Horizontal"/>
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
      <Button x:Name="AdvancedButton" Content="Advanced..." Margin="8,0,0,6" Padding="9,3"/>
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

function New-Button($Content, $Tip, [scriptblock]$Click, $Tag) {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = $Content
    if ($Tip) { Set-Tip $b $Tip }
    $b.Tag = $Tag
    $b.Add_Click($Click)
    $b
}

#region Screen tips

# Every tip says what will happen and whether it can be undone. Undo: Yes, None (nothing moves), Setting, or free text.
$script:Tips = @{
    Radial          = @{ Title = 'Radial menu'; Body = 'Opens a ring with your screens on the screen the mouse is on. Pick a screen to see its windows, then click a window to bring it forward.'; Undo = 'None' }
    ShowAll         = @{ Title = 'Show all screens'; Body = 'Opens a radial menu on every screen at once, each listing that screen''s windows.'; Undo = 'None' }
    Identify        = @{ Title = 'Identify screens'; Body = 'Flashes a big number on each screen for a few seconds so you know which is which.'; Undo = 'None' }
    CascadeCurrent  = @{ Title = 'Cascade current screen'; Body = 'Stacks the windows of the screen under the mouse like Windows XP: the top window goes to the lower-left corner and every other window steps up and right, behind it. Minimized and administrator windows are skipped.'; Undo = 'Yes'; Preview = 'Cascade' }
    CascadeEach     = @{ Title = 'Cascade each screen'; Body = 'Does the same cascade on every screen. Each window stays on its own screen.'; Undo = 'Yes'; Preview = 'Cascade' }
    Gather          = @{ Title = 'Move all to current screen'; Body = 'Brings every window to the screen under the mouse and cascades them there.'; Undo = 'Yes'; Preview = 'Gather' }
    Selected        = @{ Title = 'Cascade selected'; Body = 'Cascades only the ticked windows (or Ctrl+clicked dock icons) on the screen under the mouse. Selected windows from other screens are moved here.'; Undo = 'Yes'; Preview = 'Cascade' }
    Undo            = @{ Title = 'Undo'; Body = 'Puts the windows moved by the last cascade, gather or screen jump back to their old position and size. Stacking order is not restored.'; Undo = 'Undo itself cannot be undone; press it again to step back further.' }
    Advanced        = @{ Title = 'Advanced settings'; Body = 'Bubble size, follow-the-mouse and animation, dock scale and width, cascade margins and hover time.'; Undo = 'Setting' }
    Uniform         = @{ Title = 'Uniform size'; Body = 'When ticked, a cascade resizes every window to the size set by the slider. When cleared, windows keep their own size.'; Undo = 'Setting' }
    Size            = @{ Title = 'Cascade size'; Body = 'Window size used by a cascade, as a percentage of the screen work area (only with Uniform size).'; Undo = 'Setting' }
    DockToggle      = @{ Title = 'Dock'; Body = 'Shows or hides the dock: numbered window icons grouped by screen, plus quick buttons.'; Undo = 'Setting' }
    DockMode        = @{ Title = 'Dock mode'; Body = 'Overlay floats above windows. AutoHide shrinks to a thin strip until you point at it. Reserve takes space from the desktop so maximized windows do not cover it.'; Undo = 'Setting' }
    DockEdge        = @{ Title = 'Dock edge'; Body = 'Screen edge the dock sits on. You can also drag the dock''s grip to any edge of any screen.'; Undo = 'Setting' }
    DockScreen      = @{ Title = 'Dock screen'; Body = 'The screen that shows the dock.'; Undo = 'Setting' }
    Bubble          = @{ Title = 'Floating bubble'; Body = 'A small draggable button, one colored section per screen with its window count. Click it for the radial menu.'; Undo = 'Setting' }
    Map             = @{ Title = 'Screen map'; Body = 'Your screens as arranged in Windows, with their window counts. Click a screen for its radial menu.'; Undo = 'None' }
    Status          = @{ Title = 'Status'; Body = 'Result of the last action, including windows that were skipped.' }
    CardCascade     = @{ Title = 'Cascade this screen'; Body = 'Stacks the windows already on this screen like Windows XP, front window in the lower-left corner.'; Undo = 'Yes'; Preview = 'Cascade' }
    CardGather      = @{ Title = 'Gather here'; Body = 'Moves every window from all screens to this screen and cascades them.'; Undo = 'Yes'; Preview = 'Gather' }
    CardSelected    = @{ Title = 'Selected here'; Body = 'Cascades the ticked windows on this screen. Ticked windows from other screens are moved here.'; Undo = 'Yes'; Preview = 'Cascade' }
    RadialCascade   = @{ Title = 'Cascade'; Body = 'Cascades the windows on this screen, front window in the lower-left corner.'; Undo = 'Yes'; Preview = 'Cascade' }
    RadialGather    = @{ Title = 'Gather here'; Body = 'Moves all windows to this screen and cascades them.'; Undo = 'Yes'; Preview = 'Gather' }
    RadialScreens   = @{ Title = 'Screens'; Body = 'Back to the ring of screens.'; Undo = 'None' }
    RadialEach      = @{ Title = 'Cascade each'; Body = 'Cascades the windows on every screen, each on its own screen.'; Undo = 'Yes'; Preview = 'Cascade' }
    RadialShowAll   = @{ Title = 'Show all'; Body = 'Opens a radial menu on every screen.'; Undo = 'None' }
    RadialPage      = @{ Title = 'Page'; Body = 'Shows the next or previous page of windows.'; Undo = 'None' }
    RadialClose     = @{ Title = 'Close Menu'; Body = 'Closes the radial menu (Esc). Windows are not touched.'; Undo = 'None' }
    RadialMinimizeAll = @{ Title = 'Minimize all'; Body = 'Minimizes every window listed here (this screen, or all screens at the Screens level). Restore them from the taskbar or a window right-click menu.'; Undo = 'None' }
    DockGrip        = @{ Title = 'Move the dock'; Body = 'Drag to any edge of any screen and release; the dock snaps to the nearest edge. Ctrl+wheel over the dock scales it.'; Undo = 'Setting' }
    DockIcon        = @{ Title = 'Windows Cascade buttons'; Body = 'Side docks: click to show the buttons (cascade, gather, radial, identify, undo, main window, close dock) as a row over the dock; they close when the mouse leaves or after a click. Top/bottom docks: hover to show them, click to keep them open.'; Undo = 'None' }
    DockCascade     = @{ Title = 'Cascade'; Body = 'Cascades the selected windows on the current screen; with no selection, cascades each screen.'; Undo = 'Yes'; Preview = 'Cascade' }
    DockGather      = @{ Title = 'Move all here'; Body = 'Moves all windows to the screen under the mouse and cascades them.'; Undo = 'Yes'; Preview = 'Gather' }
    DockRadial      = @{ Title = 'Radial menu'; Body = 'Opens the radial menu on the screen under the mouse.'; Undo = 'None' }
    DockMain        = @{ Title = 'Main window'; Body = 'Brings the main window forward.'; Undo = 'None' }
    DockClose       = @{ Title = 'Close the dock'; Body = 'Hides the dock. Tick Dock in the main window to show it again.'; Undo = 'Setting' }
}

function Get-Tip([string]$Name) { $script:Tips[$Name] }

# A tiny drawing of the result: three windows stepping up and right, front one lower-left.
function New-TipPreview([string]$Kind) {
    $canvas = New-Object System.Windows.Controls.Canvas
    $canvas.Width = 96
    $canvas.Height = 52
    $canvas.Margin = '0,6,0,2'
    $canvas.HorizontalAlignment = 'Left'
    $frame = New-Object System.Windows.Shapes.Rectangle
    $frame.Width = 96
    $frame.Height = 52
    $frame.Stroke = New-Brush '#64748B'
    $frame.StrokeThickness = 1.5
    $frame.RadiusX = 3
    $frame.RadiusY = 3
    $canvas.Children.Add($frame) | Out-Null
    $fills = '#1D4ED8', '#2563EB', '#60A5FA'
    foreach ($i in 2, 1, 0) {
        $win = New-Object System.Windows.Shapes.Rectangle
        $win.Width = 44
        $win.Height = 26
        $win.Fill = New-Brush $fills[$i]
        $win.Stroke = New-Brush '#F8FAFC'
        $win.StrokeThickness = 1
        [System.Windows.Controls.Canvas]::SetLeft($win, 6 + $i * 10)
        [System.Windows.Controls.Canvas]::SetTop($win, 20 - $i * 8)
        $canvas.Children.Add($win) | Out-Null
        $bar = New-Object System.Windows.Shapes.Rectangle
        $bar.Width = 44
        $bar.Height = 5
        $bar.Fill = New-Brush '#F59E0B'
        [System.Windows.Controls.Canvas]::SetLeft($bar, 6 + $i * 10)
        [System.Windows.Controls.Canvas]::SetTop($bar, 20 - $i * 8)
        $canvas.Children.Add($bar) | Out-Null
    }
    if ($Kind -eq 'Gather') {
        $arrow = New-Glyph 0xE72A 14
        [System.Windows.Controls.Canvas]::SetLeft($arrow, 72)
        [System.Windows.Controls.Canvas]::SetTop($arrow, 4)
        $canvas.Children.Add($arrow) | Out-Null
    }
    $canvas
}

function New-ScreenTip($Spec) {
    if ($Spec -is [string]) { $Spec = @{ Title = $Spec } }
    $tip = New-Object System.Windows.Controls.ToolTip
    $tip.Background = New-Brush '#FF1E293B'
    $tip.BorderBrush = New-Brush '#FF64748B'
    $tip.BorderThickness = 1
    $tip.Padding = 10
    $stack = New-Object System.Windows.Controls.StackPanel
    $stack.MaxWidth = 300
    $add = {
        param([string]$Text, [double]$Size, [string]$Color, [bool]$Bold, [double]$Top)
        $t = New-Text $Text $Size $Color
        $t.TextWrapping = 'Wrap'
        $t.TextTrimming = 'None'
        $t.HorizontalAlignment = 'Left'
        $t.Margin = New-Object System.Windows.Thickness 0, $Top, 0, 0
        if ($Bold) { $t.FontWeight = 'SemiBold' }
        $stack.Children.Add($t) | Out-Null
    }
    & $add $Spec.Title 13 '#F8FAFC' $true 0
    if ($Spec.ContainsKey('Body') -and $Spec.Body) { & $add $Spec.Body 12 '#CBD5E1' $false 4 }
    if ($Spec.ContainsKey('Preview') -and $Spec.Preview) { $stack.Children.Add((New-TipPreview $Spec.Preview)) | Out-Null }
    if ($Spec.ContainsKey('Undo') -and $Spec.Undo) {
        switch ($Spec.Undo) {
            'Yes' { & $add 'Undoable: yes. Press Undo to put the windows back.' 12 '#86EFAC' $true 6 }
            'None' { & $add 'Nothing to undo: no window is moved.' 12 '#94A3B8' $false 6 }
            'Setting' { & $add 'A setting, not a window move: change it back by hand.' 12 '#94A3B8' $false 6 }
            default { & $add ([string]$Spec.Undo) 12 '#FCD34D' $true 6 }
        }
    }
    & $add 'F1: help' 10 '#64748B' $false 6
    $tip.Content = $stack
    $tip
}

# Spec is a catalog name, a hashtable (Title, Body, Undo, Preview) or plain text.
function Set-Tip($Element, $Spec) {
    if ($Spec -is [string] -and $script:Tips.ContainsKey($Spec)) { $Spec = $script:Tips[$Spec] }
    $Element.ToolTip = New-ScreenTip $Spec
    [System.Windows.Controls.ToolTipService]::SetInitialShowDelay($Element, 350)
    [System.Windows.Controls.ToolTipService]::SetShowDuration($Element, 30000)
}

function Show-Help {
    $file = Join-Path $PSScriptRoot 'WpfWindowsCascade.md'
    if (Test-Path -LiteralPath $file) { Start-Process -FilePath $file }
    else { Set-Status 'WpfWindowsCascade.md was not found next to the script.' }
}

# Which of Minimize / Restore / Maximize apply to a window in its current state.
function Get-WindowStateItems($Window) {
    $items = @()
    if (-not $Window.Minimized) { $items += 'Minimize' }
    if ($Window.Minimized -or $Window.Maximized) { $items += 'Restore' }
    if (-not $Window.Maximized) { $items += 'Maximize' }
    $items
}

# Context menu for one window: select or cascade every window of the same program (total in parentheses), and window state commands.
function New-WindowMenu($Window, [switch]$WithRadial, [switch]$WithCascadeSelected) {
    $menu = New-Object System.Windows.Controls.ContextMenu
    $count = @(Get-AppWindows $Window).Count
    $name = if ($Window.ProcessName) { $Window.ProcessName } else { 'this app' }
    $items = @(
        @{ Text = "Select all windows of $name ($count)"; Action = 'Select' }
        @{ Text = "Deselect all windows of $name ($count)"; Action = 'Deselect' }
        @{ Text = "Cascade all windows of $name ($count)"; Action = 'CascadeApp' }
    )
    if ($WithCascadeSelected) { $items += @{ Text = 'Cascade selected'; Action = 'CascadeSelected' } }
    $items += @{ Text = 'Activate'; Action = 'Activate' }
    if ($WithRadial) { $items += @{ Text = 'Open radial menu for this screen'; Action = 'Radial' } }
    $items += @{ Separator = $true }
    foreach ($state in 'Minimize', 'Restore', 'Maximize') { $items += @{ Text = $state; Action = $state; State = $true } }
    if ($script:Cfg.ShowCloseItem) {
        $items += @{ Separator = $true }
        $items += @{ Text = 'Close window'; Action = 'Close'; State = $true }
    }
    $stateItems = New-Object System.Collections.ArrayList
    foreach ($spec in $items) {
        if ($spec.ContainsKey('Separator')) { $menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null; continue }
        $mi = New-Object System.Windows.Controls.MenuItem
        $mi.Header = $spec.Text
        $mi.Tag = @{ Handle = $Window.Handle; Action = $spec.Action }
        if ($spec.ContainsKey('State')) { $stateItems.Add($mi) | Out-Null }
        $mi.Add_Click({
                param($sender, $e)
                $t = $sender.Tag
                Invoke-Safely {
                    $win = $script:Windows | Where-Object { $_.Handle -eq $t.Handle } | Select-Object -First 1
                    if (-not $win) { return }
                    switch ($t.Action) {
                        'Select' { Set-AppSelection $win $true }
                        'Deselect' { Set-AppSelection $win $false }
                        'CascadeApp' { Invoke-CascadeApp $win }
                        'CascadeSelected' { Invoke-CascadeSelectedMode $win }
                        'Activate' { $Native::Activate($t.Handle) }
                        'Minimize' { $Native::Minimize($t.Handle) }
                        'Restore' { $Native::RestoreWindow($t.Handle) }
                        'Maximize' { $Native::Maximize($t.Handle) }
                        'Close' { $Native::CloseWindow($t.Handle) }
                        'Radial' {
                            Close-Radials
                            Open-Radial -HostScreen (Get-ScreenByNumber $script:Cfg.DockScreen) -Screen (Get-ScreenOf $win) -Level 'Windows' -Highlight $t.Handle
                        }
                    }
                    Update-Views -Force
                    Update-Radials
                }
            })
        $menu.Items.Add($mi) | Out-Null
    }
    # Window state changes between clicks, so state items are decided when the menu opens.
    $menu.Tag = @{ Handle = $Window.Handle; Items = $stateItems }
    $menu.Add_Opened({
            param($sender, $e)
            $info = $sender.Tag
            Invoke-Safely {
                Update-State
                $win = $script:Windows | Where-Object { $_.Handle -eq $info.Handle } | Select-Object -First 1
                $applies = if ($win) { @(Get-WindowStateItems $win) } else { @() }
                foreach ($mi in $info.Items) {
                    $mi.IsEnabled = [bool]($win -and -not $win.Elevated)
                    $mi.Visibility = if ($mi.Tag.Action -eq 'Close' -or $applies -contains $mi.Tag.Action) { 'Visible' } else { 'Collapsed' }
                }
            }
        })
    $menu
}

#endregion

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
        $w.Tag = [int]$s.Number
        $w.Cursor = [System.Windows.Input.Cursors]::Hand
        $w.Add_MouseDown({
                param($sender, $e)
                $n = $sender.Tag
                Close-Identifiers
                Invoke-Safely { Show-RadialMenu (Get-ScreenByNumber $n) -Windows }
            })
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
    $root.Add_MouseRightButtonUp({ param($sender, $e) if ($e.OriginalSource -eq $sender) { Close-Radials } })
    $w.Add_KeyDown({ param($sender, $e) if ($e.Key -eq 'Escape') { Close-Radials } })
    $w.Add_Closed({ param($sender, $e) $script:Radials.Remove($sender.Tag) })
    $script:Radials.Add($radial) | Out-Null
    Show-Overlay $w $HostScreen $HostScreen.X $HostScreen.Y $HostScreen.Width $HostScreen.Height
    Set-RadialContent $radial $true
    $w.Activate() | Out-Null
}

function Show-RadialMenu($HostScreen, [switch]$Windows) {
    Update-State
    Close-Radials
    if (-not $HostScreen) { $HostScreen = Get-CurrentScreen }
    if ($Windows) { Open-Radial -HostScreen $HostScreen -Screen $HostScreen -Level 'Windows' }
    else { Open-Radial -HostScreen $HostScreen -Level 'Screens' }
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
            $isSelected = $script:Selected.ContainsKey([long]$item.Handle)
            $color = if ($item.Handle -eq $Radial.Highlight -or $isSelected) { '#FFFFFF' } else { Get-ScreenColor $screen.Number }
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
            $selectedNote = if ($isSelected) { "`nSelected (ticked) for Cascade selected." } else { '' }
            Set-Tip $tile @{
                Title = $item.Title
                Body  = "$($item.ProcessName) on screen $($screen.Number).$selectedNote`nClick: activate.  Right-click: select all windows of this app ($(@(Get-AppWindows $item).Count)).`nHover the number, wheel or middle-click: move to another screen."
                Undo  = 'Moving a window to another screen is undoable with Undo.'
            }
            $tile.ContextMenu = New-WindowMenu $item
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
            $primaryNote = if ($item.Primary) { ' Primary screen.' } else { '' }
            Set-Tip $tile @{
                Title = "Screen $($item.Number)"
                Body  = "$($item.Width) x $($item.Height) at $([int]($item.Dpi / 0.96))%, $(@(Get-ScreenWindows $item).Count) window(s).$primaryNote`nClick to list its windows."
                Undo  = 'None'
            }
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
            $list += New-Button 'Previous' 'RadialPage' { param($s, $e) $s.Tag.Radial.Page--; Set-RadialContent $s.Tag.Radial $true } $tag
            $list += New-Button 'Next' 'RadialPage' { param($s, $e) $s.Tag.Radial.Page++; Set-RadialContent $s.Tag.Radial $true } $tag
        }
        $list += New-Button 'Cascade' 'RadialCascade' {
            param($s, $e)
            $device = $s.Tag.Device
            Close-Radials
            Invoke-Safely { Invoke-CascadeScreen ($script:Screens | Where-Object { $_.Device -eq $device }) }
        } $tag
        $list += New-Button 'Gather here' 'RadialGather' {
            param($s, $e)
            $device = $s.Tag.Device
            Close-Radials
            Invoke-Safely { Invoke-Gather ($script:Screens | Where-Object { $_.Device -eq $device }) }
        } $tag
        $list += New-Button 'Show all' 'RadialShowAll' { Invoke-Safely { Show-AllRadials } } $tag
        $list += New-Button 'Screens' 'RadialScreens' {
            param($s, $e) $s.Tag.Radial.Level = 'Screens'; $s.Tag.Radial.Page = 0; Set-RadialContent $s.Tag.Radial $true
        } $tag
        $list += New-Button 'Minimize all' 'RadialMinimizeAll' {
            param($s, $e)
            $device = $s.Tag.Device
            Close-Radials
            Invoke-Safely { foreach ($win in @(Get-ScreenWindows ($script:Screens | Where-Object { $_.Device -eq $device }))) { $Native::Minimize($win.Handle) }; Update-Views -Force }
        } $tag
    }
    else {
        $list += New-Button 'Cascade each' 'RadialEach' { Close-Radials; Invoke-Safely { Invoke-CascadeEach } } $tag
        $list += New-Button 'Show all' 'RadialShowAll' { Invoke-Safely { Show-AllRadials } } $tag
        $list += New-Button 'Minimize all' 'RadialMinimizeAll' {
            Close-Radials
            Invoke-Safely { foreach ($win in @($script:Windows)) { if (-not $win.Minimized) { $Native::Minimize($win.Handle) } }; Update-Views -Force }
        } $tag
    }
    $list += New-Button 'Close Menu' 'RadialClose' { Close-Radials } $tag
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
        if ($d.Popup) { $d.Popup.IsOpen = $false }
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
    $selectedNote = if ($selected) { ' (selected)' } else { '' }
    Set-Tip $item @{
        Title = "$(Get-WindowNumber $Window). $($Window.Title)"
        Body  = "$($Window.ProcessName) on screen $($screen.Number)$selectedNote.`nClick: activate.  Ctrl+click: select.`nRight-click: select all windows of this app ($(@(Get-AppWindows $Window).Count)) or open the radial menu.`nHover the number, wheel or middle-click: move to another screen."
        Undo  = 'Moving a window to another screen is undoable with Undo.'
    }
    $item.ContextMenu = New-WindowMenu $Window -WithRadial -WithCascadeSelected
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
    Add-JumpGestures $item
    $item
}

$script:SlimScrollXaml = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style x:Key="SlimThumbV" TargetType="Thumb">
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Thumb">
          <Border x:Name="Bar" Background="#B0CBD5E1" CornerRadius="4" HorizontalAlignment="Right" Width="3" Margin="0,0,2,0"/>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bar" Property="Width" Value="8"/><Setter TargetName="Bar" Property="Background" Value="#FFE2E8F0"/></Trigger>
            <Trigger Property="IsDragging" Value="True"><Setter TargetName="Bar" Property="Width" Value="8"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style x:Key="SlimThumbH" TargetType="Thumb">
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Thumb">
          <Border x:Name="Bar" Background="#B0CBD5E1" CornerRadius="4" VerticalAlignment="Bottom" Height="3" Margin="0,0,0,2"/>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bar" Property="Height" Value="8"/><Setter TargetName="Bar" Property="Background" Value="#FFE2E8F0"/></Trigger>
            <Trigger Property="IsDragging" Value="True"><Setter TargetName="Bar" Property="Height" Value="8"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="ScrollBar">
    <Setter Property="Background" Value="Transparent"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="ScrollBar">
          <Grid Background="Transparent">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
              <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
              <Track.Thumb><Thumb x:Name="TheThumb" Style="{StaticResource SlimThumbV}"/></Track.Thumb>
            </Track>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="Orientation" Value="Horizontal">
              <Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="False"/>
              <Setter TargetName="TheThumb" Property="Style" Value="{StaticResource SlimThumbH}"/>
              <Setter Property="Height" Value="10"/>
            </Trigger>
            <Trigger Property="Orientation" Value="Vertical">
              <Setter Property="Width" Value="10"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="ScrollViewer">
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="ScrollViewer">
          <Grid>
            <ScrollContentPresenter/>
            <ScrollBar x:Name="PART_VerticalScrollBar" HorizontalAlignment="Right" Orientation="Vertical" Maximum="{TemplateBinding ScrollableHeight}" ViewportSize="{TemplateBinding ViewportHeight}" Value="{TemplateBinding VerticalOffset}" Visibility="{TemplateBinding ComputedVerticalScrollBarVisibility}"/>
            <ScrollBar x:Name="PART_HorizontalScrollBar" VerticalAlignment="Bottom" Orientation="Horizontal" Maximum="{TemplateBinding ScrollableWidth}" ViewportSize="{TemplateBinding ViewportWidth}" Value="{TemplateBinding HorizontalOffset}" Visibility="{TemplateBinding ComputedHorizontalScrollBarVisibility}"/>
          </Grid>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
</ResourceDictionary>
'@

function New-DockButton([int]$Glyph, $Tip, [scriptblock]$Click) {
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
    $panel = New-Object System.Windows.Controls.Grid
    $border.Child = $panel
    $w.Content = $border
    $hide = New-Object System.Windows.Threading.DispatcherTimer
    $hide.Interval = [TimeSpan]::FromMilliseconds(900)
    $script:Dock = @{ Window = $w; Panel = $panel; Border = $border; HideTimer = $hide; Out = $false; DrawerOpen = $false; Tail = $null; Popup = $null; Reserved = $null; Retries = 0 }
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
    $w.Add_MouseLeave({
            if ($script:Dock -and $script:Cfg.DockMode -eq 'AutoHide') { $script:Dock.HideTimer.Start() }
            Set-DockDrawer $false
            $p = $script:Dock.Popup
            if ($p -and $p.IsOpen -and -not $p.Child.IsMouseOver) { $p.IsOpen = $false }
        })
    $w.Add_PreviewMouseWheel({
            param($sender, $e)
            if (-not $Native::ControlDown()) {
                # A top or bottom dock scrolls sideways with the wheel.
                $d = $script:Dock
                if ($d -and $d.Scroll -and $script:Cfg.DockEdge -in 'Top', 'Bottom') {
                    $d.Scroll.ScrollToHorizontalOffset($d.Scroll.HorizontalOffset - $e.Delta / 2.0)
                    $e.Handled = $true
                }
                return
            }
            $e.Handled = $true
            $step = if ($e.Delta -gt 0) { 10 } else { -10 }
            if ([int]$script:Cfg.DockWidth -gt 0) {
                $script:Cfg.DockWidth = [math]::Min(400, [math]::Max(33, [int]$script:Cfg.DockWidth + 2 * $step))
                Set-Status "Dock width $($script:Cfg.DockWidth) px."
            }
            else {
                $script:Cfg.DockScale = [math]::Min(200, [math]::Max(50, [int]$script:Cfg.DockScale + $step))
                Set-Status "Dock scale $($script:Cfg.DockScale)%."
            }
            Export-Settings
            Invoke-Safely { Set-DockContent }
        })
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
    $panel.RowDefinitions.Clear()
    $panel.ColumnDefinitions.Clear()
    # Grip and buttons are pinned; only the screen groups between them scroll.
    foreach ($size in 'Auto', '*', 'Auto') {
        $def = if ($vertical) { New-Object System.Windows.Controls.RowDefinition } else { New-Object System.Windows.Controls.ColumnDefinition }
        $len = if ($size -eq '*') { New-Object System.Windows.GridLength 1, 'Star' } else { [System.Windows.GridLength]::Auto }
        if ($vertical) { $def.Height = $len; $panel.RowDefinitions.Add($def) } else { $def.Width = $len; $panel.ColumnDefinitions.Add($def) }
    }
    $place = {
        param($element, [int]$index)
        if ($vertical) { [System.Windows.Controls.Grid]::SetRow($element, $index) } else { [System.Windows.Controls.Grid]::SetColumn($element, $index) }
        $panel.Children.Add($element) | Out-Null
    }

    $grip = New-Object System.Windows.Controls.Border
    $grip.Width = if ($vertical) { 40 } else { 18 }
    $grip.Height = if ($vertical) { 18 } else { 40 }
    $grip.Background = New-Brush '#01000000'
    $grip.Cursor = [System.Windows.Input.Cursors]::SizeAll
    Set-Tip $grip 'DockGrip'
    $grip.Child = New-Glyph 0xE700 12
    $grip.Add_MouseLeftButtonDown({ param($sender, $e) $sender.CaptureMouse() | Out-Null; $e.Handled = $true })
    $grip.Add_MouseLeftButtonUp({
            param($sender, $e)
            if (-not $sender.IsMouseCaptured) { return }
            $sender.ReleaseMouseCapture()
            Invoke-Safely { Move-DockToCursor }
        })
    $icon = New-Object System.Windows.Controls.Image
    $icon.Source = Get-AppIcon
    $icon.Width = 28
    $icon.Height = 28
    $icon.Margin = 4
    $icon.Cursor = [System.Windows.Input.Cursors]::Hand
    Set-Tip $icon 'DockIcon'
    $icon.Add_MouseEnter({ if ($script:Dock -and -not $script:Dock.Popup) { Set-DockDrawer $true } })
    $icon.Add_MouseLeftButtonUp({
            param($sender, $e)
            if ($script:Dock -and $script:Dock.Popup) {
                $script:Dock.Popup.IsOpen = -not $script:Dock.Popup.IsOpen
                $e.Handled = $true
                return
            }
            $script:Cfg.DockButtonsPinned = -not $script:Cfg.DockButtonsPinned
            Export-Settings
            Set-DockDrawer $true
            $e.Handled = $true
        })
    $head = New-Object System.Windows.Controls.StackPanel
    $head.Orientation = if ($vertical) { 'Vertical' } else { 'Horizontal' }
    $head.Children.Add($grip) | Out-Null
    $head.Children.Add($icon) | Out-Null
    & $place $head 0

    Sync-DockAccordion
    $groups = New-Object System.Windows.Controls.StackPanel
    $groups.Orientation = if ($vertical) { 'Vertical' } else { 'Horizontal' }
    $groups.HorizontalAlignment = if ($vertical) { 'Center' } else { 'Left' }
    $groups.VerticalAlignment = 'Top'
    $scroll = New-Object System.Windows.Controls.ScrollViewer
    $scroll.Resources = [System.Windows.Markup.XamlReader]::Parse($script:SlimScrollXaml)
    $scroll.Style = $scroll.Resources[[System.Windows.Controls.ScrollViewer]]
    $scroll.VerticalScrollBarVisibility = if ($vertical) { 'Auto' } else { 'Disabled' }
    $scroll.HorizontalScrollBarVisibility = if ($vertical) { 'Disabled' } else { 'Auto' }
    $scroll.Content = $groups
    $script:Dock.Scroll = $scroll
    $lanes = 1
    $needed = 30 + 12 + 7 * 40 + 16
    foreach ($s in @($script:Screens | Sort-Object Number)) {
        $windows = @(Get-ScreenWindows $s)
        if (-not $windows.Count) { continue }
        $group = New-DockGroup $s $windows $vertical $lanes
        $needed += $group.Length
        $groups.Children.Add($group.Element) | Out-Null
    }
    $script:Dock.Needed = $needed
    & $place $scroll 1

    $tail = New-Object System.Windows.Controls.StackPanel
    $tail.Orientation = if ($vertical) { 'Vertical' } else { 'Horizontal' }
    $tail.HorizontalAlignment = 'Center'
    $tail.VerticalAlignment = 'Center'
    $separator = New-Object System.Windows.Controls.Border
    $separator.Width = if ($vertical) { 36 } else { 1 }
    $separator.Height = if ($vertical) { 1 } else { 36 }
    $separator.Margin = 5
    $separator.Background = New-Brush '#475569'
    $tail.Children.Add($separator) | Out-Null

    $buttons = @(
        New-DockButton 0xE737 'DockCascade' {
            Invoke-Safely {
                if ($script:Selected.Count) { Invoke-CascadeSelected (Get-CurrentScreen) } else { Invoke-CascadeEach }
                Update-Views -Force
            }
        }
        New-DockButton 0xE8A0 'DockGather' { Invoke-Safely { Invoke-Gather (Get-CurrentScreen); Update-Views -Force } }
        New-DockButton 0xEA3A 'DockRadial' { Invoke-Safely { Show-RadialMenu (Get-CurrentScreen) } }
        New-DockButton 0xE7F4 'Identify' { Invoke-Safely { Show-ScreenNumbers } }
        New-DockButton 0xE7A7 'Undo' { Invoke-Safely { Invoke-UndoLast; Update-Views -Force } }
        New-DockButton 0xE80F 'DockMain' { Show-MainWindow }
        New-DockButton 0xE711 'DockClose' { $script:Ui.DockCheck.IsChecked = $false }
    )
    if ($vertical) {
        # Vertical docks: the buttons live in a horizontal popup over the dock, opened by clicking the icon.
        $strip = New-Object System.Windows.Controls.StackPanel
        $strip.Orientation = 'Horizontal'
        foreach ($b in $buttons) {
            $b.Add_Click({ if ($script:Dock -and $script:Dock.Popup) { $script:Dock.Popup.IsOpen = $false } })
            $strip.Children.Add($b) | Out-Null
        }
        $frame = New-Object System.Windows.Controls.Border
        $frame.Background = New-Brush '#F20F172A'
        $frame.BorderBrush = New-Brush '#475569'
        $frame.BorderThickness = 1
        $frame.Padding = 2
        $frame.Child = $strip
        $popup = New-Object System.Windows.Controls.Primitives.Popup
        $popup.AllowsTransparency = $true
        $popup.StaysOpen = $true
        $popup.PlacementTarget = $icon
        $popup.Placement = if ($script:Cfg.DockEdge -eq 'Right') { 'Left' } else { 'Right' }
        $popup.Child = $frame
        $frame.Add_MouseLeave({ if ($script:Dock -and $script:Dock.Popup) { $script:Dock.Popup.IsOpen = $false } })
        if ($script:Dock.Popup) { $script:Dock.Popup.IsOpen = $false }
        $script:Dock.Popup = $popup
        $script:Dock.Tail = $null
    }
    else {
        foreach ($b in $buttons) { $tail.Children.Add($b) | Out-Null }
        & $place $tail 2
        $script:Dock.Tail = $tail
        $script:Dock.Popup = $null
        $tail.Visibility = if ($script:Cfg.DockButtonsPinned -or $script:Dock.DrawerOpen) { 'Visible' } else { 'Collapsed' }
    }
    Set-DockPosition
}

# The button strip hides under the app icon: hover opens it, a click pins it open.
function Set-DockDrawer([bool]$Open) {
    $d = $script:Dock
    if (-not $d -or -not $d.Tail) { return }
    $d.DrawerOpen = $Open
    $d.Tail.Visibility = if ($Open -or $script:Cfg.DockButtonsPinned) { 'Visible' } else { 'Collapsed' }
}

# With the accordion on, at most one screen with windows is expanded; the rest show only their header tile.
function Sync-DockAccordion {
    if (-not $script:Cfg.DockAccordion) { return }
    $numbers = @($script:Screens | Where-Object { @(Get-ScreenWindows $_).Count } | Sort-Object Number | ForEach-Object { [int]$_.Number })
    $collapsed = @($script:Cfg.DockCollapsed)
    $open = @($numbers | Where-Object { $collapsed -notcontains $_ })
    if ($open.Count -le 1) { return }
    $keep = if ($open -contains [int]$script:Cfg.DockScreen) { [int]$script:Cfg.DockScreen } else { $open[0] }
    $script:Cfg.DockCollapsed = @($numbers | Where-Object { $_ -ne $keep })
    Export-Settings
}

function Switch-DockGroup([int]$Number) {
    $list = @($script:Cfg.DockCollapsed)
    if ($list -contains $Number) {
        if ($script:Cfg.DockAccordion) { $list = @($script:Screens | ForEach-Object { [int]$_.Number } | Where-Object { $_ -ne $Number }) }
        else { $list = @($list | Where-Object { $_ -ne $Number }) }
    }
    else { $list += $Number }
    $script:Cfg.DockCollapsed = @($list)
    Export-Settings
    Set-DockContent
}

# Menu and click actions of a screen group in the dock.
function Invoke-DockGroupAction([int]$Number, [string]$Command) {
    # Invoke-Safely has its own $Action parameter, so the command gets a different name.
    Invoke-Safely {
        Update-State
        $s = Get-ScreenByNumber $Number
        switch ($Command) {
            'Toggle' { Switch-DockGroup $Number; return }
            'Cascade' { Invoke-CascadeScreen $s }
            'Gather' { Invoke-Gather $s }
            'Select' { Set-ScreenSelection $s $true }
            'Deselect' { Set-ScreenSelection $s $false }
        }
        Update-Views -Force
    }
}

# One screen's windows on a background of that screen's color; collapsible to a single icon with the count.
function New-DockGroup($Screen, [object[]]$Windows, [bool]$Vertical, [int]$Lanes) {
    $color = Get-ScreenColor $Screen.Number
    $collapsed = @($script:Cfg.DockCollapsed) -contains [int]$Screen.Number
    $group = New-Object System.Windows.Controls.Border
    $group.CornerRadius = 10
    $group.Margin = 3
    $group.Padding = 2
    $group.Background = New-Brush ('#40' + $color.Substring(1))
    $group.BorderBrush = New-Brush ('#99' + $color.Substring(1))
    $group.BorderThickness = 1
    $group.VerticalAlignment = 'Center'
    $group.HorizontalAlignment = 'Center'
    $flow = New-Object System.Windows.Controls.StackPanel
    $flow.Orientation = if ($Vertical) { 'Vertical' } else { 'Horizontal' }
    $group.Child = $flow

    $menu = New-Object System.Windows.Controls.ContextMenu
    $toggleText = if ($collapsed) { 'Expand' } else { 'Collapse' }
    foreach ($spec in @(
            @("$toggleText screen $($Screen.Number)", 'Toggle'), @("Cascade screen $($Screen.Number)", 'Cascade'),
            @("Gather all windows to screen $($Screen.Number)", 'Gather'),
            @("Select all $($Windows.Count) window(s) on screen $($Screen.Number)", 'Select'),
            @("Deselect windows on screen $($Screen.Number)", 'Deselect'))) {
        $mi = New-Object System.Windows.Controls.MenuItem
        $mi.Header = $spec[0]
        $mi.Tag = @{ Number = $Screen.Number; Action = $spec[1] }
        $mi.Add_Click({ param($sender, $e) Invoke-DockGroupAction $sender.Tag.Number $sender.Tag.Action })
        $menu.Items.Add($mi) | Out-Null
    }
    $group.ContextMenu = $menu

    $toggle = {
        param($sender, $e)
        # Own timing: the dock is rebuilt often, so WPF's ClickCount can reset between the two clicks.
        $now = [Environment]::TickCount
        $last = if ($script:DockClicks.ContainsKey($sender.Tag)) { $script:DockClicks[$sender.Tag] } else { -100000 }
        if ($e.ClickCount -ge 2 -or ($now - $last) -le 500) {
            $script:DockClicks.Remove($sender.Tag)
            $e.Handled = $true
            Invoke-DockGroupAction $sender.Tag 'Toggle'
        }
        else { $script:DockClicks[$sender.Tag] = $now }
    }
    $tipBody = "$($Windows.Count) window(s) on screen $($Screen.Number).`nDouble-click to $($toggleText.ToLower()) this screen's icons. Right-click for Cascade, Gather and Select."
    if ($collapsed) {
        $tile = New-Object System.Windows.Controls.Border
        $tile.Width = 60
        $tile.Height = 60
        $tile.CornerRadius = 8
        $tile.Background = New-Brush ('#CC' + $color.Substring(1))
        $tile.Cursor = [System.Windows.Input.Cursors]::Hand
        $tile.Tag = [int]$Screen.Number
        $inner = New-Object System.Windows.Controls.StackPanel
        $inner.VerticalAlignment = 'Center'
        $inner.Children.Add((New-Text "Screen $($Screen.Number)" 13 '#FFFFFF')) | Out-Null
        $count = New-Text ([string]$Windows.Count) 24 '#FDE68A'
        $count.FontWeight = 'Bold'
        $inner.Children.Add($count) | Out-Null
        $tile.Child = $inner
        Set-Tip $tile @{ Title = "Screen $($Screen.Number) (collapsed)"; Body = $tipBody; Undo = 'None' }
        $tile.Add_MouseLeftButtonDown($toggle)
        $flow.Children.Add($tile) | Out-Null
        return @{ Element = $group; Length = 64 + 10 }
    }

    $header = New-Object System.Windows.Controls.Border
    $header.CornerRadius = 6
    $header.Background = New-Brush ('#99' + $color.Substring(1))
    $header.Cursor = [System.Windows.Input.Cursors]::Hand
    $header.Margin = 2
    $header.Tag = [int]$Screen.Number
    # Text is sized to fit one lane; the whole dock then scales to its width.
    if ($Vertical) { $header.Width = 48; $header.MinHeight = 36 }
    else { $header.Width = 66; $header.Height = 48 }
    $inner = New-Object System.Windows.Controls.StackPanel
    $inner.VerticalAlignment = 'Center'
    $inner.HorizontalAlignment = 'Center'
    $label = New-Text $(if ($Vertical) { 'Screen' } else { "Screen $($Screen.Number)" }) 12 '#FFFFFF'
    $label.FontWeight = 'Bold'
    $inner.Children.Add($label) | Out-Null
    if ($Vertical) {
        $num = New-Text "$($Screen.Number)" 20 '#FFFFFF'
        $num.FontWeight = 'Bold'
        $inner.Children.Add($num) | Out-Null
    }
    $total = New-Text "($($Windows.Count))" 18 '#FDE68A'
    $total.FontWeight = 'Bold'
    $inner.Children.Add($total) | Out-Null
    $header.Child = $inner
    Set-Tip $header @{ Title = "Screen $($Screen.Number)"; Body = $tipBody; Undo = 'None' }
    $header.Add_MouseLeftButtonDown($toggle)
    $flow.Children.Add($header) | Out-Null

    $wrap = New-Object System.Windows.Controls.WrapPanel
    if ($Vertical) { $wrap.Orientation = 'Horizontal'; $wrap.Width = $Lanes * 52 }
    else { $wrap.Orientation = 'Vertical'; $wrap.Height = $Lanes * 52 }
    foreach ($win in $Windows) { $wrap.Children.Add((New-DockItem $win)) | Out-Null }
    $flow.Children.Add($wrap) | Out-Null
    @{ Element = $group; Length = $(if ($Vertical) { 76 } else { 74 }) + [math]::Ceiling($Windows.Count / $Lanes) * 52 + 10 }
}

# Design thickness of the dock (one lane of icons, group padding, border and a scroll bar), in DIPs.
$script:DockBase = 82

# Everything in the dock scales together: a chosen width sets the scale, otherwise the dock scale does.
function Get-DockUserScale {
    $v = if ([int]$script:Cfg.DockWidth -gt 0) { [double]$script:Cfg.DockWidth / $script:DockBase } else { [double]$script:Cfg.DockScale / 100.0 }
    [math]::Min(4.0, [math]::Max(0.5, $v))
}

function Set-DockPosition {
    if (-not $script:Dock) { return }
    $d = $script:Dock
    $screen = Get-ScreenByNumber $script:Cfg.DockScreen
    $edge = [string]$script:Cfg.DockEdge
    $mode = [string]$script:Cfg.DockMode
    $vertical = $edge -eq 'Left' -or $edge -eq 'Right'
    $scale = $screen.Dpi / 96.0
    $user = Get-DockUserScale
    $needed = if ($d.ContainsKey('Needed')) { $d.Needed } else { 30 + 12 + 7 * 40 + 16 }
    $available = if ($vertical) { $screen.WorkHeight } else { $screen.WorkWidth }
    if ($mode -eq 'Reserve') { $available = if ($vertical) { $screen.Height } else { $screen.Width } }
    $length = [int][math]::Min($available, $needed * $scale * $user)
    $thick = [int]($script:DockBase * $scale * $user)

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

    Set-OverlayBounds $d.Window $screen $x $y $width $height $user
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
        $b = $script:Bubble
        $script:Bubble = $null
        $b.Timer.Stop()
        $b.ClickTimer.Stop()
        $b.HoverTimer.Stop()
        $b.Window.Close()
    }
}

# Body size in DIPs: a circle for one screen, a wider rounded rectangle with one section per screen otherwise.
function Get-BubbleDims {
    $n = @($script:Screens).Count
    $size = [double]$script:Cfg.BubbleSize
    if ($n -le 1) { $bw = $size; $bh = $size }
    else {
        $section = if ($n -le 2) { $size } else { $size * 0.8 }
        $bw = $section * $n
        $bh = $size * 0.75
    }
    $pad = if ($script:Cfg.BubbleAnimate) { [math]::Round($size * 0.3) } else { 0 }
    @{ BodyW = $bw; BodyH = $bh; Pad = $pad; Width = [int]($bw + 2 * $pad); Height = [int]($bh + 2 * $pad) }
}

# Two soft rings that grow out of the bubble and fade; drawn by the render thread, so they cost almost no CPU.
function Set-BubbleRings([bool]$On) {
    $b = $script:Bubble
    if (-not $b) { return }
    $d = Get-BubbleDims
    $index = 0
    foreach ($ring in $b.Rings) {
        $scale = $ring.RenderTransform
        $scaleProps = [System.Windows.Media.ScaleTransform]::ScaleXProperty, [System.Windows.Media.ScaleTransform]::ScaleYProperty
        if ($On -and $script:Cfg.BubbleAnimate -and $d.Pad -gt 0) {
            $time = [TimeSpan]::FromMilliseconds(2400)
            $begin = [TimeSpan]::FromMilliseconds(1200 * $index)
            $targets = @((($d.BodyW + 2 * $d.Pad) / $d.BodyW), (($d.BodyH + 2 * $d.Pad) / $d.BodyH))
            for ($k = 0; $k -lt 2; $k++) {
                $a = New-Object System.Windows.Media.Animation.DoubleAnimation 1.0, ([double]$targets[$k]), $time
                $a.BeginTime = $begin
                $a.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
                $scale.BeginAnimation($scaleProps[$k], $a)
            }
            $f = New-Object System.Windows.Media.Animation.DoubleAnimation 1.0, 0.0, $time
            $f.BeginTime = $begin
            $f.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
            $ring.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $f)
        }
        else {
            foreach ($p in $scaleProps) { $scale.BeginAnimation($p, $null) }
            $ring.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
            $ring.Opacity = 0
        }
        $index++
    }
}

# The Windows accent color; the stock Windows 11 blue if it can't be read.
function Get-AccentColor {
    $v = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\DWM', 'AccentColor', $null)
    if ($null -eq $v) { return '#0078D4' }
    $rgb = [BitConverter]::GetBytes([int]$v)
    '#{0:X2}{1:X2}{2:X2}' -f $rgb[0], $rgb[1], $rgb[2]
}

# One color per ring. Windows high contrast mode overrides the chosen style.
function Get-RingColors([object[]]$Screens) {
    if ([System.Windows.SystemParameters]::HighContrast) {
        $c = [System.Windows.SystemColors]::HighlightColor.ToString()
        return @($c, $c)
    }
    switch ($script:Cfg.BubbleRingStyle) {
        'Contrast' { @('#FFD60A', '#FFD60A') }
        'Screens' { foreach ($i in 0, 1) { Get-ScreenColor $Screens[$i % $Screens.Count].Number } }
        'White' { @('#FFFFFF', '#FFFFFF') }
        default { $c = Get-AccentColor; @($c, $c) }
    }
}

# Rebuilds the sections only when the screens, counts, size or ring colors changed.
function Set-BubbleContent {
    $b = $script:Bubble
    if (-not $b) { return }
    $screens = @($script:Screens | Sort-Object X, Y)
    $counts = @($screens | ForEach-Object { "$($_.Number):$(@(Get-ScreenWindows $_).Count)" })
    $ringColors = @(Get-RingColors $screens)
    $sig = "$($script:Cfg.BubbleSize)|$($script:Cfg.BubbleAnimate)|$($ringColors -join ',')|" + ($counts -join ',')
    if ($sig -eq $b.Sig) { return }
    $b.Sig = $sig
    $d = Get-BubbleDims
    $size = [double]$script:Cfg.BubbleSize
    $radius = if ($screens.Count -le 1) { $d.BodyH / 2 } else { $d.BodyH / 4 }
    $body = $b.Body
    $body.Width = $d.BodyW
    $body.Height = $d.BodyH
    $body.CornerRadius = $radius
    $row = New-Object System.Windows.Controls.Grid
    $total = 0
    for ($i = 0; $i -lt $screens.Count; $i++) {
        $s = $screens[$i]
        $n = @(Get-ScreenWindows $s).Count
        $total += $n
        $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition)) | Out-Null
        $cell = New-Object System.Windows.Controls.Border
        $cell.Background = New-Brush (Get-ScreenColor $s.Number)
        if ($i -gt 0) { $cell.BorderBrush = New-Brush '#99FFFFFF'; $cell.BorderThickness = '1,0,0,0' }
        $stack = New-Object System.Windows.Controls.StackPanel
        $stack.VerticalAlignment = 'Center'
        $label = New-Text "Screen $($s.Number)" ([math]::Max(7, $size * 0.16)) '#FFFFFF'
        $label.Opacity = 0.85
        $stack.Children.Add($label) | Out-Null
        $count = New-Text ([string]$n) ([math]::Max(10, $size * 0.34)) '#FFFFFF'
        $count.FontWeight = 'Bold'
        $stack.Children.Add($count) | Out-Null
        $cell.Child = $stack
        $primary = if ($s.Primary) { ' Primary screen.' } else { '' }
        Set-Tip $cell @{
            Title = "Screen $($s.Number): $n window(s)"
            Body  = "$($s.Width) x $($s.Height).$primary`nClick: radial menu.  Double-click: main window.  Right-click: more.  Drag: move."
            Undo  = 'None'
        }
        [System.Windows.Controls.Grid]::SetColumn($cell, $i)
        $row.Children.Add($cell) | Out-Null
    }
    $body.Child = $row
    Set-Tip $body @{
        Title = 'Windows Cascade bubble'
        Body  = "$total window(s) on $($screens.Count) screen(s); one colored section per screen.`nHover: identify screens.  Click: radial menu.  Double-click: main window.`nRight-click: menu.  Drag: move."
        Undo  = 'None'
    }
    $b.Numbers = @($screens | ForEach-Object { [int]$_.Number })
    $index = 0
    foreach ($ring in $b.Rings) {
        $ring.Width = $d.BodyW
        $ring.Height = $d.BodyH
        $ring.CornerRadius = $radius
        $ring.Child.BorderBrush = New-Brush $ringColors[$index++]
        $ring.Child.CornerRadius = [math]::Max(0, $radius - 1)
        $ring.Child.Child.CornerRadius = [math]::Max(0, $radius - 4)
    }
    Set-BubblePosition
    Set-BubbleRings (-not $b.Root.IsMouseCaptured)
}

function Open-Bubble {
    Close-Bubble
    $w = New-Overlay 'Windows Cascade bubble'
    $w.ShowActivated = $false
    $root = New-Object System.Windows.Controls.Grid
    $root.Cursor = [System.Windows.Input.Cursors]::Hand
    $rings = @()
    foreach ($i in 0, 1) {
        # Colored band between two dark hairlines, so the ring shows on light and dark backgrounds.
        $inner = New-Object System.Windows.Controls.Border
        $inner.BorderBrush = New-Brush '#CC000000'
        $inner.BorderThickness = 1
        $band = New-Object System.Windows.Controls.Border
        $band.BorderThickness = 3
        $band.Child = $inner
        $ring = New-Object System.Windows.Controls.Border
        $ring.BorderBrush = New-Brush '#CC000000'
        $ring.BorderThickness = 1
        $ring.Child = $band
        $ring.Opacity = 0
        $ring.IsHitTestVisible = $false
        $ring.HorizontalAlignment = 'Center'
        $ring.VerticalAlignment = 'Center'
        $ring.RenderTransformOrigin = New-Object System.Windows.Point 0.5, 0.5
        $ring.RenderTransform = New-Object System.Windows.Media.ScaleTransform 1, 1
        $root.Children.Add($ring) | Out-Null
        $rings += $ring
    }
    $body = New-Object System.Windows.Controls.Border
    $body.HorizontalAlignment = 'Center'
    $body.VerticalAlignment = 'Center'
    $body.BorderBrush = New-Brush '#FFFFFF'
    $body.BorderThickness = 2
    $body.ClipToBounds = $true
    $root.Children.Add($body) | Out-Null
    $w.Content = $root
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(400)
    $script:Bubble = @{ Window = $w; Root = $root; Body = $body; Rings = $rings; Sig = ''; Timer = $timer; Start = $null; Dragged = $false; FollowDevice = $null; Numbers = @(); PendingScreen = 0 }
    $clickTimer = New-Object System.Windows.Threading.DispatcherTimer
    $clickTimer.Interval = [TimeSpan]::FromMilliseconds(350)
    $script:Bubble.ClickTimer = $clickTimer
    $hoverTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:Bubble.HoverTimer = $hoverTimer
    $clickTimer.Add_Tick({
            $b = $script:Bubble
            if (-not $b) { return }
            $b.ClickTimer.Stop()
            Invoke-Safely {
                if ($script:Cfg.BubbleClickMode -eq 'Clicked' -and $b.PendingScreen) { Show-RadialMenu (Get-ScreenByNumber $b.PendingScreen) -Windows }
                else { Show-RadialMenu (Get-CurrentScreen) }
            }
        })
    $hoverTimer.Add_Tick({
            $b = $script:Bubble
            if (-not $b) { return }
            $b.HoverTimer.Stop()
            if ($script:Cfg.BubbleHoverIdentify -and -not $b.Root.IsMouseCaptured) { Invoke-Safely { Show-ScreenNumbers } }
        })
    $root.Add_MouseEnter({
            $b = $script:Bubble
            if (-not $b -or -not $script:Cfg.BubbleHoverIdentify) { return }
            $b.HoverTimer.Interval = [TimeSpan]::FromMilliseconds([math]::Max(100, [int]$script:Cfg.HoverMs))
            $b.HoverTimer.Stop()
            $b.HoverTimer.Start()
        })
    $root.Add_MouseLeave({ if ($script:Bubble) { $script:Bubble.HoverTimer.Stop() } })

    $menu = New-Object System.Windows.Controls.ContextMenu
    foreach ($spec in @(
            @('Identify screens', { Show-ScreenNumbers }),
            @('Show Screens In Use', { Show-RadialMenu (Get-CurrentScreen) }),
            @('Show all windows on every screen', { Show-AllRadials }),
            @('Main window', { Show-MainWindow }),
            @('Advanced settings...', { Show-MainWindow; Show-AdvancedDialog }),
            @('Hide bubble', { $script:Ui.BubbleCheck.IsChecked = $false }))) {
        $mi = New-Object System.Windows.Controls.MenuItem
        $mi.Header = $spec[0]
        $mi.Tag = $spec[1]
        $mi.Add_Click({ param($sender, $e) $c = $sender.Tag; Invoke-Safely { & $c } })
        $menu.Items.Add($mi) | Out-Null
    }
    $root.ContextMenu = $menu
    $menu.Add_Opened({ if ($script:Bubble) { $script:Bubble.HoverTimer.Stop(); $script:Bubble.ClickTimer.Stop() } })

    $timer.Add_Tick({
            $b = $script:Bubble
            if (-not $b -or -not $script:Cfg.BubbleFollow -or $b.Root.IsMouseCaptured) { return }
            Invoke-Safely {
                $cur = Get-CurrentScreen
                if ($b.FollowDevice -ne $cur.Device) { $b.FollowDevice = $cur.Device; Set-BubblePosition }
            }
        })
    $root.Add_MouseLeftButtonDown({
            param($sender, $e)
            $b = $script:Bubble
            $b.HoverTimer.Stop()
            if ($e.ClickCount -ge 2) {
                $b.ClickTimer.Stop()
                Invoke-Safely { Show-MainWindow }
                return
            }
            $snap = $Native::Capture((Get-Handle $script:Bubble.Window))
            $p = $Native::Cursor()
            $script:Bubble.Start = @($p[0], $p[1], $snap.X, $snap.Y, $snap.Width, $snap.Height)
            $script:Bubble.Dragged = $false
            $sender.CaptureMouse() | Out-Null
        })
    $root.Add_MouseMove({
            param($sender, $e)
            if (-not $sender.IsMouseCaptured) { return }
            $s = $script:Bubble.Start
            $p = $Native::Cursor()
            $dx = $p[0] - $s[0]
            $dy = $p[1] - $s[1]
            if (-not $script:Bubble.Dragged -and [math]::Abs($dx) + [math]::Abs($dy) -gt 5) { $script:Bubble.Dragged = $true; Set-BubbleRings $false }
            if ($script:Bubble.Dragged) { $Native::SetBounds((Get-Handle $script:Bubble.Window), $s[2] + $dx, $s[3] + $dy, $s[4], $s[5]) }
        })
    $root.Add_MouseLeftButtonUp({
            param($sender, $e)
            if (-not $sender.IsMouseCaptured) { return }
            $sender.ReleaseMouseCapture()
            Invoke-Safely {
                if ($script:Bubble.Dragged) {
                    $snap = $Native::Capture((Get-Handle $script:Bubble.Window))
                    $screen = Get-ScreenAtPoint ($snap.X + [int]($snap.Width / 2)) ($snap.Y + [int]($snap.Height / 2))
                    $script:Cfg.BubbleX = $snap.X
                    $script:Cfg.BubbleY = $snap.Y
                    $script:Cfg.BubbleFx = [math]::Min(1, [math]::Max(0, ($snap.X - $screen.WorkX) / [math]::Max(1, $screen.WorkWidth - $snap.Width)))
                    $script:Cfg.BubbleFy = [math]::Min(1, [math]::Max(0, ($snap.Y - $screen.WorkY) / [math]::Max(1, $screen.WorkHeight - $snap.Height)))
                    $script:Bubble.FollowDevice = $screen.Device
                    Export-Settings
                    Set-BubblePosition
                    Set-BubbleRings $true
                }
                else {
                    $b = $script:Bubble
                    $b.PendingScreen = 0
                    $n = $b.Numbers.Count
                    $bw = $b.Body.ActualWidth
                    if ($n -gt 0 -and $bw -gt 0) {
                        $x = $e.GetPosition($b.Body).X
                        $b.PendingScreen = $b.Numbers[[math]::Min($n - 1, [math]::Max(0, [int][math]::Floor($x / $bw * $n)))]
                    }
                    $b.ClickTimer.Stop()
                    $b.ClickTimer.Start()
                }
            }
        })
    $w.Left = -20000
    $w.Top = -20000
    $Native::MakeNoActivate((Get-Handle $w))
    $w.Show()
    Set-BubbleContent
    Set-BubblePosition
    Start-Pop $body 0 0 0
    $timer.Start()
}

function Set-BubblePosition {
    $b = $script:Bubble
    if (-not $b) { return }
    $d = Get-BubbleDims
    $screen = $null
    if ($script:Cfg.BubbleFollow -and $b.FollowDevice) {
        $screen = $script:Screens | Where-Object { $_.Device -eq $b.FollowDevice } | Select-Object -First 1
    }
    if ($screen) {
        # Same relative place on whichever screen the mouse is on.
        $fx = if ($null -ne $script:Cfg.BubbleFx) { [double]$script:Cfg.BubbleFx } else { 1.0 }
        $fy = if ($null -ne $script:Cfg.BubbleFy) { [double]$script:Cfg.BubbleFy } else { 0.7 }
        $width = [int]($d.Width * $screen.Dpi / 96)
        $height = [int]($d.Height * $screen.Dpi / 96)
        $x = $screen.WorkX + [int]($fx * [math]::Max(0, $screen.WorkWidth - $width))
        $y = $screen.WorkY + [int]($fy * [math]::Max(0, $screen.WorkHeight - $height))
    }
    else {
        $x = $script:Cfg.BubbleX
        $y = $script:Cfg.BubbleY
        if ($null -eq $x -or $null -eq $y) {
            $s = Get-ScreenByNumber 0
            $x = $s.WorkX + $s.WorkWidth - [int](($d.Width + 30) * $s.Dpi / 96)
            $y = $s.WorkY + [int]($s.WorkHeight * 0.7)
        }
        $screen = Get-ScreenAtPoint ([int]$x + 20) ([int]$y + 20)
        $width = [int]($d.Width * $screen.Dpi / 96)
        $height = [int]($d.Height * $screen.Dpi / 96)
        # A saved position can be on a screen that is no longer connected.
        $x = [math]::Min($screen.WorkX + $screen.WorkWidth - $width, [math]::Max($screen.WorkX, [int]$x))
        $y = [math]::Min($screen.WorkY + $screen.WorkHeight - $height, [math]::Max($screen.WorkY, [int]$y))
        $b.FollowDevice = $screen.Device
        if ($null -eq $script:Cfg.BubbleFx) {
            $script:Cfg.BubbleFx = [math]::Min(1, [math]::Max(0, ($x - $screen.WorkX) / [math]::Max(1, $screen.WorkWidth - $width)))
            $script:Cfg.BubbleFy = [math]::Min(1, [math]::Max(0, ($y - $screen.WorkY) / [math]::Max(1, $screen.WorkHeight - $height)))
        }
    }
    Set-OverlayBounds $b.Window $screen $x $y $width $height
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
    # One row, ordered left to right; sizes keep each screen's proportions.
    $ordered = @($script:Screens | Sort-Object X, Y)
    $gap = 6
    $totalWidth = ($ordered | Measure-Object Width -Sum).Sum
    $maxHeight = ($ordered | Measure-Object Height -Maximum).Maximum
    $scale = [math]::Min((600 - $gap * ($ordered.Count - 1)) / $totalWidth, 126 / $maxHeight)
    $x = 0
    foreach ($s in $ordered) {
        $tile = New-RadialTile (Get-ScreenColor $s.Number)
        $tile.CornerRadius = 6
        $tile.Width = [math]::Max(30, $s.Width * $scale - 3)
        $tile.Height = [math]::Max(24, $s.Height * $scale - 3)
        $label = New-Text "$($s.Number)   ($(@(Get-ScreenWindows $s).Count))" 16
        $label.FontWeight = 'Bold'
        $tile.Child = $label
        $primaryNote = if ($s.Primary) { ' Primary screen.' } else { '' }
        Set-Tip $tile @{
            Title = "Screen $($s.Number): $(@(Get-ScreenWindows $s).Count) window(s)"
            Body  = "$($s.Width) x $($s.Height) at $([int]($s.Dpi / 0.96))%.$primaryNote`nClick for this screen's radial menu."
            Undo  = 'None'
        }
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
        [System.Windows.Controls.Canvas]::SetLeft($tile, $x)
        [System.Windows.Controls.Canvas]::SetTop($tile, 0)
        $x += $tile.Width + 3 + $gap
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
    Set-Tip $check @{ Title = 'Select this window'; Body = 'Tick windows, then use Cascade selected (or Selected here). Right-click a row to select every window of the same app.'; Undo = 'None' }
    # Jump gestures sit on the number only, so the wheel still scrolls the list elsewhere.
    $hit = New-Object System.Windows.Controls.Border
    $hit.Child = New-Badge $Window 22
    $hit.Margin = '0,0,6,0'
    $hit.Tag = $Window.Handle
    Set-Tip $hit @{ Title = "Window $(Get-WindowNumber $Window)"; Body = 'Hover for a moment, use the wheel or middle-click to move this window to another screen.'; Undo = 'Yes' }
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
    $title.ToolTip = $null
    Set-Tip $title @{
        Title = $Window.Title
        Body  = "$($Window.ProcessName)`nDouble-click: activate.`nRight-click: select all windows of this app ($(@(Get-AppWindows $Window).Count))."
        Undo  = 'None'
    }
    if ($Window.Minimized) { $row.Opacity = 0.55 }
    $row.Children.Add($title) | Out-Null
    $row.Tag = $Window.Handle
    $row.ContextMenu = New-WindowMenu $Window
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
        $card.VerticalAlignment = 'Stretch'
        # Header and buttons stay pinned; only the window list scrolls.
        $grid = New-Object System.Windows.Controls.Grid
        foreach ($h in 'Auto', 'Auto', '*') {
            $rd = New-Object System.Windows.Controls.RowDefinition
            $rd.Height = if ($h -eq '*') { New-Object System.Windows.GridLength 1, 'Star' } else { [System.Windows.GridLength]::Auto }
            $grid.RowDefinitions.Add($rd)
        }
        $primary = if ($s.Primary) { '  (primary)' } else { '' }
        $windows = @(Get-ScreenWindows $s)
        $head = New-Text "Screen $($s.Number)$primary  -  $($windows.Count) window(s)" 15
        $head.FontWeight = 'SemiBold'
        $head.HorizontalAlignment = 'Left'
        $head.TextWrapping = 'NoWrap'
        $head.TextTrimming = 'CharacterEllipsis'
        $head.ToolTip = $head.Text
        $grid.Children.Add($head) | Out-Null
        $bar = New-Object System.Windows.Controls.Primitives.UniformGrid
        $bar.Columns = 3
        $bar.Margin = '0,6,0,2'
        [System.Windows.Controls.Grid]::SetRow($bar, 1)
        foreach ($spec in @(@('Cascade', 'CardCascade', { param($b, $e) Invoke-Safely { Invoke-CascadeScreen (Get-ScreenByNumber $b.Tag) } }),
                @('Gather here', 'CardGather', { param($b, $e) Invoke-Safely { Invoke-Gather (Get-ScreenByNumber $b.Tag) } }),
                @('Selected here', 'CardSelected', { param($b, $e) Invoke-Safely { Invoke-CascadeSelected (Get-ScreenByNumber $b.Tag) } }))) {
            $button = New-Button $spec[0] $spec[1] $spec[2] $s.Number
            $button.Padding = '6,6'
            $bar.Children.Add($button) | Out-Null
        }
        $grid.Children.Add($bar) | Out-Null
        $list = New-Object System.Windows.Controls.ScrollViewer
        $list.VerticalScrollBarVisibility = 'Auto'
        $list.HorizontalScrollBarVisibility = 'Disabled'
        [System.Windows.Controls.Grid]::SetRow($list, 2)
        $rows = New-Object System.Windows.Controls.StackPanel
        foreach ($win in $windows) { $rows.Children.Add((New-WindowRow $win)) | Out-Null }
        $list.Content = $rows
        $grid.Children.Add($list) | Out-Null
        $card.Child = $grid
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
    Set-BubbleContent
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

$script:AdvancedXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Advanced settings" SizeToContent="WidthAndHeight" ResizeMode="NoResize" WindowStartupLocation="CenterOwner"
        Background="#0F172A" Foreground="#E2E8F0" FontFamily="Segoe UI" UseLayoutRounding="True">
  <StackPanel Margin="16" MinWidth="480">
    <StackPanel x:Name="Body"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="ResetButton" Content="Defaults"/>
      <Button x:Name="ApplyButton" Content="Apply"/>
      <Button x:Name="CloseButton" Content="Close" Margin="0"/>
    </StackPanel>
  </StackPanel>
</Window>
'@

# key, label, min, max, step, unit, text for 0, tip body
$script:AdvancedSliders = @(
    , @('Bubble', 'BubbleSize', 'Bubble size', 40, 160, 4, ' px', '', 'Height of the floating bubble. With 2 or more screens it grows wider, one colored section per screen.')
    , @('Dock', 'DockScale', 'Dock scale', 50, 200, 10, '%', '', 'Scales the whole dock. Ctrl+wheel over the dock does the same.')
    , @('Dock', 'DockWidth', 'Dock width', 0, 300, 4, ' px', 'Auto', 'Thickness of the dock across its edge. All icons, numbers and text scale together to fill it. Auto uses Dock scale. Ctrl+wheel over the dock changes it.')
    , @('Cascade', 'CascadeMarginLeft', 'Cascade margin, left', 0, 200, 4, ' px', '', 'Gap between the screen''s left edge and the first (front) window of a cascade.')
    , @('Cascade', 'CascadeMarginBottom', 'Cascade margin, bottom', 0, 200, 4, ' px', '', 'Gap between the bottom of the work area and the first (front) window of a cascade.')
    , @('Hover', 'HoverMs', 'Number hover time', 300, 3000, 100, ' ms', '', 'How long to hover a window number before the window jumps to the next screen.')
)

function Get-SettingDefault([string]$Key) {
    $defaults = @{ BubbleSize = 60; DockScale = 100; DockWidth = 0; CascadeMarginLeft = 24; CascadeMarginBottom = 24; HoverMs = 800;     BubbleFollow = $false; BubbleAnimate = $true; ShowCloseItem = $true;     DockSelectedMode = 'Screen'; DockAccordion = $true; HideOutlookItems = $true; BubbleHoverIdentify = $true;     BubbleClickMode = 'Clicked'; BubbleRingStyle = 'Theme' }
    $defaults[$Key]
}

function New-AdvancedDialog {
    $w = [System.Windows.Markup.XamlReader]::Parse($script:AdvancedXaml)
    $w.Resources = [System.Windows.Markup.XamlReader]::Parse($script:Resources)
    $w.Icon = Get-AppIcon
    $body = $w.FindName('Body')
    $controls = @{}
    $lastGroup = ''
    $addCheck = {
        param([string]$Key, [string]$Text, $Tip)
        $c = New-Object System.Windows.Controls.CheckBox
        $c.Content = $Text
        $c.Margin = '0,6,0,0'
        $c.IsChecked = [bool]$script:Cfg[$Key]
        Set-Tip $c $Tip
        $body.Children.Add($c) | Out-Null
        $controls[$Key] = $c
    }
    $addHeading = {
        param([string]$Text)
        $t = New-Text $Text 14 '#F8FAFC'
        $t.FontWeight = 'SemiBold'
        $t.HorizontalAlignment = 'Left'
        $t.Margin = '0,12,0,2'
        $body.Children.Add($t) | Out-Null
    }
    foreach ($spec in $script:AdvancedSliders) {
        $group, $key, $label, $min, $max, $step, $unit, $zero, $tipBody = $spec
        if ($group -ne $lastGroup) {
            & $addHeading $(switch ($group) { 'Bubble' { 'Floating bubble' } 'Dock' { 'Dock' } 'Cascade' { 'Cascade' } default { 'Mouse' } })
            if ($group -eq 'Bubble') {
                & $addCheck 'BubbleFollow' 'Follow the mouse to each screen (same relative position)' @{ Title = 'Bubble follows the mouse'; Body = 'When the mouse moves to another screen, the bubble jumps to the same relative position there.'; Undo = 'Setting' }
                & $addCheck 'BubbleAnimate' 'Animate with expanding rings' @{ Title = 'Bubble animation'; Body = 'Soft rings grow out of the bubble. They are drawn by the graphics thread and stop while you drag. Turn off to save power.'; Undo = 'Setting' }
                $styleLabel = New-Text 'Ring color:' 12
                $styleLabel.HorizontalAlignment = 'Left'
                $styleLabel.Margin = '0,8,0,2'
                $style = New-Object System.Windows.Controls.ComboBox
                $style.HorizontalAlignment = 'Left'
                foreach ($m in @(@('Theme', 'Windows accent color'), @('Contrast', 'High contrast (yellow and black)'), @('Screens', 'Screen colors'), @('White', 'White'))) {
                    $ci = New-Object System.Windows.Controls.ComboBoxItem
                    $ci.Content = $m[1]
                    $ci.Tag = $m[0]
                    $style.Items.Add($ci) | Out-Null
                    if ($script:Cfg.BubbleRingStyle -eq $m[0]) { $style.SelectedItem = $ci }
                }
                Set-Tip $style @{ Title = 'Ring color'; Body = 'Color of the animated rings. Windows accent follows your theme color. Every style has dark edges so it shows on light and dark backgrounds. Windows high contrast mode overrides this.'; Undo = 'Setting' }
                $body.Children.Add($styleLabel) | Out-Null
                $body.Children.Add($style) | Out-Null
                $controls['BubbleRingStyle'] = $style
                                & $addCheck 'BubbleHoverIdentify' 'Hover the bubble to identify screens' @{ Title = 'Hover to identify'; Body = 'Hold the mouse over the bubble for the hover time (see Number hover time) to flash a big number on every screen.'; Undo = 'None' }
                                $clickLabel = New-Text 'Click on a bubble screen opens the radial menu on:' 12
                                $clickLabel.HorizontalAlignment = 'Left'
                                $clickLabel.Margin = '0,8,0,2'
                                $click = New-Object System.Windows.Controls.ComboBox
                                $click.HorizontalAlignment = 'Left'
                                foreach ($m in @(@('Clicked', 'The screen section you clicked'), @('Mouse', 'The screen the mouse is on'))) {
                                    $ci = New-Object System.Windows.Controls.ComboBoxItem
                                    $ci.Content = $m[1]
                                    $ci.Tag = $m[0]
                                    $click.Items.Add($ci) | Out-Null
                                    if ($script:Cfg.BubbleClickMode -eq $m[0]) { $click.SelectedItem = $ci }
                                }
                                Set-Tip $click @{ Title = 'Bubble click'; Body = 'Choose which screen shows the radial menu when you click the bubble. The bubble has one colored section per screen.'; Undo = 'None' }
                                $body.Children.Add($clickLabel) | Out-Null
                                $body.Children.Add($click) | Out-Null
                                $controls['BubbleClickMode'] = $click
            }
            if ($group -eq 'Dock') {
                & $addCheck 'DockAccordion' 'Expand one screen at a time (accordion)' @{ Title = 'Dock accordion'; Body = 'Only one screen group is open; the others show just their header (screen number and window count). Expanding one collapses the rest. Turn off to open several at once.'; Undo = 'Setting' }
            }
            $lastGroup = $group
        }
        $row = New-Object System.Windows.Controls.Grid
        $row.Margin = '0,6,0,0'
        foreach ($width in 170, 230, 70) {
            $cd = New-Object System.Windows.Controls.ColumnDefinition
            $cd.Width = New-Object System.Windows.GridLength $width
            $row.ColumnDefinitions.Add($cd)
        }
        $name = New-Text $label 12
        $name.HorizontalAlignment = 'Left'
        $slider = New-Object System.Windows.Controls.Slider
        $slider.Minimum = $min
        $slider.Maximum = $max
        $slider.TickFrequency = $step
        $slider.IsSnapToTickEnabled = $true
        $slider.VerticalAlignment = 'Center'
        $slider.Value = [math]::Min($max, [math]::Max($min, [double]$script:Cfg[$key]))
        $value = New-Text '' 12 '#CBD5E1'
        $value.HorizontalAlignment = 'Right'
        $slider.Tag = @{ Text = $value; Unit = $unit; Zero = $zero }
        $show = {
            param($sender, $e)
            $t = $sender.Tag
            $v = [int]$sender.Value
            $t.Text.Text = if ($v -eq 0 -and $t.Zero) { $t.Zero } else { "$v$($t.Unit)" }
        }
        $slider.Add_ValueChanged($show)
        & $show $slider $null
        [System.Windows.Controls.Grid]::SetColumn($slider, 1)
        [System.Windows.Controls.Grid]::SetColumn($value, 2)
        foreach ($el in $name, $slider, $value) { $row.Children.Add($el) | Out-Null }
        Set-Tip $row @{ Title = $label; Body = $tipBody; Undo = 'Setting' }
        $body.Children.Add($row) | Out-Null
        $controls[$key] = $slider
    }
    & $addHeading 'Window menus'
    & $addCheck 'HideOutlookItems' 'Hide Outlook item windows (mail, appointment)' @{ Title = 'Outlook item windows'; Body = 'Classic Outlook opens each email or appointment in its own window. These are hidden from the lists so only the main Outlook window shows. Takes effect on the next refresh.'; Undo = 'Setting' }
    & $addCheck 'ShowCloseItem' "Show 'Close window' in window menus" @{ Title = 'Close window menu item'; Body = 'Adds Close window to the right-click menu of dock icons, list rows and radial tiles. Closing cannot be undone.'; Undo = 'None' }
    $modeLabel = New-Text "Dock 'Cascade selected' means:" 12
    $modeLabel.HorizontalAlignment = 'Left'
    $modeLabel.Margin = '0,8,0,2'
    $mode = New-Object System.Windows.Controls.ComboBox
    $mode.HorizontalAlignment = 'Left'
    foreach ($m in @(@('Screen', 'Each screen: cascade selected windows where they are'), @('Gather', 'Gather on current screen, then cascade'))) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $m[1]
        $ci.Tag = $m[0]
        $mode.Items.Add($ci) | Out-Null
        if ($script:Cfg.DockSelectedMode -eq $m[0]) { $mode.SelectedItem = $ci }
    }
    Set-Tip $mode @{ Title = "Dock 'Cascade selected'"; Body = "Each screen keeps selected windows on their own screens and cascades them there. Gather moves all selected windows to the screen of the clicked icon first."; Undo = 'Yes' }
    $body.Children.Add($modeLabel) | Out-Null
    $body.Children.Add($mode) | Out-Null
    $controls['DockSelectedMode'] = $mode
    $w.Tag = $controls
    $ctx = @{ Controls = $controls; Window = $w }
    $reset = $w.FindName('ResetButton')
    $apply = $w.FindName('ApplyButton')
    $close = $w.FindName('CloseButton')
    foreach ($b in $reset, $apply, $close) { $b.Tag = $ctx }

    $reset.Add_Click({
            param($sender, $e)
            $c = $sender.Tag.Controls
            foreach ($k in @($c.Keys)) {
                if ($c[$k] -is [System.Windows.Controls.CheckBox]) { $c[$k].IsChecked = [bool](Get-SettingDefault $k) }
                elseif ($c[$k] -is [System.Windows.Controls.ComboBox]) { $c[$k].SelectedIndex = 0 }
                else { $c[$k].Value = [double](Get-SettingDefault $k) }
            }
        })
    $apply.Add_Click({
            param($sender, $e)
            $c = $sender.Tag.Controls
            Invoke-Safely {
                foreach ($k in @($c.Keys)) {
                    $script:Cfg[$k] = if ($c[$k] -is [System.Windows.Controls.CheckBox]) { [bool]$c[$k].IsChecked }
                    elseif ($c[$k] -is [System.Windows.Controls.ComboBox]) { [string]$c[$k].SelectedItem.Tag }
                    else { [int]$c[$k].Value }
                }
                Export-Settings
                if ($script:Cfg.BubbleEnabled -and $script:Bubble) { $script:Bubble.Sig = ''; Open-Bubble }
                if ($script:Dock) { Set-DockContent }
                Set-Status 'Advanced settings applied.'
            }
        })
    $close.Add_Click({ param($sender, $e) $sender.Tag.Window.Close() })
    Set-Tip $apply @{ Title = 'Apply'; Body = 'Saves the settings and updates the bubble and dock now.'; Undo = 'Setting' }
    Set-Tip $reset @{ Title = 'Defaults'; Body = 'Puts the factory values into this dialog. Press Apply to use them.'; Undo = 'Setting' }
    $w
}

function Show-AdvancedDialog {
    $dialog = New-AdvancedDialog
    $dialog.Owner = $script:Main
    if ($script:MainZoom -gt 0) { $dialog.Content.LayoutTransform = New-Object System.Windows.Media.ScaleTransform $script:MainZoom, $script:MainZoom }
    $dialog.ShowDialog() | Out-Null
}

function New-MainWindow {
    $w = [System.Windows.Markup.XamlReader]::Parse($script:MainXaml)
    $w.Resources = [System.Windows.Markup.XamlReader]::Parse($script:Resources)
    $w.Icon = Get-AppIcon
    foreach ($name in 'RadialButton', 'ShowAllButton', 'IdentifyButton', 'CurrentButton', 'EachButton', 'GatherButton',
        'SelectedButton', 'UndoButton', 'Map', 'Cards', 'UniformCheck', 'SizeSlider', 'SizeText', 'DockCheck', 'ModeCombo',
        'EdgeCombo', 'ScreenCombo', 'BubbleCheck', 'AdvancedButton', 'StatusText') {
        $script:Ui[$name] = $w.FindName($name)
    }
    $script:Ui.Map.Background = [System.Windows.Media.Brushes]::Transparent
    $tipNames = @{
        RadialButton = 'Radial'; ShowAllButton = 'ShowAll'; IdentifyButton = 'Identify'; CurrentButton = 'CascadeCurrent'
        EachButton = 'CascadeEach'; GatherButton = 'Gather'; SelectedButton = 'Selected'; UndoButton = 'Undo'
        AdvancedButton = 'Advanced'; UniformCheck = 'Uniform'; SizeSlider = 'Size'; SizeText = 'Size'; DockCheck = 'DockToggle'
        ModeCombo = 'DockMode'; EdgeCombo = 'DockEdge'; ScreenCombo = 'DockScreen'; BubbleCheck = 'Bubble'; Map = 'Map'; StatusText = 'Status'
    }
    foreach ($k in $tipNames.Keys) { Set-Tip $script:Ui[$k] $tipNames[$k] }
    $w.Add_PreviewKeyDown({ param($sender, $e) if ($e.Key -eq 'F1') { $e.Handled = $true; Show-Help } })
    $script:Ui.AdvancedButton.Add_Click({ Invoke-Safely { Show-AdvancedDialog } })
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
                $watch = [System.Diagnostics.Stopwatch]::StartNew()
                Invoke-Safely { Update-Views; Test-DockReservation }
                # A slow refresh stretches the interval so the UI thread gets breathing room.
                $ms = $watch.ElapsedMilliseconds
                $script:RefreshMs = $ms
                $next = if ($ms -gt 250) { [math]::Min(10000, 1500 + 4 * $ms) } else { 1500 }
                $script:RefreshTimer.Interval = [TimeSpan]::FromMilliseconds($next)
            })
        $script:RefreshTimer = $refresh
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
    $rects = @(Get-CascadeLayout -Area $area -Sizes $sizes -Step 34 -MarginLeft 24 -MarginBottom 24)
    $outside = @($rects | Where-Object { $_.X -lt $area.X -or $_.X + $_.Width -gt $area.X + $area.Width -or $_.Y -lt $area.Y -or $_.Y -gt $area.Y + $area.Height - 34 })
    Assert ($rects.Count -eq 30 -and $outside.Count -eq 0) 'cascade keeps every window and caption inside a negative-origin area'
    Assert ($rects[1].X - $rects[0].X -eq 34 -and $rects[0].Y - $rects[1].Y -eq 34) 'cascade steps up and right from the front window'
    Assert ($rects[0].X -eq $area.X + 24) 'front window honours the left margin'
    $few = @(Get-CascadeLayout -Area $area -Sizes @(1..3 | ForEach-Object { , @(800, 600) }) -Step 34 -MarginLeft 24 -MarginBottom 24)
    Assert ($few[0].Y + $few[0].Height -eq $area.Y + $area.Height - 24) 'front window sits above the bottom margin'
    Assert (@($rects | Where-Object { $_.X -ge $area.X + 24 + 34 * 4 }).Count -gt 0 -and @($rects | Where-Object { $_.X -lt $area.X + 24 + 34 * 4 }).Count -gt 1) 'cascade wraps into a new column'
    $big = @(Get-CascadeLayout -Area $area -Sizes @(, @(9000, 9000)) -Step 34 -MarginLeft 24 -MarginBottom 24)
    Assert ($big[0].Width -le 2400 -and $big[0].Height -le 1300) 'oversized window is clamped'
    $st = @(Get-WindowStateItems ([pscustomobject]@{ Minimized = $false; Maximized = $true }))
    Assert (($st -join ',') -eq 'Minimize,Restore') 'maximized window offers Minimize and Restore'
    $st = @(Get-WindowStateItems ([pscustomobject]@{ Minimized = $false; Maximized = $false }))
    Assert (($st -join ',') -eq 'Minimize,Maximize') 'normal window offers Minimize and Maximize'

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
