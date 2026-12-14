#Requires -Version 5.1

<#
.SYNOPSIS
    Jennifer's Funbench - a cartoonish, themed, non-rectangular WPF workbench with a pluggable work area.

.DESCRIPTION
    Works in Windows PowerShell 5.1 and PowerShell 7.x (Windows only). The engine is configurable:
    -Engine Auto|Desktop|Core (or the Engine value in Funbench.settings.json) relaunches the script
    in the requested engine. Launch.bat offers a menu.

    The window is borderless and transparent: a rounded body with the word JENNIFER sticking out at
    the top, drawn with nested colorful outlines. Themes: Business, Flourescent, Chillax, Friday
    (party) and Monday (sleepy). Each theme brings its own logo badge, color palette, mouse cursors
    (generated as real .cur files under .\Cursors\<Theme>\), control styles and action buttons
    (OK, Go, Stop, Analyze, Visualize and four placeholder slots).

    The center work area is supplied by PowerShell modules in .\Modules\<Name>\. A module exports:
      Get-FunbenchPlugin                 -> hashtable: Name, DisplayName, Description, Version,
                                            Settings (array of setting definitions), RebuildOnThemeChange
      New-FunbenchContent -Context $ctx  -> a WPF UIElement. Fill $ctx.Actions / $ctx.Labels to
                                            drive the shelf buttons. See README.md for the full contract.
    The initial work area is OneDrive Warrior.

    Sounds are synthesized from code (no audio files ship with the app): every theme has its own
    click, GO / STOP / OK / error / theme-switch jingles, a looping background tune and a few random
    ambient sounds. They are generated once into .\Sounds\<Theme>\*.wav (or
    %LOCALAPPDATA%\JennifersFunbench\Sounds when the folder is read-only) and regenerated when the
    recipes change. Settings: Sounds (clicks, default on), Music and Ambient (default off),
    EffectsVolume and MusicVolume (0..1). See StartTheFunHere.html for a guided tour.

.PARAMETER Engine
    Auto (run in the current engine), Desktop (Windows PowerShell 5.1) or Core (PowerShell 7.x).

.PARAMETER Theme
    Starting theme (overrides the settings file).

.PARAMETER CursorMode
    Cur (themed .cur cursors), Overlay (themed cursor image drawn over the window) or System.

.PARAMETER WorkArea
    Name of the plugin module to show first.

.PARAMETER SelfTest
    Builds the window, cycles every theme / cursor mode / plugin / view, clicks every shelf button,
    then exits with 0 (OK) or 1 (errors). Never writes the settings file.

.PARAMETER SnapshotDir
    With -SelfTest: saves a PNG of the window for every theme and work area view into this folder.

.PARAMETER Mute
    Silences all sounds for this session without changing the saved sound settings.

.NOTES
    This file is ASCII-only so Windows PowerShell 5.1 reads it correctly.
#>

[CmdletBinding()]
param(
    [ValidateSet('Auto', 'Desktop', 'Core')][string]$Engine,
    [ValidateSet('Business', 'Flourescent', 'Chillax', 'Friday', 'Monday')][string]$Theme,
    [ValidateSet('Cur', 'Overlay', 'System')][string]$CursorMode,
    [string]$WorkArea,
    [string]$SettingsPath,
    [switch]$SelfTest,
    [string]$SnapshotDir,
    [switch]$Mute,
    [switch]$NoRelaunch
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off

$script:Root = $PSScriptRoot
$script:SettingsPathGiven = [bool]$SettingsPath
if (-not $SettingsPath) { $SettingsPath = Join-Path $script:Root 'Funbench.settings.json' }
$script:SettingsPath = $SettingsPath
$script:SelfTestMode = [bool]$SelfTest
$script:Errors = New-Object System.Collections.Generic.List[string]

#region Settings -------------------------------------------------------------------------------

function ConvertTo-FunHashtable {
    param($InputObject)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}
        foreach ($k in $InputObject.Keys) { $h[$k] = ConvertTo-FunHashtable $InputObject[$k] }
        return $h
    }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $InputObject.PSObject.Properties) { $h[$p.Name] = ConvertTo-FunHashtable $p.Value }
        return $h
    }
    if ($InputObject -is [System.Array]) { return , @($InputObject | ForEach-Object { ConvertTo-FunHashtable $_ }) }
    return $InputObject
}

function Get-DefaultSettings {
    [ordered]@{
        Theme      = 'Chillax'
        Engine     = 'Auto'
        CursorMode = 'Cur'
        CursorSize = 32
        Effects    = $true
        ScreenTips = $true
        Sounds        = $true
        Music         = $false
        Ambient       = $false
        EffectsVolume = 0.6
        MusicVolume   = 0.35
        WorkArea   = 'OneDriveWarrior'
        Plugins    = [ordered]@{}
        Window     = [ordered]@{ Left = $null; Top = $null; Width = 1180; Height = 800 }
    }
}

function Read-FunSettings {
    $s = Get-DefaultSettings
    if (Test-Path -LiteralPath $script:SettingsPath) {
        try {
            $loaded = ConvertTo-FunHashtable (Get-Content -LiteralPath $script:SettingsPath -Raw | ConvertFrom-Json)
            foreach ($k in $loaded.Keys) { $s[$k] = $loaded[$k] }
            if (-not ($s.Plugins -is [System.Collections.IDictionary])) { $s.Plugins = [ordered]@{} }
            if (-not ($s.Window -is [System.Collections.IDictionary])) { $s.Window = (Get-DefaultSettings).Window }
        } catch {
            Write-Warning "Settings file unreadable, using defaults: $($_.Exception.Message)"
        }
    }
    return $s
}

function Save-FunSettings {
    if ($script:SelfTestMode) { return }
    try {
        $script:Settings | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8
    } catch {
        Write-FunLog "Could not save settings: $($_.Exception.Message)" 'Warn'
    }
}

$script:Settings = Read-FunSettings
if ($Theme) { $script:Settings.Theme = $Theme }
if ($CursorMode) { $script:Settings.CursorMode = $CursorMode }
if ($WorkArea) { $script:Settings.WorkArea = $WorkArea }

#endregion

#region Engine selection / relaunch -------------------------------------------------------------

function Get-EngineExe {
    param([string]$Want)
    switch ($Want) {
        'Desktop' { return (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') }
        'Core' {
            $c = Get-Command pwsh.exe -ErrorAction SilentlyContinue
            if ($c) { return $c.Source }
            $p = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
            if (Test-Path $p) { return $p }
            return $null
        }
        default { return [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName }
    }
}

function Start-FunbenchProcess {
    param([string]$Want, [switch]$Wait, [string[]]$Extra)
    $exe = Get-EngineExe $Want
    if (-not $exe) { return $null }
    $argList = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath), '-NoRelaunch')
    $argList += $Extra
    $sp = @{ FilePath = $exe; ArgumentList = ($argList -join ' '); PassThru = $true }
    if ($Wait) { $sp.Wait = $true; $sp.NoNewWindow = $true } else { $sp.WindowStyle = 'Hidden' }
    return Start-Process @sp
}

function Get-ForwardArgs {
    $fa = @()
    if ($script:SelfTestMode) { $fa += '-SelfTest' }
    if ($Theme) { $fa += @('-Theme', $Theme) }
    if ($CursorMode) { $fa += @('-CursorMode', $CursorMode) }
    if ($WorkArea) { $fa += @('-WorkArea', ('"{0}"' -f $WorkArea)) }
    if ($script:SettingsPathGiven) { $fa += @('-SettingsPath', ('"{0}"' -f $script:SettingsPath)) }
    if ($SnapshotDir) { $fa += @('-SnapshotDir', ('"{0}"' -f $SnapshotDir)) }
    if ($Mute) { $fa += '-Mute' }
    return $fa
}

$wantEngine = if ($Engine) { $Engine } else { [string]$script:Settings.Engine }
if (-not $wantEngine) { $wantEngine = 'Auto' }
$isCore = $PSVersionTable.PSEdition -eq 'Core'
$needEngine = ($wantEngine -eq 'Desktop' -and $isCore) -or ($wantEngine -eq 'Core' -and -not $isCore)
$isSta = [System.Threading.Thread]::CurrentThread.GetApartmentState() -eq 'STA'
if (-not $NoRelaunch -and ($needEngine -or -not $isSta)) {
    $target = if ($needEngine) { $wantEngine } else { 'Auto' }
    $p = Start-FunbenchProcess -Want $target -Wait:$script:SelfTestMode -Extra (Get-ForwardArgs)
    if ($p) {
        if ($script:SelfTestMode) { exit $p.ExitCode }
        exit 0
    }
    Write-Warning "Engine '$wantEngine' not found; continuing in $($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)."
}

#endregion

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

#region Small helpers ---------------------------------------------------------------------------

function ConvertTo-FunColor([string]$Hex) { [System.Windows.Media.ColorConverter]::ConvertFromString($Hex) }

function New-FunBrush([string]$Hex) { New-Object System.Windows.Media.SolidColorBrush (ConvertTo-FunColor $Hex) }

function Get-FunShade {
    # Amount > 0 lightens toward white, < 0 darkens toward black.
    param([string]$Hex, [double]$Amount)
    $c = ConvertTo-FunColor $Hex
    $f = {
        param($v)
        if ($Amount -ge 0) { [byte][Math]::Round($v + (255 - $v) * $Amount) } else { [byte][Math]::Round($v * (1 + $Amount)) }
    }
    [System.Windows.Media.Color]::FromArgb($c.A, (& $f $c.R), (& $f $c.G), (& $f $c.B))
}

function New-FunGradient {
    param([string[]]$Colors, [double]$Angle = 90)
    $g = New-Object System.Windows.Media.LinearGradientBrush
    $g.StartPoint = New-Object System.Windows.Point 0, 0
    if ($Angle -eq 90) { $g.EndPoint = New-Object System.Windows.Point 0, 1 } else { $g.EndPoint = New-Object System.Windows.Point 1, 1 }
    for ($i = 0; $i -lt $Colors.Count; $i++) {
        $off = if ($Colors.Count -le 1) { 0 } else { $i / ($Colors.Count - 1) }
        $g.GradientStops.Add((New-Object System.Windows.Media.GradientStop (ConvertTo-FunColor $Colors[$i]), $off))
    }
    return $g
}

function Invoke-DoEvents {
    $script:DoEventsFrame = New-Object System.Windows.Threading.DispatcherFrame
    $null = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
        [System.Windows.Threading.DispatcherPriority]::Background,
        [Action] { $script:DoEventsFrame.Continue = $false })
    [System.Windows.Threading.Dispatcher]::PushFrame($script:DoEventsFrame)
}

function Write-FunLog {
    param([string]$Message, [ValidateSet('Info', 'Warn', 'Error')][string]$Level = 'Info')
    $line = '{0} {1,-5} {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level.ToUpper(), $Message
    if ($Level -eq 'Error') {
        $script:Errors.Add($Message)
        if ($script:SoundOk) { Invoke-FunSound 'error' }
    }
    if ($script:SelfTestMode) {
        $color = switch ($Level) { 'Error' { 'Red' } 'Warn' { 'Yellow' } default { 'Gray' } }
        Write-Host $line -ForegroundColor $color
    }
    if ($script:ui -and $script:ui.LogBox) {
        $script:ui.LogBox.AppendText($line + [Environment]::NewLine)
        $script:ui.LogBox.ScrollToEnd()
    }
}

function Set-FunStatus([string]$Message) {
    if ($script:ui -and $script:ui.StatusText) { $script:ui.StatusText.Text = $Message }
}

#endregion

#region Themes ----------------------------------------------------------------------------------
# Outlines are listed outer -> inner. Tilts / Lifts are per letter of J-E-N-N-I-F-E-R.

$script:Emblems = @{
    Briefcase = 'M 8,6 L 8,3.5 L 16,3.5 L 16,6 M 2.5,6.5 L 21.5,6.5 L 21.5,20 L 2.5,20 Z M 2.5,12 L 21.5,12 M 10.5,11 L 13.5,11 L 13.5,13.5 L 10.5,13.5 Z'
    Bolt      = 'M 14,1 L 4,14 L 11,14 L 9,23 L 20,9.5 L 13,9.5 Z'
    Sun       = 'M 12,7 A 5,5 0 1 1 11.99,7 Z M 12,0.5 L 12,3.5 M 12,20.5 L 12,23.5 M 0.5,12 L 3.5,12 M 20.5,12 L 23.5,12 M 3.8,3.8 L 6,6 M 18,18 L 20.2,20.2 M 3.8,20.2 L 6,18 M 18,6 L 20.2,3.8'
    Party     = 'M 2.5,21.5 L 8.5,6.5 L 17.5,15.5 Z M 12,4 L 13,0.8 M 16,8 L 20.5,4.5 M 18,12 L 23,11.5 M 15,2.5 A 1.2,1.2 0 1 1 14.99,2.5 Z M 21,8 A 1.2,1.2 0 1 1 20.99,8 Z'
    Coffee    = 'M 3.5,9 L 16.5,9 L 15,21 L 5,21 Z M 16.5,11 C 21,11 21,17 15.8,17 M 7.5,2 C 6,3.5 9,4.5 7.5,6.5 M 11.5,2 C 10,3.5 13,4.5 11.5,6.5'
}

$script:Themes = [ordered]@{
    Business    = @{
        Font = 'Segoe UI'; LogoFont = 'Segoe UI Black'; LogoWeight = 'Black'; Tagline = 'Quarterly fun, on budget.'
        BodyGradient = @('#FFFFFF', '#E7ECF3'); BodyBorder = '#1F3A5F'; Panel = '#FFFFFF'; Text = '#1B2533'; SubText = '#5B6B7F'
        Accent = '#1F3A5F'; Accent2 = '#C9A227'; Outline = '#14263F'; Shadow = '#40000000'
        ControlBg = '#FFFFFF'; ControlFg = '#1B2533'; ControlBorder = '#9AA9BF'; ButtonFg = '#FFFFFF'; Selection = '#C9D7EA'
        Ok = '#2E7D32'; Go = '#1565C0'; Stop = '#C62828'; Analyze = '#37474F'; Visualize = '#6A4C93'; Placeholder = '#E3E8EE'
        Palette = @('#1F3A5F', '#2F5D8A', '#4F86C6', '#C9A227', '#8A99AD', '#2E7D32', '#C62828', '#6A4C93')
        LetterFills = @('#1F3A5F', '#2F5D8A'); Outlines = @('#14263F', '#FFFFFF', '#C9A227'); OutlineWidth = 5
        Tilts = @(0, 0, 0, 0, 0, 0, 0, 0); Lifts = @(0, 0, 0, 0, 0, 0, 0, 0)
        BodyRadius = 22; BtnRadius = 6; OutlineThickness = 2
        CursorFill = '#1F3A5F'; CursorOutline = '#FFFFFF'; CursorAccent = '#C9A227'; CursorFlair = 'none'
        Emblem = 'Briefcase'; EmblemFill = '#1F3A5F'; EmblemStroke = '#FFFFFF'; BadgeTilt = 0; Effect = 'none'
        TipBack = @('#FFFFFF', '#EEF2F8'); TipBorder = '#C9A227'; TipTitle = '#1F3A5F'; TipText = '#1B2533'; TipFontSize = 15; TipRadius = 10
    }
    Flourescent = @{
        Font = 'Segoe UI Semibold'; LogoFont = 'Arial Black'; LogoWeight = 'Black'; Tagline = 'Maximum glow. Minimum chill.'
        BodyGradient = @('#1C1830', '#0B0A12'); BodyBorder = '#FF2BD6'; Panel = '#1F1C2E'; Text = '#F4F4F8'; SubText = '#B9B4D6'
        Accent = '#00F0FF'; Accent2 = '#FF2BD6'; Outline = '#05040A'; Shadow = '#AA000000'
        ControlBg = '#12101C'; ControlFg = '#39FF14'; ControlBorder = '#FF2BD6'; ButtonFg = '#0B0A12'; Selection = '#6600F0FF'
        Ok = '#39FF14'; Go = '#00F0FF'; Stop = '#FF3864'; Analyze = '#FFF01F'; Visualize = '#FF6AE6'; Placeholder = '#2E2A45'
        Palette = @('#FF2BD6', '#39FF14', '#00F0FF', '#FFF01F', '#FF6A00', '#B026FF', '#FF3864', '#F4F4F8')
        LetterFills = @('#FF2BD6', '#39FF14', '#00F0FF', '#FFF01F', '#FF6A00', '#B026FF', '#FF2BD6', '#39FF14')
        Outlines = @('#05040A', '#00F0FF', '#05040A', '#FF2BD6'); OutlineWidth = 4
        Tilts = @(-3, 2, -2, 3, -3, 2, -2, 3); Lifts = @(0, 0, 0, 0, 0, 0, 0, 0)
        BodyRadius = 34; BtnRadius = 10; OutlineThickness = 2
        CursorFill = '#0B0A12'; CursorOutline = '#39FF14'; CursorAccent = '#FF2BD6'; CursorFlair = 'glow'
        Emblem = 'Bolt'; EmblemFill = '#FFF01F'; EmblemStroke = '#0B0A12'; BadgeTilt = -10; Effect = 'glow'
        TipBack = @('#1F1A33', '#0B0A12'); TipBorder = '#00F0FF'; TipTitle = '#FF2BD6'; TipText = '#39FF14'; TipFontSize = 16; TipRadius = 14
    }
    Chillax     = @{
        Font = 'Comic Sans MS'; LogoFont = 'Comic Sans MS'; LogoWeight = 'Bold'; Tagline = 'No rush. Seriously.'
        BodyGradient = @('#E3F6F2', '#F5EEFB'); BodyBorder = '#7FB8B0'; Panel = '#FFFDF8'; Text = '#3E4C5E'; SubText = '#7A8797'
        Accent = '#4FB3A8'; Accent2 = '#B8A9E3'; Outline = '#4E8F88'; Shadow = '#26000000'
        ControlBg = '#FFFFFF'; ControlFg = '#3E4C5E'; ControlBorder = '#BFE3DE'; ButtonFg = '#FFFFFF'; Selection = '#D6F0EC'
        Ok = '#6CC08E'; Go = '#4FB3A8'; Stop = '#EE8F7E'; Analyze = '#8FA6DE'; Visualize = '#BE98DE'; Placeholder = '#F6EAD2'
        Palette = @('#7FD1C7', '#B8A9E3', '#F7B7A3', '#F3D9A4', '#9AD0EC', '#C5E3A5', '#F2A7C3', '#4FB3A8')
        LetterFills = @('#7FD1C7', '#B8A9E3', '#F7B7A3', '#F3D9A4', '#9AD0EC', '#C5E3A5', '#F2A7C3', '#7FD1C7')
        Outlines = @('#4E8F88', '#FFFFFF', '#BFE3DE'); OutlineWidth = 5
        Tilts = @(-5, 3, -4, 5, -3, 4, -5, 3); Lifts = @(0, -5, -8, -5, 0, 5, 8, 5)
        BodyRadius = 44; BtnRadius = 16; OutlineThickness = 2
        CursorFill = '#7FD1C7'; CursorOutline = '#3E4C5E'; CursorAccent = '#F7B7A3'; CursorFlair = 'sparkle'
        Emblem = 'Sun'; EmblemFill = '#F3D9A4'; EmblemStroke = '#E39A5B'; BadgeTilt = 8; Effect = 'bubbles'
        TipBack = @('#FFFDF5', '#EAF7F4'); TipBorder = '#B8A9E3'; TipTitle = '#4FB3A8'; TipText = '#3E4C5E'; TipFontSize = 16; TipRadius = 20
    }
    Friday      = @{
        Font = 'Comic Sans MS'; LogoFont = 'Arial Black'; LogoWeight = 'Black'; Tagline = 'It is FRIDAY! Party mode engaged.'
        BodyGradient = @('#3A0CA3', '#7209B7', '#F72585'); BodyBorder = '#FFD60A'; Panel = '#CC240046'; Text = '#FFFFFF'; SubText = '#FFD6F5'
        Accent = '#FFD60A'; Accent2 = '#4CC9F0'; Outline = '#1B0033'; Shadow = '#66000000'
        ControlBg = '#3C096C'; ControlFg = '#FFFFFF'; ControlBorder = '#4CC9F0'; ButtonFg = '#1B0033'; Selection = '#88F72585'
        Ok = '#80FFDB'; Go = '#4CC9F0'; Stop = '#FF4D6D'; Analyze = '#FFD60A'; Visualize = '#FF8FD8'; Placeholder = '#B5179E'
        Palette = @('#FF4D6D', '#FF9F1C', '#FFD60A', '#80FFDB', '#4CC9F0', '#7B2CBF', '#F72585', '#FFFFFF')
        LetterFills = @('#FF4D6D', '#FF9F1C', '#FFD60A', '#80FFDB', '#4CC9F0', '#9D4EDD', '#F72585', '#FF4D6D')
        Outlines = @('#1B0033', '#FFFFFF', '#F72585', '#FFD60A'); OutlineWidth = 4
        Tilts = @(-10, 8, -6, 12, -8, 10, -12, 6); Lifts = @(-6, 6, -8, 4, -4, 8, -10, 4)
        BodyRadius = 48; BtnRadius = 18; OutlineThickness = 3
        CursorFill = '#FFD60A'; CursorOutline = '#1B0033'; CursorAccent = '#F72585'; CursorFlair = 'rainbow'
        Emblem = 'Party'; EmblemFill = '#FFD60A'; EmblemStroke = '#1B0033'; BadgeTilt = -14; Effect = 'party'
        TipBack = @('#7209B7', '#3A0CA3'); TipBorder = '#FFD60A'; TipTitle = '#FFD60A'; TipText = '#FFFFFF'; TipFontSize = 16; TipRadius = 22
    }
    Monday      = @{
        Font = 'Segoe UI'; LogoFont = 'Georgia'; LogoWeight = 'Bold'; Tagline = 'Is it Friday yet? ...no.'
        BodyGradient = @('#DCD9D2', '#C8C5BE'); BodyBorder = '#9A968E'; Panel = '#E6E3DC'; Text = '#5E5E5E'; SubText = '#8E8B85'
        Accent = '#8C9AA6'; Accent2 = '#B3A99A'; Outline = '#6E6B66'; Shadow = '#22000000'
        ControlBg = '#EEECE7'; ControlFg = '#5E5E5E'; ControlBorder = '#B9B5AD'; ButtonFg = '#F4F2EE'; Selection = '#D5D1C8'
        Ok = '#8FA38F'; Go = '#8C9AA6'; Stop = '#A88A87'; Analyze = '#9A958C'; Visualize = '#A59AAE'; Placeholder = '#D9D5CC'
        Palette = @('#A7A39B', '#9AA3AB', '#B0A898', '#8C9AA6', '#C9C5BC', '#7D7A74', '#B8B2A6', '#E0DDD6')
        LetterFills = @('#A7A39B', '#9AA3AB', '#B0A898')
        Outlines = @('#6E6B66', '#E8E5DF', '#A7A39B'); OutlineWidth = 4
        Tilts = @(8, -5, 12, -3, 15, 4, -8, 18); Lifts = @(0, 6, 2, 10, 4, 12, 8, 16)
        BodyRadius = 30; BtnRadius = 8; OutlineThickness = 2
        CursorFill = '#A7A39B'; CursorOutline = '#5E5E5E'; CursorAccent = '#8C9AA6'; CursorFlair = 'zzz'
        Emblem = 'Coffee'; EmblemFill = '#B3A99A'; EmblemStroke = '#5E5E5E'; BadgeTilt = 22; Effect = 'sleepy'
        TipBack = @('#EEECE7', '#DCD9D2'); TipBorder = '#9A968E'; TipTitle = '#7D7A74'; TipText = '#5E5E5E'; TipFontSize = 15; TipRadius = 12
    }
}
foreach ($n in @($script:Themes.Keys)) { $script:Themes[$n].Name = $n }

