Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ThumbCache = New-Object 'System.Collections.Generic.Dictionary[string, object]'
$script:CurrentItems = $null
$script:CurrentRows = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$script:ThumbListScrollViewer = $null
$script:SelectedItem = $null
$script:ThumbZoomTimer = $null
$script:ThumbLoaderTimer = $null
$script:ThumbQueuedPaths = New-Object 'System.Collections.Generic.HashSet[string]'
$script:SettingsPath = Join-Path -Path $PSScriptRoot -ChildPath 'WpfThumbnailViewer.Settings.Json'
$script:PersistTimer = $null
$script:IsRestoringSettings = $false

# ---------------------------------------------------------------------------
# Native interop + tile model types.
# Compiling C# with Add-Type costs ~1s per call (csc.exe), so all types are
# compiled once into a DLL cached under %LOCALAPPDATA%\WpfThumbnailViewer
# (keyed by a hash of the source) and simply loaded on later runs.
# ---------------------------------------------------------------------------
$script:TypeSource = @"
using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Collections.ObjectModel;

[ComImport]
[Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IShellItemImageFactory
{
    void GetImage(SIZE size, SIIGBF flags, out IntPtr phbm);
}

[StructLayout(LayoutKind.Sequential)]
struct SIZE
{
    public int cx;
    public int cy;
}

[Flags]
enum SIIGBF
{
    ResizeToFit = 0x00,
    BiggerSizeOk = 0x01,
    MemoryOnly = 0x02,
    IconOnly = 0x04,
    ThumbnailOnly = 0x08,
    InCacheOnly = 0x10
}

public static class ShellThumbInterop
{
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    static extern void SHCreateItemFromParsingName(
        string pszPath,
        IntPtr pbc,
        ref Guid riid,
        [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory ppv
    );

    [DllImport("gdi32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool DeleteObject(IntPtr hObject);

    public static BitmapSource GetThumbnail(string path, int size)
    {
        IShellItemImageFactory factory;
        Guid guid = new Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b");

        SHCreateItemFromParsingName(path, IntPtr.Zero, ref guid, out factory);

        SIZE s;
        s.cx = size;
        s.cy = size;

        IntPtr hBitmap;
        factory.GetImage(s, SIIGBF.ResizeToFit | SIIGBF.BiggerSizeOk, out hBitmap);

        try
        {
            BitmapSource source = Imaging.CreateBitmapSourceFromHBitmap(
                hBitmap,
                IntPtr.Zero,
                Int32Rect.Empty,
                BitmapSizeOptions.FromEmptyOptions()
            );
            source.Freeze();
            return source;
        }
        finally
        {
            DeleteObject(hBitmap);
        }
    }
}

public static class NativeIconInterop
{
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool DestroyIcon(IntPtr hIcon);
}

// window.external for the SVG preview page: the page calls OnZoom when its zoom
// changes (mouse wheel, or its own fit-width once the SVG has loaded) so the
// WPF slider can follow. isFit = true for fit-width, false for a manual zoom.
[ComVisible(true)]
public class SvgScriptBridge
{
    public event Action<double, bool> ZoomChanged;
    public void OnZoom(double zoom, bool isFit)
    {
        var handler = ZoomChanged;
        if (handler != null) { handler(zoom, isFit); }
    }
}

// One row of tiles in the virtualized list. Must be a real CLR type:
// WPF bindings cannot read properties of a PowerShell [pscustomobject].
public class ThumbnailRow
{
    private readonly ObservableCollection<object> _tiles = new ObservableCollection<object>();
    public ObservableCollection<object> Tiles { get { return _tiles; } }
}

public class ThumbnailTileModel : INotifyPropertyChanged
{
    private string _name;
    private string _path;
    private string _typeLabel;
    private object _thumbnail;
    private bool _thumbnailLoaded;
    private bool _isSelected;

    public string Name { get { return _name; } set { if (_name != value) { _name = value; OnPropertyChanged(); } } }
    public string Path { get { return _path; } set { if (_path != value) { _path = value; OnPropertyChanged(); } } }
    public string TypeLabel { get { return _typeLabel; } set { if (_typeLabel != value) { _typeLabel = value; OnPropertyChanged(); } } }
    public object Thumbnail { get { return _thumbnail; } set { if (!Object.ReferenceEquals(_thumbnail, value)) { _thumbnail = value; OnPropertyChanged(); } } }
    public bool ThumbnailLoaded { get { return _thumbnailLoaded; } set { if (_thumbnailLoaded != value) { _thumbnailLoaded = value; OnPropertyChanged(); } } }
    public bool IsSelected { get { return _isSelected; } set { if (_isSelected != value) { _isSelected = value; OnPropertyChanged(); } } }

    public event PropertyChangedEventHandler PropertyChanged;

    private void OnPropertyChanged([CallerMemberName] string propertyName = null)
    {
        var handler = PropertyChanged;
        if (handler != null)
        {
            handler(this, new PropertyChangedEventArgs(propertyName));
        }
    }
}
"@

if (-not ('ShellThumbInterop' -as [type]) -or -not ('NativeIconInterop' -as [type]) -or -not ('ThumbnailTileModel' -as [type]) -or -not ('ThumbnailRow' -as [type]) -or -not ('SvgScriptBridge' -as [type])) {
    $typeRefs = @('PresentationCore', 'WindowsBase')
    $typeLoaded = $false
    try {
        $typeDir = Join-Path $env:LOCALAPPDATA 'WpfThumbnailViewer'
        $sha = [System.Security.Cryptography.SHA1]::Create()
        $typeKey = $script:TypeSource + '|' + $PSVersionTable.PSVersion + '|' + [Environment]::Version
        $typeHash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($typeKey))).Replace('-', '').Substring(0, 16)
        $sha.Dispose()
        $typeDll = Join-Path $typeDir ('WpfThumbnailViewer.Types.' + $typeHash + '.dll')

        if (-not (Test-Path -LiteralPath $typeDll -PathType Leaf)) {
            $null = [IO.Directory]::CreateDirectory($typeDir)
            Add-Type -TypeDefinition $script:TypeSource -ReferencedAssemblies $typeRefs -OutputAssembly $typeDll -OutputType Library
        }
        if (-not ('SvgScriptBridge' -as [type])) {
            Add-Type -LiteralPath $typeDll
        }
        $typeLoaded = ('SvgScriptBridge' -as [type]) -ne $null
    } catch {
        $typeLoaded = $false
    }

    if (-not $typeLoaded) {
        Add-Type -TypeDefinition $script:TypeSource -ReferencedAssemblies $typeRefs
    }
}


$script:CurrentItems = New-Object 'System.Collections.ObjectModel.ObservableCollection[ThumbnailTileModel]'

# ---------------------------------------------------------------------------
# Background thumbnail workers
#   UI thread enqueues @(generation, path, size) requests.
#   - "fast" STA workers decode with WIC: JPEG files, and SVG files that embed
#     a raster (data:image/...;base64). Milliseconds per file.
#   - One "shell" STA worker handles pure-vector SVGs (and anything WIC could
#     not decode) via IShellItemImageFactory. On some machines the SVG shell
#     provider takes 10+ seconds per file, so it must never run on the UI thread
#     and must not hold up the fast workers.
#   Workers enqueue @(generation, path, bitmap, status) results; a short UI timer
#   drains them onto the tile models.
# ---------------------------------------------------------------------------
$script:ThumbRequests = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
$script:ShellRequests = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
$script:ThumbResults = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
$script:ThumbShared = [hashtable]::Synchronized(@{
    Gen = 0
    Stop = $false
    Done = [hashtable]::Synchronized(@{})
    DiskCacheDir = (Join-Path $env:LOCALAPPDATA 'WpfThumbnailViewer\ThumbCache')
})
$script:ThumbWorkers = New-Object 'System.Collections.Generic.List[object]'
$script:ItemsByPath = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([StringComparer]::OrdinalIgnoreCase)
$script:PlaceholderCache = New-Object 'System.Collections.Generic.Dictionary[string, object]'
$script:CurrentColumnCount = 0
# Assume a 150% display until the real DPI is known (avoids a second decode pass at startup).
$script:DpiScale = 1.5

$script:ThumbWorkerScript = {
    param($Requests, $Results, $Shared, $WorkerMode)

    # Never keep the process alive after the window closes (the Shell provider can block for seconds).
    [System.Threading.Thread]::CurrentThread.IsBackground = $true

    function Decode-Bitmap {
        param([System.IO.Stream]$Stream, [int]$Size)

        # Header only, to bound the longer side to $Size.
        $frame = [System.Windows.Media.Imaging.BitmapFrame]::Create($Stream, [System.Windows.Media.Imaging.BitmapCreateOptions]::DelayCreation -bor [System.Windows.Media.Imaging.BitmapCreateOptions]::IgnoreColorProfile, [System.Windows.Media.Imaging.BitmapCacheOption]::None)
        $pw = $frame.PixelWidth
        $ph = $frame.PixelHeight
        $null = $Stream.Seek(0, [System.IO.SeekOrigin]::Begin)

        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.CreateOptions = [System.Windows.Media.Imaging.BitmapCreateOptions]::IgnoreColorProfile
        $bi.StreamSource = $Stream
        if ($pw -ge $ph) {
            if ($pw -gt $Size) { $bi.DecodePixelWidth = $Size }
        } else {
            if ($ph -gt $Size) { $bi.DecodePixelHeight = $Size }
        }
        $bi.EndInit()
        $bi.Freeze()
        return $bi
    }

    $embeddedRx = New-Object System.Text.RegularExpressions.Regex('data:image/(?:png|jpe?g|gif|bmp);base64,([A-Za-z0-9+/=\s]+)', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

    while (-not $Shared.Stop) {
        $req = $null
        if (-not $Requests.TryDequeue([ref]$req)) {
            [System.Threading.Thread]::Sleep(15)
            continue
        }

        $gen = [int]$req[0]
        $path = [string]$req[1]
        $size = [int]$req[2]
        if ($gen -ne $Shared.Gen) { continue }
        # Already decoded at least this big (for an older generation)? Skip.
        if ($Shared.Done.ContainsKey($path) -and [int]$Shared.Done[$path] -ge [int]($size * 0.9)) { continue }

        $bmp = $null
        $status = 'failed'
        $ext = [System.IO.Path]::GetExtension($path).ToLowerInvariant()

        if ($WorkerMode -eq 'shell') {
            # Shell renders are slow (seconds) and Windows doesn't cache them for us,
            # so keep our own PNG cache keyed by path + last-write time + length.
            $shellSize = [Math]::Max(256, $size)
            $cacheFile = $null
            try {
                $fi = New-Object System.IO.FileInfo $path
                $keyText = $path.ToLowerInvariant() + '|' + $fi.LastWriteTimeUtc.Ticks + '|' + $fi.Length + '|' + $shellSize
                $sha = [System.Security.Cryptography.SHA1]::Create()
                $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($keyText))).Replace('-', '')
                $sha.Dispose()
                $cacheFile = [System.IO.Path]::Combine($Shared.DiskCacheDir, $hash + '.png')

                if ([System.IO.File]::Exists($cacheFile)) {
                    $cfs = [System.IO.File]::OpenRead($cacheFile)
                    try { $bmp = Decode-Bitmap -Stream $cfs -Size $shellSize } finally { $cfs.Dispose() }
                }
            } catch {
                $bmp = $null
            }

            if (-not $bmp) {
                try { $bmp = [ShellThumbInterop]::GetThumbnail($path, $shellSize) } catch { $bmp = $null }
                if ($bmp -and $cacheFile) {
                    try {
                        $null = [System.IO.Directory]::CreateDirectory($Shared.DiskCacheDir)
                        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
                        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
                        $tmp = $cacheFile + '.tmp'
                        $ofs = [System.IO.File]::Create($tmp)
                        try { $enc.Save($ofs) } finally { $ofs.Dispose() }
                        if ([System.IO.File]::Exists($cacheFile)) { [System.IO.File]::Delete($tmp) } else { [System.IO.File]::Move($tmp, $cacheFile) }
                    } catch {
                    }
                }
            }
            if ($bmp) { $status = 'ok' }
        } elseif ($ext -eq '.jpg' -or $ext -eq '.jpeg') {
            $fs = $null
            try {
                $fs = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                $bmp = Decode-Bitmap -Stream $fs -Size $size
                $status = 'ok'
            } catch {
                $bmp = $null
                $status = 'needShell'
            } finally {
                if ($fs) { $fs.Dispose() }
            }
        } elseif ($ext -eq '.svg') {
            $status = 'needShell'
            try {
                $text = [System.IO.File]::ReadAllText($path)
                $m = $embeddedRx.Match($text)
                if ($m.Success) {
                    $bytes = [Convert]::FromBase64String($m.Groups[1].Value)
                    $ms = New-Object System.IO.MemoryStream (, $bytes)
                    try {
                        $bmp = Decode-Bitmap -Stream $ms -Size $size
                        $status = 'ok'
                    } finally {
                        $ms.Dispose()
                    }
                }
            } catch {
                $bmp = $null
                $status = 'needShell'
            }
        } else {
            $status = 'needShell'
        }

        $Results.Enqueue(@($gen, $path, $bmp, $status))
        if ($bmp) { $Shared.Done[$path] = [Math]::Max($bmp.PixelWidth, $bmp.PixelHeight) }
    }
}

$script:ThumbPool = $null

function New-ThumbnailWorker {
    param(
        [System.Collections.Concurrent.ConcurrentQueue[object]]$Queue,
        [string]$Mode
    )

    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.RunspacePool = $script:ThumbPool
    $null = $ps.AddScript($script:ThumbWorkerScript.ToString()).AddArgument($Queue).AddArgument($script:ThumbResults).AddArgument($script:ThumbShared).AddArgument($Mode)
    $handle = $ps.BeginInvoke()

    $script:ThumbWorkers.Add([pscustomobject]@{ PS = $ps; Handle = $handle; Mode = $Mode })
}

function Start-ThumbnailWorkers {
    if ($script:ThumbWorkers.Count -gt 0) { return }

    $fastCount = [Math]::Max(2, [Math]::Min(4, [Environment]::ProcessorCount - 1))
    # Two shell workers: each vector SVG can take several seconds the first time.
    $shellCount = 2

    # One pool (opens one runspace up front, the rest on pool threads) is far
    # cheaper on the UI thread than opening a runspace per worker.
    $script:ThumbPool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $fastCount + $shellCount)
    $script:ThumbPool.ApartmentState = [System.Threading.ApartmentState]::STA
    $script:ThumbPool.Open()

    for ($i = 0; $i -lt $fastCount; $i++) {
        New-ThumbnailWorker -Queue $script:ThumbRequests -Mode 'fast'
    }
    for ($i = 0; $i -lt $shellCount; $i++) {
        New-ThumbnailWorker -Queue $script:ShellRequests -Mode 'shell'
    }
}

