# Viewers\WpfJpegViewer.Paste.SVG.ps1
# Sat 8-29-2026 8p 4,277 lines
# after Phase 2 - 4,547 lines
# after magnifier - 4,940 lines - 2nd implementation.
# Viewers\WpfJpegViewer.Paste.FIXSTART.ps1
<#
.SYNOPSIS
    WPF JPEG Image Viewer - Advanced PowerShell GUI application for viewing and editing JPEG metadata

.DESCRIPTION
    A comprehensive WPF-based JPEG image viewer built in PowerShell 5.1 that provides:
    
    CORE FEATURES:
    • Multi-image file list with card/table view layouts
    • Full-featured image viewer with zoom, pan, and fit-to-window modes
    • JPEG comment extraction and in-place editing with metadata persistence
    • Automatic URL detection in comments with clickable hyperlinks
    • Clipboard image paste and JPEG export with comment embedding
    • Detailed JPEG metadata display (dimensions, DPI, file size, dates)
    • Debug window with real-time metrics and visual feedback
    • Window state persistence across sessions
    • Responsive grid-based UI with splittable panels
    
    IMAGE OPERATIONS:
    • Open individual JPEG files or entire folders
    • Drag-and-drop file/folder import
    • Navigate between images with keyboard/UI controls
    • Batch file removal from working list
    • View compression ratios and pixel dimensions
    
    METADATA & COMMENTS:
    • Extract EXIF-based comments (XPComment, UserComment, ImageDescription properties)
    • Edit and save comment metadata inline
    • Support for ASCII, Unicode, and UTF-8 text encoding
    • URL pattern matching and extraction from comments
    • Metadata export in multiple formats (Text, CSV, TSV, PSObject)
    
    ADVANCED UI:
    • Full-screen presentation mode
    • Debug panel with performance metrics
    • Thumbnail preview in debug window
    • Dynamic file list details hydration via background timer
    • Responsive layout with configurable splitter positions
    
    SYSTEM INTEGRATION:
    • Clipboard image loading and export
    • File dialog integration (Open/Save/Folder browsing)
    • Windows virtual screen multi-monitor support
    • Settings JSON persistence in application directory
    
.EXAMPLE
    # Run the viewer with no arguments to load settings from last session
    .\WpfJpegViewer.Paste.FIXSTART.ps1
    
.EXAMPLE
    # Open a specific JPEG file on startup
    .\WpfJpegViewer.Paste.FIXSTART.ps1 'C:\Pictures\photo.jpg'
    
.EXAMPLE
    # Open a folder containing JPEG files
    .\WpfJpegViewer.Paste.FIXSTART.ps1 'C:\Pictures\'
    
.NOTES
    REQUIRED ASSEMBLIES:
    • PresentationCore (WPF core)
    • PresentationFramework (WPF UI elements)
    • WindowsBase (WPF base classes)
    • System.Drawing (GDI+ imaging for JPEG metadata)
    
    SETTINGS PERSISTENCE:
    Application window state, file list, and UI layout are saved to:
    {ScriptRoot}\WpfJpegViewer.Settings.json
    
    MODIFICATION HISTORY:
    • Fixed by Claude Code - Bug fixes and improvements
    • Vibed by GitHub Copilot by Davis Lee - Code enhancements

.OUTPUTS
    This script creates and manages a WPF window application. No console output
    is produced under normal operation. Errors are handled gracefully with visual
    feedback in the status bar.

.LINK
    https://jpeg.org/jpeg/
    https://www.cipa.jp/std/documents/e/DC-008-Translation-2019-E.pdf
#>

# PARAMETER SECTION: Command-line arguments for startup behavior
param(
	# [switch] CommandLine - Reserved for future command-line mode (unused in current version)
	[switch]$CommandLine,
	
	# [string] ImageFile - Optional path to a JPEG file or folder to load on startup
	# If not provided, application loads last session state from settings
	[Parameter(Position = 0)]
	[string]$ImageFile,
	
	# [string[]] ExtraArgs - Catch-all for remaining command-line arguments (reserved for future use)
	[Parameter(ValueFromRemainingArguments = $true)]
	[string[]]$ExtraArgs
)

# =============================================================================
# ASSEMBLY LOADING & INITIALIZATION
# =============================================================================
# Load required .NET Framework assemblies for WPF and image processing
# These must be loaded before any WPF/System.Drawing code can execute

Add-Type -AssemblyName PresentationCore            # WPF core functionality (BitmapSource, TranslateTransform, etc)
Add-Type -AssemblyName PresentationFramework       # WPF UI controls (Window, Grid, Button, etc)
Add-Type -AssemblyName WindowsBase                 # WPF base classes (DependencyObject, DispatcherTimer, etc)
Add-Type -AssemblyName System.Drawing              # GDI+ for image processing and EXIF metadata manipulation

function Resolve-WebView2AssemblyPath {
	$candidates = @(
		(Join-Path $PSScriptRoot 'lib\Microsoft.Web.WebView2.Wpf.dll'),
		(Join-Path $env:USERPROFILE '.nuget\packages\microsoft.web.webview2\*\lib\net45\Microsoft.Web.WebView2.Wpf.dll'),
		(Join-Path $env:USERPROFILE '.nuget\packages\microsoft.web.webview2\*\lib\net462\Microsoft.Web.WebView2.Wpf.dll'),
		(Join-Path $env:USERPROFILE '.nuget\packages\microsoft.web.webview2\*\lib\net472\Microsoft.Web.WebView2.Wpf.dll')
	)

	$assemblyHits = @()
	foreach ($candidate in $candidates) {
		if ($candidate -match '[\*\?]') {
			$assemblyHits += Get-ChildItem -Path $candidate -File -ErrorAction SilentlyContinue
		} elseif (Test-Path -LiteralPath $candidate -PathType Leaf) {
			$assemblyHits += Get-Item -LiteralPath $candidate -ErrorAction SilentlyContinue
		}
	}

	if ($assemblyHits.Count -eq 0) { return $null }
	return ($assemblyHits | Sort-Object FullName -Descending | Select-Object -First 1).FullName
}

function Resolve-WebView2LoaderPath {
	$arch = if ([Environment]::Is64BitProcess) { 'x64' } else { 'x86' }
	$candidates = @(
		(Join-Path $PSScriptRoot 'lib\WebView2Loader.dll'),
		(Join-Path $PSScriptRoot "lib\\$arch\\WebView2Loader.dll"),
		(Join-Path $env:USERPROFILE ".nuget\\packages\\microsoft.web.webview2\\*\\runtimes\\win-$arch\\native\\WebView2Loader.dll")
	)

	$loaderHits = @()
	foreach ($candidate in $candidates) {
		if ($candidate -match '[\*\?]') {
			$loaderHits += Get-ChildItem -Path $candidate -File -ErrorAction SilentlyContinue
		} elseif (Test-Path -LiteralPath $candidate -PathType Leaf) {
			$loaderHits += Get-Item -LiteralPath $candidate -ErrorAction SilentlyContinue
		}
	}

	if ($loaderHits.Count -eq 0) { return $null }
	return ($loaderHits | Sort-Object FullName -Descending | Select-Object -First 1).FullName
}

function Import-NativeLibrary {
	param([Parameter(Mandatory = $true)][string]$Path)

	if (-not ([System.Management.Automation.PSTypeName]'Win32.NativeMethods').Type) {
		Add-Type -Namespace Win32 -Name NativeMethods -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("kernel32", SetLastError=true, CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
public static extern System.IntPtr LoadLibrary(string lpFileName);
"@
	}

	$ptr = [Win32.NativeMethods]::LoadLibrary($Path)
	return ($ptr -ne [IntPtr]::Zero)
}

function Initialize-WebView2Runtime {
	$script:IsWebView2Available = $false
	$script:WebView2AssemblyPath = Resolve-WebView2AssemblyPath
	if ([string]::IsNullOrWhiteSpace($script:WebView2AssemblyPath)) { return $false }

	try {
		Add-Type -Path $script:WebView2AssemblyPath -ErrorAction SilentlyContinue
	} catch {
		return $false
	}

	$script:WebView2LoaderPath = Resolve-WebView2LoaderPath
	if ([string]::IsNullOrWhiteSpace($script:WebView2LoaderPath)) { return $false }

	$loaderDir = Split-Path -Parent $script:WebView2LoaderPath
	if (-not [string]::IsNullOrWhiteSpace($loaderDir) -and -not ($env:PATH -split ';' | Where-Object { $_ -eq $loaderDir })) {
		$env:PATH = "$loaderDir;$env:PATH"
	}

	if (-not (Import-NativeLibrary -Path $script:WebView2LoaderPath)) { return $false }

	$script:IsWebView2Available = $true
	return $true
}

# =============================================================================
# ERROR HANDLING & SCRIPT DEFAULTS
# =============================================================================
# Enforce strict mode to catch common PowerShell scripting errors (undefined vars, null ops)
# Set error action to Stop so errors immediately halt execution (no silent failures)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# =============================================================================
# SETTINGS FILE PATHS
# =============================================================================
# Define paths for storing persistent application state (window size, last files, layout prefs)
# Primary path is WpfJpegViewer.Settings.json (new format)
# Legacy path is WpfJpegViewer.Prompts.Settings.json (for backward compatibility)

$script:SettingsPath = Join-Path -Path $PSScriptRoot -ChildPath 'WpfJpegViewer.Settings.json'
$script:LegacySettingsPath = Join-Path -Path $PSScriptRoot -ChildPath 'WpfJpegViewer.Prompts.Settings.json'

# =============================================================================
# UTILITY FUNCTIONS: Formatting & File Validation
# =============================================================================

# FUNCTION: Format-Bytes
# PURPOSE: Convert byte counts to human-readable format (B, KB, MB, GB, TB)
# EXAMPLE: Format-Bytes 1048576  →  "1.0 MB"
# NOTE: Uses binary (1024-based) units for consistency with storage industry standards
function Format-Bytes {
	param([long]$Bytes)

	if ($Bytes -lt 1KB) { return "$Bytes B" }
	if ($Bytes -lt 1MB) { return ('{0:N1} KB' -f ($Bytes / 1KB)) }
	if ($Bytes -lt 1GB) { return ('{0:N1} MB' -f ($Bytes / 1MB)) }
	if ($Bytes -lt 1TB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
	return ('{0:N2} TB' -f ($Bytes / 1TB))
}

# FUNCTION: Format-SizeForList
# PURPOSE: Format file size specifically for list view display (KB/MB only, no bytes)
# USED BY: File list item size display
# NOTE: Provides more compact display format than Format-Bytes for UI lists
function Format-SizeForList {
	param([long]$Bytes)

	if ($Bytes -lt 1MB) {
		return ('{0:N1} KB' -f ($Bytes / 1KB))
	}
	return ('{0:N2} MB' -f ($Bytes / 1MB))
}

# FUNCTION: Get-StandardResolutionName
# PURPOSE: Identify standard screen/video resolutions by dimensions
# RETURNS: [string] resolution name or empty string if not a standard resolution
# EXAMPLES: 640x480 → "VGA", 1920x1080 → "Full HD", 3840x2160 → "4K UHD"
function Get-StandardResolutionName {
	param(
		[int]$Width,
		[int]$Height
	)

	# Common standard resolutions (width x height)
	$resolutions = @{
		'320x240'   = 'QVGA'
		'640x480'   = 'VGA'
		'800x600'   = 'SVGA'
		'1024x768'  = 'XGA'
		'1280x720'  = 'HD 720p'
		'1280x800'  = 'WXGA'
		'1280x1024' = 'SXGA'
		'1366x768'  = 'WXGA'
		'1400x1050' = 'SXGA+'
		'1440x900'  = 'WXGA+'
		'1600x900'  = 'HD+'
		'1600x1200' = 'UXGA'
		'1680x1050' = 'WSXGA+'
		'1920x1080' = 'Full HD'
		'1920x1200' = 'WUXGA'
		'2048x1080' = '2K DCI'
		'2048x1536' = 'QXGA'
		'2560x1080' = 'UltraWide FHD'
		'2560x1440' = 'QHD/2K'
		'2560x1600' = 'WQXGA'
		'3440x1440' = 'UltraWide QHD'
		'3840x2160' = '4K UHD'
		'4096x2160' = '4K DCI'
		'5120x2880' = '5K'
		'7680x4320' = '8K UHD'
	}

	$key = "$Width`x$Height"
	if ($resolutions.ContainsKey($key)) {
		return $resolutions[$key]
	}

	return ''
}

# FUNCTION: Get-IsJpegPath
# PURPOSE: Validate if a file path has a JPEG extension (.jpg, .jpeg, or .jfif)
# RETURNS: [bool] $true if file has JPEG extension, $false otherwise
# NOTE: Case-insensitive regex matching
function Get-IsJpegPath {
	param([string]$Path)
	return ([IO.Path]::GetExtension($Path) -match '^\.(jpg|jpeg|jfif)$')
}

$null = Initialize-WebView2Runtime

function Get-IsSvgPath {
	param([string]$Path)
	return ([IO.Path]::GetExtension($Path) -match '^\.svg$')
}

function Get-ImageKind {
	param([string]$Path)

	$ext = [IO.Path]::GetExtension($Path)
	if ([string]::IsNullOrWhiteSpace($ext)) { return 'Unknown' }

	switch -Regex ($ext.ToLowerInvariant()) {
		'^\.(jpg|jpeg|jfif)$' { return 'Jpeg' }
		'^\.svg$' { return 'Svg' }
		default { return 'Unknown' }
	}
}

function Get-IsSupportedImagePath {
	param([string]$Path)

	$kind = Get-ImageKind -Path $Path
	return ($kind -ne 'Unknown')
}

function Get-SupportedImageFilesInDirectory {
	param([string]$DirectoryPath)

	if (-not (Test-Path -LiteralPath $DirectoryPath -PathType Container)) {
		return @()
	}

	return @(Get-ChildItem -LiteralPath $DirectoryPath -File -ErrorAction SilentlyContinue |
		Where-Object { Get-IsSupportedImagePath -Path $_.FullName } |
		Sort-Object Name)
}

function Convert-SvgLengthToNumber {
	param([string]$LengthText)

	if ([string]::IsNullOrWhiteSpace($LengthText)) { return $null }
	if ($LengthText -match '([-+]?\d+(\.\d+)?)') {
		return [double]$matches[1]
	}

	return $null
}

function Get-SvgDimensions {
	param([xml]$SvgXml)

	$result = [ordered]@{
		Width = $null
		Height = $null
	}

	if (-not $SvgXml -or -not $SvgXml.DocumentElement) {
		return [pscustomobject]$result
	}

	$root = $SvgXml.DocumentElement
	$width = Convert-SvgLengthToNumber -LengthText ([string]$root.GetAttribute('width'))
	$height = Convert-SvgLengthToNumber -LengthText ([string]$root.GetAttribute('height'))

	if (($null -eq $width -or $null -eq $height) -and $root.HasAttribute('viewBox')) {
		$parts = ([string]$root.GetAttribute('viewBox')).Trim() -split '\s+'
		if ($parts.Count -eq 4) {
			if ($null -eq $width) {
				try { $width = [double]$parts[2] } catch { }
			}
			if ($null -eq $height) {
				try { $height = [double]$parts[3] } catch { }
			}
		}
	}

	$result.Width = $width
	$result.Height = $height
	return [pscustomobject]$result
}

function Get-SvgComment {
	param([string]$Path)

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }

	try {
		[xml]$svgXml = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
		if (-not $svgXml -or -not $svgXml.DocumentElement) { return '' }

		$node = $svgXml.SelectSingleNode("//*[local-name()='viewerComment' and @prefix='x-viewer-comment:v1']")
		if ($node) {
			return [string]$node.InnerText
		}
	} catch {
		return ''
	}

	return ''
}

function Get-CommentSuffixedPath {
	param(
		[string]$Path,
		[bool]$HasComment
	)

	$dir = [IO.Path]::GetDirectoryName($Path)
	$ext = [IO.Path]::GetExtension($Path)
	$base = [IO.Path]::GetFileNameWithoutExtension($Path)
	$hasSuffix = $base.EndsWith('.note', [System.StringComparison]::OrdinalIgnoreCase)

	if ($HasComment -and -not $hasSuffix) {
		$base = "$base.note"
	} elseif (-not $HasComment -and $hasSuffix) {
		$base = $base.Substring(0, $base.Length - 5)
	}

	return (Join-Path -Path $dir -ChildPath ($base + $ext))
}

function Get-UniquePath {
	param([string]$Path)

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
		return $Path
	}

	$dir = [IO.Path]::GetDirectoryName($Path)
	$ext = [IO.Path]::GetExtension($Path)
	$base = [IO.Path]::GetFileNameWithoutExtension($Path)

	for ($i = 1; $i -le 999; $i++) {
		$candidate = Join-Path -Path $dir -ChildPath ("$base ($i)$ext")
		if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
			return $candidate
		}
	}

	throw "Unable to find an available file name for: $Path"
}

function Set-SvgComment {
	param(
		[string]$Path,
		[string]$CommentText
	)

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
		throw "File not found: $Path"
	}

	$comment = if ($null -ne $CommentText) { [string]$CommentText } else { '' }
	$hasComment = -not [string]::IsNullOrWhiteSpace($comment)

	[xml]$svgXml = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
	if (-not $svgXml -or -not $svgXml.DocumentElement) {
		throw "Invalid SVG XML: $Path"
	}

	$root = $svgXml.DocumentElement
	$metadataNode = $svgXml.SelectSingleNode("/*[local-name()='svg']/*[local-name()='metadata']")
	if (-not $metadataNode) {
		$metadataNode = $svgXml.CreateElement('metadata', $root.NamespaceURI)
		[void]$root.PrependChild($metadataNode)
	}

	$commentNode = $svgXml.SelectSingleNode("//*[local-name()='viewerComment' and @prefix='x-viewer-comment:v1']")
	if ($hasComment) {
		if (-not $commentNode) {
			$commentNode = $svgXml.CreateElement('viewerComment', $root.NamespaceURI)
			$attr = $svgXml.CreateAttribute('prefix')
			$attr.Value = 'x-viewer-comment:v1'
			[void]$commentNode.Attributes.Append($attr)
			[void]$metadataNode.AppendChild($commentNode)
		}

		$commentNode.RemoveAll()
		$prefixAttr = $svgXml.CreateAttribute('prefix')
		$prefixAttr.Value = 'x-viewer-comment:v1'
		[void]$commentNode.Attributes.Append($prefixAttr)
		$commentNode.InnerText = $comment
	} elseif ($commentNode -and $commentNode.ParentNode) {
		[void]$commentNode.ParentNode.RemoveChild($commentNode)
	}

	$settings = New-Object System.Xml.XmlWriterSettings
	$settings.Indent = $true
	$settings.OmitXmlDeclaration = $false
	$settings.Encoding = New-Object System.Text.UTF8Encoding($false)

	$tempPath = Join-Path -Path ([IO.Path]::GetDirectoryName($Path)) -ChildPath (([IO.Path]::GetFileNameWithoutExtension($Path)) + '.tmp.' + [Guid]::NewGuid().ToString('N') + '.svg')
	$writer = [System.Xml.XmlWriter]::Create($tempPath, $settings)
	try {
		$svgXml.Save($writer)
	} finally {
		if ($writer) { $writer.Dispose() }
	}

	$targetPath = Get-CommentSuffixedPath -Path $Path -HasComment $hasComment
	if ($targetPath -ieq $Path) {
		[IO.File]::Copy($tempPath, $Path, $true)
		Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
		return $Path
	}

	if (Test-Path -LiteralPath $targetPath -PathType Leaf) {
		$targetPath = Get-UniquePath -Path $targetPath
	}

	Move-Item -LiteralPath $tempPath -Destination $targetPath -Force
	Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
	return $targetPath
}

# FUNCTION: Get-JpegFilesInDirectory
# PURPOSE: Retrieve all JPEG files from a directory, sorted by name
# RETURNS: [FileInfo[]] array of JPEG files, sorted alphabetically
# NOTE: Returns empty array if directory doesn't exist or path is invalid
function Get-JpegFilesInDirectory {
	param([string]$DirectoryPath)

	if (-not (Test-Path -LiteralPath $DirectoryPath -PathType Container)) {
		return @()
	}

	return @(Get-ChildItem -LiteralPath $DirectoryPath -File -ErrorAction SilentlyContinue |
		Where-Object { $_.Extension -match '^\.(jpg|jpeg|jfif)$' } |
		Sort-Object Name)
}

# =============================================================================
# EXIF & JPEG COMMENT MANIPULATION
# =============================================================================
# Functions for reading, writing, and decoding JPEG metadata embedded in image files
# JPEG comments can be stored in multiple property ID formats (XPComment, UserComment, ImageDescription)
# This application supports multiple encoding formats (ASCII, Unicode, UTF-8)

# FUNCTION: Decode-ExifText
# PURPOSE: Intelligently decode EXIF text bytes that may use different character encodings
# STRATEGY: Try ASCII/Unicode prefix markers first, then attempt Unicode/UTF-8 decoding
# RETURNS: [string] decoded text, trimmed of null bytes and whitespace
# NOTE: Handles EXIF format where first 8 bytes may indicate encoding type
function Decode-ExifText {
	param([byte[]]$Bytes)

	if (-not $Bytes -or $Bytes.Length -eq 0) { return '' }

	$asciiPrefix = [System.Text.Encoding]::ASCII.GetString($Bytes, 0, [Math]::Min(8, $Bytes.Length))
	if ($asciiPrefix.StartsWith('ASCII')) {
		$text = [System.Text.Encoding]::ASCII.GetString($Bytes, 8, $Bytes.Length - 8)
		return $text.Trim([char]0, ' ')
	}

	if ($asciiPrefix.StartsWith('UNICODE')) {
		$text = [System.Text.Encoding]::Unicode.GetString($Bytes, 8, $Bytes.Length - 8)
		return $text.Trim([char]0, ' ')
	}

	try {
		$unicode = [System.Text.Encoding]::Unicode.GetString($Bytes).Trim([char]0, ' ')
		if ($unicode -match '[A-Za-z0-9]') { return $unicode }
	} catch {
	}

	try {
		return [System.Text.Encoding]::UTF8.GetString($Bytes).Trim([char]0, ' ')
	} catch {
		return ''
	}
}

# FUNCTION: Get-JpegComment
# PURPOSE: Extract comment text from JPEG image using multiple EXIF property fallbacks
# PRIORITY ORDER:
#   1. XPComment (0x9C9C) - Windows EXIF extended comment (Unicode format)
#   2. UserComment (0x9286) - Standard EXIF comment (may be ASCII/Unicode/UTF-8)
#   3. ImageDescription (0x010E) - TIFF tag for image description
# RETURNS: [string] extracted comment text, or empty string if no comment found
function Get-JpegComment {
	param([System.Drawing.Image]$Image)

	$comment = ''

	$propertyIds = @{
		XPComment       = 0x9C9C
		UserComment     = 0x9286
		ImageDescription = 0x010E
	}

	if ($Image.PropertyIdList -contains $propertyIds.XPComment) {
		$prop = $Image.GetPropertyItem($propertyIds.XPComment)
		$comment = [System.Text.Encoding]::Unicode.GetString($prop.Value).Trim([char]0, ' ')
		if ($comment) { return $comment }
	}

	if ($Image.PropertyIdList -contains $propertyIds.UserComment) {
		$prop = $Image.GetPropertyItem($propertyIds.UserComment)
		$comment = Decode-ExifText -Bytes $prop.Value
		if ($comment) { return $comment }
	}

	if ($Image.PropertyIdList -contains $propertyIds.ImageDescription) {
		$prop = $Image.GetPropertyItem($propertyIds.ImageDescription)
		$comment = Decode-ExifText -Bytes $prop.Value
		if ($comment) { return $comment }
	}

	return ''
}

# FUNCTION: Set-JpegComment
# PURPOSE: Embed or update JPEG comment metadata using EXIF properties
# DETAILS:
#   - Writes comment to both ImageDescription (0x010E) and XPComment (0x9C9C) for compatibility
#   - ImageDescription uses ASCII encoding (standard TIFF format)
#   - XPComment uses Unicode encoding (Windows EXIF extended property)
#   - Uses temp file + atomic replace pattern for safe file update
#   - Quality preserved at 100% during JPEG re-encoding
# RETURNS: Modifies file in-place; throws exception on failure
# IMPORTANT: Requires read/write permissions on target file
function Set-JpegComment {
	param(
		[string]$Path,
		[string]$CommentText
	)

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
		throw "File not found: $Path"
	}

	$comment = if ($null -ne $CommentText) { [string]$CommentText } else { '' }
	$img = $null
	$tempPath = Join-Path -Path ([IO.Path]::GetDirectoryName($Path)) -ChildPath (([IO.Path]::GetFileNameWithoutExtension($Path)) + '.tmp.' + [Guid]::NewGuid().ToString('N') + '.jpg')

	try {
		$img = [System.Drawing.Image]::FromFile($Path)

		$asciiCommentBytes = [System.Text.Encoding]::ASCII.GetBytes($comment + [char]0)
		$descProp = [System.Runtime.Serialization.FormatterServices]::GetUninitializedObject([System.Drawing.Imaging.PropertyItem])
		$descProp.Id = 0x010E
		$descProp.Type = 2
		$descProp.Len = $asciiCommentBytes.Length
		$descProp.Value = $asciiCommentBytes
		$img.SetPropertyItem($descProp)

		$xpCommentBytes = [System.Text.Encoding]::Unicode.GetBytes($comment + [char]0)
		$xpProp = [System.Runtime.Serialization.FormatterServices]::GetUninitializedObject([System.Drawing.Imaging.PropertyItem])
		$xpProp.Id = 0x9C9C
		$xpProp.Type = 1
		$xpProp.Len = $xpCommentBytes.Length
		$xpProp.Value = $xpCommentBytes
		$img.SetPropertyItem($xpProp)

		$jpegCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
		if (-not $jpegCodec) {
			throw 'JPEG encoder unavailable in System.Drawing on this machine.'
		}

		$encParams = New-Object System.Drawing.Imaging.EncoderParameters 1
		$encParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]100)
		$img.Save($tempPath, $jpegCodec, $encParams)
	} finally {
		if ($img) { $img.Dispose() }
	}

	try {
		[IO.File]::Copy($tempPath, $Path, $true)
	} finally {
		if (Test-Path -LiteralPath $tempPath) {
			Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
		}
	}
}

# FUNCTION: Test-JpegHasComment
# PURPOSE: Check if a JPEG file contains any comment metadata
# RETURNS: [bool] $true if comment exists and is not whitespace, $false otherwise
# NOTE: Safe wrapper that gracefully handles file read errors
function Test-JpegHasComment {
	param([string]$Path)

	$img = $null
	try {
		$img = [System.Drawing.Image]::FromFile($Path)
		$comment = Get-JpegComment -Image $img
		return (-not [string]::IsNullOrWhiteSpace($comment))
	} catch {
		return $false
	} finally {
		if ($img) { $img.Dispose() }
	}
}

# FUNCTION: Get-JpegListDetails
# PURPOSE: Extract key JPEG metadata for display in file list items
# RETURNS: [object] with properties: HasComment, CompressionRatio, CommentText, PixelWidth, PixelHeight, DpiDisplay, ResolutionName
# CALCULATION: CompressionRatio = raw_pixel_bytes / actual_file_bytes (e.g. "12.5:1" indicates 12.5x compression)
# NOTE: Handles decode errors gracefully by returning 'n/a' values
function Get-JpegListDetails {
	param([string]$Path)

	$details = [ordered]@{
		HasComment       = $false
		CompressionRatio = 'n/a'
		CommentText      = ''
		PixelWidth       = 'n/a'
		PixelHeight      = 'n/a'
		DpiDisplay       = 'n/a'
		ResolutionName   = ''
	}

	$img = $null
	try {
		$img = [System.Drawing.Image]::FromFile($Path)
		$details.PixelWidth = [string]$img.Width
		$details.PixelHeight = [string]$img.Height
		$details.DpiDisplay = ('{0:N1}' -f [double]$img.HorizontalResolution)

		# Detect standard resolution name
		$details.ResolutionName = Get-StandardResolutionName -Width $img.Width -Height $img.Height

		$comment = Get-JpegComment -Image $img
		$details.HasComment = (-not [string]::IsNullOrWhiteSpace($comment))
		$details.CommentText = if ($details.HasComment) { $comment } else { '' }

		$fileLen = (Get-Item -LiteralPath $Path -ErrorAction Stop).Length
		if ($fileLen -gt 0 -and $img.Width -gt 0 -and $img.Height -gt 0) {
			$rawBytes = [double]$img.Width * [double]$img.Height * 3.0
			$ratio = $rawBytes / [double]$fileLen
			if ([double]::IsInfinity($ratio) -or [double]::IsNaN($ratio)) {
				$details.CompressionRatio = 'n/a'
			} else {
				$details.CompressionRatio = ('{0:N1}:1' -f $ratio)
			}
		}
	} catch {
	} finally {
		if ($img) { $img.Dispose() }
	}

	return $details
}

# =============================================================================
# PROPERTY GRID & METADATA DISPLAY
# =============================================================================

# FUNCTION: Add-PropRow
# PURPOSE: Add a single metadata property row to the properties grid collection
# PARAMETERS:
#   - Collection: ObservableCollection to add row to
#   - Property: Property name/label
#   - Value: Property value (displayed text)
#   - IsUrl: Flag indicating if value should be rendered as clickable hyperlink
#   - Url: Actual URL to navigate to when hyperlink clicked
# USAGE: Used during metadata table initialization and updates
function Add-PropRow {
	param(
		[System.Collections.ObjectModel.ObservableCollection[object]]$Collection,
		[string]$Property,
		[string]$Value,
		[bool]$IsUrl = $false,
		[string]$Url = ''
	)

	$Collection.Add([pscustomobject]@{
		Property = $Property
		Value    = $Value
		IsUrl    = $IsUrl
		Url      = $Url
	})
}

# FUNCTION: New-PropRowObject
# PURPOSE: Create a new property row object for metadata grid (factory function)
# RETURNS: [pscustomobject] with Property, Value, IsUrl, Url properties
# NOTE: Avoids multiple .Add() calls and enables Insert() operations
function New-PropRowObject {
	param(
		[string]$Property,
		[string]$Value,
		[bool]$IsUrl = $false,
		[string]$Url = ''
	)

	return [pscustomobject]@{
		Property = $Property
		Value    = $Value
		IsUrl    = $IsUrl
		Url      = $Url
	}
}