#endregion

#region XAML ------------------------------------------------------------------------------------

function Get-ShapeButtonStyle {
    # One template, many silhouettes: shadow, face, gloss and hover highlight share the same shape.
    param([string]$Key, [string]$Shape, [string]$Setters = '')
    $part = {
        param($name, $fill, $stroke, $st, $extra)
        $Shape.Replace('%NAME%', $name).Replace('%FILL%', $fill).Replace('%STROKE%', $stroke).Replace('%ST%', $st).Replace('%EXTRA%', $extra)
    }
    $shadow = & $part 'shadow' '{DynamicResource ShadowBrush}' 'Transparent' '0' 'Margin="3,4,-3,-4"'
    $face = & $part 'faceShape' '{TemplateBinding Background}' '{TemplateBinding BorderBrush}' '{Binding BorderThickness.Left, RelativeSource={RelativeSource TemplatedParent}}' ''
    $gloss = & $part 'gloss' '{StaticResource GlossBrush}' 'Transparent' '0' 'Margin="4,3,4,3" IsHitTestVisible="False"'
    $hi = & $part 'hi' 'White' 'Transparent' '0' 'Opacity="0" IsHitTestVisible="False"'
    $keyAttr = if ($Key) { "x:Key=`"$Key`" BasedOn=`"{StaticResource {x:Type Button}}`"" } else { '' }
    @"
<Style $keyAttr TargetType="Button">
  $Setters
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="Button">
      <Grid x:Name="root" RenderTransformOrigin="0.5,0.5">
        $shadow
        <Grid x:Name="face">
          $face
          $gloss
          $hi
          <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="True"/>
        </Grid>
      </Grid>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter TargetName="hi" Property="Opacity" Value="0.25"/>
          <Setter TargetName="root" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="1.05" ScaleY="1.05"/></Setter.Value></Setter>
        </Trigger>
        <Trigger Property="IsPressed" Value="True">
          <Setter TargetName="face" Property="RenderTransform"><Setter.Value><TranslateTransform X="3" Y="4"/></Setter.Value></Setter>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False">
          <Setter TargetName="root" Property="Opacity" Value="0.38"/>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>
"@
}

$shapeRounded = '<Rectangle x:Name="%NAME%" RadiusX="{DynamicResource BtnRadiusD}" RadiusY="{DynamicResource BtnRadiusD}" Fill="%FILL%" Stroke="%STROKE%" StrokeThickness="%ST%" %EXTRA%/>'
$shapePill = '<Rectangle x:Name="%NAME%" RadiusX="21" RadiusY="21" Fill="%FILL%" Stroke="%STROKE%" StrokeThickness="%ST%" %EXTRA%/>'
$shapeCircle = '<Ellipse x:Name="%NAME%" Fill="%FILL%" Stroke="%STROKE%" StrokeThickness="%ST%" %EXTRA%/>'
$shapeOct = '<Path x:Name="%NAME%" Stretch="Fill" Data="M 30,0 L 70,0 L 100,30 L 100,70 L 70,100 L 30,100 L 0,70 L 0,30 Z" Fill="%FILL%" Stroke="%STROKE%" StrokeThickness="%ST%" StrokeLineJoin="Round" %EXTRA%/>'
$shapeBlob = '<Path x:Name="%NAME%" Stretch="Fill" Data="M 52,0 C 82,2 100,14 99,45 C 98,80 76,100 46,99 C 16,98 0,80 1,52 C 2,20 22,-2 52,0 Z" Fill="%FILL%" Stroke="%STROKE%" StrokeThickness="%ST%" %EXTRA%/>'
$shapeDash = '<Rectangle x:Name="%NAME%" RadiusX="12" RadiusY="12" StrokeDashArray="2 1.4" Fill="%FILL%" Stroke="%STROKE%" StrokeThickness="%ST%" %EXTRA%/>'

$baseSetters = @'
  <Setter Property="Foreground" Value="{DynamicResource ButtonFgBrush}"/>
  <Setter Property="Background" Value="{DynamicResource AccentBrush}"/>
  <Setter Property="BorderBrush" Value="{DynamicResource OutlineBrush}"/>
  <Setter Property="BorderThickness" Value="{DynamicResource OutlineThickness}"/>
  <Setter Property="Padding" Value="12,5"/>
  <Setter Property="Margin" Value="4"/>
  <Setter Property="MinHeight" Value="30"/>
  <Setter Property="FontWeight" Value="Bold"/>
  <Setter Property="Cursor" Value="{DynamicResource HandCursor}"/>
'@

$buttonStyles = (Get-ShapeButtonStyle -Key '' -Shape $shapeRounded -Setters $baseSetters) +
(Get-ShapeButtonStyle -Key 'PillButton' -Shape $shapePill) +
(Get-ShapeButtonStyle -Key 'CircleButton' -Shape $shapeCircle -Setters '<Setter Property="Padding" Value="2"/>') +
(Get-ShapeButtonStyle -Key 'OctButton' -Shape $shapeOct -Setters '<Setter Property="Padding" Value="2"/>') +
(Get-ShapeButtonStyle -Key 'BlobButton' -Shape $shapeBlob) +
(Get-ShapeButtonStyle -Key 'DashButton' -Shape $shapeDash -Setters '<Setter Property="Background" Value="{DynamicResource PlaceholderBrush}"/><Setter Property="Foreground" Value="{DynamicResource TextBrush}"/><Setter Property="BorderBrush" Value="{DynamicResource SubTextBrush}"/><Setter Property="Padding" Value="4,2"/>') +
(Get-ShapeButtonStyle -Key 'WinButton' -Shape $shapeCircle -Setters '<Setter Property="Width" Value="30"/><Setter Property="Height" Value="30"/><Setter Property="MinHeight" Value="0"/><Setter Property="Padding" Value="0"/><Setter Property="Margin" Value="3,0"/>')

$controlStyles = @'
<LinearGradientBrush x:Key="GlossBrush" StartPoint="0,0" EndPoint="0,1">
  <GradientStop Color="#A0FFFFFF" Offset="0"/><GradientStop Color="#30FFFFFF" Offset="0.46"/><GradientStop Color="#00FFFFFF" Offset="0.5"/>
</LinearGradientBrush>

<Style x:Key="Card" TargetType="Border">
  <Setter Property="Background" Value="{DynamicResource PanelBrush}"/>
  <Setter Property="BorderBrush" Value="{DynamicResource BodyBorderBrush}"/>
  <Setter Property="BorderThickness" Value="3"/>
  <Setter Property="CornerRadius" Value="{DynamicResource CardRadius}"/>
  <Setter Property="Padding" Value="10"/>
</Style>
<Style x:Key="Tile" TargetType="Border">
  <Setter Property="Background" Value="{DynamicResource ControlBgBrush}"/>
  <Setter Property="BorderBrush" Value="{DynamicResource ControlBorderBrush}"/>
  <Setter Property="BorderThickness" Value="2"/>
  <Setter Property="CornerRadius" Value="{DynamicResource BtnRadius}"/>
  <Setter Property="Padding" Value="8,6"/>
  <Setter Property="Margin" Value="4"/>
</Style>
<Style x:Key="Section" TargetType="TextBlock">
  <Setter Property="FontSize" Value="15"/>
  <Setter Property="FontWeight" Value="Bold"/>
  <Setter Property="Foreground" Value="{DynamicResource AccentBrush}"/>
  <Setter Property="Margin" Value="2,2,2,4"/>
</Style>
<Style x:Key="SubText" TargetType="TextBlock">
  <Setter Property="Foreground" Value="{DynamicResource SubTextBrush}"/>
  <Setter Property="FontSize" Value="12"/>
  <Setter Property="TextWrapping" Value="Wrap"/>
</Style>
<Style x:Key="BigNumber" TargetType="TextBlock">
  <Setter Property="FontSize" Value="22"/>
  <Setter Property="FontWeight" Value="Black"/>
  <Setter Property="Foreground" Value="{DynamicResource ControlFgBrush}"/>
</Style>

<Style TargetType="TextBox">
  <Setter Property="Foreground" Value="{DynamicResource ControlFgBrush}"/>
  <Setter Property="Background" Value="{DynamicResource ControlBgBrush}"/>
  <Setter Property="BorderBrush" Value="{DynamicResource ControlBorderBrush}"/>
  <Setter Property="CaretBrush" Value="{DynamicResource AccentBrush}"/>
  <Setter Property="SelectionBrush" Value="{DynamicResource AccentBrush}"/>
  <Setter Property="BorderThickness" Value="2"/>
  <Setter Property="Padding" Value="5,3"/>
  <Setter Property="Margin" Value="4"/>
  <Setter Property="VerticalContentAlignment" Value="Center"/>
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="TextBox">
      <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="{DynamicResource BtnRadius}">
        <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="BorderBrush" Value="{DynamicResource Accent2Brush}"/></Trigger>
        <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/></Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter TargetName="bd" Property="Opacity" Value="0.45"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>

<Style TargetType="ComboBoxItem">
  <Setter Property="Foreground" Value="{DynamicResource ControlFgBrush}"/>
  <Setter Property="Cursor" Value="{DynamicResource HandCursor}"/>
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="ComboBoxItem">
      <Border x:Name="bd" Padding="8,4" Margin="2,1" CornerRadius="6" Background="Transparent">
        <ContentPresenter/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsSelected" Value="True"><Setter Property="FontWeight" Value="Bold"/></Trigger>
        <Trigger Property="IsHighlighted" Value="True">
          <Setter TargetName="bd" Property="Background" Value="{DynamicResource AccentBrush}"/>
          <Setter Property="Foreground" Value="{DynamicResource ButtonFgBrush}"/>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>

<Style TargetType="ComboBox">
  <Setter Property="Foreground" Value="{DynamicResource ControlFgBrush}"/>
  <Setter Property="Background" Value="{DynamicResource ControlBgBrush}"/>
  <Setter Property="BorderBrush" Value="{DynamicResource ControlBorderBrush}"/>
  <Setter Property="Margin" Value="4"/>
  <Setter Property="MinHeight" Value="30"/>
  <Setter Property="Cursor" Value="{DynamicResource HandCursor}"/>
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="ComboBox">
      <Grid>
        <ToggleButton x:Name="tb" Focusable="False" ClickMode="Press" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                      IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
          <ToggleButton.Template>
            <ControlTemplate TargetType="ToggleButton">
              <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="2" CornerRadius="{DynamicResource BtnRadius}">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="30"/></Grid.ColumnDefinitions>
                  <Ellipse Grid.Column="1" Width="22" Height="22" Fill="{DynamicResource AccentBrush}" Stroke="{DynamicResource OutlineBrush}" StrokeThickness="1.5"/>
                  <Path Grid.Column="1" Data="M 0,0 L 5,6 L 10,0 Z" Fill="{DynamicResource ButtonFgBrush}" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,2,0,0"/>
                </Grid>
              </Border>
              <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/></Trigger>
              </ControlTemplate.Triggers>
            </ControlTemplate>
          </ToggleButton.Template>
        </ToggleButton>
        <ContentPresenter IsHitTestVisible="False" Margin="10,3,34,3" VerticalAlignment="Center"
                          Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}" ContentTemplateSelector="{TemplateBinding ItemTemplateSelector}"/>
        <Popup x:Name="PART_Popup" IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False" PopupAnimation="Slide">
          <Border Background="{DynamicResource ControlBgBrush}" BorderBrush="{DynamicResource AccentBrush}" BorderThickness="2" CornerRadius="8" Margin="0,3,0,0" Padding="2"
                  MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}" MaxHeight="{TemplateBinding MaxDropDownHeight}">
            <ScrollViewer VerticalScrollBarVisibility="Auto"><ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/></ScrollViewer>
          </Border>
        </Popup>
      </Grid>
      <ControlTemplate.Triggers>
        <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>

<Style TargetType="CheckBox">
  <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
  <Setter Property="Margin" Value="4"/>
  <Setter Property="Cursor" Value="{DynamicResource HandCursor}"/>
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="CheckBox">
      <StackPanel Orientation="Horizontal" Background="Transparent">
        <Border x:Name="box" Width="22" Height="22" CornerRadius="7" BorderThickness="2" BorderBrush="{DynamicResource ControlBorderBrush}" Background="{DynamicResource ControlBgBrush}">
          <Path x:Name="chk" Data="M 3,9 L 8,14 L 16,3" Stroke="{DynamicResource OkBrush}" StrokeThickness="3.2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed" Margin="0,0,0,0"/>
        </Border>
        <ContentPresenter Margin="7,0,0,0" VerticalAlignment="Center"/>
      </StackPanel>
      <ControlTemplate.Triggers>
        <Trigger Property="IsChecked" Value="True"><Setter TargetName="chk" Property="Visibility" Value="Visible"/><Setter TargetName="box" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/></Trigger>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="box" Property="BorderBrush" Value="{DynamicResource Accent2Brush}"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>

<Style TargetType="Slider">
  <Setter Property="Margin" Value="4,2"/>
  <Setter Property="Cursor" Value="{DynamicResource HandCursor}"/>
  <Setter Property="IsMoveToPointEnabled" Value="True"/>
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="Slider">
      <Grid Height="28" Background="Transparent">
        <Border Height="12" CornerRadius="6" BorderThickness="2" BorderBrush="{DynamicResource ControlBorderBrush}" Background="{DynamicResource ControlBgBrush}" VerticalAlignment="Center"/>
        <Track x:Name="PART_Track">
          <Track.DecreaseRepeatButton>
            <RepeatButton Command="Slider.DecreaseLarge" Focusable="False">
              <RepeatButton.Template><ControlTemplate TargetType="RepeatButton">
                <Grid Background="Transparent"><Border Height="8" Margin="2,0,-6,0" CornerRadius="4" Background="{DynamicResource AccentBrush}" VerticalAlignment="Center"/></Grid>
              </ControlTemplate></RepeatButton.Template>
            </RepeatButton>
          </Track.DecreaseRepeatButton>
          <Track.IncreaseRepeatButton>
            <RepeatButton Command="Slider.IncreaseLarge" Focusable="False">
              <RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Grid Background="Transparent"/></ControlTemplate></RepeatButton.Template>
            </RepeatButton>
          </Track.IncreaseRepeatButton>
          <Track.Thumb>
            <Thumb Width="24" Height="24">
              <Thumb.Template><ControlTemplate TargetType="Thumb">
                <Ellipse Fill="{DynamicResource Accent2Brush}" Stroke="{DynamicResource OutlineBrush}" StrokeThickness="2.5"/>
              </ControlTemplate></Thumb.Template>
            </Thumb>
          </Track.Thumb>
        </Track>
      </Grid>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>

<Style TargetType="ListView">
  <Setter Property="Background" Value="{DynamicResource ControlBgBrush}"/>
  <Setter Property="Foreground" Value="{DynamicResource ControlFgBrush}"/>
  <Setter Property="BorderBrush" Value="{DynamicResource ControlBorderBrush}"/>
  <Setter Property="BorderThickness" Value="2"/>
</Style>
<Style TargetType="ListViewItem">
  <Setter Property="Foreground" Value="{DynamicResource ControlFgBrush}"/>
</Style>
<Style TargetType="GridViewColumnHeader">
  <Setter Property="Background" Value="{DynamicResource PanelBrush}"/>
  <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
  <Setter Property="FontWeight" Value="Bold"/>
  <Setter Property="Padding" Value="6,3"/>
</Style>

<Style TargetType="TabItem">
  <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
  <Setter Property="Cursor" Value="{DynamicResource HandCursor}"/>
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="TabItem">
      <Border x:Name="bd" Margin="2,0" Padding="12,5" CornerRadius="10,10,0,0" BorderThickness="2,2,2,0" BorderBrush="{DynamicResource ControlBorderBrush}" Background="{DynamicResource ControlBgBrush}">
        <ContentPresenter ContentSource="Header"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsSelected" Value="True">
          <Setter TargetName="bd" Property="Background" Value="{DynamicResource AccentBrush}"/>
          <Setter Property="Foreground" Value="{DynamicResource ButtonFgBrush}"/>
          <Setter Property="FontWeight" Value="Bold"/>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>
<Style TargetType="TabControl">
  <Setter Property="Background" Value="Transparent"/>
  <Setter Property="BorderBrush" Value="{DynamicResource ControlBorderBrush}"/>
  <Setter Property="BorderThickness" Value="2"/>
  <Setter Property="Padding" Value="4"/>
</Style>
<Style TargetType="ToolTip">
  <Setter Property="OverridesDefaultStyle" Value="True"/>
  <Setter Property="HasDropShadow" Value="False"/>
  <Setter Property="Visibility" Value="{DynamicResource TipVisibility}"/>
  <Setter Property="FontFamily" Value="{DynamicResource ThemeFont}"/>
  <Setter Property="FontSize" Value="{DynamicResource TipFontSize}"/>
  <Setter Property="Foreground" Value="{DynamicResource TipTextBrush}"/>
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="ToolTip">
      <Border Margin="4,4,14,14" Padding="12,8,14,10" MaxWidth="400" BorderThickness="3"
              Background="{DynamicResource TipBackBrush}" BorderBrush="{DynamicResource TipBorderBrush}" CornerRadius="{DynamicResource TipRadius}">
        <Border.Effect><DropShadowEffect BlurRadius="12" ShadowDepth="4" Opacity="0.4"/></Border.Effect>
        <StackPanel>
          <StackPanel x:Name="TipHeader" Orientation="Horizontal" Margin="0,0,0,4">
            <Path Data="{DynamicResource TipEmblemGeometry}" Fill="{DynamicResource TipEmblemFill}" Stroke="{DynamicResource TipEmblemStroke}"
                  StrokeThickness="1.4" Stretch="Uniform" Width="20" Height="20" Margin="0,0,8,0" VerticalAlignment="Center"/>
            <TextBlock Text="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" FontWeight="Bold" FontSize="{DynamicResource TipFontSize}"
                       Foreground="{DynamicResource TipTitleBrush}" VerticalAlignment="Center" TextWrapping="Wrap"/>
          </StackPanel>
          <ContentPresenter>
            <ContentPresenter.Resources>
              <Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style>
            </ContentPresenter.Resources>
          </ContentPresenter>
        </StackPanel>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="Tag" Value="{x:Null}"><Setter TargetName="TipHeader" Property="Visibility" Value="Collapsed"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>
'@

$windowXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Jennifer's Funbench" Width="1180" Height="800" MinWidth="980" MinHeight="620"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen" FontSize="13"
        FontFamily="{DynamicResource ThemeFont}" Foreground="{DynamicResource TextBrush}">
  <Window.Resources>
    %STYLES%
  </Window.Resources>
  <Grid x:Name="Root">
    <Border x:Name="Body" Margin="16,80,16,16" CornerRadius="{DynamicResource BodyRadius}" Background="{DynamicResource BodyBrush}"
            BorderBrush="{DynamicResource BodyBorderBrush}" BorderThickness="5">
      <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="6" Opacity="0.45"/></Border.Effect>
      <Grid x:Name="BodyGrid">
        <Canvas x:Name="FxBack" IsHitTestVisible="False"/>
        <Grid Margin="20,8,20,10">
          <Grid.RowDefinitions>
            <RowDefinition Height="56"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

          <DockPanel Grid.Row="0" LastChildFill="False">
            <StackPanel DockPanel.Dock="Left" Orientation="Horizontal" VerticalAlignment="Center">
              <TextBlock Text="Theme" VerticalAlignment="Center" FontWeight="Bold" Margin="4,0" ToolTip="Theme|Each theme changes colors, the logo, cursors, button shapes, fonts, screen tips and effects."/>
              <ComboBox x:Name="ThemeCombo" Width="150" ToolTip="Pick a theme|Business, Flourescent, Chillax, Friday (party!) or Monday (sleepy). Applies instantly and is remembered."/>
            </StackPanel>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
              <Button x:Name="BtnMin" Style="{StaticResource WinButton}" Background="{DynamicResource Accent2Brush}" ToolTip="Minimize|Tuck Funbench into the taskbar.">
                <Path Data="M 0,6 L 10,6" Stroke="{DynamicResource ButtonFgBrush}" StrokeThickness="3" StrokeEndLineCap="Round" StrokeStartLineCap="Round"/>
              </Button>
              <Button x:Name="BtnMax" Style="{StaticResource WinButton}" Background="{DynamicResource AccentBrush}" ToolTip="Maximize / restore|Fill the screen work area, or go back. Double-clicking the logo does the same.">
                <Path Data="M 0,0 L 10,0 L 10,10 L 0,10 Z" Stroke="{DynamicResource ButtonFgBrush}" StrokeThickness="2.5" StrokeLineJoin="Round"/>
              </Button>
              <Button x:Name="BtnClose" Style="{StaticResource WinButton}" Background="{DynamicResource StopBrush}" ToolTip="Close|Save settings and window position, then exit.">
                <Path Data="M 0,0 L 10,10 M 10,0 L 0,10" Stroke="{DynamicResource ButtonFgBrush}" StrokeThickness="3" StrokeEndLineCap="Round" StrokeStartLineCap="Round"/>
              </Button>
            </StackPanel>
          </DockPanel>

          <DockPanel Grid.Row="1" Margin="0,2,0,8">
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
              <TextBlock Text="Work area" VerticalAlignment="Center" FontWeight="Bold" Margin="8,0,2,0" ToolTip="Work area|The center area is supplied by a PowerShell module from .\Modules."/>
              <ComboBox x:Name="WorkAreaCombo" Width="170" DisplayMemberPath="DisplayName" ToolTip="Work area plugin|Pick a plugin module from .\Modules. Each one fills the center area and drives the action buttons."/>
              <ComboBox x:Name="ViewCombo" Width="120" ToolTip="View|Switch between the views the current work area offers."/>
              <TextBox x:Name="FilterBox" Width="130" ToolTip="Filter|Type to narrow the lists in the work area. Disabled when the work area has nothing to filter."/>
              <Button x:Name="BtnSettings" Style="{StaticResource CircleButton}" Width="36" Height="36" MinHeight="0" Background="{DynamicResource Accent2Brush}" ToolTip="Settings|Cursor mode, effects, screen tips, PowerShell engine and work area options.">
                <Path Stretch="Uniform" Width="18" Height="18" Fill="{DynamicResource ButtonFgBrush}"
                      Data="M 10,0 L 14,0 L 14.6,3 L 17,4.2 L 19.6,2.6 L 22.4,5.4 L 20.8,8 L 22,10.4 L 25,11 L 25,15 L 22,15.6 L 20.8,18 L 22.4,20.6 L 19.6,23.4 L 17,21.8 L 14.6,23 L 14,26 L 10,26 L 9.4,23 L 7,21.8 L 4.4,23.4 L 1.6,20.6 L 3.2,18 L 2,15.6 L -1,15 L -1,11 L 2,10.4 L 3.2,8 L 1.6,5.4 L 4.4,2.6 L 7,4.2 L 9.4,3 Z M 12,8.5 A 4.5,4.5 0 1 0 12.01,8.5 Z"/>
              </Button>
            </StackPanel>
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
              <Border Style="{StaticResource Tile}" Padding="6,3" ToolTip="Palette|The colors of the current theme. Click a swatch to copy its hex code.">
                <StackPanel Orientation="Horizontal">
                  <TextBlock Text="Palette" VerticalAlignment="Center" FontWeight="Bold" Margin="2,0,6,0" Foreground="{DynamicResource ControlFgBrush}"/>
                  <StackPanel x:Name="Swatches" Orientation="Horizontal"/>
                </StackPanel>
              </Border>
              <Border Style="{StaticResource Tile}" Padding="6,3" ToolTip="Cursors|Arrow, hand and busy cursors generated for this theme. Pick the cursor mode in Settings.">
                <StackPanel Orientation="Horizontal">
                  <TextBlock Text="Cursors" VerticalAlignment="Center" FontWeight="Bold" Margin="2,0,6,0" Foreground="{DynamicResource ControlFgBrush}"/>
                  <StackPanel x:Name="CursorPreview" Orientation="Horizontal"/>
                </StackPanel>
              </Border>
            </StackPanel>
          </DockPanel>

          <Grid Grid.Row="2">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="Auto"/>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Border Grid.Column="0" Style="{StaticResource Card}" Width="180" Margin="0,0,10,0">
              <ScrollViewer VerticalScrollBarVisibility="Auto">
                <StackPanel>
                  <TextBlock Text="Actions" Style="{StaticResource Section}" ToolTip="Actions|Main buttons. The work area decides what each one does and what it is called."/>
                  <Button x:Name="BtnOk" Tag="OK" Style="{StaticResource PillButton}" Background="{DynamicResource OkBrush}" Height="44">
                    <StackPanel Orientation="Horizontal">
                      <Path Data="M 2,9 L 7,14 L 16,3" Stroke="{DynamicResource ButtonFgBrush}" StrokeThickness="3.4" StrokeLineJoin="Round" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Margin="0,0,7,0" VerticalAlignment="Center"/>
                      <TextBlock x:Name="LblOk" Text="OK" VerticalAlignment="Center" FontSize="15"/>
                    </StackPanel>
                  </Button>
                  <UniformGrid Columns="2">
                    <Button x:Name="BtnGo" Tag="Go" Style="{StaticResource CircleButton}" Background="{DynamicResource GoBrush}" Width="70" Height="70">
                      <StackPanel>
                        <Path Data="M 0,0 L 13,8 L 0,16 Z" Fill="{DynamicResource ButtonFgBrush}" HorizontalAlignment="Center"/>
                        <TextBlock x:Name="LblGo" Text="GO" HorizontalAlignment="Center" FontSize="14"/>
                      </StackPanel>
                    </Button>
                    <Button x:Name="BtnStop" Tag="Stop" Style="{StaticResource OctButton}" Background="{DynamicResource StopBrush}" Width="70" Height="70">
                      <StackPanel>
                        <Rectangle Width="13" Height="13" RadiusX="2" RadiusY="2" Fill="{DynamicResource ButtonFgBrush}" HorizontalAlignment="Center"/>
                        <TextBlock x:Name="LblStop" Text="STOP" HorizontalAlignment="Center" FontSize="13"/>
                      </StackPanel>
                    </Button>
                  </UniformGrid>
                  <Button x:Name="BtnAnalyze" Tag="Analyze" Style="{StaticResource BlobButton}" Background="{DynamicResource AnalyzeBrush}" Height="50">
                    <StackPanel Orientation="Horizontal">
                      <Path Data="M 7,1 A 6,6 0 1 1 6.99,1 Z M 11.5,11.5 L 17,17" Stroke="{DynamicResource ButtonFgBrush}" StrokeThickness="3" StrokeEndLineCap="Round" Margin="0,0,7,0" VerticalAlignment="Center"/>
                      <TextBlock x:Name="LblAnalyze" Text="Analyze" VerticalAlignment="Center" FontSize="14"/>
                    </StackPanel>
                  </Button>
                  <Button x:Name="BtnVisualize" Tag="Visualize" Background="{DynamicResource VisualizeBrush}" Height="46">
                    <StackPanel Orientation="Horizontal">
                      <Path Data="M 2,16 L 2,9 M 7,16 L 7,3 M 12,16 L 12,7 M 17,16 L 17,11" Stroke="{DynamicResource ButtonFgBrush}" StrokeThickness="3.5" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Margin="0,0,7,0" VerticalAlignment="Center"/>
                      <TextBlock x:Name="LblVisualize" Text="Visualize" VerticalAlignment="Center" FontSize="14"/>
                    </StackPanel>
                  </Button>
                  <TextBlock Text="Extras" Style="{StaticResource Section}" Margin="2,10,2,2" ToolTip="Extras|Four spare slots the work area can fill with extra actions."/>
                  <UniformGrid Columns="2">
                    <Button x:Name="BtnP1" Tag="P1" Style="{StaticResource DashButton}" Height="48"><TextBlock x:Name="LblP1" Text="Slot 1" TextWrapping="Wrap" TextAlignment="Center" FontSize="11"/></Button>
                    <Button x:Name="BtnP2" Tag="P2" Style="{StaticResource DashButton}" Height="48"><TextBlock x:Name="LblP2" Text="Slot 2" TextWrapping="Wrap" TextAlignment="Center" FontSize="11"/></Button>
                    <Button x:Name="BtnP3" Tag="P3" Style="{StaticResource DashButton}" Height="48"><TextBlock x:Name="LblP3" Text="Slot 3" TextWrapping="Wrap" TextAlignment="Center" FontSize="11"/></Button>
                    <Button x:Name="BtnP4" Tag="P4" Style="{StaticResource DashButton}" Height="48"><TextBlock x:Name="LblP4" Text="Slot 4" TextWrapping="Wrap" TextAlignment="Center" FontSize="11"/></Button>
                  </UniformGrid>
                </StackPanel>
              </ScrollViewer>
            </Border>

            <Border Grid.Column="1" Style="{StaticResource Card}" Padding="8">
              <ContentControl x:Name="WorkArea" Focusable="False"/>
            </Border>

            <Border x:Name="SettingsPanel" Grid.Column="2" Style="{StaticResource Card}" Width="310" Margin="10,0,0,0" Visibility="Collapsed">
              <DockPanel>
                <DockPanel DockPanel.Dock="Top">
                  <Button x:Name="SetClose" DockPanel.Dock="Right" Style="{StaticResource WinButton}" Background="{DynamicResource StopBrush}" ToolTip="Close settings|Hide this panel without applying changes.">
                    <Path Data="M 0,0 L 8,8 M 8,0 L 0,8" Stroke="{DynamicResource ButtonFgBrush}" StrokeThickness="2.5" StrokeEndLineCap="Round" StrokeStartLineCap="Round"/>
                  </Button>
                  <TextBlock Text="Settings" Style="{StaticResource Section}" FontSize="18" VerticalAlignment="Center" ToolTip="Settings|Saved to Funbench.settings.json next to the script."/>
                </DockPanel>
                <Button x:Name="SetApply" DockPanel.Dock="Bottom" Style="{StaticResource PillButton}" Background="{DynamicResource OkBrush}" Height="42" Content="Apply and reload work area" ToolTip="Apply|Save these settings and rebuild the work area with them."/>
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                  <StackPanel Margin="0,0,4,0">
                    <TextBlock Text="Look and feel" Style="{StaticResource Section}" Margin="2,8,2,2"/>
                    <TextBlock Text="Cursor mode" Style="{StaticResource SubText}" Margin="4,2"/>
                    <ComboBox x:Name="SetCursorMode" ToolTip="Cursor mode|Cur: themed .cur files. Overlay: a drawn cursor that follows the mouse. System: standard Windows cursors."/>
                    <TextBlock Text="Cursor size (pixels)" Style="{StaticResource SubText}" Margin="4,2"/>
                    <ComboBox x:Name="SetCursorSize" ToolTip="Cursor size|Size in pixels of the generated themed cursors."/>
                    <CheckBox x:Name="SetEffects" Content="Animations and effects" ToolTip="Animations|Confetti, bubbles, glow and sleepy z's. Turn off for a calmer (and lighter) window."/>
                    <CheckBox x:Name="SetScreenTips" Content="Screen tips" ToolTip="Screen tips|Show these themed help bubbles when hovering. Applies right away."/>
                    <Button x:Name="SetOpenCursors" Content="Open generated .cur folder" ToolTip="Cursor files|Open .\Cursors in Explorer to grab the generated .cur files."/>
                    <TextBlock Text="Sound" Style="{StaticResource Section}" Margin="2,10,2,2"/>
                    <CheckBox x:Name="SetSounds" Content="Click sounds" ToolTip="Click sounds|Themed boops, zaps, cowbells or sleepy thuds on every click, plus GO / STOP / OK jingles."/>
                    <CheckBox x:Name="SetMusic" Content="Background music" ToolTip="Background music|A short looping tune in the mood of the theme: elevator jazz, synthwave, chill pads, a party beat or a sleepy drone."/>
                    <CheckBox x:Name="SetAmbient" Content="Random ambient sounds" ToolTip="Ambient sounds|Every 8 to 40 seconds a random theme sound: keyboard taps, laser pews, wind chimes, air horns or a big Monday yawn."/>
                    <TextBlock Text="Effects volume" Style="{StaticResource SubText}" Margin="4,4,4,0"/>
                    <Slider x:Name="SetFxVolume" Minimum="0" Maximum="1" SmallChange="0.05" LargeChange="0.1" ToolTip="Effects volume|Loudness of clicks, jingles and ambient sounds."/>
                    <TextBlock Text="Music volume" Style="{StaticResource SubText}" Margin="4,4,4,0"/>
                    <Slider x:Name="SetMusicVolume" Minimum="0" Maximum="1" SmallChange="0.05" LargeChange="0.1" ToolTip="Music volume|Loudness of the background music loop."/>
                    <Button x:Name="SetTestSound" Tag="Silent" Content="Test sound" ToolTip="Test sound|Play a random jingle and ambient sound from the current theme."/>
                    <TextBlock x:Name="SetSoundInfo" Style="{StaticResource SubText}" Margin="4,2" TextWrapping="Wrap" ToolTip="Sound files|Sounds are generated from code the first time a theme is used and cached as WAV files."/>
                    <TextBlock Text="Engine" Style="{StaticResource Section}" Margin="2,10,2,2"/>
                    <ComboBox x:Name="SetEngine" ToolTip="Engine|Auto = current engine, Desktop = Windows PowerShell 5.1, Core = PowerShell 7.x. Saved for the next start."/>
                    <TextBlock x:Name="SetEngineInfo" Style="{StaticResource SubText}" Margin="4,2" ToolTip="Running engine|The PowerShell version this window is running in right now."/>
                    <Button x:Name="SetRelaunch" Content="Relaunch in selected engine" ToolTip="Relaunch|Save settings, start Funbench in the selected engine and close this window."/>
                    <TextBlock Text="Work area" Style="{StaticResource Section}" Margin="2,10,2,2"/>
                    <ComboBox x:Name="SetWorkArea" DisplayMemberPath="DisplayName" ToolTip="Work area to edit|Pick which plugin's settings to show below."/>
                    <TextBlock x:Name="SetWorkAreaDesc" Style="{StaticResource SubText}" Margin="4,2" TextWrapping="Wrap" ToolTip="About this work area|Description supplied by the plugin module."/>
                    <StackPanel x:Name="SubSettings" Margin="0,4,0,0"/>
                    <Button x:Name="SetResetSub" Style="{StaticResource DashButton}" Height="34" Content="Reset work area settings" ToolTip="Reset|Put this work area's settings back to the plugin defaults."/>
                  </StackPanel>
                </ScrollViewer>
              </DockPanel>
            </Border>
          </Grid>

          <TextBox x:Name="LogBox" Grid.Row="3" Height="66" Margin="0,8,0,0" IsReadOnly="True" FontFamily="Consolas" FontSize="11"
                   VerticalContentAlignment="Top" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap" ToolTip="Activity log|Everything Funbench and the work area report. Select text to copy it."/>

          <DockPanel Grid.Row="4" Margin="2,6,26,0">
            <Ellipse x:Name="BusyRing" Width="16" Height="16" Stroke="{DynamicResource AccentBrush}" StrokeThickness="3" StrokeDashArray="2 1.2"
                     RenderTransformOrigin="0.5,0.5" Visibility="Hidden" Margin="0,0,6,0" ToolTip="Busy|A background task is running. Press STOP to cancel it.">
              <Ellipse.RenderTransform><RotateTransform x:Name="BusyRot"/></Ellipse.RenderTransform>
            </Ellipse>
            <TextBlock x:Name="EngineText" DockPanel.Dock="Right" Style="{StaticResource SubText}" Margin="12,0,0,0" ToolTip="Engine|The PowerShell engine running this window. Change it in Settings."/>
            <TextBlock x:Name="TaglineText" DockPanel.Dock="Right" Style="{StaticResource SubText}" FontStyle="Italic" ToolTip="Tagline|Every theme has its own motto."/>
            <TextBlock x:Name="StatusText" Text="Ready." VerticalAlignment="Center" TextTrimming="CharacterEllipsis" ToolTip="Status|The latest message from Funbench or the work area."/>
          </DockPanel>
        </Grid>
        <Canvas x:Name="FxFront" IsHitTestVisible="False"/>
      </Grid>
    </Border>

    <StackPanel x:Name="LogoHost" Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Top" Height="134" Background="#01000000"
                ToolTip="JENNIFER|Drag the logo to move the window. Double-click to maximize or restore.">
      <Viewbox x:Name="LogoBox" Stretch="Uniform" Height="134">
        <Canvas x:Name="LogoCanvas" Width="600" Height="140"/>
      </Viewbox>
      <Grid x:Name="Badge" Width="96" Height="96" Margin="2,8,0,0" VerticalAlignment="Center" RenderTransformOrigin="0.5,0.5"/>
    </StackPanel>

    <Canvas x:Name="FxTop" IsHitTestVisible="False"/>

    <Thumb x:Name="Grip" HorizontalAlignment="Right" VerticalAlignment="Bottom" Width="24" Height="24" Margin="0,0,28,28" Cursor="SizeNWSE" ToolTip="Resize|Drag to make the window bigger or smaller.">
      <Thumb.Template>
        <ControlTemplate TargetType="Thumb">
          <Grid Background="#01000000">
            <Path Data="M 20,4 L 4,20 M 20,11 L 11,20 M 20,18 L 18,20" Stroke="{DynamicResource BodyBorderBrush}" StrokeThickness="2.5" StrokeEndLineCap="Round" StrokeStartLineCap="Round"/>
          </Grid>
        </ControlTemplate>
      </Thumb.Template>
    </Thumb>

    <Canvas x:Name="CursorLayer" IsHitTestVisible="False">
      <Image x:Name="CursorImage" Visibility="Collapsed" IsHitTestVisible="False"/>
    </Canvas>
  </Grid>
</Window>
'@

#endregion

#region Logo, badge, palette --------------------------------------------------------------------

function New-FunPath {
    param($Data, $Fill, $Stroke, [double]$Thickness = 0)
    $p = New-Object System.Windows.Shapes.Path
    $p.Data = $Data
    if ($Fill) { $p.Fill = $Fill }
    if ($Stroke) { $p.Stroke = $Stroke; $p.StrokeThickness = $Thickness }
    $p.StrokeLineJoin = 'Round'; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'
    return $p
}

function New-LetterFill([string]$Hex) {
    $g = New-Object System.Windows.Media.LinearGradientBrush
    $g.StartPoint = New-Object System.Windows.Point 0, 0
    $g.EndPoint = New-Object System.Windows.Point 0, 1
    $g.GradientStops.Add((New-Object System.Windows.Media.GradientStop (Get-FunShade $Hex 0.45), 0))
    $g.GradientStops.Add((New-Object System.Windows.Media.GradientStop (ConvertTo-FunColor $Hex), 0.55))
    $g.GradientStops.Add((New-Object System.Windows.Media.GradientStop (Get-FunShade $Hex -0.2), 1))
    return $g
}

function Set-LetterFillColor($Brush, [string]$Hex) {
    $Brush.GradientStops[0].Color = Get-FunShade $Hex 0.45
    $Brush.GradientStops[1].Color = ConvertTo-FunColor $Hex
    $Brush.GradientStops[2].Color = Get-FunShade $Hex -0.2
}

function Update-Logo {
    $t = $script:CurrentTheme
    $canvas = $script:ui.LogoCanvas
    $canvas.Children.Clear()
    $script:Letters = New-Object System.Collections.Generic.List[object]
    $text = 'JENNIFER'
    $size = 96.0
    $weight = [System.Windows.FontWeights]::($t.LogoWeight)
    $tf = New-Object System.Windows.Media.Typeface (New-Object System.Windows.Media.FontFamily $t.LogoFont), ([System.Windows.FontStyles]::Normal), $weight, ([System.Windows.FontStretches]::Normal)
    $n = $t.Outlines.Count
    $ow = [double]$t.OutlineWidth
    $maxT = $n * 2 * $ow + 3
    $pad = $maxT / 2 + 12
    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    $shadowBrush = New-FunBrush $t.Shadow
    $gloss = $script:Window.Resources['GlossBrush']

    $glyphs = @()
    $minTop = [double]::MaxValue; $maxBottom = 0.0
    foreach ($ch in $text.ToCharArray()) {
        $ft = New-Object System.Windows.Media.FormattedText ([string]$ch), $culture, ([System.Windows.FlowDirection]::LeftToRight), $tf, $size, ([System.Windows.Media.Brushes]::Black)
        $geo = $ft.BuildGeometry((New-Object System.Windows.Point 0, 0))
        $geo.Freeze()
        $b = $geo.Bounds
        if ($b.Top -lt $minTop) { $minTop = $b.Top }
        if ($b.Bottom -gt $maxBottom) { $maxBottom = $b.Bottom }
        $glyphs += , @($geo, $ft.WidthIncludingTrailingWhitespace, $b)
    }
    $glyphH = $maxBottom - $minTop
    $liftMax = 0; foreach ($l in $t.Lifts) { if ([Math]::Abs($l) -gt $liftMax) { $liftMax = [Math]::Abs($l) } }

    $x = $pad
    for ($i = 0; $i -lt $glyphs.Count; $i++) {
        $geo = $glyphs[$i][0]; $adv = $glyphs[$i][1]; $b = $glyphs[$i][2]
        $lc = New-Object System.Windows.Controls.Canvas
        $lc.Width = [Math]::Max($adv, $b.Right); $lc.Height = $maxBottom
        $tg = New-Object System.Windows.Media.TransformGroup
        $rot = New-Object System.Windows.Media.RotateTransform ([double]$t.Tilts[$i % $t.Tilts.Count])
        $tr = New-Object System.Windows.Media.TranslateTransform 0, 0
        $tg.Children.Add($rot); $tg.Children.Add($tr)
        $lc.RenderTransform = $tg
        $lc.RenderTransformOrigin = New-Object System.Windows.Point 0.5, 0.85

        $sh = New-FunPath $geo $shadowBrush $shadowBrush $maxT
        $sh.RenderTransform = New-Object System.Windows.Media.TranslateTransform 5, 7
        $null = $lc.Children.Add($sh)
        for ($j = 0; $j -lt $n; $j++) {
            $brush = New-FunBrush $t.Outlines[$j]
            $null = $lc.Children.Add((New-FunPath $geo $brush $brush (($n - $j) * 2 * $ow + 2)))
        }
        $fillHex = $t.LetterFills[$i % $t.LetterFills.Count]
        $fillBrush = New-LetterFill $fillHex
        $fill = New-FunPath $geo $fillBrush (New-FunBrush $t.Outline) 1.5
        $null = $lc.Children.Add($fill)
        $null = $lc.Children.Add((New-FunPath $geo $gloss $null 0))

        [System.Windows.Controls.Canvas]::SetLeft($lc, $x)
        [System.Windows.Controls.Canvas]::SetTop($lc, $pad - $minTop + $liftMax + [double]$t.Lifts[$i % $t.Lifts.Count])
        $null = $canvas.Children.Add($lc)
        $script:Letters.Add(@{ El = $lc; Fill = $fill; FillBrush = $fillBrush; Rot = $rot; Tr = $tr; Tilt = [double]$t.Tilts[$i % $t.Tilts.Count]; Index = $i })
        $x += $adv - $ow * 0.6
    }
    $canvas.Width = $x + $pad
    $canvas.Height = $glyphH + 2 * $pad + 2 * $liftMax + 8
}

