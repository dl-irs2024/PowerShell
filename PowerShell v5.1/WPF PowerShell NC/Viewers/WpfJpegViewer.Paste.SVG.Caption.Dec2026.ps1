# Viewers\WpfJpegViewer.Paste.SVG.ps1
# Sat 8-29-2026 8p 4,277 lines
# after Phase 2 - 4,547 lines
# Viewers\WpfJpegViewer.Paste.SVG.ps1 4,548 lines - 8:36 AM 8/30/2026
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
Add-Type -AssemblyName System.Windows.Forms        # Screen.AllScreens: per-monitor work areas for window placement

# =============================================================================
# ERROR HANDLING & SCRIPT DEFAULTS
# =============================================================================
# Enforce strict mode to catch common PowerShell scripting errors (undefined vars, null ops)
# Set error action to Stop so errors immediately halt execution (no silent failures)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Shown in the status bar; bump AppBuild each change session.
$script:AppVersion = '1.0.0'
$script:AppBuild = 2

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

# FUNCTION: Set-JpegCommentProperties
# PURPOSE: Set ImageDescription (ASCII) and XPComment (Unicode) EXIF items on an in-memory image
function Set-JpegCommentProperties {
	param(
		[System.Drawing.Image]$Image,
		[string]$CommentText
	)

	$asciiCommentBytes = [System.Text.Encoding]::ASCII.GetBytes($CommentText + [char]0)
	$descProp = [System.Runtime.Serialization.FormatterServices]::GetUninitializedObject([System.Drawing.Imaging.PropertyItem])
	$descProp.Id = 0x010E
	$descProp.Type = 2
	$descProp.Len = $asciiCommentBytes.Length
	$descProp.Value = $asciiCommentBytes
	$Image.SetPropertyItem($descProp)

	$xpCommentBytes = [System.Text.Encoding]::Unicode.GetBytes($CommentText + [char]0)
	$xpProp = [System.Runtime.Serialization.FormatterServices]::GetUninitializedObject([System.Drawing.Imaging.PropertyItem])
	$xpProp.Id = 0x9C9C
	$xpProp.Type = 1
	$xpProp.Len = $xpCommentBytes.Length
	$xpProp.Value = $xpCommentBytes
	$Image.SetPropertyItem($xpProp)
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
		Set-JpegCommentProperties -Image $img -CommentText $comment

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
	Add-PropRow -Collection $rows -Property 'File Type' -Value $fileInfo.Extension.ToLowerInvariant()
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
	Add-PropRow -Collection $rows -Property 'File Type' -Value $fileInfo.Extension.ToLowerInvariant()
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

# =============================================================================
# CAPTION FEATURE — JPEG IMAGE CAPTIONING
# =============================================================================
# Renders a styled title + subtitle band at the top of a JPEG, either extending
# the canvas ("Extend") or overlaying the top strip ("Overlay"). Output is always
# a new copy: Captioned\<base>.caption.jpg (numbered on collision via Get-UniquePath).
# Color theme is auto-detected from the image's top strip, or picked from presets.

# FUNCTION: Convert-HexToDrawingColor
# PURPOSE:  Parse '#RRGGBB' string into System.Drawing.Color
# RETURNS:  [System.Drawing.Color]
function Convert-HexToDrawingColor {
	param([string]$Hex)
	$h = $Hex.TrimStart('#')
	if ($h.Length -eq 6) {
		$r = [Convert]::ToInt32($h.Substring(0, 2), 16)
		$g = [Convert]::ToInt32($h.Substring(2, 2), 16)
		$b = [Convert]::ToInt32($h.Substring(4, 2), 16)
		return [System.Drawing.Color]::FromArgb(255, $r, $g, $b)
	}
	return [System.Drawing.Color]::Black
}

# FUNCTION: Get-CaptionColorPresets
# PURPOSE:  Return named color themes for the caption band
# RETURNS:  [hashtable] name → @{Band1 Band2 Title Subtitle Border}
function Get-CaptionColorPresets {
	return [ordered]@{
		'Auto (from image)'   = $null   # resolved at render time by Get-AutoCaptionColors
		'Navy Blue'           = @{ Band1='#1E3A8A'; Band2='#1E40AF'; Title='#FFFFFF'; Subtitle='#FDE047'; Border='#60A5FA' }
		'Forest Green'        = @{ Band1='#14532D'; Band2='#15803D'; Title='#FFFFFF'; Subtitle='#86EFAC'; Border='#4ADE80' }
		'Maroon'              = @{ Band1='#7F1D1D'; Band2='#991B1B'; Title='#FFFFFF'; Subtitle='#FCA5A5'; Border='#F87171' }
		'Slate / Dark'        = @{ Band1='#0F172A'; Band2='#1E293B'; Title='#FFFFFF'; Subtitle='#94A3B8'; Border='#475569' }
		'Twilight Purple'     = @{ Band1='#4C1D95'; Band2='#5B21B6'; Title='#FFFFFF'; Subtitle='#DDD6FE'; Border='#A78BFA' }
	}
}

# FUNCTION: Get-AutoCaptionColors
# PURPOSE:  Sample the top ~8% of the source image, compute average luminance,
#           and return a caption color theme that contrasts with that background.
# PARAM:    SourceBitmap – System.Drawing.Bitmap of the source image
# RETURNS:  @{ Band1 Band2 Title Subtitle Border } hashtable
function Get-AutoCaptionColors {
	param([System.Drawing.Bitmap]$SourceBitmap)

	$presets = Get-CaptionColorPresets
	$defaultPreset = $presets['Navy Blue']
	if (-not $SourceBitmap -or $SourceBitmap.Width -le 0 -or $SourceBitmap.Height -le 0) {
		return $defaultPreset
	}

	try {
		$sampleH = [Math]::Max(1, [int]($SourceBitmap.Height * 0.08))
		$sampleW = [Math]::Min($SourceBitmap.Width, 120)

		# Scale down to a tiny bitmap for fast average
		$tiny = New-Object System.Drawing.Bitmap($sampleW, $sampleH)
		$gTiny = [System.Drawing.Graphics]::FromImage($tiny)
		$gTiny.DrawImage($SourceBitmap, (New-Object System.Drawing.Rectangle(0, 0, $sampleW, $sampleH)),
			(New-Object System.Drawing.Rectangle(0, 0, $SourceBitmap.Width, $sampleH)), [System.Drawing.GraphicsUnit]::Pixel)
		$gTiny.Dispose()

		$totalR = 0.0; $totalG = 0.0; $totalB = 0.0; $n = 0
		for ($y = 0; $y -lt $sampleH; $y++) {
			for ($x = 0; $x -lt $sampleW; $x++) {
				$c = $tiny.GetPixel($x, $y)
				$totalR += $c.R; $totalG += $c.G; $totalB += $c.B; $n++
			}
		}
		$tiny.Dispose()

		if ($n -eq 0) { return $defaultPreset }
		$avgR = $totalR / $n; $avgG = $totalG / $n; $avgB = $totalB / $n
		$lum = 0.299 * $avgR + 0.587 * $avgG + 0.114 * $avgB

		# Light background (most diagrams) → dark navy band
		if ($lum -gt 160) { return $presets['Navy Blue'] }
		# Medium background → maroon for contrast
		if ($lum -gt 90) { return $presets['Maroon'] }
		# Dark background → twilight purple (readable on dark)
		return $presets['Twilight Purple']
	} catch {
		return $defaultPreset
	}
}

# FUNCTION: Get-CaptionSubtitleSummary
# PURPOSE:  Shorten comment text for a caption subtitle: first line/sentence, no URLs or
#           filler words, at most MaxLength chars ending on a whole word (no ellipsis).
function Get-CaptionSubtitleSummary {
	param(
		[string]$Text,
		[int]$MaxLength = 45
	)

	if ([string]::IsNullOrWhiteSpace($Text)) { return '' }

	$s = $Text -replace 'https?://\S+', ''
	$s = @($s -split '\r?\n' | Where-Object { $_.Trim() -ne '' }) | Select-Object -First 1
	if (-not $s) { return '' }
	$dotIdx = $s.IndexOf('. ')
	if ($dotIdx -gt 10) { $s = $s.Substring(0, $dotIdx) }

	$s = $s -replace "(?i)^\s*(this|that|these|those|it|here|there)\s+(is|are|was|were)\s+", ''
	$s = $s -replace '(?i)\b(the|a|an|this|that|these|those|very|really|just|basically|simply|actually|please)\b', ''
	$s = ($s -replace '\s+([,;:.!?])', '$1' -replace '\s{2,}', ' ').Trim([char[]]' ,;:-.')

	if ($s.Length -gt $MaxLength) {
		$head = $s.Substring(0, $MaxLength + 1)
		$lastSpace = $head.LastIndexOf(' ')
		$s = if ($lastSpace -gt 0) { $head.Substring(0, $lastSpace) } else { $s.Substring(0, $MaxLength) }
		$connector = '(?i)\s+(and|or|of|to|for|with|in|on|at|by|from|as)$'
		while ($s -match $connector) { $s = $s -replace $connector, '' }
		$s = $s.TrimEnd([char[]]' ,;:-.')
	}

	if ($s.Length -ge 1) { $s = $s.Substring(0, 1).ToUpper() + $s.Substring(1) }
	return $s
}

# FUNCTION: Get-CaptionSuggestion
# PURPOSE:  Derive a sensible title and subtitle from the image file path and comment.
# STRATEGY: Title - strip .note/.caption/_2x/(n) suffixes, split on ' - ', title-case the
#            first segment, max 7 words. Pasted names (PasteImage_<app>_..._<tz>) become
#            "Pasted from <app>" unless extra text follows the timestamp.
#           Subtitle - Get-CaptionSubtitleSummary of the user's comment; the auto paste
#            metadata line is skipped, falling back to the paste date/time.
# RETURNS:  @{ Title Subtitle } hashtable
function Get-CaptionSuggestion {
	param(
		[string]$FilePath,
		[string]$CommentText
	)

	# --- Title ---
	$base = [IO.Path]::GetFileNameWithoutExtension($FilePath)
	$base = ($base -replace '\s*\(\d+\)$', '' -replace '\.note$', '' -replace '\.caption$', '' -replace '_2[xX]$', '').Trim()

	$titleRaw = $base
	$fixedTitle = ''
	$pasteSubtitle = ''
	$mNew = [regex]::Match($base, '^Paste(?:d)?Image_(?<app>[A-Za-z0-9]+)_\d+x\d+_\d+dpi_(?<dow>[A-Za-z]{3})_(?<date>\d{4}-\d{2}-\d{2})_(?<hh>\d{2})(?<mi>\d{2})\d{2}_(?<tz>[A-Za-z]+)(?<rest>.*)$')
	$mOld = [regex]::Match($base, '^PastedImage_(?<y>\d{4})(?<mo>\d{2})(?<d>\d{2})(?:_(?<hh>\d{2})(?<mi>\d{2})\d{2})?(?<rest>.*)$')
	if ($mNew.Success) {
		$g = $mNew.Groups
		$pasteSubtitle = '{0} {1} {2}:{3} {4}' -f $g['dow'].Value, $g['date'].Value, $g['hh'].Value, $g['mi'].Value, $g['tz'].Value
		$fixedTitle = if ($g['app'].Value -ne 'Unknown') { 'Pasted from ' + $g['app'].Value } else { 'Pasted image' }
		$titleRaw = $g['rest'].Value
	} elseif ($mOld.Success) {
		$g = $mOld.Groups
		$pasteSubtitle = '{0}-{1}-{2}' -f $g['y'].Value, $g['mo'].Value, $g['d'].Value
		if ($g['hh'].Success) { $pasteSubtitle += (' {0}:{1}' -f $g['hh'].Value, $g['mi'].Value) }
		$fixedTitle = 'Pasted image'
		$titleRaw = $g['rest'].Value
	}
	$titleRaw = $titleRaw.Trim([char[]]' _-')

	$titleCased = ''
	if ($titleRaw) {
		$firstSegment = @($titleRaw -split '\s+-\s+' | Where-Object { $_.Trim() -ne '' }) | Select-Object -First 1
		if ($firstSegment) { $titleRaw = $firstSegment }
		$titleRaw = ($titleRaw -replace '_', ' ' -replace '\s{2,}', ' ').Trim()
		$words = @($titleRaw -split '\s+' | ForEach-Object {
			if ($_.Length -ge 1) { $_.Substring(0,1).ToUpper() + $_.Substring(1) } else { $_ }
		})
		$titleCased = if ($words.Count -gt 7) { ($words[0..6] -join ' ') + '...' } else { $words -join ' ' }
	}
	if (-not $titleCased) { $titleCased = $fixedTitle }
	if (-not $titleCased) { $titleCased = [IO.Path]::GetFileNameWithoutExtension($FilePath) }

	# --- Subtitle ---
	$userText = [string]$CommentText
	# Auto paste comment line: "<file>.jpg | <W> x <H> px | ..."
	if ($userText -match '^\s*[^|\r\n]+\.(?:jpe?g|jfif)\s*\|\s*\d+\s*x\s*\d+\s*px\s*\|') {
		$userText = @($userText -split '\r?\n' | Select-Object -Skip 1) -join "`n"
	}
	$subtitle = Get-CaptionSubtitleSummary -Text $userText -MaxLength 45
	if (-not $subtitle) { $subtitle = $pasteSubtitle }

	return @{ Title = $titleCased; Subtitle = $subtitle }
}

# FUNCTION: New-CaptionedBitmap
# PURPOSE:  Render a gradient band + title/subtitle onto a copy of the source image.
#           Returns a NEW System.Drawing.Bitmap (caller must dispose).
# PARAMS:
#   SourceBitmap – already-loaded System.Drawing.Bitmap
#   Title / Subtitle – caption strings
#   Opts – @{ Placement='Extend'|'Overlay'; Band1; Band2; TitleColor; SubtitleColor;
#              BorderEnabled=$true|$false; BorderColor; OverlayOpacity=0.0–1.0 }
#   MaxWidth – if >0, scale output to this width (for preview). 0 = full res.
# RETURNS:  [System.Drawing.Bitmap]
function New-CaptionedBitmap {
	param(
		[System.Drawing.Bitmap]$SourceBitmap,
		[string]$Title,
		[string]$Subtitle,
		[hashtable]$Opts,
		[int]$MaxWidth = 0
	)

	$srcW = $SourceBitmap.Width
	$srcH = $SourceBitmap.Height

	# --- Scale factor for preview ---
	$scale = 1.0
	if ($MaxWidth -gt 0 -and $srcW -gt $MaxWidth) {
		$scale = [double]$MaxWidth / $srcW
	}
	$dstW = [int][Math]::Ceiling($srcW * $scale)
	$dstH = [int][Math]::Ceiling($srcH * $scale)

	# --- Font sizes (pixels) ---
	$titlePx = [int][Math]::Max(16, [Math]::Min($dstW / 60.0, 54))
	$subPx   = [int][Math]::Max(11, [Math]::Min($dstW / 95.0, 34))
	$pad     = [int][Math]::Max(10, $titlePx * 0.4)

	# --- Colors ---
	$c1   = Convert-HexToDrawingColor -Hex ([string]$Opts.Band1)
	$c2   = Convert-HexToDrawingColor -Hex ([string]$Opts.Band2)
	$cT   = Convert-HexToDrawingColor -Hex ([string]$Opts.TitleColor)
	$cS   = Convert-HexToDrawingColor -Hex ([string]$Opts.SubtitleColor)
	$cBrd = Convert-HexToDrawingColor -Hex ([string]$Opts.BorderColor)
	$borderThick = [int][Math]::Max(2, [int][Math]::Ceiling($dstW * 0.004))

	# --- Measure band height ---
	$measureBmp = New-Object System.Drawing.Bitmap(4, 4)
	$gm = [System.Drawing.Graphics]::FromImage($measureBmp)
	$gm.PageUnit = [System.Drawing.GraphicsUnit]::Pixel
	$titleFont = New-Object System.Drawing.Font('Segoe UI', $titlePx, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
	$subFont   = New-Object System.Drawing.Font('Segoe UI', $subPx,   [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
	$titleH = [int][Math]::Ceiling($gm.MeasureString($Title, $titleFont, $dstW).Height)
	$subH   = if ([string]::IsNullOrWhiteSpace($Subtitle)) { 0 } else { [int][Math]::Ceiling($gm.MeasureString($Subtitle, $subFont, $dstW).Height) }
	$gm.Dispose()
	$measureBmp.Dispose()

	$sepLine   = [int][Math]::Max(2, [int]($borderThick * 0.7))
	$subBlockH = if ($subH -gt 0) { [int]($pad / 2) + $subH } else { 0 }
	$bandH = [int]($pad + $titleH + $subBlockH + $pad + $sepLine)

	# --- Canvas dimensions ---
	$canvasH = if ($Opts.Placement -eq 'Overlay') { $dstH } else { $dstH + $bandH }
	if ($Opts.BorderEnabled) { $canvasH += $borderThick * 2 }
	$canvasW = $dstW
	if ($Opts.BorderEnabled) { $canvasW += $borderThick * 2 }

	$result = New-Object System.Drawing.Bitmap($canvasW, $canvasH, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
	$result.SetResolution($SourceBitmap.HorizontalResolution, $SourceBitmap.VerticalResolution)
	$g = [System.Drawing.Graphics]::FromImage($result)
	$g.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
	$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
	$g.PageUnit          = [System.Drawing.GraphicsUnit]::Pixel

	$bOff = if ($Opts.BorderEnabled) { $borderThick } else { 0 }

	# --- Draw source image ---
	$imgY = if ($Opts.Placement -eq 'Overlay') { $bOff } else { $bOff + $bandH }
	$g.DrawImage($SourceBitmap,
		(New-Object System.Drawing.Rectangle($bOff, $imgY, $dstW, $dstH)),
		(New-Object System.Drawing.Rectangle(0, 0, $srcW, $srcH)),
		[System.Drawing.GraphicsUnit]::Pixel)

	# --- Draw gradient band ---
	$bandX = $bOff
	$bandY = $bOff
	$gradRect = New-Object System.Drawing.RectangleF($bandX, $bandY, $dstW, $bandH)

	if ($Opts.Placement -eq 'Overlay') {
		# Semi-transparent overlay
		$alpha = [int][Math]::Max(0, [Math]::Min(255, [double]$Opts.OverlayOpacity * 255))
		$c1a = [System.Drawing.Color]::FromArgb($alpha, $c1.R, $c1.G, $c1.B)
		$c2a = [System.Drawing.Color]::FromArgb($alpha, $c2.R, $c2.G, $c2.B)
		$grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush($gradRect, $c1a, $c2a, 0.0)
	} else {
		$grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush($gradRect, $c1, $c2, 0.0)
	}
	$g.FillRectangle($grad, $bandX, $bandY, $dstW, $bandH)
	$grad.Dispose()

	# --- Separator line between band and image ---
	$sepPen = New-Object System.Drawing.Pen($cBrd, $sepLine)
	$sepY = $bOff + $bandH - $sepLine / 2
	$g.DrawLine($sepPen, $bOff, $sepY, $bOff + $dstW, $sepY)
	$sepPen.Dispose()

	# --- Title text ---
	$sf = New-Object System.Drawing.StringFormat
	$sf.Alignment = [System.Drawing.StringAlignment]::Near
	$sf.LineAlignment = [System.Drawing.StringAlignment]::Near
	$sf.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
	$txtX = $bOff + $pad
	$txtW = $dstW - $pad * 2
	$titleBrush = New-Object System.Drawing.SolidBrush($cT)
	$g.DrawString($Title, $titleFont, $titleBrush, [System.Drawing.RectangleF]::new($txtX, $bOff + $pad, $txtW, $titleH + 4), $sf)
	$titleBrush.Dispose()

	# --- Subtitle text ---
	if ($subH -gt 0 -and -not [string]::IsNullOrWhiteSpace($Subtitle)) {
		$subBrush = New-Object System.Drawing.SolidBrush($cS)
		$subY = $bOff + $pad + $titleH + [int]($pad * 0.4)
		$subSf = New-Object System.Drawing.StringFormat
		$subSf.Alignment = [System.Drawing.StringAlignment]::Near
		$subSf.LineAlignment = [System.Drawing.StringAlignment]::Near
		$subSf.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
		$g.DrawString($Subtitle, $subFont, $subBrush, [System.Drawing.RectangleF]::new($txtX, $subY, $txtW, $subH + 4), $subSf)
		$subBrush.Dispose()
		$subSf.Dispose()
	}

	# --- Border ---
	if ($Opts.BorderEnabled) {
		$brdPen = New-Object System.Drawing.Pen($cBrd, $borderThick)
		$half = $borderThick / 2.0
		$g.DrawRectangle($brdPen, $half, $half, $canvasW - $borderThick, $canvasH - $borderThick)
		$brdPen.Dispose()
	}

	$titleFont.Dispose()
	$subFont.Dispose()
	$sf.Dispose()
	$g.Dispose()
	return $result
}

# FUNCTION: Show-CaptionDialog
# PURPOSE:  Modal dialog for adding a styled caption to a JPEG.
#   - Pre-fills title/subtitle from filename and embedded comment
#   - Live preview with 250ms debounce (downscaled for speed)
#   - Color theme presets + Auto (samples top of image)
#   - Extend (grow canvas) or Overlay (draw over top of image) placement
#   - Saves full-res copy as Captioned\<base>.caption.jpg, preserves original comment
# RETURNS:  [string] path of saved caption JPEG, or $null if cancelled
function Show-CaptionDialog {
	param([System.Windows.Window]$Owner)

	if (-not $lbFiles.SelectedItem) { return $null }
	$sourcePath = [string]$lbFiles.SelectedItem.FullPath
	if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) { return $null }

	# -- Load source bitmap into memory (keep MemoryStream alive for dialog lifetime) --
	$sourceMs = New-Object System.IO.MemoryStream
	$sourceFs = [System.IO.File]::OpenRead($sourcePath)
	try { $sourceFs.CopyTo($sourceMs) } finally { $sourceFs.Dispose() }
	[void]$sourceMs.Seek(0, [System.IO.SeekOrigin]::Begin)
	$sourceBmp = New-Object System.Drawing.Bitmap($sourceMs)

	# -- Auto-suggest title / subtitle --
	$sourceComment = [string]$txtComment.Text
	$suggest = Get-CaptionSuggestion -FilePath $sourcePath -CommentText $sourceComment

	# -- Color presets --
	$presets = Get-CaptionColorPresets

	[xml]$capXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
		xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
		Title="Add Caption to JPEG"
		Width="900"
		Height="640"
		MinWidth="720"
		MinHeight="500"
		WindowStartupLocation="CenterOwner"
		ResizeMode="CanResizeWithGrip"
		Background="#F3F5F8">
	<Window.Resources>
		<Style x:Key="CapBaseBtn" TargetType="Button">
			<Setter Property="FontWeight" Value="Bold"/>
			<Setter Property="FontSize" Value="13"/>
			<Setter Property="BorderThickness" Value="4"/>
			<Setter Property="Padding" Value="8,3"/>
			<Setter Property="Cursor" Value="Hand"/>
		</Style>
		<Style x:Key="CapGreen" TargetType="Button" BasedOn="{StaticResource CapBaseBtn}">
			<Setter Property="Background" Value="#CDEFD6"/>
			<Setter Property="BorderBrush" Value="#2E7D4E"/>
			<Setter Property="Foreground" Value="#123524"/>
		</Style>
		<Style x:Key="CapRed" TargetType="Button" BasedOn="{StaticResource CapBaseBtn}">
			<Setter Property="Background" Value="#F9D0D0"/>
			<Setter Property="BorderBrush" Value="#8F2A2A"/>
			<Setter Property="Foreground" Value="#3B0D0D"/>
		</Style>
		<Style x:Key="CapLabel" TargetType="TextBlock">
			<Setter Property="FontWeight" Value="SemiBold"/>
			<Setter Property="Foreground" Value="#374151"/>
			<Setter Property="Margin" Value="0,8,0,3"/>
		</Style>
	</Window.Resources>
	<Grid Margin="12">
		<Grid.ColumnDefinitions>
			<ColumnDefinition Width="300" MinWidth="240"/>
			<ColumnDefinition Width="8"/>
			<ColumnDefinition Width="*"/>
		</Grid.ColumnDefinitions>
		<!-- Left: controls -->
		<Border Grid.Column="0" Background="#FFFFFF" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="12">
			<StackPanel>
				<TextBlock Text="Caption Title" Style="{StaticResource CapLabel}" Margin="0,0,0,3"/>
				<TextBox Name="txtCapTitle" TextWrapping="Wrap" Background="#FCFCFD" BorderBrush="#D7DDE6" BorderThickness="1" FontSize="13" Padding="4"/>
				<TextBlock Text="Subtitle (from comment)" Style="{StaticResource CapLabel}"/>
				<TextBox Name="txtCapSubtitle" TextWrapping="Wrap" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" Height="68" Background="#FCFCFD" BorderBrush="#D7DDE6" BorderThickness="1" FontSize="13" Padding="4"/>
				<TextBlock Text="Placement" Style="{StaticResource CapLabel}"/>
				<RadioButton Name="rbExtend" Content="Extend - make image taller" IsChecked="True" Foreground="#374151"/>
				<RadioButton Name="rbOverlay" Content="Overlay - same size (semi-transparent)" Margin="0,3,0,0" Foreground="#374151"/>
				<TextBlock Text="Color Theme" Style="{StaticResource CapLabel}"/>
				<ComboBox Name="cmbTheme" Background="#FCFCFD" BorderBrush="#D7DDE6" BorderThickness="1" FontSize="13"/>
				<CheckBox Name="chkBorder" Content="Add contrasting border" IsChecked="True" Margin="0,10,0,0" Foreground="#374151"/>
				<TextBlock Name="txtCapStatus" Foreground="#6B7280" FontSize="12" Margin="0,10,0,0" TextWrapping="Wrap" Text="Adjust options above, then Save Copy."/>
				<StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
					<Button Name="btnCapSave" Content="Save Copy" Width="110" Margin="0,0,8,0" ToolTip="Render full-res caption and save as a new copy next to the original" Style="{StaticResource CapGreen}"/>
					<Button Name="btnCapCancel" Content="Cancel" Width="80" Style="{StaticResource CapRed}"/>
				</StackPanel>
			</StackPanel>
		</Border>
		<!-- Right: preview -->
		<Border Grid.Column="2" Background="#111827" BorderBrush="#374151" BorderThickness="1" CornerRadius="6" Padding="6">
			<Grid>
				<Grid.RowDefinitions>
					<RowDefinition Height="*"/>
					<RowDefinition Height="Auto"/>
				</Grid.RowDefinitions>
				<ScrollViewer Grid.Row="0" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Auto">
					<Image Name="imgCapPreview" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/>
				</ScrollViewer>
				<TextBlock Grid.Row="1" Name="txtPreviewInfo" Foreground="#9CA3AF" FontSize="11" Margin="2,4,2,0" TextWrapping="Wrap" Text="Preview (downscaled)"/>
			</Grid>
		</Border>
	</Grid>
</Window>
"@

	$capReader = New-Object System.Xml.XmlNodeReader $capXaml
	$capWindow = [Windows.Markup.XamlReader]::Load($capReader)

	if ($viewerSettings -and $viewerSettings.CaptionWindow) {
		$cw = $viewerSettings.CaptionWindow
		if ($cw.Width -gt 200) { $capWindow.Width = [double]$cw.Width }
		if ($cw.Height -gt 200) { $capWindow.Height = [double]$cw.Height }
		if (-not [double]::IsNaN([double]$cw.Left)) { $capWindow.Left = [double]$cw.Left }
		if (-not [double]::IsNaN([double]$cw.Top)) { $capWindow.Top = [double]$cw.Top }
		$capDefaultLeft = if ($Owner) { [double]$Owner.Left + 40 } else { 100.0 }
		$capDefaultTop  = if ($Owner) { [double]$Owner.Top + 40 } else { 100.0 }
		Clamp-WindowToVisibleScreen -Window $capWindow -DefaultLeft $capDefaultLeft -DefaultTop $capDefaultTop
	}
	if ($Owner -and $Owner.IsVisible) { $capWindow.Owner = $Owner }

	$txtCapTitle    = $capWindow.FindName('txtCapTitle')
	$txtCapSubtitle = $capWindow.FindName('txtCapSubtitle')
	$rbExtend       = $capWindow.FindName('rbExtend')
	$rbOverlay      = $capWindow.FindName('rbOverlay')
	$cmbTheme       = $capWindow.FindName('cmbTheme')
	$chkBorder      = $capWindow.FindName('chkBorder')
	$btnCapSave     = $capWindow.FindName('btnCapSave')
	$btnCapCancel   = $capWindow.FindName('btnCapCancel')
	$imgCapPreview  = $capWindow.FindName('imgCapPreview')
	$txtPreviewInfo = $capWindow.FindName('txtPreviewInfo')
	$txtCapStatus   = $capWindow.FindName('txtCapStatus')

	# Populate fields
	$txtCapTitle.Text    = $suggest.Title
	$txtCapSubtitle.Text = $suggest.Subtitle

	# Populate color theme combo
	$lastTheme = if ($viewerSettings.Caption -and $viewerSettings.Caption.ColorTheme) { [string]$viewerSettings.Caption.ColorTheme } else { 'Auto (from image)' }
	foreach ($name in $presets.Keys) {
		$item = New-Object System.Windows.Controls.ComboBoxItem
		$item.Content = $name
		[void]$cmbTheme.Items.Add($item)
		if ($name -eq $lastTheme) { $cmbTheme.SelectedItem = $item }
	}
	if ($cmbTheme.SelectedIndex -lt 0) { $cmbTheme.SelectedIndex = 0 }

	# Restore saved dialog options
	if ($viewerSettings.Caption) {
		$cap = $viewerSettings.Caption
		if ([string]$cap.Placement -eq 'Overlay') { $rbOverlay.IsChecked = $true } else { $rbExtend.IsChecked = $true }
		if ($null -ne $cap.BorderEnabled) { $chkBorder.IsChecked = [bool]$cap.BorderEnabled }
	}

	# -- Shared helper: build opts hashtable from current control state --
	$captionBuildOpts = {
		param([bool]$forSave)
		$capPlacement = if ($rbOverlay.IsChecked -eq $true) { 'Overlay' } else { 'Extend' }
		$capThemeName = if ($cmbTheme.SelectedItem) { [string]$cmbTheme.SelectedItem.Content } else { 'Auto (from image)' }
		$capTheme = if ($presets.Contains($capThemeName) -and $null -ne $presets[$capThemeName]) {
			$presets[$capThemeName]
		} else {
			Get-AutoCaptionColors -SourceBitmap $sourceBmp
		}
		return @{
			Band1          = $capTheme.Band1
			Band2          = $capTheme.Band2
			TitleColor     = $capTheme.Title
			SubtitleColor  = $capTheme.Subtitle
			BorderColor    = $capTheme.Border
			Placement      = $capPlacement
			BorderEnabled  = ($chkBorder.IsChecked -eq $true)
			OverlayOpacity = 0.88
		}
	}

	# -- Preview rendering scriptblock (dynamic scope via ShowDialog stack) --
	$captionIsRendering = $false
	$captionRenderPreview = {
		if ($captionIsRendering) { return }
		$captionIsRendering = $true
		try {
			$capOpts = & $captionBuildOpts -forSave $false
			$prevBmp = New-CaptionedBitmap -SourceBitmap $sourceBmp `
				-Title $txtCapTitle.Text `
				-Subtitle $txtCapSubtitle.Text `
				-Opts $capOpts -MaxWidth 820
			try {
				$pms = New-Object System.IO.MemoryStream
				$prevBmp.Save($pms, [System.Drawing.Imaging.ImageFormat]::Png)
				[void]$pms.Seek(0, [System.IO.SeekOrigin]::Begin)
				$wpfPrev = New-Object System.Windows.Media.Imaging.BitmapImage
				$wpfPrev.BeginInit()
				$wpfPrev.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
				$wpfPrev.StreamSource = $pms
				$wpfPrev.EndInit()
				$wpfPrev.Freeze()
				$pms.Dispose()
				$imgCapPreview.Source = $wpfPrev
				$txtPreviewInfo.Text = ('Preview: {0} x {1} px (downscaled for speed)' -f $prevBmp.Width, $prevBmp.Height)
			} finally {
				$prevBmp.Dispose()
			}
		} catch {
			$msg = "Caption preview error: $($_.Exception.Message)`n$($_.ScriptStackTrace)"
			$txtCapStatus.Text = "Preview error: $($_.Exception.Message)"
			Write-Host $msg -ForegroundColor Red
		} finally {
			$captionIsRendering = $false
		}
	}

	# -- Debounce timer (no GetNewClosure — dynamic scope kept alive by ShowDialog) --
	$previewTimer = New-Object System.Windows.Threading.DispatcherTimer
	$previewTimer.Interval = [TimeSpan]::FromMilliseconds(260)
	$previewTimer.Add_Tick({
		$previewTimer.Stop()
		& $captionRenderPreview
	})

	$txtCapTitle.Add_TextChanged({      $previewTimer.Stop(); $previewTimer.Start() })
	$txtCapSubtitle.Add_TextChanged({   $previewTimer.Stop(); $previewTimer.Start() })
	$rbExtend.Add_Checked({             $previewTimer.Stop(); $previewTimer.Start() })
	$rbOverlay.Add_Checked({            $previewTimer.Stop(); $previewTimer.Start() })
	$cmbTheme.Add_SelectionChanged({    $previewTimer.Stop(); $previewTimer.Start() })
	$chkBorder.Add_Checked({            $previewTimer.Stop(); $previewTimer.Start() })
	$chkBorder.Add_Unchecked({          $previewTimer.Stop(); $previewTimer.Start() })

	$btnCapCancel.Add_Click({
		$previewTimer.Stop()
		$capWindow.DialogResult = $false
		$capWindow.Close()
	})

	$btnCapSave.Add_Click({
		$previewTimer.Stop()
		$btnCapSave.IsEnabled = $false
		$txtCapStatus.Text = 'Rendering full resolution...'
		$capWindow.Dispatcher.BeginInvoke([Action]{
			try {
				$capOpts = & $captionBuildOpts -forSave $true
				$capThemeName = if ($cmbTheme.SelectedItem) { [string]$cmbTheme.SelectedItem.Content } else { 'Auto (from image)' }

				$fullBmp = New-CaptionedBitmap -SourceBitmap $sourceBmp `
					-Title $txtCapTitle.Text `
					-Subtitle $txtCapSubtitle.Text `
					-Opts $capOpts -MaxWidth 0

				$capDir  = [IO.Path]::GetDirectoryName($sourcePath)
				if ((Split-Path -Path $capDir -Leaf) -ne 'Captioned') { $capDir = Join-Path -Path $capDir -ChildPath 'Captioned' }
				[void][IO.Directory]::CreateDirectory($capDir)
				$capExt  = [IO.Path]::GetExtension($sourcePath)
				$capBase = [IO.Path]::GetFileNameWithoutExtension($sourcePath) -replace '\s*\(\d+\)$', '' -replace '\.caption$', ''
				$capProposed = Join-Path -Path $capDir -ChildPath ($capBase + '.caption' + $capExt)
				$capOutPath  = Get-UniquePath -Path $capProposed

				$capCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() |
					Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
				if (-not $capCodec) { throw 'JPEG encoder unavailable.' }
				$capEp = New-Object System.Drawing.Imaging.EncoderParameters 1
				$capEp.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]100)
				# Embed the comment before the single save: rewriting a just-created file fails on
				# OneDrive folders because sync/AV maps it ("user-mapped section open").
				try {
					if (-not [string]::IsNullOrWhiteSpace($sourceComment)) {
						Set-JpegCommentProperties -Image $fullBmp -CommentText $sourceComment
					}
					$fullBmp.Save($capOutPath, $capCodec, $capEp)
				} finally {
					$fullBmp.Dispose()
				}

				# Persist choices to settings
				if ($viewerSettings.Caption) {
					$viewerSettings.Caption.ColorTheme    = $capThemeName
					$viewerSettings.Caption.Placement     = $capOpts.Placement
					$viewerSettings.Caption.BorderEnabled = $capOpts.BorderEnabled
				}

				$capWindow.Tag = $capOutPath
				$capWindow.DialogResult = $true
				$capWindow.Close()
			} catch {
				$msg = "Caption save error: $($_.Exception.Message)`n$($_.ScriptStackTrace)"
				$txtCapStatus.Text = "Save failed: $($_.Exception.Message)"
				$btnCapSave.IsEnabled = $true
				Write-Host $msg -ForegroundColor Red
			}
		}, [System.Windows.Threading.DispatcherPriority]::Background) | Out-Null
	})

	$capWindow.Add_Closed({
		$previewTimer.Stop()
		try {
			if ($viewerSettings.CaptionWindow) {
				$viewerSettings.CaptionWindow.Left   = [double]$capWindow.Left
				$viewerSettings.CaptionWindow.Top    = [double]$capWindow.Top
				$viewerSettings.CaptionWindow.Width  = [double]$capWindow.Width
				$viewerSettings.CaptionWindow.Height = [double]$capWindow.Height
			}
		} catch {}
	})

	# Initial render after window is fully painted
	$capWindow.Add_ContentRendered({
		& $captionRenderPreview
	})

	$result = $capWindow.ShowDialog()

	try {
		$sourceBmp.Dispose()
		$sourceMs.Dispose()
	} catch {}

	if ($result -eq $true -and $capWindow.Tag) { return [string]$capWindow.Tag }
	return $null
}

function Apply-SvgBrowserZoom {
	if (-not $svgViewer) { return }
	if ([string]::IsNullOrWhiteSpace($script:CurrentSvgPath)) { return }
	if (-not $script:IsSvgBrowserZoomSupported) { return }

	$zoomPct = [int][Math]::Round($script:CurrentSvgZoom * 100)
	if ($zoomPct -lt 5) { $zoomPct = 5 }
	if ($zoomPct -gt 2000) { $zoomPct = 2000 }

	try {
		$doc = $svgViewer.Document
		if ($doc -and $doc.body -and $doc.body.style) {
			$doc.body.style.zoom = "$zoomPct%"
			if ($doc.documentElement -and $doc.documentElement.style) {
				$doc.documentElement.style.overflow = 'auto'
			}
		} else {
			$script:IsSvgBrowserZoomSupported = $false
			Update-ViewerToolbarForCurrentImage
			$txtZoom.Text = 'Zoom: external (Edge)'
		}
	} catch {
		$script:IsSvgBrowserZoomSupported = $false
		Update-ViewerToolbarForCurrentImage
		$txtZoom.Text = 'Zoom: external (Edge)'
	}
}

function Test-SvgBrowserZoomSupport {
	if (-not $svgViewer) { return $false }

	try {
		$doc = $svgViewer.Document
		if (-not $doc -or -not $doc.body -or -not $doc.body.style) { return $false }

		$originalZoom = ''
		try { $originalZoom = [string]$doc.body.style.zoom } catch {}

		$doc.body.style.zoom = '101%'
		$appliedZoom = ''
		try { $appliedZoom = [string]$doc.body.style.zoom } catch {}
		try { $doc.body.style.zoom = $originalZoom } catch {}

		return (-not [string]::IsNullOrWhiteSpace($appliedZoom))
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

	try {
		$doc = $svgViewer.Document
		if (-not $doc -or -not $doc.documentElement) { return }

		$svgNode = $doc.getElementsByTagName('svg') | Select-Object -First 1
		if (-not $svgNode) {
			$script:CurrentSvgZoom = 1.0
			Apply-SvgBrowserZoom
			return
		}

		switch ($Mode) {
			'FitWidth' {
				$svgNode.setAttribute('width', '100%')
				$svgNode.removeAttribute('height')
			}
			'FitHeight' {
				$svgNode.setAttribute('height', '100%')
				$svgNode.removeAttribute('width')
			}
			default {
				$svgNode.setAttribute('width', '100%')
				$svgNode.setAttribute('height', '100%')
			}
		}

		$script:CurrentSvgZoom = 1.0
		Apply-SvgBrowserZoom
	} catch {
	}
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
			Height = 620
		}
		LastFiles        = @()
		LastSelectedFile = ''
		LastCopyFormat   = 'Text'
		Caption = [ordered]@{
			Placement      = 'Extend'
			ColorTheme     = 'Auto (from image)'
			BorderEnabled  = $true
			OverlayOpacity = 0.88
		}
		CaptionWindow = [ordered]@{
			Left   = [double]::NaN
			Top    = [double]::NaN
			Width  = 900
			Height = 640
		}
		LastPasteFolder = ''
		View = [ordered]@{
			ZoomMode = 'Fit'
			Zoom     = 1.0
		}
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

		# PSObject.Properties safe access — avoids PropertyNotFoundException under StrictMode Latest
		# when settings written by an older version lack the new keys.
		$pLF = $parsed.PSObject.Properties['LastFiles']
		if ($null -ne $pLF -and $null -ne $pLF.Value) { $defaults.LastFiles = @($pLF.Value) }

		$pLS = $parsed.PSObject.Properties['LastSelectedFile']
		if ($null -ne $pLS -and $null -ne $pLS.Value) { $defaults.LastSelectedFile = [string]$pLS.Value }

		$pCF = $parsed.PSObject.Properties['LastCopyFormat']
		if ($null -ne $pCF -and $null -ne $pCF.Value) { $defaults.LastCopyFormat = [string]$pCF.Value }

		# Caption section (optional — missing in settings written by older versions)
		$pCap = $parsed.PSObject.Properties['Caption']
		if ($null -ne $pCap -and $null -ne $pCap.Value) {
			$pc = $pCap.Value
			$pCapPlace = $pc.PSObject.Properties['Placement']
			if ($null -ne $pCapPlace) {
				$capPlVal = [string]$pCapPlace.Value
				if ($capPlVal -in @('Extend', 'Overlay')) { $defaults.Caption.Placement = $capPlVal }
			}
			$pCapTheme = $pc.PSObject.Properties['ColorTheme']
			if ($null -ne $pCapTheme -and $null -ne $pCapTheme.Value) {
				$defaults.Caption.ColorTheme = [string]$pCapTheme.Value
			}
			$pCapBrd = $pc.PSObject.Properties['BorderEnabled']
			if ($null -ne $pCapBrd -and $null -ne $pCapBrd.Value) {
				$defaults.Caption.BorderEnabled = [bool]$pCapBrd.Value
			}
			$pCapOp = $pc.PSObject.Properties['OverlayOpacity']
			if ($null -ne $pCapOp -and $null -ne $pCapOp.Value) {
				$op = [double]$pCapOp.Value
				if ($op -ge 0.3 -and $op -le 1.0) { $defaults.Caption.OverlayOpacity = $op }
			}
		}

		# CaptionWindow position (optional)
		$pCW = $parsed.PSObject.Properties['CaptionWindow']
		if ($null -ne $pCW -and $null -ne $pCW.Value) {
			$cw = $pCW.Value
			$pCWL = $cw.PSObject.Properties['Left'];   if ($null -ne $pCWL) { $defaults.CaptionWindow.Left   = [double]$pCWL.Value }
			$pCWT = $cw.PSObject.Properties['Top'];    if ($null -ne $pCWT) { $defaults.CaptionWindow.Top    = [double]$pCWT.Value }
			$pCWW = $cw.PSObject.Properties['Width'];  if ($null -ne $pCWW -and [double]$pCWW.Value -gt 200) { $defaults.CaptionWindow.Width  = [double]$pCWW.Value }
			$pCWH = $cw.PSObject.Properties['Height']; if ($null -ne $pCWH -and [double]$pCWH.Value -gt 200) { $defaults.CaptionWindow.Height = [double]$pCWH.Value }
		}

		$pLPF = $parsed.PSObject.Properties['LastPasteFolder']
		if ($null -ne $pLPF -and -not [string]::IsNullOrWhiteSpace([string]$pLPF.Value) -and (Test-Path -LiteralPath ([string]$pLPF.Value) -PathType Container)) {
			$defaults.LastPasteFolder = [string]$pLPF.Value
		}

		# View: zoom mode and custom zoom level from the last session
		$pView = $parsed.PSObject.Properties['View']
		if ($null -ne $pView -and $null -ne $pView.Value) {
			$pZM = $pView.Value.PSObject.Properties['ZoomMode']
			if ($null -ne $pZM -and [string]$pZM.Value -in @('Fit', 'FitWidth', 'FitHeight', 'Custom')) { $defaults.View.ZoomMode = [string]$pZM.Value }
			$pZ = $pView.Value.PSObject.Properties['Zoom']
			if ($null -ne $pZ -and $null -ne $pZ.Value) {
				$zv = [double]$pZ.Value
				if ($zv -ge 0.05 -and $zv -le 20.0) { $defaults.View.Zoom = $zv }
			}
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

# FUNCTION: Get-MonitorWorkAreas
# PURPOSE: Return the work area (excluding taskbar) of every attached monitor, in WPF DIPs
# WHY: The virtual screen is the bounding box of ALL monitors. When monitors are offset
#      (e.g. a second display above-left of the primary), that box contains dead zones that
#      belong to no monitor. A window restored into a dead zone is "shown" but invisible.
# RETURNS: [System.Windows.Rect[]] one Rect per monitor (falls back to primary work area)
function Get-MonitorWorkAreas {
	$areas = @()
	try {
		# Screen reports device pixels; WPF Left/Top are DIPs. The ratio of the primary
		# screen's DIP width to its pixel width gives the process's pixel->DIP scale.
		$primaryBounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
		$scaleX = if ($primaryBounds.Width -gt 0) { [double][System.Windows.SystemParameters]::PrimaryScreenWidth / $primaryBounds.Width } else { 1.0 }
		$scaleY = if ($primaryBounds.Height -gt 0) { [double][System.Windows.SystemParameters]::PrimaryScreenHeight / $primaryBounds.Height } else { 1.0 }

		foreach ($screen in [System.Windows.Forms.Screen]::AllScreens) {
			$wa = $screen.WorkingArea
			$areas += New-Object System.Windows.Rect(
				([double]$wa.X * $scaleX),
				([double]$wa.Y * $scaleY),
				([double]$wa.Width * $scaleX),
				([double]$wa.Height * $scaleY)
			)
		}
	} catch {
		$areas = @()
	}

	if ($areas.Count -eq 0) {
		$areas = @([System.Windows.SystemParameters]::WorkArea)
	}

	return $areas
}

# FUNCTION: Clamp-WindowToVisibleScreen
# PURPOSE: Ensure a window restored from settings is actually reachable on a real monitor
# STRATEGY:
#   - Checks the window's title bar strip against each monitor's work area (not the
#     virtual-screen bounding box, which has dead zones when monitors are offset)
#   - If at least min(120, width/2) DIPs of title bar are on a monitor, position is kept
#   - Otherwise the window is moved to the nearest monitor, shrunk to fit if needed
#     (never below MinWidth/MinHeight), and centered there
# PARAMETERS:
#   - DefaultLeft/DefaultTop: Position to use if NaN coordinates are detected
# RETURNS: Modifies window.Left/Top (and Width/Height when oversized) in-place
function Clamp-WindowToVisibleScreen {
	param(
		[System.Windows.Window]$Window,
		[double]$DefaultLeft,
		[double]$DefaultTop
	)

	if (-not $Window) { return }

	$areas = @(Get-MonitorWorkAreas)

	$width = if ($Window.Width -gt 100) { [double]$Window.Width } else { 420.0 }
	$height = if ($Window.Height -gt 80) { [double]$Window.Height } else { 220.0 }

	$left = if ([double]::IsNaN([double]$Window.Left)) { $DefaultLeft } else { [double]$Window.Left }
	$top = if ([double]::IsNaN([double]$Window.Top)) { $DefaultTop } else { [double]$Window.Top }
	if ([double]::IsNaN($left)) { $left = $areas[0].X }
	if ([double]::IsNaN($top)) { $top = $areas[0].Y }

	# Keep the requested position if enough of the title bar is on some monitor to grab and drag
	$minVisibleX = [Math]::Min(120.0, $width * 0.5)
	$titleBar = New-Object System.Windows.Rect($left, $top, $width, [Math]::Min(32.0, $height))
	foreach ($area in $areas) {
		$overlap = [System.Windows.Rect]::Intersect($area, $titleBar)
		if (-not $overlap.IsEmpty -and $overlap.Width -ge $minVisibleX -and $overlap.Height -gt 0) {
			$Window.Left = $left
			$Window.Top = $top
			return
		}
	}

	# Off-screen: pick the monitor nearest to the window's center
	$centerX = $left + ($width / 2.0)
	$centerY = $top + ($height / 2.0)
	$target = $areas[0]
	$bestDistance = [double]::MaxValue
	foreach ($area in $areas) {
		$dx = [Math]::Max(0.0, [Math]::Max($area.Left - $centerX, $centerX - $area.Right))
		$dy = [Math]::Max(0.0, [Math]::Max($area.Top - $centerY, $centerY - $area.Bottom))
		$distance = ($dx * $dx) + ($dy * $dy)
		if ($distance -lt $bestDistance) {
			$bestDistance = $distance
			$target = $area
		}
	}

	# Shrink to fit the target monitor (respecting the window's own minimum size)
	if ($width -gt $target.Width) {
		$width = [Math]::Max([double]$Window.MinWidth, $target.Width)
		$Window.Width = $width
	}
	if ($height -gt $target.Height) {
		$height = [Math]::Max([double]$Window.MinHeight, $target.Height)
		$Window.Height = $height
	}

	$Window.Left = [Math]::Max($target.Left, $target.Left + (($target.Width - $width) / 2.0))
	$Window.Top = [Math]::Max($target.Top, $target.Top + (($target.Height - $height) / 2.0))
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
		Title="WPF JPEG + SVG Viewer - About"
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
					<TextBlock Text="JPEG + SVG Viewer" FontSize="28" FontWeight="Bold" Foreground="White"/>
					<TextBlock Text="PowerShell 5.1 | Supports .jpg, .jpeg, .jfif, .svg formats" FontSize="14" Foreground="#E2E8F0" Margin="0,4,0,0"/>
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
			<Button Name="btnAppendTempUrl" Content="Append Test URL" Width="130" Margin="0,0,8,0" ToolTip="Append temporary test JPEG URL to comment and refresh properties" Style="{StaticResource DialogPurpleButtonStyle}"/>
			<Button Name="btnOpenDebug" Content="Show Debug" Width="120" Margin="0,0,8,0" ToolTip="Show or hide Debug window" Style="{StaticResource DialogPurpleButtonStyle}"/>
			<Button Name="btnCloseAbout" Content="Close" Width="82" ToolTip="Close about window" Style="{StaticResource DialogPurpleButtonStyle}"/>
		</StackPanel>

		<!-- Expandable Technical Details Section at Bottom -->
		<Border Grid.Row="3" Background="#1E293B" BorderBrush="#475569" BorderThickness="1" CornerRadius="6" Margin="0,10,0,0">
			<DockPanel>
				<Button Name="btnToggleTechDetails" DockPanel.Dock="Left" Width="36" Height="36" Background="#334155" BorderBrush="#60A5FA" BorderThickness="2" Cursor="Hand" ToolTip="Show technical references and display notes">
					<TextBlock Name="txtChevronIcon" Text="▼" FontSize="18" FontFamily="Segoe UI Symbol" Foreground="#E2E8F0" FontWeight="Bold"/>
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
	$btnOpenDebug = $aboutWindow.FindName('btnOpenDebug')
	$btnCloseAbout = $aboutWindow.FindName('btnCloseAbout')
	$btnToggleTechDetails = $aboutWindow.FindName('btnToggleTechDetails')
	$txtChevronIcon = $aboutWindow.FindName('txtChevronIcon')
	$techDetailsPanel = $aboutWindow.FindName('techDetailsPanel')
	$runPSVersion = $aboutWindow.FindName('runPSVersion')
	$runDpiScale = $aboutWindow.FindName('runDpiScale')

	$btnOpenDebug.IsEnabled = $false
	$btnOpenDebug.Opacity = 0.55
	$btnOpenDebug.ToolTip = 'Under Construction'
	$btnOpenDebug.Content = 'Debug'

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

	$btnOpenDebug.Content = 'Debug'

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
		$txtStatus.Text = 'Debug dialog is under construction.'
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
# FUNCTION: Get-DialogStartFolder
# PURPOSE: Starting folder for Paste Save, Add Files and Add Folder: the selected image's
#          folder, else the last paste folder, else Pictures. A Captioned\ folder maps to
#          its parent so saving a caption copy doesn't move the working folder.
function Get-DialogStartFolder {
	$candidates = @()
	if ($lbFiles.SelectedItem) { $candidates += [IO.Path]::GetDirectoryName([string]$lbFiles.SelectedItem.FullPath) }
	if ($viewerSettings) { $candidates += [string]$viewerSettings.LastPasteFolder }

	foreach ($dir in $candidates) {
		if ([string]::IsNullOrWhiteSpace($dir)) { continue }
		if ((Split-Path -Path $dir -Leaf) -eq 'Captioned') { $dir = Split-Path -Path $dir -Parent }
		if ($dir -and (Test-Path -LiteralPath $dir -PathType Container)) { return $dir }
	}
	return [Environment]::GetFolderPath('MyPictures')
}

# =============================================================================
# PASTE SOURCE APP + NAMING
# =============================================================================
# While the viewer is inactive, a 1 s timer records the foreground app so a later
# paste can name its file after the last app the user was in (e.g. msedge).
$script:ForegroundTrackerReady = $false
$script:ForegroundTrackerFailed = $false
$script:LastExternalApp = ''

# FUNCTION: Initialize-ForegroundTracker
# PURPOSE: Compile the small user32 interop class once (lazily, on first use).
# RETURNS: [bool] $true when the interop class is available
function Initialize-ForegroundTracker {
	if ($script:ForegroundTrackerReady) { return $true }
	if ($script:ForegroundTrackerFailed) { return $false }
	try {
		# The type survives re-running the script in the same PowerShell session.
		if (-not ('WpfJpegViewer.Win32Focus' -as [type])) {
			Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
namespace WpfJpegViewer {
	public static class Win32Focus {
		[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
		[DllImport("user32.dll")] public static extern IntPtr GetClipboardOwner();
		[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
		[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr hWnd, StringBuilder className, int maxCount);
		[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int maxCount);
	}
}
'@
		}
		$script:ForegroundTrackerReady = $true
	} catch {
		$script:ForegroundTrackerFailed = $true
		Write-Host "Paste source app detection unavailable: $($_.Exception.Message)" -ForegroundColor Yellow
	}
	return [bool]$script:ForegroundTrackerReady
}

# FUNCTION: Get-ProcessNameForWindow
# PURPOSE: Name of the app owning a window, sanitized for file names.
# RETURNS: [string] e.g. 'msedge'; '' for no window, this viewer, or shell surfaces
#          (taskbar, desktop, Alt+Tab, Start/Search)
function Get-ProcessNameForWindow {
	param([IntPtr]$Hwnd)

	if ($Hwnd -eq [IntPtr]::Zero) { return '' }
	[uint32]$ownerPid = 0
	[void][WpfJpegViewer.Win32Focus]::GetWindowThreadProcessId($Hwnd, [ref]$ownerPid)
	if ($ownerPid -eq 0 -or $ownerPid -eq $PID) { return '' }

	$proc = Get-Process -Id $ownerPid -ErrorAction SilentlyContinue
	if (-not $proc) { return '' }
	$name = [string]$proc.ProcessName
	if ($name -in @('ShellExperienceHost', 'StartMenuExperienceHost', 'SearchHost', 'SearchApp', 'TextInputHost', 'LockApp')) { return '' }

	if ($name -eq 'explorer') {
		$cls = New-Object System.Text.StringBuilder 256
		[void][WpfJpegViewer.Win32Focus]::GetClassName($Hwnd, $cls, $cls.Capacity)
		if ($cls.ToString() -in @('Shell_TrayWnd', 'Shell_SecondaryTrayWnd', 'Progman', 'WorkerW', 'MultitaskingViewFrame', 'XamlExplorerHostIslandWindow', 'ForegroundStaging', 'TaskListThumbnailWnd')) { return '' }
	} elseif ($name -eq 'ApplicationFrameHost') {
		# Store apps run inside a frame host; its title ends with the app name.
		$title = New-Object System.Text.StringBuilder 256
		[void][WpfJpegViewer.Win32Focus]::GetWindowText($Hwnd, $title, $title.Capacity)
		$lastPart = @($title.ToString() -split '\s+-\s+') | Select-Object -Last 1
		if ($lastPart) { $name = $lastPart }
	}

	$clean = $name -replace '[^A-Za-z0-9]', ''
	if ($clean.Length -gt 24) { $clean = $clean.Substring(0, 24) }
	return $clean
}

# FUNCTION: Update-LastExternalApp
# PURPOSE: Timer tick while the viewer is inactive: remember the foreground app.
function Update-LastExternalApp {
	if (-not $script:ForegroundTrackerReady) { return }
	try {
		$appName = Get-ProcessNameForWindow -Hwnd ([WpfJpegViewer.Win32Focus]::GetForegroundWindow())
		if ($appName) { $script:LastExternalApp = $appName }
	} catch {
		# Best-effort polling; a process exiting mid-lookup is not worth reporting.
	}
}

# FUNCTION: Get-PasteSourceAppName
# PURPOSE: App to credit for a pasted image: last app used before returning to the
#          viewer, else the clipboard owner, else 'Unknown'.
function Get-PasteSourceAppName {
	if ($script:LastExternalApp) { return $script:LastExternalApp }
	if (Initialize-ForegroundTracker) {
		try {
			$owner = Get-ProcessNameForWindow -Hwnd ([WpfJpegViewer.Win32Focus]::GetClipboardOwner())
			if ($owner) { return $owner }
		} catch {
			Write-Host "Clipboard owner lookup failed: $($_.Exception.Message)" -ForegroundColor Yellow
		}
	}
	return 'Unknown'
}

# FUNCTION: Get-TimeZoneAbbreviation
# PURPOSE: Initials of the local zone name in effect at $When (EST/EDT, CST, ...).
function Get-TimeZoneAbbreviation {
	param([datetime]$When)

	$tz = [TimeZoneInfo]::Local
	if ($tz.Id -eq 'UTC') { return 'UTC' }
	$tzName = if ($tz.IsDaylightSavingTime($When)) { $tz.DaylightName } else { $tz.StandardName }
	$abbr = (@($tzName -split '\s+' | Where-Object { $_ } | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() }) -join '') -replace '[^A-Z]', ''
	if (-not $abbr) { return 'LT' }
	return $abbr
}

# FUNCTION: New-PasteImageFileName
# RETURNS: PasteImage_<App>_<W>x<H>_<dpi>dpi_<ddd>_<yyyy-MM-dd_HHmmss>_<TZ>.jpg
function New-PasteImageFileName {
	param(
		[string]$AppName,
		[int]$Width,
		[int]$Height,
		[int]$Dpi,
		[datetime]$When
	)

	$inv = [Globalization.CultureInfo]::InvariantCulture
	$app = $AppName -replace '[^A-Za-z0-9]', ''
	if (-not $app) { $app = 'Unknown' }
	return ('PasteImage_{0}_{1}x{2}_{3}dpi_{4}_{5}_{6}.jpg' -f $app, $Width, $Height, $Dpi, $When.ToString('ddd', $inv), $When.ToString('yyyy-MM-dd_HHmmss', $inv), (Get-TimeZoneAbbreviation -When $When))
}

# FUNCTION: New-PasteImageComment
# RETURNS: "<file> | <W> x <H> px | <dpi> DPI | <Day> <yyyy-MM-dd HH:mm:ss> <zone name> (UTC+hh:mm)"
# NOTE:    Get-CaptionSuggestion recognizes this line by its "<file>.jpg | W x H px |" start.
function New-PasteImageComment {
	param(
		[string]$FileName,
		[int]$Width,
		[int]$Height,
		[int]$Dpi,
		[datetime]$When
	)

	$inv = [Globalization.CultureInfo]::InvariantCulture
	$tz = [TimeZoneInfo]::Local
	$tzName = if ($tz.IsDaylightSavingTime($When)) { $tz.DaylightName } else { $tz.StandardName }
	$offset = $tz.GetUtcOffset($When)
	$sign = if ($offset -lt [TimeSpan]::Zero) { '-' } else { '+' }
	$offsetText = $sign + $offset.Duration().ToString('hh\:mm', $inv)
	return ('{0} | {1} x {2} px | {3} DPI | {4} {5} {6} (UTC{7})' -f $FileName, $Width, $Height, $Dpi, $When.ToString('dddd', $inv), $When.ToString('yyyy-MM-dd HH:mm:ss', $inv), $tzName, $offsetText)
}

function Show-PasteImageDialog {
	param([System.Windows.Window]$Owner)

	[xml]$pasteXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
		xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
		Title="Paste JPEG From Clipboard"
		Width="660"
		Height="620"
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
				<TextBlock DockPanel.Dock="Left" Text="File name" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,8,0"/>
				<TextBox Name="txtPasteFileName" FontSize="13" Padding="2" Background="#FCFCFD" BorderBrush="#D7DDE6" BorderThickness="1" VerticalContentAlignment="Center" ToolTip="Suggested name: PasteImage_app_WxH_dpi_day_date_time_zone.jpg. Edit freely; the Save dialog opens with this name."/>
			</DockPanel>
		</Border>

		<Border Grid.Row="3" Background="#FFFFFF" BorderBrush="#D7DDE6" BorderThickness="1" CornerRadius="6" Padding="8" Margin="0,0,0,8">
			<DockPanel>
				<TextBlock DockPanel.Dock="Top" Text="JPEG Comment" FontWeight="Bold" Margin="0,0,0,6"/>
				<TextBox Name="txtPasteComment" TextWrapping="Wrap" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" Height="96" Background="#FCFCFD" BorderBrush="#D7DDE6" BorderThickness="1" FontSize="14"/>
			</DockPanel>
		</Border>

		<StackPanel Grid.Row="4" Orientation="Horizontal" HorizontalAlignment="Right">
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
	$txtPasteFileName = $pasteWindow.FindName('txtPasteFileName')
	$txtPasteComment = $pasteWindow.FindName('txtPasteComment')
	$btnSavePastedJpeg = $pasteWindow.FindName('btnSavePastedJpeg')
	$btnCancelPaste = $pasteWindow.FindName('btnCancelPaste')

	# Handlers run in child scopes, so shared state lives in a hashtable (mutating its
	# entries is visible to every handler; plain variable assignment would not be).
	$pasteState = @{ When = $null; App = ''; Width = 0; Height = 0; Dpi = 96; AutoComment = ''; Syncing = $false }

	$buildPasteComment = {
		param([string]$FileName)
		New-PasteImageComment -FileName $FileName -Width $pasteState.Width -Height $pasteState.Height -Dpi $pasteState.Dpi -When $pasteState.When
	}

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

			$clipBmp = [System.Windows.Clipboard]::GetImage()
			if (-not $clipBmp) {
				throw 'Clipboard image retrieval returned no bitmap.'
			}

			$imgPastePreview.Source = $clipBmp
			$clipDpi = [int][Math]::Round([double]$clipBmp.DpiX)
			if ($clipDpi -le 0) { $clipDpi = 96 }
			$previousAuto = $pasteState.AutoComment
			$pasteState.When = Get-Date
			$pasteState.App = Get-PasteSourceAppName
			$pasteState.Width = [int]$clipBmp.PixelWidth
			$pasteState.Height = [int]$clipBmp.PixelHeight
			$pasteState.Dpi = $clipDpi

			$suggestedName = New-PasteImageFileName -AppName $pasteState.App -Width $pasteState.Width -Height $pasteState.Height -Dpi $pasteState.Dpi -When $pasteState.When
			$pasteState.AutoComment = & $buildPasteComment $suggestedName
			$pasteState.Syncing = $true
			try {
				$txtPasteFileName.Text = $suggestedName
				# Keep a comment the user typed; replace an empty or auto-generated one.
				if ([string]::IsNullOrWhiteSpace($txtPasteComment.Text) -or $txtPasteComment.Text -ceq $previousAuto) {
					$txtPasteComment.Text = $pasteState.AutoComment
				}
			} finally {
				$pasteState.Syncing = $false
			}
			$txtPasteInfo.Text = ('Clipboard image loaded: {0} x {1} px, {2} DPI, from {3}' -f $pasteState.Width, $pasteState.Height, $pasteState.Dpi, $pasteState.App)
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

	# While the comment is still the auto text, keep its file name in step with edits.
	$txtPasteFileName.Add_TextChanged({
		if ($pasteState.Syncing -or $null -eq $pasteState.When) { return }
		if ($txtPasteComment.Text -ceq $pasteState.AutoComment) {
			$pasteState.AutoComment = & $buildPasteComment ([string]$txtPasteFileName.Text).Trim()
			$txtPasteComment.Text = $pasteState.AutoComment
		}
	})

	$btnSavePastedJpeg.Add_Click({
		$bitmapToSave = $imgPastePreview.Source -as [System.Windows.Media.Imaging.BitmapSource]
		if (-not $bitmapToSave -and [System.Windows.Clipboard]::ContainsImage()) {
			& $loadClipboardImage
			$bitmapToSave = $imgPastePreview.Source -as [System.Windows.Media.Imaging.BitmapSource]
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

		$proposedName = ([string]$txtPasteFileName.Text).Trim()
		foreach ($badChar in [IO.Path]::GetInvalidFileNameChars()) { $proposedName = $proposedName.Replace([string]$badChar, '') }
		if (-not $proposedName) {
			$proposedName = New-PasteImageFileName -AppName $pasteState.App -Width $bitmapToSave.PixelWidth -Height $bitmapToSave.PixelHeight -Dpi $pasteState.Dpi -When (Get-Date)
		}
		if ($proposedName -notmatch '\.(jpg|jpeg|jfif)$') { $proposedName += '.jpg' }

		$sfd = New-Object Microsoft.Win32.SaveFileDialog
		$sfd.Filter = 'JPEG Image (*.jpg)|*.jpg|JPEG Image (*.jpeg)|*.jpeg|JFIF Image (*.jfif)|*.jfif|All Files (*.*)|*.*'
		$sfd.DefaultExt = '.jpg'
		$sfd.AddExtension = $true
		$sfd.OverwritePrompt = $true
		$sfd.InitialDirectory = Get-DialogStartFolder
		$sfd.FileName = $proposedName

		if (-not $sfd.ShowDialog($pasteWindow)) {
			return
		}

		$targetPath = [string]$sfd.FileName
		if (-not ($targetPath -match '\.(jpg|jpeg|jfif)$')) {
			$targetPath = $targetPath + '.jpg'
		}

		$commentText = [string]$txtPasteComment.Text
		if ($null -ne $pasteState.When -and $commentText -ceq $pasteState.AutoComment) {
			$commentText = & $buildPasteComment ([IO.Path]::GetFileName($targetPath))
		}

		# Single write with the comment already embedded: rewriting a just-created file
		# fails on OneDrive folders ("user-mapped section open").
		$pngStream = $null
		$gdiBmp = $null
		try {
			# Bgr24 drops clipboard alpha, as JPEG cannot store it.
			$bgr = [System.Windows.Media.Imaging.FormatConvertedBitmap]::new($bitmapToSave, [System.Windows.Media.PixelFormats]::Bgr24, $null, 0.0)
			$pngEncoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
			$pngEncoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bgr))
			$pngStream = New-Object System.IO.MemoryStream
			$pngEncoder.Save($pngStream)
			[void]$pngStream.Seek(0, [System.IO.SeekOrigin]::Begin)

			$gdiBmp = New-Object System.Drawing.Bitmap($pngStream)
			$gdiBmp.SetResolution([single]$pasteState.Dpi, [single]$pasteState.Dpi)
			if (-not [string]::IsNullOrWhiteSpace($commentText)) {
				Set-JpegCommentProperties -Image $gdiBmp -CommentText $commentText
			}

			$jpegCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
			if (-not $jpegCodec) { throw 'JPEG encoder unavailable in System.Drawing on this machine.' }
			$encParams = New-Object System.Drawing.Imaging.EncoderParameters 1
			$encParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]100)
			$gdiBmp.Save($targetPath, $jpegCodec, $encParams)

			$viewerSettings.LastPasteFolder = [IO.Path]::GetDirectoryName($targetPath)
			$pasteWindow.Tag = $targetPath
			$pasteWindow.DialogResult = $true
			$pasteWindow.Close()
		} catch {
			Write-Host "Paste save error: $($_.Exception.Message)`n$($_.ScriptStackTrace)" -ForegroundColor Red
			[System.Windows.MessageBox]::Show(
				"Failed to save JPEG: $($_.Exception.Message)",
				'Save JPEG Error',
				[System.Windows.MessageBoxButton]::OK,
				[System.Windows.MessageBoxImage]::Error
			) | Out-Null
		} finally {
			if ($gdiBmp) { $gdiBmp.Dispose() }
			if ($pngStream) { $pngStream.Dispose() }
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

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
		xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
		Title="WPF JPEG + SVG Viewer (PowerShell 5.1)"
		Width="1400"
		Height="900"
		MinWidth="1000"
		MinHeight="650"
		Background="#F3F5F8"
		WindowStartupLocation="CenterScreen"
		AllowDrop="True">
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
						<Grid Margin="0,0,6,0">
							<Button Name="btnPasteImage" Content="Paste" Width="96" ToolTip="Paste image from clipboard (Ctrl+V), add JPEG comment, then save as .jpg/.jpeg/.jfif" Style="{StaticResource GreenPastelButtonStyle}"/>
							<Border HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,-4,-4,0" IsHitTestVisible="False" Background="#FFF9C4" BorderBrush="Black" BorderThickness="1" CornerRadius="3" Padding="3,0" Visibility="{Binding Visibility, ElementName=btnPasteImage}">
								<TextBlock Text="V" FontSize="8pt" FontWeight="SemiBold" Foreground="Black"/>
							</Border>
						</Grid>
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
							<Grid Margin="0,0,6,0">
								<Button Name="btnFitWidth" Content="Fit Width" Width="90" ToolTip="Fit image width to viewer area (Ctrl+2)" Style="{StaticResource BluePastelButtonStyle}"/>
								<Border HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,-4,-4,0" IsHitTestVisible="False" Background="#FFF9C4" BorderBrush="Black" BorderThickness="1" CornerRadius="3" Padding="3,0" Visibility="{Binding Visibility, ElementName=btnFitWidth}">
									<TextBlock Text="2" FontSize="8pt" FontWeight="SemiBold" Foreground="Black"/>
								</Border>
							</Grid>
							<Button Name="btnFitHeight" Content="Fit Height" Width="90" Margin="0,0,6,0" ToolTip="Fit image height to viewer area" Style="{StaticResource BluePastelButtonStyle}"/>
							<Button Name="btnResetView" Content="R" Width="32" Margin="0,0,10,0" ToolTip="Reset view: fit image and scroll to top-left" Style="{StaticResource BluePastelButtonStyle}"/>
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
								<Border CornerRadius="8" Background="White" Padding="8" Width="260">
									<Border.Style>
										<Style TargetType="Border">
											<Setter Property="BorderBrush" Value="#D7DDE6"/>
											<Setter Property="BorderThickness" Value="1"/>
											<Style.Triggers>
												<DataTrigger Binding="{Binding RelativeSource={RelativeSource AncestorType=ListViewItem}, Path=IsSelected}" Value="True">
													<Setter Property="BorderBrush" Value="#800000"/>
													<Setter Property="BorderThickness" Value="3"/>
												</DataTrigger>
											</Style.Triggers>
										</Style>
									</Border.Style>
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
											<StackPanel Orientation="Horizontal">
												<TextBlock Text="{Binding FileType}" FontWeight="Bold" Foreground="#9A3412" Margin="0,0,6,0"/>
												<TextBlock Text="{Binding Name}" FontWeight="Bold" Foreground="#0F172A" TextWrapping="Wrap" ToolTip="{Binding FullPath}"/>
											</StackPanel>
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
											<Border Margin="0,0,4,0" CornerRadius="4" Background="#F0FDFA" Padding="4">
												<TextBlock Text="{Binding DpiDisplay, StringFormat=DPI {0}}" FontWeight="SemiBold" Foreground="#9A3412" HorizontalAlignment="Center"/>
											</Border>
											<Border Margin="0,0,4,0" CornerRadius="4" Background="#4C1D95" Padding="4" ToolTip="{Binding CaptionToolTip}">
												<Border.Style>
													<Style TargetType="Border">
														<Setter Property="Visibility" Value="Collapsed"/>
														<Style.Triggers>
															<DataTrigger Binding="{Binding HasCaption}" Value="True">
																<Setter Property="Visibility" Value="Visible"/>
															</DataTrigger>
														</Style.Triggers>
													</Style>
												</Border.Style>
												<TextBlock Text="Caption" FontWeight="Bold" Foreground="#FFFFFF" HorizontalAlignment="Center"/>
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
						<WebBrowser Name="svgViewer" Visibility="Collapsed"/>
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
									<Button Name="btnCaptionImage" Content="Caption" Width="90" Margin="0,0,6,0" IsEnabled="False" Opacity="0.55" ToolTipService.ShowOnDisabled="True" ToolTip="Select a JPEG to add a colored caption band - saves a new copy in Captioned\ (.caption.jpg)" Style="{StaticResource OrangePastelButtonStyle}"/>
									<Button Name="btnCopyImage" Content="Copy Image" Width="98" ToolTipService.ShowOnDisabled="True" ToolTip="Copy currently displayed image to clipboard" Style="{StaticResource GreenPastelButtonStyle}"/>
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
			<StatusBarItem>
				<Button Name="btnHelp" Content="?" Width="34" Margin="4,0,0,0" ToolTip="Open viewer help in browser (also opens WpfJpegViewer.Help.html)" Style="{StaticResource BluePastelButtonStyle}"/>
			</StatusBarItem>
			<StatusBarItem>
				<TextBlock Name="txtAppVersion" Margin="6,0,2,0" Foreground="#475569" FontFamily="Segoe UI, Segoe UI Emoji, Segoe UI Symbol"/>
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
				<TextBlock Name="txtStatus" Text="Ready" ToolTip="Latest action/result" Foreground="#1E3A8A"/>
			</StatusBarItem>
		</StatusBar>
	</Grid>
</Window>
"@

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
$btnCaptionImage = $window.FindName('btnCaptionImage')
$btnCopyImage = $window.FindName('btnCopyImage')
$btnHelp = $window.FindName('btnHelp')
$txtAppVersion = $window.FindName('txtAppVersion')
$appScriptFile = Get-Item -LiteralPath $PSCommandPath
$txtAppVersion.Text = ('{0} v{1} build {2} {3} {4}' -f [char]::ConvertFromUtf32(0x1F9F0), $script:AppVersion, $script:AppBuild, [char]0x00B7, $appScriptFile.LastWriteTime.ToString('yyyy-MM-dd'))
$txtAppVersion.ToolTip = $appScriptFile.Name
$btnCloseFullscreen = $window.FindName('btnCloseFullscreen')
$txtComment = $window.FindName('txtComment')
$runCurrentValue = $window.FindName('runCurrentValue')
$runFilesValue = $window.FindName('runFilesValue')
$runTotalValue = $window.FindName('runTotalValue')
$runDiskValue = $window.FindName('runDiskValue')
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

if ($svgViewer) {
	$svgViewer.Add_LoadCompleted({
		if ($script:CurrentImageKind -eq 'Svg') {
			$script:IsSvgBrowserZoomSupported = Test-SvgBrowserZoomSupport
			Update-ViewerToolbarForCurrentImage
			if (-not $script:IsSvgBrowserZoomSupported) {
				$txtZoom.Text = 'Zoom: external (Edge)'
				$txtStatus.Text = 'Embedded SVG zoom unavailable. Use Open in Edge.'
				return
			}
			Apply-FitMode
		}
	})

	$svgViewer.Add_PreviewMouseWheel({
		param($sender, $e)
		if ($script:CurrentImageKind -ne 'Svg') { return }
		if (-not $script:IsSvgBrowserZoomSupported) { return }

		if ($e.Delta -gt 0) {
			Set-Zoom -Value ($script:CurrentSvgZoom * 1.12) -Mode 'Custom'
		} else {
			Set-Zoom -Value ($script:CurrentSvgZoom / 1.12) -Mode 'Custom'
		}

		$e.Handled = $true
	})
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
$script:CurrentSvgZoom = 1.0
$script:IsSvgBrowserZoomSupported = $true
$script:ZoomMode = [string]$viewerSettings.View.ZoomMode
$script:CurrentZoom = [double]$viewerSettings.View.Zoom
$script:IsFitPending = $true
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

$tableCaptionTemplateXaml = @"
<DataTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
	<Border CornerRadius="3" Background="#4C1D95" Padding="6,1" HorizontalAlignment="Center" ToolTip="{Binding CaptionToolTip}">
		<Border.Style>
			<Style TargetType="Border">
				<Setter Property="Visibility" Value="Collapsed"/>
				<Style.Triggers>
					<DataTrigger Binding="{Binding HasCaption}" Value="True">
						<Setter Property="Visibility" Value="Visible"/>
					</DataTrigger>
				</Style.Triggers>
			</Style>
		</Border.Style>
		<TextBlock Text="Caption" FontWeight="Bold" FontSize="11" Foreground="#FFFFFF"/>
	</Border>
</DataTemplate>
"@
$tableCaptionTemplate = [Windows.Markup.XamlReader]::Parse($tableCaptionTemplateXaml)

$tableGridView = New-Object System.Windows.Controls.GridView
$tableGridView.AllowsColumnReorder = $true

$colIcon = New-Object System.Windows.Controls.GridViewColumn
$colIcon.Header = 'C'
$colIcon.Width = 30
$colIcon.CellTemplate = $tableIconTemplate
[void]$tableGridView.Columns.Add($colIcon)

$colType = New-Object System.Windows.Controls.GridViewColumn
$colType.Header = 'Type'
$colType.Width = 58
$colType.DisplayMemberBinding = New-Object System.Windows.Data.Binding('FileType')
[void]$tableGridView.Columns.Add($colType)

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

$colCaptioned = New-Object System.Windows.Controls.GridViewColumn
$colCaptioned.Header = 'Captioned'
$colCaptioned.Width = 78
$colCaptioned.CellTemplate = $tableCaptionTemplate
[void]$tableGridView.Columns.Add($colCaptioned)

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
		'Captioned' { return 'HasCaption' }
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
		return $true
	} catch {
		try {
			Start-Process -FilePath $script:CurrentSvgPath -ErrorAction Stop | Out-Null
			$txtStatus.Text = 'Opened SVG using default application (Edge fallback unavailable).'
			return $true
		} catch {
			$txtStatus.Text = "Open in Edge failed: $($_.Exception.Message)"
			return $false
		}
	}
}

function Update-ViewerToolbarForCurrentImage {
	$usingSvgFallback = ($script:CurrentImageKind -eq 'Svg' -and -not $script:IsSvgBrowserZoomSupported)
	$zoomButtonsVisible = if ($usingSvgFallback) { 'Collapsed' } else { 'Visible' }

	if ($btnCopyImage) {
		if ($script:CurrentImageKind -eq 'Svg') {
			$btnCopyImage.IsEnabled = $false
			$btnCopyImage.Opacity = 0.55
			$btnCopyImage.ToolTip = 'Under Construction: copy SVG as bitmap is not available yet'
		} else {
			$btnCopyImage.IsEnabled = $true
			$btnCopyImage.Opacity = 1.0
			$btnCopyImage.ToolTip = 'Copy currently displayed image to clipboard'
		}
	}

	if ($btnCaptionImage) {
		$hasJpeg = ($script:CurrentImageKind -eq 'Jpeg') -and ($null -ne $lbFiles.SelectedItem)
		if ($script:CurrentImageKind -eq 'Svg') {
			$btnCaptionImage.IsEnabled = $false
			$btnCaptionImage.Opacity = 0.55
			$btnCaptionImage.ToolTip = 'Caption SVG: coming in a future update'
		} elseif ($hasJpeg) {
			$btnCaptionImage.IsEnabled = $true
			$btnCaptionImage.Opacity = 1.0
			$btnCaptionImage.ToolTip = 'Add a colored caption band - saves a new copy in Captioned\ (.caption.jpg)'
		} else {
			$btnCaptionImage.IsEnabled = $false
			$btnCaptionImage.Opacity = 0.55
			$btnCaptionImage.ToolTip = 'Select a JPEG to enable the caption feature'
		}
	}

	$btnFit.Visibility = $zoomButtonsVisible
	$btnFitWidth.Visibility = $zoomButtonsVisible
	$btnFitHeight.Visibility = $zoomButtonsVisible
	$btnResetView.Visibility = $zoomButtonsVisible
	$btnZoomOut.Visibility = $zoomButtonsVisible
	$btnZoomIn.Visibility = $zoomButtonsVisible

	if ($script:IsFullscreenMode) {
		$btnToggleFullscreen.Content = 'Close Maximized'
		$btnToggleFullscreen.ToolTip = 'Close maximized mode and restore normal layout'
		return
	}

	if ($usingSvgFallback) {
		$btnToggleFullscreen.Content = 'Open in Edge'
		$btnToggleFullscreen.ToolTip = 'Open this SVG in Microsoft Edge because embedded zoom controls are unavailable'
	} else {
		$btnToggleFullscreen.Content = 'Maximize'
		$btnToggleFullscreen.ToolTip = 'Maximize image area with bottom comment panel'
	}
}

function Clamp-ImageScrollOffsets {
	if (-not $svImage) { return }

	$currentH = [double]$svImage.HorizontalOffset
	$currentV = [double]$svImage.VerticalOffset
	$maxH = [double]$svImage.ScrollableWidth
	$maxV = [double]$svImage.ScrollableHeight

	if ($maxH -lt 0) { $maxH = 0 }
	if ($maxV -lt 0) { $maxV = 0 }

	$targetH = [Math]::Min([Math]::Max($currentH, 0.0), $maxH)
	$targetV = [Math]::Min([Math]::Max($currentV, 0.0), $maxV)

	if ([Math]::Abs($targetH - $currentH) -gt 0.1) {
		$svImage.ScrollToHorizontalOffset($targetH)
	}
	if ([Math]::Abs($targetV - $currentV) -gt 0.1) {
		$svImage.ScrollToVerticalOffset($targetV)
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
		Apply-SvgBrowserZoom
		Update-DebugMetrics
		return
	}

	$script:CurrentZoom = $Value
	$script:ZoomMode = $Mode
	$scaleTransform.ScaleX = $Value
	$scaleTransform.ScaleY = $Value
	$txtZoom.Text = ('Zoom: {0:N0}%' -f ($Value * 100))

	# Update container size to enable proper scrolling for zoomed images
	# The Image with Stretch="None" renders at its pixel dimensions directly,
	# then RenderTransform scales it.
	# IMPORTANT: At zoom < 100%, keep container at least base layout size so WPF
	# does not clip right/bottom edges before render scaling is applied.
	if ($script:CurrentBitmap -and $imgContainer) {
		# BitmapImage Width/Height are DIU-aware. Fall back to pixel-to-DIU conversion when needed.
		$baseWidth = [double]$script:CurrentBitmap.Width
		$baseHeight = [double]$script:CurrentBitmap.Height
		if ($baseWidth -le 0 -or $baseHeight -le 0) {
			$pixelW = [double]$script:CurrentBitmap.PixelWidth
			$pixelH = [double]$script:CurrentBitmap.PixelHeight
			$dpiX = [double]$script:CurrentBitmap.DpiX
			$dpiY = [double]$script:CurrentBitmap.DpiY
			if ($dpiX -le 0) { $dpiX = 96.0 }
			if ($dpiY -le 0) { $dpiY = 96.0 }
			$baseWidth = $pixelW * (96.0 / $dpiX)
			$baseHeight = $pixelH * (96.0 / $dpiY)
		}

		# For zoom-in, expand container to scaled size so scroll extents match.
		# For zoom-out, do not shrink below base layout size (prevents progressive clipping).
		$layoutWidth = $baseWidth
		$layoutHeight = $baseHeight
		$scaledWidth = $baseWidth * $Value
		$scaledHeight = $baseHeight * $Value

		# Keep a small safety margin so edge pixels are not clipped by layout rounding.
		$finalWidth = [Math]::Max($layoutWidth, $scaledWidth) + 6
		$finalHeight = [Math]::Max($layoutHeight, $scaledHeight) + 6
		$imgContainer.Width = [Math]::Ceiling($finalWidth)
		$imgContainer.Height = [Math]::Ceiling($finalHeight)
	}

	$svImage.UpdateLayout()
	Clamp-ImageScrollOffsets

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

	$imgWidthDIU = [double]$script:CurrentBitmap.Width
	$imgHeightDIU = [double]$script:CurrentBitmap.Height
	if ($imgWidthDIU -le 0 -or $imgHeightDIU -le 0) {
		$imgW = [double]$script:CurrentBitmap.PixelWidth
		$imgH = [double]$script:CurrentBitmap.PixelHeight
		if ($imgW -le 0 -or $imgH -le 0) { return }
		$dpiX = [double]$script:CurrentBitmap.DpiX
		$dpiY = [double]$script:CurrentBitmap.DpiY
		if ($dpiX -le 0) { $dpiX = 96.0 }
		if ($dpiY -le 0) { $dpiY = 96.0 }
		$imgWidthDIU = $imgW * (96.0 / $dpiX)
		$imgHeightDIU = $imgH * (96.0 / $dpiY)
	}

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
	}

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
		if ($svgViewer) { $svgViewer.Visibility = 'Collapsed' }
		$svImage.Visibility = 'Visible'
		$script:CurrentSvgPath = ''
		$script:IsSvgBrowserZoomSupported = $true
		$imgViewer.Source = $null
		$script:CurrentBitmap = $null
		$dgProps.ItemsSource = $null
		$txtComment.Text = ''
		Update-PropertiesLabel
		Update-CommentLabel
		Update-ViewerToolbarForCurrentImage
		Update-Status
		return
	}

	if ($script:CurrentImageKind -eq 'Svg') {
		$script:CurrentBitmap = $null
		$imgViewer.Source = $null
		$script:CurrentSvgPath = $Path
		$script:CurrentSvgZoom = 1.0
		$script:IsSvgBrowserZoomSupported = $true
		$svImage.Visibility = 'Collapsed'
		if ($svgViewer) {
			$svgViewer.Visibility = 'Visible'
			$svgViewer.Navigate((New-Object System.Uri($Path)))
		}
		$txtZoom.Text = 'Zoom: 100%'
		Set-ImageProperties -Path $Path
		Update-ViewerToolbarForCurrentImage
		Update-Status
		return
	}

	$script:CurrentSvgPath = ''
	$script:IsSvgBrowserZoomSupported = $true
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

	# ZoomMode/CurrentZoom start from the saved View settings, so the first image
	# opens in the last session's zoom instead of always Fit.
	if ($script:ZoomMode -eq 'Custom') {
		Set-Zoom -Value $script:CurrentZoom -Mode 'Custom'
		# No fit is owed in Custom; a pending flag would let SizeChanged reset it to Fit.
		$script:IsFitPending = $false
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
		$fileType = if ([string]::IsNullOrWhiteSpace($fi.Extension)) { '(none)' } else { $fi.Extension.ToLowerInvariant() }
		$formatTag = switch ($kind) {
			'Jpeg' { 'JPEG' }
			'Svg' { 'SVG' }
			default { 'IMG' }
		}

		$key = $fi.FullName.ToLowerInvariant()
		if ($existing.ContainsKey($key)) { continue }

		$hasCaptionInName = ($fi.Name -match 'caption')
		$files.Add([pscustomobject]@{
			Name             = $fi.Name
			FileType         = $fileType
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
			HasCaption       = $hasCaptionInName
			CaptionToolTip   = if ($hasCaptionInName) { "File name contains 'caption'" } else { '' }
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
		$script:IsSvgBrowserZoomSupported = $true
		Update-ViewerToolbarForCurrentImage
		$script:OriginalCommentText = ''
		Update-Status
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
	if ($script:CurrentImageKind -eq 'Svg' -and -not $script:IsSvgBrowserZoomSupported -and -not $script:IsFullscreenMode) {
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
		Set-Zoom -Value ($script:CurrentSvgZoom / 1.20) -Mode 'Custom'
		return
	}
	Set-Zoom -Value ($script:CurrentZoom / 1.20) -Mode 'Custom'
})
$btnZoomIn.Add_Click({
	if ($script:CurrentImageKind -eq 'Svg') {
		if (-not $script:IsSvgBrowserZoomSupported) { return }
		Set-Zoom -Value ($script:CurrentSvgZoom * 1.20) -Mode 'Custom'
		return
	}
	Set-Zoom -Value ($script:CurrentZoom * 1.20) -Mode 'Custom'
})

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
	$ofd.InitialDirectory = Get-DialogStartFolder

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
	$fbd.SelectedPath = Get-DialogStartFolder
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

$script:ForegroundPollTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ForegroundPollTimer.Interval = [TimeSpan]::FromMilliseconds(1000)
$script:ForegroundPollTimer.Add_Tick({ Update-LastExternalApp })

$window.Add_Deactivated({
	if (Initialize-ForegroundTracker) {
		Update-LastExternalApp
		$script:ForegroundPollTimer.Start()
	}
})

$window.Add_Activated({
	$script:ForegroundPollTimer.Stop()
})

$window.Add_KeyDown({
	param($sender, $e)
	$ctrlOnly =([System.Windows.Input.Keyboard]::Modifiers -eq [System.Windows.Input.ModifierKeys]::Control)
	if ($ctrlOnly -and ($e.Key -eq 'D2' -or $e.Key -eq 'NumPad2')) {
		$script:ZoomMode = 'FitWidth'
		Apply-FitMode
		$e.Handled = $true
	} elseif ($ctrlOnly -and $e.Key -eq 'V') {
		# Leave Ctrl+V to editable text boxes (e.g. comment editing).
		$focused = [System.Windows.Input.Keyboard]::FocusedElement
		if (($focused -is [System.Windows.Controls.Primitives.TextBoxBase]) -and -not $focused.IsReadOnly) { return }
		if ([System.Windows.Clipboard]::ContainsImage()) {
			if ($btnPasteImage.IsEnabled) {
				$btnPasteImage.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
			}
		} else {
			$txtStatus.Text = 'Clipboard has no image to paste.'
		}
		$e.Handled = $true
	} elseif ($e.Key -eq 'Escape' -and $script:IsFullscreenMode) {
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
		Set-CommentEditMode -Enable $false
		Set-ImageProperties -Path $path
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
	if ($script:CurrentImageKind -eq 'Svg') {
		$txtStatus.Text = 'Copy Image for SVG is under construction.'
		return
	}

	if ($script:CurrentBitmap) {
		[System.Windows.Clipboard]::SetImage($script:CurrentBitmap)
		$txtStatus.Text = 'Copied image to clipboard.'
	} else {
		$txtStatus.Text = 'No image loaded; nothing copied.'
	}
})

$btnCaptionImage.Add_Click({
	if ($script:CurrentImageKind -ne 'Jpeg') {
		$txtStatus.Text = 'Caption requires a JPEG - select a JPEG file first.'
		return
	}
	$selectedItem = $lbFiles.SelectedItem
	if (-not $selectedItem) {
		$txtStatus.Text = 'No file selected.'
		return
	}
	$savedPath = Show-CaptionDialog -Owner $window
	if ($savedPath) {
		$savedLeaf = Split-Path $savedPath -Leaf
		$txtStatus.Text = "Caption saved: Captioned\$savedLeaf"
		$newFile = Get-Item -LiteralPath $savedPath -ErrorAction SilentlyContinue
		if ($newFile) {
			Add-ImageItems -FileInfos @($newFile)
			$newItem = $files | Where-Object { $_.FullPath -eq $savedPath } | Select-Object -First 1
			if ($newItem) {
				$lbFiles.SelectedItem = $newItem
				$lbFiles.ScrollIntoView($newItem)
			}
		}
	} else {
		$txtStatus.Text = 'Caption cancelled.'
	}
})

$btnHelp.Add_Click({
	$helpPath = Join-Path $PSScriptRoot 'WpfJpegViewer.Help.html'
	if (Test-Path $helpPath) {
		Start-Process -FilePath $helpPath
	} else {
		$txtStatus.Text = "Help file not found: $helpPath"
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
	} catch {
		$txtStatus.Text = "Startup (Loaded) warning: $($_.Exception.Message)"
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
	if ($script:ForegroundPollTimer) {
		$script:ForegroundPollTimer.Stop()
	}

	$selectedPath = ''
	if ($lbFiles.SelectedItem) { $selectedPath = [string]$lbFiles.SelectedItem.FullPath }
	$copyFormat = if ($cmbCopyFormat.SelectedItem) { [string]$cmbCopyFormat.SelectedItem.Content } else { 'Text' }
	$viewerSettings.View.ZoomMode = [string]$script:ZoomMode
	$viewerSettings.View.Zoom = [double]$script:CurrentZoom
	Write-ViewerSettings -Settings $viewerSettings -Window $window -CurrentFiles $files -SelectedFile $selectedPath -CopyFormat $copyFormat -DebugWindow $debugWindow -AboutWindow $null -PasteWindow $null
	if ($debugWindow -and $debugWindow.IsVisible) { $debugWindow.Hide() }
})

Update-Status

# REMOVED: Splash dialog moved to ContentRendered event to fix startup
# Show-AboutDialog -Owner $window -AutoCloseSeconds 5

$startupImagePath = $ImageFile
if (-not $startupImagePath -and $ExtraArgs -and $ExtraArgs.Count -gt 0) {
	foreach ($arg in $ExtraArgs) {
		if ([string]::IsNullOrWhiteSpace($arg)) { continue }
		if (Test-Path -LiteralPath $arg -PathType Leaf -ErrorAction SilentlyContinue) {
			$startupImagePath = $arg
			break
		}
	}
}

if ($CommandLine -or $startupImagePath) {
	if ($startupImagePath) {
		try {
			Load-FolderAndSelectFile -FilePath $startupImagePath
		} catch {
			$txtStatus.Text = "Command-line image load failed: $($_.Exception.Message)"
		}
	} else {
		$txtStatus.Text = 'Command-line mode started without image path; use Add Files or Add Folder.'
	}
} elseif ($viewerSettings.LastFiles -and $viewerSettings.LastFiles.Count -gt 0) {
	$restore = @()
	foreach ($path in $viewerSettings.LastFiles) {
		if ($path -and (Test-Path -LiteralPath $path -PathType Leaf) -and (Get-IsSupportedImagePath -Path $path)) {
			$restore += Get-Item -LiteralPath $path
		}
	}

	if ($restore.Count -gt 0) {
		Add-ImageItems -FileInfos $restore -ClearFirst
		$lbFiles.SelectedIndex = 0

		if ($viewerSettings.LastSelectedFile) {
			for ($i = 0; $i -lt $files.Count; $i++) {
				if ($files[$i].FullPath -ieq $viewerSettings.LastSelectedFile) {
					$lbFiles.SelectedIndex = $i
					break
				}
			}
		}
	}
}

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