# FUNCTION: Get-JpegMetadataRows
# PURPOSE: Extract all JPEG metadata and create property grid rows
# DETAILS:
#   - Builds ordered list of file properties (name, path, size, dates)
#   - Loads image metadata (dimensions, DPI, format)
#   - Extracts comment text and auto-detects URLs using regex
#   - Comment URLs are inserted after filename and before other properties
#   - Returns both rows collection and raw comment text for further processing
# RETURNS: [object] with Rows=[ObservableCollection] and Comment=[string]
# NOTE: Gracefully handles missing/corrupted image files by skipping EXIF extraction
function Get-JpegMetadataRows {
	param([string]$Path)

	$rows = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
	$comment = ''
	$urlRegex = [regex]'https?://[^\s"''<>)]+'

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
		return [pscustomobject]@{ Rows = $rows; Comment = '' }
	}

	$fileInfo = Get-Item -LiteralPath $Path
	Add-PropRow -Collection $rows -Property 'File Name' -Value $fileInfo.Name
	Add-PropRow -Collection $rows -Property 'Comment Source' -Value 'EXIF metadata'
	Add-PropRow -Collection $rows -Property 'Full Path' -Value $fileInfo.FullName
	Add-PropRow -Collection $rows -Property 'File Size' -Value (Format-Bytes $fileInfo.Length)
	Add-PropRow -Collection $rows -Property 'Date Created' -Value $fileInfo.CreationTime.ToString('yyyy-MM-dd HH:mm:ss')
	Add-PropRow -Collection $rows -Property 'Date Modified' -Value $fileInfo.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')

	$img = $null
	try {
		$img = [System.Drawing.Image]::FromFile($Path)
		Add-PropRow -Collection $rows -Property 'Pixel Width' -Value ([string]$img.Width)
		Add-PropRow -Collection $rows -Property 'Pixel Height' -Value ([string]$img.Height)
		Add-PropRow -Collection $rows -Property 'Horizontal DPI' -Value ([string]$img.HorizontalResolution)
		Add-PropRow -Collection $rows -Property 'Vertical DPI' -Value ([string]$img.VerticalResolution)
		Add-PropRow -Collection $rows -Property 'Raw Format' -Value $img.RawFormat.ToString()

		$comment = Get-JpegComment -Image $img
	} catch {
		Add-PropRow -Collection $rows -Property 'Image Read Error' -Value $_.Exception.Message
	} finally {
		if ($img) { $img.Dispose() }
	}

	$urlMatches = @()
	if (-not [string]::IsNullOrWhiteSpace($comment)) {
		$urlMatches = @($urlRegex.Matches($comment))
	}

	$insertIndex = 1
	if ($urlMatches.Count -gt 0) {
		$urlIndex = 1
		foreach ($match in $urlMatches) {
			$url = [string]$match.Value
			$rows.Insert($insertIndex, (New-PropRowObject -Property ("Comment URL $urlIndex") -Value $url -IsUrl $true -Url $url))
			$insertIndex++
			$urlIndex++
		}
	} else {
		$rows.Insert($insertIndex, (New-PropRowObject -Property 'Comment URL 1' -Value 'None' -IsUrl $false -Url ''))
	}

	return [pscustomobject]@{
		Rows    = $rows
		Comment = $comment
	}
}

function Get-SvgMetadataRows {
	param([string]$Path)

	$rows = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
	$comment = ''
	$urlRegex = [regex]'https?://[^\s"''<>)]+'

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
		return [pscustomobject]@{ Rows = $rows; Comment = '' }
	}

	$fileInfo = Get-Item -LiteralPath $Path
	Add-PropRow -Collection $rows -Property 'File Name' -Value $fileInfo.Name
	Add-PropRow -Collection $rows -Property 'Comment Source' -Value 'SVG metadata (x-viewer-comment:v1)'
	Add-PropRow -Collection $rows -Property 'Full Path' -Value $fileInfo.FullName
	Add-PropRow -Collection $rows -Property 'File Size' -Value (Format-Bytes $fileInfo.Length)
	Add-PropRow -Collection $rows -Property 'Date Created' -Value $fileInfo.CreationTime.ToString('yyyy-MM-dd HH:mm:ss')
	Add-PropRow -Collection $rows -Property 'Date Modified' -Value $fileInfo.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
	Add-PropRow -Collection $rows -Property 'Format' -Value 'SVG'

	try {
		[xml]$svgXml = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
		$dims = Get-SvgDimensions -SvgXml $svgXml
		if ($dims.Width) { Add-PropRow -Collection $rows -Property 'Pixel Width' -Value ([string][Math]::Round([double]$dims.Width, 1)) }
		if ($dims.Height) { Add-PropRow -Collection $rows -Property 'Pixel Height' -Value ([string][Math]::Round([double]$dims.Height, 1)) }
		$comment = Get-SvgComment -Path $Path
	} catch {
		Add-PropRow -Collection $rows -Property 'SVG Read Error' -Value $_.Exception.Message
	}

	$foundUrls = @()
	if (-not [string]::IsNullOrWhiteSpace($comment)) {
		$foundUrls = @($urlRegex.Matches($comment))
	}

	$insertIndex = 1
	if ($foundUrls.Count -gt 0) {
		$urlIndex = 1
		foreach ($match in $foundUrls) {
			$url = [string]$match.Value
			$rows.Insert($insertIndex, (New-PropRowObject -Property ("Comment URL $urlIndex") -Value $url -IsUrl $true -Url $url))
			$insertIndex++
			$urlIndex++
		}
	} else {
		$rows.Insert($insertIndex, (New-PropRowObject -Property 'Comment URL 1' -Value 'None' -IsUrl $false -Url ''))
	}

	return [pscustomobject]@{
		Rows    = $rows
		Comment = $comment
	}
}

function Get-ImageMetadataRows {
	param([string]$Path)

	$kind = Get-ImageKind -Path $Path
	switch ($kind) {
		'Jpeg' { return Get-JpegMetadataRows -Path $Path }
		'Svg' { return Get-SvgMetadataRows -Path $Path }
		default {
			$rows = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
			Add-PropRow -Collection $rows -Property 'Unsupported Type' -Value ([IO.Path]::GetExtension($Path))
			return [pscustomobject]@{ Rows = $rows; Comment = '' }
		}
	}
}

function Get-ImageListDetails {
	param([string]$Path)

	$kind = Get-ImageKind -Path $Path
	if ($kind -eq 'Jpeg') {
		return Get-JpegListDetails -Path $Path
	}

	if ($kind -eq 'Svg') {
		$details = [ordered]@{
			HasComment       = $false
			CompressionRatio = 'n/a'
			CommentText      = ''
			PixelWidth       = 'n/a'
			PixelHeight      = 'n/a'
			DpiDisplay       = 'Vector'
			ResolutionName   = ''
		}

		try {
			$details.CommentText = Get-SvgComment -Path $Path
			$details.HasComment = -not [string]::IsNullOrWhiteSpace($details.CommentText)
			[xml]$svgXml = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
			$dims = Get-SvgDimensions -SvgXml $svgXml
			if ($dims.Width) { $details.PixelWidth = [string][Math]::Round([double]$dims.Width) }
			if ($dims.Height) { $details.PixelHeight = [string][Math]::Round([double]$dims.Height) }
		} catch {
		}

		return $details
	}

	return [ordered]@{
		HasComment       = $false
		CompressionRatio = 'n/a'
		CommentText      = ''
		PixelWidth       = 'n/a'
		PixelHeight      = 'n/a'
		DpiDisplay       = 'n/a'
		ResolutionName   = ''
	}
}

function Set-ImageComment {
	param(
		[string]$Path,
		[string]$CommentText
	)

	$kind = Get-ImageKind -Path $Path
	switch ($kind) {
		'Jpeg' {
			Set-JpegComment -Path $Path -CommentText $CommentText
			return $Path
		}
		'Svg' {
			return (Set-SvgComment -Path $Path -CommentText $CommentText)
		}
		default {
			throw "Unsupported image type for comment save: $Path"
		}
	}
}

function New-SvgBitmapPreviewTempPath {
	param([string]$SvgPath)

	$cacheRoot = Join-Path $env:TEMP 'WpfJpegViewer-SvgBitmapCache'
	if (-not (Test-Path -LiteralPath $cacheRoot -PathType Container)) {
		$null = New-Item -ItemType Directory -Path $cacheRoot -Force
	}

	$baseName = [IO.Path]::GetFileNameWithoutExtension($SvgPath)
	if ([string]::IsNullOrWhiteSpace($baseName)) { $baseName = 'svg-preview' }
	$safeBase = ($baseName -replace '[^a-zA-Z0-9\-_]', '_')
	if ([string]::IsNullOrWhiteSpace($safeBase)) { $safeBase = 'svg-preview' }
	$uniqueName = ('{0}-{1}.jpg' -f $safeBase, [Guid]::NewGuid().ToString('N'))
	return (Join-Path $cacheRoot $uniqueName)
}

function Register-SvgBitmapPreviewTempFile {
	param([string]$Path)

	if ([string]::IsNullOrWhiteSpace($Path)) { return }
	$script:SvgBitmapTempFiles[$Path.ToLowerInvariant()] = $Path
}

function Remove-SvgBitmapPreviewTempFile {
	param([string]$Path)

	if ([string]::IsNullOrWhiteSpace($Path)) { return }

	$key = $Path.ToLowerInvariant()
	if ($script:SvgBitmapTempFiles.ContainsKey($key)) {
		$null = $script:SvgBitmapTempFiles.Remove($key)
	}

	if (Test-Path -LiteralPath $Path -PathType Leaf) {
		Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
	}
}

function Remove-AllSvgBitmapPreviewTempFiles {
	if (-not $script:SvgBitmapTempFiles) { return }
	$paths = @($script:SvgBitmapTempFiles.Values)
	$script:SvgBitmapTempFiles.Clear()
	foreach ($path in $paths) {
		if ([string]::IsNullOrWhiteSpace($path)) { continue }
		if (Test-Path -LiteralPath $path -PathType Leaf) {
			Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
		}
	}
}

function Convert-PngToJpeg {
	param(
		[string]$PngPath,
		[string]$JpegPath
	)

	$pngBitmap = $null
	$jpgBitmap = $null
	$gfx = $null
	try {
		$pngBitmap = [System.Drawing.Image]::FromFile($PngPath)
		$jpgBitmap = New-Object System.Drawing.Bitmap $pngBitmap.Width, $pngBitmap.Height
		$gfx = [System.Drawing.Graphics]::FromImage($jpgBitmap)
		$gfx.Clear([System.Drawing.Color]::White)
		$gfx.DrawImage($pngBitmap, 0, 0, $pngBitmap.Width, $pngBitmap.Height)

		$jpegCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
		if (-not $jpegCodec) {
			throw 'JPEG encoder unavailable in System.Drawing on this machine.'
		}

		$encParams = New-Object System.Drawing.Imaging.EncoderParameters 1
		$encParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]98)
		$jpgBitmap.Save($JpegPath, $jpegCodec, $encParams)
	} finally {
		if ($gfx) { $gfx.Dispose() }
		if ($jpgBitmap) { $jpgBitmap.Dispose() }
		if ($pngBitmap) { $pngBitmap.Dispose() }
	}
}