function Update-Badge {
    $t = $script:CurrentTheme
    $badge = $script:ui.Badge
    $badge.Children.Clear()
    $sizes = @(96, 84, 74, 66)
    for ($j = 0; $j -lt [Math]::Min($t.Outlines.Count, 3); $j++) {
        $e = New-Object System.Windows.Shapes.Ellipse
        $e.Width = $sizes[$j]; $e.Height = $sizes[$j]
        $e.Fill = New-FunBrush $t.Outlines[$j]
        $null = $badge.Children.Add($e)
    }
    $inner = New-Object System.Windows.Shapes.Ellipse
    $inner.Width = 62; $inner.Height = 62
    $inner.Fill = New-FunGradient @($t.Accent2, $t.Accent)
    $null = $badge.Children.Add($inner)
    $p = New-FunPath ([System.Windows.Media.Geometry]::Parse($script:Emblems[$t.Emblem])) (New-FunBrush $t.EmblemFill) (New-FunBrush $t.EmblemStroke) 1.8
    $p.Stretch = 'Uniform'; $p.Width = 34; $p.Height = 34
    $null = $badge.Children.Add($p)
    $script:BadgeRot = New-Object System.Windows.Media.RotateTransform ([double]$t.BadgeTilt)
    $badge.RenderTransform = $script:BadgeRot
    Set-FunTip $badge "$($t.Name) badge" "$($t.Tagline) The badge emblem also appears on the cursors and in every screen tip."
}

function Update-Palette {
    $t = $script:CurrentTheme
    $sw = $script:ui.Swatches
    $sw.Children.Clear()
    foreach ($hex in $t.Palette) {
        $g = New-Object System.Windows.Controls.Grid
        $g.Margin = '2,0'
        $g.Cursor = $script:Window.Resources['HandCursor']
        $e = New-Object System.Windows.Shapes.Ellipse
        $e.Width = 24; $e.Height = 24; $e.Fill = New-FunBrush $hex
        $e.Stroke = New-FunBrush $t.Outline; $e.StrokeThickness = 2.5
        $dot = New-Object System.Windows.Shapes.Ellipse
        $dot.Width = 7; $dot.Height = 5; $dot.Fill = New-FunBrush '#B0FFFFFF'
        $dot.HorizontalAlignment = 'Left'; $dot.VerticalAlignment = 'Top'; $dot.Margin = '6,5,0,0'; $dot.IsHitTestVisible = $false
        $null = $g.Children.Add($e); $null = $g.Children.Add($dot)
        $g.Tag = $hex
        Set-FunTip $g "Color $hex" 'Click to copy this hex code to the clipboard.'
        $g.Add_MouseLeftButtonUp({
                param($s, $e)
                try { [System.Windows.Clipboard]::SetText([string]$s.Tag); Write-FunLog "Copied color $($s.Tag)" } catch { Write-FunLog "Clipboard busy" 'Warn' }
            })
        $null = $sw.Children.Add($g)
    }
}

#endregion

#region Cursors ---------------------------------------------------------------------------------
# Cursor art is drawn in a 28x28 design space and rendered at the configured size.

$script:CursorGeo = @{
    arrow = 'M 1.5,1.5 L 1.5,22.5 L 7,17.5 L 10.8,26 L 14.8,24.2 L 11,16 L 17.8,16 Z'
    hand  = 'M 7,3 C 7,0.6 11,0.6 11,3 L 11,10.5 L 19,11.4 C 21.2,11.7 22.3,13 22.1,15 L 21.2,20.5 C 20.7,23.6 18.6,25.5 15.8,25.5 L 11.2,25.5 C 9.2,25.5 8,24.5 6.8,22.8 L 2.4,16 C 1.3,14.3 3.6,12.3 5.1,13.8 L 7,15.8 Z M 14.3,11 L 14.3,15 M 17.8,11.6 L 17.8,15'
}
$script:CursorHot = @{ arrow = @(1.5, 1.5); hand = @(9, 1); wait = @(14, 14) }

function New-CursorArt {
    param([string]$Kind, $Theme, [int]$Size)
    $t = $Theme
    $grid = New-Object System.Windows.Controls.Grid
    $grid.Width = $Size; $grid.Height = $Size
    $vb = New-Object System.Windows.Controls.Viewbox
    $vb.Stretch = 'Uniform'
    $c = New-Object System.Windows.Controls.Canvas
    $c.Width = 28; $c.Height = 28
    $vb.Child = $c
    $null = $grid.Children.Add($vb)

    $fill = if ($t.CursorFlair -eq 'rainbow') { New-FunGradient @('#FF4D6D', '#FFD60A', '#80FFDB', '#4CC9F0', '#9D4EDD') 45 } else { New-FunBrush $t.CursorFill }
    $outline = New-FunBrush $t.CursorOutline
    $accent = New-FunBrush $t.CursorAccent

    if ($Kind -eq 'wait') {
        $e = New-Object System.Windows.Shapes.Ellipse
        $e.Width = 25; $e.Height = 25; $e.Fill = $fill; $e.Stroke = $outline; $e.StrokeThickness = 1.8
        [System.Windows.Controls.Canvas]::SetLeft($e, 1.5); [System.Windows.Controls.Canvas]::SetTop($e, 1.5)
        $null = $c.Children.Add($e)
        $arc = New-FunPath ([System.Windows.Media.Geometry]::Parse('M 14,3.5 A 10.5,10.5 0 0 1 24.5,14')) $null $accent 2.6
        $null = $c.Children.Add($arc)
        $em = New-FunPath ([System.Windows.Media.Geometry]::Parse($script:Emblems[$t.Emblem])) (New-FunBrush $t.EmblemFill) $outline 1.2
        $em.Stretch = 'Uniform'; $em.Width = 14; $em.Height = 14
        [System.Windows.Controls.Canvas]::SetLeft($em, 7); [System.Windows.Controls.Canvas]::SetTop($em, 7)
        $null = $c.Children.Add($em)
    } else {
        $p = New-FunPath ([System.Windows.Media.Geometry]::Parse($script:CursorGeo[$Kind])) $fill $outline 1.7
        if ($t.CursorFlair -eq 'glow') {
            $fx = New-Object System.Windows.Media.Effects.DropShadowEffect
            $fx.Color = ConvertTo-FunColor $t.CursorOutline; $fx.ShadowDepth = 0; $fx.BlurRadius = 5; $fx.Opacity = 1
            $p.Effect = $fx
        }
        $null = $c.Children.Add($p)
        switch ($t.CursorFlair) {
            'sparkle' {
                $null = $c.Children.Add((New-FunPath ([System.Windows.Media.Geometry]::Parse('M 22,1 L 23,4.5 L 26.5,5.5 L 23,6.5 L 22,10 L 21,6.5 L 17.5,5.5 L 21,4.5 Z')) $accent $outline 0.8))
            }
            'rainbow' {
                foreach ($d in @(@(21, 3, '#FF4D6D'), @(25, 8, '#4CC9F0'), @(20, 9, '#FFD60A'))) {
                    $dot = New-Object System.Windows.Shapes.Ellipse
                    $dot.Width = 3.5; $dot.Height = 3.5; $dot.Fill = New-FunBrush $d[2]
                    [System.Windows.Controls.Canvas]::SetLeft($dot, $d[0]); [System.Windows.Controls.Canvas]::SetTop($dot, $d[1])
                    $null = $c.Children.Add($dot)
                }
            }
            'zzz' {
                $tb = New-Object System.Windows.Controls.TextBlock
                $tb.Text = 'z'; $tb.FontSize = 10; $tb.FontWeight = 'Bold'; $tb.Foreground = $accent
                [System.Windows.Controls.Canvas]::SetLeft($tb, 19); [System.Windows.Controls.Canvas]::SetTop($tb, -1)
                $null = $c.Children.Add($tb)
            }
        }
    }
    $grid.Measure((New-Object System.Windows.Size $Size, $Size))
    $grid.Arrange((New-Object System.Windows.Rect 0, 0, $Size, $Size))
    $grid.UpdateLayout()
    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($grid)
    $rtb.Freeze()
    $k = $Size / 28.0
    $hot = $script:CursorHot[$Kind]
    return @{ Bitmap = $rtb; HotX = [int][Math]::Round($hot[0] * $k); HotY = [int][Math]::Round($hot[1] * $k) }
}

function Write-CurFile {
    # Writes a 32-bit DIB cursor (.cur): ICONDIR + ICONDIRENTRY (with hotspot) + BITMAPINFOHEADER + BGRA + AND mask.
    param([string]$Path, $Bitmap, [int]$HotX, [int]$HotY)
    $w = $Bitmap.PixelWidth; $h = $Bitmap.PixelHeight; $stride = $w * 4
    $px = New-Object byte[] ($stride * $h)
    $Bitmap.CopyPixels($px, $stride, 0)
    for ($i = 0; $i -lt $px.Length; $i += 4) {
        $a = $px[$i + 3]
        if ($a -gt 0 -and $a -lt 255) {
            $px[$i] = [byte][Math]::Min(255, [int]($px[$i] * 255 / $a))
            $px[$i + 1] = [byte][Math]::Min(255, [int]($px[$i + 1] * 255 / $a))
            $px[$i + 2] = [byte][Math]::Min(255, [int]($px[$i + 2] * 255 / $a))
        }
    }
    $maskStride = [int][Math]::Ceiling($w / 32.0) * 4
    $mask = New-Object byte[] ($maskStride * $h)
    for ($y = 0; $y -lt $h; $y++) {
        $outRow = $h - 1 - $y
        for ($x = 0; $x -lt $w; $x++) {
            if ($px[$y * $stride + $x * 4 + 3] -eq 0) {
                $idx = $outRow * $maskStride + ($x -shr 3)
                $mask[$idx] = $mask[$idx] -bor (0x80 -shr ($x -band 7))
            }
        }
    }
    $xorSize = $stride * $h
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter $ms
    $bw.Write([uint16]0); $bw.Write([uint16]2); $bw.Write([uint16]1)
    $bw.Write([byte]($w % 256)); $bw.Write([byte]($h % 256)); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]$HotX); $bw.Write([uint16]$HotY)
    $bw.Write([uint32](40 + $xorSize + $mask.Length)); $bw.Write([uint32]22)
    $bw.Write([int32]40); $bw.Write([int32]$w); $bw.Write([int32]($h * 2)); $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]0); $bw.Write([uint32]($xorSize + $mask.Length)); $bw.Write([int32]0); $bw.Write([int32]0); $bw.Write([uint32]0); $bw.Write([uint32]0)
    for ($y = $h - 1; $y -ge 0; $y--) { $bw.Write($px, $y * $stride, $stride) }
    $bw.Write($mask)
    $bw.Flush()
    [System.IO.File]::WriteAllBytes($Path, $ms.ToArray())
    $bw.Dispose()
}

function Read-CurFile([string]$Path) {
    $fs = [System.IO.File]::OpenRead($Path)
    try { return New-Object System.Windows.Input.Cursor $fs } finally { $fs.Dispose() }
}

function Update-Cursors {
    $t = $script:CurrentTheme
    $size = [int]$script:Settings.CursorSize
    if ($size -lt 16 -or $size -gt 128) { $size = 32 }
    $dir = Join-Path (Join-Path $script:Root 'Cursors') $t.Name
    if (-not (Test-Path $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
    $script:CursorObjs = @{}
    $script:OverlayArt = @{}
    $script:ui.CursorPreview.Children.Clear()
    foreach ($kind in @('arrow', 'hand', 'wait')) {
        $art = New-CursorArt -Kind $kind -Theme $t -Size $size
        $file = Join-Path $dir "$kind.cur"
        try {
            Write-CurFile -Path $file -Bitmap $art.Bitmap -HotX $art.HotX -HotY $art.HotY
            $script:CursorObjs[$kind] = Read-CurFile $file
        } catch {
            Write-FunLog "Cursor $kind for $($t.Name) failed: $($_.Exception.Message)" 'Error'
        }
        $script:OverlayArt[$kind] = $art
        $img = New-Object System.Windows.Controls.Image
        $img.Source = (New-CursorArt -Kind $kind -Theme $t -Size 40).Bitmap
        $img.Width = 30; $img.Height = 30; $img.Margin = '3,0'
        Set-FunTip $img "$((Get-Culture).TextInfo.ToTitleCase($kind)) cursor" "Themed $kind cursor for $($t.Name). File: $file"
        $null = $script:ui.CursorPreview.Children.Add($img)
    }
}

function Set-CursorMode {
    $mode = [string]$script:Settings.CursorMode
    $res = $script:Window.Resources
    switch ($mode) {
        'Overlay' {
            $script:ArrowCursor = [System.Windows.Input.Cursors]::None
            Set-FunResource 'HandCursor' ([System.Windows.Input.Cursors]::None)
            $script:WaitCursor = [System.Windows.Input.Cursors]::None
        }
        'System' {
            $script:ArrowCursor = [System.Windows.Input.Cursors]::Arrow
            Set-FunResource 'HandCursor' ([System.Windows.Input.Cursors]::Hand)
            $script:WaitCursor = [System.Windows.Input.Cursors]::Wait
        }
        default {
            $script:ArrowCursor = if ($script:CursorObjs.arrow) { $script:CursorObjs.arrow } else { [System.Windows.Input.Cursors]::Arrow }
            Set-FunResource 'HandCursor' $(if ($script:CursorObjs.hand) { $script:CursorObjs.hand } else { [System.Windows.Input.Cursors]::Hand })
            $script:WaitCursor = if ($script:CursorObjs.wait) { $script:CursorObjs.wait } else { [System.Windows.Input.Cursors]::Wait }
        }
    }
    $script:Window.Cursor = if ($script:Busy) { $script:WaitCursor } else { $script:ArrowCursor }
    if ($mode -ne 'Overlay') { $script:ui.CursorImage.Visibility = 'Collapsed' }
    foreach ($child in $script:ui.Swatches.Children) { $child.Cursor = $res['HandCursor'] }
}

#endregion

#region Build window ----------------------------------------------------------------------------

$xamlText = $windowXaml.Replace('%STYLES%', $controlStyles + $buttonStyles)
try {
    [xml]$xmlDoc = $xamlText
    $script:Window = [System.Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xmlDoc))
} catch {
    $msg = "XAML load failed: $($_.Exception.Message)"
    if ($_.Exception.InnerException) { $msg += " | " + $_.Exception.InnerException.Message }
    Write-Host $msg -ForegroundColor Red
    if (-not $script:SelfTestMode) { [System.Windows.MessageBox]::Show($msg, "Jennifer's Funbench") | Out-Null }
    exit 2
}
$script:ui = @{}
foreach ($m in [regex]::Matches($xamlText, 'x:Name="(\w+)"')) {
    $n = $m.Groups[1].Value
    $el = $script:Window.FindName($n)
    if ($null -ne $el) { $script:ui[$n] = $el }
}
$script:Rng = New-Object System.Random
$script:Particles = New-Object System.Collections.Generic.List[object]
$script:Letters = New-Object System.Collections.Generic.List[object]
$script:Busy = $false
$script:Tick = 0
$script:Syncing = $false

#endregion

#region Theme application -----------------------------------------------------------------------

function Update-BodyClip {
    $g = $script:ui.BodyGrid
    if ($g.ActualWidth -le 0) { return }
    $r = [Math]::Max(0, [double]$script:CurrentTheme.BodyRadius - 5)
    $g.Clip = New-Object System.Windows.Media.RectangleGeometry (New-Object System.Windows.Rect 0, 0, $g.ActualWidth, $g.ActualHeight), $r, $r
}

function Set-FunResource([string]$Key, $Value) {
    # Function output is PSObject-wrapped; WPF resources need the real object.
    if ($null -ne $Value) { $Value = $Value.PSObject.BaseObject }
    $script:Window.Resources[$Key] = $Value
}

function New-FunTip {
    # Rich themed screen tip: Tag is the title (shown with the theme emblem), Content is the body.
    param([string]$Title, [string]$Text)
    $tip = New-Object System.Windows.Controls.ToolTip
    if ($Title) { $tip.Tag = $Title }
    $tip.Content = $Text
    return $tip
}

function Set-FunTip {
    param($Element, [string]$Title, [string]$Text)
    if ($null -eq $Element) { return }
    $Element.ToolTip = (New-FunTip $Title $Text)
}

function ConvertTo-FunTip($Value) {
    # "Title|Body" strings become rich tips; other strings stay plain (still themed).
    if ($Value -is [string] -and $Value.Contains('|')) {
        $i = $Value.IndexOf('|')
        return (New-FunTip $Value.Substring(0, $i).Trim() $Value.Substring($i + 1).Trim())
    }
    return $Value
}

function Convert-FunTips {
    # Walks the logical tree and upgrades every "Title|Body" string ToolTip to a rich tip.
    param($Root)
    if ($null -eq $Root) { return }
    $stack = New-Object System.Collections.Stack
    $stack.Push($Root)
    $guard = 0
    while ($stack.Count -gt 0 -and $guard -lt 20000) {
        $guard++
        $d = $stack.Pop()
        if ($d -is [System.Windows.FrameworkElement] -or $d -is [System.Windows.FrameworkContentElement]) {
            if ($d.ToolTip -is [string]) { $d.ToolTip = ConvertTo-FunTip $d.ToolTip }
        }
        if ($d -is [System.Windows.DependencyObject]) {
            foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($d)) { if ($c -is [System.Windows.DependencyObject]) { $stack.Push($c) } }
        }
    }
}

function Set-ScreenTips {
    param([bool]$On)
    $script:Settings.ScreenTips = $On
    Set-FunResource 'TipVisibility' $(if ($On) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed })
}

function Set-Theme {
    param([string]$Name)
    if (-not $script:Themes.Contains($Name)) { Write-FunLog "Unknown theme '$Name', using Chillax" 'Warn'; $Name = 'Chillax' }
    $t = $script:Themes[$Name]
    $script:CurrentTheme = $t
    $res = $script:Window.Resources
    $angle = if ($t.BodyGradient.Count -gt 2) { 45 } else { 90 }
    Set-FunResource 'BodyBrush' (New-FunGradient $t.BodyGradient $angle)
    $map = [ordered]@{
        BodyBorderBrush = 'BodyBorder'; PanelBrush = 'Panel'; TextBrush = 'Text'; SubTextBrush = 'SubText'
        AccentBrush = 'Accent'; Accent2Brush = 'Accent2'; OutlineBrush = 'Outline'; ShadowBrush = 'Shadow'
        ControlBgBrush = 'ControlBg'; ControlFgBrush = 'ControlFg'; ControlBorderBrush = 'ControlBorder'
        ButtonFgBrush = 'ButtonFg'; SelectionBrush = 'Selection'; OkBrush = 'Ok'; GoBrush = 'Go'; StopBrush = 'Stop'
        AnalyzeBrush = 'Analyze'; VisualizeBrush = 'Visualize'; PlaceholderBrush = 'Placeholder'
    }
    foreach ($k in $map.Keys) { Set-FunResource $k (New-FunBrush $t[$map[$k]]) }
    Set-FunResource 'ThemeFont' (New-Object System.Windows.Media.FontFamily $t.Font)
    Set-FunResource 'BtnRadius' (New-Object System.Windows.CornerRadius ([double]$t.BtnRadius))
    Set-FunResource 'BtnRadiusD' ([double]$t.BtnRadius)
    Set-FunResource 'BodyRadius' (New-Object System.Windows.CornerRadius ([double]$t.BodyRadius))
    Set-FunResource 'CardRadius' (New-Object System.Windows.CornerRadius ([Math]::Max(10.0, [double]$t.BodyRadius * 0.5)))
    Set-FunResource 'OutlineThickness' (New-Object System.Windows.Thickness ([double]$t.OutlineThickness))
    # Screen tip look: per-theme Tip* keys, falling back to the regular palette.
    $tipBack = if ($t.TipBack) { @($t.TipBack) } else { @($t.Panel) }
    Set-FunResource 'TipBackBrush' $(if ($tipBack.Count -gt 1) { New-FunGradient $tipBack 90 } else { New-FunBrush $tipBack[0] })
    Set-FunResource 'TipBorderBrush' (New-FunBrush $(if ($t.TipBorder) { $t.TipBorder } else { $t.Accent }))
    Set-FunResource 'TipTitleBrush' (New-FunBrush $(if ($t.TipTitle) { $t.TipTitle } else { $t.Accent }))
    Set-FunResource 'TipTextBrush' (New-FunBrush $(if ($t.TipText) { $t.TipText } else { $t.Text }))
    Set-FunResource 'TipFontSize' ([double]$(if ($t.TipFontSize) { $t.TipFontSize } else { 15 }))
    Set-FunResource 'TipRadius' (New-Object System.Windows.CornerRadius ([double]$(if ($t.TipRadius) { $t.TipRadius } else { 12 })))
    Set-FunResource 'TipEmblemGeometry' ([System.Windows.Media.Geometry]::Parse($script:Emblems[$t.Emblem]))
    Set-FunResource 'TipEmblemFill' (New-FunBrush $t.EmblemFill)
    Set-FunResource 'TipEmblemStroke' (New-FunBrush $t.EmblemStroke)
    Set-ScreenTips ([bool]$script:Settings.ScreenTips)
    if (-not $res.Contains('HandCursor')) { Set-FunResource 'HandCursor' ([System.Windows.Input.Cursors]::Hand) }

    Update-Logo
    Update-Badge
    Update-Palette
    Update-Cursors
    Set-CursorMode
    Update-BodyClip
    $script:ui.TaglineText.Text = $t.Tagline
    $script:Settings.Theme = $Name
    if ($script:ui.ThemeCombo.SelectedItem -ne $Name) {
        $script:Syncing = $true
        $script:ui.ThemeCombo.SelectedItem = $Name
        $script:Syncing = $false
    }
    Start-ThemeEffects
    Update-FunSoundTheme $Name
    if ($script:CurrentPlugin -and $script:CurrentPlugin.Context -and $script:CurrentPlugin.Context.RebuildOnThemeChange) {
        Show-WorkArea
    }
    Write-FunLog "Theme: $Name"
}

#endregion

#region Overlay cursor and busy state -----------------------------------------------------------

