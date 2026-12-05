Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not ('ShellThumbInterop' -as [type])) {
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media.Imaging;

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
"@ -ReferencedAssemblies @('PresentationCore', 'WindowsBase')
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
                    <ColumnDefinition Width="110" />
                </Grid.ColumnDefinitions>

                <Button Name="BtnBrowseFolder" Grid.Column="0" Content="Browse Folder" Padding="12,7" />
                <TextBox Name="TxtFolderPath" Grid.Column="2" MinHeight="33" VerticalContentAlignment="Center"/>

                <TextBlock Grid.Column="4" VerticalAlignment="Center" Text="Thumb" FontWeight="SemiBold" />
                <Slider Name="SldThumbZoom" Grid.Column="6" Minimum="48" Maximum="220" Value="96" TickFrequency="8" IsSnapToTickEnabled="True" VerticalAlignment="Center" />

                <TextBlock Grid.Column="8" VerticalAlignment="Center" Text="Preview" FontWeight="SemiBold" />
                <Slider Name="SldPreviewZoom" Grid.Column="10" Minimum="0.20" Maximum="4.00" Value="1.0" TickFrequency="0.10" IsSnapToTickEnabled="True" VerticalAlignment="Center" />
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
                    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                        <ListBox Name="LstFiles" BorderThickness="0" Background="Transparent" SelectionMode="Single" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                            <ListBox.ItemsPanel>
                                <ItemsPanelTemplate>
                                    <WrapPanel Orientation="Horizontal" />
                                </ItemsPanelTemplate>
                            </ListBox.ItemsPanel>
                            <ListBox.ItemTemplate>
                                <DataTemplate>
                                    <Border Margin="5" Padding="4" CornerRadius="4" Background="#313A50" Width="170">
                                        <StackPanel>
                                            <Border Background="#1F2430" Padding="2" CornerRadius="3">
                                                <Image Source="{Binding Thumbnail}" Width="{Binding ElementName=SldThumbZoom, Path=Value}" Height="{Binding ElementName=SldThumbZoom, Path=Value}" Stretch="Uniform" />
                                            </Border>
                                            <TextBlock Text="{Binding Name}" Margin="0,5,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Path}" FontSize="12" />
                                            <TextBlock Text="{Binding TypeLabel}" Foreground="#B8C1D9" FontSize="11" />
                                        </StackPanel>
                                    </Border>
                                </DataTemplate>
                            </ListBox.ItemTemplate>
                        </ListBox>
                    </ScrollViewer>
                </DockPanel>
            </Border>

            <Grid Grid.Column="2">
                <Grid.RowDefinitions>
                    <RowDefinition Height="*" />
                    <RowDefinition Height="220" />
                </Grid.RowDefinitions>

                <Border Grid.Row="0" Background="#1A202E" CornerRadius="8" Padding="6">
                    <Grid>
                        <ScrollViewer Name="ImgScroller" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto">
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
                    <DockPanel>
                        <TextBlock DockPanel.Dock="Top" Text="JPEG/SVG Comments and Metadata" FontWeight="SemiBold" Margin="0,0,0,6" />
                        <TextBox Name="TxtComments" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" Background="#1A202E" Foreground="#ECEFF4" BorderThickness="0" Padding="6" />
                    </DockPanel>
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
        return [ShellThumbInterop]::GetThumbnail($Path, $Size)
    } catch {
        $ext = [IO.Path]::GetExtension($Path).TrimStart('.').ToUpperInvariant()
        if ([string]::IsNullOrWhiteSpace($ext)) { $ext = 'FILE' }
        if ($ext.Length -gt 4) { $ext = $ext.Substring(0, 4) }
        return New-PlaceholderThumbnail -Label $ext -Size $Size
    }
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