function Stop-ThumbnailWorkers {
    $script:ThumbShared.Stop = $true
    $allDone = $true
    foreach ($w in $script:ThumbWorkers) {
        # Never block window close for long: a shell worker may be stuck inside a
        # slow thumbnail provider. Worker threads are background threads, so the
        # process can still exit.
        $done = $false
        try { $done = $w.Handle.AsyncWaitHandle.WaitOne(50) } catch { }
        if ($done) {
            try { $w.PS.Dispose() } catch { }
        } else {
            $allDone = $false
        }
    }
    if ($allDone -and $script:ThumbPool) {
        try { $script:ThumbPool.Dispose() } catch { }
    }
    $script:ThumbWorkers.Clear()
}

function Get-RequiredThumbPixels {
    return [int][Math]::Ceiling([double]$SldThumbZoom.Value * [Math]::Max(1.0, $script:DpiScale))
}

function Reset-ThumbnailQueue {
    $script:ThumbShared.Gen = [int]$script:ThumbShared.Gen + 1
    $script:ThumbQueuedPaths.Clear()
    $tmp = $null
    while ($script:ThumbRequests.TryDequeue([ref]$tmp)) { }
    while ($script:ShellRequests.TryDequeue([ref]$tmp)) { }
}

function Save-ViewerSettings {
    try {
        if (-not $TxtFolderPath -or -not $SldThumbZoom -or -not $SldPreviewZoom -or -not $ChkFitWidth -or -not $Window) {
            return
        }

        $windowState = [string]$Window.WindowState
        if ($windowState -eq 'Minimized') {
            $windowState = 'Normal'
        }

        $bounds = $Window.RestoreBounds
        if ($Window.WindowState -eq [Windows.WindowState]::Normal) {
            $windowLeft = [double]$Window.Left
            $windowTop = [double]$Window.Top
            $windowWidth = [double]$Window.Width
            $windowHeight = [double]$Window.Height
        } else {
            $windowLeft = [double]$bounds.Left
            $windowTop = [double]$bounds.Top
            $windowWidth = [double]$bounds.Width
            $windowHeight = [double]$bounds.Height
        }

        $settings = [ordered]@{
            FolderPath = [string]$TxtFolderPath.Text
            ThumbnailZoom = [double]$SldThumbZoom.Value
            PreviewZoom = [double]$SldPreviewZoom.Value
            FitWidth = [bool]$ChkFitWidth.IsChecked
            SelectedFilePath = if ($script:SelectedItem) { [string]$script:SelectedItem.Path } else { '' }
            WindowLeft = $windowLeft
            WindowTop = $windowTop
            WindowWidth = $windowWidth
            WindowHeight = $windowHeight
            WindowState = $windowState
        }

        $json = $settings | ConvertTo-Json -Depth 4
        [IO.File]::WriteAllText($script:SettingsPath, $json, [Text.Encoding]::UTF8)
    } catch {
    }
}

function Queue-SaveViewerSettings {
    if ($script:IsRestoringSettings) {
        return
    }

    if (-not $script:PersistTimer) {
        Save-ViewerSettings
        return
    }

    if ($script:PersistTimer.IsEnabled) {
        $script:PersistTimer.Stop()
    }
    $script:PersistTimer.Start()
}

function Get-SettingsNumber {
    param(
        [object]$Value,
        [double]$Fallback
    )

    try {
        if ($null -eq $Value) { return $Fallback }
        return [double]$Value
    } catch {
        return $Fallback
    }
}

function Try-GetSettingsNumber {
    param([object]$Value)

    try {
        if ($null -eq $Value) { return $null }
        return [double]$Value
    } catch {
        return $null
    }
}

function Apply-WindowSettings {
    param([object]$Settings)

    if (-not $Window -or -not $Settings) { return }

    $left = Try-GetSettingsNumber -Value $Settings.WindowLeft
    $top = Try-GetSettingsNumber -Value $Settings.WindowTop
    $width = Try-GetSettingsNumber -Value $Settings.WindowWidth
    $height = Try-GetSettingsNumber -Value $Settings.WindowHeight

    if ($left -eq $null -or $top -eq $null -or $width -eq $null -or $height -eq $null) {
        return
    }

    $virtualLeft = [double][System.Windows.SystemParameters]::VirtualScreenLeft
    $virtualTop = [double][System.Windows.SystemParameters]::VirtualScreenTop
    $virtualWidth = [double][System.Windows.SystemParameters]::VirtualScreenWidth
    $virtualHeight = [double][System.Windows.SystemParameters]::VirtualScreenHeight

    $safeWidth = [Math]::Max([double]$Window.MinWidth, [Math]::Min($width, $virtualWidth))
    $safeHeight = [Math]::Max([double]$Window.MinHeight, [Math]::Min($height, $virtualHeight))

    $maxLeft = $virtualLeft + [Math]::Max(0, $virtualWidth - $safeWidth)
    $maxTop = $virtualTop + [Math]::Max(0, $virtualHeight - $safeHeight)

    $safeLeft = [Math]::Max($virtualLeft, [Math]::Min($left, $maxLeft))
    $safeTop = [Math]::Max($virtualTop, [Math]::Min($top, $maxTop))

    $Window.WindowStartupLocation = [Windows.WindowStartupLocation]::Manual
    $Window.WindowState = [Windows.WindowState]::Normal
    $Window.Width = $safeWidth
    $Window.Height = $safeHeight
    $Window.Left = $safeLeft
    $Window.Top = $safeTop

    $savedState = [string]$Settings.WindowState
    if ($savedState -eq 'Maximized') {
        $Window.WindowState = [Windows.WindowState]::Maximized
    }
}