function Test-FunAncestor {
    # Returns 'hand', 'text' or $null depending on what kind of control is under the mouse.
    param($Element)
    $d = $Element
    $guard = 0
    while ($null -ne $d -and $guard -lt 60) {
        if ($d -is [System.Windows.Controls.Primitives.TextBoxBase] -and -not $d.IsReadOnly) { return 'text' }
        if ($d -is [System.Windows.Controls.Primitives.ButtonBase] -or $d -is [System.Windows.Controls.ComboBox] -or
            $d -is [System.Windows.Controls.Primitives.Thumb] -or $d -is [System.Windows.Controls.ComboBoxItem]) { return 'hand' }
        if ($d -is [System.Windows.FrameworkElement] -and $d.Tag -is [string] -and $d.Tag -match '^#') { return 'hand' }
        if ($d -is [System.Windows.Media.Visual] -or $d -is [System.Windows.Media.Media3D.Visual3D]) {
            $d = [System.Windows.Media.VisualTreeHelper]::GetParent($d)
        } else {
            $d = [System.Windows.LogicalTreeHelper]::GetParent($d)
        }
        $guard++
    }
    return $null
}

function Update-OverlayCursor {
    param($Source, [System.Windows.Point]$Pos)
    $img = $script:ui.CursorImage
    if ($script:Settings.CursorMode -ne 'Overlay' -or -not $script:OverlayArt) { $img.Visibility = 'Collapsed'; return }
    $kind = Test-FunAncestor $Source
    if ($kind -eq 'text') { $img.Visibility = 'Collapsed'; return }
    if ($script:Busy) { $kind = 'wait' } elseif (-not $kind) { $kind = 'arrow' }
    $art = $script:OverlayArt[$kind]
    if (-not $art) { return }
    if ($img.Source -ne $art.Bitmap) { $img.Source = $art.Bitmap; $img.Width = $art.Bitmap.PixelWidth; $img.Height = $art.Bitmap.PixelHeight }
    [System.Windows.Controls.Canvas]::SetLeft($img, $Pos.X - $art.HotX)
    [System.Windows.Controls.Canvas]::SetTop($img, $Pos.Y - $art.HotY)
    $img.Visibility = 'Visible'
}

function Set-Busy([bool]$On) {
    $script:Busy = $On
    $script:ui.BusyRing.Visibility = if ($On) { 'Visible' } else { 'Hidden' }
    $script:Window.Cursor = if ($On) { $script:WaitCursor } else { $script:ArrowCursor }
}

#endregion

#region Effects engine --------------------------------------------------------------------------

function Clear-Fx {
    foreach ($c in @($script:ui.FxBack, $script:ui.FxFront, $script:ui.FxTop)) { $c.Children.Clear() }
    $script:Particles.Clear()
}

function Start-ThemeEffects {
    Clear-Fx
    $script:ui.LogoCanvas.Effect = $null
    $script:ui.LogoCanvas.Opacity = 1
    if ($script:BadgeRot) { $script:BadgeRot.Angle = [double]$script:CurrentTheme.BadgeTilt }
    if (-not $script:Settings.Effects) { return }
    if ($script:CurrentTheme.Effect -eq 'glow') {
        $fx = New-Object System.Windows.Media.Effects.DropShadowEffect
        $fx.Color = ConvertTo-FunColor $script:CurrentTheme.Accent
        $fx.ShadowDepth = 0; $fx.BlurRadius = 14; $fx.Opacity = 0.9
        $script:ui.LogoCanvas.Effect = $fx
    }
}

function Add-Particle {
    param($Canvas, $Element, [double]$X, [double]$Y, [double]$VX, [double]$VY, [double]$VR = 0, [int]$Life = 400, [double]$Fade = 0)
    $rt = New-Object System.Windows.Media.RotateTransform ($script:Rng.Next(0, 360))
    $Element.RenderTransform = $rt
    $Element.IsHitTestVisible = $false
    [System.Windows.Controls.Canvas]::SetLeft($Element, $X)
    [System.Windows.Controls.Canvas]::SetTop($Element, $Y)
    $null = $Canvas.Children.Add($Element)
    $script:Particles.Add(@{ El = $Element; Canvas = $Canvas; X = $X; Y = $Y; VX = $VX; VY = $VY; VR = $VR; Rot = $rt; Life = $Life; Fade = $Fade; Age = 0 })
}

function Update-Effects {
    $script:Tick++
    $tk = $script:Tick
    if ($script:Busy) { $script:ui.BusyRot.Angle = ($script:ui.BusyRot.Angle + 14) % 360 }
    if (-not $script:Settings.Effects -or -not $script:CurrentTheme) { return }
    $t = $script:CurrentTheme
    $rng = $script:Rng
    switch ($t.Effect) {
        'party' {
            $w = $script:ui.FxFront.ActualWidth
            if ($w -gt 0 -and ($tk % 3) -eq 0 -and $script:Particles.Count -lt 90) {
                $r = New-Object System.Windows.Shapes.Rectangle
                $r.Width = $rng.Next(6, 12); $r.Height = $rng.Next(4, 8)
                $r.Fill = New-FunBrush $t.Palette[$rng.Next(0, $t.Palette.Count)]
                Add-Particle $script:ui.FxFront $r ($rng.NextDouble() * $w) -12 (($rng.NextDouble() - 0.5) * 2) (1.5 + $rng.NextDouble() * 2.5) (($rng.NextDouble() - 0.5) * 16) 600
            }
            if (($tk % 8) -eq 0) {
                foreach ($L in $script:Letters) { Set-LetterFillColor $L.FillBrush $t.LetterFills[($L.Index + [int]($tk / 8)) % $t.LetterFills.Count] }
            }
            foreach ($L in $script:Letters) {
                $L.Tr.Y = [Math]::Sin($tk * 0.22 + $L.Index * 0.8) * 5
                $L.Rot.Angle = $L.Tilt + [Math]::Sin($tk * 0.15 + $L.Index) * 4
            }
            if ($script:BadgeRot) { $script:BadgeRot.Angle = ($script:BadgeRot.Angle + 4) % 360 }
        }
        'sleepy' {
            if (($tk % 45) -eq 0 -and $script:ui.Badge.IsVisible) {
                $p = $script:ui.Badge.TranslatePoint((New-Object System.Windows.Point 70, 10), $script:ui.Root)
                $z = New-Object System.Windows.Controls.TextBlock
                $z.Text = 'z'; $z.FontWeight = 'Bold'; $z.FontSize = 14 + $rng.Next(0, 14)
                $z.Foreground = New-FunBrush $t.Accent
                $z.FontFamily = New-Object System.Windows.Media.FontFamily 'Georgia'
                Add-Particle $script:ui.FxTop $z $p.X $p.Y 0.6 -0.7 0 120 (1.0 / 120)
                $z.RenderTransform.Angle = -15
            }
            foreach ($L in $script:Letters) { $L.Rot.Angle = $L.Tilt + [Math]::Sin($tk * 0.035 + $L.Index * 0.6) * 3 }
        }
        'glow' {
            $fx = $script:ui.LogoCanvas.Effect
            if ($fx) { $fx.BlurRadius = 14 + [Math]::Sin($tk * 0.12) * 9 }
            foreach ($L in $script:Letters) { $L.El.Opacity = 1 }
            if ($rng.Next(0, 30) -eq 0 -and $script:Letters.Count -gt 0) { $script:Letters[$rng.Next(0, $script:Letters.Count)].El.Opacity = 0.55 }
        }
        'bubbles' {
            foreach ($L in $script:Letters) { $L.Tr.Y = [Math]::Sin($tk * 0.07 + $L.Index * 0.7) * 3 }
            $w = $script:ui.FxBack.ActualWidth; $h = $script:ui.FxBack.ActualHeight
            if ($w -gt 0 -and ($tk % 14) -eq 0 -and $script:Particles.Count -lt 30) {
                $e = New-Object System.Windows.Shapes.Ellipse
                $s = $rng.Next(10, 34); $e.Width = $s; $e.Height = $s
                $e.Fill = New-FunBrush ('#33' + $t.Palette[$rng.Next(0, $t.Palette.Count)].Substring(1))
                $e.Stroke = New-FunBrush '#66FFFFFF'; $e.StrokeThickness = 1.5
                Add-Particle $script:ui.FxBack $e ($rng.NextDouble() * $w) ($h + 10) 0 (-0.6 - $rng.NextDouble()) 0 2000
            }
        }
    }
    for ($i = $script:Particles.Count - 1; $i -ge 0; $i--) {
        $p = $script:Particles[$i]
        $p.Age++
        $p.X += $p.VX + $(if ($t.Effect -eq 'bubbles') { [Math]::Sin(($p.Age + $i) * 0.05) * 0.4 } else { 0 })
        $p.Y += $p.VY
        $p.Rot.Angle += $p.VR
        if ($p.Fade -gt 0) { $p.El.Opacity = [Math]::Max(0, 1 - $p.Age * $p.Fade) }
        [System.Windows.Controls.Canvas]::SetLeft($p.El, $p.X)
        [System.Windows.Controls.Canvas]::SetTop($p.El, $p.Y)
        $ch = $p.Canvas.ActualHeight
        if ($p.Age -gt $p.Life -or $p.Y -gt $ch + 20 -or $p.Y -lt -40) {
            $p.Canvas.Children.Remove($p.El)
            $script:Particles.RemoveAt($i)
        }
    }
}

$script:FxTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:FxTimer.Interval = [TimeSpan]::FromMilliseconds(40)
$script:FxTimer.Add_Tick({
        try { Update-Effects } catch {
            if (-not $script:FxErrorShown) { $script:FxErrorShown = $true; Write-FunLog "Effects error: $($_.Exception.Message)" 'Warn' }
        }
    })

#endregion

#region Sounds -----------------------------------------------------------------------------------
# All sounds are synthesized from the recipes below (no audio assets) and cached as WAV files in
# .\Sounds\<Theme>\. A recipe is a list of notes: "time dur wave f0 f1 vol attack release decay vibHz vibDepth".
# Waves: sin, sqr, tri, saw, pad (soft organ), bel (bell) and noi (noise; f0/f1 = low-pass cutoff).

$script:SoundVersion = 1
$script:FunSynthCode = @'
using System;
using System.IO;
using System.Globalization;

public static class FunSynth
{
    public const int Rate = 22050;

    static double P(string[] p, int i, double d)
    {
        if (i >= p.Length) return d;
        double v;
        return double.TryParse(p[i], NumberStyles.Float, CultureInfo.InvariantCulture, out v) ? v : d;
    }

    public static float[] Render(string spec, double length, bool loop, double echoDelay, double echoGain, double peak)
    {
        int n = Math.Max(1, (int)Math.Ceiling(length * Rate));
        float[] buf = new float[n];
        Random rng = new Random(20261214);
        foreach (string raw in (spec ?? "").Split(';'))
        {
            string[] p = raw.Split(new char[] { ' ', '\t', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            if (p.Length < 3) continue;
            double t = P(p, 0, 0), dur = P(p, 1, 0.1);
            string wave = p[2];
            double f0 = P(p, 3, 440), f1 = P(p, 4, f0), vol = P(p, 5, 0.5);
            double atk = P(p, 6, 0.005), rel = P(p, 7, 0.05), dec = P(p, 8, 0), vHz = P(p, 9, 0), vDep = P(p, 10, 0);
            int start = (int)Math.Round(t * Rate), len = (int)Math.Round(dur * Rate);
            int atkS = Math.Max(1, (int)(atk * Rate)), relS = Math.Max(1, (int)(rel * Rate));
            double ph = 0, ph2 = 0, lp = 0;
            for (int i = 0; i < len; i++)
            {
                double x = (double)i / len, tt = (double)i / Rate;
                double f = (f0 == f1 || f0 <= 0 || f1 <= 0) ? f0 : f0 * Math.Pow(f1 / f0, x);
                if (vDep != 0) f *= 1 + vDep * Math.Sin(2 * Math.PI * vHz * tt);
                ph += f / Rate; ph -= Math.Floor(ph);
                double s;
                switch (wave)
                {
                    case "sqr": s = ph < 0.5 ? 0.5 : -0.5; break;
                    case "tri": s = 4 * Math.Abs(ph - 0.5) - 1; break;
                    case "saw": s = 0.6 * (2 * ph - 1); break;
                    case "pad": s = 0.7 * (Math.Sin(2 * Math.PI * ph) + 0.3 * Math.Sin(4 * Math.PI * ph) + 0.15 * Math.Sin(6 * Math.PI * ph)); break;
                    case "bel":
                        ph2 += f * 2.76 / Rate; ph2 -= Math.Floor(ph2);
                        s = 0.75 * (Math.Sin(2 * Math.PI * ph) + 0.35 * Math.Sin(2 * Math.PI * ph2) * Math.Exp(-tt * 9));
                        break;
                    case "noi":
                        double a = 1 - Math.Exp(-2 * Math.PI * Math.Min(Math.Max(f, 20), Rate * 0.45) / Rate);
                        lp += a * ((rng.NextDouble() * 2 - 1) - lp);
                        s = lp * Math.Min(6.0, Math.Sqrt((2 - a) / a));
                        break;
                    default: s = Math.Sin(2 * Math.PI * ph); break;
                }
                double env = 1;
                if (i < atkS) env = (double)i / atkS;
                int left = len - i;
                if (left < relS) env *= (double)left / relS;
                if (dec > 0) env *= Math.Exp(-dec * tt);
                int idx = start + i;
                if (loop) { idx %= n; if (idx < 0) idx += n; }
                else if (idx >= n) break;
                if (idx >= 0) buf[idx] += (float)(s * vol * env);
            }
        }
        if (echoGain > 0 && echoDelay > 0)
        {
            int d = Math.Max(1, (int)(echoDelay * Rate));
            float[] dry = (float[])buf.Clone();
            for (int i = 0; i < n; i++)
            {
                for (int k = 1; k <= 3; k++)
                {
                    int j = i - d * k;
                    if (loop) { j %= n; if (j < 0) j += n; }
                    else if (j < 0) break;
                    buf[i] += (float)(dry[j] * Math.Pow(echoGain, k));
                }
            }
        }
        double max = 0;
        for (int i = 0; i < n; i++) max = Math.Max(max, Math.Abs(buf[i]));
        if (max > 0) { float g = (float)(peak / max); for (int i = 0; i < n; i++) buf[i] *= g; }
        if (!loop) { int fade = Math.Min(n, Rate / 200); for (int i = 0; i < fade; i++) buf[n - 1 - i] *= (float)i / fade; }
        return buf;
    }

    public static void WriteWav(string path, float[] data)
    {
        using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write))
        using (BinaryWriter w = new BinaryWriter(fs))
        {
            int bytes = data.Length * 2;
            w.Write(new char[] { 'R', 'I', 'F', 'F' }); w.Write(36 + bytes);
            w.Write(new char[] { 'W', 'A', 'V', 'E', 'f', 'm', 't', ' ' }); w.Write(16);
            w.Write((short)1); w.Write((short)1); w.Write(Rate); w.Write(Rate * 2); w.Write((short)2); w.Write((short)16);
            w.Write(new char[] { 'd', 'a', 't', 'a' }); w.Write(bytes);
            foreach (float v in data) { double c = Math.Max(-1.0, Math.Min(1.0, v)); w.Write((short)Math.Round(c * 32767)); }
        }
    }

    public static void Generate(string path, string spec, double length, bool loop, double echoDelay, double echoGain, double peak)
    {
        WriteWav(path, Render(spec, length, loop, echoDelay, echoGain, peak));
    }
}
'@

function Get-FunHz($Note) {
    $s = [string]$Note
    if ($s -match '^\d+(\.\d+)?$') { return [double]$s }
    if ($s -notmatch '^([A-Ga-g])([#b]?)(-?\d)$') { throw "Bad note '$s'" }
    $semi = @{ C = -9; D = -7; E = -5; F = -4; G = -2; A = 0; B = 2 }[$Matches[1]]
    if ($Matches[2] -eq '#') { $semi++ } elseif ($Matches[2] -eq 'b') { $semi-- }
    $semi += 12 * ([int]$Matches[3] - 4)
    return 440.0 * [Math]::Pow(2, $semi / 12.0)
}

function New-FunNote {
    param([double]$T, [double]$Dur, [string]$Wave, $F0, $F1, [double]$Vol = 0.5, [double]$Atk = 0.005, [double]$Rel = 0.05, [double]$Dec = 0, [double]$VibHz = 0, [double]$VibDepth = 0)
    $a = Get-FunHz $F0
    $b = if ($null -ne $F1 -and "$F1" -ne '') { Get-FunHz $F1 } else { $a }
    [string]::Format([System.Globalization.CultureInfo]::InvariantCulture,
        '{0:0.#####} {1:0.#####} {2} {3:0.###} {4:0.###} {5:0.####} {6:0.#####} {7:0.#####} {8:0.###} {9:0.###} {10:0.#####}',
        $T, $Dur, $Wave, $a, $b, $Vol, $Atk, $Rel, $Dec, $VibHz, $VibDepth)
}

function New-FunSeq {
    # Pattern tokens: note (C4), chord (C4+E4+G4), hold (C4*2), rest (-). '|' is only a visual bar marker.
    param([double]$Bpm, [double]$StepBeats, [string]$Pattern, [string]$Wave, [double]$Vol, [double]$Gate = 0.9,
        [double]$Atk = 0.005, [double]$Rel = 0.05, [double]$Dec = 0, [double]$Start = 0, [double]$VibHz = 0, [double]$VibDepth = 0)
    $step = 60.0 / $Bpm * $StepBeats
    $i = 0
    foreach ($tok in ($Pattern -split '\s+')) {
        if (-not $tok -or $tok -eq '|') { continue }
        if ($tok -ne '-') {
            $hold = 1.0
            if ($tok -match '^(.+)\*(\d+(\.\d+)?)$') { $tok = $Matches[1]; $hold = [double]$Matches[2] }
            foreach ($n in ($tok -split '\+')) { New-FunNote ($Start + $i * $step) ($step * $hold * $Gate) $Wave $n $null $Vol $Atk $Rel $Dec $VibHz $VibDepth }
        }
        $i++
    }
}

function New-FunDrums {
    # K kick, S snare, C clap, H hat, O open hat, B cowbell, T/t clock tick/tock, - rest.
    param([double]$Bpm, [double]$StepBeats, [string]$Pattern, [double]$Vol = 0.6, [double]$Start = 0)
    $step = 60.0 / $Bpm * $StepBeats
    $i = 0
    foreach ($ch in $Pattern.ToCharArray()) {
        if ($ch -eq ' ' -or $ch -eq '|') { continue }
        $t = $Start + $i * $step
        switch -CaseSensitive ([string]$ch) {
            'K' { New-FunNote $t 0.24 sin 150 42 $Vol 0.002 0.05 8 }
            'S' { New-FunNote $t 0.16 noi 5000 3000 ($Vol * 0.55) 0.001 0.05 16; New-FunNote $t 0.1 sin 200 160 ($Vol * 0.3) 0.001 0.04 22 }
            'C' { foreach ($o in 0, 0.011, 0.022) { New-FunNote ($t + $o) 0.12 noi 2600 2600 ($Vol * 0.45) 0.001 0.05 28 } }
            'H' { New-FunNote $t 0.04 noi 9000 9000 ($Vol * 0.22) 0.001 0.02 60 }
            'O' { New-FunNote $t 0.2 noi 8500 8500 ($Vol * 0.2) 0.001 0.08 12 }
            'B' { New-FunNote $t 0.22 sqr 545 545 ($Vol * 0.35) 0.001 0.05 14; New-FunNote $t 0.22 sqr 815 815 ($Vol * 0.3) 0.001 0.05 14 }
            'T' { New-FunNote $t 0.02 noi 7000 7000 ($Vol * 0.5) 0.001 0.01 90; New-FunNote $t 0.03 sin 2100 2100 ($Vol * 0.25) 0.001 0.02 80 }
            't' { New-FunNote $t 0.02 noi 4000 4000 ($Vol * 0.5) 0.001 0.01 90; New-FunNote $t 0.03 sin 1500 1500 ($Vol * 0.25) 0.001 0.02 80 }
        }
        $i++
    }
}

function New-FunSnd {
    param([object[]]$Notes, [double]$Len, [double]$Echo = 0, [double]$EchoGain = 0, [double]$Peak = 0.85, [switch]$Loop)
    @{ Spec = (@($Notes) -join ';'); Len = $Len; Echo = $Echo; EchoGain = $EchoGain; Peak = $Peak; Loop = [bool]$Loop }
}