function Get-JpegMetadataText {
    param([string]$Path)

    $lines = New-Object 'System.Collections.Generic.List[string]'

    try {
        $fi = Get-Item -LiteralPath $Path -ErrorAction Stop
        $lines.Add('File: ' + $fi.Name)
        $lines.Add('Size: ' + ('{0:N1} KB' -f ($fi.Length / 1KB)))
    } catch {
    }

    $img = $null
    try {
        $img = [System.Drawing.Image]::FromFile($Path)

        $lines.Add('Dimensions: ' + $img.Width + ' x ' + $img.Height)
        $lines.Add('DPI: ' + ('{0:N1}' -f [double]$img.HorizontalResolution))
        $lines.Add('')
        $lines.Add('EXIF / JPEG Text:')

        $propertyIds = @{
            XPComment = 0x9C9C
            UserComment = 0x9286
            ImageDescription = 0x010E
        }

        $hasExifText = $false

        if ($img.PropertyIdList -contains $propertyIds.XPComment) {
            $txt = [System.Text.Encoding]::Unicode.GetString($img.GetPropertyItem($propertyIds.XPComment).Value).Trim([char]0, ' ')
            if ($txt) {
                $lines.Add('XPComment: ' + $txt)
                $hasExifText = $true
            }
        }

        if ($img.PropertyIdList -contains $propertyIds.UserComment) {
            $txt = Convert-ExifBytesToText -Bytes $img.GetPropertyItem($propertyIds.UserComment).Value
            if ($txt) {
                $lines.Add('UserComment: ' + $txt)
                $hasExifText = $true
            }
        }

        if ($img.PropertyIdList -contains $propertyIds.ImageDescription) {
            $txt = Convert-ExifBytesToText -Bytes $img.GetPropertyItem($propertyIds.ImageDescription).Value
            if ($txt) {
                $lines.Add('ImageDescription: ' + $txt)
                $hasExifText = $true
            }
        }

        $comComments = @(Get-JpegComComments -Path $Path)
        if ($comComments.Count -gt 0) {
            for ($i = 0; $i -lt $comComments.Count; $i++) {
                $lines.Add(('JPEG COM #{0}: {1}' -f ($i + 1), $comComments[$i]))
            }
            $hasExifText = $true
        }

        if (-not $hasExifText) {
            $lines.Add('No EXIF/JPEG comment fields found.')
        }
    } catch {
        $lines.Add('Unable to parse JPEG metadata: ' + $_.Exception.Message)
    } finally {
        if ($img) { $img.Dispose() }
    }

    return ($lines -join [Environment]::NewLine)
}

function Get-SvgCommentText {
    param([string]$Path)

    $lines = New-Object 'System.Collections.Generic.List[string]'

    try {
        $fi = Get-Item -LiteralPath $Path -ErrorAction Stop
        $content = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop

        $lines.Add('File: ' + $fi.Name)
        $lines.Add('Size: ' + ('{0:N1} KB' -f ($fi.Length / 1KB)))
        $lines.Add('')
        $lines.Add('SVG Textual Metadata:')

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

        if ($lines.Count -le 4) {
            $lines.Add('No title/desc/metadata/XML comments found.')
        }
    } catch {
        $lines.Add('Unable to parse SVG comments: ' + $_.Exception.Message)
    }

    return ($lines -join [Environment]::NewLine)
}