function Restore-ViewerSettings {
    if (-not (Test-Path -LiteralPath $script:SettingsPath -PathType Leaf)) {
        return
    }

    try {
        $json = Get-Content -LiteralPath $script:SettingsPath -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($json)) {
            return
        }

        $settings = $json | ConvertFrom-Json -ErrorAction Stop

        $script:IsRestoringSettings = $true
        try {
            Apply-WindowSettings -Settings $settings

            if ($settings.PreviewZoom -ne $null) {
                $preview = Get-SettingsNumber -Value $settings.PreviewZoom -Fallback $SldPreviewZoom.Value
                $preview = [Math]::Max([double]$SldPreviewZoom.Minimum, [Math]::Min([double]$SldPreviewZoom.Maximum, $preview))
                $SldPreviewZoom.Value = $preview
            }

            # After PreviewZoom, so restoring the zoom doesn't uncheck it again.
            if ($settings.PSObject.Properties['FitWidth'] -and $settings.FitWidth -ne $null) {
                $ChkFitWidth.IsChecked = [bool]$settings.FitWidth
            }

            if ($settings.ThumbnailZoom -ne $null) {
                $thumb = Get-SettingsNumber -Value $settings.ThumbnailZoom -Fallback $SldThumbZoom.Value
                $thumb = [Math]::Max([double]$SldThumbZoom.Minimum, [Math]::Min([double]$SldThumbZoom.Maximum, $thumb))
                $SldThumbZoom.Value = $thumb
            }

            $savedFolder = [string]$settings.FolderPath
            $savedSelected = [string]$settings.SelectedFilePath

            if (-not [string]::IsNullOrWhiteSpace($savedFolder) -and (Test-Path -LiteralPath $savedFolder -PathType Container)) {
                Import-ViewerFolder -FolderPath $savedFolder -PreferredSelectedPath $savedSelected
            } elseif (-not [string]::IsNullOrWhiteSpace($savedFolder)) {
                $TxtFolderPath.Text = $savedFolder
            }
        } finally {
            $script:IsRestoringSettings = $false
        }
    } catch {
        $script:IsRestoringSettings = $false
        Write-Warning ('Restore-ViewerSettings failed: ' + $_.Exception.Message)
    }
}

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="WPF Thumbnail Viewer (JPEG + SVG)"
        Height="860" Width="1400"
        MinHeight="620" MinWidth="980"
        Background="#1F2430"
        Foreground="#ECEFF4"
        FontFamily="Segoe UI"
        AllowDrop="True"
        WindowStartupLocation="CenterScreen">
    <Grid Margin="10">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto" />
            <RowDefinition Height="*" />
        </Grid.RowDefinitions>

        <Border Grid.Row="0" Background="#2B3245" CornerRadius="8" Padding="10" Margin="0,0,0,10">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto" />
                    <ColumnDefinition Width="10" />
                    <ColumnDefinition Width="*" />
                    <ColumnDefinition Width="10" />
                    <ColumnDefinition Width="Auto" />
                    <ColumnDefinition Width="8" />
                    <ColumnDefinition Width="110" />
                    <ColumnDefinition Width="14" />
                    <ColumnDefinition Width="Auto" />
                    <ColumnDefinition Width="8" />
                    <ColumnDefinition Width="140" />
                    <ColumnDefinition Width="6" />
                    <ColumnDefinition Width="46" />
                    <ColumnDefinition Width="10" />
                    <ColumnDefinition Width="Auto" />
                </Grid.ColumnDefinitions>

                <Button Name="BtnBrowseFolder" Grid.Column="0" Content="Browse Folder" Padding="12,7" />
                <TextBox Name="TxtFolderPath" Grid.Column="2" MinHeight="33" VerticalContentAlignment="Center"/>

                <TextBlock Grid.Column="4" VerticalAlignment="Center" Text="Thumb" FontWeight="SemiBold" />
                <Slider Name="SldThumbZoom" Grid.Column="6" Minimum="48" Maximum="220" Value="96" TickFrequency="8" IsSnapToTickEnabled="True" VerticalAlignment="Center" />

                <TextBlock Grid.Column="8" VerticalAlignment="Center" Text="Preview" FontWeight="SemiBold" />
                <Slider Name="SldPreviewZoom" Grid.Column="10" Minimum="0.05" Maximum="8.00" Value="1.0" SmallChange="0.05" LargeChange="0.25" VerticalAlignment="Center" ToolTip="Preview zoom (1.0 = 100% actual size). Mouse wheel over the preview also zooms." />
                <TextBlock Name="TxtPreviewZoomPct" Grid.Column="12" VerticalAlignment="Center" Text="100%" TextAlignment="Right" />
                <CheckBox Name="ChkFitWidth" Grid.Column="14" VerticalAlignment="Center" Content="Fit width" Foreground="#ECEFF4" ToolTip="Fit each newly selected file to the preview width" />
            </Grid>
        </Border>

        <Grid Grid.Row="1">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="420" />
                <ColumnDefinition Width="10" />
                <ColumnDefinition Width="*" />
            </Grid.ColumnDefinitions>

            <Border Grid.Column="0" Background="#262D3E" CornerRadius="8" Padding="6">
                <DockPanel>
                    <TextBlock DockPanel.Dock="Top" Name="TxtThumbCount" Text="No folder selected." Margin="6" FontWeight="SemiBold" />
                    <ListBox Name="LstFiles"
                             BorderThickness="0"
                             Background="Transparent"
                             SelectionMode="Single"
                             ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                             ScrollViewer.VerticalScrollBarVisibility="Auto"
                             ScrollViewer.CanContentScroll="True"
                             VirtualizingPanel.IsVirtualizing="True"
                             VirtualizingPanel.VirtualizationMode="Recycling">
                        <ListBox.ItemsPanel>
                            <ItemsPanelTemplate>
                                <VirtualizingStackPanel Orientation="Vertical" />
                            </ItemsPanelTemplate>
                        </ListBox.ItemsPanel>
                        <ListBox.ItemTemplate>
                            <DataTemplate>
                                <ItemsControl ItemsSource="{Binding Tiles}">
                                    <ItemsControl.ItemsPanel>
                                        <ItemsPanelTemplate>
                                            <StackPanel Orientation="Horizontal" />
                                        </ItemsPanelTemplate>
                                    </ItemsControl.ItemsPanel>
                                    <ItemsControl.ItemTemplate>
                                        <DataTemplate>
                                            <Border Margin="5" Padding="4" CornerRadius="4">
                                                <Border.Style>
                                                    <Style TargetType="Border">
                                                        <Setter Property="Background" Value="#313A50" />
                                                        <Setter Property="BorderBrush" Value="#313A50" />
                                                        <Setter Property="BorderThickness" Value="1" />
                                                        <Style.Triggers>
                                                            <DataTrigger Binding="{Binding IsSelected}" Value="True">
                                                                <Setter Property="Background" Value="#3B4F7A" />
                                                                <Setter Property="BorderBrush" Value="#9CC3FF" />
                                                                <Setter Property="BorderThickness" Value="2" />
                                                            </DataTrigger>
                                                        </Style.Triggers>
                                                    </Style>
                                                </Border.Style>
                                                <StackPanel Width="{Binding ElementName=SldThumbZoom, Path=Value}" MinWidth="110">
                                                    <Border Background="#1F2430" CornerRadius="3" HorizontalAlignment="Center">
                                                        <Image Source="{Binding Thumbnail}" Width="{Binding ElementName=SldThumbZoom, Path=Value}" Height="{Binding ElementName=SldThumbZoom, Path=Value}" Stretch="Uniform" />
                                                    </Border>
                                                    <TextBlock Text="{Binding Name}" Margin="0,5,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Path}" FontSize="12" />
                                                    <TextBlock Text="{Binding TypeLabel}" Foreground="#B8C1D9" FontSize="11" />
                                                </StackPanel>
                                            </Border>
                                        </DataTemplate>
                                    </ItemsControl.ItemTemplate>
                                </ItemsControl>
                            </DataTemplate>
                        </ListBox.ItemTemplate>
                    </ListBox>
                </DockPanel>
            </Border>

            <Grid Grid.Column="2">
                <Grid.RowDefinitions>
                    <RowDefinition Height="*" />
                    <RowDefinition Height="220" />
                </Grid.RowDefinitions>

                <Border Grid.Row="0" Background="#1A202E" CornerRadius="8" Padding="6">
                    <Grid>
                        <ScrollViewer Name="ImgScroller" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" Cursor="Hand" ToolTip="Drag to pan, mouse wheel to zoom" ToolTipService.InitialShowDelay="1500">
                            <Viewbox Stretch="None">
                                <Image Name="ImgPreview" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality">
                                    <Image.LayoutTransform>
                                        <ScaleTransform ScaleX="1" ScaleY="1" />
                                    </Image.LayoutTransform>
                                </Image>
                            </Viewbox>
                        </ScrollViewer>
                        <WebBrowser Name="BrowserPreview" Visibility="Collapsed" />
                    </Grid>
                </Border>

                <Border Grid.Row="1" Margin="0,10,0,0" Background="#262D3E" CornerRadius="8" Padding="8">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto" />
                            <RowDefinition Height="*" />
                            <RowDefinition Height="Auto" />
                            <RowDefinition Height="*" />
                        </Grid.RowDefinitions>
                        <TextBlock Name="TxtMetadataHeader" Grid.Row="0" Text="Metadata" FontWeight="SemiBold" Margin="0,0,0,4" FontSize="12" />
                        <TextBox Name="TxtMetadata" Grid.Row="1" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" Background="#1A202E" Foreground="#ECEFF4" BorderThickness="0" Padding="6" FontSize="14" Margin="0,0,0,6" />
                        <TextBlock Name="TxtCommentHeader" Grid.Row="2" Text="Comment" FontWeight="SemiBold" Margin="0,0,0,4" FontSize="12" />
                        <TextBox Name="TxtComment" Grid.Row="3" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" Background="#1A202E" Foreground="#ECEFF4" BorderThickness="0" Padding="6" FontSize="14" />
                    </Grid>
                </Border>
            </Grid>
        </Grid>
    </Grid>
</Window>
"@