function Get-FunSoundRecipes {
    # Every theme: click, go, stop, ok, error, themeSwitch, music (seamless loop) and ambient1..N.
    param([string]$Theme)
    $s = [ordered]@{}
    switch ($Theme) {
        'Business' {
            # Calm, polite office: marimba blips and an elevator-jazz loop (100 bpm, Cmaj7 Fmaj7 Dm7 G7).
            $s.click = New-FunSnd @(New-FunNote 0 0.1 bel E6 $null 0.6 0.001 0.03 30) 0.12
            $s.go = New-FunSnd @((New-FunNote 0 0.16 bel G5 $null 0.5 0.001 0.05 16), (New-FunNote 0.08 0.28 bel C6 $null 0.5 0.001 0.08 10)) 0.4
            $s.stop = New-FunSnd @((New-FunNote 0 0.16 bel C6 $null 0.5 0.001 0.05 16), (New-FunNote 0.08 0.28 bel G5 $null 0.5 0.001 0.08 10)) 0.4
            $s.ok = New-FunSnd @((New-FunNote 0 0.6 bel C6 $null 0.4 0.001 0.1 6), (New-FunNote 0 0.6 bel E6 $null 0.3 0.001 0.1 6)) 0.75 0.12 0.25
            $s.error = New-FunSnd @((New-FunNote 0 0.18 tri A3 $null 0.5 0.005 0.05 6), (New-FunNote 0.16 0.3 tri F3 $null 0.5 0.005 0.1 5)) 0.5
            $s.themeSwitch = New-FunSnd @(New-FunSeq 100 0.25 'C5 E5 G5 C6' bel 0.4 2 0.001 0.1 8) 0.8 0.15 0.3
            $s.music = New-FunSnd @(
                New-FunSeq 100 4 'C4+E4+G4+B4 F3+A3+C4+E4 D4+F4+A4+C5 G3+B3+D4+F4' tri 0.07 0.98 0.25 0.4
                New-FunSeq 100 1 'C3 E3 G3 A3 | F2 A2 C3 E3 | D3 F3 A3 C3 | G2 B2 D3 F3' sin 0.32 0.85 0.01 0.08 2
                New-FunSeq 100 0.5 'E5 - G5 - B5 - A5 G5 | A5 - C6 - - E5 - - | F5 - A5 - C6 - B5 A5 | G5 - - D5 - F5 - B4' bel 0.16 1.6 0.002 0.2 5
                New-FunDrums 100 0.5 '-H-H-H-H -H-H-H-H -H-H-H-H -H-H-H-H' 0.35
            ) 9.6 0.3 0.18 0.8 -Loop
            $r = New-Object System.Random 11
            $s.ambient1 = New-FunSnd @(for ($i = 0; $i -lt 14; $i++) { New-FunNote ($i * 0.11 + $r.NextDouble() * 0.05) 0.025 noi (2500 + $r.Next(2000)) $null 0.5 0.001 0.01 70 }) 1.8 0 0 0.5
            $s.ambient2 = New-FunSnd @((New-FunNote 0 0.5 bel D6 $null 0.4 0.001 0.1 6), (New-FunNote 0.18 0.7 bel A5 $null 0.4 0.001 0.2 5)) 1.0 0.2 0.3 0.6
            $s.ambient3 = New-FunSnd @((New-FunNote 0 1.5 bel F5 $null 0.5 0.001 0.4 2.5), (New-FunNote 0 1.5 bel A5 $null 0.3 0.001 0.4 2.5)) 1.6 0 0 0.6
            $s.ambient4 = New-FunSnd @((New-FunNote 0 0.35 noi 800 3000 0.3 0.05 0.15), (New-FunNote 0.35 0.35 noi 2200 900 0.3 0.05 0.15)) 0.8 0 0 0.45
        }
        'Flourescent' {
            # Neon arcade: square-wave zaps and a synthwave loop (120 bpm, Am F C G).
            $s.click = New-FunSnd @(New-FunNote 0 0.06 sqr 1400 500 0.4 0.001 0.02 15) 0.08
            $s.go = New-FunSnd @((New-FunNote 0 0.25 sqr 300 1500 0.3 0.002 0.05), (New-FunNote 0 0.25 sqr 450 2250 0.15 0.002 0.05)) 0.3
            $s.stop = New-FunSnd @(New-FunNote 0 0.3 sqr 1500 200 0.35 0.002 0.08) 0.35
            $s.ok = New-FunSnd @((New-FunNote 0 0.07 sqr B5 $null 0.35), (New-FunNote 0.07 0.3 sqr E6 $null 0.35 0.001 0.1 8)) 0.4
            $s.error = New-FunSnd @((New-FunNote 0 0.35 saw 110 $null 0.5 0.005 0.08 0 30 0.05), (New-FunNote 0 0.35 saw 116 $null 0.4 0.005 0.08)) 0.4
            $s.themeSwitch = New-FunSnd @((New-FunNote 0 0.25 sqr 2400 300 0.3), (New-FunSeq 120 1 'A4+C5+E5' saw 0.15 0.4 0.01 0.2 4 0.1)) 0.7 0.12 0.35
            $chords = @(@('A3', 'C4', 'E4', 'A4'), @('F3', 'A3', 'C4', 'F4'), @('C4', 'E4', 'G4', 'C5'), @('G3', 'B3', 'D4', 'G4'))
            $order = 0, 1, 2, 3, 2, 1, 0, 1, 2, 3, 2, 3, 1, 2, 3, 2
            $arp = foreach ($ch in $chords) { foreach ($o in $order) { $ch[$o] } }
            $s.music = New-FunSnd @(
                New-FunSeq 120 0.25 ($arp -join ' ') saw 0.12 0.8 0.003 0.03 6
                New-FunSeq 120 0.5 'A1 A2 A1 A2 A1 A2 A1 A2 | F1 F2 F1 F2 F1 F2 F1 F2 | C2 C3 C2 C3 C2 C3 C2 C3 | G1 G2 G1 G2 G1 G2 G1 G2' sqr 0.22 0.7 0.003 0.03 4
                New-FunSeq 120 4 'A3+C4+E4 F3+A3+C4 C4+E4+G4 G3+B3+D4' saw 0.04 1 0.3 0.3
                New-FunDrums 120 0.25 'K-H-S-H-K-H-S-H-K-H-S-H-K-H-S-H-K-H-S-H-K-H-S-H-K-H-S-H-K-HKS-H-' 0.7
            ) 8 0.375 0.22 0.8 -Loop
            $r = New-Object System.Random 22
            $s.ambient1 = New-FunSnd @((New-FunNote 0 1.6 saw 60 $null 0.3 0.1 0.3 0 8 0.01), (New-FunNote 0 1.6 saw 120 $null 0.12 0.1 0.3), (New-FunNote 0.6 0.05 noi 6000 $null 0.3)) 1.7 0 0 0.4
            $s.ambient2 = New-FunSnd @(New-FunNote 0 0.22 sqr 2200 180 0.35 0.001 0.05) 0.6 0.1 0.4 0.55
            $s.ambient3 = New-FunSnd @(for ($i = 0; $i -lt 6; $i++) { New-FunNote ($i * 0.06) 0.05 sqr (@('C6', 'E6', 'G6', 'C7')[$r.Next(4)]) $null 0.3 }) 0.45 0 0 0.5
            $s.ambient4 = New-FunSnd @(for ($i = 0; $i -lt 10; $i++) { New-FunNote ($i * 0.035) 0.02 sqr (200 + $r.Next(3000)) $null 0.3 0.001 0.005 }) 0.4 0 0 0.45
        }
        'Chillax' {
            # Pastel calm: bubbles and bells over a slow pad loop (70 bpm, Fmaj7 Em7 Dm7 Cmaj7).
            $s.click = New-FunSnd @(New-FunNote 0 0.07 sin 350 900 0.6 0.002 0.02 20) 0.09
            $s.go = New-FunSnd @((New-FunNote 0 0.5 bel C6 $null 0.4 0.001 0.1 8), (New-FunNote 0.1 0.6 bel G6 $null 0.35 0.001 0.15 7)) 0.8 0.18 0.3
            $s.stop = New-FunSnd @((New-FunNote 0 0.5 bel G5 $null 0.4 0.001 0.1 8), (New-FunNote 0.1 0.6 bel C5 $null 0.4 0.001 0.15 7)) 0.8 0.18 0.3
            $s.ok = New-FunSnd @(New-FunSeq 160 0.5 'E6 G6 B6' bel 0.3 5 0.001 0.3 5) 1.3 0.2 0.3
            $s.error = New-FunSnd @((New-FunNote 0 0.4 sin E3 $null 0.5 0.02 0.1 4), (New-FunNote 0 0.4 sin Eb3 $null 0.4 0.02 0.1 4)) 0.5
            $s.themeSwitch = New-FunSnd @(New-FunSeq 240 0.2 'C5 D5 E5 G5 A5 C6' bel 0.3 8 0.001 0.2 6) 1.0 0.2 0.3
            $s.music = New-FunSnd @(
                New-FunSeq 70 4 'F3+A3+C4+E4 E3+G3+B3+D4 D3+F3+A3+C4 C3+E3+G3+B3' pad 0.08 1.15 1.0 1.2
                New-FunSeq 70 4 'F2 E2 D2 C2' sin 0.3 1 0.3 0.8
                New-FunSeq 70 1 'A5 - C6 - | G5 - B5 - | F5 - A5 E5 | E5 - G5 -' bel 0.15 1.6 0.002 0.3 2.5
                New-FunDrums 70 0.5 'HHHHHHHH HHHHHHHH HHHHHHHH HHHHHHHH' 0.18
            ) (16 * 60 / 70) 0.43 0.3 0.75 -Loop
            $r = New-Object System.Random 33
            $s.ambient1 = New-FunSnd @(for ($i = 0; $i -lt 6; $i++) { $f = 300 + $r.Next(400); New-FunNote ($i * 0.2 + $r.NextDouble() * 0.1) 0.07 sin $f ($f * 2.5) 0.5 0.002 0.02 20 }) 1.4 0 0 0.55
            $pent = @('C6', 'D6', 'E6', 'G6', 'A6', 'C7')
            $s.ambient2 = New-FunSnd @(for ($i = 0; $i -lt 6; $i++) { New-FunNote ($i * 0.3 + $r.NextDouble() * 0.2) 1.2 bel $pent[$r.Next($pent.Count)] $null 0.3 0.001 0.3 3 }) 3.2 0.2 0.3 0.55
            $s.ambient3 = New-FunSnd @((New-FunNote 0 3 noi 400 1200 0.5 1.4 1.5), (New-FunNote 0.3 2.8 noi 1100 500 0.3 1.2 1.4)) 3.2 0 0 0.45
            $s.ambient4 = New-FunSnd @((New-FunNote 0 0.08 sin 2800 3600 0.3), (New-FunNote 0.12 0.08 sin 2800 3600 0.3), (New-FunNote 0.24 0.08 sin 2800 3600 0.3), (New-FunNote 0.4 0.14 sin 3400 2600 0.3 0.005 0.05 0 30 0.02)) 0.9 0 0 0.5
        }
        'Friday' {
            # Party! Cowbell, horns, confetti and a four-on-the-floor loop (124 bpm, C G Am F).
            $s.click = New-FunSnd @(New-FunDrums 120 1 'B' 1) 0.25
            $s.go = New-FunSnd @((New-FunNote 0 0.35 saw 300 620 0.4 0.01 0.05 0 18 0.03), (New-FunNote 0.33 0.25 saw 620 $null 0.4 0.005 0.1 0 18 0.03)) 0.62
            $s.stop = New-FunSnd @((New-FunNote 0 0.18 noi 3000 400 0.6 0.002 0.04), (New-FunNote 0 0.18 saw 600 100 0.25 0.002 0.04)) 0.25
            $s.ok = New-FunSnd @((New-FunNote 0 0.1 sqr G4 $null 0.3), (New-FunSeq 120 1 'C5+E5+G5' saw 0.2 1.2 0.005 0.2 3 0.12)) 0.9 0.15 0.3
            $s.error = New-FunSnd @((New-FunNote 0 0.3 saw Bb3 $null 0.35 0.02 0.05 0 5 0.02), (New-FunNote 0.32 0.3 saw A3 $null 0.35 0.02 0.05 0 5 0.02), (New-FunNote 0.64 0.3 saw Ab3 $null 0.35 0.02 0.05 0 5 0.02), (New-FunNote 0.96 0.8 saw G3 $null 0.35 0.02 0.3 0 6 0.03)) 1.8
            $horn = foreach ($b in @(@(0, 0.14), @(0.18, 0.14), @(0.36, 0.5))) { New-FunNote $b[0] $b[1] saw 466 $null 0.3 0.01 0.03 0 7 0.01; New-FunNote $b[0] $b[1] saw 471 $null 0.3 0.01 0.03; New-FunNote $b[0] $b[1] saw 233 $null 0.25 0.01 0.03 }
            $s.themeSwitch = New-FunSnd @($horn) 1.0
            $s.music = New-FunSnd @(
                New-FunDrums 124 0.25 'K---K---K---K---K---K---K---K---K---K---K---K---K---K---K---K---' 0.9
                New-FunDrums 124 0.25 '----C-------C-------C-------C-------C-------C-------C-------C---' 0.7
                New-FunDrums 124 0.25 '--O---O---O---O---O---O---O---O---O---O---O---O---O---O---O---O-' 0.6
                New-FunDrums 124 0.25 '-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H-H' 0.35
                New-FunSeq 124 0.5 '- C3 - C3 - C3 - C3 | - G2 - G2 - G2 - G2 | - A2 - A2 - A2 - A2 | - F2 - F2 - F2 - F2' sqr 0.24 0.6 0.003 0.03 3
                New-FunSeq 124 0.5 '- C4+E4+G4 - - - C4+E4+G4 - - | - B3+D4+G4 - - - B3+D4+G4 - - | - C4+E4+A4 - - - C4+E4+A4 - - | - C4+F4+A4 - - - C4+F4+A4 - -' saw 0.05 0.35 0.003 0.03
                New-FunSeq 124 0.5 'G5 E5 G5 A5 G5 E5 D5 C5 | D5 - B4 D5 G5 - D5 B4 | C5 E5 A5 G5 E5 - C5 E5 | F5 A5 C6 A5 G5 F5 E5 D5' sqr 0.09 0.7 0.003 0.03 2
            ) (16 * 60 / 124) 0.363 0.2 0.85 -Loop
            $r = New-Object System.Random 44
            $s.ambient1 = New-FunSnd @((New-FunNote 0 1.4 noi 1500 2200 0.5 0.3 0.6 0 7 0.3), (New-FunNote 0.5 0.4 sin 1800 2400 0.15 0.02 0.1 0 25 0.05)) 1.6 0 0 0.55
            $s.ambient2 = New-FunSnd @(for ($i = 0; $i -lt 8; $i++) { $t = $i * 0.1 + $r.NextDouble() * 0.06; New-FunNote $t 0.04 noi 3500 $null 0.5 0.001 0.02 40; New-FunNote $t 0.08 sin (500 + $r.Next(300)) 1600 0.3 0.001 0.03 20 }) 1.1 0 0 0.55
            $s.ambient3 = New-FunSnd @(New-FunNote 0 0.6 sin 1800 2400 0.4 0.01 0.1 0 25 0.08) 0.7 0 0 0.5
            $s.ambient4 = New-FunSnd @($horn) 1.0 0 0 0.6
            $s.ambient5 = New-FunSnd @((New-FunNote 0 0.4 tri 350 800 0.45 0.02 0.05 0 6 0.02), (New-FunNote 0.38 0.35 tri 800 600 0.45 0.01 0.15 0 6 0.02)) 0.8 0.12 0.25 0.55
        }
        'Monday' {
            # Sleepy: muffled thuds, yawns, snores and a slow detuned drone (56 bpm, Am F Dm E).
            $s.click = New-FunSnd @((New-FunNote 0 0.12 sin 110 60 0.6 0.002 0.04 16), (New-FunNote 0 0.05 noi 300 $null 0.2 0.001 0.02 40)) 0.15
            $s.go = New-FunSnd @((New-FunNote 0 0.25 tri C4 $null 0.4 0.02 0.08 4), (New-FunNote 0.3 0.35 tri D4 $null 0.4 0.02 0.12 4)) 0.7
            $s.stop = New-FunSnd @((New-FunNote 0 0.3 tri D4 $null 0.4 0.02 0.1 3), (New-FunNote 0.3 0.6 tri A3 $null 0.4 0.02 0.3 3)) 1.0
            $s.ok = New-FunSnd @((New-FunNote 0 0.2 tri E4 $null 0.4 0.02 0.08 3), (New-FunNote 0.3 0.3 tri E4 $null 0.35 0.02 0.12 3)) 0.7
            $s.error = New-FunSnd @(New-FunNote 0 0.5 saw 70 $null 0.4 0.01 0.1 3) 0.6
            $yawn = @((New-FunNote 0 1.2 tri 520 180 0.45 0.2 0.4 0 5 0.03), (New-FunNote 0 1.2 noi 800 300 0.15 0.2 0.4))
            $s.themeSwitch = New-FunSnd $yawn 1.4
            $s.music = New-FunSnd @(
                New-FunSeq 56 8 'A1 A1' sin 0.25 1.2 1.5 1.5
                New-FunSeq 56 8 '55.6 55.6' sin 0.2 1.2 1.5 1.5
                New-FunSeq 56 4 'A2+C3+E3 F2+A2+C3 D3+F3+A3 E2+G#2+B2' pad 0.06 1.15 1.5 1.5
                New-FunSeq 56 2 'E4 C4 D4 - C4 B3 A3 -' tri 0.12 1.4 0.25 0.6 0.8
                New-FunDrums 56 1 'TtTtTtTtTtTtTtTt' 0.25
            ) (16 * 60 / 56) 0.5 0.25 0.7 -Loop
            $s.ambient1 = New-FunSnd $yawn 1.4 0 0 0.5
            $s.ambient2 = New-FunSnd @((New-FunNote 0 1.2 noi 400 $null 0.5 0.6 0.5 0 30 0.3), (New-FunNote 0 1.2 saw 85 $null 0.15 0.6 0.5), (New-FunNote 1.3 0.8 noi 1500 $null 0.15 0.2 0.5)) 2.3 0 0 0.5
            $s.ambient3 = New-FunSnd @((New-FunNote 0 0.5 noi 300 2500 0.5 0.05 0.1 0 25 0.4), (New-FunNote 0.6 0.5 tri 300 220 0.3 0.05 0.3)) 1.2 0 0 0.5
            $s.ambient4 = New-FunSnd @(New-FunDrums 120 1 'TtTtTtTt' 0.6) 4.1 0 0 0.45
            $s.ambient5 = New-FunSnd @(New-FunNote 0 1.0 noi 900 300 0.4 0.2 0.6) 1.1 0 0 0.45
        }
    }
    return $s
}

function Get-FunSoundRoot {
    if ($script:SoundRoot) { return $script:SoundRoot }
    foreach ($cand in @((Join-Path $script:Root 'Sounds'), (Join-Path $env:LOCALAPPDATA 'JennifersFunbench\Sounds'))) {
        try {
            if (-not (Test-Path $cand)) { $null = New-Item -ItemType Directory -Path $cand -Force }
            $probe = Join-Path $cand '.probe'
            [System.IO.File]::WriteAllText($probe, 'ok')
            Remove-Item -LiteralPath $probe -Force
            $script:SoundRoot = $cand
            return $cand
        } catch { }
    }
    return $null
}