function Try-ConvertSvgToBitmapWithEdge {
	param(
		[string]$SvgPath,
		[string]$TargetJpegPath
	)

	$edgePath = $null
	$edgeCandidates = @(
		(Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
		(Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe')
	)

	foreach ($candidate in $edgeCandidates) {
		if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
			$edgePath = $candidate
			break
		}
	}

	if (-not $edgePath) {
		$edgeCmd = Get-Command msedge.exe -ErrorAction SilentlyContinue
		if ($edgeCmd -and $edgeCmd.Path) {
			$edgePath = $edgeCmd.Path
		}
	}

	if (-not $edgePath) { return $false }

	$tempPng = Join-Path $env:TEMP (([IO.Path]::GetFileNameWithoutExtension($TargetJpegPath)) + '-' + [Guid]::NewGuid().ToString('N') + '.png')
	$tempUserDataDir = Join-Path $env:TEMP ('WpfJpegViewer-EdgeHeadless-' + [Guid]::NewGuid().ToString('N'))
	try {
		$null = New-Item -ItemType Directory -Path $tempUserDataDir -Force

		[xml]$svgXml = Get-Content -LiteralPath $SvgPath -Raw -Encoding UTF8
		$dims = Get-SvgDimensions -SvgXml $svgXml
		$w = if ($dims.Width -and $dims.Width -gt 0) { [int][Math]::Round([double]$dims.Width) } else { 1600 }
		$h = if ($dims.Height -and $dims.Height -gt 0) { [int][Math]::Round([double]$dims.Height) } else { 1200 }
		$w = [Math]::Max(320, [Math]::Min(4096, $w))
		$h = [Math]::Max(240, [Math]::Min(4096, $h))

		$svgUri = (New-Object System.Uri($SvgPath)).AbsoluteUri
		$args = @(
			'--headless=new',
			'--disable-gpu',
			'--hide-scrollbars',
			'--run-all-compositor-stages-before-draw',
			'--enable-logging=stderr',
			'--log-level=3',
			'--disable-logging',
			"--user-data-dir=$tempUserDataDir",
			'--no-first-run',
			'--no-default-browser-check',
			"--window-size=$w,$h",
			"--screenshot=$tempPng",
			$svgUri
		)

		$proc = Start-Process -FilePath $edgePath -ArgumentList $args -WindowStyle Hidden -PassThru -Wait -ErrorAction Stop
		if ($proc.ExitCode -ne 0) { return $false }
		if (-not (Test-Path -LiteralPath $tempPng -PathType Leaf)) { return $false }

		Convert-PngToJpeg -PngPath $tempPng -JpegPath $TargetJpegPath
		return (Test-Path -LiteralPath $TargetJpegPath -PathType Leaf)
	} catch {
		return $false
	} finally {
		if (Test-Path -LiteralPath $tempPng -PathType Leaf) {
			Remove-Item -LiteralPath $tempPng -Force -ErrorAction SilentlyContinue
		}
		if (Test-Path -LiteralPath $tempUserDataDir -PathType Container) {
			Remove-Item -LiteralPath $tempUserDataDir -Recurse -Force -ErrorAction SilentlyContinue
		}
	}
}

function Convert-SvgToBitmapPreview {
	param(
		[string]$SvgPath,
		[string]$TargetJpegPath
	)

	if (-not (Test-Path -LiteralPath $SvgPath -PathType Leaf)) {
		throw "SVG file not found: $SvgPath"
	}

	# Try Edge headless rendering first (much faster and doesn't block UI)
	if (Try-ConvertSvgToBitmapWithEdge -SvgPath $SvgPath -TargetJpegPath $TargetJpegPath) {
		$svgComment = Get-SvgComment -Path $SvgPath
		Set-JpegComment -Path $TargetJpegPath -CommentText $svgComment
		return
	}

	# FALLBACK: If Edge headless fails, just throw an error instead of blocking UI
	# The old WebBrowser + Application.Run() approach causes UI lockups
	throw "SVG bitmap preview requires Microsoft Edge. Edge headless rendering failed or Edge is not installed. Please use native SVG viewing mode (uncheck 'Enable Bitmap view for SVG' in About dialog)."
}

function Get-SvgZoomScript {
	param(
		[double]$Zoom,
		[ValidateSet('Fit', 'FitWidth', 'FitHeight', 'Custom')][string]$Mode = 'Fit'
	)

	$zoomSafe = [Math]::Max(0.05, [Math]::Min(20.0, $Zoom))
	$fit = if ($Mode -eq 'Custom') { 'none' } else { [string]$Mode }

	return @"
(function() {
  try {
    var root = document.documentElement;
    var body = document.body;
    if (!root || !body) { return 'missing-dom'; }

    root.style.margin = '0';
    root.style.padding = '0';
    body.style.margin = '0';
    body.style.padding = '0';
    body.style.overflow = 'auto';
    body.style.background = '#000';

    var zoom = $zoomSafe;
    body.style.zoom = (zoom * 100).toFixed(2) + '%';

    var svg = document.querySelector('svg');
    if (svg) {
      svg.style.display = 'block';
      svg.style.margin = '0';
      svg.style.padding = '0';
      svg.style.maxWidth = 'none';
      svg.style.maxHeight = 'none';

      var fitMode = '$fit';
      if (fitMode === 'FitWidth') {
        svg.style.width = '100%';
        svg.style.height = 'auto';
      } else if (fitMode === 'FitHeight') {
        svg.style.width = 'auto';
        svg.style.height = '100%';
      } else if (fitMode === 'Fit') {
        svg.style.width = '100%';
        svg.style.height = '100%';
      } else {
        svg.style.width = '';
        svg.style.height = '';
      }
    }

    return 'ok';
  } catch (e) {
    return 'error:' + (e && e.message ? e.message : e);
  }
})();
"@
}

function Invoke-SvgWebScript {
	param([Parameter(Mandatory = $true)][string]$Script)

	if (-not $svgViewer) { return $false }
	if (-not $script:IsWebView2Available) { return $false }
	if (-not $svgViewer.CoreWebView2) { return $false }

	try {
		$task = $svgViewer.ExecuteScriptAsync($Script)
		if ($task) {
			$null = $task.GetAwaiter().GetResult()
		}
		return $true
	} catch {
		return $false
	}
}

function Set-SvgBrowserZoom {
	if (-not $svgViewer) { return }
	if ([string]::IsNullOrWhiteSpace($script:CurrentSvgPath)) { return }
	if (-not $script:IsSvgBrowserZoomSupported) { return }

	$ok = Invoke-SvgWebScript -Script (Get-SvgZoomScript -Zoom $script:CurrentSvgZoom -Mode $script:ZoomMode)
	if (-not $ok) {
		$script:IsSvgBrowserZoomSupported = $false
		Update-ViewerToolbarForCurrentImage
		$txtZoom.Text = 'Zoom: external (Edge)'
	}
}

function Test-SvgBrowserZoomSupport {
	if (-not $svgViewer) { return $false }
	if (-not $script:IsWebView2Available) { return $false }
	if (-not $svgViewer.CoreWebView2) { return $false }

	$probe = @"
(function() {
  try {
    if (!document || !document.body || !document.body.style) { return 'no'; }
    var oldZoom = document.body.style.zoom || '';
    document.body.style.zoom = '101%';
    var applied = document.body.style.zoom || '';
    document.body.style.zoom = oldZoom;
    return applied ? 'yes' : 'no';
  } catch (e) {
    return 'no';
  }
})();
"@

	try {
		$task = $svgViewer.ExecuteScriptAsync($probe)
		$result = $task.GetAwaiter().GetResult()
		return (($result -replace '"', '') -eq 'yes')
	} catch {
		return $false
	}
}

function Fit-SvgInBrowser {
	param(
		[ValidateSet('Fit', 'FitWidth', 'FitHeight')][string]$Mode = 'Fit'
	)

	if (-not $svgViewer) { return }
	if ([string]::IsNullOrWhiteSpace($script:CurrentSvgPath)) { return }
	if (-not $script:IsSvgBrowserZoomSupported) { return }

	$script:CurrentSvgZoom = 1.0
	$ok = Invoke-SvgWebScript -Script (Get-SvgZoomScript -Zoom $script:CurrentSvgZoom -Mode $Mode)
	if (-not $ok) {
		$script:IsSvgBrowserZoomSupported = $false
		Update-ViewerToolbarForCurrentImage
		$txtZoom.Text = 'Zoom: external (Edge)'
	}
}

function Get-SvgLensScript {
	param(
		[switch]$Enable,
		[double]$Zoom = 2.0,
		[int]$Size = 220
	)

	$zoomSafe = [Math]::Max(1.0, [Math]::Min(12.0, $Zoom))
	$sizeSafe = [Math]::Max(100, [Math]::Min(520, $Size))
	$enableFlag = if ($Enable) { 'true' } else { 'false' }

	return @"
(function() {
  try {
    var zoom = $zoomSafe;
    var lensSize = $sizeSafe;
    var enabled = $enableFlag;
    var root = document.documentElement;
    var body = document.body;
    var svg = document.querySelector('svg');
    if (!root || !body || !svg) { return 'no-svg'; }

    root.style.margin = '0';
    body.style.margin = '0';

    function ensureLens(){
      var lens = document.getElementById('svgLens');
      if (!lens) {
        lens = document.createElement('div');
        lens.id = 'svgLens';
        lens.style.position = 'fixed';
        lens.style.pointerEvents = 'none';
        lens.style.borderRadius = '999px';
        lens.style.border = '2px solid #93C5FD';
        lens.style.boxShadow = '0 10px 30px rgba(0,0,0,.45), inset 0 0 0 1px rgba(255,255,255,.35)';
        lens.style.zIndex = '2147483646';
        lens.style.overflow = 'hidden';
        lens.style.background = '#000';

        var content = document.createElement('div');
        content.id = 'svgLensContent';
        content.style.position = 'absolute';
        content.style.left = '0';
        content.style.top = '0';
        content.style.transformOrigin = '0 0';
        content.style.pointerEvents = 'none';

        var clone = svg.cloneNode(true);
        clone.id = 'svgLensClone';
        clone.style.display = 'block';
        clone.style.margin = '0';
        clone.style.padding = '0';
        clone.style.width = (svg.clientWidth || svg.getBoundingClientRect().width || 1) + 'px';
        clone.style.height = (svg.clientHeight || svg.getBoundingClientRect().height || 1) + 'px';
        content.appendChild(clone);
        lens.appendChild(content);
        document.body.appendChild(lens);
      }
      return lens;
    }

    function removeLens(){
      var lens = document.getElementById('svgLens');
      if (lens && lens.parentNode) {
        lens.parentNode.removeChild(lens);
      }
    }

    if (!enabled) {
      removeLens();
      window.__svgLensEnabled = false;
      return 'disabled';
    }

    var lens = ensureLens();
    var content = document.getElementById('svgLensContent');
    if (!lens || !content) { return 'no-lens'; }

    lens.style.width = lensSize + 'px';
    lens.style.height = lensSize + 'px';
    content.style.transform = 'scale(' + zoom + ')';

    if (!window.__svgLensMouseMoveBound) {
      window.addEventListener('mousemove', function(ev) {
        if (!window.__svgLensEnabled) { return; }
        var x = ev.clientX;
        var y = ev.clientY;
        var half = lensSize / 2;

        lens.style.left = (x - half) + 'px';
        lens.style.top = (y - half) + 'px';

        var svgRect = svg.getBoundingClientRect();
        var localX = x - svgRect.left;
        var localY = y - svgRect.top;

        content.style.left = (half - (localX * zoom)) + 'px';
        content.style.top = (half - (localY * zoom)) + 'px';
      }, true);
      window.__svgLensMouseMoveBound = true;
    }

    window.__svgLensEnabled = true;
    window.__svgLensZoom = zoom;
    window.__svgLensSize = lensSize;
    return 'enabled';
  } catch (e) {
    return 'error:' + (e && e.message ? e.message : e);
  }
})();
"@
}

function Set-SvgLensState {
	param([bool]$Enable)

	if (-not $script:IsWebView2Available -or -not $svgViewer -or -not $svgViewer.CoreWebView2) {
		$script:IsSvgLensActive = $false
		return
	}

	$ok = Invoke-SvgWebScript -Script (Get-SvgLensScript -Enable:([bool]$Enable) -Zoom $script:SvgLensZoom -Size $script:SvgLensSize)
	$script:IsSvgLensActive = ($ok -and $Enable)

	if ($btnSvgMagnifier) {
		$btnSvgMagnifier.Content = if ($script:IsSvgLensActive) { 'Lens Off' } else { 'Lens On' }
	}
}

function Update-SvgLensZoom {
	if (-not $script:IsSvgLensActive) { return }
	Set-SvgLensState -Enable $true
}

# FUNCTION: Get-AncestorOfType
# PURPOSE: Walk up the WPF visual tree to find first parent control of specified type
# USED FOR: Context menu right-click handling in ListView items
# RETURNS: [object] first ancestor of TargetType or $null if not found
function Get-AncestorOfType {
	param(
		[System.Windows.DependencyObject]$Start,
		[Type]$TargetType
	)

	$current = $Start
	while ($current -and -not $TargetType.IsInstanceOfType($current)) {
		$current = [System.Windows.Media.VisualTreeHelper]::GetParent($current)
	}
	return $current
}

# =============================================================================
# APPLICATION SETTINGS MANAGEMENT
# =============================================================================

# FUNCTION: Get-DefaultSettings
# PURPOSE: Return default settings structure for application initialization
# CONTAINS:
#   - Window position, size, and state (Normal/Maximized/Minimized)
#   - Debug, About, and Paste dialog window positions
#   - Last opened file list and selected file
#   - Last used copy format (Text/CSV/TSV/PSObject)
# RETURNS: [ordered hashtable] with default values (window at NaN, default dims)
function Get-DefaultSettings {
	return [ordered]@{
		Window = [ordered]@{
			Left   = [double]::NaN
			Top    = [double]::NaN
			Width  = 1400
			Height = 900
			State  = 'Normal'
		}
		DebugWindow = [ordered]@{
			Left   = [double]::NaN
			Top    = [double]::NaN
			Width  = 420
			Height = 595
		}
		AboutWindow = [ordered]@{
			Left   = [double]::NaN
			Top    = [double]::NaN
			Width  = 620
			Height = 462
		}
		PasteWindow = [ordered]@{
			Left   = [double]::NaN
			Top    = [double]::NaN
			Width  = 660
			Height = 560
		}
		LastFiles        = @()
		LastSelectedFile = ''
		LastCopyFormat   = 'Text'
		SvgBitmapPreviewEnabled = $false
	}
}

# FUNCTION: Read-ViewerSettings
# PURPOSE: Load application settings from JSON file (or use defaults)
# STRATEGY:
#   1. Check primary settings path
#   2. Fall back to legacy settings path if primary not found
#   3. Parse JSON and merge with defaults (preserves unknown settings)
#   4. Return defaults if file missing or parse fails
# RETURNS: [hashtable] with loaded/merged settings
# NOTE: Graceful degradation ensures app never fails to start due to bad settings
function Read-ViewerSettings {
	$effectiveSettingsPath = $script:SettingsPath
	if (-not (Test-Path -LiteralPath $effectiveSettingsPath -PathType Leaf)) {
		if (Test-Path -LiteralPath $script:LegacySettingsPath -PathType Leaf) {
			$effectiveSettingsPath = $script:LegacySettingsPath
		} else {
			return Get-DefaultSettings
		}
	}

	if (-not (Test-Path -LiteralPath $effectiveSettingsPath -PathType Leaf)) {
		return Get-DefaultSettings
	}

	try {
		$raw = Get-Content -LiteralPath $effectiveSettingsPath -Raw -ErrorAction Stop
		if ([string]::IsNullOrWhiteSpace($raw)) {
			return Get-DefaultSettings
		}

		$parsed = $raw | ConvertFrom-Json -ErrorAction Stop
		$defaults = Get-DefaultSettings

		if ($parsed.Window) {
			$defaults.Window.Left = [double]$parsed.Window.Left
			$defaults.Window.Top = [double]$parsed.Window.Top
			$defaults.Window.Width = [double]$parsed.Window.Width
			$defaults.Window.Height = [double]$parsed.Window.Height
			$defaults.Window.State = [string]$parsed.Window.State
		}

		if ($parsed.DebugWindow) {
			$defaults.DebugWindow.Left = [double]$parsed.DebugWindow.Left
			$defaults.DebugWindow.Top = [double]$parsed.DebugWindow.Top
			$defaults.DebugWindow.Width = [double]$parsed.DebugWindow.Width
			$defaults.DebugWindow.Height = [double]$parsed.DebugWindow.Height
		}

		if ($parsed.AboutWindow) {
			$defaults.AboutWindow.Left = [double]$parsed.AboutWindow.Left
			$defaults.AboutWindow.Top = [double]$parsed.AboutWindow.Top
			$defaults.AboutWindow.Width = [double]$parsed.AboutWindow.Width
			$defaults.AboutWindow.Height = [double]$parsed.AboutWindow.Height
		}

		if ($parsed.PasteWindow) {
			$defaults.PasteWindow.Left = [double]$parsed.PasteWindow.Left
			$defaults.PasteWindow.Top = [double]$parsed.PasteWindow.Top
			$defaults.PasteWindow.Width = [double]$parsed.PasteWindow.Width
			$defaults.PasteWindow.Height = [double]$parsed.PasteWindow.Height
		}

		if ($parsed.LastFiles) {
			$defaults.LastFiles = @($parsed.LastFiles)
		}

		if ($parsed.LastSelectedFile) {
			$defaults.LastSelectedFile = [string]$parsed.LastSelectedFile
		}

		if ($parsed.LastCopyFormat) {
			$defaults.LastCopyFormat = [string]$parsed.LastCopyFormat
		}

		if ($null -ne $parsed.SvgBitmapPreviewEnabled) {
			$defaults.SvgBitmapPreviewEnabled = [bool]$parsed.SvgBitmapPreviewEnabled
		}

		return $defaults
	} catch {
		return Get-DefaultSettings
	}
}

# FUNCTION: Write-ViewerSettings
# PURPOSE: Persist current application state to JSON settings file
# UPDATES:
#   - Current window position, size, and state (handles minimized/maximized)
#   - All dialog window positions (Debug, About, Paste)
#   - Current file list and selected file
#   - Last used copy format for properties export
# DETAILS:
#   - If window is maximized/minimized, uses RestoreBounds instead of current position
#   - Filters file list to only include files that still exist on disk
#   - Saves to UTF-8 JSON with 6-level depth for complex nested structures
#   - Gracefully ignores errors (silent failure to avoid disrupting app shutdown)
# RETURNS: None (side effect: writes to disk)
function Write-ViewerSettings {
	param(
		[hashtable]$Settings,
		[System.Windows.Window]$Window,
		[System.Collections.IEnumerable]$CurrentFiles,
		[string]$SelectedFile,
		[string]$CopyFormat,
		[System.Windows.Window]$DebugWindow,
		[System.Windows.Window]$AboutWindow,
		[System.Windows.Window]$PasteWindow
	)

	$windowToSave = if ($Window.WindowState -eq 'Normal') { $Window } else { $Window.RestoreBounds }

	$Settings.Window.Left = [double]$windowToSave.Left
	$Settings.Window.Top = [double]$windowToSave.Top
	$Settings.Window.Width = [double]$windowToSave.Width
	$Settings.Window.Height = [double]$windowToSave.Height
	$Settings.Window.State = [string]$Window.WindowState

	$last = New-Object System.Collections.Generic.List[string]
	foreach ($f in $CurrentFiles) {
		if ($f -and $f.FullPath -and (Test-Path -LiteralPath $f.FullPath -PathType Leaf)) {
			[void]$last.Add([string]$f.FullPath)
		}
	}

	$Settings.LastFiles = $last.ToArray()
	$Settings.LastSelectedFile = if ($SelectedFile) { $SelectedFile } else { '' }
	$Settings.LastCopyFormat = if ($CopyFormat) { $CopyFormat } else { 'Text' }
	$Settings.SvgBitmapPreviewEnabled = [bool]$script:SvgBitmapPreviewEnabled

	if ($DebugWindow) {
		$Settings.DebugWindow.Left = [double]$DebugWindow.Left
		$Settings.DebugWindow.Top = [double]$DebugWindow.Top
		$Settings.DebugWindow.Width = [double]$DebugWindow.Width
		$Settings.DebugWindow.Height = [double]$DebugWindow.Height
	}

	if ($AboutWindow) {
		$Settings.AboutWindow.Left = [double]$AboutWindow.Left
		$Settings.AboutWindow.Top = [double]$AboutWindow.Top
		$Settings.AboutWindow.Width = [double]$AboutWindow.Width
		$Settings.AboutWindow.Height = [double]$AboutWindow.Height
	}

	if ($PasteWindow) {
		$Settings.PasteWindow.Left = [double]$PasteWindow.Left
		$Settings.PasteWindow.Top = [double]$PasteWindow.Top
		$Settings.PasteWindow.Width = [double]$PasteWindow.Width
		$Settings.PasteWindow.Height = [double]$PasteWindow.Height
	}

	try {
		$Settings | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8
	} catch {
	}
}

# FUNCTION: Clamp-WindowToVisibleScreen
# PURPOSE: Adjust window position to ensure minimum visibility on current virtual screen layout
# STRATEGY:
#   - Constrains window within virtual screen boundaries (multi-monitor support)
#   - Ensures at least 120x80px of window is visible (configurable minimums)
#   - Keeps window as close to requested position as possible within constraints
#   - Handles cases where window is larger than screen
# PARAMETERS:
#   - DefaultLeft/DefaultTop: Position to use if NaN coordinates are detected
# RETURNS: Modifies window.Left and window.Top in-place
function Clamp-WindowToVisibleScreen {
	param(
		[System.Windows.Window]$Window,
		[double]$DefaultLeft,
		[double]$DefaultTop
	)

	if (-not $Window) { return }

	$vsLeft = [double][System.Windows.SystemParameters]::VirtualScreenLeft
	$vsTop = [double][System.Windows.SystemParameters]::VirtualScreenTop
	$vsWidth = [double][System.Windows.SystemParameters]::VirtualScreenWidth
	$vsHeight = [double][System.Windows.SystemParameters]::VirtualScreenHeight

	$width = if ($Window.Width -gt 100) { [double]$Window.Width } else { 420.0 }
	$height = if ($Window.Height -gt 80) { [double]$Window.Height } else { 220.0 }

	$left = if ([double]::IsNaN([double]$Window.Left)) { $DefaultLeft } else { [double]$Window.Left }
	$top = if ([double]::IsNaN([double]$Window.Top)) { $DefaultTop } else { [double]$Window.Top }

	$minVisibleX = [Math]::Min(120.0, $width * 0.5)
	$minVisibleY = [Math]::Min(80.0, $height * 0.5)

	$minLeft = $vsLeft - $width + $minVisibleX
	$maxLeft = ($vsLeft + $vsWidth) - $minVisibleX
	$minTop = $vsTop
	$maxTop = ($vsTop + $vsHeight) - $minVisibleY

	$Window.Left = [Math]::Max($minLeft, [Math]::Min($left, $maxLeft))
	$Window.Top = [Math]::Max($minTop, [Math]::Min($top, $maxTop))
}

# =============================================================================
# CLIPBOARD & EXPORT FUNCTIONS
# =============================================================================

# FUNCTION: Get-PropertyRows
# PURPOSE: Extract all property rows from the properties DataGrid ItemsSource
# RETURNS: [object[]] array of property row objects currently displayed in grid
# NOTE: Used to gather data for copy operations
function Get-PropertyRows {
	$rows = @()
	if ($dgProps -and $dgProps.ItemsSource) {
		foreach ($row in $dgProps.ItemsSource) {
			if ($row) { $rows += $row }
		}
	}
	return $rows
}

# FUNCTION: Convert-PropsToClipboardText
# PURPOSE: Format properties grid data into various clipboard text formats
# SUPPORTED FORMATS:
#   - Text: "Property: Value" plain text (default)
#   - CSV: Comma-separated with headers and escaped values
#   - TSV Tab separated: Tab-delimited columns for spreadsheet import
#   - PSObject format: PowerShell object format via Format-List
# RETURNS: [string] formatted text ready for clipboard
# NOTE: Different formats suit different downstream tools/apps
function Convert-PropsToClipboardText {
	param([string]$FormatName)

	$rows = Get-PropertyRows
	if (-not $rows -or $rows.Count -eq 0) { return '' }

	switch ($FormatName) {
		'CSV' {
			return (($rows | Select-Object Property, Value, IsUrl, Url) | ConvertTo-Csv -NoTypeInformation) -join [Environment]::NewLine
		}
		'TSV Tab separated' {
			$lines = @('Property	Value	IsUrl	Url')
			foreach ($r in $rows) {
				$prop = ([string]$r.Property) -replace "`t", ' '
				$val = ([string]$r.Value) -replace "`t", ' '
				$isUrl = [string]$r.IsUrl
				$url = ([string]$r.Url) -replace "`t", ' '
				$lines += "$prop`t$val`t$isUrl`t$url"
			}
			return $lines -join [Environment]::NewLine
		}
		'PSObject format' {
			return (($rows | Select-Object Property, Value, IsUrl, Url) | Format-List | Out-String).TrimEnd()
		}
		default {
			$lines = foreach ($r in $rows) { "{0}: {1}" -f $r.Property, $r.Value }
			return $lines -join [Environment]::NewLine
		}
	}
}

# =============================================================================
# UI STATE MANAGEMENT FUNCTIONS
# =============================================================================

# FUNCTION: Update-CommentIndicator
# PURPOSE: Show/hide visual comment indicator (yellow comment icon) based on comment presence
# RETURNS: Updates UI element visibility (Visible/Collapsed)
function Update-CommentIndicator {
	param([string]$CommentText)

	if (-not $icoComment) { return }
	if ([string]::IsNullOrWhiteSpace($CommentText)) {
		$icoComment.Visibility = 'Collapsed'
	} else {
		$icoComment.Visibility = 'Visible'
	}
}

# FUNCTION: Update-PropertiesLabel
# PURPOSE: Update JPEG Properties label with total count of properties
# RETURNS: Updates label text to show "JPEG Properties (N)" where N is the count
function Update-PropertiesLabel {
	if (-not $txtPropsLabel) { return }
	if (-not $dgProps -or -not $dgProps.ItemsSource) {
		$txtPropsLabel.Text = 'Image Properties'
		return
	}

	$count = 0
	foreach ($item in $dgProps.ItemsSource) {
		if ($item) { $count++ }
	}

	$txtPropsLabel.Text = "Image Properties ($count)"
}

# FUNCTION: Update-CommentLabel
# PURPOSE: Update JPEG Comment label with character count
# RETURNS: Updates label text to show "JPEG Comment (N chars)" where N is the character count
function Update-CommentLabel {
	if (-not $txtCommentLabel) { return }
	if (-not $txtComment) {
		$txtCommentLabel.Text = 'Image Comment'
		return
	}

	$commentText = [string]$txtComment.Text
	$length = if ([string]::IsNullOrEmpty($commentText)) { 0 } else { $commentText.Length }

	if ($length -eq 0) {
		$txtCommentLabel.Text = 'Image Comment'
	} else {
		$txtCommentLabel.Text = "Image Comment ($length chars)"
	}
}

# FUNCTION: Update-CommentUrlRowsInGrid
# PURPOSE: Refresh "Comment URL N" rows in properties grid when comment text changes
# STRATEGY:
#   - Removes all existing "Comment URL N" rows from grid
#   - Extracts URLs from updated comment text using regex
#   - Re-inserts Comment URL rows at position 1 (after File Name)
#   - Shows "None" if no URLs found
# RETURNS: Updates DataGrid ItemsSource in-place
# PERFORMANCE NOTE: Creates new ObservableCollection to avoid binding issues
function Update-CommentUrlRowsInGrid {
	param([string]$CommentText)

	if (-not $dgProps -or -not $dgProps.ItemsSource) { return }

	$sourceRows = @($dgProps.ItemsSource)
	if ($sourceRows.Count -eq 0) { return }

	$newRows = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
	foreach ($row in $sourceRows) {
		if (-not $row) { continue }
		if ([string]$row.Property -notmatch '^Comment URL\s+\d+$') {
			$newRows.Add($row)
		}
	}

	$insertIndex = if ($newRows.Count -gt 0) { 1 } else { 0 }
	$regex = [regex]'https?://[^\s"''<>)]+'
	$matches = @()
	if (-not [string]::IsNullOrWhiteSpace($CommentText)) {
		$matches = @($regex.Matches($CommentText))
	}

	if ($matches.Count -gt 0) {
		$urlIndex = 1
		foreach ($m in $matches) {
			$url = [string]$m.Value
			$newRows.Insert($insertIndex, (New-PropRowObject -Property ("Comment URL $urlIndex") -Value $url -IsUrl $true -Url $url))
			$insertIndex++
			$urlIndex++
		}
	} else {
		$newRows.Insert($insertIndex, (New-PropRowObject -Property 'Comment URL 1' -Value 'None' -IsUrl $false -Url ''))
	}

	$dgProps.ItemsSource = $newRows
	Update-PropertiesLabel
}

# =============================================================================
# DIALOG WINDOW CREATION FUNCTIONS
# =============================================================================
# These functions create modal and modeless dialog windows for specialized tasks
# Each uses inline XAML for UI definition loaded dynamically at runtime

# FUNCTION: Show-AboutDialog
# PURPOSE: Display "About" information window with JPEG specification links
# FEATURES:
#   - Animated gradient background with visual effects
#   - Clickable hyperlinks to JPEG standards and specifications
#   - Optional "Append Test URL" button for debugging comment functionality
#   - Can auto-close after specified seconds (splash mode)
#   - Shows/hides debug window toggle button
# USAGE: Show-AboutDialog -Owner $mainWindow -AllowAppendUrl
# XAML: Contains complex animations, gradients, and styled buttons
function Show-AboutDialog {
	param(
		[System.Windows.Window]$Owner,
		[switch]$AllowAppendUrl,
		[int]$AutoCloseSeconds = 0
	)

	$timer = $null

	[xml]$aboutXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
		xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
		Title="WPF JPEG Viewer - About"
		Width="720"
		Height="600"
		MinWidth="620"
		MinHeight="500"
		WindowStartupLocation="CenterOwner"
		ResizeMode="CanResizeWithGrip"
		Background="#0B1220">
	<Window.Resources>
		<Style TargetType="{x:Type Hyperlink}">
			<Setter Property="Foreground" Value="#FDE047"/>
			<Setter Property="TextDecorations" Value="Underline"/>
		</Style>
		<Style x:Key="DialogPurpleButtonStyle" TargetType="Button">
			<Setter Property="Background" Value="#E9D5FF"/>
			<Setter Property="BorderBrush" Value="#6D28D9"/>
			<Setter Property="Foreground" Value="#3B0764"/>
			<Setter Property="BorderThickness" Value="4"/>
			<Setter Property="FontWeight" Value="Bold"/>
			<Setter Property="FontSize" Value="13"/>
			<Setter Property="Padding" Value="8,3"/>
			<Setter Property="Cursor" Value="Hand"/>
		</Style>
	</Window.Resources>
	<Window.Triggers>
		<EventTrigger RoutedEvent="Window.Loaded">
			<BeginStoryboard>
				<Storyboard RepeatBehavior="Forever" AutoReverse="True">
					<ColorAnimation Storyboard.TargetName="headerBorderBrush" Storyboard.TargetProperty="(Border.Background).(LinearGradientBrush.GradientStops)[0].(GradientStop.Color)" From="#1E3A8A" To="#3B82F6" Duration="0:0:2"/>
					<ColorAnimation Storyboard.TargetName="headerBorderBrush" Storyboard.TargetProperty="(Border.Background).(LinearGradientBrush.GradientStops)[1].(GradientStop.Color)" From="#1E40AF" To="#2563EB" Duration="0:0:2"/>
					<DoubleAnimation Storyboard.TargetName="logoIcon" Storyboard.TargetProperty="Opacity" From="0.8" To="1.0" Duration="0:0:1.5"/>
					<DoubleAnimation Storyboard.TargetName="logoIcon" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" From="0.95" To="1.05" Duration="0:0:1.5"/>
					<DoubleAnimation Storyboard.TargetName="logoIcon" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" From="0.95" To="1.05" Duration="0:0:1.5"/>
					<DoubleAnimation Storyboard.TargetName="jpegColorPanel" Storyboard.TargetProperty="Width" From="250" To="84" Duration="0:0:2.93"/>
					<DoubleAnimation Storyboard.TargetName="jpegColorPanel" Storyboard.TargetProperty="Opacity" From="1.0" To="0.62" Duration="0:0:2.93"/>
					<DoubleAnimation Storyboard.TargetName="jpegColorPanel" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" From="1.0" To="0.86" Duration="0:0:2.93"/>
					<DoubleAnimation Storyboard.TargetName="jpegCompressedStub" Storyboard.TargetProperty="Opacity" From="0.25" To="1.0" Duration="0:0:2.93"/>
					<DoubleAnimation Storyboard.TargetName="jpegCompressedStub" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" From="0.78" To="1.0" Duration="0:0:2.93"/>
					<DoubleAnimation Storyboard.TargetName="txtExpandedCue" Storyboard.TargetProperty="Opacity" From="1.0" To="0.25" Duration="0:0:2.93"/>
					<DoubleAnimation Storyboard.TargetName="txtCompressedCue" Storyboard.TargetProperty="Opacity" From="0.25" To="1.0" Duration="0:0:2.93"/>
				</Storyboard>
			</BeginStoryboard>
		</EventTrigger>
	</Window.Triggers>
	<Grid Margin="12">
		<Grid.RowDefinitions>
			<RowDefinition Height="Auto"/>
			<RowDefinition Height="*"/>
			<RowDefinition Height="Auto"/>
			<RowDefinition Height="Auto"/>
			<RowDefinition Height="Auto"/>
		</Grid.RowDefinitions>

		<Border Name="headerBorderBrush" Grid.Row="0" CornerRadius="8" Padding="12" Margin="0,0,0,10">
			<Border.Background>
				<LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
					<GradientStop Color="#1E3A8A" Offset="0"/>
					<GradientStop Color="#1E40AF" Offset="1"/>
				</LinearGradientBrush>
			</Border.Background>
			<DockPanel>
				<Grid Name="logoIcon" DockPanel.Dock="Left" Width="48" Height="48" Margin="0,0,12,0" VerticalAlignment="Center">
					<Grid.RenderTransform>
						<ScaleTransform ScaleX="1" ScaleY="1"/>
					</Grid.RenderTransform>
					<Ellipse Width="46" Height="46" Fill="#3B82F6" Stroke="#60A5FA" StrokeThickness="2"/>
					<Rectangle Width="26" Height="20" RadiusX="2" RadiusY="2" Fill="#FDE047" Stroke="#FCD34D" StrokeThickness="1.5"/>
					<Polygon Points="18,24 20,28 22,26 24,30" Fill="#1E3A8A" Stroke="#1E3A8A" StrokeThickness="1.5"/>
					<Ellipse Width="6" Height="6" Fill="#EF4444" Margin="-8,-10,0,0" HorizontalAlignment="Right" VerticalAlignment="Top"/>
				</Grid>
				<StackPanel DockPanel.Dock="Left">
					<TextBlock Text="JPEG WPF Viewer" FontSize="28" FontWeight="Bold" Foreground="White"/>
					<TextBlock Text="PowerShell 5.1 | Supports .jpg, .jpeg, .jfif formats" FontSize="14" Foreground="#E2E8F0" Margin="0,4,0,0"/>
				</StackPanel>
			</DockPanel>
		</Border>

		<Border Grid.Row="1" Margin="0,10,0,0" CornerRadius="10" BorderBrush="#93C5FD" BorderThickness="1" Padding="10" Background="#0B294A">
			<Grid>
				<Grid.RowDefinitions>
					<RowDefinition Height="Auto"/>
					<RowDefinition Height="*"/>
					<RowDefinition Height="Auto"/>
				</Grid.RowDefinitions>
				<TextBlock Grid.Row="0" Text="JPEG compression / expansion" Foreground="#DBEAFE" FontWeight="SemiBold" Margin="0,0,0,8"/>
				<Grid Grid.Row="1" HorizontalAlignment="Left" VerticalAlignment="Center">
					<Grid.ColumnDefinitions>
						<ColumnDefinition Width="*"/>
						<ColumnDefinition Width="Auto"/>
					</Grid.ColumnDefinitions>
					<Border Name="jpegColorPanel" Grid.Column="0" Width="250" Height="98" CornerRadius="8" BorderBrush="#1D4ED8" BorderThickness="2" HorizontalAlignment="Left" ToolTip="Color image payload shrinks when compressed">
						<Border.RenderTransform>
							<ScaleTransform ScaleX="1" ScaleY="1"/>
						</Border.RenderTransform>
						<Border.Background>
							<LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
								<GradientStop Color="#EF4444" Offset="0"/>
								<GradientStop Color="#F59E0B" Offset="0.22"/>
								<GradientStop Color="#EAB308" Offset="0.44"/>
								<GradientStop Color="#22C55E" Offset="0.64"/>
								<GradientStop Color="#38BDF8" Offset="0.82"/>
								<GradientStop Color="#6366F1" Offset="1"/>
							</LinearGradientBrush>
						</Border.Background>
					</Border>
					<TextBlock Grid.Column="1" Text="JPEG" Foreground="#BAE6FD" FontWeight="Bold" VerticalAlignment="Center" Margin="10,0,0,0"/>
					<Border Name="jpegCompressedStub" Grid.Column="0" Width="52" Height="98" CornerRadius="8" BorderBrush="#67E8F9" BorderThickness="2" HorizontalAlignment="Left" Opacity="0.25" ToolTip="Compressed stream representation">
						<Border.RenderTransform>
							<ScaleTransform ScaleX="0.78" ScaleY="1"/>
						</Border.RenderTransform>
						<Border.Background>
							<SolidColorBrush Color="#0EA5E9"/>
						</Border.Background>
					</Border>
				</Grid>
				<StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,8,0,0">
					<TextBlock Name="txtExpandedCue" Text="Expanded" Foreground="#BAE6FD" FontWeight="Bold" Opacity="1.0"/>
					<TextBlock Text="  ->  " Foreground="#93C5FD" FontWeight="SemiBold"/>
					<TextBlock Name="txtCompressedCue" Text="Compressed" Foreground="#BAE6FD" FontWeight="Bold" Opacity="0.25"/>
				</StackPanel>
			</Grid>
		</Border>

		<StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
			<CheckBox Name="chkSvgBitmapPreview" Content="Enable Bitmap view for SVG" VerticalAlignment="Center" Margin="0,0,12,0" Foreground="#E2E8F0" ToolTip="Render SVG as temporary JPEG for legacy zoom/fit behavior"/>
			<Button Name="btnAppendTempUrl" Content="Append Test URL" Width="130" Margin="0,0,8,0" ToolTip="Append temporary test JPEG URL to comment and refresh properties" Style="{StaticResource DialogPurpleButtonStyle}"/>
			<Button Name="btnOpenDebug" Content="Show Debug" Width="120" Margin="0,0,8,0" ToolTip="Show or hide Debug window" Style="{StaticResource DialogPurpleButtonStyle}"/>
			<Button Name="btnCloseAbout" Content="Close" Width="82" ToolTip="Close about window" Style="{StaticResource DialogPurpleButtonStyle}"/>
		</StackPanel>

		<!-- Expandable Technical Details Section at Bottom -->
		<Border Grid.Row="3" Background="#1E293B" BorderBrush="#475569" BorderThickness="1" CornerRadius="6" Margin="0,10,0,0">
			<DockPanel>
				<Button Name="btnToggleTechDetails" DockPanel.Dock="Left" Width="36" Height="36" Background="#334155" BorderBrush="#60A5FA" BorderThickness="2" Cursor="Hand" ToolTip="Show technical references and display notes">
					<TextBlock Name="txtChevronIcon" Text="▼" FontSize="18" Foreground="#E2E8F0" FontWeight="Bold"/>
				</Button>
			</DockPanel>
		</Border>

		<Border Name="techDetailsPanel" Grid.Row="4" Background="#0F172A" BorderBrush="#334155" BorderThickness="1" CornerRadius="6" Padding="16" Margin="0,8,0,0" Visibility="Collapsed">
			<ScrollViewer VerticalScrollBarVisibility="Auto" MaxHeight="400">
				<StackPanel>
					<TextBlock Text="JPEG Technical Notes, Display Technology Reference, and Specifications" FontSize="16" FontWeight="Bold" Foreground="#FDE047" Margin="0,0,0,12"/>

					<TextBlock Foreground="White" Margin="0,0,0,6">
						<Hyperlink Name="lnkJpegSpec">JPEG Specification (ISO/IEC 10918)</Hyperlink>
					</TextBlock>
					<TextBlock Foreground="White" Margin="0,0,0,6">
						<Hyperlink Name="lnkExifSpec">EXIF Metadata Standard (CIPA)</Hyperlink>
					</TextBlock>
					<TextBlock Foreground="White" Margin="0,0,0,12">
						<Hyperlink Name="lnkWindowsJpeg">Windows Imaging Component (WIC)</Hyperlink>
					</TextBlock>

					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,12">
						<Bold>JPEG Compression</Bold> uses lossy DCT (Discrete Cosine Transform) compression, achieving 10:1 to 20:1 ratios. Quality 95-100 is near-lossless, 80-90 is high quality, 50-75 is web standard.
					</TextBlock>

					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,12">
						<Bold>DPI (Dots Per Inch)</Bold> is the physical pixel density of an output device (printer/screen). Standard displays are 96 DPI, high-DPI/Retina displays are 192+ DPI. A 1920x1080 image at 96 DPI prints at 20" wide.
					</TextBlock>

					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,12">
						<Bold>DIU (Device Independent Unit)</Bold> is WPF's logical pixel unit. 1 DIU = 1 pixel at 96 DPI. On a 150% scaled display (144 DPI), 1 DIU = 1.5 physical pixels. This allows consistent sizing across different DPI screens.
					</TextBlock>

					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,12">
						<Bold>JFIF (JPEG File Interchange Format)</Bold> is the standard container for JPEG compressed images. It defines the file structure, color space (usually YCbCr), and metadata. Most .jpg files are actually JFIF files.
					</TextBlock>

					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,12">
						<Bold>Aspect Ratios</Bold> describe width-to-height proportions:<LineBreak/>
						• 4:3 (1.33:1) - Traditional TV/monitors (VGA, XGA)<LineBreak/>
						• 16:9 (1.78:1) - Widescreen HD (720p, 1080p, 4K)<LineBreak/>
						• 16:10 (1.6:1) - Common laptops (WXGA, WUXGA)<LineBreak/>
						• 21:9 (2.33:1) - UltraWide displays<LineBreak/>
						• 1:1 (1.0:1) - Square format (Instagram)
					</TextBlock>

					<Separator Background="#334155" Margin="0,12,0,12"/>

					<TextBlock Text="System Information" FontSize="15" FontWeight="Bold" Foreground="#FDE047" Margin="0,0,0,10"/>
					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,8">
						<Bold>PowerShell Version:</Bold> <Run Name="runPSVersion" Text="5.1"/>
					</TextBlock>
					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,8">
						<Bold>WPF Version:</Bold> <Run Text=".NET Framework 4.8"/>
					</TextBlock>
					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,8">
						<Bold>Image Processing:</Bold> <Run Text="System.Drawing (GDI+)"/>
					</TextBlock>
					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,8">
						<Bold>Display Scaling:</Bold> <Run Name="runDpiScale" Text="96 DPI (100%)"/>
					</TextBlock>

					<Separator Background="#334155" Margin="0,12,0,12"/>

					<TextBlock Text="Application Credits" FontSize="15" FontWeight="Bold" Foreground="#FDE047" Margin="0,0,0,10"/>
					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap" Margin="0,0,0,6">
						<Bold>Fixed by Claude Code</Bold> - Bug fixes and improvements
					</TextBlock>
					<TextBlock Foreground="#E2E8F0" TextWrapping="Wrap">
						<Bold>Vibed by GitHub Copilot by Davis Lee</Bold> - Code enhancements
					</TextBlock>
				</StackPanel>
			</ScrollViewer>
		</Border>
	</Grid>
</Window>
"@

	$aboutReader = New-Object System.Xml.XmlNodeReader $aboutXaml
	$aboutWindow = [Windows.Markup.XamlReader]::Load($aboutReader)
	$aboutCollapsedHeight = [double]$aboutWindow.Height
	$aboutExpandedHeight = [Math]::Max([Math]::Round($aboutCollapsedHeight * 1.55), $aboutCollapsedHeight + 280.0)
	if ($viewerSettings -and $viewerSettings.AboutWindow) {
		if ($viewerSettings.AboutWindow.Width -gt 120) { $aboutWindow.Width = [double]$viewerSettings.AboutWindow.Width }
		if ($viewerSettings.AboutWindow.Height -gt 120) { $aboutWindow.Height = [double]$viewerSettings.AboutWindow.Height }
		$aboutCollapsedHeight = [double]$aboutWindow.Height
		$aboutExpandedHeight = [Math]::Max([Math]::Round($aboutCollapsedHeight * 1.55), $aboutCollapsedHeight + 280.0)
		$aboutWindow.Left = [double]$viewerSettings.AboutWindow.Left
		$aboutWindow.Top = [double]$viewerSettings.AboutWindow.Top
		$aboutDefaultLeft = if ($Owner) { [double]$Owner.Left } else { [double][System.Windows.SystemParameters]::PrimaryScreenWidth * 0.2 }
		$aboutDefaultTop = if ($Owner) { [double]$Owner.Top } else { [double][System.Windows.SystemParameters]::PrimaryScreenHeight * 0.15 }
		Clamp-WindowToVisibleScreen -Window $aboutWindow -DefaultLeft $aboutDefaultLeft -DefaultTop $aboutDefaultTop
	}
	if ($Owner -and $Owner.IsVisible) {
		$aboutWindow.Owner = $Owner
	}

	$lnkJpegSpec = $aboutWindow.FindName('lnkJpegSpec')
	$lnkExifSpec = $aboutWindow.FindName('lnkExifSpec')
	$lnkWindowsJpeg = $aboutWindow.FindName('lnkWindowsJpeg')
	$btnAppendTempUrl = $aboutWindow.FindName('btnAppendTempUrl')
	$chkSvgBitmapPreview = $aboutWindow.FindName('chkSvgBitmapPreview')
	$btnOpenDebug = $aboutWindow.FindName('btnOpenDebug')
	$btnCloseAbout = $aboutWindow.FindName('btnCloseAbout')
		if ($chkSvgBitmapPreview) {
			$chkSvgBitmapPreview.IsChecked = [bool]$script:SvgBitmapPreviewEnabled
			$chkSvgBitmapPreview.Add_Checked({
				$script:SvgBitmapPreviewEnabled = $true
				if ($lbFiles.SelectedItem -and ((Get-ImageKind -Path $lbFiles.SelectedItem.FullPath) -eq 'Svg')) {
					Load-Image -Path $lbFiles.SelectedItem.FullPath
				}
				$txtStatus.Text = 'SVG bitmap preview mode enabled.'
			})
			$chkSvgBitmapPreview.Add_Unchecked({
				$script:SvgBitmapPreviewEnabled = $false
				if ($lbFiles.SelectedItem -and (($script:CurrentImageKind -eq 'SvgBitmap') -or ((Get-ImageKind -Path $lbFiles.SelectedItem.FullPath) -eq 'Svg'))) {
					Load-Image -Path $lbFiles.SelectedItem.FullPath
				}
				$txtStatus.Text = 'SVG bitmap preview mode disabled.'
			})
		}

	$btnToggleTechDetails = $aboutWindow.FindName('btnToggleTechDetails')
	$txtChevronIcon = $aboutWindow.FindName('txtChevronIcon')
	$techDetailsPanel = $aboutWindow.FindName('techDetailsPanel')
	$runPSVersion = $aboutWindow.FindName('runPSVersion')
	$runDpiScale = $aboutWindow.FindName('runDpiScale')

	# Populate system information
	if ($runPSVersion) {
		$runPSVersion.Text = $PSVersionTable.PSVersion.ToString()
	}
	if ($runDpiScale) {
		$primaryDpiX = [System.Windows.SystemParameters]::PrimaryScreenWidth / [System.Windows.SystemParameters]::WorkArea.Width
		$dpiPercentage = [Math]::Round($primaryDpiX * 100)
		$runDpiScale.Text = "$([Math]::Round($primaryDpiX * 96)) DPI ($dpiPercentage%)"
	}

	# Chevron toggle handler - expands dialog downward
	$btnToggleTechDetails.Add_Click({
		if ($techDetailsPanel.Visibility -eq 'Collapsed') {
			# Expand - show panel and update UI
			$techDetailsPanel.Visibility = 'Visible'
			$txtChevronIcon.Text = '▲'
			$btnToggleTechDetails.ToolTip = 'Hide technical references and display notes'
			$aboutWindow.Height = $aboutExpandedHeight
		} else {
			# Collapse - hide panel and update UI
			$techDetailsPanel.Visibility = 'Collapsed'
			$txtChevronIcon.Text = '▼'
			$btnToggleTechDetails.ToolTip = 'Show technical references and display notes'
			$aboutWindow.Height = $aboutCollapsedHeight
		}
	})

	$lnkJpegSpec.Add_Click({ Start-Process -FilePath 'https://jpeg.org/jpeg/' })
	$lnkExifSpec.Add_Click({ Start-Process -FilePath 'https://www.cipa.jp/std/documents/e/DC-008-Translation-2019-E.pdf' })
	$lnkWindowsJpeg.Add_Click({ Start-Process -FilePath 'https://learn.microsoft.com/windows/win32/wic/-wic-about-windows-imaging-codec' })

	if (-not $AllowAppendUrl) {
		$btnAppendTempUrl.Visibility = 'Collapsed'
	}

	$btnOpenDebug.Content = if ($debugWindow -and $debugWindow.IsVisible) { 'Hide Debug' } else { 'Show Debug' }

	$btnAppendTempUrl.Add_Click({
		$testUrl = 'https://example.com/jpeg-comment-test'
		if ([string]::IsNullOrWhiteSpace($txtComment.Text)) {
			$txtComment.Text = $testUrl
		} elseif ($txtComment.Text -notmatch [regex]::Escape($testUrl)) {
			$txtComment.Text = ($txtComment.Text.TrimEnd() + [Environment]::NewLine + $testUrl)
		}

		Update-CommentUrlRowsInGrid -CommentText $txtComment.Text
		Update-CommentIndicator -CommentText $txtComment.Text
		if ($lbFiles.SelectedItem) {
			$lbFiles.SelectedItem.HasComment = $true
			$lbFiles.Items.Refresh()
		}
		$txtStatus.Text = 'Temporary test URL appended to comment and properties updated.'
	})

	$btnOpenDebug.Add_Click({
		try {
			if (-not $debugWindow) { return }
			if ($debugWindow.IsVisible) {
				$debugWindow.Hide()
				$btnOpenDebug.Content = 'Show Debug'
				$btnOpenDebug.ToolTip = 'Show Debug window'
				return
			}

			if ($viewerSettings.DebugWindow) {
				if ($viewerSettings.DebugWindow.Width -gt 100) { $debugWindow.Width = [double]$viewerSettings.DebugWindow.Width }
				if ($viewerSettings.DebugWindow.Height -gt 80) { $debugWindow.Height = [Math]::Max(595.0, [double]$viewerSettings.DebugWindow.Height) }
				$debugWindow.Left = [double]$viewerSettings.DebugWindow.Left
				$debugWindow.Top = [double]$viewerSettings.DebugWindow.Top
			}
			Clamp-WindowToVisibleScreen -Window $debugWindow -DefaultLeft ($aboutWindow.Left + $aboutWindow.Width + 8) -DefaultTop $aboutWindow.Top
			[void]$debugWindow.Show()
			try {
				Update-DebugMetrics
			} catch {
				# Ignore errors if main window context not available
			}
			$btnOpenDebug.Content = 'Hide Debug'
			$btnOpenDebug.ToolTip = 'Hide Debug window'
		} catch {
			# Catch all errors to prevent app crash
			[System.Windows.MessageBox]::Show(
				"Failed to open debug window: $($_.Exception.Message)",
				'Debug Window Error',
				[System.Windows.MessageBoxButton]::OK,
				[System.Windows.MessageBoxImage]::Warning
			) | Out-Null
		}
	})

	$btnCloseAbout.Add_Click({ $aboutWindow.Close() })

	$aboutWindow.Add_Closed({
		try {
			$viewerSettings.AboutWindow.Left = [double]$aboutWindow.Left
			$viewerSettings.AboutWindow.Top = [double]$aboutWindow.Top
			$viewerSettings.AboutWindow.Width = [double]$aboutWindow.Width
			$viewerSettings.AboutWindow.Height = [double]$aboutWindow.Height
		} catch {
		}
	})

	if ($AutoCloseSeconds -gt 0) {
		$timer = New-Object System.Windows.Threading.DispatcherTimer
		$timer.Interval = [TimeSpan]::FromSeconds($AutoCloseSeconds)
		$timer.Add_Tick({
			$timer.Stop()
			$aboutWindow.Close()
		}.GetNewClosure())
		$timer.Start()

		$aboutWindow.Add_PreviewMouseDown({
			if ($timer) { $timer.Stop() }
			$aboutWindow.Close()
		}.GetNewClosure())

		# For splash mode, avoid modal blocking on startup.
		[void]$aboutWindow.Show()
		return
	}

	[void]$aboutWindow.ShowDialog()
}

# FUNCTION: Show-PasteImageDialog
# PURPOSE: Modal dialog for pasting images from clipboard and saving as JPEG
# WORKFLOW:
#   1. Load image from clipboard on dialog open
#   2. Allow manual "Paste From Clipboard" button click to refresh
#   3. User enters comment text (optional)
#   4. User selects save location and filename
#   5. Dialog saves JPEG with embedded comment metadata using Set-JpegComment
# RETURNS: [string] full path to saved JPEG file, or $null if canceled
# XAML: Two-panel layout with image preview and comment textarea
function Show-PasteImageDialog {
	param([System.Windows.Window]$Owner)

	[xml]$pasteXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
		xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
		Title="Paste JPEG From Clipboard"
		Width="660"
		Height="560"
		WindowStartupLocation="CenterOwner"
		ResizeMode="CanResizeWithGrip"
		MinWidth="560"
		MinHeight="460"
		Background="#F3F5F8">
	<Window.Resources>
		<Style x:Key="BaseDialogButtonStyle" TargetType="Button">
			<Setter Property="FontWeight" Value="Bold"/>
			<Setter Property="FontSize" Value="13"/>
			<Setter Property="BorderThickness" Value="4"/>
			<Setter Property="Padding" Value="8,3"/>
			<Setter Property="Cursor" Value="Hand"/>
		</Style>
		<Style x:Key="DialogGreenButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseDialogButtonStyle}">
			<Setter Property="Background" Value="#CDEFD6"/>
			<Setter Property="BorderBrush" Value="#2E7D4E"/>
			<Setter Property="Foreground" Value="#123524"/>
		</Style>
		<Style x:Key="DialogRedButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseDialogButtonStyle}">
			<Setter Property="Background" Value="#F9D0D0"/>
			<Setter Property="BorderBrush" Value="#8F2A2A"/>
			<Setter Property="Foreground" Value="#3B0D0D"/>
		</Style>
	</Window.Resources>
	<Grid Margin="12">
		<Grid.RowDefinitions>
			<RowDefinition Height="Auto"/>
			<RowDefinition Height="*"/>
			<RowDefinition Height="Auto"/>
			<RowDefinition Height="Auto"/>
		</Grid.RowDefinitions>

		<Border Grid.Row="0" Background="#FFFFFF" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="10" Margin="0,0,0,8">
			<DockPanel LastChildFill="False">
				<StackPanel DockPanel.Dock="Left" Orientation="Vertical">
					<TextBlock Text="Paste Image From Clipboard" FontWeight="Bold" FontSize="16" Foreground="#123524"/>
					<TextBlock Text="Default output: JPEG Quality 100, then JPEG comment metadata embedding." Margin="0,3,0,0" Foreground="#475569"/>
				</StackPanel>
				<Button Name="btnPasteFromClipboard" DockPanel.Dock="Right" Content="Paste From Clipboard" Width="170" Height="34" ToolTip="Load clipboard image into preview" Style="{StaticResource DialogGreenButtonStyle}"/>
			</DockPanel>
		</Border>

		<Border Grid.Row="1" Background="#FFFFFF" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="8" Margin="0,0,0,8">
			<Grid>
				<Grid.RowDefinitions>
					<RowDefinition Height="*"/>
					<RowDefinition Height="Auto"/>
				</Grid.RowDefinitions>
				<Border Grid.Row="0" Background="#0B1220" BorderBrush="#1E293B" BorderThickness="1" CornerRadius="4" Padding="6">
					<ScrollViewer HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Auto">
						<Image Name="imgPastePreview" Stretch="Uniform" MinHeight="230" MinWidth="230"/>
					</ScrollViewer>
				</Border>
				<TextBlock Name="txtPasteInfo" Grid.Row="1" Margin="2,8,2,0" Foreground="#334155" Text="Clipboard image not loaded yet."/>
			</Grid>
		</Border>

		<Border Grid.Row="2" Background="#FFFFFF" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="8" Margin="0,0,0,8">
			<DockPanel>
				<TextBlock DockPanel.Dock="Top" Text="JPEG Comment" FontWeight="Bold" Margin="0,0,0,6"/>
				<TextBox Name="txtPasteComment" TextWrapping="Wrap" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" Height="96" Background="#FCFCFD" BorderBrush="#D7DDE6" BorderThickness="1" FontSize="14"/>
			</DockPanel>
		</Border>

		<StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right">
			<Button Name="btnSavePastedJpeg" Content="Save" Width="106" Margin="0,0,8,0" ToolTip="Save pasted image to .jpg/.jpeg/.jfif and embed JPEG comment" Style="{StaticResource DialogGreenButtonStyle}"/>
			<Button Name="btnCancelPaste" Content="Cancel" Width="106" ToolTip="Cancel paste and close dialog" Style="{StaticResource DialogRedButtonStyle}"/>
		</StackPanel>
	</Grid>
</Window>
"@

	$pasteReader = New-Object System.Xml.XmlNodeReader $pasteXaml
	$pasteWindow = [Windows.Markup.XamlReader]::Load($pasteReader)
	if ($viewerSettings -and $viewerSettings.PasteWindow) {
		if ($viewerSettings.PasteWindow.Width -gt 120) { $pasteWindow.Width = [double]$viewerSettings.PasteWindow.Width }
		if ($viewerSettings.PasteWindow.Height -gt 120) { $pasteWindow.Height = [double]$viewerSettings.PasteWindow.Height }
		$pasteWindow.Left = [double]$viewerSettings.PasteWindow.Left
		$pasteWindow.Top = [double]$viewerSettings.PasteWindow.Top
		$pasteDefaultLeft = if ($Owner) { [double]$Owner.Left } else { [double][System.Windows.SystemParameters]::PrimaryScreenWidth * 0.2 }
		$pasteDefaultTop = if ($Owner) { [double]$Owner.Top } else { [double][System.Windows.SystemParameters]::PrimaryScreenHeight * 0.15 }
		Clamp-WindowToVisibleScreen -Window $pasteWindow -DefaultLeft $pasteDefaultLeft -DefaultTop $pasteDefaultTop
	}
	if ($Owner -and $Owner.IsVisible) {
		$pasteWindow.Owner = $Owner
	}

	$btnPasteFromClipboard = $pasteWindow.FindName('btnPasteFromClipboard')
	$imgPastePreview = $pasteWindow.FindName('imgPastePreview')
	$txtPasteInfo = $pasteWindow.FindName('txtPasteInfo')
	$txtPasteComment = $pasteWindow.FindName('txtPasteComment')
	$btnSavePastedJpeg = $pasteWindow.FindName('btnSavePastedJpeg')
	$btnCancelPaste = $pasteWindow.FindName('btnCancelPaste')

	$clipboardBitmap = $null

	$loadClipboardImage = {
		try {
			if (-not [System.Windows.Clipboard]::ContainsImage()) {
				[System.Windows.MessageBox]::Show(
					'Clipboard does not currently contain an image.',
					'Paste Image',
					[System.Windows.MessageBoxButton]::OK,
					[System.Windows.MessageBoxImage]::Information
				) | Out-Null
				return
			}

			$clipboardBitmap = [System.Windows.Clipboard]::GetImage()
			if (-not $clipboardBitmap) {
				throw 'Clipboard image retrieval returned no bitmap.'
			}

			$imgPastePreview.Source = $clipboardBitmap
			$txtPasteInfo.Text = ('Clipboard image loaded: {0} x {1} px' -f [int]$clipboardBitmap.PixelWidth, [int]$clipboardBitmap.PixelHeight)
		} catch {
			[System.Windows.MessageBox]::Show(
				"Failed to read clipboard image: $($_.Exception.Message)",
				'Paste Image Error',
				[System.Windows.MessageBoxButton]::OK,
				[System.Windows.MessageBoxImage]::Error
			) | Out-Null
		}
	}

	$btnPasteFromClipboard.Add_Click({ & $loadClipboardImage })

	$pasteWindow.Add_Loaded({
		if ([System.Windows.Clipboard]::ContainsImage()) {
			& $loadClipboardImage
		}
	})

	$btnCancelPaste.Add_Click({
		$pasteWindow.DialogResult = $false
		$pasteWindow.Close()
	})

	$btnSavePastedJpeg.Add_Click({
		$bitmapToSave = $imgPastePreview.Source -as [System.Windows.Media.Imaging.BitmapSource]
		if (-not $bitmapToSave -and [System.Windows.Clipboard]::ContainsImage()) {
			$bitmapToSave = [System.Windows.Clipboard]::GetImage()
			if ($bitmapToSave) {
				$clipboardBitmap = $bitmapToSave
				$imgPastePreview.Source = $bitmapToSave
				$txtPasteInfo.Text = ('Clipboard image loaded: {0} x {1} px' -f [int]$bitmapToSave.PixelWidth, [int]$bitmapToSave.PixelHeight)
			}
		}

		if (-not $bitmapToSave) {
			[System.Windows.MessageBox]::Show(
				'No image is available to save. Clipboard is empty or does not contain an image.',
				'Save JPEG',
				[System.Windows.MessageBoxButton]::OK,
				[System.Windows.MessageBoxImage]::Warning
			) | Out-Null
			return
		}

		$sfd = New-Object Microsoft.Win32.SaveFileDialog
		$sfd.Filter = 'JPEG Image (*.jpg)|*.jpg|JPEG Image (*.jpeg)|*.jpeg|JFIF Image (*.jfif)|*.jfif|All Files (*.*)|*.*'
		$sfd.DefaultExt = '.jpg'
		$sfd.AddExtension = $true
		$sfd.OverwritePrompt = $true
		$sfd.FileName = ('PastedImage_{0}.jpg' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))

		if (-not $sfd.ShowDialog()) {
			return
		}

		$targetPath = [string]$sfd.FileName
		if (-not ($targetPath -match '\.(jpg|jpeg|jfif)$')) {
			$targetPath = $targetPath + '.jpg'
		}

		$stream = $null
		try {
			$encoder = New-Object System.Windows.Media.Imaging.JpegBitmapEncoder
			$encoder.QualityLevel = 100
			$encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmapToSave))

			$stream = [System.IO.File]::Open($targetPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
			$encoder.Save($stream)
			$stream.Flush()
			$stream.Dispose()
			$stream = $null

			# Reuse the same metadata embedding path used by inline edit Save.
			Set-JpegComment -Path $targetPath -CommentText ([string]$txtPasteComment.Text)

			$pasteWindow.Tag = $targetPath
			$pasteWindow.DialogResult = $true
			$pasteWindow.Close()
		} catch {
			[System.Windows.MessageBox]::Show(
				"Failed to save JPEG: $($_.Exception.Message)",
				'Save JPEG Error',
				[System.Windows.MessageBoxButton]::OK,
				[System.Windows.MessageBoxImage]::Error
			) | Out-Null
		} finally {
			if ($stream) { $stream.Dispose() }
		}
	})

	$result = $pasteWindow.ShowDialog()
	try {
		$viewerSettings.PasteWindow.Left = [double]$pasteWindow.Left
		$viewerSettings.PasteWindow.Top = [double]$pasteWindow.Top
		$viewerSettings.PasteWindow.Width = [double]$pasteWindow.Width
		$viewerSettings.PasteWindow.Height = [double]$pasteWindow.Height
	} catch {
	}
	if ($result -eq $true -and $pasteWindow.Tag) {
		return [string]$pasteWindow.Tag
	}

	return $null
}