function New-PlaceholderThumbnail {
    param(
        [string]$Label,
        [int]$Size
    )

    $size = [Math]::Max(32, $Size)
    $visual = New-Object Windows.Media.DrawingVisual
    $dc = $visual.RenderOpen()

    $bg = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb(49, 58, 80))
    $fg = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb(236, 239, 244))
    $pen = New-Object Windows.Media.Pen ([Windows.Media.Brushes]::SlateGray), 1

    $dc.DrawRoundedRectangle($bg, $pen, (New-Object Windows.Rect(0, 0, $size, $size)), 4, 4)

    $formatted = New-Object Windows.Media.FormattedText(
        $Label,
        [System.Globalization.CultureInfo]::InvariantCulture,
        [Windows.FlowDirection]::LeftToRight,
        (New-Object Windows.Media.Typeface('Segoe UI Semibold')),
        [Math]::Max(12, [int]($size / 4)),
        $fg,
        1.0
    )

    $x = ($size - $formatted.Width) / 2
    $y = ($size - $formatted.Height) / 2
    $dc.DrawText($formatted, (New-Object Windows.Point($x, $y)))
    $dc.Close()

    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap($size, $size, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($visual)
    $bmp.Freeze()
    return $bmp
}

function Get-FileThumbnail {
    param(
        [string]$Path,
        [int]$Size
    )

    try {
        $thumb = [ShellThumbInterop]::GetThumbnail($Path, $Size)
        if ($thumb) { return $thumb }
    } catch {
    }

    $icon = Get-FileIconThumbnail -Path $Path -Size $Size
    if ($icon) { return $icon }

    $ext = [IO.Path]::GetExtension($Path).TrimStart('.').ToUpperInvariant()
    if ([string]::IsNullOrWhiteSpace($ext)) { $ext = 'FILE' }
    if ($ext.Length -gt 4) { $ext = $ext.Substring(0, 4) }
    return New-PlaceholderThumbnail -Label $ext -Size $Size
}

function Get-FileIconThumbnail {
    param(
        [string]$Path,
        [int]$Size
    )

    try {
        $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($Path)
        if (-not $icon) { return $null }

        $hIcon = $icon.Handle
        if ($hIcon -eq [IntPtr]::Zero) {
            $icon.Dispose()
            return $null
        }

        $bmp = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon(
            $hIcon,
            [System.Windows.Int32Rect]::Empty,
            [System.Windows.Media.Imaging.BitmapSizeOptions]::FromWidthAndHeight($Size, $Size)
        )
        $bmp.Freeze()

        [NativeIconInterop]::DestroyIcon($hIcon) | Out-Null
        $icon.Dispose()
        return $bmp
    } catch {
        return $null
    }
}

function Get-CachedPlaceholder {
    param([string]$Label)

    if (-not $script:PlaceholderCache.ContainsKey($Label)) {
        $script:PlaceholderCache[$Label] = New-PlaceholderThumbnail -Label $Label -Size 64
    }
    return $script:PlaceholderCache[$Label]
}

function Add-ThumbnailLoadRequest {
    param([ThumbnailTileModel]$Item)

    if (-not $Item -or $Item.ThumbnailLoaded) { return }
    if ([string]::IsNullOrWhiteSpace($Item.Path)) { return }

    $required = Get-RequiredThumbPixels

    # Serve from cache when a big-enough bitmap already exists (instant on zoom-out / re-import).
    if ($script:ThumbCache.ContainsKey($Item.Path)) {
        $cached = $script:ThumbCache[$Item.Path]
        if ([Math]::Max($cached.PixelWidth, $cached.PixelHeight) -ge [int]($required * 0.9)) {
            $Item.Thumbnail = $cached
            $Item.ThumbnailLoaded = $true
            return
        }
    }

    if ($script:ThumbQueuedPaths.Add($Item.Path)) {
        # Fast workers try WIC first (JPEG, or SVG with an embedded raster) and
        # report 'needShell' when the slow Shell provider is required.
        $script:ThumbRequests.Enqueue(@([int]$script:ThumbShared.Gen, $Item.Path, $required))
        Start-ThumbnailWorkers
    }

    if ($script:ThumbLoaderTimer -and -not $script:ThumbLoaderTimer.IsEnabled) {
        $script:ThumbLoaderTimer.Start()
    }
}

function Find-VisualChild {
    param(
        [System.Windows.DependencyObject]$Parent,
        [Type]$ChildType
    )

    if (-not $Parent) { return $null }

    $count = [Windows.Media.VisualTreeHelper]::GetChildrenCount($Parent)
    for ($i = 0; $i -lt $count; $i++) {
        $child = [Windows.Media.VisualTreeHelper]::GetChild($Parent, $i)
        if ($ChildType.IsAssignableFrom($child.GetType())) {
            return $child
        }
        $found = Find-VisualChild -Parent $child -ChildType $ChildType
        if ($found) { return $found }
    }

    return $null
}

function Update-VisibleThumbnails {
    if (-not $LstFiles.ItemsSource -or $LstFiles.Items.Count -eq 0) { return }

    $startRow = 0
    $endRow = [Math]::Min($script:CurrentRows.Count - 1, 15)

    # With CanContentScroll=True the offsets are in rows. Load the visible rows
    # first, then prefetch one extra screen below and a couple of rows above.
    $sv = $script:ThumbListScrollViewer
    if ($sv -and $sv.ViewportHeight -gt 0) {
        $offset = [double]$sv.VerticalOffset
        $viewport = [double]$sv.ViewportHeight
        $startRow = [Math]::Max(0, [int][Math]::Floor($offset) - 2)
        $endRow = [Math]::Min($script:CurrentRows.Count - 1, [int][Math]::Ceiling($offset + (2 * $viewport)) + 2)
    }

    for ($rowIndex = $startRow; $rowIndex -le $endRow; $rowIndex++) {
        foreach ($item in $script:CurrentRows[$rowIndex].Tiles) {
            if (-not $item.ThumbnailLoaded) {
                Add-ThumbnailLoadRequest -Item $item
            }
        }
    }
}

function Update-ThumbnailSize {
    # Called after the Thumb slider settles: keep current bitmaps on screen
    # (they are scaled by the binding), re-request only those that are too small.
    Reset-ThumbnailQueue

    $required = Get-RequiredThumbPixels
    foreach ($item in $script:CurrentItems) {
        if (-not $item.ThumbnailLoaded) { continue }
        $src = $item.Thumbnail -as [System.Windows.Media.Imaging.BitmapSource]
        if (-not $src -or [Math]::Max($src.PixelWidth, $src.PixelHeight) -lt [int]($required * 0.9)) {
            if ($script:ThumbCache.ContainsKey($item.Path)) {
                $c = $script:ThumbCache[$item.Path]
                if ([Math]::Max($c.PixelWidth, $c.PixelHeight) -ge [int]($required * 0.9)) { continue }
            }
            $item.ThumbnailLoaded = $false
        }
    }

    Update-ThumbnailRows
    Update-VisibleThumbnails
}

function Get-ThumbnailColumnCount {
    # Must match the tile template: StackPanel max(110, zoom) + padding 8 + border 4 + margin 10.
    $tileWidth = [int][Math]::Ceiling([Math]::Max(110.0, [double]$SldThumbZoom.Value) + 24)
    $usableWidth = [Math]::Max($tileWidth, [int]($LstFiles.ActualWidth - 22))
    return [Math]::Max(1, [int][Math]::Floor($usableWidth / $tileWidth))
}

function Update-ThumbnailRows {
    param([switch]$Force)

    $columns = Get-ThumbnailColumnCount
    if (-not $Force -and $columns -eq $script:CurrentColumnCount -and $script:CurrentRows.Count -gt 0) {
        return
    }
    $script:CurrentColumnCount = $columns

    $script:CurrentRows.Clear()

    if ($script:CurrentItems.Count -eq 0) { return }

    for ($start = 0; $start -lt $script:CurrentItems.Count; $start += $columns) {
        $row = New-Object ThumbnailRow
        $end = [Math]::Min($script:CurrentItems.Count - 1, $start + $columns - 1)
        for ($i = $start; $i -le $end; $i++) {
            $row.Tiles.Add($script:CurrentItems[$i])
        }

        $script:CurrentRows.Add($row)
    }
}

function Get-ThumbnailItemFromSource {
    param([object]$OriginalSource)

    $dep = [System.Windows.DependencyObject]$OriginalSource
    while ($dep) {
        if ($dep -is [System.Windows.FrameworkElement]) {
            $ctx = $dep.DataContext
            if ($ctx -is [ThumbnailTileModel]) {
                return $ctx
            }
        }

        try {
            $dep = [Windows.Media.VisualTreeHelper]::GetParent($dep)
        } catch {
            $dep = $null
        }
    }

    return $null
}

function Convert-ExifBytesToText {
    param([byte[]]$Bytes)

    if (-not $Bytes -or $Bytes.Length -eq 0) { return '' }

    $asciiPrefix = [System.Text.Encoding]::ASCII.GetString($Bytes, 0, [Math]::Min(8, $Bytes.Length))

    if ($asciiPrefix.StartsWith('ASCII')) {
        return [System.Text.Encoding]::ASCII.GetString($Bytes, 8, $Bytes.Length - 8).Trim([char]0, ' ')
    }

    if ($asciiPrefix.StartsWith('UNICODE')) {
        return [System.Text.Encoding]::Unicode.GetString($Bytes, 8, $Bytes.Length - 8).Trim([char]0, ' ')
    }

    try {
        $u = [System.Text.Encoding]::Unicode.GetString($Bytes).Trim([char]0, ' ')
        if ($u -match '[A-Za-z0-9]') { return $u }
    } catch {
    }

    try {
        return [System.Text.Encoding]::UTF8.GetString($Bytes).Trim([char]0, ' ')
    } catch {
        return ''
    }
}