function Get-FunSoundFiles {
    # Returns @{ name = wav path } for a theme, generating the WAV files when missing or out of date.
    param([string]$Theme)
    if (-not $script:SoundOk) { return @{} }
    if ($script:SoundFiles.ContainsKey($Theme)) { return $script:SoundFiles[$Theme] }
    $files = @{}
    try {
        $root = Get-FunSoundRoot
        if (-not $root) { throw 'no writable Sounds folder' }
        $dir = Join-Path $root $Theme
        if (-not (Test-Path $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
        $recipes = Get-FunSoundRecipes $Theme
        $sb = New-Object System.Text.StringBuilder
        foreach ($k in $recipes.Keys) { $r = $recipes[$k]; $null = $sb.Append("$k|$($r.Len)|$($r.Loop)|$($r.Echo)|$($r.EchoGain)|$($r.Peak)|$($r.Spec)`n") }
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { $hash = [BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($sb.ToString()))).Replace('-', '').Substring(0, 16) } finally { $sha.Dispose() }
        $stamp = "v$script:SoundVersion-$hash"
        $stampFile = Join-Path $dir 'recipes.version'
        $fresh = (Test-Path $stampFile) -and ([System.IO.File]::ReadAllText($stampFile).Trim() -eq $stamp)
        $made = 0
        foreach ($k in $recipes.Keys) {
            $f = Join-Path $dir "$k.wav"
            if (-not $fresh -or -not (Test-Path $f)) {
                $r = $recipes[$k]
                [FunSynth]::Generate($f, $r.Spec, $r.Len, $r.Loop, $r.Echo, $r.EchoGain, $r.Peak)
                $made++
            }
            $files[$k] = $f
        }
        [System.IO.File]::WriteAllText($stampFile, $stamp)
        if ($made) { Write-FunLog "Sounds: generated $made file(s) for $Theme in $dir" }
    } catch {
        Write-FunLog "Sounds for ${Theme} unavailable: $($_.Exception.Message)" 'Warn'
    }
    $script:SoundFiles[$Theme] = $files
    return $files
}

function Initialize-FunSound {
    $script:SoundFiles = @{}
    $script:SoundPlays = 0
    $script:SoundOk = $false
    $script:Muted = [bool]$Mute
    try {
        if (-not ('FunSynth' -as [type])) { Add-Type -TypeDefinition $script:FunSynthCode -Language CSharp }
        $script:SndPool = @(for ($i = 0; $i -lt 6; $i++) { New-Object System.Windows.Media.MediaPlayer })
        $script:SndNext = 0
        $script:MusicPlayer = New-Object System.Windows.Media.MediaPlayer
        $script:MusicPlayer.Add_MediaEnded({ $script:MusicPlayer.Position = [TimeSpan]::Zero; $script:MusicPlayer.Play() })
        foreach ($p in @($script:SndPool) + $script:MusicPlayer) {
            $p.Add_MediaFailed({
                    param($s, $e)
                    if (-not $script:SoundFailShown) { $script:SoundFailShown = $true; Write-FunLog "Sound playback failed: $($e.ErrorException.Message)" 'Warn' }
                })
        }
        $script:AmbientTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:AmbientTimer.Add_Tick({ Invoke-FunAmbient })
        $script:SoundOk = $true
    } catch {
        Write-FunLog "Sound disabled: $($_.Exception.Message)" 'Warn'
    }
    if ($script:Muted) { Write-FunLog 'Sound muted for this session (-Mute).' }
}

function Get-FunVolume([string]$Kind) {
    if ($script:SelfTestMode) { return 0.0 }
    $v = if ($Kind -eq 'Music') { $script:Settings.MusicVolume } else { $script:Settings.EffectsVolume }
    return [Math]::Max(0.0, [Math]::Min(1.0, [double]$v))
}

function Start-FunSoundFile([string]$Path, [double]$Volume) {
    if (-not $Path -or -not $script:SoundOk) { return }
    try {
        $p = $script:SndPool[$script:SndNext]
        $script:SndNext = ($script:SndNext + 1) % $script:SndPool.Count
        $p.Open((New-Object System.Uri $Path))
        $p.Volume = $Volume
        $p.Play()
        $script:SoundPlays++
    } catch {
        if (-not $script:SoundFailShown) { $script:SoundFailShown = $true; Write-FunLog "Sound playback failed: $($_.Exception.Message)" 'Warn' }
    }
}

function Invoke-FunSound {
    # Plays a themed effect (click, go, stop, ok, error, themeSwitch or ambientN). -Force ignores the Click sounds toggle.
    param([string]$Name, [switch]$Force)
    if (-not $script:SoundOk -or $script:Muted) { return }
    if (-not $Force -and -not $script:Settings.Sounds) { return }
    $f = (Get-FunSoundFiles ([string]$script:Settings.Theme))[$Name]
    if ($f) { Start-FunSoundFile $f (Get-FunVolume 'Effects') }
}

function Update-FunMusic {
    if (-not $script:SoundOk) { return }
    if ($script:Muted -or -not $script:Settings.Music) {
        $script:MusicPlayer.Stop()
        $script:MusicPath = $null
        return
    }
    $f = (Get-FunSoundFiles ([string]$script:Settings.Theme))['music']
    if (-not $f) { return }
    if ($f -ne $script:MusicPath) { $script:MusicPlayer.Open((New-Object System.Uri $f)); $script:MusicPath = $f }
    $script:MusicPlayer.Volume = Get-FunVolume 'Music'
    $script:MusicPlayer.Play()
}

function Invoke-FunAmbient {
    if (-not $script:SoundOk -or $script:Muted) { return }
    $files = Get-FunSoundFiles ([string]$script:Settings.Theme)
    $names = @($files.Keys | Where-Object { $_ -like 'ambient*' })
    if ($names.Count) { Start-FunSoundFile $files[$names[$script:Rng.Next($names.Count)]] (0.8 * (Get-FunVolume 'Effects')) }
    $script:AmbientTimer.Interval = [TimeSpan]::FromSeconds($(if ($script:SelfTestMode) { 0.2 } else { 8 + $script:Rng.Next(33) }))
}

function Update-FunAmbient {
    if (-not $script:SoundOk) { return }
    if ($script:Muted -or -not $script:Settings.Ambient) { $script:AmbientTimer.Stop(); return }
    if (-not $script:AmbientTimer.IsEnabled) {
        $script:AmbientTimer.Interval = [TimeSpan]::FromSeconds($(if ($script:SelfTestMode) { 0.2 } else { 4 + $script:Rng.Next(10) }))
        $script:AmbientTimer.Start()
    }
}

function Update-FunSoundTheme([string]$Name) {
    if (-not $script:SoundOk) { return }
    $prev = $script:SoundTheme
    $script:SoundTheme = $Name
    $null = Get-FunSoundFiles $Name
    Update-FunMusic
    Update-FunAmbient
    if ($prev -and $prev -ne $Name) { Invoke-FunSound 'themeSwitch' }
}

function Set-FunSoundOptions {
    # Copies the Settings panel sound controls into $script:Settings and applies them right away.
    $ui = $script:ui
    if (-not $ui.SetSounds) { return }
    $script:Settings.Sounds = [bool]$ui.SetSounds.IsChecked
    $script:Settings.Music = [bool]$ui.SetMusic.IsChecked
    $script:Settings.Ambient = [bool]$ui.SetAmbient.IsChecked
    $script:Settings.EffectsVolume = [Math]::Round([double]$ui.SetFxVolume.Value, 2)
    $script:Settings.MusicVolume = [Math]::Round([double]$ui.SetMusicVolume.Value, 2)
    if (-not $script:SoundOk) { return }
    Update-FunMusic
    Update-FunAmbient
}

function Stop-FunSound {
    if (-not $script:SoundOk) { return }
    $script:AmbientTimer.Stop()
    $script:MusicPlayer.Stop()
    foreach ($p in $script:SndPool) { try { $p.Stop() } catch { } }
}

#endregion

#region Plugin host ------------------------------------------------------------------------------
# A plugin is a PowerShell module in .\Modules\<Name>\ exporting:
#   Get-FunbenchPlugin                -> hashtable: Name, DisplayName, Description, Views, DefaultView, Settings (schema)
#   New-FunbenchContent -Context $ctx -> a WPF UIElement for the work area
# Plugins register shelf actions in $ctx.Actions (OK, Go, Stop, Analyze, Visualize, P1..P4, Filter)
# and captions in $ctx.Labels (same keys, plus '<Key>.Tip' for tooltips).

$script:ShelfKeys = @('OK', 'Go', 'Stop', 'Analyze', 'Visualize', 'P1', 'P2', 'P3', 'P4')
$script:ShelfDefaults = @{ OK = 'OK'; Go = 'GO'; Stop = 'STOP'; Analyze = 'Analyze'; Visualize = 'Visualize'; P1 = 'Slot 1'; P2 = 'Slot 2'; P3 = 'Slot 3'; P4 = 'Slot 4' }
$script:ShelfTipDefaults = @{
    OK = 'Confirm or run the main action of this view.'; Go = 'Start the main job of this work area.'
    Stop = 'Stop the running background task.'; Analyze = 'Take a closer look at the results.'; Visualize = 'Show the results as a picture.'
    P1 = 'Extra action.'; P2 = 'Extra action.'; P3 = 'Extra action.'; P4 = 'Extra action.'
}
$script:ShelfButtons = @{ OK = 'BtnOk'; Go = 'BtnGo'; Stop = 'BtnStop'; Analyze = 'BtnAnalyze'; Visualize = 'BtnVisualize'; P1 = 'BtnP1'; P2 = 'BtnP2'; P3 = 'BtnP3'; P4 = 'BtnP4' }
$script:ShelfLabels = @{ OK = 'LblOk'; Go = 'LblGo'; Stop = 'LblStop'; Analyze = 'LblAnalyze'; Visualize = 'LblVisualize'; P1 = 'LblP1'; P2 = 'LblP2'; P3 = 'LblP3'; P4 = 'LblP4' }
$script:Plugins = New-Object System.Collections.ObjectModel.ObservableCollection[object]
$script:SelfTestOverrides = @{}
$script:CurrentPlugin = $null
$script:Job = $null

function Import-FunbenchPlugins {
    $script:Plugins.Clear()
    $modRoot = Join-Path $script:Root 'Modules'
    if (-not (Test-Path $modRoot)) { Write-FunLog "No Modules folder at $modRoot" 'Warn'; return }
    foreach ($dir in Get-ChildItem -Path $modRoot -Directory | Sort-Object Name) {
        $file = $null
        foreach ($ext in @('psd1', 'psm1')) {
            $f = Join-Path $dir.FullName "$($dir.Name).$ext"
            if (Test-Path $f) { $file = $f; break }
        }
        if (-not $file) { continue }
        try {
            $mod = Import-Module $file -Force -PassThru -DisableNameChecking -ErrorAction Stop | Select-Object -First 1
            $getCmd = $mod.ExportedCommands['Get-FunbenchPlugin']
            $newCmd = $mod.ExportedCommands['New-FunbenchContent']
            if (-not $getCmd -or -not $newCmd) { Write-FunLog "$($dir.Name): missing Get-FunbenchPlugin / New-FunbenchContent" 'Warn'; continue }
            $info = & $getCmd
            if (-not $info.Name) { $info.Name = $dir.Name }
            if (-not $info.DisplayName) { $info.DisplayName = $info.Name }
            if (-not $info.Views) { $info.Views = @('Default') }
            if (-not $info.DefaultView) { $info.DefaultView = @($info.Views)[0] }
            if (-not $info.Settings) { $info.Settings = @() }
            $script:Plugins.Add([pscustomobject]@{
                    Name = $info.Name; DisplayName = $info.DisplayName; Description = [string]$info.Description
                    Views = @($info.Views); DefaultView = $info.DefaultView; Schema = @($info.Settings)
                    Module = $mod; NewCommand = $newCmd; Path = $file
                })
            Write-FunLog "Plugin loaded: $($info.DisplayName) ($file)"
        } catch {
            Write-FunLog "Plugin $($dir.Name) failed to load: $($_.Exception.Message)" 'Error'
        }
    }
}

function Get-FunPlugin([string]$Name) {
    foreach ($p in $script:Plugins) { if ($p.Name -eq $Name) { return $p } }
    return $null
}

function Get-PluginSettings {
    param($Plugin)
    $eff = @{ View = $Plugin.DefaultView }
    foreach ($s in $Plugin.Schema) { $eff[$s.Name] = $s.Default }
    $stored = $script:Settings.Plugins[$Plugin.Name]
    if ($stored -is [System.Collections.IDictionary]) { foreach ($k in @($stored.Keys)) { $eff[$k] = $stored[$k] } }
    $ovr = $script:SelfTestOverrides[$Plugin.Name]
    if ($ovr -is [System.Collections.IDictionary]) { foreach ($k in $ovr.Keys) { $eff[$k] = $ovr[$k] } }
    if ($Plugin.Views -notcontains $eff.View) { $eff.View = $Plugin.DefaultView }
    return $eff
}

function Set-PluginSetting {
    param($Plugin, [string]$Name, $Value)
    if (-not ($script:Settings.Plugins -is [System.Collections.IDictionary])) { $script:Settings.Plugins = [ordered]@{} }
    if (-not ($script:Settings.Plugins[$Plugin.Name] -is [System.Collections.IDictionary])) { $script:Settings.Plugins[$Plugin.Name] = [ordered]@{} }
    $script:Settings.Plugins[$Plugin.Name][$Name] = $Value
}

function New-PluginContext {
    param($Plugin)
    $dataRoot = Join-Path (Join-Path $script:Root 'Data') $Plugin.Name
    return @{
        Name                 = $Plugin.Name
        Settings             = Get-PluginSettings $Plugin
        Theme                = $script:CurrentTheme
        ThemeName            = $script:CurrentTheme.Name
        Resources            = $script:Window.Resources
        Window               = $script:Window
        Actions              = @{}
        Labels               = @{}
        SelfTest             = $script:SelfTestMode
        ScriptRoot           = $script:Root
        DataRoot             = $dataRoot
        RebuildOnThemeChange = $false
        Log                  = { param([string]$Message, [string]$Level = 'Info') Write-FunLog $Message $Level }
        Status               = { param([string]$Message) Set-FunStatus $Message }
        RunAsync             = { param($Work, $Arguments, $OnDone, $OnProgress) Start-FunbenchAsync -Work $Work -Arguments $Arguments -OnDone $OnDone -OnProgress $OnProgress }
        CancelAsync          = { Stop-FunbenchAsync }
        IsBusy               = { [bool]$script:Job }
        Confirm              = {
            param([string]$Message, [string]$Title = "Jennifer's Funbench")
            if ($script:SelfTestMode) { Write-FunLog "Confirm (auto-no in SelfTest): $Message"; return $false }
            return ([System.Windows.MessageBox]::Show($script:Window, $Message, $Title, 'YesNo', 'Question') -eq 'Yes')
        }
        Style                = { param($Element, [string]$Key) $Element.Style = $script:Window.FindResource($Key) }
        Bind                 = { param($Element, $Property, [string]$Key) $Element.SetResourceReference($Property, $Key) }
        Brush                = { param([string]$Key) $script:Window.Resources[$Key] }
        Tip                  = { param($Element, [string]$Title, [string]$Text) Set-FunTip $Element $Title $Text }
        SaveSetting          = {
            param([string]$Name, $Value)
            $p = $script:CurrentPlugin.Info
            Set-PluginSetting $p $Name $Value
            Save-FunSettings
        }
        Rebuild              = { $null = $script:Window.Dispatcher.BeginInvoke([Action] { Show-WorkArea }) }
        SetView              = {
            param([string]$View)
            $script:PendingView = $View
            $null = $script:Window.Dispatcher.BeginInvoke([Action] { $script:ui.ViewCombo.SelectedItem = $script:PendingView })
        }
    }
}

function Show-WorkArea {
    if (-not $script:CurrentPlugin) { return }
    Stop-FunbenchAsync -Kill
    $p = $script:CurrentPlugin.Info
    $ctx = New-PluginContext $p
    $script:CurrentPlugin.Context = $ctx
    $content = $null
    try {
        $out = & $p.NewCommand -Context $ctx
        foreach ($o in @($out)) { if ($o -is [System.Windows.UIElement]) { $content = $o } }
        if (-not $content) { throw "New-FunbenchContent returned no UIElement" }
    } catch {
        Write-FunLog "$($p.DisplayName) failed to build content: $($_.Exception.Message)" 'Error'
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = "Oops! $($p.DisplayName) tripped over its shoelaces.`n`n$($_.Exception.Message)"
        $tb.TextWrapping = 'Wrap'; $tb.FontSize = 16; $tb.Margin = '20'
        $content = $tb
    }
    $script:ui.WorkArea.Content = $content
    foreach ($k in $script:ShelfKeys) {
        $btn = $script:ui[$script:ShelfButtons[$k]]
        $lbl = $script:ui[$script:ShelfLabels[$k]]
        $lbl.Text = if ($ctx.Labels.ContainsKey($k)) { [string]$ctx.Labels[$k] } else { $script:ShelfDefaults[$k] }
        $tip = $ctx.Labels["$k.Tip"]
        $enabled = ($k -eq 'Stop') -or $ctx.Actions.ContainsKey($k)
        $body = if ($tip) { [string]$tip } elseif ($enabled) { $script:ShelfTipDefaults[$k] } else { 'Not used by this work area view.' }
        Set-FunTip $btn ($lbl.Text -replace '\s+', ' ') $body
        [System.Windows.Controls.ToolTipService]::SetShowOnDisabled($btn, $true)
        $btn.IsEnabled = $enabled
    }
    Convert-FunTips $content
    $script:ui.FilterBox.IsEnabled = $ctx.Actions.ContainsKey('Filter')
    if ($ctx.Actions.ContainsKey('Filter') -and $script:ui.FilterBox.Text) { Invoke-ShelfAction 'Filter' }
    Set-FunStatus "$($p.DisplayName) - $($ctx.Settings.View)"
}

function Select-Plugin {
    param([string]$Name)
    $p = Get-FunPlugin $Name
    if (-not $p) {
        if ($script:Plugins.Count -eq 0) { $script:ui.WorkArea.Content = 'No plugins found in .\Modules'; return }
        $p = $script:Plugins[0]
    }
    $script:CurrentPlugin = @{ Info = $p; Context = $null }
    $script:Settings.WorkArea = $p.Name
    $eff = Get-PluginSettings $p
    $script:Syncing = $true
    $script:ui.WorkAreaCombo.SelectedItem = $p
    $script:ui.ViewCombo.ItemsSource = $p.Views
    $script:ui.ViewCombo.SelectedItem = $eff.View
    $script:ui.ViewCombo.IsEnabled = ($p.Views.Count -gt 1)
    $script:Syncing = $false
    Show-WorkArea
}

function Invoke-ShelfAction {
    param([string]$Key)
    $ctx = if ($script:CurrentPlugin) { $script:CurrentPlugin.Context } else { $null }
    if ($Key -eq 'Stop' -and $script:Job) { Stop-FunbenchAsync }
    if (-not $ctx -or -not $ctx.Actions.ContainsKey($Key)) {
        if ($Key -eq 'Stop' -and -not $script:Job) { Set-FunStatus 'Nothing to stop.' }
        return
    }
    try {
        if ($Key -eq 'Filter') { & $ctx.Actions[$Key] $script:ui.FilterBox.Text } else { & $ctx.Actions[$Key] }
    } catch {
        Write-FunLog "Action $Key failed: $($_.Exception.Message)" 'Error'
    }
}

function Start-FunbenchAsync {
    # Runs $Work (param($A, $Sync)) in a background runspace. $Sync = synchronized @{ Cancel; Progress; Message }.
    param($Work, $Arguments, $OnDone, $OnProgress)
    if ($script:Job) { Write-FunLog 'Already busy - press STOP first.' 'Warn'; return $false }
    $sync = [hashtable]::Synchronized(@{ Cancel = $false; Progress = 0; Message = '' })
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    $null = $ps.AddScript($Work.ToString()).AddArgument($Arguments).AddArgument($sync)
    $script:Job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); Sync = $sync; OnDone = $OnDone; OnProgress = $OnProgress; LastMsg = ''; LastProg = -1 }
    Set-Busy $true
    $script:JobTimer.Start()
    return $true
}

function Update-AsyncJob {
    $j = $script:Job
    if (-not $j) { $script:JobTimer.Stop(); return }
    $msg = [string]$j.Sync.Message
    $prog = $j.Sync.Progress
    if ($msg -ne $j.LastMsg -or $prog -ne $j.LastProg) {
        $j.LastMsg = $msg; $j.LastProg = $prog
        if ($msg) { Set-FunStatus $msg }
        if ($j.OnProgress) { try { & $j.OnProgress $j.Sync } catch { Write-FunLog "Progress handler: $($_.Exception.Message)" 'Warn' } }
    }
    if (-not $j.Handle.IsCompleted) { return }
    $result = $null
    try {
        $result = $j.PS.EndInvoke($j.Handle)
        $n = 0
        foreach ($e in $j.PS.Streams.Error) { if ($n++ -lt 5) { Write-FunLog "Background: $e" 'Error' } }
    } catch {
        Write-FunLog "Background task failed: $($_.Exception.Message)" 'Error'
    }
    try { $j.PS.Dispose(); $j.RS.Dispose() } catch { }
    $script:Job = $null
    $script:JobTimer.Stop()
    Set-Busy $false
    if ($j.OnDone) {
        try { & $j.OnDone $result $j.Sync } catch { Write-FunLog "Completion handler failed: $($_.Exception.Message)" 'Error' }
    }
}

function Stop-FunbenchAsync {
    param([switch]$Kill)
    $j = $script:Job
    if (-not $j) { return }
    $j.Sync.Cancel = $true
    if ($Kill) {
        try { $j.PS.Stop(); $j.PS.Dispose(); $j.RS.Dispose() } catch { }
        $script:Job = $null
        $script:JobTimer.Stop()
        Set-Busy $false
        Write-FunLog 'Background task abandoned.'
    } else {
        Set-FunStatus 'Stopping...'
        Write-FunLog 'Stop requested.'
    }
}

function Wait-FunbenchAsync([int]$TimeoutSec = 60) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($script:Job -and $sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
        Invoke-DoEvents
        Start-Sleep -Milliseconds 40
        Update-AsyncJob
    }
    if ($script:Job) { Write-FunLog "Background task timed out after $TimeoutSec s" 'Error'; Stop-FunbenchAsync -Kill }
}

$script:JobTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:JobTimer.Interval = [TimeSpan]::FromMilliseconds(150)
$script:JobTimer.Add_Tick({ try { Update-AsyncJob } catch { Write-FunLog "Job timer: $($_.Exception.Message)" 'Error' } })

#endregion

#region Settings panel ---------------------------------------------------------------------------

$script:SubEditors = @{}

function Get-SettingsPlugin {
    $p = $script:ui.SetWorkArea.SelectedItem
    if (-not $p -and $script:CurrentPlugin) { $p = $script:CurrentPlugin.Info }
    return $p
}

function Build-SubSettings {
    param($Plugin)
    $host_ = $script:ui.SubSettings
    $host_.Children.Clear()
    $script:SubEditors = @{}
    if (-not $Plugin) { $script:ui.SetWorkAreaDesc.Text = ''; return }
    $script:ui.SetWorkAreaDesc.Text = $Plugin.Description
    $eff = Get-PluginSettings $Plugin
    $schema = @()
    if ($Plugin.Views.Count -gt 1) { $schema += @{ Name = 'View'; Label = 'Start view'; Type = 'Choice'; Choices = $Plugin.Views; Description = 'View shown when the work area opens' } }
    $schema += $Plugin.Schema
    foreach ($s in $schema) {
        $val = $eff[$s.Name]
        $type = if ($s.Type) { $s.Type } else { 'String' }
        $label = if ($s.Label) { $s.Label } else { $s.Name }
        if ($type -ne 'Bool') {
            $tb = New-Object System.Windows.Controls.TextBlock
            $tb.Text = $label; $tb.Margin = '4,6,4,0'
            $tb.Style = $script:Window.FindResource('SubText')
            $null = $host_.Children.Add($tb)
        }
        $ctl = $null; $box = $null
        switch ($type) {
            'Choice' {
                $ctl = New-Object System.Windows.Controls.ComboBox
                $ctl.ItemsSource = @($s.Choices)
                $ctl.SelectedItem = $val
                $box = $ctl
            }
            'Bool' {
                $ctl = New-Object System.Windows.Controls.CheckBox
                $ctl.Content = $label
                $ctl.IsChecked = [bool]$val
                $box = $ctl
            }
            'Path' {
                $box = New-Object System.Windows.Controls.TextBox
                $box.Text = [string]$val
                $btn = New-Object System.Windows.Controls.Button
                $btn.Content = '...'; $btn.Padding = '6,2'; $btn.MinHeight = 0
                $btn.Tag = $box
                Set-FunTip $btn 'Browse' 'Pick a folder.'
                $btn.Add_Click({
                        param($sender, $e)
                        Add-Type -AssemblyName System.Windows.Forms
                        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
                        $dlg.SelectedPath = $sender.Tag.Text
                        if ($dlg.ShowDialog() -eq 'OK') { $sender.Tag.Text = $dlg.SelectedPath }
                    })
                $ctl = New-Object System.Windows.Controls.DockPanel
                [System.Windows.Controls.DockPanel]::SetDock($btn, 'Right')
                $null = $ctl.Children.Add($btn)
                $null = $ctl.Children.Add($box)
            }
            default {
                $box = New-Object System.Windows.Controls.TextBox
                $box.Text = [string]$val
                $ctl = $box
            }
        }
        Set-FunTip $ctl $label $(if ($s.Description) { [string]$s.Description } else { "Setting '$($s.Name)' of this work area ($type)." })
        $null = $host_.Children.Add($ctl)
        $script:SubEditors[$s.Name] = @{ Type = $type; Box = $box; Label = $label }
    }
}

function Sync-SettingsPanel {
    $script:Syncing = $true
    try {
        $ui = $script:ui
        $ui.SetCursorMode.SelectedItem = [string]$script:Settings.CursorMode
        $ui.SetCursorSize.SelectedItem = [int]$script:Settings.CursorSize
        $ui.SetEffects.IsChecked = [bool]$script:Settings.Effects
        $ui.SetScreenTips.IsChecked = [bool]$script:Settings.ScreenTips
        $ui.SetSounds.IsChecked = [bool]$script:Settings.Sounds
        $ui.SetMusic.IsChecked = [bool]$script:Settings.Music
        $ui.SetAmbient.IsChecked = [bool]$script:Settings.Ambient
        $ui.SetFxVolume.Value = [double]$script:Settings.EffectsVolume
        $ui.SetMusicVolume.Value = [double]$script:Settings.MusicVolume
        $ui.SetSoundInfo.Text = if (-not $script:SoundOk) { 'Sound is not available on this system (see the log).' }
        elseif ($script:Muted) { 'Muted for this session (-Mute). Settings are still saved.' }
        else { "Sound files: $(Join-Path (Get-FunSoundRoot) ([string]$script:Settings.Theme))" }
        $ui.SetEngine.SelectedItem = [string]$script:Settings.Engine
        $ui.SetEngineInfo.Text = "Running in $($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion). Engine changes apply on relaunch."
        $ui.SetWorkArea.SelectedItem = if ($script:CurrentPlugin) { $script:CurrentPlugin.Info } else { $null }
        Build-SubSettings (Get-SettingsPlugin)
    } finally { $script:Syncing = $false }
}