# FUNCTION: New-DebugWindow
# PURPOSE: Create a top-most debug/metrics window for real-time performance monitoring
# DISPLAYS:
#   - Current image dimensions and DPI
#   - File size and compression ratio
#   - Current zoom percentage
#   - Comment length and presence indicator
#   - Live metrics text (detailed debugging info)
#   - Real-time clock updated every second
#   - Thumbnail of currently displayed image
# FEATURES:
#   - Always-on-top behavior (Topmost="True")
#   - Animated visual indicators with color gradients
#   - Jump button to move window across screens
#   - Minimize button for convenience
#   - Reusable (hides instead of closing) to preserve WPF state
# RETURNS: [Window] debug window object (kept invisible until Show-AboutDialog opens it)
function New-DebugWindow {
	[xml]$debugXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
		xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
		Title="JPEG Viewer Debug"
		Width="520"
		Height="595"
		Topmost="True"
		ResizeMode="CanResizeWithGrip"
		WindowStartupLocation="Manual"
		Background="#0F172A"
		Foreground="#E2E8F0">
	<Window.Triggers>
		<EventTrigger RoutedEvent="Window.Loaded">
			<BeginStoryboard>
				<Storyboard RepeatBehavior="Forever" AutoReverse="True">
					<DoubleAnimation Storyboard.TargetName="icoDebugTarget" Storyboard.TargetProperty="Opacity" From="0.8" To="1.0" Duration="0:0:0.35"/>
					<DoubleAnimation Storyboard.TargetName="icoDebugTarget" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" From="0.92" To="1.22" Duration="0:0:0.35"/>
					<DoubleAnimation Storyboard.TargetName="icoDebugTarget" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" From="0.92" To="1.22" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="debugStatusBg" Storyboard.TargetProperty="(Border.Background).(SolidColorBrush.Color)" From="#0A0F1A" To="#1E293B" Duration="0:0:0.4"/>
					<ColorAnimation Storyboard.TargetName="debugStatusBorder" Storyboard.TargetProperty="(Border.BorderBrush).(SolidColorBrush.Color)" From="#334155" To="#60A5FA" Duration="0:0:0.4"/>
					<ColorAnimation Storyboard.TargetName="targetOuterStroke" Storyboard.TargetProperty="(Shape.Stroke).(SolidColorBrush.Color)" From="#FFFF0000" To="#FF00FFFF" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetInnerStroke" Storyboard.TargetProperty="(Shape.Stroke).(SolidColorBrush.Color)" From="#FF00FF00" To="#FFFF00FF" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetCenterFill" Storyboard.TargetProperty="(Shape.Fill).(SolidColorBrush.Color)" From="#FFFFFFFF" To="#FFFFFF00" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetCrossStrokeTop" Storyboard.TargetProperty="(Shape.Stroke).(SolidColorBrush.Color)" From="#FFFF7F00" To="#FF7F00FF" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetCrossStrokeBottom" Storyboard.TargetProperty="(Shape.Stroke).(SolidColorBrush.Color)" From="#FF00FFFF" To="#FFFF0000" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetCrossStrokeLeft" Storyboard.TargetProperty="(Shape.Stroke).(SolidColorBrush.Color)" From="#FFFFFF00" To="#FF0000FF" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetCrossStrokeRight" Storyboard.TargetProperty="(Shape.Stroke).(SolidColorBrush.Color)" From="#FFFF00FF" To="#FF00FF00" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetFrameBorderBrushA" Storyboard.TargetProperty="(GradientStop.Color)" From="#FFFF0000" To="#FF0000FF" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetFrameBorderBrushB" Storyboard.TargetProperty="(GradientStop.Color)" From="#FFFFFF00" To="#FF00FFFF" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetFrameBorderBrushC" Storyboard.TargetProperty="(GradientStop.Color)" From="#FF00FF00" To="#FFFF00FF" Duration="0:0:0.35"/>
					<ColorAnimation Storyboard.TargetName="targetFrameBorderBrushD" Storyboard.TargetProperty="(GradientStop.Color)" From="#FF00FFFF" To="#FFFF7F00" Duration="0:0:0.35"/>
				</Storyboard>
			</BeginStoryboard>
		</EventTrigger>
	</Window.Triggers>
	<Grid Margin="10">
		<Grid.RowDefinitions>
			<RowDefinition Height="Auto"/>
			<RowDefinition Height="*"/>
			<RowDefinition Height="Auto"/>
		</Grid.RowDefinitions>
			<DockPanel Grid.Row="0" Margin="0,0,0,8" LastChildFill="False">
				<StackPanel DockPanel.Dock="Left" Orientation="Vertical">
					<StackPanel Orientation="Horizontal" VerticalAlignment="Center">
						<Grid Width="14" Height="14" Margin="0,0,6,0" ToolTip="Debug dialog icon">
							<Ellipse Width="13" Height="13" Stroke="#EF4444" StrokeThickness="1.2"/>
							<Ellipse Width="7" Height="7" Stroke="#FB7185" StrokeThickness="1.2"/>
							<Ellipse Width="2.2" Height="2.2" Fill="#FCA5A5"/>
							<Line X1="7" Y1="0" X2="7" Y2="3" Stroke="#EF4444" StrokeThickness="1"/>
							<Line X1="7" Y1="11" X2="7" Y2="14" Stroke="#EF4444" StrokeThickness="1"/>
							<Line X1="0" Y1="7" X2="3" Y2="7" Stroke="#EF4444" StrokeThickness="1"/>
							<Line X1="11" Y1="7" X2="14" Y2="7" Stroke="#EF4444" StrokeThickness="1"/>
						</Grid>
						<TextBlock Text="Image / View Metrics" FontSize="16" FontWeight="Bold" Foreground="#F8FAFC" VerticalAlignment="Center"/>
					</StackPanel>
					<StackPanel Orientation="Horizontal" Margin="0,4,0,0">
						<Button Name="btnDebugJumpScreen" Width="38" Height="24" Margin="0,0,6,0" ToolTip="Jump debug dialog to another screen" Background="#1E293B" BorderBrush="#60A5FA" BorderThickness="1.5" Cursor="Hand">
							<StackPanel Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center">
								<Polygon Points="2,6 10,2 10,5 16,5 16,7 10,7 10,10" Fill="#67E8F9" Margin="0,0,3,0"/>
								<TextBlock Text="↗" Foreground="#F8FAFC" FontWeight="Bold" FontSize="11"/>
							</StackPanel>
						</Button>
						<Button Name="btnDebugMinimize" Width="30" Height="24" ToolTip="Minimize debug dialog" Background="#1E293B" BorderBrush="#A5B4FC" BorderThickness="1.5" Cursor="Hand">
							<Rectangle Width="12" Height="2.2" Fill="#F8FAFC" RadiusX="0.8" RadiusY="0.8"/>
						</Button>
					</StackPanel>
				</StackPanel>
			<Border DockPanel.Dock="Right" Width="92" Height="74" CornerRadius="4" BorderBrush="#93C5FD" BorderThickness="1" Background="#020617" Padding="2">
				<Image Name="imgDebugThumb" Stretch="Uniform" ToolTip="Current JPEG thumbnail"/>
			</Border>
		</DockPanel>
		<Border Grid.Row="1" BorderBrush="#93C5FD" BorderThickness="2" Background="#F8FAFC" CornerRadius="4" Padding="8">
			<Grid>
				<Grid.RowDefinitions>
					<RowDefinition Height="Auto"/>
					<RowDefinition Height="Auto"/>
					<RowDefinition Height="Auto"/>
					<RowDefinition Height="Auto"/>
					<RowDefinition Height="*"/>
				</Grid.RowDefinitions>
				<TextBlock Name="txtDebugImageInfo" Grid.Row="0" FontSize="14" FontWeight="SemiBold" Foreground="#0B1220" Text="Image px: 0 x 0"/>
				<TextBlock Name="txtDebugFileSize" Grid.Row="1" Margin="0,2,0,0" FontSize="14" FontWeight="SemiBold" Foreground="#0B1220" Text="Current JPEG Size: n/a"/>
				<TextBlock Name="txtDebugZoomLine" Grid.Row="2" Margin="0,2,0,0" FontSize="14" FontWeight="SemiBold" Foreground="#0B1220" Text="Zoom: 100%"/>
				<StackPanel Grid.Row="3" Margin="0,2,0,4" Orientation="Horizontal" VerticalAlignment="Center">
					<Grid Name="icoDebugComment" Width="14" Height="16" Margin="0,0,6,0" VerticalAlignment="Center" Visibility="Collapsed" ToolTip="JPEG comment exists">
						<Border Width="13" Height="16" Background="#FACC15" BorderBrush="#A16207" BorderThickness="1" CornerRadius="1"/>
						<Polygon Points="8,1 12,1 12,5" Fill="#FEF9C3" Stroke="#A16207" StrokeThickness="0.8" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="5,0,0,0"/>
					</Grid>
					<TextBlock Name="txtDebugCommentInfo" FontSize="13" FontWeight="SemiBold" Foreground="#334155" Text="Comment length: 0"/>
				</StackPanel>
				<TextBox Name="txtDebugMetrics" Grid.Row="4" FontFamily="Consolas" FontSize="13" FontWeight="SemiBold" IsReadOnly="True" TextWrapping="Wrap" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" VerticalContentAlignment="Top" Padding="6" Background="#FFFFFF" Foreground="#0B1220" BorderBrush="#CBD5E1" BorderThickness="1"/>
			</Grid>
		</Border>
		<Border Name="debugStatusBg" Grid.Row="2" Margin="0,8,0,0" CornerRadius="4" BorderThickness="1" Padding="6,4">
			<Border.Background><SolidColorBrush Color="#0A0F1A"/></Border.Background>
			<Border.BorderBrush><SolidColorBrush x:Name="debugStatusBorder" Color="#334155"/></Border.BorderBrush>
			<DockPanel LastChildFill="False">
				<TextBlock Name="txtDebugDateTime" DockPanel.Dock="Left" FontSize="12" Foreground="#CBD5E1" Text="Thursday, 2000-01-01 00:00:00"/>
				<Border Name="targetFrameBox" DockPanel.Dock="Right" Width="32" Height="32" Margin="6,0,0,0" CornerRadius="2" BorderThickness="4" ToolTip="Debug target">
					<Border.BorderBrush>
						<LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
							<GradientStop x:Name="targetFrameBorderBrushA" Color="#FFFF0000" Offset="0.00"/>
							<GradientStop x:Name="targetFrameBorderBrushB" Color="#FFFFFF00" Offset="0.33"/>
							<GradientStop x:Name="targetFrameBorderBrushC" Color="#FF00FF00" Offset="0.66"/>
							<GradientStop x:Name="targetFrameBorderBrushD" Color="#FF00FFFF" Offset="1.00"/>
						</LinearGradientBrush>
					</Border.BorderBrush>
					<Border.Background><SolidColorBrush Color="#FF020617"/></Border.Background>
					<Grid Name="icoDebugTarget" Width="22" Height="22" Opacity="0.8" HorizontalAlignment="Center" VerticalAlignment="Center">
						<Grid.RenderTransform>
							<ScaleTransform ScaleX="1" ScaleY="1"/>
						</Grid.RenderTransform>
						<Ellipse Name="targetOuterStroke" Width="20" Height="20" StrokeThickness="1.8" Opacity="1.0">
							<Ellipse.Stroke><SolidColorBrush Color="#FFFF0000"/></Ellipse.Stroke>
						</Ellipse>
						<Ellipse Name="targetInnerStroke" Width="10" Height="10" StrokeThickness="1.7" Opacity="1.0">
							<Ellipse.Stroke><SolidColorBrush Color="#FF00FF00"/></Ellipse.Stroke>
						</Ellipse>
						<Ellipse Name="targetCenterFill" Width="4.0" Height="4.0">
							<Ellipse.Fill><SolidColorBrush Color="#FFFFFFFF"/></Ellipse.Fill>
						</Ellipse>
						<Line Name="targetCrossStrokeTop" X1="11" Y1="0" X2="11" Y2="4" StrokeThickness="1.4"><Line.Stroke><SolidColorBrush Color="#FFFF7F00"/></Line.Stroke></Line>
						<Line Name="targetCrossStrokeBottom" X1="11" Y1="18" X2="11" Y2="22" StrokeThickness="1.4"><Line.Stroke><SolidColorBrush Color="#FF00FFFF"/></Line.Stroke></Line>
						<Line Name="targetCrossStrokeLeft" X1="0" Y1="11" X2="4" Y2="11" StrokeThickness="1.4"><Line.Stroke><SolidColorBrush Color="#FFFFFF00"/></Line.Stroke></Line>
						<Line Name="targetCrossStrokeRight" X1="18" Y1="11" X2="22" Y2="11" StrokeThickness="1.4"><Line.Stroke><SolidColorBrush Color="#FFFF00FF"/></Line.Stroke></Line>
					</Grid>
				</Border>
			</DockPanel>
		</Border>
	</Grid>
</Window>
"@

	$debugReader = New-Object System.Xml.XmlNodeReader $debugXaml
	return [Windows.Markup.XamlReader]::Load($debugReader)
}

function Update-DebugClock {
	if (-not $txtDebugDateTime) { return }
	$txtDebugDateTime.Text = (Get-Date).ToString('dddd, yyyy-MM-dd HH:mm:ss')
}

function Update-DebugMetrics {
	if (-not $txtDebugMetrics) { return }

	# Guard against accessing main window controls if they don't exist yet
	try {
		$imgPxW = if ($script:CurrentBitmap) { [int]$script:CurrentBitmap.PixelWidth } else { 0 }
		$imgPxH = if ($script:CurrentBitmap) { [int]$script:CurrentBitmap.PixelHeight } else { 0 }
		$zoomPct = [int]([Math]::Round($script:CurrentZoom * 100))
		$currentSizeText = 'n/a'
		if ($lbFiles -and $lbFiles.SelectedItem -and $lbFiles.SelectedItem.Size -is [long]) {
			$currentSizeText = Format-Bytes -Bytes ([long]$lbFiles.SelectedItem.Size)
		}

		$commentLength = 0
		if ($txtComment -and -not [string]::IsNullOrEmpty([string]$txtComment.Text)) {
			$commentLength = ([string]$txtComment.Text).Length
		}

		$viewportW = if ($svImage) { [Math]::Round([double]$svImage.ViewportWidth, 1) } else { 0 }
		$viewportH = if ($svImage) { [Math]::Round([double]$svImage.ViewportHeight, 1) } else { 0 }
		$extentW = if ($svImage) { [Math]::Round([double]$svImage.ExtentWidth, 1) } else { 0 }
		$extentH = if ($svImage) { [Math]::Round([double]$svImage.ExtentHeight, 1) } else { 0 }
		$offsetX = if ($svImage) { [Math]::Round([double]$svImage.HorizontalOffset, 1) } else { 0 }
		$offsetY = if ($svImage) { [Math]::Round([double]$svImage.VerticalOffset, 1) } else { 0 }

		if ($txtDebugImageInfo) { $txtDebugImageInfo.Text = "Image px: ${imgPxW} x ${imgPxH}" }
		if ($txtDebugFileSize) { $txtDebugFileSize.Text = "Current JPEG Size: $currentSizeText" }
		if ($txtDebugZoomLine) { $txtDebugZoomLine.Text = ('Zoom: {0}% ({1:N4})' -f $zoomPct, $script:CurrentZoom) }
		if ($txtDebugCommentInfo) { $txtDebugCommentInfo.Text = "Comment length: $commentLength" }
		if ($icoDebugComment) {
			$icoDebugComment.Visibility = if ($commentLength -gt 0) { 'Visible' } else { 'Collapsed' }
		}
		if ($imgDebugThumb) {
			$imgDebugThumb.Source = $script:CurrentBitmap
		}
		Update-DebugClock

		$clientW = if ($mainContentGrid) { [double]$mainContentGrid.ActualWidth } else { 0.0 }
		$clientH = if ($mainContentGrid) { [double]$mainContentGrid.ActualHeight } else { 0.0 }

		$txtDebugMetrics.Text = @(
			"Client (DIP):   {0:N1} x {1:N1}" -f $clientW, $clientH,
			"Coord Space:    (0,0) to ({0:N1},{1:N1})" -f $clientW, $clientH,
			"Viewport (DIP): ${viewportW} x ${viewportH}",
			"Extent (DIP):   ${extentW} x ${extentH}",
			"Offset (DIP):   X=${offsetX}  Y=${offsetY}",
			"Mode:           $($script:ZoomMode)"
		) -join [Environment]::NewLine
	} catch {
		# Silently ignore errors when main window context not available
	}
}