function Get-JpegComComments {
    param([string]$Path)

    $comments = New-Object 'System.Collections.Generic.List[string]'

    $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    $br = New-Object IO.BinaryReader($fs)

    try {
        if ($br.ReadByte() -ne 0xFF -or $br.ReadByte() -ne 0xD8) {
            return @()
        }

        while ($fs.Position -lt $fs.Length) {
            $b = $br.ReadByte()
            if ($b -ne 0xFF) { continue }

            do {
                $marker = $br.ReadByte()
            } while ($marker -eq 0xFF)

            if ($marker -eq 0xD9 -or $marker -eq 0xDA) {
                break
            }

            $lenHi = $br.ReadByte()
            $lenLo = $br.ReadByte()
            $segLength = ($lenHi -shl 8) -bor $lenLo
            if ($segLength -lt 2) { break }

            $payloadLen = $segLength - 2
            $payload = $br.ReadBytes($payloadLen)

            if ($marker -eq 0xFE -and $payloadLen -gt 0) {
                $text = ''
                try {
                    $text = [System.Text.Encoding]::UTF8.GetString($payload).Trim([char]0, ' ', "`r", "`n", "`t")
                } catch {
                }
                if ([string]::IsNullOrWhiteSpace($text)) {
                    try {
                        $text = [System.Text.Encoding]::ASCII.GetString($payload).Trim([char]0, ' ', "`r", "`n", "`t")
                    } catch {
                    }
                }
                if (-not [string]::IsNullOrWhiteSpace($text)) {
                    $comments.Add($text)
                }
            }
        }
    } finally {
        $br.Close()
        $fs.Close()
    }

    return $comments.ToArray()
}

function Get-JpegInfo {
    # One pass: GDI+ header-only load (no full decode / validation) + one COM scan.
    param([string]$Path)

    $meta = New-Object 'System.Collections.Generic.List[string]'
    $comment = New-Object 'System.Collections.Generic.List[string]'

    $fs = $null
    $img = $null
    try {
        $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $meta.Add('File: ' + [IO.Path]::GetFileName($Path))
        $meta.Add('Size: ' + ('{0:N1} KB' -f ($fs.Length / 1KB)))

        $img = [System.Drawing.Image]::FromStream($fs, $false, $false)

        $meta.Add('Dimensions: ' + $img.Width + ' x ' + $img.Height)
        $meta.Add('DPI: ' + ('{0:N1}' -f [double]$img.HorizontalResolution))
        $meta.Add('')
        $meta.Add('EXIF / JPEG Text:')

        $ids = @($img.PropertyIdList)
        $textLines = New-Object 'System.Collections.Generic.List[string]'

        if ($ids -contains 0x9C9C) {
            $txt = [System.Text.Encoding]::Unicode.GetString($img.GetPropertyItem(0x9C9C).Value).Trim([char]0, ' ')
            if ($txt) { $textLines.Add('XPComment: ' + $txt) }
        }
        if ($ids -contains 0x9286) {
            $txt = Convert-ExifBytesToText -Bytes $img.GetPropertyItem(0x9286).Value
            if ($txt) { $textLines.Add('UserComment: ' + $txt) }
        }
        if ($ids -contains 0x010E) {
            $txt = Convert-ExifBytesToText -Bytes $img.GetPropertyItem(0x010E).Value
            if ($txt) { $textLines.Add('ImageDescription: ' + $txt) }
        }

        $img.Dispose(); $img = $null
        $fs.Dispose(); $fs = $null

        $comComments = @(Get-JpegComComments -Path $Path)
        for ($i = 0; $i -lt $comComments.Count; $i++) {
            $textLines.Add(('JPEG COM #{0}: {1}' -f ($i + 1), $comComments[$i]))
        }

        if ($textLines.Count -gt 0) {
            $meta.AddRange($textLines)
            $comment.AddRange($textLines)
        } else {
            $meta.Add('No EXIF/JPEG comment fields found.')
        }
    } catch {
        $meta.Add('Unable to parse JPEG metadata: ' + $_.Exception.Message)
        $comment.Add('Unable to parse JPEG comments: ' + $_.Exception.Message)
    } finally {
        if ($img) { $img.Dispose() }
        if ($fs) { $fs.Dispose() }
    }

    if ($comment.Count -eq 0) {
        $comment.Add('No JPEG comments found.')
    }

    return [pscustomobject]@{
        Metadata = ($meta -join [Environment]::NewLine)
        Comment = ($comment -join [Environment]::NewLine)
    }
}

function Get-SvgCommentText {
    param([string]$Path)

    $lines = New-Object 'System.Collections.Generic.List[string]'

    try {
        $fi = Get-Item -LiteralPath $Path -ErrorAction Stop
        $content = [IO.File]::ReadAllText($Path)

        $lines.Add('File: ' + $fi.Name)
        $lines.Add('Size: ' + ('{0:N1} KB' -f ($fi.Length / 1KB)))
        $lines.Add('')
        $lines.Add('SVG file loaded. See comment panel for XML comments.')

        $commentMatches = [regex]::Matches($content, '<!--(.*?)-->', [System.Text.RegularExpressions.RegexOptions]::Singleline)
        if ($commentMatches.Count -gt 0) {
            $max = [Math]::Min(12, $commentMatches.Count)
            for ($i = 0; $i -lt $max; $i++) {
                $c = [System.Text.RegularExpressions.Regex]::Replace($commentMatches[$i].Groups[1].Value, '\s+', ' ').Trim()
                if ($c) {
                    $lines.Add(('Comment #{0}: {1}' -f ($i + 1), $c))
                }
            }
            if ($commentMatches.Count -gt $max) {
                $lines.Add(('... plus {0} more SVG comments.' -f ($commentMatches.Count - $max)))
            }
        }

    } catch {
        $lines.Add('Unable to parse SVG comments: ' + $_.Exception.Message)
    }

    return ($lines -join [Environment]::NewLine)
}