function Save-SettingsPanel {
    $ui = $script:ui
    $script:Settings.CursorMode = [string]$ui.SetCursorMode.SelectedItem
    $script:Settings.CursorSize = [int]$ui.SetCursorSize.SelectedItem
    $script:Settings.Effects = [bool]$ui.SetEffects.IsChecked
    Set-ScreenTips ([bool]$ui.SetScreenTips.IsChecked)
    Set-FunSoundOptions
    $script:Settings.Engine = [string]$ui.SetEngine.SelectedItem
    $p = Get-SettingsPlugin
    if ($p) {
        foreach ($name in $script:SubEditors.Keys) {
            $ed = $script:SubEditors[$name]
            switch ($ed.Type) {
                'Bool' { Set-PluginSetting $p $name ([bool]$ed.Box.IsChecked) }
                'Choice' { if ($null -ne $ed.Box.SelectedItem) { Set-PluginSetting $p $name ([string]$ed.Box.SelectedItem) } }
                'Int' {
                    $n = 0
                    if ([int]::TryParse($ed.Box.Text, [ref]$n)) { Set-PluginSetting $p $name $n }
                    else { Write-FunLog "$($ed.Label): '$($ed.Box.Text)' is not a whole number - kept old value" 'Warn' }
                }
                default { Set-PluginSetting $p $name ([string]$ed.Box.Text) }
            }
        }
    }
    Save-FunSettings
    Update-Cursors
    Set-CursorMode
    Start-ThemeEffects
    if ($p) { Select-Plugin $p.Name }
    Write-FunLog 'Settings applied.'
}

function Initialize-SettingsPanel {
    $ui = $script:ui
    $ui.SetCursorMode.ItemsSource = @('Cur', 'Overlay', 'System')
    $ui.SetCursorSize.ItemsSource = @(32, 48, 64)
    $ui.SetEngine.ItemsSource = @('Auto', 'Desktop', 'Core')
    $ui.SetWorkArea.ItemsSource = $script:Plugins
    $ui.SetWorkArea.Add_SelectionChanged({ if (-not $script:Syncing) { Build-SubSettings (Get-SettingsPlugin) } })
    $ui.SetApply.Add_Click({ Save-SettingsPanel })
    $ui.SetScreenTips.Add_Click({ Set-ScreenTips ([bool]$script:ui.SetScreenTips.IsChecked) })
    foreach ($n in @('SetSounds', 'SetMusic', 'SetAmbient')) { $ui[$n].Add_Click({ Set-FunSoundOptions }) }
    foreach ($n in @('SetFxVolume', 'SetMusicVolume')) { $ui[$n].Add_ValueChanged({ if (-not $script:Syncing) { Set-FunSoundOptions } }) }
    $ui.SetTestSound.Add_Click({
            Invoke-FunSound (@('go', 'ok', 'themeSwitch')[$script:Rng.Next(3)]) -Force
            Invoke-FunAmbient
            if (-not $script:SoundOk) { Write-FunLog 'Sound is not available.' 'Warn' }
            elseif ($script:Muted) { Write-FunLog 'Muted for this session (-Mute).' }
        })
    $ui.SetResetSub.Add_Click({
            $p = Get-SettingsPlugin
            if ($p -and $script:Settings.Plugins.Contains($p.Name)) { $script:Settings.Plugins.Remove($p.Name) }
            Build-SubSettings $p
            Write-FunLog "Work area settings reset (press Apply to reload)."
        })
    $ui.SetOpenCursors.Add_Click({
            $dir = Join-Path (Join-Path $script:Root 'Cursors') $script:CurrentTheme.Name
            if ($script:SelfTestMode) { Write-FunLog "Would open $dir"; return }
            Start-Process explorer.exe -ArgumentList ('"{0}"' -f $dir)
        })
    $ui.SetRelaunch.Add_Click({
            $want = [string]$script:ui.SetEngine.SelectedItem
            $script:Settings.Engine = $want
            Save-FunSettings
            if ($script:SelfTestMode) { Write-FunLog "Would relaunch in $want"; return }
            $extra = @()
            if ($script:SettingsPathGiven) { $extra += @('-SettingsPath', ('"{0}"' -f $script:SettingsPath)) }
            $p = Start-FunbenchProcess -Want $want -Extra $extra
            if ($p) { $script:Window.Close() } else { Write-FunLog "Engine '$want' is not installed." 'Warn' }
        })
    $ui.SetClose.Add_Click({ $script:ui.SettingsPanel.Visibility = 'Collapsed' })
    $ui.BtnSettings.Add_Click({
            if ($script:ui.SettingsPanel.Visibility -eq 'Visible') { $script:ui.SettingsPanel.Visibility = 'Collapsed' }
            else { Sync-SettingsPanel; $script:ui.SettingsPanel.Visibility = 'Visible' }
        })
}

#endregion

#region Window events ----------------------------------------------------------------------------

function Switch-Maximize {
    $w = $script:Window
    if ($script:RestoreBounds) {
        $r = $script:RestoreBounds
        $w.Left = $r.X; $w.Top = $r.Y; $w.Width = $r.Width; $w.Height = $r.Height
        $script:RestoreBounds = $null
    } else {
        $script:RestoreBounds = New-Object System.Windows.Rect $w.Left, $w.Top, $w.Width, $w.Height
        $wa = [System.Windows.SystemParameters]::WorkArea
        $w.Left = $wa.Left; $w.Top = $wa.Top; $w.Width = $wa.Width; $w.Height = $wa.Height
    }
}

function Initialize-WindowEvents {
    $ui = $script:ui
    $w = $script:Window
    $ui.ThemeCombo.ItemsSource = @($script:Themes.Keys)
    $ui.ThemeCombo.Add_SelectionChanged({
            if ($script:Syncing -or -not $script:ui.ThemeCombo.SelectedItem) { return }
            Set-Theme ([string]$script:ui.ThemeCombo.SelectedItem)
            Save-FunSettings
        })
    $ui.WorkAreaCombo.ItemsSource = $script:Plugins
    $ui.WorkAreaCombo.Add_SelectionChanged({
            if ($script:Syncing -or -not $script:ui.WorkAreaCombo.SelectedItem) { return }
            Select-Plugin $script:ui.WorkAreaCombo.SelectedItem.Name
            Save-FunSettings
        })
    $ui.ViewCombo.Add_SelectionChanged({
            if ($script:Syncing -or -not $script:CurrentPlugin -or -not $script:ui.ViewCombo.SelectedItem) { return }
            Set-PluginSetting $script:CurrentPlugin.Info 'View' ([string]$script:ui.ViewCombo.SelectedItem)
            Save-FunSettings
            Show-WorkArea
        })
    $ui.FilterBox.Add_TextChanged({ Invoke-ShelfAction 'Filter' })
    foreach ($k in $script:ShelfKeys) {
        $ui[$script:ShelfButtons[$k]].Add_Click({ param($sender, $e) Invoke-ShelfAction ([string]$sender.Tag) })
    }
    $ui.BtnMin.Add_Click({ $script:Window.WindowState = 'Minimized' })
    $ui.BtnMax.Add_Click({ Switch-Maximize })
    $ui.BtnClose.Add_Click({ $script:Window.Close() })
    $ui.Body.Add_MouseLeftButtonDown({
            param($sender, $e)
            $d = $e.OriginalSource
            while ($null -ne $d -and $d -ne $script:ui.Body) {
                if ($d -is [System.Windows.Controls.Control] -or $d -is [System.Windows.Controls.Primitives.TextBoxBase]) { return }
                if ($d -is [System.Windows.Media.Visual]) { $d = [System.Windows.Media.VisualTreeHelper]::GetParent($d) } else { $d = [System.Windows.LogicalTreeHelper]::GetParent($d) }
            }
            if (-not $script:RestoreBounds) { try { $script:Window.DragMove() } catch { } }
        })
    $ui.LogoHost.Add_MouseLeftButtonDown({
            param($sender, $e)
            if ($e.ClickCount -ge 2) { Switch-Maximize; return }
            if (-not $script:RestoreBounds) { try { $script:Window.DragMove() } catch { } }
        })
    $ui.Grip.Add_DragDelta({
            param($sender, $e)
            $w = $script:Window
            $w.Width = [Math]::Max($w.MinWidth, $w.Width + $e.HorizontalChange)
            $w.Height = [Math]::Max($w.MinHeight, $w.Height + $e.VerticalChange)
        })
    $ui.BodyGrid.Add_SizeChanged({ Update-BodyClip })
    # One handler for every button click in the window (including plugin buttons and checkboxes).
    $w.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
            param($sender, $e)
            $src = $e.OriginalSource
            if ($src -is [System.Windows.Controls.Primitives.RepeatButton]) { return }
            $tag = if ($src -is [System.Windows.FrameworkElement]) { [string]$src.Tag } else { '' }
            if ($tag -eq 'Silent') { return }
            $name = switch ($tag) { 'Go' { 'go' } 'Stop' { 'stop' } 'OK' { 'ok' } default { 'click' } }
            Invoke-FunSound $name
        }, $true)
    $w.Add_PreviewMouseMove({ param($sender, $e) Update-OverlayCursor $e.OriginalSource $e.GetPosition($script:ui.Root) })
    $w.Add_MouseLeave({ $script:ui.CursorImage.Visibility = 'Collapsed' })
    $w.Add_Closing({
            Stop-FunbenchAsync -Kill
            Stop-FunSound
            $script:FxTimer.Stop()
            $b = if ($script:RestoreBounds) { $script:RestoreBounds } else { New-Object System.Windows.Rect $script:Window.Left, $script:Window.Top, $script:Window.Width, $script:Window.Height }
            if ($script:Window.WindowState -eq 'Normal') {
                $script:Settings.Window = [ordered]@{ Left = [int]$b.X; Top = [int]$b.Y; Width = [int]$b.Width; Height = [int]$b.Height }
            }
            Save-FunSettings
        })

    $ws = $script:Settings.Window
    if ($ws.Width -ge $w.MinWidth) { $w.Width = [double]$ws.Width }
    if ($ws.Height -ge $w.MinHeight) { $w.Height = [double]$ws.Height }
    if ($null -ne $ws.Left -and $null -ne $ws.Top -and -not $script:SelfTestMode) {
        $vl = [System.Windows.SystemParameters]::VirtualScreenLeft; $vt = [System.Windows.SystemParameters]::VirtualScreenTop
        $vw = [System.Windows.SystemParameters]::VirtualScreenWidth; $vh = [System.Windows.SystemParameters]::VirtualScreenHeight
        if ($ws.Left -ge $vl - 100 -and $ws.Left -lt $vl + $vw - 200 -and $ws.Top -ge $vt - 50 -and $ws.Top -lt $vt + $vh - 150) {
            $w.WindowStartupLocation = 'Manual'; $w.Left = [double]$ws.Left; $w.Top = [double]$ws.Top
        }
    }
    $ui.EngineText.Text = "PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))"
}

#endregion

#region SelfTest ---------------------------------------------------------------------------------

function Save-FunSnapshot([string]$Name, $Element) {
    if (-not $SnapshotDir) { return }
    if (-not (Test-Path $SnapshotDir)) { $null = New-Item -ItemType Directory -Path $SnapshotDir -Force }
    Invoke-DoEvents
    $el = if ($Element) { $Element } else { $script:ui.Root }
    $w = [int][Math]::Ceiling($el.ActualWidth); $h = [int][Math]::Ceiling($el.ActualHeight)
    if ($w -le 0 -or $h -le 0) { return }
    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $w, $h, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($el)
    $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [System.IO.File]::Create((Join-Path $SnapshotDir "$Name.png"))
    try { $enc.Save($fs) } finally { $fs.Dispose() }
}

function Test-FunSounds {
    if (-not $script:SoundOk) { Write-FunLog 'Sound engine failed to initialize' 'Error'; return }
    foreach ($name in @($script:Themes.Keys)) {
        $files = Get-FunSoundFiles $name
        foreach ($k in @('click', 'go', 'stop', 'ok', 'error', 'themeSwitch', 'music')) {
            if (-not $files[$k]) { Write-FunLog "Theme ${name}: missing sound '$k'" 'Error' }
        }
        $amb = @($files.Keys | Where-Object { $_ -like 'ambient*' }).Count
        if ($amb -lt 3) { Write-FunLog "Theme ${name}: only $amb ambient sounds" 'Error' }
        foreach ($f in $files.Values) {
            $b = [System.IO.File]::ReadAllBytes($f)
            if ($b.Length -lt 46 -or [System.Text.Encoding]::ASCII.GetString($b, 0, 4) -ne 'RIFF' -or [System.Text.Encoding]::ASCII.GetString($b, 8, 4) -ne 'WAVE' -or [BitConverter]::ToInt32($b, 40) -le 0) {
                Write-FunLog "Bad WAV file $f" 'Error'
            }
        }
    }
    if ($script:Muted) { Write-FunLog 'Sound playback checks skipped (-Mute)'; return }
    $saved = @{ Sounds = $script:Settings.Sounds; Music = $script:Settings.Music; Ambient = $script:Settings.Ambient }
    $ui = $script:ui
    $ui.SetSounds.IsChecked = $true; $ui.SetMusic.IsChecked = $true; $ui.SetAmbient.IsChecked = $true
    Set-FunSoundOptions
    if (-not $script:MusicPath) { Write-FunLog 'Background music did not start' 'Error' }
    if (-not $script:AmbientTimer.IsEnabled) { Write-FunLog 'Ambient sound timer did not start' 'Error' }
    $before = $script:SoundPlays
    Invoke-FunSound 'click'
    Invoke-FunAmbient
    $script:ui.BtnOk.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    Invoke-DoEvents
    if ($script:SoundPlays -lt $before + 3) { Write-FunLog "Sound effects did not play ($($script:SoundPlays - $before) of 3)" 'Error' }
    else { Write-FunLog "Sounds OK: $($script:SoundPlays - $before) effects played, music $([System.IO.Path]::GetFileName($script:MusicPath))" }
    $ui.SetSounds.IsChecked = $saved.Sounds; $ui.SetMusic.IsChecked = $saved.Music; $ui.SetAmbient.IsChecked = $saved.Ambient
    Set-FunSoundOptions
    if ($script:Settings.Music -eq $false -and $script:MusicPath) { Write-FunLog 'Background music did not stop' 'Error' }
}

function Invoke-SelfTest {
    Write-FunLog "SelfTest starting in $($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)"
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('FunbenchTest_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        foreach ($d in @('Docs', 'Docs\Copies', 'Pics', 'Old')) { $null = New-Item -ItemType Directory -Path (Join-Path $tmp $d) -Force }
        Set-Content -Path (Join-Path $tmp 'Docs\report.txt') -Value ('Funbench duplicate content ' * 50)
        Set-Content -Path (Join-Path $tmp 'Docs\Copies\report (1).txt') -Value ('Funbench duplicate content ' * 50)
        Set-Content -Path (Join-Path $tmp 'Docs\notes.md') -Value 'unique notes'
        [System.IO.File]::WriteAllBytes((Join-Path $tmp 'Pics\big.bin'), (New-Object byte[] (2MB)))
        $old = Join-Path $tmp 'Old\ancient.log'
        Set-Content -Path $old -Value 'old stuff'
        (Get-Item $old).LastWriteTime = (Get-Date).AddDays(-400)

        foreach ($name in @($script:Themes.Keys)) {
            Set-Theme $name
            Invoke-DoEvents
            for ($i = 0; $i -lt 25; $i++) { Update-Effects }
            Save-FunSnapshot "theme_$name"
            $tip = $script:ui.BtnAnalyze.ToolTip
            if ($tip -is [System.Windows.Controls.ToolTip]) {
                $tip.PlacementTarget = $script:ui.BtnAnalyze
                $tip.IsOpen = $true
                Invoke-DoEvents
                if ($tip.ActualWidth -le 0) { Write-FunLog "Theme ${name}: screen tip did not render" 'Error' }
                Save-FunSnapshot "tip_$name" $tip
                $tip.IsOpen = $false
            } else { Write-FunLog "Theme ${name}: BtnAnalyze has no rich screen tip" 'Error' }
            if ($script:Letters.Count -ne 8) { Write-FunLog "Theme ${name}: expected 8 logo letters, got $($script:Letters.Count)" 'Error' }
            foreach ($k in @('arrow', 'hand', 'wait')) {
                $f = Join-Path (Join-Path (Join-Path $script:Root 'Cursors') $name) "$k.cur"
                if (-not (Test-Path $f)) { Write-FunLog "Missing cursor file $f" 'Error' }
                elseif (-not $script:CursorObjs[$k]) { Write-FunLog "Cursor $f did not load" 'Error' }
            }
        }
        $savedMode = $script:Settings.CursorMode
        foreach ($mode in @('Cur', 'Overlay', 'System')) {
            $script:Settings.CursorMode = $mode
            Set-CursorMode
            Update-OverlayCursor $script:ui.BtnOk (New-Object System.Windows.Point 100, 200)
            Update-OverlayCursor $script:ui.FilterBox (New-Object System.Windows.Point 120, 200)
            Invoke-DoEvents
        }
        $script:Settings.CursorMode = $savedMode
        Set-CursorMode

        foreach ($p in $script:Plugins) {
            $script:SelfTestOverrides[$p.Name] = @{ RootPath = $tmp; LargeFileMB = 1; OldDays = 30; MaxItems = 50 }
        }
        foreach ($p in @($script:Plugins)) {
            Select-Plugin $p.Name
            foreach ($view in $p.Views) {
                $script:SelfTestOverrides[$p.Name].View = $view
                Show-WorkArea
                Invoke-DoEvents
                Write-FunLog "Testing $($p.DisplayName) / $view"
                Save-FunSnapshot "view_$($p.Name)_$view"
                foreach ($k in $script:ShelfKeys) {
                    if ($k -eq 'Stop') { continue }
                    $btn = $script:ui[$script:ShelfButtons[$k]]
                    if (-not $btn.IsEnabled) { continue }
                    $btn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
                    Wait-FunbenchAsync 120
                    Invoke-DoEvents
                }
                $script:ui.BtnStop.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
                Invoke-DoEvents
                if ($script:ui.FilterBox.IsEnabled) { $script:ui.FilterBox.Text = 'report'; Invoke-DoEvents; $script:ui.FilterBox.Text = '' }
            }
            $script:ui.SetWorkArea.SelectedItem = $p
            Build-SubSettings $p
            if ($script:SubEditors.Count -lt 1) { Write-FunLog "$($p.Name): no settings editors were built" 'Warn' }
        }
        $script:ui.SettingsPanel.Visibility = 'Visible'
        Sync-SettingsPanel
        Invoke-DoEvents
        Save-FunSnapshot 'settings_panel'
        $script:ui.SetSoundInfo.BringIntoView()
        Save-FunSnapshot 'settings_sound'
        $noTip = @($script:ui.Keys | Where-Object {
                $c = $script:ui[$_]
                ($c -is [System.Windows.Controls.Control] -or $_ -in @('Grip', 'LogoHost')) -and
                $c -isnot [System.Windows.Controls.Primitives.ScrollBar] -and $_ -notin @('Window', 'SettingsPanel', 'WorkArea') -and $null -eq $c.ToolTip
            })
        if ($noTip.Count) { Write-FunLog ("Controls without screen tips: " + ($noTip -join ', ')) 'Error' }
        else { Write-FunLog "Screen tips present on all named controls" }
        $script:ui.SetScreenTips.IsChecked = $false
        Set-ScreenTips $false
        if ($script:Window.Resources['TipVisibility'] -ne [System.Windows.Visibility]::Collapsed) { Write-FunLog 'Screen tips did not turn off' 'Error' }
        $script:ui.SetScreenTips.IsChecked = $true
        Set-ScreenTips $true
        if ($script:Window.Resources['TipVisibility'] -ne [System.Windows.Visibility]::Visible) { Write-FunLog 'Screen tips did not turn back on' 'Error' }
        Test-FunSounds
        $first = $script:Settings.WorkArea
        Select-Plugin 'OneDriveWarrior'
        foreach ($name in @('Friday', 'Monday', 'Business')) { Set-Theme $name; Invoke-DoEvents }
        if (-not (Get-FunPlugin 'OneDriveWarrior')) { Write-FunLog 'OneDriveWarrior plugin was not discovered' 'Error' }
        Write-FunLog "SelfTest finished (last work area: $first)"
    } catch {
        Write-FunLog "SelfTest crashed: $($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)" 'Error'
    } finally {
        Stop-FunbenchAsync -Kill
        if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

#endregion

#region Main -------------------------------------------------------------------------------------

try {
    Initialize-WindowEvents
    Convert-FunTips $script:Window
    try {
        # Longer, friendlier screen tips everywhere (metadata can only be overridden once per process).
        [System.Windows.Controls.ToolTipService]::ShowDurationProperty.OverrideMetadata([System.Windows.DependencyObject], (New-Object System.Windows.FrameworkPropertyMetadata ([int]20000)))
        [System.Windows.Controls.ToolTipService]::InitialShowDelayProperty.OverrideMetadata([System.Windows.DependencyObject], (New-Object System.Windows.FrameworkPropertyMetadata ([int]450)))
    } catch { Write-FunLog "Tip timing not changed: $($_.Exception.Message)" 'Warn' }
    Initialize-FunSound
    Set-Theme ([string]$script:Settings.Theme)
    Import-FunbenchPlugins
    Initialize-SettingsPanel
    Select-Plugin ([string]$script:Settings.WorkArea)
    $script:FxTimer.Start()
    Write-FunLog "Jennifer's Funbench ready in PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))."
} catch {
    $msg = "Startup failed: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
    Write-Host $msg -ForegroundColor Red
    if (-not $script:SelfTestMode) { [System.Windows.MessageBox]::Show($msg, "Jennifer's Funbench") | Out-Null }
    exit 2
}

if ($script:SelfTestMode) {
    $script:Window.ShowActivated = $false
    $script:Window.Add_ContentRendered({
            Invoke-SelfTest
            $script:Window.Close()
        })
    $null = $script:Window.ShowDialog()
    if ($script:Errors.Count -gt 0) {
        Write-Host "SELFTEST FAILED with $($script:Errors.Count) error(s):" -ForegroundColor Red
        $script:Errors | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
        exit 1
    }
    Write-Host "SELFTEST PASSED ($($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion))" -ForegroundColor Green
    exit 0
}

try {
    $null = $script:Window.ShowDialog()
} catch {
    [System.Windows.MessageBox]::Show("Jennifer's Funbench crashed:`n$($_.Exception.Message)", "Jennifer's Funbench") | Out-Null
}

#endregion