# =============================================================================
# MAIN APPLICATION WINDOW XAML & INITIALIZATION
# =============================================================================
# This section defines and loads the primary application window using inline XAML.
# The window layout uses a 3-row grid:
#   Row 0: Toolbar with buttons for file operations, zoom, fullscreen, etc.
#   Row 1: Main content (3-column: file list | splitter | image viewer + properties)
#   Row 2: Status bar with file/disk info and action feedback
#
# KEY FEATURES IN MAIN WINDOW:
#  • File list with card/table view toggle (right-click context menu)
#  • Image viewer with panning (left-drag) and zooming (mouse wheel)
#  • Metadata grid showing JPEG properties and URLs extracted from comments
#  • Comment editor with inline save/revert and copy-to-clipboard options
#  • Responsive splitters for resizing panels
#  • Full-screen presentation mode (hides UI chrome)
#
# XAML RESOURCES INCLUDED:
#  • Button styles: GreenPastel, RedPastel, BluePastel, OrangePastel, PurplePastel
#  • Combo box style for copy format selection
#  • Pulsing animations for navigation buttons and close button
#  • ListViewItem template for card-based file display

$windowOpenTag = if ($script:IsWebView2Available) {
	'<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" xmlns:wv2="clr-namespace:Microsoft.Web.WebView2.Wpf;assembly=Microsoft.Web.WebView2.Wpf" Title="WPF JPEG Viewer (PowerShell 5.1)" Width="1400" Height="900" MinWidth="1000" MinHeight="650" Background="#F3F5F8" WindowStartupLocation="CenterScreen" AllowDrop="True">'
} else {
	'<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="WPF JPEG Viewer (PowerShell 5.1)" Width="1400" Height="900" MinWidth="1000" MinHeight="650" Background="#F3F5F8" WindowStartupLocation="CenterScreen" AllowDrop="True">'
}

$svgHostMarkup = if ($script:IsWebView2Available) {
	'<wv2:WebView2 Name="svgViewer" Visibility="Collapsed"/>'
} else {
	'<WebBrowser Name="svgViewer" Visibility="Collapsed"/>'
}

$xamlText = @"
__WINDOW_OPEN__
	<Window.Resources>
		<Style x:Key="BaseActionButtonStyle" TargetType="Button">
			<Setter Property="FontWeight" Value="Bold"/>
			<Setter Property="FontSize" Value="13"/>
			<Setter Property="BorderThickness" Value="4"/>
			<Setter Property="Padding" Value="8,3"/>
			<Setter Property="Cursor" Value="Hand"/>
		</Style>
		<Style x:Key="GreenPastelButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
			<Setter Property="Background" Value="#CDEFD6"/>
			<Setter Property="BorderBrush" Value="#2E7D4E"/>
			<Setter Property="Foreground" Value="#123524"/>
		</Style>
		<Style x:Key="RedPastelButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
			<Setter Property="Background" Value="#F9D0D0"/>
			<Setter Property="BorderBrush" Value="#8F2A2A"/>
			<Setter Property="Foreground" Value="#3B0D0D"/>
		</Style>
		<Style x:Key="BluePastelButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
			<Setter Property="Background" Value="#CFE4FF"/>
			<Setter Property="BorderBrush" Value="#245A9E"/>
			<Setter Property="Foreground" Value="#102A4A"/>
		</Style>
		<Style x:Key="OrangePastelButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
			<Setter Property="Background" Value="#FFE2C2"/>
			<Setter Property="BorderBrush" Value="#A05814"/>
			<Setter Property="Foreground" Value="#4A250A"/>
		</Style>
		<Style x:Key="PurplePastelButtonStyle" TargetType="Button" BasedOn="{StaticResource BaseActionButtonStyle}">
			<Setter Property="Background" Value="#E9D5FF"/>
			<Setter Property="BorderBrush" Value="#6D28D9"/>
			<Setter Property="Foreground" Value="#3B0764"/>
		</Style>
		<Style x:Key="CopyComboStyle" TargetType="ComboBox">
			<Setter Property="Background" Value="#CDEFD6"/>
			<Setter Property="BorderBrush" Value="#2E7D4E"/>
			<Setter Property="Foreground" Value="#123524"/>
			<Setter Property="BorderThickness" Value="4"/>
			<Setter Property="FontWeight" Value="Bold"/>
			<Setter Property="FontSize" Value="13"/>
			<Setter Property="Padding" Value="6,2"/>
		</Style>
		<Style x:Key="PulsingCloseButtonStyle" TargetType="Button" BasedOn="{StaticResource RedPastelButtonStyle}">
			<Setter Property="Visibility" Value="Collapsed"/>
			<Setter Property="ToolTip" Value="Exit maximize mode"/>
			<Style.Triggers>
				<Trigger Property="Visibility" Value="Visible">
					<Trigger.EnterActions>
						<BeginStoryboard x:Name="ClosePulseStoryboard">
							<Storyboard RepeatBehavior="Forever" AutoReverse="True">
								<DoubleAnimation Storyboard.TargetProperty="Opacity" From="0.72" To="1.0" Duration="0:0:0.55"/>
							</Storyboard>
						</BeginStoryboard>
					</Trigger.EnterActions>
					<Trigger.ExitActions>
						<StopStoryboard BeginStoryboardName="ClosePulseStoryboard"/>
					</Trigger.ExitActions>
				</Trigger>
			</Style.Triggers>
		</Style>
		<Style x:Key="PulsingChevronButtonStyle" TargetType="Button">
			<Setter Property="Background" Value="#CFE4FF"/>
			<Setter Property="Foreground" Value="#102A4A"/>
			<Setter Property="BorderBrush" Value="#245A9E"/>
			<Setter Property="BorderThickness" Value="4"/>
			<Setter Property="Cursor" Value="Hand"/>
			<Setter Property="Opacity" Value="0.82"/>
			<Setter Property="FontWeight" Value="Bold"/>
			<Setter Property="FontSize" Value="13"/>
			<Setter Property="ToolTip" Value="Go to previous/next image"/>
			<Style.Triggers>
				<Trigger Property="Visibility" Value="Visible">
					<Trigger.EnterActions>
						<BeginStoryboard x:Name="PulseStoryboard">
							<Storyboard RepeatBehavior="Forever" AutoReverse="True">
								<DoubleAnimation Storyboard.TargetProperty="Opacity" From="0.55" To="0.95" Duration="0:0:0.7"/>
							</Storyboard>
						</BeginStoryboard>
					</Trigger.EnterActions>
					<Trigger.ExitActions>
						<StopStoryboard BeginStoryboardName="PulseStoryboard"/>
					</Trigger.ExitActions>
				</Trigger>
			</Style.Triggers>
		</Style>
	</Window.Resources>
	<Grid Margin="8">
		<Grid.RowDefinitions>
			<RowDefinition Height="Auto" />
			<RowDefinition Height="*" />
			<RowDefinition Height="Auto" />
		</Grid.RowDefinitions>

		<Border Name="topToolbarBorder" Grid.Row="0" Background="#FFFFFF" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="8" Margin="0,0,0,8">
			<Grid>
				<Grid.ColumnDefinitions>
					<ColumnDefinition Width="430"/>
					<ColumnDefinition Width="5"/>
					<ColumnDefinition Width="*"/>
				</Grid.ColumnDefinitions>

				<Border Grid.Column="0" Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="4" Padding="6" Margin="0,0,0,0">
					<StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
						<Button Name="btnAddFiles" Content="Add Files" Width="96" Margin="0,0,6,0" ToolTip="Add one or more image files (.jpg/.jpeg/.jfif/.svg)" Style="{StaticResource GreenPastelButtonStyle}"/>
						<Button Name="btnAddFolder" Content="Add Folder" Width="102" Margin="0,0,6,0" ToolTip="Add supported image files from a folder" Style="{StaticResource GreenPastelButtonStyle}"/>
						<Button Name="btnPasteImage" Content="Paste" Width="96" Margin="0,0,6,0" ToolTip="Paste image from clipboard, add JPEG comment, then save as .jpg/.jpeg/.jfif" Style="{StaticResource GreenPastelButtonStyle}"/>
						<Button Name="btnClearFiles" Content="Clear" Width="76" ToolTip="Clear loaded files and reset viewer state" Style="{StaticResource RedPastelButtonStyle}"/>
					</StackPanel>
				</Border>

				<Border Grid.Column="2" Background="#F8FAFC" BorderBrush="#E2E8F0" BorderThickness="1" CornerRadius="4" Padding="6" Margin="0,0,0,0">
					<DockPanel LastChildFill="False">
						<StackPanel Orientation="Horizontal" DockPanel.Dock="Left">
							<Button Name="btnPrev" Content="Prev" Width="82" Margin="0,0,6,0" ToolTip="Select previous file" Style="{StaticResource BluePastelButtonStyle}"/>
							<Button Name="btnNext" Content="Next" Width="82" Margin="0,0,12,0" ToolTip="Select next file" Style="{StaticResource BluePastelButtonStyle}"/>
							<Button Name="btnToggleFullscreen" Content="Maximize" Width="102" Margin="0,0,12,0" ToolTip="Maximize image area with bottom comment panel" Style="{StaticResource PurplePastelButtonStyle}"/>
							<Button Name="btnFit" Content="Fit" Width="66" Margin="0,0,6,0" ToolTip="Fit image to visible viewer area" Style="{StaticResource BluePastelButtonStyle}"/>
							<Button Name="btnFitWidth" Content="Fit Width" Width="90" Margin="0,0,6,0" ToolTip="Fit image width to viewer area" Style="{StaticResource BluePastelButtonStyle}"/>
							<Button Name="btnFitHeight" Content="Fit Height" Width="90" Margin="0,0,6,0" ToolTip="Fit image height to viewer area" Style="{StaticResource BluePastelButtonStyle}"/>
							<Button Name="btnResetView" Content="R" Width="32" Margin="0,0,10,0" ToolTip="Reset view: fit image and scroll to top-left" Style="{StaticResource BluePastelButtonStyle}"/>
							<Button Name="btnSvgMagnifier" Content="Magnifier" Width="92" Margin="0,0,10,0" ToolTip="Open SVG vector magnifier window" Style="{StaticResource PurplePastelButtonStyle}" Visibility="Collapsed"/>
							<Button Name="btnZoomOut" Content="-" Width="40" Margin="0,0,6,0" ToolTip="Zoom out" Style="{StaticResource OrangePastelButtonStyle}"/>
							<Button Name="btnZoomIn" Content="+" Width="40" ToolTip="Zoom in" Style="{StaticResource OrangePastelButtonStyle}"/>
						</StackPanel>
						<TextBlock Name="txtZoom" DockPanel.Dock="Right" VerticalAlignment="Center" FontWeight="SemiBold" Foreground="#2D3748" Text="Zoom: 100%" ToolTip="Current zoom percentage"/>
					</DockPanel>
				</Border>
			</Grid>
		</Border>

		<Grid Name="mainContentGrid" Grid.Row="1">
			<Grid.ColumnDefinitions>
				<ColumnDefinition Width="320" />
				<ColumnDefinition Width="5" />
				<ColumnDefinition Width="*" />
			</Grid.ColumnDefinitions>

			<Border Name="fileListBorder" Grid.Column="0" Background="White" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="4">
				<DockPanel LastChildFill="True">
					<TextBlock DockPanel.Dock="Top" Text="Loaded Image Files" FontWeight="SemiBold" Margin="6,4,6,6"/>
					<ListView Name="lbFiles" AllowDrop="True" BorderThickness="0" SelectionMode="Extended" ToolTip="Loaded images. Drag files or folders from Explorer. Ctrl+click to multi-select." ScrollViewer.HorizontalScrollBarVisibility="Disabled" ScrollViewer.VerticalScrollBarVisibility="Auto">
						<ListView.ContextMenu>
							<ContextMenu>
								<MenuItem Name="miRemoveFromList" Header="Remove File From List" ToolTip="Remove selected file(s) from this list only"/>
							</ContextMenu>
						</ListView.ContextMenu>
						<ListView.ItemsPanel>
							<ItemsPanelTemplate>
								<WrapPanel IsItemsHost="True" Orientation="Horizontal"/>
							</ItemsPanelTemplate>
						</ListView.ItemsPanel>
						<ListView.ItemContainerStyle>
							<Style TargetType="ListViewItem">
								<Setter Property="HorizontalContentAlignment" Value="Stretch"/>
								<Setter Property="VerticalContentAlignment" Value="Stretch"/>
								<Setter Property="Margin" Value="4"/>
								<Setter Property="Padding" Value="0"/>
								<Setter Property="Background" Value="Transparent"/>
								<Setter Property="BorderThickness" Value="0"/>
								<Setter Property="FocusVisualStyle" Value="{x:Null}"/>
								<Style.Triggers>
									<Trigger Property="IsSelected" Value="True">
										<Setter Property="Background" Value="#DBEAFE"/>
									</Trigger>
								</Style.Triggers>
							</Style>
						</ListView.ItemContainerStyle>
						<ListView.ItemTemplate>
							<DataTemplate>
								<Border CornerRadius="8" BorderBrush="#D7DDE6" BorderThickness="1" Background="White" Padding="8" Width="260">
									<StackPanel>
										<DockPanel LastChildFill="True">
											<Grid DockPanel.Dock="Left" Width="18" Height="18" Margin="0,0,6,0" VerticalAlignment="Top">
												<Border Width="13" Height="16" Background="#FACC15" BorderBrush="#A16207" BorderThickness="1" CornerRadius="1">
													<Border.Style>
														<Style TargetType="Border">
															<Setter Property="Visibility" Value="Collapsed"/>
															<Setter Property="ToolTip" Value=""/>
															<Style.Triggers>
																<DataTrigger Binding="{Binding HasComment}" Value="True">
																	<Setter Property="Visibility" Value="Visible"/>
																	<Setter Property="ToolTip" Value="{Binding CommentToolTip}"/>
																</DataTrigger>
															</Style.Triggers>
														</Style>
													</Border.Style>
												</Border>
												<Polygon Points="8,1 12,1 12,5" Fill="#FEF9C3" Stroke="#A16207" StrokeThickness="0.8" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="5,0,0,0"/>
											</Grid>
											<TextBlock Text="{Binding Name}" FontWeight="Bold" Foreground="#0F172A" TextWrapping="Wrap" ToolTip="{Binding FullPath}"/>
										</DockPanel>
										<TextBlock Margin="0,5,0,0" Foreground="#475569" Text="{Binding LastModified}"/>
										<UniformGrid Margin="0,6,0,0" Columns="3">
											<Border Margin="0,0,4,0" CornerRadius="4" Background="#FFF7ED" Padding="4">
												<TextBlock Text="{Binding FormatTag}" FontWeight="Bold" Foreground="#9A3412" HorizontalAlignment="Center" ToolTip="File format indicator"/>
											</Border>
											<Border Margin="0,0,4,0" CornerRadius="4" Background="#EEF2FF" Padding="4">
												<TextBlock Text="{Binding PixelWidth, StringFormat=W {0}}" FontWeight="SemiBold" Foreground="#1E3A8A" HorizontalAlignment="Center"/>
											</Border>
											<Border Margin="0,0,4,0" CornerRadius="4" Background="#ECFDF5" Padding="4">
												<TextBlock Text="{Binding PixelHeight, StringFormat=H {0}}" FontWeight="SemiBold" Foreground="#166534" HorizontalAlignment="Center"/>
											</Border>
											<Border CornerRadius="4" Background="#F0FDFA" Padding="4">
												<TextBlock Text="{Binding DpiDisplay, StringFormat=DPI {0}}" FontWeight="SemiBold" Foreground="#9A3412" HorizontalAlignment="Center"/>
											</Border>
										</UniformGrid>
										<Border Margin="0,4,0,0" CornerRadius="4" Background="#F0FDFA" Padding="4">
											<Border.Style>
												<Style TargetType="Border">
													<Setter Property="Visibility" Value="Visible"/>
													<Style.Triggers>
														<DataTrigger Binding="{Binding ResolutionName}" Value="">
															<Setter Property="Visibility" Value="Collapsed"/>
														</DataTrigger>
													</Style.Triggers>
												</Style>
											</Border.Style>
											<TextBlock Text="{Binding ResolutionName}" FontWeight="Bold" Foreground="#134E4A" HorizontalAlignment="Center" FontSize="13"/>
										</Border>
										<DockPanel Margin="0,6,0,0" LastChildFill="False">
											<TextBlock DockPanel.Dock="Left" Text="{Binding SizeDisplay}" FontWeight="SemiBold" Foreground="#0F172A"/>
											<TextBlock DockPanel.Dock="Right" Text="{Binding CompressionRatio, StringFormat=Ratio {0}}" FontWeight="SemiBold" Foreground="#334155"/>
										</DockPanel>
									</StackPanel>
								</Border>
							</DataTemplate>
						</ListView.ItemTemplate>
					</ListView>
				</DockPanel>
			</Border>

				<GridSplitter Name="fileListSplitter" Grid.Column="1" Width="5" HorizontalAlignment="Stretch" Background="#CBD5E0" ShowsPreview="True" ToolTip="Resize file list and viewer panels"/>

				<Grid Name="viewerPanelGrid" Grid.Column="2">
				<Grid.RowDefinitions>
					<RowDefinition Height="*" MinHeight="180"/>
					<RowDefinition Height="5" />
					<RowDefinition Height="290" MinHeight="190"/>
				</Grid.RowDefinitions>

				<Border Grid.Row="0" Background="Black" CornerRadius="6" BorderBrush="#D7DDE6" BorderThickness="1" ClipToBounds="True" ToolTip="Mouse wheel zoom. Left-drag to pan image.">
					<Grid Name="imageHost">
						__SVG_HOST__
						<ScrollViewer Name="svImage" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Auto" Focusable="False" CanContentScroll="False" PanningMode="Both" Cursor="Hand" ToolTip="Mouse wheel zoom. Left-drag to pan image.">
							<Grid Name="imgContainer">
								<Image Name="imgViewer" Stretch="None" RenderOptions.BitmapScalingMode="HighQuality" HorizontalAlignment="Left" VerticalAlignment="Top"/>
							</Grid>
						</ScrollViewer>

						<Button Name="btnOverlayPrev" Content="&lt;" Width="48" Height="80" HorizontalAlignment="Left" VerticalAlignment="Center" Margin="12,0,0,0" Visibility="Collapsed" FontSize="26" FontWeight="Bold" Style="{StaticResource PulsingChevronButtonStyle}" ToolTip="Previous image"/>
						<Button Name="btnOverlayNext" Content="&gt;" Width="48" Height="80" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0" Visibility="Collapsed" FontSize="26" FontWeight="Bold" Style="{StaticResource PulsingChevronButtonStyle}" ToolTip="Next image"/>
					</Grid>
				</Border>

				<GridSplitter Name="viewerMetaSplitter" Grid.Row="1" Height="5" HorizontalAlignment="Stretch" Background="#CBD5E0" ShowsPreview="True" ToolTip="Resize viewer and metadata panels"/>

					<Grid Name="metadataGrid" Grid.Row="2">
					<Grid.RowDefinitions>
							<RowDefinition Height="2*" MinHeight="112"/>
							<RowDefinition Height="*" MinHeight="72"/>
					</Grid.RowDefinitions>

					<Border Name="propsBorder" Grid.Row="0" Background="White" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="6" Margin="0,0,0,6">
						<DockPanel>
							<DockPanel DockPanel.Dock="Top" LastChildFill="False" Margin="0,0,0,6">
								<TextBlock Name="txtPropsLabel" DockPanel.Dock="Left" Text="Image Properties" FontWeight="SemiBold" Margin="2,0,0,0" VerticalAlignment="Center"/>
								<StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
									<ComboBox Name="cmbCopyFormat" Width="180" Margin="0,0,6,0" SelectedIndex="0" ToolTip="Choose export format for property copy" Style="{StaticResource CopyComboStyle}">
										<ComboBoxItem Content="Text"/>
										<ComboBoxItem Content="PSObject format"/>
										<ComboBoxItem Content="CSV"/>
										<ComboBoxItem Content="TSV Tab separated"/>
									</ComboBox>
									<Button Name="btnCopyProps" Content="Copy Properties" Width="136" Margin="0,0,6,0" ToolTip="Copy properties grid to clipboard in selected format" Style="{StaticResource GreenPastelButtonStyle}"/>
									<Button Name="btnCopyImage" Content="Copy Image" Width="98" ToolTip="Copy currently displayed image to clipboard" Style="{StaticResource GreenPastelButtonStyle}"/>
								</StackPanel>
							</DockPanel>
							<DataGrid Name="dgProps" AutoGenerateColumns="False" IsReadOnly="True" SelectionMode="Single" GridLinesVisibility="Horizontal" HeadersVisibility="Column" CanUserAddRows="False" CanUserDeleteRows="False" CanUserResizeRows="False" ToolTip="Image metadata and extracted URLs from comments">
								<DataGrid.RowStyle>
									<Style TargetType="DataGridRow">
										<Style.Triggers>
											<DataTrigger Binding="{Binding IsUrl}" Value="True">
												<Setter Property="Background" Value="#DBEAFE"/>
											</DataTrigger>
										</Style.Triggers>
									</Style>
								</DataGrid.RowStyle>
								<DataGrid.Columns>
									<DataGridTextColumn Header="Property" Binding="{Binding Property}" Width="220"/>
									<DataGridTemplateColumn Header="Value" Width="*">
										<DataGridTemplateColumn.CellTemplate>
											<DataTemplate>
												<TextBlock Text="{Binding Value}" TextWrapping="Wrap">
													<TextBlock.Style>
														<Style TargetType="TextBlock">
															<Setter Property="Foreground" Value="#1F2937"/>
															<Setter Property="Cursor" Value="Arrow"/>
															<Style.Triggers>
																<DataTrigger Binding="{Binding IsUrl}" Value="True">
																	<Setter Property="Foreground" Value="#0A58CA"/>
																	<Setter Property="TextDecorations" Value="Underline"/>
																	<Setter Property="Cursor" Value="Hand"/>
																</DataTrigger>
															</Style.Triggers>
														</Style>
													</TextBlock.Style>
												</TextBlock>
											</DataTemplate>
										</DataGridTemplateColumn.CellTemplate>
									</DataGridTemplateColumn>
								</DataGrid.Columns>
							</DataGrid>
						</DockPanel>
					</Border>

					<Border Name="commentBorder" Grid.Row="1" Background="White" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="6">
						<DockPanel>
							<DockPanel DockPanel.Dock="Top" LastChildFill="False" Margin="0,0,0,6">
								<StackPanel DockPanel.Dock="Left" Orientation="Horizontal">
									<Grid Name="icoComment" Width="14" Height="16" Margin="2,0,6,0" VerticalAlignment="Center" Visibility="Collapsed" ToolTip="Image comment exists">
										<Border Width="13" Height="16" Background="#FACC15" BorderBrush="#A16207" BorderThickness="1" CornerRadius="1"/>
										<Polygon Points="8,1 12,1 12,5" Fill="#FEF9C3" Stroke="#A16207" StrokeThickness="0.8" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="5,0,0,0"/>
									</Grid>
									<TextBlock Name="txtCommentLabel" Text="Image Comment" FontWeight="Bold" FontSize="14" Margin="0,0,0,0" VerticalAlignment="Center"/>
								</StackPanel>
								<StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
									<Button Name="btnCloseFullscreen" Content="Close" Width="86" Margin="0,0,6,0" ToolTip="Exit maximize mode and restore the normal viewer" Style="{StaticResource PulsingCloseButtonStyle}"/>
									<Button Name="btnEditComment" Content="Edit" Width="72" Margin="0,0,6,0" ToolTip="Edit image comment inline" Style="{StaticResource RedPastelButtonStyle}"/>
									<Button Name="btnSaveComment" Content="Save" Width="78" Margin="0,0,6,0" Visibility="Collapsed" ToolTip="Save inline image comment changes" Style="{StaticResource GreenPastelButtonStyle}"/>
									<Button Name="btnRevertComment" Content="Revert" Width="86" Margin="0,0,6,0" Visibility="Collapsed" ToolTip="Discard inline edits and restore original comment" Style="{StaticResource RedPastelButtonStyle}"/>
									<Button Name="btnCopyComment" Content="Copy Comment" Width="122" ToolTip="Copy image comment text to clipboard" Style="{StaticResource GreenPastelButtonStyle}"/>
								</StackPanel>
							</DockPanel>
							<TextBox Name="txtComment" IsReadOnly="True" TextWrapping="Wrap" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" Background="#FCFCFD" BorderBrush="#D7DDE6" BorderThickness="1" FontSize="14" FontWeight="Bold" ToolTip="Raw image comment text. Scroll to read long comments."/>
						</DockPanel>
					</Border>
				</Grid>
			</Grid>
		</Grid>

		<StatusBar Name="statusBarMain" Grid.Row="2" Background="#FFFFFF" BorderBrush="#D7DDE6" BorderThickness="1" Margin="0,8,0,0">
			<StatusBarItem>
				<Button Name="btnAbout" Content="About" Width="70" ToolTip="Show viewer about page and JPEG reference links" Style="{StaticResource PurplePastelButtonStyle}"/>
			</StatusBarItem>
			<Separator/>
			<StatusBarItem>
				<TextBlock Name="txtCurrentFile" ToolTip="Full path of selected file">
					<Run x:Name="runCurrentLabel" Text="Current: " FontWeight="Bold"/>
					<Run x:Name="runCurrentValue" Text="(none)" Foreground="#1E3A8A"/>
				</TextBlock>
			</StatusBarItem>
			<Separator/>
			<StatusBarItem>
				<TextBlock Name="txtCounts" ToolTip="Files loaded, total size, and disk free space">
					<Run x:Name="runFilesLabel" Text="Files: " FontWeight="Bold"/>
					<Run x:Name="runFilesValue" Text="0" Foreground="#1E3A8A"/>
					<Run Text=" | "/>
					<Run x:Name="runTotalLabel" Text="Total Size: " FontWeight="Bold"/>
					<Run x:Name="runTotalValue" Text="0 KB" Foreground="#1E3A8A"/>
					<Run Text=" | "/>
					<Run x:Name="runDiskLabel" Text="Disk Free: " FontWeight="Bold"/>
					<Run x:Name="runDiskValue" Text="n/a" Foreground="#1E3A8A"/>
				</TextBlock>
			</StatusBarItem>
			<Separator/>
			<StatusBarItem>
				<TextBlock Name="txtWebView2State" Text="WebView2: unknown" ToolTip="Embedded SVG viewer diagnostics" Foreground="#475569" FontSize="12"/>
			</StatusBarItem>
			<Separator/>
			<StatusBarItem>
				<TextBlock Name="txtStatus" Text="Ready" ToolTip="Latest action/result" Foreground="#1E3A8A"/>
			</StatusBarItem>
		</StatusBar>
	</Grid>
</Window>
"@

$xamlText = $xamlText.Replace('__WINDOW_OPEN__', $windowOpenTag).Replace('__SVG_HOST__', $svgHostMarkup)
[xml]$xaml = $xamlText

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

$btnAddFiles = $window.FindName('btnAddFiles')
$btnAddFolder = $window.FindName('btnAddFolder')
$btnPasteImage = $window.FindName('btnPasteImage')
$btnClearFiles = $window.FindName('btnClearFiles')
$btnPrev = $window.FindName('btnPrev')
$btnNext = $window.FindName('btnNext')
$btnToggleFullscreen = $window.FindName('btnToggleFullscreen')
$btnFit = $window.FindName('btnFit')
$btnFitWidth = $window.FindName('btnFitWidth')
$btnFitHeight = $window.FindName('btnFitHeight')
$btnResetView = $window.FindName('btnResetView')
$btnSvgMagnifier = $window.FindName('btnSvgMagnifier')
$btnZoomOut = $window.FindName('btnZoomOut')
$btnZoomIn = $window.FindName('btnZoomIn')
$txtZoom = $window.FindName('txtZoom')
$lbFiles = $window.FindName('lbFiles')
$imageHost = $window.FindName('imageHost')
$svgViewer = $window.FindName('svgViewer')
$svImage = $window.FindName('svImage')
$imgContainer = $window.FindName('imgContainer')
$imgViewer = $window.FindName('imgViewer')
$btnOverlayPrev = $window.FindName('btnOverlayPrev')
$btnOverlayNext = $window.FindName('btnOverlayNext')
$dgProps = $window.FindName('dgProps')
$txtPropsLabel = $window.FindName('txtPropsLabel')
$icoComment = $window.FindName('icoComment')
$txtCommentLabel = $window.FindName('txtCommentLabel')
$cmbCopyFormat = $window.FindName('cmbCopyFormat')
$btnCopyProps = $window.FindName('btnCopyProps')
$btnEditComment = $window.FindName('btnEditComment')
$btnSaveComment = $window.FindName('btnSaveComment')
$btnRevertComment = $window.FindName('btnRevertComment')
$btnCopyComment = $window.FindName('btnCopyComment')
$btnCopyImage = $window.FindName('btnCopyImage')
$btnCloseFullscreen = $window.FindName('btnCloseFullscreen')
$txtComment = $window.FindName('txtComment')
$runCurrentValue = $window.FindName('runCurrentValue')
$runFilesValue = $window.FindName('runFilesValue')
$runTotalValue = $window.FindName('runTotalValue')
$runDiskValue = $window.FindName('runDiskValue')
$txtWebView2State = $window.FindName('txtWebView2State')
$txtStatus = $window.FindName('txtStatus')
$txtCurrentFile = $window.FindName('txtCurrentFile')
$btnAbout = $window.FindName('btnAbout')
$miRemoveFromList = $window.FindName('miRemoveFromList')

$topToolbarBorder = $window.FindName('topToolbarBorder')
$mainContentGrid = $window.FindName('mainContentGrid')
$fileListBorder = $window.FindName('fileListBorder')
$fileListSplitter = $window.FindName('fileListSplitter')
$viewerPanelGrid = $window.FindName('viewerPanelGrid')
$viewerMetaSplitter = $window.FindName('viewerMetaSplitter')
$metadataGrid = $window.FindName('metadataGrid')
$propsBorder = $window.FindName('propsBorder')
$commentBorder = $window.FindName('commentBorder')
$statusBarMain = $window.FindName('statusBarMain')

$viewerSettings = Read-ViewerSettings

$files = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$lbFiles.ItemsSource = $files