function Get-SvgMetadataText {
    param([string]$Path)

    $lines = New-Object 'System.Collections.Generic.List[string]'

    try {
        $fi = Get-Item -LiteralPath $Path -ErrorAction Stop
        $content = [IO.File]::ReadAllText($Path)

        $lines.Add('File: ' + $fi.Name)
        $lines.Add('Size: ' + ('{0:N1} KB' -f ($fi.Length / 1KB)))

        $titleMatch = [regex]::Match($content, '<title[^>]*>(.*?)</title>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline)
        if ($titleMatch.Success) {
            $title = [System.Text.RegularExpressions.Regex]::Replace($titleMatch.Groups[1].Value, '\s+', ' ').Trim()
            if ($title) { $lines.Add('Title: ' + $title) }
        }

        $descMatch = [regex]::Match($content, '<desc[^>]*>(.*?)</desc>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline)
        if ($descMatch.Success) {
            $desc = [System.Text.RegularExpressions.Regex]::Replace($descMatch.Groups[1].Value, '\s+', ' ').Trim()
            if ($desc) { $lines.Add('Description: ' + $desc) }
        }

        $metadataMatch = [regex]::Match($content, '<metadata[^>]*>(.*?)</metadata>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline)
        if ($metadataMatch.Success) {
            $meta = [System.Text.RegularExpressions.Regex]::Replace($metadataMatch.Groups[1].Value, '\s+', ' ').Trim()
            if ($meta) {
                $metaShort = if ($meta.Length -gt 1500) { $meta.Substring(0, 1500) + ' ...' } else { $meta }
                $lines.Add('Metadata: ' + $metaShort)
            }
        }
    } catch {
        $lines.Add('Unable to parse SVG metadata: ' + $_.Exception.Message)
    }

    if ($lines.Count -le 2) {
        $lines.Add('No SVG metadata fields found.')
    }

    return ($lines -join [Environment]::NewLine)
}

function Get-SvgXmlCommentText {
    param([string]$Path)

    $lines = New-Object 'System.Collections.Generic.List[string]'

    try {
        $content = [IO.File]::ReadAllText($Path)
        $commentMatches = [regex]::Matches($content, '<!--(.*?)-->', [System.Text.RegularExpressions.RegexOptions]::Singleline)
        if ($commentMatches.Count -gt 0) {
            $max = [Math]::Min(12, $commentMatches.Count)
            for ($i = 0; $i -lt $max; $i++) {
                $c = [System.Text.RegularExpressions.Regex]::Replace($commentMatches[$i].Groups[1].Value, '\s+', ' ').Trim()
                if ($c) {
                    $lines.Add(('Comment #{0}: {1}' -f ($i + 1), $c))
                }
            }
            if ($commentMatches.Count -gt $max) {
                $lines.Add(('... plus {0} more SVG comments.' -f ($commentMatches.Count - $max)))
            }
        }
    } catch {
        $lines.Add('Unable to parse SVG comments: ' + $_.Exception.Message)
    }

    if ($lines.Count -eq 0) {
        $lines.Add('No SVG XML comments found.')
    }

    return ($lines -join [Environment]::NewLine)
}

function New-SvgPreviewHtml {
    param(
        [string]$SvgPath,
        [double]$ZoomFactor,
        [bool]$FitMode
    )

    $inv = [Globalization.CultureInfo]::InvariantCulture
    $uri = ([System.Uri]$SvgPath).AbsoluteUri
    $safeZoom = ([Math]::Max(0.05, [Math]::Min(8.0, $ZoomFactor))).ToString($inv)
    $hostDpi = ([Math]::Max(1.0, $script:DpiScale)).ToString($inv)
    $fitJs = if ($FitMode) { 'true' } else { 'false' }

    # zoom is in WPF units (1.0 = the SVG at its own size in WPF pixels, same as a JPEG).
    # The embedded IE engine may count physical pixels, so 'unit' converts WPF units
    # to CSS px. Zoom resizes the <img> itself (crisp vector re-render, real
    # scrollbars). Drag pans; the wheel zooms around the cursor. Changes are reported
    # to WPF through window.external.OnZoom(zoom, isFit) (SvgScriptBridge).
    return @"
<!doctype html>
<html>
<head>
<meta http-equiv="X-UA-Compatible" content="IE=edge" />
<meta charset="utf-8" />
<style>
html, body { margin:0; padding:0; background:#1A202E; }
html { overflow:auto; }
body { cursor:move; }
img { display:block; -ms-interpolation-mode:bicubic; }
</style>
<script>
var zoom = $safeZoom;
var fitMode = $fitJs;
var hostDpi = $hostDpi;
var ieScale = (screen.deviceXDPI || 96) / (screen.logicalXDPI || 96);
var unit = hostDpi / ieScale;
var img = null, nw = 0, nh = 0, drag = null, fitTries = 0;

function init() {
  if (img && nw > 0) { return true; }
  img = document.getElementById('pic');
  if (!img || !img.complete) { return false; }
  nw = img.naturalWidth || img.width || 0;
  nh = img.naturalHeight || img.height || 0;
  if (nw <= 0 || nh <= 0) { nw = 0; return false; }
  img.ondragstart = function () { return false; };
  return true;
}
function clampZoom(z) { return Math.max(0.05, Math.min(8, z)); }
function k() { return zoom * unit; }
function apply() {
  if (!init()) { return; }
  img.style.width = Math.round(nw * k()) + 'px';
  img.style.height = Math.round(nh * k()) + 'px';
}
function viewWidth() { return document.documentElement.clientWidth || document.body.clientWidth || 0; }
function getScroll() {
  var de = document.documentElement, b = document.body;
  return { x: de.scrollLeft || b.scrollLeft || 0, y: de.scrollTop || b.scrollTop || 0 };
}
function setScroll(x, y) {
  var de = document.documentElement, b = document.body;
  de.scrollLeft = x; de.scrollTop = y; b.scrollLeft = x; b.scrollTop = y;
}
function notify(isFit) {
  try { window.external.OnZoom(zoom, isFit); } catch (ex) { }
}
function setZoom(z) {
  zoom = clampZoom(parseFloat(z));
  apply();
  return 'ok';
}
function setFitMode(on) {
  fitMode = (on === true || on === 'true');
  if (fitMode) { fitTries = 0; tryFit(); }
  return 'ok';
}
function fitZoom() {
  var cw = viewWidth() - 1;
  if (!init() || cw <= 20) { return -1; }
  zoom = clampZoom(cw / (nw * unit));
  apply();
  return zoom;
}
function tryFit() {
  if (!fitMode) { return; }
  if (fitZoom() > 0) { fitTries = 0; notify(true); return; }
  if (fitTries++ < 60) { setTimeout(tryFit, 50); }
}
function stop(e) {
  if (e.preventDefault) { e.preventDefault(); }
  e.returnValue = false;
  return false;
}
function onWheel(e) {
  e = e || window.event;
  if (!init()) { return; }
  var d = e.wheelDelta ? e.wheelDelta : (e.deltaY ? -e.deltaY * 1.2 : 0);
  if (!d) { return; }
  var s = getScroll();
  var px = (s.x + e.clientX) / k(), py = (s.y + e.clientY) / k();
  zoom = clampZoom(zoom * Math.pow(1.15, d / 120));
  fitMode = false;
  apply();
  setScroll(px * k() - e.clientX, py * k() - e.clientY);
  notify(false);
  return stop(e);
}
function onDown(e) {
  e = e || window.event;
  var s = getScroll();
  drag = { x: e.clientX, y: e.clientY, sx: s.x, sy: s.y };
  if (document.body.setCapture) { document.body.setCapture(); }
  return stop(e);
}
function onMove(e) {
  if (!drag) { return; }
  e = e || window.event;
  setScroll(drag.sx - (e.clientX - drag.x), drag.sy - (e.clientY - drag.y));
  return stop(e);
}
function onUp() {
  drag = null;
  if (document.releaseCapture) { document.releaseCapture(); }
}
function on(target, name, fn) {
  if (target.addEventListener) { target.addEventListener(name, fn, false); }
  else if (target.attachEvent) { target.attachEvent('on' + name, fn); }
}
on(document, 'mousewheel', onWheel);
on(document, 'wheel', onWheel);
on(document, 'mousedown', onDown);
on(document, 'mousemove', onMove);
on(document, 'mouseup', onUp);
on(window, 'resize', function () { if (fitMode) { fitTries = 0; tryFit(); } });
on(window, 'load', function () { if (fitMode) { tryFit(); } else { apply(); } });
</script>
</head>
<body>
<img id="pic" src="$uri" alt="svg" />
</body>
</html>
"@
}

$script:PreviewPath = $null
$script:PreviewNativeWidth = 0
$script:PreviewDecodedWidth = 0
$script:SvgPreviewPath = $null
$script:PendingMetadataPath = $null
$script:ZoomFromCode = $false
$script:ZoomFromSvg = $false
$script:PanState = $null

function Get-PreviewAvailableWidth {
    # Width available for the image inside the preview scroller (leave room for a vertical scrollbar).
    $w = [double]$ImgScroller.ActualWidth - [System.Windows.SystemParameters]::VerticalScrollBarWidth - 2
    if ($w -lt 64) { $w = 512 }
    return $w
}

function Set-PreviewZoomValue {
    # Programmatic zoom change (fit width, wheel): does not uncheck "Fit width".
    param([double]$Zoom)

    $z = [Math]::Max([double]$SldPreviewZoom.Minimum, [Math]::Min([double]$SldPreviewZoom.Maximum, $Zoom))
    $script:ZoomFromCode = $true
    try {
        $SldPreviewZoom.Value = $z
    } finally {
        $script:ZoomFromCode = $false
    }
}

function Update-PreviewLayout {
    # Zoom 1.0 = image pixels shown 1:1 (in WPF units).
    if (-not $ImgPreview.Source -or $script:PreviewNativeWidth -le 0) { return }
    $zoom = [double]$SldPreviewZoom.Value
    $ImgPreview.Width = [double]$script:PreviewNativeWidth
    $scale = [System.Windows.Media.ScaleTransform]$ImgPreview.LayoutTransform
    $scale.ScaleX = $zoom
    $scale.ScaleY = $zoom
}

function Invoke-FitWidth {
    # Fit the currently shown file to the preview width.
    if ($ImgScroller.Visibility -eq [Windows.Visibility]::Visible) {
        if ($script:PreviewNativeWidth -gt 0) {
            Set-PreviewZoomValue -Zoom ((Get-PreviewAvailableWidth) / [double]$script:PreviewNativeWidth)
        }
    } elseif ($BrowserPreview.Visibility -eq [Windows.Visibility]::Visible -and $script:SvgPreviewPath) {
        # The page fits itself (once laid out) and reports the zoom via the bridge.
        try { $null = $BrowserPreview.InvokeScript('setFitMode', [object[]]@('true')) } catch { }
    }
}

function Set-PreviewImage {
    param(
        [string]$Path,
        [switch]$OnlyIfSharper
    )

    if ([string]::IsNullOrWhiteSpace($Path)) { return }

    $fs = $null
    try {
        $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)

        $isNewFile = ($Path -ne $script:PreviewPath -or $script:PreviewNativeWidth -le 0)
        if ($isNewFile) {
            # Header only - cheap.
            $frame = [Windows.Media.Imaging.BitmapFrame]::Create($fs, [Windows.Media.Imaging.BitmapCreateOptions]::DelayCreation -bor [Windows.Media.Imaging.BitmapCreateOptions]::IgnoreColorProfile, [Windows.Media.Imaging.BitmapCacheOption]::None)
            $script:PreviewNativeWidth = [int]$frame.PixelWidth
            $null = $fs.Seek(0, [IO.SeekOrigin]::Begin)

            # New file + "Fit width": pick the zoom before decoding so we decode the right size.
            if ($ChkFitWidth.IsChecked -and $script:PreviewNativeWidth -gt 0) {
                Set-PreviewZoomValue -Zoom ((Get-PreviewAvailableWidth) / [double]$script:PreviewNativeWidth)
            }
        }

        $zoom = [double]$SldPreviewZoom.Value
        $needed = [int][Math]::Ceiling($script:PreviewNativeWidth * $zoom * [Math]::Max(1.0, $script:DpiScale))

        # Never decode more pixels than the file has, or than the screen needs.
        $decodeWidth = [Math]::Min($script:PreviewNativeWidth, [Math]::Min($needed, 8192))

        if ($OnlyIfSharper -and -not $isNewFile -and $script:PreviewDecodedWidth -ge $decodeWidth) {
            return
        }

        $bitmap = New-Object Windows.Media.Imaging.BitmapImage
        $bitmap.BeginInit()
        $bitmap.CreateOptions = [Windows.Media.Imaging.BitmapCreateOptions]::IgnoreColorProfile
        $bitmap.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        if ($decodeWidth -gt 0 -and $decodeWidth -lt $script:PreviewNativeWidth) {
            $bitmap.DecodePixelWidth = $decodeWidth
        }
        $bitmap.StreamSource = $fs
        $bitmap.EndInit()
        $bitmap.Freeze()

        $script:PreviewPath = $Path
        $script:PreviewDecodedWidth = [int]$bitmap.PixelWidth
        $ImgPreview.Source = $bitmap
        if ($isNewFile) {
            $ImgScroller.ScrollToHorizontalOffset(0)
            $ImgScroller.ScrollToVerticalOffset(0)
        }
    } catch {
        $ImgPreview.Source = $null
        $script:PreviewPath = $null
        $script:PreviewNativeWidth = 0
    } finally {
        if ($fs) { $fs.Dispose() }
    }

    Update-PreviewLayout
}

function Set-PreviewSvg {
    param([string]$Path)

    $zoom = [double]$SldPreviewZoom.Value

    # Same document already loaded: just re-scale it in place.
    if ($Path -eq $script:SvgPreviewPath) {
        try {
            $r = $BrowserPreview.InvokeScript('setZoom', [object[]]@([string]$zoom.ToString([Globalization.CultureInfo]::InvariantCulture)))
            if ([string]$r -eq 'ok') { return }
        } catch {
        }
    }

    # New document; with "Fit width" the page fits itself once the SVG is laid out.
    $html = New-SvgPreviewHtml -SvgPath $Path -ZoomFactor $zoom -FitMode ([bool]$ChkFitWidth.IsChecked)
    $script:SvgPreviewPath = $Path
    $BrowserPreview.NavigateToString($html)
}

function Update-SelectedMetadata {
    $path = $script:PendingMetadataPath
    $script:PendingMetadataPath = $null
    if (-not $path -or -not $script:SelectedItem -or $script:SelectedItem.Path -ne $path) { return }

    if ([IO.Path]::GetExtension($path).ToLowerInvariant() -eq '.svg') {
        $TxtMetadata.Text = Get-SvgMetadataText -Path $path
        $TxtComment.Text = Get-SvgXmlCommentText -Path $path
    } else {
        $info = Get-JpegInfo -Path $path
        $TxtMetadata.Text = $info.Metadata
        $TxtComment.Text = $info.Comment
    }
}

function Show-SelectedItem {
    param([object]$Selected)

    $selected = $Selected
    if (-not $selected) {
        $ImgPreview.Source = $null
        $script:PreviewPath = $null
        $TxtMetadataHeader.Text = 'Metadata'
        $TxtCommentHeader.Text = 'Comment'
        $TxtMetadata.Text = ''
        $TxtComment.Text = ''
        return
    }

    $ext = [IO.Path]::GetExtension($selected.Path).ToLowerInvariant()

    if ($ext -eq '.svg') {
        $ImgScroller.Visibility = [Windows.Visibility]::Collapsed
        $BrowserPreview.Visibility = [Windows.Visibility]::Visible
        $script:PreviewPath = $null   # coming back to a JPEG later counts as a new file
        Set-PreviewSvg -Path $selected.Path
        $TxtMetadataHeader.Text = 'SVG Metadata'
        $TxtCommentHeader.Text = 'SVG Comment'
    } else {
        $BrowserPreview.Visibility = [Windows.Visibility]::Collapsed
        $ImgScroller.Visibility = [Windows.Visibility]::Visible
        $script:SvgPreviewPath = $null   # coming back to an SVG later reloads (and refits) it
        Set-PreviewImage -Path $selected.Path
        $TxtMetadataHeader.Text = 'JPEG Metadata'
        $TxtCommentHeader.Text = 'JPEG Comment'
    }

    # Let the preview paint first; fill metadata/comments at Background priority.
    $TxtMetadata.Text = 'Loading...'
    $TxtComment.Text = ''
    $script:PendingMetadataPath = $selected.Path
    $null = $Window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, [Action]{ Update-SelectedMetadata })
}

function Set-SelectedTile {
    param([ThumbnailTileModel]$Item)

    if ($script:SelectedItem -and ($script:SelectedItem -is [ThumbnailTileModel])) {
        $script:SelectedItem.IsSelected = $false
    }

    $script:SelectedItem = $Item

    if ($script:SelectedItem) {
        $script:SelectedItem.IsSelected = $true
        Show-SelectedItem -Selected $script:SelectedItem
    } else {
        Show-SelectedItem -Selected $null
    }

    Queue-SaveViewerSettings
}

function Get-ItemTypeLabel {
    param([string]$Path)

    $ext = [IO.Path]::GetExtension($Path).ToLowerInvariant()
    switch ($ext) {
        '.jpg' { return 'JPEG Image' }
        '.jpeg' { return 'JPEG Image' }
        '.svg' { return 'SVG Vector' }
        default { return $ext }
    }
}

function Import-ViewerFolder {
    param(
        [string]$FolderPath,
        [string]$PreferredSelectedPath
    )

    if ([string]::IsNullOrWhiteSpace($FolderPath)) {
        return
    }

    if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
        [System.Windows.MessageBox]::Show("Folder not found:`n$FolderPath", 'Invalid Folder', 'OK', 'Warning') | Out-Null
        return
    }

    $TxtFolderPath.Text = $FolderPath

    $files = @(([IO.DirectoryInfo]$FolderPath).GetFiles() |
        Where-Object { $_.Extension -match '^\.(jpg|jpeg|svg)$' } |
        Sort-Object Name)

    Reset-ThumbnailQueue
    $script:ItemsByPath.Clear()
    $script:SelectedItem = $null
    $script:SvgPreviewPath = $null

    # Detach before bulk changes so the ListBox doesn't re-layout per item.
    $LstFiles.ItemsSource = $null
    $script:CurrentItems.Clear()

    foreach ($f in $files) {
        $ext = $f.Extension.TrimStart('.').ToUpperInvariant()
        if ([string]::IsNullOrWhiteSpace($ext)) { $ext = 'FILE' }
        if ($ext.Length -gt 4) { $ext = $ext.Substring(0, 4) }

        $tile = New-Object ThumbnailTileModel
        $tile.Name = $f.Name
        $tile.Path = $f.FullName
        $tile.TypeLabel = (Get-ItemTypeLabel -Path $f.FullName)
        $tile.Thumbnail = Get-CachedPlaceholder -Label $ext
        $tile.ThumbnailLoaded = $false
        $tile.IsSelected = $false
        $script:CurrentItems.Add($tile)
        $script:ItemsByPath[$f.FullName] = $tile
    }

    Update-ThumbnailRows -Force
    $LstFiles.ItemsSource = $null
    $LstFiles.ItemsSource = $script:CurrentRows

    if ($files.Count -eq 0) {
        Set-SelectedTile -Item $null
        $TxtThumbCount.Text = 'No JPEG/SVG files found in selected folder.'
        $ImgPreview.Source = $null
        $BrowserPreview.Visibility = [Windows.Visibility]::Collapsed
        $ImgScroller.Visibility = [Windows.Visibility]::Visible
        $TxtMetadata.Text = ''
        $TxtComment.Text = ''
    } else {
        $TxtThumbCount.Text = ('Found {0} file(s).' -f $files.Count)

        # Start thumbnail workers before the (synchronous) preview decode.
        Update-VisibleThumbnails

        $preferredItem = $null
        if (-not [string]::IsNullOrWhiteSpace($PreferredSelectedPath) -and $script:ItemsByPath.ContainsKey($PreferredSelectedPath)) {
            $preferredItem = $script:ItemsByPath[$PreferredSelectedPath]
        }

        if ($preferredItem) {
            Set-SelectedTile -Item $preferredItem
        } else {
            Set-SelectedTile -Item $script:CurrentItems[0]
        }
    }

    Queue-SaveViewerSettings
}

function Resolve-DroppedFolder {
    param([System.Windows.IDataObject]$Data)

    if (-not $Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
        return $null
    }

    $dropped = @($Data.GetData([Windows.DataFormats]::FileDrop))
    if ($dropped.Count -eq 0) { return $null }

    $candidate = [string]$dropped[0]
    if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate -PathType Container)) {
        return $candidate
    }

    if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        return [IO.Path]::GetDirectoryName($candidate)
    }

    return $null
}