function New-SvgPreviewHtml {
    param(
        [string]$SvgPath,
        [double]$ZoomFactor
    )

    $uri = ([System.Uri]$SvgPath).AbsoluteUri
    $safeZoom = [Math]::Max(0.2, [Math]::Min(8.0, $ZoomFactor))

    return @"
<!doctype html>
<html>
<head>
<meta http-equiv="X-UA-Compatible" content="IE=edge" />
<meta charset="utf-8" />
<style>
html, body { margin:0; padding:0; width:100%; height:100%; background:#1A202E; overflow:auto; }
#wrap { transform-origin: top left; transform: scale($safeZoom); width: fit-content; }
img { display:block; image-rendering:auto; }
</style>
</head>
<body>
<div id="wrap">
  <img src="$uri" alt="svg" />
</div>
</body>
</html>
"@
}

function Set-PreviewImage {
    param([string]$Path)

    $bitmap = New-Object Windows.Media.Imaging.BitmapImage
    $bitmap.BeginInit()
    $bitmap.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $bitmap.UriSource = [System.Uri]::new($Path)
    $bitmap.EndInit()
    $bitmap.Freeze()

    $ImgPreview.Source = $bitmap
    $scale = [System.Windows.Media.ScaleTransform]$ImgPreview.LayoutTransform
    $scale.ScaleX = [double]$SldPreviewZoom.Value
    $scale.ScaleY = [double]$SldPreviewZoom.Value
}

function Set-PreviewSvg {
    param([string]$Path)

    $html = New-SvgPreviewHtml -SvgPath $Path -ZoomFactor ([double]$SldPreviewZoom.Value)
    $BrowserPreview.NavigateToString($html)
}

function Show-SelectedItem {
    $selected = $LstFiles.SelectedItem
    if (-not $selected) {
        $ImgPreview.Source = $null
        $TxtComments.Text = ''
        return
    }

    $ext = [IO.Path]::GetExtension($selected.Path).ToLowerInvariant()

    if ($ext -eq '.svg') {
        $ImgScroller.Visibility = [Windows.Visibility]::Collapsed
        $BrowserPreview.Visibility = [Windows.Visibility]::Visible
        Set-PreviewSvg -Path $selected.Path
        $TxtComments.Text = Get-SvgCommentText -Path $selected.Path
    } else {
        $BrowserPreview.Visibility = [Windows.Visibility]::Collapsed
        $ImgScroller.Visibility = [Windows.Visibility]::Visible
        Set-PreviewImage -Path $selected.Path
        $TxtComments.Text = Get-JpegMetadataText -Path $selected.Path
    }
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
    param([string]$FolderPath)

    if (-not (Test-Path -LiteralPath $FolderPath -PathType Container)) {
        [System.Windows.MessageBox]::Show("Folder not found:`n$FolderPath", 'Invalid Folder', 'OK', 'Warning') | Out-Null
        return
    }

    $TxtFolderPath.Text = $FolderPath

    $files = @(Get-ChildItem -LiteralPath $FolderPath -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -match '^\.(jpg|jpeg|svg)$' } |
        Sort-Object Name)

    $thumbSize = [int][Math]::Round([double]$SldThumbZoom.Value * 1.75)

    $items = New-Object 'System.Collections.Generic.List[object]'

    foreach ($f in $files) {
        $thumb = Get-FileThumbnail -Path $f.FullName -Size $thumbSize

        $items.Add([pscustomobject]@{
            Name = $f.Name
            Path = $f.FullName
            TypeLabel = Get-ItemTypeLabel -Path $f.FullName
            Thumbnail = $thumb
        })
    }

    $LstFiles.ItemsSource = $null
    $LstFiles.ItemsSource = $items

    if ($files.Count -eq 0) {
        $TxtThumbCount.Text = 'No JPEG/SVG files found in selected folder.'
        $ImgPreview.Source = $null
        $BrowserPreview.Visibility = [Windows.Visibility]::Collapsed
        $ImgScroller.Visibility = [Windows.Visibility]::Visible
        $TxtComments.Text = ''
    } else {
        $TxtThumbCount.Text = ('Found {0} file(s).' -f $files.Count)
        $LstFiles.SelectedIndex = 0
    }
}

function Resolve-DroppedFolder {
    param([System.Windows.IDataObject]$Data)

    if (-not $Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
        return $null
    }

    $dropped = @($Data.GetData([Windows.DataFormats]::FileDrop))
    if ($dropped.Count -eq 0) { return $null }

    $candidate = [string]$dropped[0]
    if (Test-Path -LiteralPath $candidate -PathType Container) {
        return $candidate
    }

    if (Test-Path -LiteralPath $candidate -PathType Leaf) {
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
$TxtComments = $Window.FindName('TxtComments')

$BtnBrowseFolder.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Select a folder containing JPEG and SVG files'
    $dialog.ShowNewFolderButton = $false

    if (Test-Path -LiteralPath $TxtFolderPath.Text -PathType Container) {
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

$LstFiles.Add_SelectionChanged({
    Show-SelectedItem
})

$SldPreviewZoom.Add_ValueChanged({
    if ($ImgScroller.Visibility -eq [Windows.Visibility]::Visible -and $ImgPreview.Source) {
        $scale = [System.Windows.Media.ScaleTransform]$ImgPreview.LayoutTransform
        $scale.ScaleX = [double]$SldPreviewZoom.Value
        $scale.ScaleY = [double]$SldPreviewZoom.Value
    } elseif ($BrowserPreview.Visibility -eq [Windows.Visibility]::Visible -and $LstFiles.SelectedItem) {
        Set-PreviewSvg -Path $LstFiles.SelectedItem.Path
    }
})

$SldThumbZoom.Add_ValueChanged({
    $path = $TxtFolderPath.Text
    if (Test-Path -LiteralPath $path -PathType Container) {
        Import-ViewerFolder -FolderPath $path
    }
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

$Window.ShowDialog() | Out-Null