$scaleTransform = New-Object System.Windows.Media.ScaleTransform
$imgViewer.RenderTransform = $scaleTransform
$imgViewer.RenderTransformOrigin = New-Object System.Windows.Point(0, 0)

$debugWindow = New-DebugWindow
$txtDebugMetrics = $debugWindow.FindName('txtDebugMetrics')
$txtDebugImageInfo = $debugWindow.FindName('txtDebugImageInfo')
$txtDebugFileSize = $debugWindow.FindName('txtDebugFileSize')
$txtDebugZoomLine = $debugWindow.FindName('txtDebugZoomLine')
$txtDebugCommentInfo = $debugWindow.FindName('txtDebugCommentInfo')
$txtDebugDateTime = $debugWindow.FindName('txtDebugDateTime')
$imgDebugThumb = $debugWindow.FindName('imgDebugThumb')
$icoDebugComment = $debugWindow.FindName('icoDebugComment')
$btnDebugJumpScreen = $debugWindow.FindName('btnDebugJumpScreen')
$btnDebugMinimize = $debugWindow.FindName('btnDebugMinimize')
$script:DebugToggleButtonRef = $null

$script:DebugClockTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:DebugClockTimer.Interval = [TimeSpan]::FromSeconds(1)
$script:DebugClockTimer.Add_Tick({ Update-DebugClock })
$script:DebugClockTimer.Start()
Update-DebugClock

function Update-WebView2Diagnostics {
	if (-not $txtWebView2State) { return }

	$isWebView2Available = if (Get-Variable -Name IsWebView2Available -Scope Script -ErrorAction SilentlyContinue) { [bool]$script:IsWebView2Available } else { $false }
	$isWebViewInitPending = if (Get-Variable -Name IsSvgWebViewInitPending -Scope Script -ErrorAction SilentlyContinue) { [bool]$script:IsSvgWebViewInitPending } else { $false }
	$isZoomSupported = if (Get-Variable -Name IsSvgBrowserZoomSupported -Scope Script -ErrorAction SilentlyContinue) { [bool]$script:IsSvgBrowserZoomSupported } else { $false }
	$isLensEnabled = if (Get-Variable -Name IsSvgLensEnabled -Scope Script -ErrorAction SilentlyContinue) { [bool]$script:IsSvgLensEnabled } else { $false }

	$state = 'disabled'
	$details = ''

	if ($isWebViewInitPending) {
		$state = 'initializing'
	} elseif (-not $isWebView2Available) {
		$state = 'unavailable'
	} elseif ($svgViewer -and $svgViewer.CoreWebView2) {
		$state = 'ready'
		try {
			$details = [string]$svgViewer.CoreWebView2.Environment.BrowserVersionString
		} catch {
			$details = ''
		}
	} else {
		$state = 'not-ready'
	}

	$zoomState = if ($isZoomSupported) { 'zoom=on' } else { 'zoom=off' }
	$lensState = if ($isLensEnabled) { 'lens=on' } else { 'lens=off' }
	$versionState = if ([string]::IsNullOrWhiteSpace($details)) { '' } else { " | ver=$details" }

	$txtWebView2State.Text = "WebView2: $state | $zoomState | $lensState$versionState"
}

Update-WebView2Diagnostics

if ($svgViewer) {
	# Keep wheel behavior available even while WebView2 is still initializing.
	$svgViewer.Add_PreviewMouseWheel({
		param($s, $e)
		if ($script:CurrentImageKind -ne 'Svg') { return }

		if ($script:IsSvgLensActive) {
			if ($e.Delta -gt 0) {
				$script:SvgLensZoom = [Math]::Min(12.0, $script:SvgLensZoom * 1.12)
			} else {
				$script:SvgLensZoom = [Math]::Max(1.0, $script:SvgLensZoom / 1.12)
			}
			Update-SvgLensZoom
			$e.Handled = $true
			return
		}

		if (-not $script:IsSvgBrowserZoomSupported) { return }
		if ($e.Delta -gt 0) {
			Set-Zoom -Value ($script:CurrentSvgZoom * 1.12) -Mode 'Custom'
		} else {
			Set-Zoom -Value ($script:CurrentSvgZoom / 1.12) -Mode 'Custom'
		}
		$e.Handled = $true
	})

	if ($script:IsWebView2Available) {
		$script:IsSvgWebViewInitPending = $true
		Update-WebView2Diagnostics
		$svgViewer.Add_CoreWebView2InitializationCompleted({
			param($sender, $eventArgs)
			$script:IsSvgWebViewInitPending = $false

			if (-not $eventArgs.IsSuccess) {
				$script:IsWebView2Available = $false
				$script:IsSvgLensEnabled = $false
				$script:IsSvgBrowserZoomSupported = $false
				$txtStatus.Text = 'Embedded WebView2 initialization failed. SVG lens disabled.'
				Update-WebView2Diagnostics
				Update-ViewerToolbarForCurrentImage
				return
			}

			try {
				$sender.CoreWebView2.Settings.AreDefaultContextMenusEnabled = $true
				$sender.CoreWebView2.Settings.AreDevToolsEnabled = $false
				$sender.CoreWebView2.Settings.IsStatusBarEnabled = $false

				# Set transparent background for WebView2 to blend with WPF container
				try {
					$sender.DefaultBackgroundColor = [System.Drawing.Color]::Transparent
				} catch {
					# DefaultBackgroundColor property may not be available in older WebView2 versions
				}

				$sender.CoreWebView2.add_NavigationCompleted({
					param($s, $e)
					if ($script:CurrentImageKind -ne 'Svg') { return }

					if (-not $e.IsSuccess) {
						$txtStatus.Text = "SVG navigation failed: $($e.WebErrorStatus)"
						return
					}

					$script:IsSvgBrowserZoomSupported = Test-SvgBrowserZoomSupport
					if (-not $script:IsSvgBrowserZoomSupported) {
						$txtZoom.Text = 'Zoom: external (Edge)'
						$txtStatus.Text = 'Embedded SVG zoom unavailable. Use Open in Edge.'
						Update-ViewerToolbarForCurrentImage
						return
					}
					Apply-FitMode
					if ($script:IsSvgLensActive) {
						Set-SvgLensState -Enable $true
					}
					$txtStatus.Text = 'SVG loaded successfully in embedded viewer.'
					Update-ViewerToolbarForCurrentImage
				})

				$script:IsSvgLensEnabled = $true
				$script:IsSvgBrowserZoomSupported = $true
				if ($script:CurrentImageKind -eq 'Svg' -and -not [string]::IsNullOrWhiteSpace($script:CurrentSvgPath) -and (Test-Path -LiteralPath $script:CurrentSvgPath -PathType Leaf)) {
					$sender.CoreWebView2.Navigate((New-Object System.Uri($script:CurrentSvgPath)).AbsoluteUri)
				}
				Update-WebView2Diagnostics
				Update-ViewerToolbarForCurrentImage
			} catch {
				$script:IsWebView2Available = $false
				$script:IsSvgLensEnabled = $false
				$script:IsSvgBrowserZoomSupported = $false
				$txtStatus.Text = "Embedded WebView2 setup warning: $($_.Exception.Message)"
				Update-WebView2Diagnostics
				Update-ViewerToolbarForCurrentImage
			}
		})

		try {
			# IMPORTANT: fire-and-forget init to avoid startup deadlocks before main window renders.
			$null = $svgViewer.EnsureCoreWebView2Async()
		} catch {
			$script:IsSvgWebViewInitPending = $false
			$script:IsWebView2Available = $false
			$script:IsSvgLensEnabled = $false
			$script:IsSvgBrowserZoomSupported = $false
			$txtStatus.Text = "Embedded WebView2 launch failed: $($_.Exception.Message)"
			Update-WebView2Diagnostics
		}
	}
}

$btnDebugMinimize.Add_Click({
	$debugWindow.WindowState = [System.Windows.WindowState]::Minimized
})

$btnDebugJumpScreen.Add_Click({
	$currentLeft = [double]$debugWindow.Left
	$currentTop = [double]$debugWindow.Top
	$currentWidth = [double]$debugWindow.Width
	$currentHeight = [double]$debugWindow.Height

	$vsLeft = [double][System.Windows.SystemParameters]::VirtualScreenLeft
	$vsTop = [double][System.Windows.SystemParameters]::VirtualScreenTop
	$vsWidth = [double][System.Windows.SystemParameters]::VirtualScreenWidth
	$vsHeight = [double][System.Windows.SystemParameters]::VirtualScreenHeight

	$centerX = $currentLeft + ($currentWidth / 2.0)
	$virtualMidX = $vsLeft + ($vsWidth / 2.0)

	if ($centerX -lt $virtualMidX) {
		$targetLeft = ($vsLeft + $vsWidth) - $currentWidth - 24.0
	} else {
		$targetLeft = $vsLeft + 24.0
	}

	$targetTop = [Math]::Max($vsTop + 16.0, [Math]::Min($currentTop, ($vsTop + $vsHeight) - $currentHeight - 16.0))
	$debugWindow.Left = $targetLeft
	$debugWindow.Top = $targetTop
	Clamp-WindowToVisibleScreen -Window $debugWindow -DefaultLeft $targetLeft -DefaultTop $targetTop
	$txtStatus.Text = 'Debug dialog jumped across screens.'
})

$debugWindow.Add_Closing({
	param($sender, $e)
	# Keep the debug window reusable; WPF cannot Show() a window once it has actually closed.
	$e.Cancel = $true
	$sender.Hide()
	if ($script:DebugToggleButtonRef) {
		$script:DebugToggleButtonRef.Content = 'Show Debug'
		$script:DebugToggleButtonRef.ToolTip = 'Show Debug window'
	}
})

# CRITICAL FIX: Stop clock timer when debug window is hidden to prevent memory leak
$debugWindow.Add_IsVisibleChanged({
	if ($debugWindow.IsVisible) {
		if ($script:DebugClockTimer) {
			$script:DebugClockTimer.Start()
		}
	} else {
		if ($script:DebugClockTimer) {
			$script:DebugClockTimer.Stop()
		}
	}
})

$script:CurrentBitmap = $null
$script:CurrentImageKind = 'Unknown'
$script:CurrentSvgPath = ''
$script:CurrentSvgBitmapPreviewPath = ''
$script:CurrentSvgSourceForPreview = ''
$script:SvgBitmapTempFiles = @{}
$script:CurrentSvgZoom = 1.0
$script:IsSvgWebViewInitPending = $false
$script:IsSvgBrowserZoomSupported = $script:IsWebView2Available
$script:IsSvgLensEnabled = $script:IsWebView2Available
$script:IsSvgLensActive = $false
$script:SvgBitmapPreviewEnabled = [bool]$viewerSettings.SvgBitmapPreviewEnabled
$script:SvgLensZoom = 2.0
$script:SvgLensSize = 220
$script:ZoomMode = 'Fit'
$script:CurrentZoom = 1.0
$script:IsFitPending = $true
$script:HasLoadedFirstImage = $false
$script:StartupImagePath = ''
$script:StartupSelectedFile = ''
$script:IsPanning = $false
$script:PanStartPoint = $null
$script:PanStartH = 0.0
$script:PanStartV = 0.0
$script:IsFullscreenMode = $false
$script:SavedWindowStyle = $null
$script:SavedResizeMode = $null
$script:SavedWindowState = $null
$script:SavedTopmost = $false
$script:SavedTopRowHeight = [System.Windows.GridLength]::Auto
$script:SavedStatusRowHeight = [System.Windows.GridLength]::Auto
$script:SavedLeftColumnWidth = New-Object System.Windows.GridLength(320)
$script:SavedSplitterColumnWidth = New-Object System.Windows.GridLength(5)
$script:SavedMetaRowHeight = New-Object System.Windows.GridLength(290)
$script:SavedMetaSplitterHeight = New-Object System.Windows.GridLength(5)
$script:SavedPropsRowHeight = New-Object System.Windows.GridLength(2, [System.Windows.GridUnitType]::Star)
$script:SavedCommentRowHeight = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
$script:SplitterCycleState = 0  # 0=original, 1=50%, 2=25%
$script:OriginalSplitterPosition = $null
$script:FileListSplitterCycleState = 0  # 0=original, 1=50%, 2=25%
$script:OriginalFileListWidth = $null
$script:IsCommentEditMode = $false
$script:OriginalCommentText = ''
$script:IsPropsExpandedBySplitterToggle = $false
$script:BeforeExpandMetaRow0 = New-Object System.Windows.GridLength(2, [System.Windows.GridUnitType]::Star)
$script:BeforeExpandMetaRow1 = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
$script:PreferredCardWidth = 320.0
$script:FileListLayoutMode = 'Card'
$script:PendingListDetails = New-Object 'System.Collections.Generic.Queue[object]'
$script:ListHydrateTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ListHydrateTimer.Interval = [TimeSpan]::FromMilliseconds(40)

$script:CardItemTemplate = $lbFiles.ItemTemplate
$script:CardItemsPanelTemplate = $lbFiles.ItemsPanel
$script:CardItemContainerStyle = $lbFiles.ItemContainerStyle
$script:CardListViewView = $lbFiles.View

$script:CurrentFileListSortProperty = 'Name'
$script:CurrentFileListSortDirection = [System.ComponentModel.ListSortDirection]::Ascending

$tableItemsPanelXaml = @"
<ItemsPanelTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
	<VirtualizingStackPanel/>
</ItemsPanelTemplate>
"@
$script:TableItemsPanelTemplate = [Windows.Markup.XamlReader]::Parse($tableItemsPanelXaml)

$tableIconTemplateXaml = @"
<DataTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
	<Grid Width="18" Height="18" HorizontalAlignment="Center" VerticalAlignment="Center">
		<Border Width="13" Height="16" Background="#FACC15" BorderBrush="#A16207" BorderThickness="1" CornerRadius="1">
			<Border.Style>
				<Style TargetType="Border">
					<Setter Property="Visibility" Value="Collapsed"/>
					<Setter Property="ToolTip" Value=""/>
					<Style.Triggers>
						<DataTrigger Binding="{Binding HasComment}" Value="True">
							<Setter Property="Visibility" Value="Visible"/>
							<Setter Property="ToolTip" Value="{Binding CommentToolTip}"/>
						</DataTrigger>
					</Style.Triggers>
				</Style>
			</Border.Style>
		</Border>
		<Polygon Points="8,1 12,1 12,5" Fill="#FEF9C3" Stroke="#A16207" StrokeThickness="0.8" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="5,0,0,0"/>
	</Grid>
</DataTemplate>
"@
$tableIconTemplate = [Windows.Markup.XamlReader]::Parse($tableIconTemplateXaml)

$tableGridView = New-Object System.Windows.Controls.GridView
$tableGridView.AllowsColumnReorder = $true

$colIcon = New-Object System.Windows.Controls.GridViewColumn
$colIcon.Header = 'C'
$colIcon.Width = 30
$colIcon.CellTemplate = $tableIconTemplate
[void]$tableGridView.Columns.Add($colIcon)

$colName = New-Object System.Windows.Controls.GridViewColumn
$colName.Header = 'Name'
$colName.Width = 150
$colName.DisplayMemberBinding = New-Object System.Windows.Data.Binding('Name')
[void]$tableGridView.Columns.Add($colName)

$colModified = New-Object System.Windows.Controls.GridViewColumn
$colModified.Header = 'Modified'
$colModified.Width = 124
$colModified.DisplayMemberBinding = New-Object System.Windows.Data.Binding('LastModified')
[void]$tableGridView.Columns.Add($colModified)

$colW = New-Object System.Windows.Controls.GridViewColumn
$colW.Header = 'W'
$colW.Width = 66
$colW.DisplayMemberBinding = New-Object System.Windows.Data.Binding('PixelWidth')
[void]$tableGridView.Columns.Add($colW)

$colH = New-Object System.Windows.Controls.GridViewColumn
$colH.Header = 'H'
$colH.Width = 66
$colH.DisplayMemberBinding = New-Object System.Windows.Data.Binding('PixelHeight')
[void]$tableGridView.Columns.Add($colH)

$colDpi = New-Object System.Windows.Controls.GridViewColumn
$colDpi.Header = 'DPI'
$colDpi.Width = 66
$colDpi.DisplayMemberBinding = New-Object System.Windows.Data.Binding('DpiDisplay')
[void]$tableGridView.Columns.Add($colDpi)

$colRes = New-Object System.Windows.Controls.GridViewColumn
$colRes.Header = 'Resolution'
$colRes.Width = 88
$colRes.DisplayMemberBinding = New-Object System.Windows.Data.Binding('ResolutionName')
[void]$tableGridView.Columns.Add($colRes)

$colSize = New-Object System.Windows.Controls.GridViewColumn
$colSize.Header = 'Size'
$colSize.Width = 82
$colSize.DisplayMemberBinding = New-Object System.Windows.Data.Binding('SizeDisplay')
[void]$tableGridView.Columns.Add($colSize)

$colRatio = New-Object System.Windows.Controls.GridViewColumn
$colRatio.Header = 'Ratio'
$colRatio.Width = 74
$colRatio.DisplayMemberBinding = New-Object System.Windows.Data.Binding('CompressionRatio')
[void]$tableGridView.Columns.Add($colRatio)

$script:TableGridView = $tableGridView

$tableItemContainerStyleXaml = @"
<Style xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="ListViewItem">
	<Setter Property="HorizontalContentAlignment" Value="Stretch"/>
	<Setter Property="VerticalContentAlignment" Value="Center"/>
	<Setter Property="Margin" Value="0"/>
	<Setter Property="Padding" Value="0"/>
	<Setter Property="Background" Value="Transparent"/>
	<Setter Property="BorderThickness" Value="0"/>
	<Style.Triggers>
		<Trigger Property="IsSelected" Value="True">
			<Setter Property="Background" Value="#DBEAFE"/>
		</Trigger>
	</Style.Triggers>
</Style>
"@
$script:TableItemContainerStyle = [Windows.Markup.XamlReader]::Parse($tableItemContainerStyleXaml)

$script:ListHydrateTimer.Add_Tick({
	$processed = 0
	$maxPerTick = 3
	$hasChanges = $false

	while ($script:PendingListDetails.Count -gt 0 -and $processed -lt $maxPerTick) {
		$item = $script:PendingListDetails.Dequeue()
		$processed++
		if (-not $item) { continue }
		if (-not $files.Contains($item)) { continue }
		if ($item.HasDetailsHydrated) { continue }
		if (-not (Test-Path -LiteralPath $item.FullPath -PathType Leaf)) { continue }

		try {
			$listDetails = Get-ImageListDetails -Path $item.FullPath
			$item.CompressionRatio = [string]$listDetails.CompressionRatio
			$item.PixelWidth = [string]$listDetails.PixelWidth
			$item.PixelHeight = [string]$listDetails.PixelHeight
			$item.DpiDisplay = [string]$listDetails.DpiDisplay
			$item.ResolutionName = [string]$listDetails.ResolutionName
			$item.HasComment = [bool]$listDetails.HasComment
			$item.CommentToolTip = if ([string]::IsNullOrWhiteSpace([string]$listDetails.CommentText)) { 'No image comment found.' } else { [string]$listDetails.CommentText }
			$item.HasDetailsHydrated = $true
			$hasChanges = $true
		} catch {
			$item.CompressionRatio = 'n/a'
			$item.PixelWidth = 'n/a'
			$item.PixelHeight = 'n/a'
			$item.DpiDisplay = 'n/a'
			$item.ResolutionName = ''
			$item.HasComment = $false
			$item.CommentToolTip = 'No image comment found.'
			$item.HasDetailsHydrated = $true
			$hasChanges = $true
		}
	}

	if ($hasChanges) {
		$lbFiles.Items.Refresh()
		if ($lbFiles.SelectedItem) { Update-Status }
	}

	if ($script:PendingListDetails.Count -eq 0) {
		$script:ListHydrateTimer.Stop()
	}
})

function Start-ListDetailsHydration {
	if (-not $script:PendingListDetails) { return }

	foreach ($item in $files) {
		if (-not $item) { continue }
		if ($item.HasDetailsHydrated) { continue }
		$script:PendingListDetails.Enqueue($item)
	}

	if ($script:PendingListDetails.Count -gt 0 -and -not $script:ListHydrateTimer.IsEnabled) {
		$script:ListHydrateTimer.Start()
	}
}

function Get-VisualChildOfType {
	param(
		[System.Windows.DependencyObject]$Parent,
		[Type]$TargetType
	)

	if (-not $Parent -or -not $TargetType) { return $null }

	$childCount = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($Parent)
	for ($i = 0; $i -lt $childCount; $i++) {
		$child = [System.Windows.Media.VisualTreeHelper]::GetChild($Parent, $i)
		if ($TargetType.IsInstanceOfType($child)) {
			return $child
		}

		$found = Get-VisualChildOfType -Parent $child -TargetType $TargetType
		if ($found) { return $found }
	}

	return $null
}

function Set-FileListCardItemWidth {
	if ($script:FileListLayoutMode -ne 'Card') { return }

	$wrapPanel = Get-VisualChildOfType -Parent $lbFiles -TargetType ([System.Windows.Controls.WrapPanel])
	if (-not $wrapPanel) {
		[void]$window.Dispatcher.BeginInvoke([Action]{ Set-FileListCardItemWidth }, [System.Windows.Threading.DispatcherPriority]::Loaded)
		return
	}

	# Calculate available width from the left pane (fileListBorder)
	$available = [double]$fileListBorder.ActualWidth - 20.0  # Account for padding/margins/scrollbar
	if ($available -le 0) { return }

	# Force WrapPanel to use the full available width so cards wrap within the pane
	# All cards are fixed width (260px in XAML) so they wrap predictably
	$wrapPanel.Width = $available
	$wrapPanel.ItemWidth = [double]::NaN
	$wrapPanel.ItemHeight = [double]::NaN
}

function Set-FileListLayoutMode {
	param([ValidateSet('Card', 'Table')][string]$Mode)

	if ($script:FileListLayoutMode -eq $Mode) {
		if ($Mode -eq 'Card') {
			Set-FileListCardItemWidth
		}
		return
	}

	if ($Mode -eq 'Table') {
		$lbFiles.ItemsPanel = $script:TableItemsPanelTemplate
		$lbFiles.ItemTemplate = $null
		$lbFiles.ItemContainerStyle = $script:TableItemContainerStyle
		$lbFiles.View = $script:TableGridView
	} else {
		$lbFiles.ItemsPanel = $script:CardItemsPanelTemplate
		$lbFiles.ItemTemplate = $script:CardItemTemplate
		$lbFiles.ItemContainerStyle = $script:CardItemContainerStyle
		$lbFiles.View = $script:CardListViewView
	}

	$script:FileListLayoutMode = $Mode
	$lbFiles.Items.Refresh()

	if ($Mode -eq 'Card') {
		Set-FileListCardItemWidth
	}
}

function Update-ResponsiveFileListLayout {
	$available = [double]$fileListBorder.ActualWidth
	if ($available -le 0) { return }

	$switchThreshold = $script:PreferredCardWidth * 1.6
	if ($available -gt $switchThreshold) {
		Set-FileListLayoutMode -Mode 'Table'
	} else {
		Set-FileListLayoutMode -Mode 'Card'
	}
}

function Get-FileListSortPropertyByHeader {
	param([string]$HeaderText)

	switch ($HeaderText) {
		'Name' { return 'Name' }
		'Modified' { return 'LastModified' }
		'W' { return 'PixelWidth' }
		'H' { return 'PixelHeight' }
		'DPI' { return 'DpiDisplay' }
		'Resolution' { return 'ResolutionName' }
		'Size' { return 'Size' }
		'Ratio' { return 'CompressionRatio' }
		default { return $null }
	}
}

function Set-FileListSort {
	param(
		[string]$PropertyName,
		[System.ComponentModel.ListSortDirection]$Direction
	)

	if ([string]::IsNullOrWhiteSpace($PropertyName)) { return }

	$view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($lbFiles.ItemsSource)
	if (-not $view) { return }

	$view.SortDescriptions.Clear()
	$view.SortDescriptions.Add((New-Object System.ComponentModel.SortDescription($PropertyName, $Direction)))
	$view.Refresh()

	$script:CurrentFileListSortProperty = $PropertyName
	$script:CurrentFileListSortDirection = $Direction
}

function Set-CommentEditMode {
	param([bool]$Enable)

	$script:IsCommentEditMode = $Enable
	if ($Enable) {
		$txtComment.IsReadOnly = $false
		$txtComment.Background = '#FFFFFF'
		$txtComment.BorderBrush = '#15803D'
		$txtComment.BorderThickness = '2'
		$btnEditComment.Visibility = 'Collapsed'
		$btnSaveComment.Visibility = 'Visible'
		$btnRevertComment.Visibility = 'Visible'
		$txtComment.Focus()
		$txtComment.CaretIndex = $txtComment.Text.Length
	} else {
		$txtComment.IsReadOnly = $true
		$txtComment.Background = '#FCFCFD'
		$txtComment.BorderBrush = '#D7DDE6'
		$txtComment.BorderThickness = '1'
		$btnEditComment.Visibility = 'Visible'
		$btnSaveComment.Visibility = 'Collapsed'
		$btnRevertComment.Visibility = 'Collapsed'
	}
}

function Get-WrappedIndex {
	param(
		[int]$Index,
		[int]$Count
	)

	if ($Count -le 0) { return -1 }
	while ($Index -lt 0) { $Index += $Count }
	if ($Index -ge $Count) { $Index = $Index % $Count }
	return $Index
}

function Update-NavTooltips {
	if ($files.Count -eq 0) {
		$btnPrev.ToolTip = 'Select previous file'
		$btnNext.ToolTip = 'Select next file'
		$btnOverlayPrev.ToolTip = 'Previous image'
		$btnOverlayNext.ToolTip = 'Next image'
		return
	}

	$currentIndex = if ($lbFiles.SelectedIndex -ge 0) { $lbFiles.SelectedIndex } else { 0 }
	$prevIndex = Get-WrappedIndex -Index ($currentIndex - 1) -Count $files.Count
	$nextIndex = Get-WrappedIndex -Index ($currentIndex + 1) -Count $files.Count
	$prevItem = $files[$prevIndex]
	$nextItem = $files[$nextIndex]

	$prevTip = "Previous: $($prevItem.Name)"
	$nextTip = "Next: $($nextItem.Name)"
	$btnPrev.ToolTip = $prevTip
	$btnNext.ToolTip = $nextTip
	$btnOverlayPrev.ToolTip = $prevTip
	$btnOverlayNext.ToolTip = $nextTip
}

function Set-FullscreenMode {
	param([bool]$Enable)

	if ($Enable -eq $script:IsFullscreenMode) { return }

	if ($Enable) {
		$script:SavedWindowStyle = $window.WindowStyle
		$script:SavedResizeMode = $window.ResizeMode
		$script:SavedWindowState = $window.WindowState
		$script:SavedTopmost = $window.Topmost
		$script:SavedTopRowHeight = $mainContentGrid.Parent.RowDefinitions[0].Height
		$script:SavedStatusRowHeight = $mainContentGrid.Parent.RowDefinitions[2].Height
		$script:SavedLeftColumnWidth = $mainContentGrid.ColumnDefinitions[0].Width
		$script:SavedSplitterColumnWidth = $mainContentGrid.ColumnDefinitions[1].Width
		$script:SavedMetaRowHeight = $viewerPanelGrid.RowDefinitions[2].Height
		$script:SavedMetaSplitterHeight = $viewerPanelGrid.RowDefinitions[1].Height
		$script:SavedPropsRowHeight = $metadataGrid.RowDefinitions[0].Height
		$script:SavedCommentRowHeight = $metadataGrid.RowDefinitions[1].Height

		$mainContentGrid.Parent.RowDefinitions[0].Height = New-Object System.Windows.GridLength(0)
		$mainContentGrid.Parent.RowDefinitions[2].Height = New-Object System.Windows.GridLength(0)
		$mainContentGrid.ColumnDefinitions[0].Width = New-Object System.Windows.GridLength(0)
		$mainContentGrid.ColumnDefinitions[1].Width = New-Object System.Windows.GridLength(0)

		$fileListBorder.Visibility = 'Collapsed'
		$fileListSplitter.Visibility = 'Collapsed'
		$topToolbarBorder.Visibility = 'Collapsed'
		$statusBarMain.Visibility = 'Collapsed'

		$viewerPanelGrid.RowDefinitions[1].Height = New-Object System.Windows.GridLength(0)
		$viewerPanelGrid.RowDefinitions[2].Height = New-Object System.Windows.GridLength(220)
		$viewerMetaSplitter.Visibility = 'Collapsed'
		$propsBorder.Visibility = 'Collapsed'
		$metadataGrid.RowDefinitions[0].Height = New-Object System.Windows.GridLength(0)
		$metadataGrid.RowDefinitions[1].Height = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
		[System.Windows.Controls.Grid]::SetRow($commentBorder, 0)
		[System.Windows.Controls.Grid]::SetRowSpan($commentBorder, 2)
		$commentBorder.Margin = '0'
		$btnCloseFullscreen.Visibility = 'Visible'
		$btnCloseFullscreen.Content = 'Close Maximized'

		$window.WindowStyle = [System.Windows.WindowStyle]::None
		$window.ResizeMode = [System.Windows.ResizeMode]::NoResize
		$window.Topmost = $true
		$window.WindowState = [System.Windows.WindowState]::Maximized
		$btnToggleFullscreen.Content = 'Close Maximized'
		$btnToggleFullscreen.ToolTip = 'Close maximized mode and restore normal layout'
		$script:IsFullscreenMode = $true
	} else {
		$mainContentGrid.Parent.RowDefinitions[0].Height = $script:SavedTopRowHeight
		$mainContentGrid.Parent.RowDefinitions[2].Height = $script:SavedStatusRowHeight
		$mainContentGrid.ColumnDefinitions[0].Width = $script:SavedLeftColumnWidth
		$mainContentGrid.ColumnDefinitions[1].Width = $script:SavedSplitterColumnWidth

		$fileListBorder.Visibility = 'Visible'
		$fileListSplitter.Visibility = 'Visible'
		$topToolbarBorder.Visibility = 'Visible'
		$statusBarMain.Visibility = 'Visible'

		$viewerPanelGrid.RowDefinitions[1].Height = $script:SavedMetaSplitterHeight
		$viewerPanelGrid.RowDefinitions[2].Height = $script:SavedMetaRowHeight
		$viewerMetaSplitter.Visibility = 'Visible'
		$propsBorder.Visibility = 'Visible'
		$metadataGrid.RowDefinitions[0].Height = $script:SavedPropsRowHeight
		$metadataGrid.RowDefinitions[1].Height = $script:SavedCommentRowHeight
		[System.Windows.Controls.Grid]::SetRow($commentBorder, 1)
		[System.Windows.Controls.Grid]::SetRowSpan($commentBorder, 1)
		$commentBorder.Margin = '0'
		$btnCloseFullscreen.Visibility = 'Collapsed'
		$btnCloseFullscreen.Content = 'Close'

		$window.WindowStyle = $script:SavedWindowStyle
		$window.ResizeMode = $script:SavedResizeMode
		$window.Topmost = $script:SavedTopmost
		$window.WindowState = $script:SavedWindowState
		$btnToggleFullscreen.Content = 'Maximize'
		$btnToggleFullscreen.ToolTip = 'Maximize image area with bottom comment panel'
		$script:IsFullscreenMode = $false
	}

	$window.Dispatcher.BeginInvoke([Action]{
		$svImage.UpdateLayout()
		if ($script:ZoomMode -ne 'Custom' -or $script:IsFitPending) {
			Apply-FitMode
		}
		Update-ViewerToolbarForCurrentImage
		Update-DebugMetrics
	}, [System.Windows.Threading.DispatcherPriority]::Loaded) | Out-Null
}