$xmlReader = New-Object System.Xml.XmlNodeReader ([xml]$xaml)
$Window = [Windows.Markup.XamlReader]::Load($xmlReader)

$BtnBrowseFolder = $Window.FindName('BtnBrowseFolder')
$TxtFolderPath = $Window.FindName('TxtFolderPath')
$SldThumbZoom = $Window.FindName('SldThumbZoom')
$SldPreviewZoom = $Window.FindName('SldPreviewZoom')
$TxtThumbCount = $Window.FindName('TxtThumbCount')
$LstFiles = $Window.FindName('LstFiles')
$ImgScroller = $Window.FindName('ImgScroller')
$ImgPreview = $Window.FindName('ImgPreview')
$BrowserPreview = $Window.FindName('BrowserPreview')
$TxtMetadataHeader = $Window.FindName('TxtMetadataHeader')
$TxtMetadata = $Window.FindName('TxtMetadata')
$TxtCommentHeader = $Window.FindName('TxtCommentHeader')
$TxtComment = $Window.FindName('TxtComment')
$ChkFitWidth = $Window.FindName('ChkFitWidth')
$TxtPreviewZoomPct = $Window.FindName('TxtPreviewZoomPct')

$script:PersistTimer = New-Object Windows.Threading.DispatcherTimer
$script:PersistTimer.Interval = [TimeSpan]::FromMilliseconds(350)
$script:PersistTimer.Add_Tick({
    $script:PersistTimer.Stop()
    Save-ViewerSettings
})

$script:ThumbZoomTimer = New-Object Windows.Threading.DispatcherTimer
$script:ThumbZoomTimer.Interval = [TimeSpan]::FromMilliseconds(200)
$script:ThumbZoomTimer.Add_Tick({
    $script:ThumbZoomTimer.Stop()
    if ($script:CurrentItems.Count -gt 0) {
        Update-ThumbnailSize
    }
})

$script:PreviewRedecodeTimer = New-Object Windows.Threading.DispatcherTimer
$script:PreviewRedecodeTimer.Interval = [TimeSpan]::FromMilliseconds(220)
$script:PreviewRedecodeTimer.Add_Tick({
    $script:PreviewRedecodeTimer.Stop()
    if ($ImgScroller.Visibility -eq [Windows.Visibility]::Visible -and $script:SelectedItem -and $script:PreviewPath -eq $script:SelectedItem.Path) {
        # Re-decode only if the current zoom needs more pixels than we have.
        Set-PreviewImage -Path $script:SelectedItem.Path -OnlyIfSharper
    }
})

$script:SvgZoomTimer = New-Object Windows.Threading.DispatcherTimer
$script:SvgZoomTimer.Interval = [TimeSpan]::FromMilliseconds(60)
$script:SvgZoomTimer.Add_Tick({
    $script:SvgZoomTimer.Stop()
    if ($BrowserPreview.Visibility -eq [Windows.Visibility]::Visible -and $script:SelectedItem) {
        Set-PreviewSvg -Path $script:SelectedItem.Path
    }
})

# Drains finished bitmaps from the worker runspaces onto the tiles.
$script:ThumbLoaderTimer = New-Object Windows.Threading.DispatcherTimer
$script:ThumbLoaderTimer.Interval = [TimeSpan]::FromMilliseconds(30)
$script:ThumbLoaderTimer.Add_Tick({
    $gen = [int]$script:ThumbShared.Gen
    $res = $null
    $n = 0
    while ($n -lt 64 -and $script:ThumbResults.TryDequeue([ref]$res)) {
        $n++
        $isCurrent = ([int]$res[0] -eq $gen)
        $path = [string]$res[1]
        $bmp = $res[2]
        $status = [string]$res[3]

        if (-not $script:ItemsByPath.ContainsKey($path)) { continue }

        if (-not $bmp) {
            if (-not $isCurrent) { continue }
            if ($status -eq 'needShell') {
                # Pure-vector SVG or undecodable file: hand off to the background Shell worker.
                $script:ShellRequests.Enqueue(@($gen, $path, (Get-RequiredThumbPixels)))
            } else {
                # Shell gave nothing either: keep the placeholder, try the associated icon.
                $null = $script:ThumbQueuedPaths.Remove($path)
                $item = $script:ItemsByPath[$path]
                $icon = Get-FileIconThumbnail -Path $path -Size 64
                if ($icon) { $item.Thumbnail = $icon }
                $item.ThumbnailLoaded = $true
            }
            continue
        }

        # Results from an older generation are still useful if they are big enough
        # (startup bumps the generation several times while restoring settings).
        if (-not $isCurrent -and [Math]::Max($bmp.PixelWidth, $bmp.PixelHeight) -lt [int]((Get-RequiredThumbPixels) * 0.9)) {
            continue
        }

        $null = $script:ThumbQueuedPaths.Remove($path)
        $item = $script:ItemsByPath[$path]
        $script:ThumbCache[$path] = $bmp
        $item.Thumbnail = $bmp
        $item.ThumbnailLoaded = $true
    }

    if ($script:ThumbQueuedPaths.Count -eq 0 -and $script:ThumbResults.IsEmpty) {
        $script:ThumbLoaderTimer.Stop()
    }
})

$BtnBrowseFolder.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Select a folder containing JPEG and SVG files'
    $dialog.ShowNewFolderButton = $false

    if (-not [string]::IsNullOrWhiteSpace($TxtFolderPath.Text) -and (Test-Path -LiteralPath $TxtFolderPath.Text -PathType Container)) {
        $dialog.SelectedPath = $TxtFolderPath.Text
    }

    $result = $dialog.ShowDialog()
    if ($result -eq [System.Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)) {
        Import-ViewerFolder -FolderPath $dialog.SelectedPath
    }
})

$TxtFolderPath.Add_KeyDown({
    param($control, $e)
    if ($e.Key -eq [Windows.Input.Key]::Enter) {
        $entered = $TxtFolderPath.Text.Trim()
        if ($entered) {
            Import-ViewerFolder -FolderPath $entered
        }
        $e.Handled = $true
    }
})

$LstFiles.Add_PreviewMouseLeftButtonUp({
    param($control, $e)
    $item = Get-ThumbnailItemFromSource -OriginalSource $e.OriginalSource
    if ($item) {
        Set-SelectedTile -Item $item
    }
})

$LstFiles.Add_Loaded({
    if (-not $script:ThumbListScrollViewer) {
        $script:ThumbListScrollViewer = Find-VisualChild -Parent $LstFiles -ChildType ([System.Windows.Controls.ScrollViewer])
        if ($script:ThumbListScrollViewer) {
            $script:ThumbListScrollViewer.Add_ScrollChanged({
                Update-VisibleThumbnails
            })
        }
    }
    Update-VisibleThumbnails
})

$LstFiles.Add_SizeChanged({
    if ($script:CurrentItems.Count -gt 0) {
        Update-ThumbnailRows
        Update-VisibleThumbnails
    }
})

$SldPreviewZoom.Add_ValueChanged({
    $TxtPreviewZoomPct.Text = ('{0:0}%' -f ([double]$SldPreviewZoom.Value * 100))

    # A manual zoom (slider drag/keys) turns "Fit width" off; programmatic ones don't.
    if (-not $script:ZoomFromCode -and $ChkFitWidth.IsChecked) {
        $ChkFitWidth.IsChecked = $false
    }

    if ($ImgScroller.Visibility -eq [Windows.Visibility]::Visible -and $ImgPreview.Source) {
        # Instant: transform only. Sharpen later (debounced) if zooming in past decoded pixels.
        Update-PreviewLayout
        $script:PreviewRedecodeTimer.Stop()
        $script:PreviewRedecodeTimer.Start()
    } elseif ($BrowserPreview.Visibility -eq [Windows.Visibility]::Visible -and $script:SelectedItem -and -not $script:ZoomFromSvg) {
        # (When the page itself changed the zoom there is nothing to push back.)
        $script:SvgZoomTimer.Stop()
        $script:SvgZoomTimer.Start()
    }

    Queue-SaveViewerSettings
})

$ImgScroller.Add_SizeChanged({
    if ($ChkFitWidth.IsChecked) {
        Invoke-FitWidth
    } elseif ($ImgPreview.Source) {
        Update-PreviewLayout
    }
})

$ChkFitWidth.Add_Checked({
    Invoke-FitWidth
    Queue-SaveViewerSettings
})

$ChkFitWidth.Add_Unchecked({
    # Keep the current zoom; new files will use it.
    if ($script:SvgPreviewPath) {
        try { $null = $BrowserPreview.InvokeScript('setFitMode', [object[]]@('false')) } catch { }
    }
    Queue-SaveViewerSettings
})

# --- SVG page <-> WPF bridge -------------------------------------------------
$script:SvgBridge = New-Object SvgScriptBridge
$script:SvgBridge.add_ZoomChanged({
    param([double]$zoom, [bool]$isFit)
    # The SVG page changed its zoom: its own fit-width result, or a mouse-wheel zoom.
    if (-not $isFit -and $ChkFitWidth.IsChecked) { $ChkFitWidth.IsChecked = $false }
    $script:ZoomFromSvg = $true
    try { Set-PreviewZoomValue -Zoom $zoom } finally { $script:ZoomFromSvg = $false }
})
$BrowserPreview.ObjectForScripting = $script:SvgBridge

# --- Raster preview: drag to pan, wheel to zoom around the cursor -------------
$ImgScroller.Add_PreviewMouseLeftButtonDown({
    param($control, $e)
    if (-not $ImgPreview.Source) { return }

    $p = $e.GetPosition($ImgScroller)
    # Ignore clicks on the scrollbars.
    if ($p.X -ge $ImgScroller.ViewportWidth -or $p.Y -ge $ImgScroller.ViewportHeight) { return }

    $script:PanState = @{
        X = $p.X
        Y = $p.Y
        H = $ImgScroller.HorizontalOffset
        V = $ImgScroller.VerticalOffset
    }
    $null = $ImgScroller.CaptureMouse()
    $ImgScroller.Cursor = [System.Windows.Input.Cursors]::SizeAll
    $e.Handled = $true
})

$ImgScroller.Add_PreviewMouseMove({
    param($control, $e)
    if (-not $script:PanState) { return }

    $p = $e.GetPosition($ImgScroller)
    $ImgScroller.ScrollToHorizontalOffset($script:PanState.H - ($p.X - $script:PanState.X))
    $ImgScroller.ScrollToVerticalOffset($script:PanState.V - ($p.Y - $script:PanState.Y))
    $e.Handled = $true
})

$ImgScroller.Add_PreviewMouseLeftButtonUp({
    param($control, $e)
    if (-not $script:PanState) { return }
    $script:PanState = $null
    $ImgScroller.ReleaseMouseCapture()
    $ImgScroller.Cursor = [System.Windows.Input.Cursors]::Hand
    $e.Handled = $true
})

$ImgScroller.Add_LostMouseCapture({
    $script:PanState = $null
    $ImgScroller.Cursor = [System.Windows.Input.Cursors]::Hand
})

$ImgScroller.Add_PreviewMouseWheel({
    param($control, $e)
    if (-not $ImgPreview.Source) { return }
    $e.Handled = $true

    $oldZoom = [double]$SldPreviewZoom.Value
    $newZoom = $oldZoom * [Math]::Pow(1.15, $e.Delta / 120.0)
    $newZoom = [Math]::Max([double]$SldPreviewZoom.Minimum, [Math]::Min([double]$SldPreviewZoom.Maximum, $newZoom))
    if ([Math]::Abs($newZoom - $oldZoom) -lt 0.0001) { return }

    # Keep the image point under the cursor fixed while zooming.
    $p = $e.GetPosition($ImgScroller)
    $contentX = ($ImgScroller.HorizontalOffset + $p.X) / $oldZoom
    $contentY = ($ImgScroller.VerticalOffset + $p.Y) / $oldZoom

    if ($ChkFitWidth.IsChecked) { $ChkFitWidth.IsChecked = $false }
    Set-PreviewZoomValue -Zoom $newZoom
    $ImgScroller.UpdateLayout()

    $ImgScroller.ScrollToHorizontalOffset([Math]::Max(0, $contentX * $newZoom - $p.X))
    $ImgScroller.ScrollToVerticalOffset([Math]::Max(0, $contentY * $newZoom - $p.Y))
})

$Window.Add_SourceInitialized({
    try {
        $script:DpiScale = [double][Windows.Media.VisualTreeHelper]::GetDpi($Window).DpiScaleX
    } catch {
        $script:DpiScale = 1.0
    }
    # Thumbnails queued during settings restore assumed 96 DPI; upgrade them if needed.
    if ($script:DpiScale -gt 1.51 -and $script:CurrentItems.Count -gt 0) {
        Update-ThumbnailSize
    }
})

$SldThumbZoom.Add_ValueChanged({
    Queue-SaveViewerSettings

    if ($script:ThumbZoomTimer.IsEnabled) {
        $script:ThumbZoomTimer.Stop()
    }
    $script:ThumbZoomTimer.Start()
})

$Window.Add_DragOver({
    param($control, $e)
    if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
        $e.Effects = [Windows.DragDropEffects]::Copy
    } else {
        $e.Effects = [Windows.DragDropEffects]::None
    }
    $e.Handled = $true
})

$Window.Add_Drop({
    param($control, $e)
    $folder = Resolve-DroppedFolder -Data $e.Data
    if ($folder) {
        Import-ViewerFolder -FolderPath $folder
    }
})

$Window.Add_LocationChanged({
    Queue-SaveViewerSettings
})

$Window.Add_SizeChanged({
    Queue-SaveViewerSettings
})

$Window.Add_StateChanged({
    Queue-SaveViewerSettings
})

$TxtFolderPath.AllowDrop = $true
$TxtFolderPath.Add_DragOver({
    param($control, $e)
    if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
        $e.Effects = [Windows.DragDropEffects]::Copy
    } else {
        $e.Effects = [Windows.DragDropEffects]::None
    }
    $e.Handled = $true
})
$TxtFolderPath.Add_Drop({
    param($control, $e)
    $folder = Resolve-DroppedFolder -Data $e.Data
    if ($folder) {
        Import-ViewerFolder -FolderPath $folder
    }
})

$Window.Add_Closing({
    if ($script:PersistTimer -and $script:PersistTimer.IsEnabled) {
        $script:PersistTimer.Stop()
    }
    Save-ViewerSettings
})

$Window.Add_Closed({
    foreach ($t in @($script:ThumbLoaderTimer, $script:ThumbZoomTimer, $script:PreviewRedecodeTimer, $script:SvgZoomTimer)) {
        if ($t) { $t.Stop() }
    }
    Stop-ThumbnailWorkers
})

Restore-ViewerSettings

$Window.ShowDialog() | Out-Null