function Update-Status {
	$count = $files.Count
	$totalBytes = 0L
	foreach ($item in $files) {
		if ($item -and $item.Size -is [long]) {
			$totalBytes += $item.Size
		}
	}

	$currentPath = ''
	$currentName = '(none)'
	if ($lbFiles.SelectedItem) {
		$currentPath = $lbFiles.SelectedItem.FullPath
		$currentName = $lbFiles.SelectedItem.Name
	}

	$diskFreeText = 'Disk Free: n/a'
	if ($currentPath) {
		try {
			$root = [IO.Path]::GetPathRoot($currentPath)
			if ($root -and $root.Length -ge 1) {
				$driveName = $root.TrimEnd('\\').TrimEnd(':')
				$drive = Get-PSDrive -Name $driveName -ErrorAction Stop
				$diskFreeText = "Disk Free: $(Format-Bytes ([long]$drive.Free))"
			}
		} catch {
		}
	}

	$txtCurrentFile.Text = "Current: $currentName"
	$txtCurrentFile.ToolTip = if ($currentPath) { $currentPath } else { 'No file selected.' }
	$runCurrentValue.Text = $currentName
	$runFilesValue.Text = [string]$count
	$runTotalValue.Text = Format-Bytes $totalBytes
	$runDiskValue.Text = $diskFreeText.Replace('Disk Free: ', '')
	Update-NavTooltips
}

function Open-CurrentSvgInEdge {
	if ($script:CurrentImageKind -ne 'Svg') { return $false }
	if ([string]::IsNullOrWhiteSpace($script:CurrentSvgPath)) { return $false }
	if (-not (Test-Path -LiteralPath $script:CurrentSvgPath -PathType Leaf)) { return $false }

	try {
		Start-Process -FilePath 'msedge.exe' -ArgumentList @("`"$($script:CurrentSvgPath)`"") -ErrorAction Stop | Out-Null
		$txtStatus.Text = 'Opened SVG in Microsoft Edge (embedded zoom unavailable).'
		Update-WebView2Diagnostics
		return $true
	} catch {
		try {
			Start-Process -FilePath $script:CurrentSvgPath -ErrorAction Stop | Out-Null
			$txtStatus.Text = 'Opened SVG using default application (Edge fallback unavailable).'
			Update-WebView2Diagnostics
			return $true
		} catch {
			$txtStatus.Text = "Open in Edge failed: $($_.Exception.Message)"
			Update-WebView2Diagnostics
			return $false
		}
	}
}

function Update-ViewerToolbarForCurrentImage {
	$usingSvgFallback = ($script:CurrentImageKind -eq 'Svg' -and -not $script:IsSvgBrowserZoomSupported -and -not $script:IsSvgWebViewInitPending)
	$zoomButtonsVisible = if ($usingSvgFallback) { 'Collapsed' } else { 'Visible' }
	$magnifierVisible = if ($script:CurrentImageKind -eq 'Svg' -and $script:IsSvgLensEnabled -and -not $script:SvgBitmapPreviewEnabled) { 'Visible' } else { 'Collapsed' }

	$btnFit.Visibility = $zoomButtonsVisible
	$btnFitWidth.Visibility = $zoomButtonsVisible
	$btnFitHeight.Visibility = $zoomButtonsVisible
	$btnResetView.Visibility = $zoomButtonsVisible
	$btnZoomOut.Visibility = $zoomButtonsVisible
	$btnZoomIn.Visibility = $zoomButtonsVisible
	if ($btnSvgMagnifier) {
		$btnSvgMagnifier.Visibility = $magnifierVisible
		$btnSvgMagnifier.Content = if ($script:IsSvgLensActive) { 'Lens Off' } else { 'Lens On' }
		$btnSvgMagnifier.ToolTip = 'Toggle in-place SVG lens under the cursor'
	}

	if ($script:IsFullscreenMode) {
		$btnToggleFullscreen.Content = 'Close Maximized'
		$btnToggleFullscreen.ToolTip = 'Close maximized mode and restore normal layout'
		return
	}

	if ($usingSvgFallback) {
		$btnToggleFullscreen.Content = 'Open in Edge'
		$btnToggleFullscreen.ToolTip = 'Open this SVG in Microsoft Edge because embedded zoom controls are unavailable'
	} elseif ($script:CurrentImageKind -eq 'Svg' -and $script:IsSvgWebViewInitPending) {
		$btnToggleFullscreen.Content = 'Initializing...'
		$btnToggleFullscreen.ToolTip = 'Initializing embedded SVG viewer'
	} else {
		$btnToggleFullscreen.Content = 'Maximize'
		$btnToggleFullscreen.ToolTip = 'Maximize image area with bottom comment panel'
	}
}

function Set-Zoom {
	param(
		[double]$Value,
		[string]$Mode = 'Custom'
	)

	if ($Value -lt 0.05) { $Value = 0.05 }
	if ($Value -gt 20.0) { $Value = 20.0 }

	if ($script:CurrentImageKind -eq 'Svg') {
		$script:CurrentSvgZoom = $Value
		$script:ZoomMode = $Mode
		$txtZoom.Text = ('Zoom: {0:N0}%' -f ($Value * 100))
		Set-SvgBrowserZoom
		Update-DebugMetrics
		return
	}

	$script:CurrentZoom = $Value
	$script:ZoomMode = $Mode
	$scaleTransform.ScaleX = $Value
	$scaleTransform.ScaleY = $Value
	$txtZoom.Text = ('Zoom: {0:N0}%' -f ($Value * 100))

	# Update container size to enable proper scrolling for zoomed images
	# The Image element renders at its natural size, then ScaleTransform enlarges it
	# Container must accommodate the final transformed size for proper scrolling
	if ($script:CurrentBitmap -and $imgContainer) {
		# Get the image's rendered size in DIU (device-independent units)
		# BitmapImage.Width/Height are already in DIU, accounting for DPI
		$baseWidth = [double]$script:CurrentBitmap.Width
		$baseHeight = [double]$script:CurrentBitmap.Height

		# If Width/Height are 0, calculate from PixelWidth/Height and DPI
		if ($baseWidth -le 0 -or $baseHeight -le 0) {
			$pixelW = [double]$script:CurrentBitmap.PixelWidth
			$pixelH = [double]$script:CurrentBitmap.PixelHeight
			$dpiX = [double]$script:CurrentBitmap.DpiX
			$dpiY = [double]$script:CurrentBitmap.DpiY
			if ($dpiX -le 0) { $dpiX = 96.0 }
			if ($dpiY -le 0) { $dpiY = 96.0 }
			# Convert physical pixels to DIU: DIU = pixels * (96 / imageDPI)
			$baseWidth = $pixelW * (96.0 / $dpiX)
			$baseHeight = $pixelH * (96.0 / $dpiY)
		}

		# Apply zoom transform: final size = base size * zoom factor
		# Add 1px buffer to prevent sub-pixel clipping artifacts
		$finalWidth = ($baseWidth * $Value) + 1
		$finalHeight = ($baseHeight * $Value) + 1

		$imgContainer.Width = [Math]::Ceiling($finalWidth)
		$imgContainer.Height = [Math]::Ceiling($finalHeight)
	}

	Update-DebugMetrics
}

function Apply-FitMode {
	if ($script:CurrentImageKind -eq 'Svg') {
		if ($script:ZoomMode -eq 'FitWidth') {
			Fit-SvgInBrowser -Mode 'FitWidth'
		} elseif ($script:ZoomMode -eq 'FitHeight') {
			Fit-SvgInBrowser -Mode 'FitHeight'
		} else {
			Fit-SvgInBrowser -Mode 'Fit'
			$script:ZoomMode = 'Fit'
		}
		$script:IsFitPending = $false
		Update-DebugMetrics
		return
	}

	if (-not $script:CurrentBitmap) { return }
	if ($svImage.ViewportWidth -le 1 -or $svImage.ViewportHeight -le 1) {
		$script:IsFitPending = $true
		return
	}

	$imgW = [double]$script:CurrentBitmap.PixelWidth
	$imgH = [double]$script:CurrentBitmap.PixelHeight
	if ($imgW -le 0 -or $imgH -le 0) { return }

	# Convert pixel dimensions to device-independent units (DIU)
	# WPF baseline is 96 DPI (1 DIU = 1 pixel at 96 DPI)
	$dpiX = [double]$script:CurrentBitmap.DpiX
	$dpiY = [double]$script:CurrentBitmap.DpiY
	if ($dpiX -le 0) { $dpiX = 96.0 }
	if ($dpiY -le 0) { $dpiY = 96.0 }

	$imgWidthDIU = $imgW * (96.0 / $dpiX)
	$imgHeightDIU = $imgH * (96.0 / $dpiY)

	$viewW = [double]$svImage.ViewportWidth
	$viewH = [double]$svImage.ViewportHeight

	switch ($script:ZoomMode) {
		'FitWidth' { $zoom = $viewW / $imgWidthDIU }
		'FitHeight' { $zoom = $viewH / $imgHeightDIU }
		default {
			$zoomW = $viewW / $imgWidthDIU
			$zoomH = $viewH / $imgHeightDIU
			$zoom = [Math]::Min($zoomW, $zoomH)
			$script:ZoomMode = 'Fit'
		}
	}

	Set-Zoom -Value $zoom -Mode $script:ZoomMode
	$svImage.ScrollToHorizontalOffset(0)
	$svImage.ScrollToVerticalOffset(0)
	$svImage.UpdateLayout()
	Update-DebugMetrics
	$script:IsFitPending = $false
}

function Set-ImageProperties {
	param([string]$Path)

	$meta = Get-ImageMetadataRows -Path $Path
	if ($script:IsCommentEditMode) {
		Set-CommentEditMode -Enable $false
	}
	$dgProps.ItemsSource = $meta.Rows
	$txtComment.Text = $meta.Comment
	$script:OriginalCommentText = $meta.Comment
	Update-CommentIndicator -CommentText $meta.Comment
	Update-PropertiesLabel
	Update-CommentLabel
}

function Load-Image {
	param([string]$Path)

	$script:CurrentImageKind = Get-ImageKind -Path $Path
	if ($script:CurrentImageKind -ne 'Svg') {
		$script:IsSvgBrowserZoomSupported = $true
		$script:IsSvgWebViewInitPending = $false
		Update-WebView2Diagnostics
	}

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
		if ($svgViewer) { $svgViewer.Visibility = 'Collapsed' }
		$svImage.Visibility = 'Visible'
		$script:CurrentSvgPath = ''
		$script:IsSvgBrowserZoomSupported = $true
		$script:IsSvgLensActive = $false
		$script:IsSvgWebViewInitPending = $false
		if ($svgViewer -and $svgViewer.CoreWebView2) {
			$null = Invoke-SvgWebScript -Script (Get-SvgLensScript -Enable:$false -Zoom $script:SvgLensZoom -Size $script:SvgLensSize)
		}
		$imgViewer.Source = $null
		$script:CurrentBitmap = $null
		$dgProps.ItemsSource = $null
		$txtComment.Text = ''
		Update-PropertiesLabel
		Update-CommentLabel
		Update-ViewerToolbarForCurrentImage
		Update-Status
		Update-WebView2Diagnostics
		return
	}

	if ($script:CurrentImageKind -eq 'Svg') {
		if ($script:SvgBitmapPreviewEnabled) {
			if (-not [string]::IsNullOrWhiteSpace($script:CurrentSvgBitmapPreviewPath)) {
				Remove-SvgBitmapPreviewTempFile -Path $script:CurrentSvgBitmapPreviewPath
				$script:CurrentSvgBitmapPreviewPath = ''
			}

			$script:CurrentSvgPath = $Path
			$script:CurrentSvgSourceForPreview = $Path
			$script:IsSvgWebViewInitPending = $false
			$script:IsSvgBrowserZoomSupported = $true
			$script:IsSvgLensEnabled = $false
			$script:IsSvgLensActive = $false
			$script:CurrentSvgBitmapPreviewPath = New-SvgBitmapPreviewTempPath -SvgPath $Path

			try {
				Convert-SvgToBitmapPreview -SvgPath $Path -TargetJpegPath $script:CurrentSvgBitmapPreviewPath
				Register-SvgBitmapPreviewTempFile -Path $script:CurrentSvgBitmapPreviewPath
			} catch {
				$errorMsg = $_.Exception.Message
				if ($errorMsg -match 'Edge headless rendering failed') {
					$txtStatus.Text = "SVG bitmap preview requires Microsoft Edge. Falling back to native SVG viewer. Uncheck bitmap mode in About dialog to hide this message."
				} else {
					$txtStatus.Text = "SVG bitmap preview failed: $errorMsg - Using native SVG viewer."
				}
				Remove-SvgBitmapPreviewTempFile -Path $script:CurrentSvgBitmapPreviewPath
				$script:CurrentSvgBitmapPreviewPath = ''
			}

			if (-not [string]::IsNullOrWhiteSpace($script:CurrentSvgBitmapPreviewPath) -and (Test-Path -LiteralPath $script:CurrentSvgBitmapPreviewPath -PathType Leaf)) {
				$script:CurrentImageKind = 'SvgBitmap'
				$svImage.Visibility = 'Visible'
				if ($svgViewer) { $svgViewer.Visibility = 'Collapsed' }

				$bitmap = $null
				$fs = $null
				try {
					$fs = New-Object System.IO.FileStream(
						$script:CurrentSvgBitmapPreviewPath,
						[System.IO.FileMode]::Open,
						[System.IO.FileAccess]::Read,
						[System.IO.FileShare]::ReadWrite
					)

					$bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
					$bitmap.BeginInit()
					$bitmap.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
					$bitmap.CreateOptions = [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat
					$bitmap.StreamSource = $fs
					$bitmap.EndInit()
					$bitmap.Freeze()
				} catch {
					if ($fs) { $fs.Dispose() }
					$txtStatus.Text = "SVG bitmap preview load failed: $($_.Exception.Message)"
					$script:CurrentImageKind = 'Svg'
				} finally {
					if ($fs) { $fs.Dispose() }
				}

				if ($script:CurrentImageKind -eq 'SvgBitmap' -and $bitmap) {
					$script:CurrentBitmap = $bitmap
					$imgViewer.Source = $bitmap
					$imgViewer.HorizontalAlignment = 'Left'
					$imgViewer.VerticalAlignment = 'Top'
					$script:IsFitPending = $true

					if (-not $script:HasLoadedFirstImage) {
						$script:ZoomMode = 'Fit'
						Apply-FitMode
						$script:HasLoadedFirstImage = $true
					} elseif ($script:ZoomMode -eq 'Custom') {
						Set-Zoom -Value $script:CurrentZoom -Mode 'Custom'
					} else {
						Apply-FitMode
					}

					Set-ImageProperties -Path $Path
					[void]$window.Dispatcher.BeginInvoke(
						[Action]{
							$svImage.UpdateLayout()
							$imgViewer.HorizontalAlignment = 'Left'
							$imgViewer.VerticalAlignment = 'Top'
							$svImage.ScrollToHorizontalOffset(0)
							$svImage.ScrollToVerticalOffset(0)
							Update-DebugMetrics
						},
						[System.Windows.Threading.DispatcherPriority]::Loaded
					)
					Update-ViewerToolbarForCurrentImage
					Update-Status
					Update-WebView2Diagnostics
					$txtStatus.Text = 'SVG bitmap preview mode active.'
					return
				}
			}
		}

		$script:CurrentBitmap = $null
		$imgViewer.Source = $null
		$script:CurrentSvgPath = $Path
		if (-not [string]::IsNullOrWhiteSpace($script:CurrentSvgBitmapPreviewPath)) {
			Remove-SvgBitmapPreviewTempFile -Path $script:CurrentSvgBitmapPreviewPath
		}
		$script:CurrentSvgBitmapPreviewPath = ''
		$script:CurrentSvgSourceForPreview = ''
		$script:CurrentSvgZoom = 1.0
		$script:IsSvgBrowserZoomSupported = $script:IsWebView2Available
		$script:IsSvgLensActive = $false
		$svImage.Visibility = 'Collapsed'
		if ($svgViewer) {
			$svgViewer.Visibility = 'Visible'
			if ($script:IsWebView2Available -and $svgViewer.CoreWebView2) {
				$script:IsSvgWebViewInitPending = $false
				$svgViewer.CoreWebView2.Navigate((New-Object System.Uri($Path)).AbsoluteUri)
			} elseif ($script:IsWebView2Available) {
				# WebView2 is available but still initializing; keep embedded mode and wait.
				$script:IsSvgWebViewInitPending = $true
				$script:IsSvgBrowserZoomSupported = $true
				$txtStatus.Text = 'Initializing embedded SVG viewer...'
				Update-WebView2Diagnostics
			} else {
				$script:IsSvgWebViewInitPending = $false
				$script:IsSvgBrowserZoomSupported = $false
				Update-WebView2Diagnostics
				try {
					$svgViewer.Navigate((New-Object System.Uri($Path)))
				} catch {
				}
			}
		}
		$txtZoom.Text = 'Zoom: 100%'
		Set-ImageProperties -Path $Path
		Update-ViewerToolbarForCurrentImage
		Update-Status
		Update-WebView2Diagnostics
		return
	}

	$script:CurrentSvgPath = ''
	if (-not [string]::IsNullOrWhiteSpace($script:CurrentSvgBitmapPreviewPath)) {
		Remove-SvgBitmapPreviewTempFile -Path $script:CurrentSvgBitmapPreviewPath
	}
	$script:CurrentSvgBitmapPreviewPath = ''
	$script:CurrentSvgSourceForPreview = ''
	$script:IsSvgBrowserZoomSupported = $true
	$script:IsSvgLensActive = $false
	$script:IsSvgWebViewInitPending = $false
	if ($svgViewer -and $svgViewer.CoreWebView2) {
		$null = Invoke-SvgWebScript -Script (Get-SvgLensScript -Enable:$false -Zoom $script:SvgLensZoom -Size $script:SvgLensSize)
	}
	$svImage.Visibility = 'Visible'
	if ($svgViewer) { $svgViewer.Visibility = 'Collapsed' }

	$bitmap = $null
	$fs = $null
	try {
		$fs = New-Object System.IO.FileStream(
			$Path,
			[System.IO.FileMode]::Open,
			[System.IO.FileAccess]::Read,
			[System.IO.FileShare]::ReadWrite
		)

		$bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
		$bitmap.BeginInit()
		$bitmap.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
		$bitmap.CreateOptions = [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat
		$bitmap.StreamSource = $fs
		$bitmap.EndInit()
		$bitmap.Freeze()
	} catch {
		$imgViewer.Source = $null
		$script:CurrentBitmap = $null
		$txtStatus.Text = "Image load error: $($_.Exception.Message)"
		Set-ImageProperties -Path $Path
		return
	} finally {
		if ($fs) { $fs.Dispose() }
	}

	$script:CurrentBitmap = $bitmap
	$imgViewer.Source = $bitmap
	$imgViewer.HorizontalAlignment = 'Left'
	$imgViewer.VerticalAlignment = 'Top'
	$script:IsFitPending = $true

	if (-not $script:HasLoadedFirstImage) {
		$script:ZoomMode = 'Fit'
		Apply-FitMode
		$script:HasLoadedFirstImage = $true
	} elseif ($script:ZoomMode -eq 'Custom') {
		Set-Zoom -Value $script:CurrentZoom -Mode 'Custom'
	} else {
		Apply-FitMode
	}

	Set-ImageProperties -Path $Path
	[void]$window.Dispatcher.BeginInvoke(
		[Action]{
			$svImage.UpdateLayout()
			$imgViewer.HorizontalAlignment = 'Left'
			$imgViewer.VerticalAlignment = 'Top'
			$svImage.ScrollToHorizontalOffset(0)
			$svImage.ScrollToVerticalOffset(0)
			Update-DebugMetrics
		},
		[System.Windows.Threading.DispatcherPriority]::Loaded
	)
	Update-ViewerToolbarForCurrentImage
	Update-Status
	Update-WebView2Diagnostics
}

function Select-Relative {
	param([int]$Delta)

	if ($files.Count -eq 0) { return }

	$currentIndex = $lbFiles.SelectedIndex
	if ($currentIndex -lt 0) {
		$lbFiles.SelectedIndex = 0
		return
	}

	$newIndex = Get-WrappedIndex -Index ($currentIndex + $Delta) -Count $files.Count

	if ($newIndex -ne $currentIndex) {
		$lbFiles.SelectedIndex = $newIndex
		$lbFiles.ScrollIntoView($lbFiles.SelectedItem)
	}
}

function Add-ImageItems {
	param(
		[System.IO.FileInfo[]]$FileInfos,
		[switch]$ClearFirst
	)

	if ($ClearFirst) {
		$files.Clear()
		if ($script:PendingListDetails) {
			$script:PendingListDetails.Clear()
		}
	}

	$existing = @{}
	foreach ($item in $files) {
		$existing[$item.FullPath.ToLowerInvariant()] = $true
	}

	foreach ($fi in $FileInfos) {
		if (-not $fi) { continue }
		if (-not (Test-Path -LiteralPath $fi.FullName -PathType Leaf)) { continue }
		if (-not (Get-IsSupportedImagePath -Path $fi.FullName)) { continue }

		$kind = Get-ImageKind -Path $fi.FullName
		$formatTag = switch ($kind) {
			'Jpeg' { 'JPEG' }
			'Svg' { 'SVG' }
			default { 'IMG' }
		}

		$key = $fi.FullName.ToLowerInvariant()
		if ($existing.ContainsKey($key)) { continue }

		$files.Add([pscustomobject]@{
			Name             = $fi.Name
			FullPath         = $fi.FullName
			Size             = [long]$fi.Length
			SizeDisplay      = Format-SizeForList -Bytes ([long]$fi.Length)
			LastModified     = $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm ddd')
			FormatTag        = $formatTag
			CompressionRatio = '...'
			PixelWidth       = '...'
			PixelHeight      = '...'
			DpiDisplay       = '...'
			ResolutionName   = ''
			HasComment       = $false
			CommentToolTip   = 'Loading image comment...'
			HasDetailsHydrated = $false
		})
		$existing[$key] = $true
	}

	Set-FileListSort -PropertyName $script:CurrentFileListSortProperty -Direction $script:CurrentFileListSortDirection

	Start-ListDetailsHydration
	Update-Status
}

function Load-FolderAndSelectFile {
	param([string]$FilePath)

	$resolved = Resolve-Path -LiteralPath $FilePath
	$target = Get-Item -LiteralPath $resolved.Path

	if ($target.PSIsContainer) {
		$all = Get-SupportedImageFilesInDirectory -DirectoryPath $target.FullName
		Add-ImageItems -FileInfos $all -ClearFirst
		if ($files.Count -gt 0) {
			$lbFiles.SelectedIndex = 0
		}
		return
	}

	if (-not (Get-IsSupportedImagePath -Path $target.FullName)) {
		throw "The selected file is not a supported image type (.jpg, .jpeg, .jfif, .svg): $($target.FullName)"
	}

	$allInDir = Get-SupportedImageFilesInDirectory -DirectoryPath $target.DirectoryName
	Add-ImageItems -FileInfos $allInDir -ClearFirst

	for ($i = 0; $i -lt $files.Count; $i++) {
		if ($files[$i].FullPath -ieq $target.FullName) {
			$lbFiles.SelectedIndex = $i
			$lbFiles.ScrollIntoView($lbFiles.SelectedItem)
			break
		}
	}
}

function Import-DroppedPaths {
	param([string[]]$Paths)

	if (-not $Paths -or $Paths.Count -eq 0) { return }

	$buffer = New-Object System.Collections.Generic.List[System.IO.FileInfo]
	foreach ($path in $Paths) {
		if (-not (Test-Path -LiteralPath $path)) { continue }

		$item = Get-Item -LiteralPath $path
		if ($item.PSIsContainer) {
			$supportedInFolder = Get-SupportedImageFilesInDirectory -DirectoryPath $item.FullName
			foreach ($file in $supportedInFolder) { [void]$buffer.Add($file) }
		} else {
			if (Get-IsSupportedImagePath -Path $item.FullName) {
				[void]$buffer.Add($item)
			}
		}
	}

	Add-ImageItems -FileInfos $buffer.ToArray()
	if ($lbFiles.SelectedIndex -lt 0 -and $files.Count -gt 0) {
		$lbFiles.SelectedIndex = 0
	}
}

function Remove-SelectedFilesFromList {
	if ($files.Count -eq 0) {
		$txtStatus.Text = 'File list is empty; nothing to remove.'
		return
	}

	$selected = @($lbFiles.SelectedItems)
	if (-not $selected -or $selected.Count -eq 0) {
		if ($lbFiles.SelectedItem) {
			$selected = @($lbFiles.SelectedItem)
		} else {
			$txtStatus.Text = 'No selected file(s) to remove.'
			return
		}
	}

	$count = $selected.Count
	$message = if ($count -eq 1) {
		"Remove file from list?`n`n$($selected[0].Name)"
	} else {
		"Remove $count files from list?"
	}

	$result = [System.Windows.MessageBox]::Show(
		$message,
		'Confirm Remove',
		[System.Windows.MessageBoxButton]::YesNo,
		[System.Windows.MessageBoxImage]::Question
	)
	if ($result -ne [System.Windows.MessageBoxResult]::Yes) {
		$txtStatus.Text = 'Remove canceled.'
		return
	}

	$anchorIndex = $lbFiles.SelectedIndex
	foreach ($item in $selected) {
		[void]$files.Remove($item)
	}

	if ($script:PendingListDetails) {
		$script:PendingListDetails.Clear()
		Start-ListDetailsHydration
	}

	if ($files.Count -eq 0) {
		$lbFiles.SelectedIndex = -1
		$imgViewer.Source = $null
		$script:CurrentBitmap = $null
		$dgProps.ItemsSource = $null
		$txtComment.Text = ''
		Update-CommentIndicator -CommentText ''
		Update-PropertiesLabel
		Update-CommentLabel
		Update-Status
		$txtStatus.Text = if ($count -eq 1) { 'Removed 1 file from list.' } else { "Removed $count files from list." }
		return
	}

	if ($anchorIndex -lt 0) { $anchorIndex = 0 }
	if ($anchorIndex -ge $files.Count) { $anchorIndex = $files.Count - 1 }
	$lbFiles.SelectedIndex = $anchorIndex
	$lbFiles.ScrollIntoView($lbFiles.SelectedItem)
	Update-Status
	$txtStatus.Text = if ($count -eq 1) { 'Removed 1 file from list.' } else { "Removed $count files from list." }
}

$lbFiles.Add_SelectionChanged({
	if ($lbFiles.SelectedItem) {
		Load-Image -Path $lbFiles.SelectedItem.FullPath
	} else {
		if ($script:IsCommentEditMode) {
			Set-CommentEditMode -Enable $false
		}
		$script:CurrentImageKind = 'Unknown'
		$script:CurrentSvgPath = ''
		$script:IsSvgWebViewInitPending = $false
		$script:IsSvgBrowserZoomSupported = $true
		$script:IsSvgLensActive = $false
		if ($svgViewer -and $svgViewer.CoreWebView2) {
			$null = Invoke-SvgWebScript -Script (Get-SvgLensScript -Enable:$false -Zoom $script:SvgLensZoom -Size $script:SvgLensSize)
		}
		Update-ViewerToolbarForCurrentImage
		$script:OriginalCommentText = ''
		Update-Status
		Update-WebView2Diagnostics
	}
})

$lbFiles.Add_PreviewMouseRightButtonDown({
	param($sender, $e)
	$depObj = $e.OriginalSource -as [System.Windows.DependencyObject]
	if (-not $depObj) { return }

	$listViewItem = Get-AncestorOfType -Start $depObj -TargetType ([System.Windows.Controls.ListViewItem])
	if (-not $listViewItem) { return }

	$clickedItem = $listViewItem.DataContext
	if (-not $clickedItem) { return }

	if (-not $lbFiles.SelectedItems.Contains($clickedItem)) {
		$lbFiles.SelectedItems.Clear()
		$lbFiles.SelectedItem = $clickedItem
	}
})

$miRemoveFromList.Add_Click({
	Remove-SelectedFilesFromList
})

$btnToggleFullscreen.Add_Click({
	if ($script:CurrentImageKind -eq 'Svg' -and -not $script:IsSvgBrowserZoomSupported -and -not $script:IsSvgWebViewInitPending -and -not $script:IsFullscreenMode) {
		[void](Open-CurrentSvgInEdge)
		return
	}
	Set-FullscreenMode -Enable (-not $script:IsFullscreenMode)
})
$btnCloseFullscreen.Add_Click({
	Set-FullscreenMode -Enable $false
})

$btnPrev.Add_Click({ Select-Relative -Delta -1 })
$btnNext.Add_Click({ Select-Relative -Delta 1 })
$btnOverlayPrev.Add_Click({ Select-Relative -Delta -1 })
$btnOverlayNext.Add_Click({ Select-Relative -Delta 1 })

$btnFit.Add_Click({ $script:ZoomMode = 'Fit'; Apply-FitMode })
$btnFitWidth.Add_Click({ $script:ZoomMode = 'FitWidth'; Apply-FitMode })
$btnFitHeight.Add_Click({ $script:ZoomMode = 'FitHeight'; Apply-FitMode })
$btnResetView.Add_Click({
	if ($script:CurrentImageKind -eq 'Svg' -and -not $script:IsSvgBrowserZoomSupported) { return }
	$script:ZoomMode = 'Fit'
	Apply-FitMode
	$svImage.ScrollToHorizontalOffset(0)
	$svImage.ScrollToVerticalOffset(0)
})
$btnZoomOut.Add_Click({
	if ($script:CurrentImageKind -eq 'Svg') {
		if (-not $script:IsSvgBrowserZoomSupported) { return }
		if ($script:IsSvgLensActive) {
			$script:SvgLensZoom = [Math]::Max(1.0, $script:SvgLensZoom / 1.20)
			Update-SvgLensZoom
			$txtStatus.Text = ('Lens zoom: {0:N0}%' -f ($script:SvgLensZoom * 100))
			return
		}
		Set-Zoom -Value ($script:CurrentSvgZoom / 1.20) -Mode 'Custom'
		return
	}
	Set-Zoom -Value ($script:CurrentZoom / 1.20) -Mode 'Custom'
})
$btnZoomIn.Add_Click({
	if ($script:CurrentImageKind -eq 'Svg') {
		if (-not $script:IsSvgBrowserZoomSupported) { return }
		if ($script:IsSvgLensActive) {
			$script:SvgLensZoom = [Math]::Min(12.0, $script:SvgLensZoom * 1.20)
			Update-SvgLensZoom
			$txtStatus.Text = ('Lens zoom: {0:N0}%' -f ($script:SvgLensZoom * 100))
			return
		}
		Set-Zoom -Value ($script:CurrentSvgZoom * 1.20) -Mode 'Custom'
		return
	}
	Set-Zoom -Value ($script:CurrentZoom * 1.20) -Mode 'Custom'
})

if ($btnSvgMagnifier) {
	$btnSvgMagnifier.Add_Click({
		if ($script:CurrentImageKind -ne 'Svg') { return }
		if (-not $script:IsSvgLensEnabled -or -not $script:IsSvgBrowserZoomSupported) {
			$txtStatus.Text = 'SVG lens unavailable in embedded view. Use Open in Edge.'
			return
		}

		if ($script:IsSvgLensActive) {
			Set-SvgLensState -Enable $false
		} else {
			Set-SvgLensState -Enable $true
		}
		Update-ViewerToolbarForCurrentImage
	})
}

$btnClearFiles.Add_Click({
	$files.Clear()
	if ($script:PendingListDetails) {
		$script:PendingListDetails.Clear()
	}
	if ($script:ListHydrateTimer -and $script:ListHydrateTimer.IsEnabled) {
		$script:ListHydrateTimer.Stop()
	}
	$lbFiles.SelectedIndex = -1
	$imgViewer.Source = $null
	$script:CurrentBitmap = $null
	$script:CurrentZoom = 1.0
	$script:CurrentImageKind = 'Unknown'
	$script:CurrentSvgPath = ''
	$script:IsSvgBrowserZoomSupported = $true
	$script:IsSvgLensActive = $false
	if ($svgViewer -and $svgViewer.CoreWebView2) {
		$null = Invoke-SvgWebScript -Script (Get-SvgLensScript -Enable:$false -Zoom $script:SvgLensZoom -Size $script:SvgLensSize)
	}
	$txtZoom.Text = 'Zoom: 100%'
	$dgProps.ItemsSource = $null
	$txtComment.Text = ''
	Update-CommentIndicator -CommentText ''
	Update-PropertiesLabel
	Update-CommentLabel
	Update-ViewerToolbarForCurrentImage
	Update-Status
	$txtStatus.Text = 'Cleared loaded files and reset viewer state.'
})

$svImage.Add_PreviewMouseWheel({
	param($sender, $e)
	if ($script:CurrentImageKind -eq 'Svg') {
		if (-not $script:IsSvgBrowserZoomSupported) { return }
		if ($e.Delta -gt 0) {
			Set-Zoom -Value ($script:CurrentSvgZoom * 1.12) -Mode 'Custom'
		} else {
			Set-Zoom -Value ($script:CurrentSvgZoom / 1.12) -Mode 'Custom'
		}
		$e.Handled = $true
		return
	}

	if (-not $script:CurrentBitmap) { return }

	if ($e.Delta -gt 0) {
		Set-Zoom -Value ($script:CurrentZoom * 1.12) -Mode 'Custom'
	} else {
		Set-Zoom -Value ($script:CurrentZoom / 1.12) -Mode 'Custom'
	}
	$e.Handled = $true
})

$svImage.Add_PreviewMouseLeftButtonDown({
	param($sender, $e)
	if ($e.ClickCount -ge 2) {
		$script:ZoomMode = 'FitWidth'
		Apply-FitMode
		$e.Handled = $true
		return
	}
	if (-not $script:CurrentBitmap) { return }
	$script:IsPanning = $true
	$script:PanStartPoint = $e.GetPosition($svImage)
	$script:PanStartH = $svImage.HorizontalOffset
	$script:PanStartV = $svImage.VerticalOffset
	$svImage.CaptureMouse()
	$svImage.Cursor = [System.Windows.Input.Cursors]::SizeAll
	$e.Handled = $true
})

$svImage.Add_PreviewMouseMove({
	param($sender, $e)
	if (-not $script:IsPanning -or -not $script:PanStartPoint) { return }
	$current = $e.GetPosition($svImage)
	$dx = $current.X - $script:PanStartPoint.X
	$dy = $current.Y - $script:PanStartPoint.Y
	$svImage.ScrollToHorizontalOffset($script:PanStartH - $dx)
	$svImage.ScrollToVerticalOffset($script:PanStartV - $dy)
	Update-DebugMetrics
	$e.Handled = $true
})

$fileListBorder.Add_SizeChanged({
	Update-ResponsiveFileListLayout
})

$lbFiles.Add_SizeChanged({
	if ($script:FileListLayoutMode -eq 'Card') {
		Set-FileListCardItemWidth
	}
})

$svImage.Add_PreviewMouseLeftButtonUp({
	param($sender, $e)
	if (-not $script:IsPanning) { return }
	$script:IsPanning = $false
	$script:PanStartPoint = $null
	$svImage.ReleaseMouseCapture()
	$svImage.Cursor = [System.Windows.Input.Cursors]::Hand
	$e.Handled = $true
})

$svImage.Add_MouseLeave({
	if ($script:IsPanning) {
		$script:IsPanning = $false
		$script:PanStartPoint = $null
		$svImage.ReleaseMouseCapture()
	}
	$svImage.Cursor = [System.Windows.Input.Cursors]::Hand
})

$imageHost.Add_MouseEnter({
	$btnOverlayPrev.Visibility = 'Visible'
	$btnOverlayNext.Visibility = 'Visible'
})

$imageHost.Add_MouseLeave({
	$btnOverlayPrev.Visibility = 'Collapsed'
	$btnOverlayNext.Visibility = 'Collapsed'
})

$svImage.Add_SizeChanged({
	if ($script:ZoomMode -ne 'Custom' -or $script:IsFitPending) {
		Apply-FitMode
	}
	Update-DebugMetrics
})

$svImage.Add_ScrollChanged({ Update-DebugMetrics })

$fileListSplitter.Add_PreviewMouseLeftButtonDown({
	param($sender, $e)
	if ($e.ClickCount -lt 2) { return }
	if ($script:IsFullscreenMode) { return }

	$totalWidth = [double]$mainContentGrid.ActualWidth
	if ($totalWidth -le 0) { return }

	if ($script:FileListSplitterCycleState -eq 0) {
		if (-not $script:OriginalFileListWidth) {
			$script:OriginalFileListWidth = [double]$mainContentGrid.ColumnDefinitions[0].ActualWidth
		}
		$halfWidth = [Math]::Max(200.0, (($totalWidth - 5.0) * 0.5))
		$mainContentGrid.ColumnDefinitions[0].Width = New-Object System.Windows.GridLength($halfWidth, [System.Windows.GridUnitType]::Pixel)
		$mainContentGrid.ColumnDefinitions[2].Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
		$script:FileListSplitterCycleState = 1
		$txtStatus.Text = 'Vertical split at 50% (double-click for 25%).'
	} elseif ($script:FileListSplitterCycleState -eq 1) {
		$quarterWidth = [Math]::Max(200.0, (($totalWidth - 5.0) * 0.25))
		$mainContentGrid.ColumnDefinitions[0].Width = New-Object System.Windows.GridLength($quarterWidth, [System.Windows.GridUnitType]::Pixel)
		$mainContentGrid.ColumnDefinitions[2].Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
		$script:FileListSplitterCycleState = 2
		$txtStatus.Text = 'Vertical split at 25% (double-click to restore original).'
	} else {
		if ($script:OriginalFileListWidth) {
			$mainContentGrid.ColumnDefinitions[0].Width = New-Object System.Windows.GridLength($script:OriginalFileListWidth, [System.Windows.GridUnitType]::Pixel)
		} else {
			$mainContentGrid.ColumnDefinitions[0].Width = New-Object System.Windows.GridLength(320, [System.Windows.GridUnitType]::Pixel)
		}
		$mainContentGrid.ColumnDefinitions[2].Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
		$script:FileListSplitterCycleState = 0
		$txtStatus.Text = 'Vertical split restored to original position.'
	}

	Update-ResponsiveFileListLayout
	Update-DebugMetrics
	$e.Handled = $true
})

$viewerMetaSplitter.Add_PreviewMouseLeftButtonDown({
	param($sender, $e)
	if ($e.ClickCount -lt 2) { return }
	if ($script:IsFullscreenMode) { return }

	# Cycle through: 50% → 25% → original
	$totalHeight = [double]$viewerPanelGrid.ActualHeight
	if ($totalHeight -le 0) { return }

	if ($script:SplitterCycleState -eq 0) {
		# Save original position
		if (-not $script:OriginalSplitterPosition) {
			$script:OriginalSplitterPosition = [double]$viewerPanelGrid.RowDefinitions[0].ActualHeight
		}
		# Go to 50%
		$halfHeight = [Math]::Max(180.0, (($totalHeight - 5.0) * 0.5))
		$viewerPanelGrid.RowDefinitions[0].Height = New-Object System.Windows.GridLength($halfHeight, [System.Windows.GridUnitType]::Pixel)
		$viewerPanelGrid.RowDefinitions[2].Height = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
		$script:SplitterCycleState = 1
		$txtStatus.Text = 'Split at 50% (double-click for 25%).'
	} elseif ($script:SplitterCycleState -eq 1) {
		# Go to 25%
		$quarterHeight = [Math]::Max(180.0, (($totalHeight - 5.0) * 0.25))
		$viewerPanelGrid.RowDefinitions[0].Height = New-Object System.Windows.GridLength($quarterHeight, [System.Windows.GridUnitType]::Pixel)
		$viewerPanelGrid.RowDefinitions[2].Height = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
		$script:SplitterCycleState = 2
		$txtStatus.Text = 'Split at 25% (double-click to restore original).'
	} else {
		# Restore original
		if ($script:OriginalSplitterPosition) {
			$viewerPanelGrid.RowDefinitions[0].Height = New-Object System.Windows.GridLength($script:OriginalSplitterPosition, [System.Windows.GridUnitType]::Pixel)
		} else {
			$viewerPanelGrid.RowDefinitions[0].Height = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
		}
		$viewerPanelGrid.RowDefinitions[2].Height = $script:SavedMetaRowHeight
		$script:SplitterCycleState = 0
		$txtStatus.Text = 'Split restored to original position.'
	}

	Update-DebugMetrics
	$e.Handled = $true
})

$btnAddFiles.Add_Click({
	$ofd = New-Object Microsoft.Win32.OpenFileDialog
	$ofd.Filter = 'Supported Images (*.jpg;*.jpeg;*.jfif;*.svg)|*.jpg;*.jpeg;*.jfif;*.svg|JPEG Files (*.jpg;*.jpeg;*.jfif)|*.jpg;*.jpeg;*.jfif|SVG Files (*.svg)|*.svg|All Files (*.*)|*.*'
	$ofd.Multiselect = $true

	if ($ofd.ShowDialog()) {
		$chosen = @()
		foreach ($file in $ofd.FileNames) {
			$chosen += Get-Item -LiteralPath $file
		}
		Add-ImageItems -FileInfos $chosen
		if ($lbFiles.SelectedIndex -lt 0 -and $files.Count -gt 0) {
			$lbFiles.SelectedIndex = 0
		}
	}
})

$btnAddFolder.Add_Click({
	$fbd = New-Object System.Windows.Forms.FolderBrowserDialog
	$fbd.Description = 'Select folder with .jpg/.jpeg/.jfif/.svg files'
	$picked = $fbd.ShowDialog()

	if ($picked -eq [System.Windows.Forms.DialogResult]::OK -and $fbd.SelectedPath) {
		$folderFiles = Get-SupportedImageFilesInDirectory -DirectoryPath $fbd.SelectedPath
		Add-ImageItems -FileInfos $folderFiles
		if ($lbFiles.SelectedIndex -lt 0 -and $files.Count -gt 0) {
			$lbFiles.SelectedIndex = 0
		}
	}
})

$btnPasteImage.Add_Click({
	$savedPath = Show-PasteImageDialog -Owner $window
	if ([string]::IsNullOrWhiteSpace($savedPath)) {
		$txtStatus.Text = 'Paste image canceled.'
		return
	}

	if (-not (Test-Path -LiteralPath $savedPath -PathType Leaf)) {
		$txtStatus.Text = 'Saved file was not found after paste/save.'
		return
	}

	$fi = Get-Item -LiteralPath $savedPath
	Add-ImageItems -FileInfos @($fi)

	$targetIndex = -1
	for ($i = 0; $i -lt $files.Count; $i++) {
		if ($files[$i].FullPath -ieq $savedPath) {
			$targetIndex = $i
			break
		}
	}

	if ($targetIndex -ge 0) {
		$lbFiles.SelectedIndex = $targetIndex
		$lbFiles.ScrollIntoView($lbFiles.SelectedItem)
	}

	$txtStatus.Text = "Pasted image saved and added: $($fi.Name)"
})

$window.Add_PreviewDragOver({
	param($sender, $e)
	if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
		$e.Effects = [Windows.DragDropEffects]::Copy
	} else {
		$e.Effects = [Windows.DragDropEffects]::None
	}
	$e.Handled = $true
})

$window.Add_Drop({
	param($sender, $e)
	if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
		$paths = [string[]]$e.Data.GetData([Windows.DataFormats]::FileDrop)
		Import-DroppedPaths -Paths $paths
	}
})

$lbFiles.Add_PreviewDragOver({
	param($sender, $e)
	if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
		$e.Effects = [Windows.DragDropEffects]::Copy
	} else {
		$e.Effects = [Windows.DragDropEffects]::None
	}
	$e.Handled = $true
})

$lbFiles.Add_Drop({
	param($sender, $e)
	if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
		$paths = [string[]]$e.Data.GetData([Windows.DataFormats]::FileDrop)
		Import-DroppedPaths -Paths $paths
	}
	$e.Handled = $true
})

$lbFiles.AddHandler([System.Windows.Controls.GridViewColumnHeader]::ClickEvent, [System.Windows.RoutedEventHandler]{
	param($sender, $e)
	if ($script:FileListLayoutMode -ne 'Table') { return }

	$header = $e.OriginalSource -as [System.Windows.Controls.GridViewColumnHeader]
	if (-not $header) { return }
	if (-not $header.Column) { return }

	$headerText = [string]$header.Column.Header
	$sortProperty = Get-FileListSortPropertyByHeader -HeaderText $headerText
	if ([string]::IsNullOrWhiteSpace($sortProperty)) { return }

	$direction = [System.ComponentModel.ListSortDirection]::Ascending
	if ($script:CurrentFileListSortProperty -eq $sortProperty -and $script:CurrentFileListSortDirection -eq [System.ComponentModel.ListSortDirection]::Ascending) {
		$direction = [System.ComponentModel.ListSortDirection]::Descending
	}

	Set-FileListSort -PropertyName $sortProperty -Direction $direction
	$e.Handled = $true
})

$dgProps.Add_MouseLeftButtonUp({
	param($sender, $e)

	$depObj = $e.OriginalSource -as [System.Windows.DependencyObject]
	if (-not $depObj) { return }

	$row = Get-AncestorOfType -Start $depObj -TargetType ([System.Windows.Controls.DataGridRow])
	if (-not $row) { return }

	$item = $row.Item
	if (-not $item) { return }

	if ($item.IsUrl -and $item.Url) {
		Start-Process -FilePath $item.Url
	}
})

$window.Add_KeyDown({
	param($sender, $e)
	if ($e.Key -eq 'Escape' -and $script:IsFullscreenMode) {
		Set-FullscreenMode -Enable $false
		$e.Handled = $true
	} elseif ($e.Key -eq 'Left') {
		Select-Relative -Delta -1
		$e.Handled = $true
	} elseif ($e.Key -eq 'Right') {
		Select-Relative -Delta 1
		$e.Handled = $true
	}
})

$btnCopyProps.Add_Click({
	$formatName = 'Text'
	if ($cmbCopyFormat.SelectedItem) {
		$formatName = [string]$cmbCopyFormat.SelectedItem.Content
	}

	$text = Convert-PropsToClipboardText -FormatName $formatName
	if (-not [string]::IsNullOrWhiteSpace($text)) {
		[System.Windows.Clipboard]::SetText($text)
		$txtStatus.Text = "Copied properties as $formatName."
	} else {
		$txtStatus.Text = 'No properties available to copy.'
	}
})

$btnCopyComment.Add_Click({
	if (-not [string]::IsNullOrWhiteSpace($txtComment.Text)) {
		[System.Windows.Clipboard]::SetText($txtComment.Text)
		$txtStatus.Text = 'Copied image comment text to clipboard.'
	} else {
		$txtStatus.Text = 'Image comment is empty; nothing copied.'
	}
})

$btnEditComment.Add_Click({
	if (-not $lbFiles.SelectedItem) {
		$txtStatus.Text = 'Select an image before editing comment.'
		return
	}
	$script:OriginalCommentText = [string]$txtComment.Text
	Set-CommentEditMode -Enable $true
	$txtStatus.Text = 'Inline comment edit mode enabled.'
})

$btnRevertComment.Add_Click({
	if (-not $script:IsCommentEditMode) { return }
	$txtComment.Text = $script:OriginalCommentText
	Update-CommentIndicator -CommentText $txtComment.Text
	Update-CommentUrlRowsInGrid -CommentText $txtComment.Text
	Set-CommentEditMode -Enable $false
	$txtStatus.Text = 'Comment edits reverted.'
})

$btnSaveComment.Add_Click({
	if (-not $script:IsCommentEditMode) { return }
	if (-not $lbFiles.SelectedItem) {
		Set-CommentEditMode -Enable $false
		$txtStatus.Text = 'No selected image; comment changes not saved.'
		return
	}

	$selectedItem = $lbFiles.SelectedItem
	$path = [string]$selectedItem.FullPath
	$newComment = [string]$txtComment.Text

	try {
		$newPath = Set-ImageComment -Path $path -CommentText $newComment
		if (-not [string]::IsNullOrWhiteSpace($newPath) -and ($newPath -ne $path)) {
			$selectedItem.FullPath = $newPath
			$selectedItem.Name = [IO.Path]::GetFileName($newPath)
			$selectedItem.Size = [long](Get-Item -LiteralPath $newPath).Length
			$selectedItem.SizeDisplay = Format-SizeForList -Bytes $selectedItem.Size
			$path = $newPath
		}

		if ((Get-ImageKind -Path $path) -eq 'Svg' -and $script:SvgBitmapPreviewEnabled) {
			try {
				$previewPath = New-SvgBitmapPreviewTempPath -SvgPath $path
				Convert-SvgToBitmapPreview -SvgPath $path -TargetJpegPath $previewPath
				if (-not [string]::IsNullOrWhiteSpace($script:CurrentSvgBitmapPreviewPath)) {
					Remove-SvgBitmapPreviewTempFile -Path $script:CurrentSvgBitmapPreviewPath
				}
				Register-SvgBitmapPreviewTempFile -Path $previewPath
				$script:CurrentSvgBitmapPreviewPath = $previewPath
			} catch {
				$txtStatus.Text = "SVG bitmap refresh warning: $($_.Exception.Message)"
			}
		}

		Set-CommentEditMode -Enable $false
		Set-ImageProperties -Path $path
		if ($script:CurrentImageKind -eq 'SvgBitmap') {
			Load-Image -Path $path
		}
		$selectedItem.HasComment = (-not [string]::IsNullOrWhiteSpace($newComment))
		$selectedItem.CommentToolTip = if ([string]::IsNullOrWhiteSpace($newComment)) { 'No image comment found.' } else { $newComment }
		$lbFiles.Items.Refresh()
		$txtStatus.Text = 'Image comment saved.'
	} catch {
		$txtStatus.Text = "Save failed: $($_.Exception.Message)"
	}
})

$txtComment.Add_TextChanged({
	Update-CommentLabel
})

$btnCopyImage.Add_Click({
	if ($script:CurrentBitmap) {
		[System.Windows.Clipboard]::SetImage($script:CurrentBitmap)
		$txtStatus.Text = 'Copied image to clipboard.'
	} else {
		$txtStatus.Text = 'No image loaded; nothing copied.'
	}
})

$btnAbout.Add_Click({
	$script:DebugToggleButtonRef = $null
	Show-AboutDialog -Owner $window -AllowAppendUrl
})

$window.Add_SourceInitialized({
	try {
		# Restore window position and size from settings
		if ($viewerSettings -and $viewerSettings.Window) {
			if ($viewerSettings.Window.Width -gt 1000) { $window.Width = [double]$viewerSettings.Window.Width }
			if ($viewerSettings.Window.Height -gt 650) { $window.Height = [double]$viewerSettings.Window.Height }
			$window.Left = [double]$viewerSettings.Window.Left
			$window.Top = [double]$viewerSettings.Window.Top
			$requestedWindowState = [string]$viewerSettings.Window.State
		} else {
			$window.Width = [Math]::Max(1000.0, [double]$window.Width)
			$window.Height = [Math]::Max(650.0, [double]$window.Height)
			$requestedWindowState = 'Normal'
		}

		$window.WindowState = [System.Windows.WindowState]::Normal

		# Keep the main window recoverable when monitor topology changed since last run
		$mainDefaultLeft = ([double][System.Windows.SystemParameters]::PrimaryScreenWidth - [double]$window.Width) / 2.0
		$mainDefaultTop = ([double][System.Windows.SystemParameters]::PrimaryScreenHeight - [double]$window.Height) / 2.0
		Clamp-WindowToVisibleScreen -Window $window -DefaultLeft $mainDefaultLeft -DefaultTop $mainDefaultTop

		# Ensure startup is fully visible (not just a sliver) after monitor/layout changes.
		$vsLeft = [double][System.Windows.SystemParameters]::VirtualScreenLeft
		$vsTop = [double][System.Windows.SystemParameters]::VirtualScreenTop
		$vsWidth = [double][System.Windows.SystemParameters]::VirtualScreenWidth
		$vsHeight = [double][System.Windows.SystemParameters]::VirtualScreenHeight
		$safeLeft = [Math]::Max($vsLeft, [Math]::Min([double]$window.Left, ($vsLeft + $vsWidth) - [double]$window.Width))
		$safeTop = [Math]::Max($vsTop, [Math]::Min([double]$window.Top, ($vsTop + $vsHeight) - [double]$window.Height))
		$window.Left = $safeLeft
		$window.Top = $safeTop

		if ($requestedWindowState -eq 'Maximized') {
			$window.WindowState = [System.Windows.WindowState]::Maximized
		}

		$desiredCopy = [string]$viewerSettings.LastCopyFormat
		if (-not [string]::IsNullOrWhiteSpace($desiredCopy)) {
			foreach ($item in $cmbCopyFormat.Items) {
				if ($item.Content -eq $desiredCopy) {
					$cmbCopyFormat.SelectedItem = $item
					break
				}
			}
		}

		# Position debug window but DON'T auto-show yet (deferred to ContentRendered)
		$debugWindow.Left = $window.Left + $window.Width + 14
		$debugWindow.Top = $window.Top
		if ($viewerSettings.DebugWindow) {
			if ($viewerSettings.DebugWindow.Width -gt 100) { $debugWindow.Width = [double]$viewerSettings.DebugWindow.Width }
			if ($viewerSettings.DebugWindow.Height -gt 80) { $debugWindow.Height = [Math]::Max(595.0, [double]$viewerSettings.DebugWindow.Height) }
			$debugWindow.Left = [double]$viewerSettings.DebugWindow.Left
			$debugWindow.Top = [double]$viewerSettings.DebugWindow.Top
		}
		Clamp-WindowToVisibleScreen -Window $debugWindow -DefaultLeft ($window.Left + $window.Width + 14) -DefaultTop $window.Top
		# REMOVED AUTO-SHOW: This was interfering with main window startup
		# if (-not $debugWindow.IsVisible) {
		# 	[void]$debugWindow.Show()
		# }
		Update-ResponsiveFileListLayout
		Update-DebugMetrics
	} catch {
		[System.Windows.MessageBox]::Show(
			"Startup (SourceInitialized) failed: $($_.Exception.Message)",
			'WpfJpegViewer Startup Error',
			[System.Windows.MessageBoxButton]::OK,
			[System.Windows.MessageBoxImage]::Error
		) | Out-Null
	}
})

$window.Add_Loaded({
	try {
		if ($window.WindowState -eq [System.Windows.WindowState]::Minimized) {
			$window.WindowState = [System.Windows.WindowState]::Normal
		}

		# Bring main app to front in case modeless windows grabbed focus first.
		$window.Activate() | Out-Null
		$window.Topmost = $true
		$window.Topmost = $false

		# Deferred: Load startup image AFTER window is fully visible
		if ($CommandLine -or $script:StartupImagePath) {
			if ($script:StartupImagePath) {
				try {
					Load-FolderAndSelectFile -FilePath $script:StartupImagePath
				} catch {
					$txtStatus.Text = "Startup image load failed: $($_.Exception.Message)"
				}
			} else {
				$txtStatus.Text = 'Command-line mode started without image path; use Add Files or Add Folder.'
			}
		} elseif ($script:StartupSelectedFile -and $files.Count -gt 0) {
			# Restore last selected file from previous session
			$lbFiles.SelectedIndex = 0
			if ($script:StartupSelectedFile) {
				for ($i = 0; $i -lt $files.Count; $i++) {
					if ($files[$i].FullPath -ieq $script:StartupSelectedFile) {
						$lbFiles.SelectedIndex = $i
						break
					}
				}
			}
		}
	} catch {
		$txtStatus.Text = "Startup (Loaded) error: $($_.Exception.Message)"
	}
})

# CRITICAL FIX: Defer splash and debug window to ContentRendered event
# This ensures main window is fully rendered before showing modeless dialogs
$window.Add_ContentRendered({
	try {
		# Show splash dialog AFTER main window is rendered
		$window.Dispatcher.BeginInvoke([Action]{
			try {
				Show-AboutDialog -Owner $window -AutoCloseSeconds 5
			} catch {
				$txtStatus.Text = "Splash dialog error: $($_.Exception.Message)"
			}
		}, [System.Windows.Threading.DispatcherPriority]::Background) | Out-Null

		# Optionally show debug window (user can enable via button if needed)
		# Uncomment the following block to auto-show debug window after main window renders:
		# $window.Dispatcher.BeginInvoke([Action]{
		# 	if (-not $debugWindow.IsVisible) {
		# 		[void]$debugWindow.Show()
		# 		Update-DebugMetrics
		# 	}
		# }, [System.Windows.Threading.DispatcherPriority]::Background) | Out-Null
	} catch {
		$txtStatus.Text = "ContentRendered error: $($_.Exception.Message)"
	}
})

$window.Add_Closing({
	$script:IsSvgLensActive = $false
	if ($svgViewer -and $svgViewer.CoreWebView2) {
		$null = Invoke-SvgWebScript -Script (Get-SvgLensScript -Enable:$false -Zoom $script:SvgLensZoom -Size $script:SvgLensSize)
	}
	Remove-AllSvgBitmapPreviewTempFiles
	if ($script:IsFullscreenMode) {
		Set-FullscreenMode -Enable $false
	}

	# CRITICAL: Stop all timers before app exit to prevent memory leaks and crashes
	if ($script:DebugClockTimer) {
		$script:DebugClockTimer.Stop()
	}
	if ($script:ListHydrateTimer) {
		$script:ListHydrateTimer.Stop()
	}

	$selectedPath = ''
	if ($lbFiles.SelectedItem) { $selectedPath = [string]$lbFiles.SelectedItem.FullPath }
	$copyFormat = if ($cmbCopyFormat.SelectedItem) { [string]$cmbCopyFormat.SelectedItem.Content } else { 'Text' }
	Write-ViewerSettings -Settings $viewerSettings -Window $window -CurrentFiles $files -SelectedFile $selectedPath -CopyFormat $copyFormat -DebugWindow $debugWindow -AboutWindow $null -PasteWindow $null
	if ($debugWindow -and $debugWindow.IsVisible) { $debugWindow.Hide() }
})

Update-Status

# REMOVED: Splash dialog moved to ContentRendered event to fix startup
# Show-AboutDialog -Owner $window -AutoCloseSeconds 5

# Store startup path to load AFTER window is visible (prevents SVG conversion lockup)
$script:StartupImagePath = $ImageFile
if (-not $script:StartupImagePath -and $ExtraArgs -and $ExtraArgs.Count -gt 0) {
	foreach ($arg in $ExtraArgs) {
		if ([string]::IsNullOrWhiteSpace($arg)) { continue }
		if (Test-Path -LiteralPath $arg -PathType Leaf -ErrorAction SilentlyContinue) {
			$script:StartupImagePath = $arg
			break
		}
	}
}

# Restore file list from last session (but don't select anything yet)
if (-not ($CommandLine -or $script:StartupImagePath)) {
	if ($viewerSettings.LastFiles -and $viewerSettings.LastFiles.Count -gt 0) {
		$restore = @()
		foreach ($path in $viewerSettings.LastFiles) {
			if ($path -and (Test-Path -LiteralPath $path -PathType Leaf) -and (Get-IsSupportedImagePath -Path $path)) {
				$restore += Get-Item -LiteralPath $path
			}
		}

		if ($restore.Count -gt 0) {
			Add-ImageItems -FileInfos $restore -ClearFirst
			# Don't select anything yet - selection will happen in Loaded event

			# Store which file to select after window loads
			$script:StartupSelectedFile = $viewerSettings.LastSelectedFile
		}
	}
}

# CRITICAL FIX: Explicitly set visibility to Visible before ShowDialog()
$window.Visibility = [System.Windows.Visibility]::Visible

try {
	[void]$window.ShowDialog()
} catch {
	[System.Windows.MessageBox]::Show(
		"Main window run failed: $($_.Exception.Message)`n`n$($_.ScriptStackTrace)",
		'WpfJpegViewer Fatal Error',
		[System.Windows.MessageBoxButton]::OK,
		[System.Windows.MessageBoxImage]::Error
	) | Out-Null
	throw
}
