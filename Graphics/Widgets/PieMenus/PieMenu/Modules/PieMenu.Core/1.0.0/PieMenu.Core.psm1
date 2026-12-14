#requires -Version 5.1
<#
    PieMenu.Core
    UI-free part of the PieMenu family: the item model, schema-driven settings (defaults, bundles,
    merge, validation, migration), layouts, hit testing, cascade placement, gestures and the session
    state machine that produces PieMenuResult objects.

    It loads no WPF assembly, so it runs headless in tests and is shared by both renderers in
    PieMenu.Wpf (the pie and the standard ContextMenu), which therefore return the same results.

    Rules for this file (see EXTENDING.md):
      - Windows PowerShell 5.1 syntax, ASCII only.
      - No PowerShell classes: side-by-side module versions would clash on type names.
      - No 'using namespace': Standalone code generation embeds this source.
#>
Set-StrictMode -Version 2.0

# ---- Module state ---------------------------------------------------------------------------------

$Script:CoreRoot         = $PSScriptRoot
$Script:SchemaVersion    = 1
$Script:DataCache        = @{}
$Script:SettingIndex     = $null
$Script:ItemProps        = $null
$Script:ItemNameMap      = $null
$Script:ItemKinds        = $null
$Script:BundleKeys       = @('Layout', 'Theme', 'Border', 'FontPreset', 'Palette')
$Script:BundleTables     = @{ Layout = 'Layouts'; Theme = 'Themes'; Border = 'Borders'; FontPreset = 'Fonts'; Palette = 'Palettes' }
$Script:ComputedItemKeys = @('Path', 'ParentPath', 'Depth', 'Index', 'Synthetic')
$Script:GestureKeys      = [ordered]@{
    OpenGesture = 'Open'; InvokeGesture = 'Invoke'; MoveGesture = 'Move'
    ResizeGesture = 'Resize'; PinGesture = 'Pin'; ValueGesture = 'Value'
}
$Script:GestureRx = '^(?:(?<m>Ctrl|Shift|Alt)\+)*(?:(?<b>Left|Right|Middle|X1|X2)(?<a>Click|DoubleClick|Drag|Hold|Press)|(?<w>Wheel)(?<wd>Up|Down)?)$'

# Old setting names and the schema version that renamed them (MyPieMenu v0.1 used -InnerRadius).
$Script:LegacyKeys = @{ InnerRadius = 'HubRadius' }

# Migrations: entry N turns schema N settings into schema N+1 settings.
$Script:Migrations = @{
    0 = {
        param([hashtable]$S)
        foreach ($old in @($Script:LegacyKeys.Keys)) {
            if ($S.ContainsKey($old)) {
                $new = $Script:LegacyKeys[$old]
                if (-not $S.ContainsKey($new)) { $S[$new] = $S[$old] }
                $S.Remove($old)
            }
        }
        $S
    }
}

# ---- Version and data -----------------------------------------------------------------------------

function Get-PieMenuCoreVersion {
    <# .SYNOPSIS Version of the loaded PieMenu.Core ('0.0' when embedded in a standalone script). #>
    $m = $ExecutionContext.SessionState.Module
    if ($m -and $m.Version -and $m.Version.Major -gt 0) { return $m.Version.ToString() }
    return '0.0'
}

function Get-PieMenuData {
    <#
    .SYNOPSIS Returns a data table (loaded once from Data\<Name>.psd1, or provided by Set-PieMenuData).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Settings.Schema', 'Items.Schema', 'Themes', 'Palettes', 'Layouts', 'Presets')]
        [string]$Name
    )
    if ($Script:DataCache.ContainsKey($Name)) { return $Script:DataCache[$Name] }
    $file = ''
    if ($Script:CoreRoot) { $file = Join-Path (Join-Path $Script:CoreRoot 'Data') "$Name.psd1" }
    if (-not $file -or -not (Test-Path -LiteralPath $file)) {
        throw "PieMenu data '$Name' is not available here. Standalone scripts embed it with Set-PieMenuData."
    }
    $data = Import-PowerShellDataFile -LiteralPath $file
    $Script:DataCache[$Name] = $data
    return $data
}

function Set-PieMenuData {
    <# .SYNOPSIS Provides a data table directly (used by standalone generated scripts and tests). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][hashtable]$Value
    )
    $Script:DataCache[$Name] = $Value
    $Script:SettingIndex = $null
    $Script:ItemProps = $null
}

function Get-PieSettingIndex {
    if ($null -eq $Script:SettingIndex) {
        $idx = [ordered]@{}
        foreach ($e in (Get-PieMenuData -Name 'Settings.Schema').Settings) { $idx[[string]$e.Key] = $e }
        $Script:SettingIndex = $idx
    }
    return $Script:SettingIndex
}

function Initialize-PieItemSchema {
    if ($null -ne $Script:ItemProps) { return }
    $d = Get-PieMenuData -Name 'Items.Schema'
    $props = @($d.Properties)
    $map = @{}
    foreach ($p in $props) { $map[[string]$p.Name] = [string]$p.Name }
    foreach ($a in $d.Aliases.Keys) { if (-not $map.ContainsKey($a)) { $map[$a] = [string]$d.Aliases[$a] } }
    $Script:ItemNameMap = $map
    $Script:ItemKinds = @($d.Kinds | ForEach-Object { [string]$_.Name })
    $Script:ItemProps = $props
}

function Get-PieMenuSchema {
    <#
    .SYNOPSIS Returns schema entries: Settings (in wizard order), Steps, Items (properties) or Kinds.
    .EXAMPLE Get-PieMenuSchema -Kind Settings | Where-Object Step -eq 'Theme'
    #>
    [CmdletBinding()]
    param([ValidateSet('Settings', 'Steps', 'Items', 'Kinds')][string]$Kind = 'Settings')
    switch ($Kind) {
        'Settings' { (Get-PieSettingIndex).Values }
        'Steps'    { (Get-PieMenuData -Name 'Settings.Schema').Steps }
        'Items'    { Initialize-PieItemSchema; $Script:ItemProps }
        'Kinds'    { (Get-PieMenuData -Name 'Items.Schema').Kinds }
    }
}

function Get-PieMenuBundle {
    <#
    .SYNOPSIS Lists bundle names of a kind, or returns one bundle definition.
    .EXAMPLE Get-PieMenuBundle -Kind Themes
    .EXAMPLE (Get-PieMenuBundle -Kind Themes -Name Dark).Settings
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Layouts', 'Themes', 'Borders', 'Fonts', 'Palettes')][string]$Kind,
        [string]$Name
    )
    $table = switch ($Kind) {
        'Layouts'  { (Get-PieMenuData -Name 'Layouts').Layouts }
        'Themes'   { (Get-PieMenuData -Name 'Themes').Themes }
        'Borders'  { (Get-PieMenuData -Name 'Themes').Borders }
        'Fonts'    { (Get-PieMenuData -Name 'Themes').Fonts }
        'Palettes' { (Get-PieMenuData -Name 'Palettes').Palettes }
    }
    if (-not $Name) { return @($table.Keys | Sort-Object) }
    $canon = @($table.Keys | Where-Object { $_ -eq $Name })
    if ($canon.Count -eq 0) {
        throw "Unknown $Kind entry '$Name'. Available: $((@($table.Keys | Sort-Object)) -join ', ')."
    }
    $def = $table[$canon[0]]
    $out = [ordered]@{ Name = [string]$canon[0]; Kind = $Kind }
    foreach ($k in $def.Keys) { $out[$k] = $def[$k] }
    if (-not $out.Contains('Label')) { $out.Label = $out.Name }
    if (-not $out.Contains('Settings')) { $out.Settings = @{} }
    return $out
}

# ---- Small value helpers --------------------------------------------------------------------------

function Copy-PieMenuObject {
    <# .SYNOPSIS Deep copy of hashtables, ordered dictionaries, arrays and PSCustomObjects. #>
    param([AllowNull()]$InputObject)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [string] -or $InputObject -is [ValueType]) { return $InputObject }
    if ($InputObject -is [System.Collections.Specialized.OrderedDictionary]) {
        $c = [ordered]@{}
        foreach ($k in $InputObject.Keys) { $c[$k] = Copy-PieMenuObject $InputObject[$k] }
        return $c
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $c = @{}
        foreach ($k in $InputObject.Keys) { $c[$k] = Copy-PieMenuObject $InputObject[$k] }
        return $c
    }
    if ($InputObject -is [System.Collections.IList]) {
        $list = New-Object System.Collections.ArrayList
        foreach ($i in $InputObject) { [void]$list.Add((Copy-PieMenuObject $i)) }
        return , ($list.ToArray())
    }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $c = [ordered]@{}
        foreach ($p in $InputObject.PSObject.Properties) { $c[$p.Name] = Copy-PieMenuObject $p.Value }
        return [pscustomobject]$c
    }
    return $InputObject
}

function ConvertTo-PieValue {
    param([AllowNull()]$Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [string] -or $Value -is [ValueType]) { return $Value }
    if ($Value -is [System.Collections.IDictionary] -or $Value -is [System.Management.Automation.PSCustomObject]) {
        return (ConvertTo-PieHashtable $Value)
    }
    if ($Value -is [System.Collections.IList]) {
        $list = New-Object System.Collections.ArrayList
        foreach ($i in $Value) { [void]$list.Add((ConvertTo-PieValue $i)) }
        return , ($list.ToArray())
    }
    return $Value
}

function ConvertTo-PieHashtable {
    <# .SYNOPSIS Converts a dictionary or PSCustomObject (for example from ConvertFrom-Json) to nested hashtables. #>
    param([AllowNull()]$InputObject)
    $h = @{}
    if ($null -eq $InputObject) { return $h }
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($k in $InputObject.Keys) { $h[[string]$k] = ConvertTo-PieValue $InputObject[$k] }
        return $h
    }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        foreach ($p in $InputObject.PSObject.Properties) { $h[$p.Name] = ConvertTo-PieValue $p.Value }
        return $h
    }
    throw "Expected a hashtable or an object with properties, got $($InputObject.GetType().FullName)."
}

function ConvertTo-PieBool {
    param([AllowNull()]$Value)
    if ($null -eq $Value) { return $false }
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [string]) { return @('true', '1', 'yes', 'on', '$true') -contains $Value.Trim().ToLowerInvariant() }
    return [bool]$Value
}

function ConvertTo-PieNumber {
    param([AllowNull()]$Value, [double]$Default = 0)
    if ($null -eq $Value) { return $Default }
    if ($Value -is [bool]) { return $Default }
    $text = [string]$Value
    if ($text -eq '') { return $Default }
    $d = 0.0
    $styles = [System.Globalization.NumberStyles]::Float
    if ([double]::TryParse($text, $styles, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    return $Default
}

function Get-PieClamp {
    param([double]$Value, [double]$Min, [double]$Max)
    if ($Value -lt $Min) { return $Min }
    if ($Value -gt $Max) { return $Max }
    return $Value
}

# ---- Colors (pure math, no WPF) ------------------------------------------------------------------

function ConvertFrom-PieColor {
    <# .SYNOPSIS Parses '#RGB', '#RRGGBB' or '#AARRGGBB' into A, R, G, B bytes; other text returns $null. #>
    param([AllowNull()][AllowEmptyString()][string]$Color)
    if (-not $Color -or $Color -notmatch '^#([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$') { return $null }
    $hex = $Matches[1]
    if ($hex.Length -eq 3) { $hex = 'FF' + $hex[0] + $hex[0] + $hex[1] + $hex[1] + $hex[2] + $hex[2] }
    elseif ($hex.Length -eq 6) { $hex = 'FF' + $hex }
    return [ordered]@{
        A = [Convert]::ToInt32($hex.Substring(0, 2), 16)
        R = [Convert]::ToInt32($hex.Substring(2, 2), 16)
        G = [Convert]::ToInt32($hex.Substring(4, 2), 16)
        B = [Convert]::ToInt32($hex.Substring(6, 2), 16)
    }
}

function ConvertTo-PieColorText {
    <# .SYNOPSIS Formats channels as '#RRGGBB' (opaque) or '#AARRGGBB'. #>
    param([double]$R, [double]$G, [double]$B, [double]$A = 255)
    $c = @($A, $R, $G, $B) | ForEach-Object { [int][Math]::Round((Get-PieClamp $_ 0 255)) }
    if ($c[0] -ge 255) { return ('#{0:X2}{1:X2}{2:X2}' -f $c[1], $c[2], $c[3]) }
    return ('#{0:X2}{1:X2}{2:X2}{3:X2}' -f $c[0], $c[1], $c[2], $c[3])
}

function Test-PieColorText {
    <# .SYNOPSIS True for '#hex', a color name, 'SystemColors.<Name>', and (if allowed) 'Auto' or ''. #>
    param([AllowNull()][AllowEmptyString()][string]$Color, [switch]$AllowAuto, [switch]$AllowEmpty)
    if ([string]::IsNullOrEmpty($Color)) { return [bool]$AllowEmpty }
    if ($Color -eq 'Auto') { return [bool]$AllowAuto }
    if (ConvertFrom-PieColor $Color) { return $true }
    if ($Color -match '^SystemColors\.[A-Za-z]+$') { return $true }
    return ($Color -match '^[A-Za-z]+$')
}

function Get-PieColorBlend {
    <# .SYNOPSIS Mixes Color toward With by Amount (0..1); keeps the alpha of Color. #>
    param([string]$Color, [string]$With = '#FFFFFF', [double]$Amount = 0.3)
    $a = ConvertFrom-PieColor $Color
    $b = ConvertFrom-PieColor $With
    if (-not $a -or -not $b) { return $Color }
    $t = Get-PieClamp $Amount 0 1
    return ConvertTo-PieColorText -A $a.A -R ($a.R + ($b.R - $a.R) * $t) -G ($a.G + ($b.G - $a.G) * $t) -B ($a.B + ($b.B - $a.B) * $t)
}

function Get-PieLuminance {
    <# .SYNOPSIS WCAG relative luminance (0 = black, 1 = white). #>
    param([string]$Color)
    $c = ConvertFrom-PieColor $Color
    if (-not $c) { return 0.5 }
    $lin = foreach ($v in @($c.R, $c.G, $c.B)) {
        $x = $v / 255.0
        if ($x -le 0.03928) { $x / 12.92 } else { [Math]::Pow(($x + 0.055) / 1.055, 2.4) }
    }
    return 0.2126 * $lin[0] + 0.7152 * $lin[1] + 0.0722 * $lin[2]
}

function Get-PieContrastColor {
    <# .SYNOPSIS Picks Dark or Light text, whichever contrasts more with Color. #>
    param([string]$Color, [string]$Dark = '#111111', [string]$Light = '#FFFFFF')
    $l = Get-PieLuminance $Color
    $ld = Get-PieLuminance $Dark
    $ll = Get-PieLuminance $Light
    $withLight = ($ll + 0.05) / ($l + 0.05)
    $withDark = ($l + 0.05) / ($ld + 0.05)
    if ($withDark -ge $withLight) { return $Dark }
    return $Light
}

function Get-PieAutoColor {
    <# .SYNOPSIS Derives an 'Auto' color from a wedge color: Hover, Selected or Text. #>
    param([Parameter(Mandatory)][ValidateSet('Hover', 'Selected', 'Text')][string]$Role, [string]$Base, [string]$Accent = '#5BD6E8')
    if (-not (ConvertFrom-PieColor $Base)) { return $Base }
    switch ($Role) {
        'Hover' {
            if ((Get-PieLuminance $Base) -gt 0.55) { return Get-PieColorBlend $Base '#000000' 0.18 }
            return Get-PieColorBlend $Base '#FFFFFF' 0.28
        }
        'Selected' { return Get-PieColorBlend $Base $Accent 0.45 }
        'Text' { return Get-PieContrastColor $Base }
    }
}

function ConvertFrom-PieHsv {
    <# .SYNOPSIS Hue (degrees), Saturation and Value (0..1) to '#RRGGBB'. #>
    param([double]$Hue, [double]$Saturation = 1, [double]$Value = 1)
    $h = (($Hue % 360) + 360) % 360
    $s = Get-PieClamp $Saturation 0 1
    $v = Get-PieClamp $Value 0 1
    $c = $v * $s
    $x = $c * (1 - [Math]::Abs((($h / 60) % 2) - 1))
    $m = $v - $c
    $sector = [int][Math]::Floor($h / 60) % 6
    $rgb = switch ($sector) {
        0 { @($c, $x, 0) } 1 { @($x, $c, 0) } 2 { @(0, $c, $x) }
        3 { @(0, $x, $c) } 4 { @($x, 0, $c) } default { @($c, 0, $x) }
    }
    return ConvertTo-PieColorText -R (($rgb[0] + $m) * 255) -G (($rgb[1] + $m) * 255) -B (($rgb[2] + $m) * 255)
}

function ConvertTo-PieIconText {
    <#
    .SYNOPSIS Turns an icon spec into display text: 'U+1F4CC' (or several, space separated) becomes the
              characters; anything else is returned as literal text.
    #>
    param([AllowNull()][AllowEmptyString()][string]$Icon)
    if ([string]::IsNullOrWhiteSpace($Icon)) { return '' }
    if ($Icon -match '^\s*(U\+[0-9A-Fa-f]{2,6}[\s,]*)+$') {
        $sb = New-Object System.Text.StringBuilder
        foreach ($m in [regex]::Matches($Icon, 'U\+([0-9A-Fa-f]{2,6})')) {
            [void]$sb.Append([char]::ConvertFromUtf32([Convert]::ToInt32($m.Groups[1].Value, 16)))
        }
        return $sb.ToString()
    }
    return $Icon
}

# ---- Settings: defaults, bundles, merge, migrate, validate ---------------------------------------

function Get-PieMenuDefaultSettings {
    <# .SYNOPSIS Every setting at its schema default. #>
    [CmdletBinding()]
    param()
    $s = @{}
    foreach ($e in (Get-PieSettingIndex).Values) { $s[[string]$e.Key] = Copy-PieMenuObject $e.Default }
    $s.SchemaVersion = $Script:SchemaVersion
    return $s
}

function Add-PieBundle {
    param([hashtable]$Settings, [string]$Key, [string]$Name, [int]$Depth = 0)
    if ($Depth -gt 4) { throw "Bundles nest too deeply at $Key '$Name'." }
    $def = Get-PieMenuBundle -Kind $Script:BundleTables[$Key] -Name $Name
    $Settings[$Key] = $def.Name
    if ($Key -eq 'Palette') {
        $colors = Copy-PieMenuObject $def.Colors
        $Settings.PaletteColors = @($colors)
        return
    }
    $bs = $def.Settings
    foreach ($bk in $Script:BundleKeys) {
        if ($bs.ContainsKey($bk) -and $bs[$bk]) { Add-PieBundle -Settings $Settings -Key $bk -Name ([string]$bs[$bk]) -Depth ($Depth + 1) }
    }
    foreach ($k in $bs.Keys) {
        if ($Script:BundleKeys -contains $k) { continue }
        $Settings[$k] = Copy-PieMenuObject $bs[$k]
    }
}

function Merge-PieMenuSettings {
    <#
    .SYNOPSIS Resolves settings layers into one complete settings table.
    .DESCRIPTION
        Starts from the schema defaults, then applies each layer in order (for example global
        settings, then a preset, then per-menu overrides). Within a layer, bundle names apply first
        (Layout, Theme, Border, FontPreset, Palette - each copies its settings), then the layer's
        own keys, so explicit keys win over the bundles they sit next to. With -HighContrast and
        AutoHighContrast on, the HighContrast theme is applied last.
    .EXAMPLE Merge-PieMenuSettings @{ Theme = 'Dark'; HoverFill = '#FF8800' }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)][AllowNull()][AllowEmptyCollection()][object[]]$Layer,
        [switch]$HighContrast,
        [switch]$NoDefaults
    )
    if ($NoDefaults) { $s = @{} } else { $s = Get-PieMenuDefaultSettings }
    foreach ($l in @($Layer)) {
        if ($null -eq $l) { continue }
        $h = Update-PieMenuSettings -Settings $l
        foreach ($bk in $Script:BundleKeys) {
            if ($h.ContainsKey($bk) -and -not [string]::IsNullOrEmpty([string]$h[$bk])) {
                Add-PieBundle -Settings $s -Key $bk -Name ([string]$h[$bk])
            }
        }
        foreach ($k in @($h.Keys)) {
            if ($k -eq 'SchemaVersion' -or $Script:BundleKeys -contains $k) { continue }
            $s[$k] = Copy-PieMenuObject $h[$k]
        }
    }
    if ($HighContrast -and (ConvertTo-PieBool $s['AutoHighContrast'])) {
        Add-PieBundle -Settings $s -Key 'Theme' -Name 'HighContrast'
    }
    $s.SchemaVersion = $Script:SchemaVersion
    return $s
}

function Update-PieMenuSettings {
    <#
    .SYNOPSIS Migrates a settings layer to the current schema version (renamed keys and so on).
    .DESCRIPTION
        A layer without SchemaVersion counts as current, unless it uses an old key name such as
        InnerRadius from MyPieMenu v0.1, which marks it as schema 0. See VERSIONING.md.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowNull()]$Settings)
    $h = ConvertTo-PieHashtable $Settings
    $v = $Script:SchemaVersion
    if ($h.ContainsKey('SchemaVersion')) {
        $v = [int](ConvertTo-PieNumber $h['SchemaVersion'] $Script:SchemaVersion)
    }
    else {
        foreach ($k in $Script:LegacyKeys.Keys) { if ($h.ContainsKey($k)) { $v = 0 } }
    }
    while ($v -lt $Script:SchemaVersion) {
        $h = & $Script:Migrations[$v] $h
        $v++
    }
    $h['SchemaVersion'] = $v
    return $h
}

function Compare-PieMenuSettings {
    <# .SYNOPSIS Keys whose values differ from Baseline (the schema defaults when omitted), in schema order. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Settings, [hashtable]$Baseline)
    if (-not $Baseline) { $Baseline = Get-PieMenuDefaultSettings }
    foreach ($k in (Get-PieSettingIndex).Keys) {
        if (-not $Settings.ContainsKey($k)) { continue }
        if (-not (Test-PieSameValue $Settings[$k] $Baseline[$k])) { $k }
    }
}

function Test-PieSameValue {
    param([AllowNull()]$A, [AllowNull()]$B)
    if ($null -eq $A -and $null -eq $B) { return $true }
    $aList = ($A -is [System.Collections.IList]) -and -not ($A -is [string])
    $bList = ($B -is [System.Collections.IList]) -and -not ($B -is [string])
    if ($aList -or $bList) {
        $x = @($A); $y = @($B)
        if ($x.Count -ne $y.Count) { return $false }
        for ($i = 0; $i -lt $x.Count; $i++) { if (-not (Test-PieSameValue $x[$i] $y[$i])) { return $false } }
        return $true
    }
    if ($null -eq $A -or $null -eq $B) {
        return ([string]$A -eq '' -and [string]$B -eq '')
    }
    if (($A -is [ValueType] -and -not ($A -is [bool])) -and ($B -is [ValueType] -and -not ($B -is [bool]))) {
        return ([Math]::Abs([double]$A - [double]$B) -lt 1e-9)
    }
    return ([string]$A -ceq [string]$B)
}

function Test-PieMenuSettings {
    <#
    .SYNOPSIS Validates settings against the schema; returns issues (Key, Severity, Message).
    .DESCRIPTION
        Checks types, ranges, enum choices, colors, gestures and keys, and reports gesture
        conflicts (two actions bound to the same mouse gesture). Severity is Error or Warning.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Settings)
    $h = ConvertTo-PieHashtable $Settings
    $idx = Get-PieSettingIndex
    $issues = New-Object System.Collections.ArrayList
    $add = {
        param($Key, $Severity, $Message)
        [void]$issues.Add([pscustomobject]@{ Key = $Key; Severity = $Severity; Message = $Message })
    }
    foreach ($k in @($h.Keys)) {
        if ($k -eq 'SchemaVersion') { continue }
        if (-not $idx.Contains($k)) { & $add $k 'Warning' "Unknown setting '$k' (ignored)."; continue }
        $e = $idx[$k]
        $v = $h[$k]
        switch ($e.Type) {
            'bool' {
                if (-not ($v -is [bool])) { & $add $k 'Error' "$k must be `$true or `$false." }
            }
            { $_ -eq 'int' -or $_ -eq 'number' } {
                $n = ConvertTo-PieNumber $v ([double]::NaN)
                if ([double]::IsNaN($n)) { & $add $k 'Error' "$k must be a number." }
                else {
                    if ($e.ContainsKey('Min') -and $n -lt [double]$e.Min) { & $add $k 'Error' "$k is $n; the minimum is $($e.Min)." }
                    if ($e.ContainsKey('Max') -and $n -gt [double]$e.Max) { & $add $k 'Error' "$k is $n; the maximum is $($e.Max)." }
                }
            }
            'enum' {
                $choices = @(Get-PieSettingChoices -Entry $e)
                if (@($choices | Where-Object { $_ -eq [string]$v }).Count -eq 0) {
                    & $add $k 'Error' "$k '$v' is not one of: $($choices -join ', ')."
                }
            }
            'color' {
                $allowAuto = $e.ContainsKey('AllowAuto') -and $e.AllowAuto
                if (-not (Test-PieColorText -Color ([string]$v) -AllowAuto:$allowAuto)) { & $add $k 'Error' "$k '$v' is not a color." }
            }
            'colorlist' {
                foreach ($c in @($v)) { if (-not (Test-PieColorText -Color ([string]$c))) { & $add $k 'Error' "$k contains '$c', which is not a color." } }
            }
            'gesture' {
                if (-not (ConvertFrom-PieGesture -Gesture ([string]$v))) { & $add $k 'Error' "$k '$v' is not a mouse gesture (for example RightClick, Ctrl+Wheel, MiddleHold)." }
            }
            'key' {
                if (-not (ConvertFrom-PieKeyGesture -Gesture ([string]$v))) { & $add $k 'Error' "$k '$v' is not a key (for example Ctrl+P, F2)." }
            }
            'font' {
                if ([string]::IsNullOrWhiteSpace([string]$v)) { & $add $k 'Error' "$k must name a font family." }
            }
        }
    }
    # Gesture conflicts: two actions on the same gesture.
    $seen = @{}
    foreach ($gk in $Script:GestureKeys.Keys) {
        if (-not $h.ContainsKey($gk)) { continue }
        $g = ConvertFrom-PieGesture -Gesture ([string]$h[$gk])
        if (-not $g -or $g.None) { continue }
        if ($seen.ContainsKey($g.Text)) { & $add $gk 'Error' "$gk and $($seen[$g.Text]) both use '$($g.Text)'." }
        else { $seen[$g.Text] = $gk }
    }
    # Press-drag-release selects by dragging the open button, so Move cannot be that same drag.
    if ($h.ContainsKey('OpenMode') -and [string]$h.OpenMode -eq 'PressDragRelease' -and $h.ContainsKey('OpenGesture') -and $h.ContainsKey('MoveGesture')) {
        $o = ConvertFrom-PieGesture -Gesture ([string]$h.OpenGesture)
        $m = ConvertFrom-PieGesture -Gesture ([string]$h.MoveGesture)
        if ($o -and $m -and -not $o.None -and -not $m.None -and $o.Button -eq $m.Button -and $m.Action -eq 'Drag' -and
            $o.Ctrl -eq $m.Ctrl -and $o.Shift -eq $m.Shift -and $o.Alt -eq $m.Alt) {
            & $add 'MoveGesture' 'Error' "OpenMode PressDragRelease selects by dragging the $($o.Button) button; bind MoveGesture to another gesture (for example Ctrl+$($m.Button)Drag)."
        }
    }
    # Sizes that only make sense together.
    $num = { param($key) ConvertTo-PieNumber $h[$key] ([double]::NaN) }
    if ($h.ContainsKey('MinDiameter') -and $h.ContainsKey('MaxDiameter') -and (& $num 'MinDiameter') -gt (& $num 'MaxDiameter')) {
        & $add 'MinDiameter' 'Error' 'MinDiameter is larger than MaxDiameter.'
    }
    if ($h.ContainsKey('Diameter') -and $h.ContainsKey('HubRadius') -and (& $num 'HubRadius') -ge ((& $num 'Diameter') / 2 - 10)) {
        & $add 'HubRadius' 'Error' 'HubRadius leaves no room for the wedges; make it smaller or the Diameter larger.'
    }
    return $issues.ToArray()
}

function Get-PieSettingChoices {
    param([Parameter(Mandatory)]$Entry)
    if ($Entry.ContainsKey('Choices')) { return @($Entry.Choices) }
    if ($Entry.ContainsKey('ChoicesFrom')) { return @(Get-PieMenuBundle -Kind $Entry.ChoicesFrom) }
    return @()
}

function Export-PieMenuSettings {
    <# .SYNOPSIS Saves settings as JSON (UTF-8, schema order, with SchemaVersion). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Settings,
        [Parameter(Mandatory)][string]$Path,
        [string[]]$Keys
    )
    $out = [ordered]@{ SchemaVersion = $Script:SchemaVersion }
    $order = if ($Keys) { $Keys } else { @((Get-PieSettingIndex).Keys) }
    foreach ($k in $order) { if ($Settings.ContainsKey($k)) { $out[$k] = $Settings[$k] } }
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $json = $out | ConvertTo-Json -Depth 12
    [IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Import-PieMenuSettings {
    <# .SYNOPSIS Loads a settings JSON file as a (migrated) layer; a missing file gives an empty layer. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @{} }
    $text = [IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    if ([string]::IsNullOrWhiteSpace($text)) { return @{} }
    return Update-PieMenuSettings -Settings ($text | ConvertFrom-Json)
}

# ---- Item model -----------------------------------------------------------------------------------

function ConvertTo-PieMenuModel {
    <#
    .SYNOPSIS Normalizes items (strings, hashtables or objects, nested through Children) into a model.
    .DESCRIPTION
        Every item gets all Items.Schema properties, a Kind (inferred when omitted), a unique Id
        among its siblings and a Path such as 'Transform/Rotate/+15'. Model.ByPath indexes all items.
    .EXAMPLE ConvertTo-PieMenuModel @('Cut', 'Copy', @{ Label = 'Paste'; Icon = 'U+1F4CB' })
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][AllowEmptyCollection()][object[]]$Items,
        [string]$Name = 'PieMenu'
    )
    Initialize-PieItemSchema
    $model = [ordered]@{ ModelType = 'PieMenuModel'; SchemaVersion = 1; Name = $Name; Items = @(); ByPath = @{}; Categories = @() }
    $model.Items = ConvertTo-PieNodeList -Items $Items -ParentPath '' -Depth 0 -Model $model
    $cats = New-Object System.Collections.ArrayList
    foreach ($n in (Get-PieMenuNodes -Model $model)) {
        if ($n.Category -and -not ($cats -contains $n.Category)) { [void]$cats.Add([string]$n.Category) }
    }
    $model.Categories = $cats.ToArray()
    return $model
}

function ConvertTo-PieNodeList {
    param([AllowEmptyCollection()][object[]]$Items, [string]$ParentPath, [int]$Depth, $Model)
    $used = @{}
    $list = New-Object System.Collections.ArrayList
    $i = 0
    foreach ($it in @($Items)) {
        if ($null -eq $it) { continue }
        [void]$list.Add((ConvertTo-PieNode -Item $it -Index $i -ParentPath $ParentPath -Depth $Depth -UsedIds $used -Model $Model))
        $i++
    }
    return , ($list.ToArray())
}

function ConvertTo-PieNode {
    param($Item, [int]$Index, [string]$ParentPath, [int]$Depth, [hashtable]$UsedIds, $Model)
    $src = @{}
    if ($Item -is [string]) { $src['Label'] = $Item }
    elseif ($Item -is [System.Collections.IDictionary]) { foreach ($k in $Item.Keys) { $src[[string]$k] = $Item[$k] } }
    else { foreach ($p in $Item.PSObject.Properties) { $src[$p.Name] = $p.Value } }

    $node = [ordered]@{}
    foreach ($p in $Script:ItemProps) { $node[[string]$p.Name] = Copy-PieMenuObject $p.Default }
    $given = @{}
    foreach ($k in $src.Keys) {
        if ($Script:ComputedItemKeys -contains $k) { continue }
        $canon = $Script:ItemNameMap[$k]
        if (-not $canon) { $canon = $k }
        $node[$canon] = $src[$k]
        $given[$canon] = $true
    }
    foreach ($p in $Script:ItemProps) {
        $name = [string]$p.Name
        $v = $node[$name]
        switch ($p.Type) {
            'bool'   { $node[$name] = ConvertTo-PieBool $v }
            'int'    { $node[$name] = [int](ConvertTo-PieNumber $v ([double]$p.Default)) }
            'number' { $node[$name] = [double](ConvertTo-PieNumber $v ([double]$p.Default)) }
            'items'  { }
            'object' { }
            default  { if ($null -eq $v) { $node[$name] = '' } else { $node[$name] = [string]$v } }
        }
    }
    if ($node.Weight -le 0) { $node.Weight = 1.0 }
    $children = @()
    if ($null -ne $node.Children) { $children = @($node.Children) }

    if (-not $given.ContainsKey('Kind') -or [string]::IsNullOrEmpty([string]$node.Kind)) {
        if ($children.Count -gt 0) { $node.Kind = 'Submenu' }
        elseif ($node.Group) { $node.Kind = 'Radio' }
        elseif ($given.ContainsKey('IsChecked')) { $node.Kind = 'Toggle' }
        else { $node.Kind = 'Command' }
    }
    $kind = @($Script:ItemKinds | Where-Object { $_ -eq $node.Kind })
    if ($kind.Count -eq 0) {
        throw "Item '$($node.Label)': unknown Kind '$($node.Kind)'. Use one of: $($Script:ItemKinds -join ', ')."
    }
    $node.Kind = $kind[0]
    if ($node.Kind -eq 'Radio' -and -not $node.Group) {
        if ($ParentPath) { $node.Group = $ParentPath } else { $node.Group = 'Radio' }
    }

    $id = [string]$node.Id
    if ([string]::IsNullOrWhiteSpace($id)) {
        if ($node.Label) { $id = [string]$node.Label } else { $id = 'Item' + ($Index + 1) }
    }
    $id = $id.Replace('/', '-').Trim()
    $baseId = $id
    $n = 2
    while ($UsedIds.ContainsKey($id)) { $id = "$baseId-$n"; $n++ }
    $UsedIds[$id] = $true
    $node.Id = $id
    if ([string]::IsNullOrWhiteSpace([string]$node.Label)) { $node.Label = $id }
    if ($ParentPath) { $node.Path = "$ParentPath/$id" } else { $node.Path = $id }
    $node.ParentPath = $ParentPath
    $node.Depth = $Depth
    $node.Index = $Index
    $node.Synthetic = $false
    $node.Children = ConvertTo-PieNodeList -Items $children -ParentPath $node.Path -Depth ($Depth + 1) -Model $Model
    $Model.ByPath[$node.Path] = $node
    return $node
}

function Get-PieMenuNodes {
    <# .SYNOPSIS All items of a model, depth first (parents before children). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Model)
    $stack = New-Object System.Collections.Stack
    $roots = @($Model.Items)
    for ($i = $roots.Count - 1; $i -ge 0; $i--) { $stack.Push($roots[$i]) }
    while ($stack.Count -gt 0) {
        $n = $stack.Pop()
        $n
        $kids = @($n.Children)
        for ($i = $kids.Count - 1; $i -ge 0; $i--) { $stack.Push($kids[$i]) }
    }
}

function Get-PieMenuNode {
    <# .SYNOPSIS The item at Path ('Transform/Rotate'), or $null. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Model, [AllowEmptyString()][string]$Path)
    if (-not $Path) { return $null }
    return $Model.ByPath[$Path]
}

function Get-PieMenuLevel {
    <# .SYNOPSIS Visible items of one menu level: the root (Path '') or a submenu's children. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Model, [AllowEmptyString()][string]$Path = '')
    if (-not $Path) { $items = @($Model.Items) }
    else {
        $node = $Model.ByPath[$Path]
        if (-not $node) { throw "No menu item at path '$Path'." }
        $items = @($node.Children)
    }
    $items | Where-Object { $_.Visible }
}

function ConvertTo-PieMenuItemData {
    <#
    .SYNOPSIS Model items back to plain item tables with only non-default properties (for JSON and code).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Items, [switch]$Full)
    Initialize-PieItemSchema
    $out = New-Object System.Collections.ArrayList
    foreach ($n in $Items) {
        if ($null -eq $n -or $n.Synthetic) { continue }
        $h = [ordered]@{ Id = $n.Id }
        if ($Full -or $n.Label -cne $n.Id) { $h.Label = $n.Label }
        foreach ($p in $Script:ItemProps) {
            $name = [string]$p.Name
            if ($p.ContainsKey('Runtime') -and $p.Runtime) { continue }
            if ($name -eq 'Id' -or $name -eq 'Label') { continue }
            $v = $n[$name]
            if ($name -eq 'Children') {
                if (@($v).Count -gt 0) { $h.Children = @(ConvertTo-PieMenuItemData -Items @($v) -Full:$Full) }
                continue
            }
            if ($name -eq 'Group' -and $n.Kind -eq 'Radio' -and $v -eq $n.ParentPath -and -not $Full) { continue }
            if ($Full -or -not (Test-PieSameValue $v $p.Default)) { $h[$name] = $v }
        }
        [void]$out.Add($h)
    }
    return $out.ToArray()
}

# ---- Canned items and presets ---------------------------------------------------------------------

function Get-PieCannedItems {
    <#
    .SYNOPSIS Generated item sets for canned layouts: directions, time, dates, colors and a dial.
    .DESCRIPTION Month and weekday labels follow -Culture; their Ids stay invariant (Jan, Mon...).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Compass4', 'Compass8', 'Clock', 'Calendar', 'Months', 'Weekdays', 'ColorWheel', 'Dial')]
        [string]$Name,
        [System.Globalization.CultureInfo]$Culture = [System.Globalization.CultureInfo]::CurrentCulture
    )
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $months = {
        param($Ring, $Kind)
        for ($m = 0; $m -lt 12; $m++) {
            $h = @{ Id = $inv.DateTimeFormat.AbbreviatedMonthNames[$m]; Label = $Culture.DateTimeFormat.AbbreviatedMonthNames[$m]
                    Hint = $Culture.DateTimeFormat.MonthNames[$m]; Ring = $Ring }
            if ($Kind -eq 'Radio') { $h.Group = 'Month'; $h.StaysOpen = $true }
            $h
        }
    }
    $weekdays = {
        param($Ring, $Kind)
        $first = [int]$Culture.DateTimeFormat.FirstDayOfWeek
        for ($i = 0; $i -lt 7; $i++) {
            $d = ($first + $i) % 7
            $h = @{ Id = $inv.DateTimeFormat.AbbreviatedDayNames[$d]; Label = $Culture.DateTimeFormat.AbbreviatedDayNames[$d]
                    Hint = $Culture.DateTimeFormat.DayNames[$d]; Ring = $Ring }
            if ($Kind -eq 'Radio') { $h.Group = 'Weekday'; $h.StaysOpen = $true }
            $h
        }
    }
    switch ($Name) {
        'Compass4' {
            @{ Id = 'N'; Label = 'Up';    Icon = 'U+2191'; AccessKey = 'N' }
            @{ Id = 'E'; Label = 'Right'; Icon = 'U+2192'; AccessKey = 'E' }
            @{ Id = 'S'; Label = 'Down';  Icon = 'U+2193'; AccessKey = 'S' }
            @{ Id = 'W'; Label = 'Left';  Icon = 'U+2190'; AccessKey = 'W' }
        }
        'Compass8' {
            $dirs = @(
                @('N', 'North', 'U+2191'), @('NE', 'North-east', 'U+2197'), @('E', 'East', 'U+2192'), @('SE', 'South-east', 'U+2198'),
                @('S', 'South', 'U+2193'), @('SW', 'South-west', 'U+2199'), @('W', 'West', 'U+2190'), @('NW', 'North-west', 'U+2196'))
            foreach ($d in $dirs) { @{ Id = $d[0]; Label = $d[1]; Icon = $d[2] } }
        }
        'Clock' {
            foreach ($hr in @(12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11)) {
                @{ Id = "H$hr"; Label = "$hr"; Group = 'Hour'; StaysOpen = $true; Ring = 0; Hint = "$hr o'clock" }
            }
            for ($mi = 0; $mi -lt 60; $mi += 5) {
                $t = '{0:D2}' -f $mi
                @{ Id = "M$t"; Label = ":$t"; Group = 'Minute'; StaysOpen = $true; Ring = 1; Hint = "$mi minutes" }
            }
        }
        'Calendar' { & $weekdays 0 'Radio'; & $months 1 'Radio' }
        'Months'   { & $months 0 'Command' }
        'Weekdays' { & $weekdays 0 'Command' }
        'ColorWheel' {
            $names = @('Red', 'Orange', 'Yellow', 'Chartreuse', 'Green', 'Spring', 'Cyan', 'Azure', 'Blue', 'Violet', 'Magenta', 'Rose')
            for ($i = 0; $i -lt 12; $i++) {
                $c = ConvertFrom-PieHsv -Hue ($i * 30) -Saturation 1 -Value 1
                @{ Id = $names[$i]; Color = $c; Hint = "$c (hue $($i * 30))" }
            }
        }
        'Dial' {
            for ($v = 0; $v -le 100; $v += 10) { @{ Id = "$v"; Hint = "Set to $v" } }
        }
    }
}

function Get-PieMenuPreset {
    <#
    .SYNOPSIS Built-in presets (Data\Presets.psd1) plus user presets (*.json in -UserPath folders).
    .DESCRIPTION Returns all presets, or the one named by -Name (user presets override built-in names).
    #>
    [CmdletBinding()]
    param([string]$Name, [string[]]$UserPath)
    $list = New-Object System.Collections.ArrayList
    foreach ($p in (Get-PieMenuData -Name 'Presets').Presets) {
        [void]$list.Add((ConvertTo-PiePreset -Preset $p -Source 'BuiltIn' -File ''))
    }
    foreach ($dir in @($UserPath)) {
        if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File | Sort-Object Name)) {
            try {
                $json = [IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
                [void]$list.Add((ConvertTo-PiePreset -Preset (ConvertTo-PieHashtable ($json | ConvertFrom-Json)) -Source 'User' -File $f.FullName))
            }
            catch { Write-Warning "Preset file $($f.Name) skipped: $($_.Exception.Message)" }
        }
    }
    if ($Name) {
        $hits = @($list | Where-Object { $_.Name -eq $Name })
        if ($hits.Count -eq 0) { throw "Unknown preset '$Name'. Available: $((@($list | ForEach-Object { $_.Name })) -join ', ')." }
        return $hits[$hits.Count - 1]
    }
    $list
}

function ConvertTo-PiePreset {
    param([hashtable]$Preset, [string]$Source, [string]$File)
    $canned = ''
    if ($Preset.ContainsKey('Canned') -and $Preset.Canned) { $canned = [string]$Preset.Canned }
    if ($canned) { $items = @(Get-PieCannedItems -Name $canned) }
    elseif ($Preset.ContainsKey('Items')) { $items = @($Preset.Items) }
    else { $items = @() }
    $settings = @{}
    if ($Preset.ContainsKey('Settings') -and $Preset.Settings) { $settings = ConvertTo-PieHashtable $Preset.Settings }
    $label = [string]$Preset.Name
    if ($Preset.ContainsKey('Label') -and $Preset.Label) { $label = [string]$Preset.Label }
    $cat = 'User'
    if ($Preset.ContainsKey('Category') -and $Preset.Category) { $cat = [string]$Preset.Category }
    $desc = ''
    if ($Preset.ContainsKey('Description')) { $desc = [string]$Preset.Description }
    return [ordered]@{
        Name = [string]$Preset.Name; Label = $label; Category = $cat; Description = $desc
        Settings = $settings; Items = $items; Canned = $canned; Source = $Source; File = $File
    }
}

function Save-PieMenuPreset {
    <# .SYNOPSIS Saves a preset (Name, Label, Description, Settings, Items) as JSON in a folder. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Preset, [Parameter(Mandatory)][string]$Directory)
    $p = ConvertTo-PieHashtable $Preset
    if (-not $p.Name) { throw 'A preset needs a Name.' }
    $items = @($p.Items)
    if ($items.Count -gt 0 -and $items[0] -is [System.Collections.IDictionary] -and $items[0].Contains('Path')) {
        $items = @(ConvertTo-PieMenuItemData -Items $items)
    }
    $out = [ordered]@{
        Name = [string]$p.Name; Label = [string]$p.Label; Category = 'User'; Description = [string]$p.Description
        Settings = $p.Settings; Items = $items
    }
    if (-not (Test-Path -LiteralPath $Directory)) { [void](New-Item -ItemType Directory -Path $Directory -Force) }
    $safe = ([string]$p.Name) -replace '[^A-Za-z0-9_.-]', '_'
    $file = Join-Path $Directory "$safe.json"
    [IO.File]::WriteAllText($file, ($out | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))
    return $file
}

# ---- Layout ---------------------------------------------------------------------------------------

function Measure-PieTextWidth {
    param([string]$Text, [double]$FontSize, [scriptblock]$MeasureText)
    if (-not $Text) { return 0.0 }
    if ($MeasureText) { return [double](& $MeasureText $Text $FontSize) }
    return $Text.Length * $FontSize * 0.56 + 4
}

function New-PieMoreNode {
    param($Model, [string]$ParentPath, [int]$Ring, [object[]]$Rest, [int]$Index, [int]$Depth)
    $node = [ordered]@{}
    foreach ($p in $Script:ItemProps) { $node[[string]$p.Name] = Copy-PieMenuObject $p.Default }
    $id = "__More$Ring"
    $node.Id = $id; $node.Label = 'More...'; $node.Icon = 'U+2026'; $node.Kind = 'Submenu'; $node.Ring = $Ring
    $node.Hint = "$($Rest.Count) more items"
    $node.Children = $Rest
    if ($ParentPath) { $node.Path = "$ParentPath/$id" } else { $node.Path = $id }
    $node.ParentPath = $ParentPath; $node.Depth = $Depth; $node.Index = $Index; $node.Synthetic = $true
    $Model.ByPath[$node.Path] = $node
    return $node
}

function Get-PieRingGroups {
    param([object[]]$Items, [hashtable]$Settings, $Model, [string]$ParentPath)
    $byRing = @{}
    foreach ($it in $Items) {
        $r = 0
        if ([string]$Settings.RingMode -eq 'Independent') { $r = [int]$it.Ring }
        if (-not $byRing.ContainsKey($r)) { $byRing[$r] = New-Object System.Collections.ArrayList }
        [void]$byRing[$r].Add($it)
    }
    $rings = New-Object System.Collections.ArrayList
    foreach ($k in @($byRing.Keys | Sort-Object)) { [void]$rings.Add($byRing[$k].ToArray()) }
    if ($rings.Count -eq 0) { [void]$rings.Add(@()) }
    $max = [Math]::Max(2, [int]$Settings.MaxItemsPerRing)
    $overflow = [string]$Settings.Overflow
    if ($overflow -eq 'SplitRings' -or $overflow -eq 'More') {
        $out = New-Object System.Collections.ArrayList
        $ri = 0
        foreach ($ring in $rings) {
            $its = @($ring)
            if ($its.Count -le $max) { [void]$out.Add($its); $ri++; continue }
            if ($overflow -eq 'SplitRings') {
                for ($i = 0; $i -lt $its.Count; $i += $max) {
                    $last = [Math]::Min($its.Count, $i + $max) - 1
                    [void]$out.Add(@($its[$i..$last]))
                }
            }
            else {
                $keep = @($its[0..($max - 2)])
                $rest = @($its[($max - 1)..($its.Count - 1)])
                $depth = 0
                if ($its.Count -gt 0) { $depth = [int]$its[0].Depth }
                $more = New-PieMoreNode -Model $Model -ParentPath $ParentPath -Ring $ri -Rest $rest -Index ($max - 1) -Depth $depth
                [void]$out.Add(@($keep + $more))
            }
            $ri++
        }
        $rings = $out
    }
    return , ($rings.ToArray())
}

function Get-PieWedgeAngles {
    # Start angle and sweep of each item on one ring, in item order.
    param([object[]]$Items, [hashtable]$Settings, [double]$CenterAngle = [double]::NaN, [double]$ArcSweep = 0)
    $its = @($Items)
    if ($its.Count -eq 0) { return , @() }
    $cw = ([string]$Settings.Direction -ne 'CounterClockwise')
    $total = 0.0
    foreach ($it in $its) { $total += [double]$it.Weight }
    if ([double]::IsNaN($CenterAngle)) {
        $sweep = Get-PieClamp ([double]$Settings.Sweep) 1 360
        $origin = [double]$Settings.StartAngle
        if ($sweep -ge 359.999 -and (ConvertTo-PieBool $Settings.CenterFirst)) {
            $half = [double]$its[0].Weight * ($sweep / $total) / 2
            if ($cw) { $origin -= $half } else { $origin += $half }
        }
    }
    else {
        # An arc centered on CenterAngle (child ring of a hierarchical menu or a Ring cascade).
        $sweep = Get-PieClamp $ArcSweep 1 360
        if ($cw) { $origin = $CenterAngle - $sweep / 2 } else { $origin = $CenterAngle + $sweep / 2 }
    }
    $unit = $sweep / $total
    $cum = 0.0
    $out = New-Object System.Collections.ArrayList
    foreach ($it in $its) {
        $span = [double]$it.Weight * $unit
        if ($cw) { $a0 = $origin + $cum } else { $a0 = $origin - $cum - $span }
        [void]$out.Add(@($a0, $span))
        $cum += $span
    }
    # Internal helper: return the pairs as one array, so a single-item ring still gives @(@(a0, span)).
    return , ($out.ToArray())
}

function Get-PieLayout {
    <#
    .SYNOPSIS Geometry of one menu level: rings, wedges, label anchors, explode offsets and canvas size.
    .DESCRIPTION
        Angles are in degrees in screen coordinates (0 = right, 90 = down). Positions are relative to
        the layout canvas (Width x Height) whose center is (CenterX, CenterY). With AutoFit the
        diameter grows up to MaxDiameter, then the font shrinks to MinFontSize; if labels still do
        not fit and Overflow is FloatingLabels, labels are placed outside with leader lines.
        -ExpandedPath adds an outer arc with that submenu's children (hierarchical rings and Ring
        cascades); -ExpandedAngle / -ExpandedSweep center it when the parent is not on this layout.
        -MeasureText { param($Text, $FontSize) width } gives exact text widths (the WPF layer passes one).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Model,
        [Parameter(Mandatory)][hashtable]$Settings,
        [AllowEmptyString()][string]$ParentPath = '',
        [double]$Diameter = 0,
        [AllowEmptyString()][string]$ExpandedPath = '',
        [double]$ExpandedAngle = [double]::NaN,
        [double]$ExpandedSweep = 0,
        [scriptblock]$MeasureText
    )
    $s = $Settings
    $minD = [double]$s.MinDiameter
    $maxD = [Math]::Max($minD, [double]$s.MaxDiameter)
    if ($Diameter -gt 0) { $d = $Diameter } else { $d = [double]$s.Diameter }
    $d = Get-PieClamp $d $minD $maxD
    $hub = [double]$s.HubRadius
    $ringGap = [double]$s.RingGap
    $font = [double]$s.FontSize
    $minFont = [Math]::Min([double]$s.MinFontSize, $font)
    $iconSize = [double]$s.IconSize
    $mode = [string]$s.DisplayMode
    $items = @(Get-PieMenuLevel -Model $Model -Path $ParentPath)
    $groups = Get-PieRingGroups -Items $items -Settings $s -Model $Model -ParentPath $ParentPath
    $nR = [Math]::Max(1, $groups.Count)
    $angles = @(foreach ($g in $groups) { , (Get-PieWedgeAngles -Items $g -Settings $s) })

    # Does every label fit inside its wedge at diameter $dd and font size $ff?
    $fitTest = {
        param([double]$dd, [double]$ff)
        $rw = ($dd / 2 - $hub - ($nR - 1) * $ringGap) / $nR
        if ($rw -lt 12) { return $false }
        for ($ri = 0; $ri -lt $groups.Count; $ri++) {
            $its = @($groups[$ri])
            $rl = $hub + $ri * ($rw + $ringGap) + $rw / 2
            for ($wi = 0; $wi -lt $its.Count; $wi++) {
                $span = [double]$angles[$ri][$wi][1]
                $mid = ([double]$angles[$ri][$wi][0] + $span / 2) * [Math]::PI / 180
                $label = [string]$its[$wi].Label
                $tw = Measure-PieTextWidth -Text $label -FontSize $ff -MeasureText $MeasureText
                switch ($mode) {
                    'Text'  { $bw = $tw; $bh = $ff * 1.35 }
                    'Icon'  { $bw = $iconSize; $bh = $iconSize * 1.2 }
                    default { $bw = [Math]::Max($iconSize, $tw); $bh = $iconSize * 1.1 + $ff * 1.3 }
                }
                if (-not $its[$wi].Icon -and $mode -ne 'Text') { $bw = $tw; $bh = $ff * 1.35 }
                $chord = 2 * $rl * [Math]::Sin([Math]::Min(179, $span) * [Math]::PI / 360)
                $radial = [Math]::Abs($bw * [Math]::Cos($mid)) + [Math]::Abs($bh * [Math]::Sin($mid))
                $tangent = [Math]::Abs($bw * [Math]::Sin($mid)) + [Math]::Abs($bh * [Math]::Cos($mid))
                if ($radial -gt $rw - 4 -or $tangent -gt $chord - 4) { return $false }
            }
        }
        return $true
    }

    $fits = & $fitTest $d $font
    if (-not $fits -and (ConvertTo-PieBool $s.AutoFit)) {
        while (-not $fits -and $d -lt $maxD) { $d = [Math]::Min($maxD, $d + 20); $fits = & $fitTest $d $font }
        while (-not $fits -and $font -gt $minFont) { $font = [Math]::Max($minFont, $font - 0.5); $fits = & $fitTest $d $font }
    }
    $floating = (-not $fits) -and ([string]$s.Overflow -eq 'FloatingLabels')

    $R = $d / 2
    $rw = ($R - $hub - ($nR - 1) * $ringGap) / $nR
    if ($rw -lt 8) { $rw = 8 }
    $gap = [double]$s.GapDegrees
    $ex = [double]$s.ExplodeOffset
    $colorBy = [string]$s.ColorBy
    $cats = @($Model.Categories)
    $rings = New-Object System.Collections.ArrayList
    $all = New-Object System.Collections.ArrayList
    $maxFloat = 0.0
    $serial = 0

    $makeWedge = {
        param($it, [int]$ri, [int]$wi, [double]$a0, [double]$span, [double]$inner, [double]$outer, [bool]$child)
        $g = [Math]::Min($gap, $span * 0.4)
        $mid = $a0 + $span / 2
        $rad = $mid * [Math]::PI / 180
        $cos = [Math]::Cos($rad); $sin = [Math]::Sin($rad)
        $rl = ($inner + $outer) / 2
        $chord = 2 * $rl * [Math]::Sin([Math]::Min(179, $span) * [Math]::PI / 360)
        switch ($colorBy) {
            'Ring'     { $ci = $ri }
            'Category' { $ci = [Array]::IndexOf($cats, [string]$it.Category) }
            'Item'     { $ci = -1 }
            default    { $ci = $serial }
        }
        $w = [ordered]@{
            Ring = $ri; Index = $wi; Item = $it; Path = [string]$it.Path; IsChildRing = $child
            Start = $a0; Sweep = $span; Mid = $mid; DrawStart = $a0 + $g / 2; DrawSweep = $span - $g
            Inner = $inner; Outer = $outer; LabelRadius = $rl
            LabelX = $rl * $cos; LabelY = $rl * $sin
            BoxWidth = [Math]::Max(10, [Math]::Min($chord - 6, ($outer - $inner) * 2.2)); BoxHeight = [Math]::Max(10, $outer - $inner - 4)
            ExplodeX = $ex * $cos; ExplodeY = $ex * $sin; ColorIndex = $ci
            Floating = $false; FloatX = 0.0; FloatY = 0.0; FloatAlign = 'Center'
            LeadX1 = 0.0; LeadY1 = 0.0; LeadX2 = 0.0; LeadY2 = 0.0
        }
        $w
    }

    for ($ri = 0; $ri -lt $groups.Count; $ri++) {
        $its = @($groups[$ri])
        $inner = $hub + $ri * ($rw + $ringGap)
        $outer = $inner + $rw
        $ws = New-Object System.Collections.ArrayList
        for ($wi = 0; $wi -lt $its.Count; $wi++) {
            $w = & $makeWedge $its[$wi] $ri $wi ([double]$angles[$ri][$wi][0]) ([double]$angles[$ri][$wi][1]) $inner $outer $false
            [void]$ws.Add($w); [void]$all.Add($w); $serial++
        }
        [void]$rings.Add([ordered]@{ Index = $ri; Inner = $inner; Outer = $outer; IsChildRing = $false; ParentPath = $ParentPath; Wedges = $ws.ToArray() })
    }
    $mainOuter = $hub + $nR * $rw + ($nR - 1) * $ringGap

    # Floating labels outside the outermost main ring, staggered near the top and bottom.
    if ($floating) {
        $fg = [double]$s.FloatingGap
        $k = 0
        foreach ($w in $all) {
            $rad = $w.Mid * [Math]::PI / 180
            $cos = [Math]::Cos($rad); $sin = [Math]::Sin($rad)
            $extra = 0.0
            if ([Math]::Abs($sin) -gt 0.85 -and ($k % 2) -eq 1) { $extra = $font * 1.3 }
            $rr = $mainOuter + $fg + $extra
            $w.Floating = $true
            $w.FloatX = $rr * $cos; $w.FloatY = $rr * $sin
            if ($cos -gt 0.25) { $w.FloatAlign = 'Left' } elseif ($cos -lt -0.25) { $w.FloatAlign = 'Right' } else { $w.FloatAlign = 'Center' }
            $w.LeadX1 = ($w.Outer + 2) * $cos; $w.LeadY1 = ($w.Outer + 2) * $sin
            $w.LeadX2 = ($rr - 3) * $cos; $w.LeadY2 = ($rr - 3) * $sin
            $tw = Measure-PieTextWidth -Text ([string]$w.Item.Label) -FontSize $font -MeasureText $MeasureText
            $maxFloat = [Math]::Max($maxFloat, $fg + $extra + $tw)
            $k++
        }
    }

    # Outer arc with the children of an expanded submenu.
    $childRing = $null
    $hasSubmenus = @($items | Where-Object { $_.Kind -eq 'Submenu' }).Count -gt 0
    $reserve = $hasSubmenus -and ([string]$s.RingMode -eq 'Hierarchical' -or [string]$s.CascadeMode -eq 'Ring')
    if ($ExpandedPath) {
        $kids = @(Get-PieMenuLevel -Model $Model -Path $ExpandedPath)
        $centerAngle = $ExpandedAngle
        $parentSweep = $ExpandedSweep
        if ([double]::IsNaN($centerAngle)) {
            $pw = @($all | Where-Object { $_.Path -eq $ExpandedPath })
            if ($pw.Count -gt 0) { $centerAngle = $pw[0].Mid; $parentSweep = $pw[0].Sweep } else { $centerAngle = [double]$s.StartAngle }
        }
        if ($kids.Count -gt 0) {
            $arc = [Math]::Min(360, [Math]::Max($parentSweep, $kids.Count * [double]$s.ChildSweep))
            $ang = Get-PieWedgeAngles -Items $kids -Settings $s -CenterAngle $centerAngle -ArcSweep $arc
            $inner = $mainOuter + $ringGap
            $outer = $inner + [Math]::Max(34, $rw)
            $ws = New-Object System.Collections.ArrayList
            for ($wi = 0; $wi -lt $kids.Count; $wi++) {
                $w = & $makeWedge $kids[$wi] $nR $wi ([double]$ang[$wi][0]) ([double]$ang[$wi][1]) $inner $outer $true
                [void]$ws.Add($w); [void]$all.Add($w); $serial++
            }
            $childRing = [ordered]@{ Index = $nR; Inner = $inner; Outer = $outer; IsChildRing = $true; ParentPath = $ExpandedPath; Wedges = $ws.ToArray() }
            [void]$rings.Add($childRing)
        }
    }

    $outerMost = $mainOuter
    if ($childRing) { $outerMost = $childRing.Outer }
    elseif ($reserve) { $outerMost = $mainOuter + $ringGap + [Math]::Max(34, $rw) }
    $pad = $ex + [double]$s.GlowRadius + 2 * [double]$s.BorderThickness + 10
    if (ConvertTo-PieBool $s.BorderDouble) { $pad += 6 }
    if ($floating) { $pad = [Math]::Max($pad, $maxFloat + 12) }
    $size = [Math]::Ceiling(2 * ($outerMost + $pad))
    $cx = $size / 2
    foreach ($w in $all) {
        $w.LabelX += $cx; $w.LabelY += $cx
        $w.FloatX += $cx; $w.FloatY += $cx
        $w.LeadX1 += $cx; $w.LeadY1 += $cx; $w.LeadX2 += $cx; $w.LeadY2 += $cx
    }

    return [ordered]@{
        LayoutType = 'PieLayout'; ParentPath = $ParentPath; ExpandedPath = $ExpandedPath
        Diameter = $d; FontSize = $font; Fits = $fits; Floating = $floating
        HubRadius = $hub; OuterRadius = $mainOuter; RingWidth = $rw; RingGap = $ringGap; RingCount = $nR
        CenterX = $cx; CenterY = $cx; Width = $size; Height = $size
        StartAngle = [double]$s.StartAngle; Sweep = (Get-PieClamp ([double]$s.Sweep) 1 360)
        Clockwise = ([string]$s.Direction -ne 'CounterClockwise'); HitBeyondRing = (ConvertTo-PieBool $s.HitBeyondRing)
        Rings = $rings.ToArray(); Wedges = $all.ToArray()
    }
}

# ---- Hit testing and keyboard targets -------------------------------------------------------------

function Get-PieHit {
    <#
    .SYNOPSIS What is under point (X, Y) of a layout canvas: Region Hub, Wedge, Beyond, Empty or Outside.
    .DESCRIPTION
        Returns Ring, Index, Item, Wedge and Path for wedges, plus Angle (degrees, 0 = right),
        Distance (pixels from the center), NormalizedDistance (0 at the hub edge, 1 at the outer
        edge of the main rings) and RingDistance (0..1 across the hit ring).
        Beyond: past the outer edge, picked by direction when HitBeyondRing is on.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Layout, [Parameter(Mandatory)][double]$X, [Parameter(Mandatory)][double]$Y)
    $dx = $X - $Layout.CenterX
    $dy = $Y - $Layout.CenterY
    $dist = [Math]::Sqrt($dx * $dx + $dy * $dy)
    $ang = [Math]::Atan2($dy, $dx) * 180 / [Math]::PI
    if ($ang -lt 0) { $ang += 360 }
    $hub = [double]$Layout.HubRadius
    $outer = [double]$Layout.OuterRadius
    $nd = 0.0
    if ($outer -gt $hub) { $nd = Get-PieClamp (($dist - $hub) / ($outer - $hub)) 0 1 }
    $hit = [ordered]@{
        Region = 'Outside'; Ring = -1; Index = -1; Item = $null; Wedge = $null; Path = ''
        Angle = $ang; Distance = $dist; NormalizedDistance = $nd; RingDistance = 0.0; X = $dx; Y = $dy
    }
    if ($dist -lt $hub) { $hit.Region = 'Hub'; return $hit }
    $rings = @($Layout.Rings | Sort-Object { $_.Inner })
    $ring = $null
    for ($i = 0; $i -lt $rings.Count; $i++) {
        $r = $rings[$i]
        if ($i -eq 0) { $lo = $hub } else { $lo = $r.Inner - $Layout.RingGap / 2 }
        if ($i -eq $rings.Count - 1) { $hi = $r.Outer } else { $hi = $r.Outer + $Layout.RingGap / 2 }
        if ($dist -ge $lo -and $dist -le $hi) { $ring = $r; break }
    }
    $beyond = $false
    $candidates = @()
    if ($ring) { $candidates = @($ring) }
    elseif ($Layout.HitBeyondRing -and $rings.Count -gt 0 -and $dist -gt $rings[$rings.Count - 1].Outer) {
        $beyond = $true
        for ($i = $rings.Count - 1; $i -ge 0; $i--) { $candidates += , $rings[$i] }
    }
    foreach ($r in $candidates) {
        foreach ($w in $r.Wedges) {
            $rel = (($ang - $w.Start) % 360 + 360) % 360
            if ($rel -lt $w.Sweep) {
                if ($beyond) { $hit.Region = 'Beyond' } else { $hit.Region = 'Wedge' }
                $hit.Ring = $r.Index; $hit.Index = $w.Index; $hit.Item = $w.Item; $hit.Wedge = $w; $hit.Path = $w.Path
                $span = $r.Outer - $r.Inner
                if ($span -gt 0) { $hit.RingDistance = Get-PieClamp (($dist - $r.Inner) / $span) 0 1 }
                return $hit
            }
        }
    }
    if ($ring) { $hit.Region = 'Empty' }
    return $hit
}

function Get-PieAngleDistance {
    param([double]$A, [double]$B)
    return [Math]::Abs(((($A - $B) % 360) + 540) % 360 - 180)
}

function Select-PieWedgeByAngle {
    <# .SYNOPSIS The enabled wedge whose middle is closest to Angle (arrow keys, number pad). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Layout, [Parameter(Mandatory)][double]$Angle, [int]$Ring = -1)
    $best = $null
    $bestD = [double]::MaxValue
    foreach ($w in $Layout.Wedges) {
        if ($Ring -ge 0 -and $w.Ring -ne $Ring) { continue }
        if (-not $w.Item.Enabled -or $w.Item.Kind -eq 'Label') { continue }
        $dd = Get-PieAngleDistance $Angle $w.Mid
        if ($dd -lt $bestD) { $bestD = $dd; $best = $w }
    }
    return $best
}

function Select-PieNextWedge {
    <#
    .SYNOPSIS Next or previous enabled wedge after the one at -Path (Tab, wheel). -Ring keeps to a ring;
              -NextRing moves to the closest wedge on the next ring outward (wheel CycleRings).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Layout, [AllowEmptyString()][string]$Path = '', [int]$Step = 1, [switch]$NextRing)
    $ws = @($Layout.Wedges | Where-Object { $_.Item.Enabled -and $_.Item.Kind -ne 'Label' })
    if ($ws.Count -eq 0) { return $null }
    $cur = @($ws | Where-Object { $_.Path -eq $Path })
    if ($cur.Count -eq 0) {
        if ($Step -ge 0) { return $ws[0] }
        return $ws[$ws.Count - 1]
    }
    $c = $cur[0]
    if ($NextRing) {
        $ringIds = @($ws | ForEach-Object { $_.Ring } | Sort-Object -Unique)
        $pos = [Array]::IndexOf($ringIds, $c.Ring)
        $next = $ringIds[(($pos + $Step) % $ringIds.Count + $ringIds.Count) % $ringIds.Count]
        return Select-PieWedgeByAngle -Layout $Layout -Angle $c.Mid -Ring $next
    }
    $i = [Array]::IndexOf($ws, $c)
    return $ws[(($i + $Step) % $ws.Count + $ws.Count) % $ws.Count]
}

function Find-PieAccessKeyItem {
    <# .SYNOPSIS The enabled item whose AccessKey (else first label letter) matches Char. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Items, [Parameter(Mandatory)][string]$Char)
    $c = $Char.Substring(0, 1)
    $live = @($Items | Where-Object { $_.Enabled -and $_.Kind -ne 'Label' })
    $hit = @($live | Where-Object { $_.AccessKey -and $_.AccessKey.Substring(0, 1) -eq $c })
    if ($hit.Count -gt 0) { return $hit[0] }
    $hit = @($live | Where-Object { -not $_.AccessKey -and ([string]$_.Label).StartsWith($c, [StringComparison]::OrdinalIgnoreCase) })
    if ($hit.Count -gt 0) { return $hit[0] }
    return $null
}

# ---- Cascade placement and values -----------------------------------------------------------------

function Get-PieRectOverlap {
    param($A, $B)
    $w = [Math]::Min($A.X + $A.Width, $B.X + $B.Width) - [Math]::Max($A.X, $B.X)
    $h = [Math]::Min($A.Y + $A.Height, $B.Y + $B.Height) - [Math]::Max($A.Y, $B.Y)
    if ($w -le 0 -or $h -le 0) { return 0.0 }
    return $w * $h
}

function Get-PieCascadePlacement {
    <#
    .SYNOPSIS Where an Offset cascade opens: center X/Y relative to the parent's coordinate space.
    .DESCRIPTION
        Directions come from CascadeDirection: Wedge (along the wedge), DownRight (35 degrees),
        Custom (CascadeAngle) or Auto, which tries the wedge direction, down-right and nearby angles
        and keeps the first circle that stays inside -Screen and outside -AvoidBounds (the data
        under the pointer). Rects are @{ X; Y; Width; Height }. Without a clean fit the candidate
        with the least overlap wins. The distance is (ParentRadius + ChildRadius) x CascadeOffset.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][double]$ParentX, [Parameter(Mandatory)][double]$ParentY,
        [Parameter(Mandatory)][double]$ParentRadius, [Parameter(Mandatory)][double]$ChildRadius,
        [double]$WedgeAngle = 0,
        [Parameter(Mandatory)][hashtable]$Settings,
        $AvoidBounds, $Screen
    )
    $dist = ($ParentRadius + $ChildRadius) * [double]$Settings.CascadeOffset
    switch ([string]$Settings.CascadeDirection) {
        'Wedge'     { $cands = @($WedgeAngle) }
        'DownRight' { $cands = @(35.0) }
        'Custom'    { $cands = @([double]$Settings.CascadeAngle) }
        default     {
            $cands = @($WedgeAngle, 35.0, ($WedgeAngle + 40), ($WedgeAngle - 40), ($WedgeAngle + 80), ($WedgeAngle - 80),
                       0.0, 90.0, 180.0, 270.0, ($WedgeAngle + 180))
        }
    }
    $best = $null
    foreach ($a in $cands) {
        $rad = $a * [Math]::PI / 180
        $x = $ParentX + $dist * [Math]::Cos($rad)
        $y = $ParentY + $dist * [Math]::Sin($rad)
        $rect = @{ X = $x - $ChildRadius; Y = $y - $ChildRadius; Width = 2 * $ChildRadius; Height = 2 * $ChildRadius }
        $area = $rect.Width * $rect.Height
        $off = 0.0
        if ($Screen) { $off = $area - (Get-PieRectOverlap $rect $Screen) }
        $over = 0.0
        if ($AvoidBounds) { $over = Get-PieRectOverlap $rect $AvoidBounds }
        $score = 2 * $off + $over
        if (-not $best -or $score -lt $best.Score) {
            $best = [ordered]@{ X = $x; Y = $y; Angle = (($a % 360) + 360) % 360; Distance = $dist; Score = $score; Fits = ($score -le 0.0001) }
        }
        if ($score -le 0.0001) { break }
    }
    return $best
}

function Get-PieValue2D {
    <#
    .SYNOPSIS The 2D value for point (X, Y) of a layout: ColorWheel, DualIndex or XY.
    .DESCRIPTION
        X, Y: -1..1 from the center. Angle: degrees from StartAngle in the menu direction.
        Distance: 0 at the hub edge, 1 at the outer edge. ColorWheel adds Hue, Saturation and Color
        ('#RRGGBB'); DualIndex adds Column (by angle, ValueColumns) and Row (by distance, ValueRows).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Layout, [Parameter(Mandatory)][double]$X, [Parameter(Mandatory)][double]$Y,
        [Parameter(Mandatory)][hashtable]$Settings, [string]$Mode
    )
    if (-not $Mode) { $Mode = [string]$Settings.Value2DMode }
    $dx = $X - $Layout.CenterX
    $dy = $Y - $Layout.CenterY
    $outer = [double]$Layout.OuterRadius
    $hub = [double]$Layout.HubRadius
    $dist = [Math]::Sqrt($dx * $dx + $dy * $dy)
    $ang = [Math]::Atan2($dy, $dx) * 180 / [Math]::PI
    if ($Layout.Clockwise) { $rel = $ang - $Layout.StartAngle } else { $rel = $Layout.StartAngle - $ang }
    $rel = (($rel % 360) + 360) % 360
    $nd = 0.0
    if ($outer -gt $hub) { $nd = Get-PieClamp (($dist - $hub) / ($outer - $hub)) 0 1 }
    $v = [ordered]@{
        Mode = $Mode; X = (Get-PieClamp ($dx / $outer) -1 1); Y = (Get-PieClamp ($dy / $outer) -1 1)
        Angle = $rel; Distance = $nd
    }
    switch ($Mode) {
        'ColorWheel' {
            $v.Hue = $rel; $v.Saturation = $nd
            $v.Color = ConvertFrom-PieHsv -Hue $rel -Saturation $nd -Value 1
        }
        'DualIndex' {
            $cols = [Math]::Max(1, [int]$Settings.ValueColumns)
            $rows = [Math]::Max(1, [int]$Settings.ValueRows)
            $a = $rel
            if ($Layout.Sweep -ge 359.999 -and (ConvertTo-PieBool $Settings.CenterFirst)) { $a = ($rel + 180.0 / $cols) % 360 }
            $v.Column = [int][Math]::Min($cols - 1, [Math]::Floor($a / 360 * $cols))
            $v.Row = [int][Math]::Min($rows - 1, [Math]::Floor($nd * $rows))
        }
    }
    return $v
}

# ---- Gestures and keys ----------------------------------------------------------------------------

function Get-PieCanonicalWord {
    param([string]$Value, [string[]]$Words)
    $hit = @($Words | Where-Object { $_ -eq $Value })
    if ($hit.Count -gt 0) { return $hit[0] }
    return $Value
}

function ConvertFrom-PieGesture {
    <#
    .SYNOPSIS Parses a mouse gesture: [Ctrl+][Shift+][Alt+]<Left|Right|Middle|X1|X2><Click|DoubleClick|Drag|Hold|Press>,
              [modifiers]Wheel[Up|Down], or None. Returns $null when the text is not a gesture.
    .EXAMPLE ConvertFrom-PieGesture 'ctrl+rightdrag'   # Text = 'Ctrl+RightDrag'
    #>
    [CmdletBinding()]
    param([Parameter(Position = 0)][AllowEmptyString()][AllowNull()][string]$Gesture)
    if ([string]::IsNullOrWhiteSpace($Gesture)) { return $null }
    $t = $Gesture.Trim()
    $g = [ordered]@{ None = $false; Ctrl = $false; Shift = $false; Alt = $false; Button = ''; Action = ''; Wheel = $false; WheelDirection = ''; Text = '' }
    if ($t -eq 'None') { $g.None = $true; $g.Text = 'None'; return $g }
    $m = [regex]::Match($t, $Script:GestureRx, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $m.Success) { return $null }
    foreach ($c in $m.Groups['m'].Captures) {
        switch ($c.Value) { 'Ctrl' { $g.Ctrl = $true } 'Shift' { $g.Shift = $true } 'Alt' { $g.Alt = $true } }
    }
    if ($m.Groups['w'].Success) {
        $g.Wheel = $true; $g.Button = 'Wheel'; $g.Action = 'Wheel'
        $g.WheelDirection = Get-PieCanonicalWord $m.Groups['wd'].Value @('Up', 'Down')
    }
    else {
        $g.Button = Get-PieCanonicalWord $m.Groups['b'].Value @('Left', 'Right', 'Middle', 'X1', 'X2')
        $g.Action = Get-PieCanonicalWord $m.Groups['a'].Value @('Click', 'DoubleClick', 'Drag', 'Hold', 'Press')
    }
    $g.Text = ConvertTo-PieGestureText -Button $g.Button -Action $g.Action -Ctrl:$g.Ctrl -Shift:$g.Shift -Alt:$g.Alt -WheelDirection $g.WheelDirection
    return $g
}

function ConvertTo-PieGestureText {
    <# .SYNOPSIS Canonical gesture text, modifiers in the order Ctrl, Shift, Alt. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Button, [string]$Action = '', [switch]$Ctrl, [switch]$Shift, [switch]$Alt, [string]$WheelDirection = '')
    $p = ''
    if ($Ctrl) { $p += 'Ctrl+' }
    if ($Shift) { $p += 'Shift+' }
    if ($Alt) { $p += 'Alt+' }
    if ($Button -eq 'Wheel') { return "$($p)Wheel$WheelDirection" }
    return "$p$Button$Action"
}

function Resolve-PieGesture {
    <#
    .SYNOPSIS Maps a mouse gesture to an action: Open, Invoke, Move, Resize, Pin, Value, or the
              WheelAction (CycleItems, CycleRings, Resize) for a plain wheel; '' when unbound.
    .EXAMPLE Resolve-PieGesture -Settings $s -Gesture 'Ctrl+WheelUp'   # Resize
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Settings, [Parameter(Mandatory)][string]$Gesture)
    $g = ConvertFrom-PieGesture -Gesture $Gesture
    if (-not $g -or $g.None) { return '' }
    foreach ($gk in $Script:GestureKeys.Keys) {
        $b = ConvertFrom-PieGesture -Gesture ([string]$Settings[$gk])
        if (-not $b -or $b.None) { continue }
        if ($b.Ctrl -ne $g.Ctrl -or $b.Shift -ne $g.Shift -or $b.Alt -ne $g.Alt) { continue }
        if ($g.Wheel) {
            if ($b.Wheel -and (-not $b.WheelDirection -or $b.WheelDirection -eq $g.WheelDirection)) { return $Script:GestureKeys[$gk] }
            continue
        }
        if ($b.Button -eq $g.Button -and $b.Action -eq $g.Action) { return $Script:GestureKeys[$gk] }
    }
    if ($g.Wheel -and -not ($g.Ctrl -or $g.Shift -or $g.Alt)) {
        $wa = [string]$Settings.WheelAction
        if ($wa -and $wa -ne 'None') { return $wa }
    }
    return ''
}

function ConvertFrom-PieKeyGesture {
    <# .SYNOPSIS Parses a key gesture such as 'Ctrl+P', 'F2' or 'Shift+Tab' (WPF Key names); $null if invalid. #>
    [CmdletBinding()]
    param([Parameter(Position = 0)][AllowEmptyString()][AllowNull()][string]$Gesture)
    if ([string]::IsNullOrWhiteSpace($Gesture)) { return $null }
    $g = [ordered]@{ None = $false; Ctrl = $false; Shift = $false; Alt = $false; Key = ''; Text = '' }
    $t = $Gesture.Trim()
    if ($t -eq 'None') { $g.None = $true; $g.Text = 'None'; return $g }
    $parts = @($t -split '\+')
    $key = $parts[$parts.Count - 1]
    $keyRx = '^([A-Z]|D[0-9]|F([1-9]|1[0-9]|2[0-4])|NumPad[0-9]|Space|Return|Enter|Tab|Escape|Back|Delete|Insert|Home|End|PageUp|PageDown|Up|Down|Left|Right|OemPlus|OemMinus|Add|Subtract)$'
    if ($key -notmatch $keyRx) { return $null }
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        switch ($parts[$i]) {
            'Ctrl' { $g.Ctrl = $true } 'Shift' { $g.Shift = $true } 'Alt' { $g.Alt = $true }
            default { return $null }
        }
    }
    if ($key -eq 'Enter') { $key = 'Return' }
    if ($key.Length -eq 1) { $key = $key.ToUpperInvariant() }
    else {
        $key = Get-PieCanonicalWord $key @('Space', 'Return', 'Tab', 'Escape', 'Back', 'Delete', 'Insert', 'Home', 'End', 'PageUp', 'PageDown',
            'Up', 'Down', 'Left', 'Right', 'OemPlus', 'OemMinus', 'Add', 'Subtract')
        if ($key -match '^(?i)numpad([0-9])$') { $key = 'NumPad' + $Matches[1] }
        elseif ($key -match '^(?i)d([0-9])$') { $key = 'D' + $Matches[1] }
        elseif ($key -match '^(?i)f([0-9]+)$') { $key = 'F' + $Matches[1] }
    }
    $g.Key = $key
    $p = ''
    if ($g.Ctrl) { $p += 'Ctrl+' }
    if ($g.Shift) { $p += 'Shift+' }
    if ($g.Alt) { $p += 'Alt+' }
    $g.Text = $p + $key
    return $g
}

function Resolve-PieKey {
    <#
    .SYNOPSIS Maps a key press (WPF Key name) to a menu action: Direction (with Angle), Next, Previous,
              First, Last, Activate, Toggle, Back, Close, Pin, Grow, Shrink, ResetSize or AccessKey (Char).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Settings, [Parameter(Mandatory)][string]$Key, [switch]$Ctrl, [switch]$Shift, [switch]$Alt)
    $r = [ordered]@{ Action = ''; Angle = $null; Char = ''; Key = $Key }
    $k = $Key
    if ($k -eq 'Enter') { $k = 'Return' }
    $pin = ConvertFrom-PieKeyGesture -Gesture ([string]$Settings.PinKey)
    if ($pin -and -not $pin.None -and $pin.Key -eq $k -and $pin.Ctrl -eq [bool]$Ctrl -and $pin.Shift -eq [bool]$Shift -and $pin.Alt -eq [bool]$Alt) {
        $r.Action = 'Pin'; return $r
    }
    if ($Ctrl) {
        if ($k -eq 'OemPlus' -or $k -eq 'Add') { $r.Action = 'Grow' }
        elseif ($k -eq 'OemMinus' -or $k -eq 'Subtract') { $r.Action = 'Shrink' }
        elseif ($k -eq 'D0' -or $k -eq 'NumPad0') { $r.Action = 'ResetSize' }
        return $r
    }
    $nav = ConvertTo-PieBool $Settings.KeyboardNav
    $dirs = @{ Right = 0; Down = 90; Left = 180; Up = 270; NumPad6 = 0; NumPad3 = 45; NumPad2 = 90; NumPad1 = 135; NumPad4 = 180; NumPad7 = 225; NumPad8 = 270; NumPad9 = 315 }
    if ($nav -and $dirs.ContainsKey($k)) { $r.Action = 'Direction'; $r.Angle = [double]$dirs[$k]; return $r }
    switch ($k) {
        'Tab'    { if ($nav) { if ($Shift) { $r.Action = 'Previous' } else { $r.Action = 'Next' } }; return $r }
        'Home'   { if ($nav) { $r.Action = 'First' }; return $r }
        'End'    { if ($nav) { $r.Action = 'Last' }; return $r }
        'Return' { $r.Action = 'Activate'; return $r }
        'Space'  { $r.Action = 'Toggle'; return $r }
        'Escape' { if (ConvertTo-PieBool $Settings.EscBack) { $r.Action = 'Back' } else { $r.Action = 'Close' }; return $r }
        'Back'   { $r.Action = 'Back'; return $r }
    }
    if (-not $Alt -and (ConvertTo-PieBool $Settings.AccessKeys)) {
        if ($k -match '^[A-Za-z]$') { $r.Action = 'AccessKey'; $r.Char = $k.ToUpperInvariant() }
        elseif ($k -match '^D([0-9])$') { $r.Action = 'AccessKey'; $r.Char = $Matches[1] }
    }
    return $r
}

# ---- Session state machine and results ------------------------------------------------------------

function New-PieSession {
    <#
    .SYNOPSIS Starts a menu session: cascade stack, toggle and radio states, multi-selection, values.
    .DESCRIPTION
        Renderers call Invoke-PieAction with what the user did and act on the outcome (open a
        cascade, go back, close); Invoke-PieCallback then runs the callbacks. Both renderers use the
        same session, so their results are identical. States: toggles by Path, radio groups by Group.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Model,
        [Parameter(Mandatory)][hashtable]$Settings,
        [ValidateSet('Pie', 'ContextMenu')][string]$Renderer = 'Pie',
        [hashtable]$States,
        [scriptblock]$OnInvoke, [scriptblock]$OnToggle, [scriptblock]$OnValue, [scriptblock]$OnCancel, [scriptblock]$OnClosed
    )
    $st = @{}
    foreach ($n in (Get-PieMenuNodes -Model $Model)) {
        if ($n.Kind -eq 'Toggle') { $st[$n.Path] = [bool]$n.IsChecked }
        elseif ($n.Kind -eq 'Radio' -and $n.IsChecked) { $st[$n.Group] = $n.Id }
    }
    if ($States) { foreach ($k in $States.Keys) { $st[$k] = $States[$k] } }
    $stack = New-Object System.Collections.ArrayList
    [void]$stack.Add([ordered]@{ Path = ''; Node = $null; Hover = $null })
    return [ordered]@{
        SessionType = 'PieSession'; Model = $Model; Settings = $Settings; Renderer = $Renderer
        Stack = $stack; States = $st; Selected = (New-Object System.Collections.ArrayList)
        Value = $null; ValueMode = ''; ValueItem = $null
        Persistent = $false; Closed = $false; Result = $null; LastResult = $null
        Callbacks = @{ OnInvoke = $OnInvoke; OnToggle = $OnToggle; OnValue = $OnValue; OnCancel = $OnCancel; OnClosed = $OnClosed }
        Log = (New-Object System.Collections.ArrayList)
    }
}

function Test-PieItemChecked {
    <# .SYNOPSIS Whether a Toggle or Radio item is checked in this session. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session, [Parameter(Mandatory)]$Node)
    if ($Node.Kind -eq 'Toggle') { return [bool]$Session.States[$Node.Path] }
    if ($Node.Kind -eq 'Radio') { return ([string]$Session.States[$Node.Group] -eq [string]$Node.Id) }
    return $false
}

function Test-PieItemSelected {
    <# .SYNOPSIS Whether an item is in the multi-selection. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session, [Parameter(Mandatory)]$Node)
    return ($Session.Selected -contains [string]$Node.Path)
}

function New-PieMenuResult {
    <#
    .SYNOPSIS The PieMenuResult shape shared by every renderer.
    .DESCRIPTION
        Menu, Kind (Command, Toggle, Radio, Value, Multi, Cancel), Id, Path, Label, Item, Items, Ids,
        IsChecked, States, Value, Ring, Distance, Gesture, Cancelled, Renderer, Time.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Session,
        $Node,
        [Parameter(Mandatory)][ValidateSet('Command', 'Toggle', 'Radio', 'Value', 'Multi', 'Cancel')][string]$Kind,
        $Value,
        [object[]]$Items,
        $Hit,
        [string]$Gesture = '',
        [switch]$Cancelled
    )
    $list = @($Items | Where-Object { $null -ne $_ })
    $dist = $null
    if ($Hit -and (ConvertTo-PieBool $Session.Settings.DistanceValue)) { $dist = [double]$Hit.NormalizedDistance }
    $ring = -1
    if ($Hit) { $ring = [int]$Hit.Ring } elseif ($Node) { $ring = [int]$Node.Ring }
    $checked = $null
    if ($Node -and ($Node.Kind -eq 'Toggle' -or $Node.Kind -eq 'Radio')) { $checked = Test-PieItemChecked -Session $Session -Node $Node }
    $id = ''; $path = ''; $label = ''
    if ($Node) { $id = [string]$Node.Id; $path = [string]$Node.Path; $label = [string]$Node.Label }
    return [pscustomobject]@{
        PSTypeName = 'PieMenu.Result'
        Menu = [string]$Session.Model.Name
        Kind = $Kind
        Id = $id
        Path = $path
        Label = $label
        Item = $Node
        Items = $list
        Ids = @($list | ForEach-Object { [string]$_.Id })
        IsChecked = $checked
        States = (Copy-PieMenuObject $Session.States)
        Value = $Value
        Ring = $ring
        Distance = $dist
        Gesture = $Gesture
        Cancelled = [bool]$Cancelled
        Renderer = [string]$Session.Renderer
        Time = [DateTime]::Now
    }
}

function Invoke-PieAction {
    <#
    .SYNOPSIS Applies one user action to a session and returns the outcome.
    .DESCRIPTION
        Actions: Hover, Activate, Back, Cancel, ToggleSelect, CommitMulti, BeginValue, UpdateValue,
        CommitValue, Close. The outcome tells the renderer what to do: Open (a submenu node to show),
        Back (the level that closed), Close (the menu should close), Result (a PieMenuResult),
        Preview (a live value update), Ignored (why nothing happened).
        A pinned or torn-off menu sets Session.Persistent, so picks produce results but do not close it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Session,
        [Parameter(Mandatory)]
        [ValidateSet('Hover', 'Activate', 'Back', 'Cancel', 'ToggleSelect', 'CommitMulti', 'BeginValue', 'UpdateValue', 'CommitValue', 'Close')]
        [string]$Action,
        [AllowEmptyString()][string]$Path = '',
        $Node,
        $Hit,
        $Value,
        [string]$Gesture = ''
    )
    $o = [ordered]@{ Action = $Action; Node = $null; Changed = $false; Close = $false; Result = $null; Open = $null; Back = $null; Popped = 0; Preview = $false; Ignored = '' }
    if ($Session.Closed) { $o.Ignored = 'Closed'; return $o }
    if (-not $Node -and $Path) { $Node = $Session.Model.ByPath[$Path] }
    $o.Node = $Node
    $s = $Session.Settings
    $stack = $Session.Stack
    $stay = [bool]$Session.Persistent
    switch ($Action) {
        'Hover' {
            $stack[$stack.Count - 1].Hover = $Node
            $o.Changed = $true
        }
        'Activate' {
            if (-not $Node) { $o.Ignored = 'NoItem'; break }
            if (-not $Node.Enabled) { $o.Ignored = 'Disabled'; break }
            $kind = [string]$Node.Kind
            if ($kind -eq 'Label') { $o.Ignored = 'Label' }
            elseif ($kind -eq 'Submenu') {
                while ($stack.Count -gt 1 -and $stack[$stack.Count - 1].Path -ne $Node.ParentPath) {
                    $stack.RemoveAt($stack.Count - 1)
                    $o.Popped++
                }
                [void]$stack.Add([ordered]@{ Path = [string]$Node.Path; Node = $Node; Hover = $null })
                $o.Open = $Node
                $o.Changed = $true
            }
            elseif ($kind -eq 'Toggle' -or $kind -eq 'Radio') {
                if ($kind -eq 'Toggle') { $Session.States[$Node.Path] = -not [bool]$Session.States[$Node.Path] }
                else { $Session.States[$Node.Group] = [string]$Node.Id }
                $o.Result = New-PieMenuResult -Session $Session -Node $Node -Kind $kind -Hit $Hit -Gesture $Gesture
                $o.Changed = $true
                $o.Close = -not ($stay -or $Node.StaysOpen -or (ConvertTo-PieBool $s.StaysOpenOnToggle) -or [string]$s.SelectionMode -eq 'Multiple')
            }
            elseif ($kind -eq 'Value') {
                $v = $Value
                if ($null -eq $v) {
                    $d = 0.0
                    if ($Hit) { $d = [double]$Hit.NormalizedDistance }
                    $v = [double]$Node.ValueMin + ([double]$Node.ValueMax - [double]$Node.ValueMin) * $d
                }
                $o.Result = New-PieMenuResult -Session $Session -Node $Node -Kind 'Value' -Value $v -Hit $Hit -Gesture $Gesture
                $o.Close = -not ($stay -or $Node.StaysOpen)
            }
            elseif ([string]$s.SelectionMode -eq 'Multiple') {
                if ($Session.Selected -contains [string]$Node.Path) { $Session.Selected.Remove([string]$Node.Path) }
                else { [void]$Session.Selected.Add([string]$Node.Path) }
                $o.Changed = $true
            }
            else {
                $o.Result = New-PieMenuResult -Session $Session -Node $Node -Kind 'Command' -Hit $Hit -Gesture $Gesture
                $o.Close = -not ($stay -or $Node.StaysOpen -or -not (ConvertTo-PieBool $s.CloseOnInvoke))
            }
        }
        'Back' {
            if ($stack.Count -gt 1) {
                $o.Back = $stack[$stack.Count - 1]
                $stack.RemoveAt($stack.Count - 1)
                $o.Changed = $true
            }
            else {
                $o.Result = New-PieMenuResult -Session $Session -Kind 'Cancel' -Cancelled -Gesture $Gesture
                $o.Close = $true
            }
        }
        { $_ -eq 'Cancel' -or $_ -eq 'Close' } {
            $o.Result = New-PieMenuResult -Session $Session -Kind 'Cancel' -Cancelled -Gesture $Gesture
            $o.Close = $true
        }
        'ToggleSelect' {
            if ($Node -and $Node.Enabled) {
                if ($Session.Selected -contains [string]$Node.Path) { $Session.Selected.Remove([string]$Node.Path) }
                else { [void]$Session.Selected.Add([string]$Node.Path) }
                $o.Changed = $true
            }
        }
        'CommitMulti' {
            $nodes = @(foreach ($p in @($Session.Selected)) { $Session.Model.ByPath[$p] })
            $o.Result = New-PieMenuResult -Session $Session -Kind 'Multi' -Items $nodes -Gesture $Gesture
            $o.Close = -not $stay
            if ($stay) { $Session.Selected.Clear() }
        }
        'BeginValue' {
            if ($Value) { $Session.ValueMode = [string]$Value } else { $Session.ValueMode = [string]$s.Value2DMode }
            $Session.ValueItem = $Node
            $Session.Value = $null
            $o.Changed = $true
        }
        'UpdateValue' {
            $Session.Value = $Value
            $o.Result = New-PieMenuResult -Session $Session -Node $Session.ValueItem -Kind 'Value' -Value $Value -Hit $Hit -Gesture $Gesture
            $o.Preview = $true
            $o.Changed = $true
        }
        'CommitValue' {
            $v = $Value
            if ($null -eq $v) { $v = $Session.Value }
            $o.Result = New-PieMenuResult -Session $Session -Node $Session.ValueItem -Kind 'Value' -Value $v -Hit $Hit -Gesture $Gesture
            $Session.ValueMode = ''
            $o.Close = -not $stay
        }
    }
    if ($o.Result -and -not $o.Preview) { $Session.LastResult = $o.Result }
    if ($o.Close) {
        $Session.Closed = $true
        $Session.Result = $o.Result
    }
    $p = ''
    if ($Node) { $p = [string]$Node.Path }
    [void]$Session.Log.Add(("$Action $p").Trim())
    return $o
}

function Invoke-PieCallback {
    <#
    .SYNOPSIS Runs the session callbacks for an outcome: OnCancel, OnValue (previews), OnToggle or
              OnInvoke, then OnClosed when the menu closes. Returns the errors the callbacks threw.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Session, [Parameter(Mandatory)]$Outcome)
    $errors = New-Object System.Collections.ArrayList
    $cb = $Session.Callbacks
    $r = $Outcome.Result
    $run = {
        param($Block, $Argument)
        if ($Block) {
            try { [void](& $Block $Argument) }
            catch { [void]$errors.Add($_) }
        }
    }
    if ($r) {
        if ($r.Cancelled) { & $run $cb.OnCancel $r }
        elseif ($Outcome.Preview) { & $run $cb.OnValue $r }
        elseif ($r.Kind -eq 'Toggle' -or $r.Kind -eq 'Radio') { & $run $cb.OnToggle $r }
        else { & $run $cb.OnInvoke $r }
    }
    if ($Outcome.Close) { & $run $cb.OnClosed $r }
    return $errors.ToArray()
}

# ---- Literals and the settings reference ---------------------------------------------------------

function ConvertTo-PieMenuLiteral {
    <#
    .SYNOPSIS PowerShell source text for a value: strings, numbers, booleans, $null, arrays, hashtables.
    .DESCRIPTION
        Plain ASCII strings use single quotes. Other strings use double quotes with escapes; non-ASCII
        characters become `u{...} for -Engine 7.x and $([char]0x....) for 5.1, so 5.1 output stays ASCII.
    #>
    [CmdletBinding()]
    param([Parameter(Position = 0)][AllowNull()]$Value, [ValidateSet('5.1', '7.x')][string]$Engine = '5.1')
    if ($null -eq $Value) { return '$null' }
    if ($Value -is [bool]) { if ($Value) { return '$true' } else { return '$false' } }
    if ($Value -is [string]) { return (ConvertTo-PieStringLiteral -Text $Value -Engine $Engine) }
    if ($Value -is [double] -or $Value -is [single] -or $Value -is [decimal]) {
        return ([double]$Value).ToString('R', [System.Globalization.CultureInfo]::InvariantCulture)
    }
    if ($Value -is [ValueType]) { return ([string]$Value) }
    if ($Value -is [System.Collections.IDictionary]) {
        $parts = foreach ($k in $Value.Keys) {
            $key = [string]$k
            if ($key -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { $key = ConvertTo-PieStringLiteral -Text $key -Engine $Engine }
            '{0} = {1}' -f $key, (ConvertTo-PieMenuLiteral -Value $Value[$k] -Engine $Engine)
        }
        if (@($parts).Count -eq 0) { return '@{}' }
        return '@{ ' + (@($parts) -join '; ') + ' }'
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $parts = foreach ($i in $Value) { ConvertTo-PieMenuLiteral -Value $i -Engine $Engine }
        return '@(' + (@($parts) -join ', ') + ')'
    }
    return (ConvertTo-PieStringLiteral -Text ([string]$Value) -Engine $Engine)
}

function ConvertTo-PieStringLiteral {
    param([AllowEmptyString()][string]$Text, [string]$Engine = '5.1')
    $plain = $true
    foreach ($ch in $Text.ToCharArray()) { if ([int]$ch -lt 32 -or [int]$ch -gt 126) { $plain = $false; break } }
    if ($plain) { return "'" + $Text.Replace("'", "''") + "'" }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $i = 0
    while ($i -lt $Text.Length) {
        $ch = $Text[$i]
        $code = [int]$ch
        $len = 1
        if ([char]::IsHighSurrogate($ch) -and $i + 1 -lt $Text.Length) { $code = [char]::ConvertToUtf32($ch, $Text[$i + 1]); $len = 2 }
        if ($code -eq 34) { [void]$sb.Append('`"') }
        elseif ($code -eq 96) { [void]$sb.Append('``') }
        elseif ($code -eq 36) { [void]$sb.Append('`$') }
        elseif ($code -eq 10) { [void]$sb.Append('`n') }
        elseif ($code -eq 13) { [void]$sb.Append('`r') }
        elseif ($code -eq 9) { [void]$sb.Append('`t') }
        elseif ($code -ge 32 -and $code -le 126) { [void]$sb.Append($ch) }
        elseif ($Engine -eq '7.x') { [void]$sb.Append('`u{' + $code.ToString('X') + '}') }
        elseif ($code -gt 0xFFFF) { [void]$sb.Append(('$([char]::ConvertFromUtf32(0x{0:X}))' -f $code)) }
        else { [void]$sb.Append(('$([char]0x{0:X4})' -f $code)) }
        $i += $len
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

function Export-PieMenuSettingsDoc {
    <#
    .SYNOPSIS Markdown reference of every setting, item property, kind, gesture and bundle (SETTINGS.md).
    .DESCRIPTION Generated from the schemas and data tables; Tests\Invoke-PieMenuTests.ps1 -UpdateDocs writes it.
    #>
    [CmdletBinding()]
    param()
    $sb = New-Object System.Text.StringBuilder
    $line = { param([string]$Text = '') [void]$sb.Append($Text).Append("`n") }
    $cell = { param($Text) ([string]$Text).Replace('|', '\|') }
    $lit = {
        param($V)
        if ($V -is [System.Collections.IList] -and -not ($V -is [string]) -and @($V).Count -eq 0) { return '@()' }
        ConvertTo-PieMenuLiteral -Value $V
    }
    & $line '# PieMenu settings reference'
    & $line
    & $line ('Generated by `Export-PieMenuSettingsDoc` from `Modules/PieMenu.Core/<version>/Data/*.psd1` (settings schema version {0}).' -f $Script:SchemaVersion)
    & $line 'Do not edit by hand: change the schema, then run `Tests\Invoke-PieMenuTests.ps1 -UpdateDocs`. See EXTENDING.md.'
    & $line
    & $line 'Settings are resolved in layers: schema defaults, then the global settings (Workbench Settings tab), then a preset, then the menu''s own settings. Inside a layer, bundle names (Layout, Theme, Border, FontPreset, Palette) apply first and the layer''s other keys after them.'
    & $line
    $steps = @((Get-PieMenuData -Name 'Settings.Schema').Steps)
    & $line '## Contents'
    & $line
    foreach ($st in $steps) { & $line ('- [{0}](#{1}) - {2}' -f $st.Label, (($st.Label.ToLowerInvariant() -replace '[^a-z0-9 -]', '') -replace ' ', '-'), $st.Tip) }
    & $line '- [Item properties](#item-properties)'
    & $line '- [Item kinds](#item-kinds)'
    & $line '- [Gestures and keys](#gestures-and-keys)'
    & $line '- [Bundles](#bundles)'
    & $line '- [Presets](#presets)'
    & $line
    $all = @((Get-PieSettingIndex).Values)
    foreach ($st in $steps) {
        & $line ('## {0}' -f $st.Label)
        & $line
        & $line $st.Tip
        & $line
        $rows = @($all | Where-Object { $_.Step -eq $st.Key })
        if ($rows.Count -eq 0) {
            if ($st.Key -eq 'Items') { & $line 'Items are edited in the item tree; see [Item properties](#item-properties).' }
            & $line
            continue
        }
        & $line '| Key | Type | Default | Range or choices | Since | Description |'
        & $line '|---|---|---|---|---|---|'
        foreach ($e in $rows) {
            $range = ''
            if ($e.ContainsKey('Min') -or $e.ContainsKey('Max')) { $range = '{0} .. {1}' -f $e.Min, $e.Max }
            if ($e.ContainsKey('Choices')) { $range = (@($e.Choices) -join ', ') }
            if ($e.ContainsKey('ChoicesFrom')) { $range = 'see [{0}](#bundles)' -f $e.ChoicesFrom }
            $type = [string]$e.Type
            if ($e.ContainsKey('Bundle')) { $type += ' (bundle)' }
            if ($e.ContainsKey('Scope') -and $e.Scope -eq 'Codegen') { $type += ', code only' }
            if ($e.ContainsKey('AllowAuto') -and $e.AllowAuto) { $type += ' or Auto' }
            & $line ('| `{0}` | {1} | `{2}` | {3} | {4} | {5} |' -f $e.Key, $type, (& $cell (& $lit $e.Default)), (& $cell $range), $e.Since, (& $cell $e.Tip))
        }
        & $line
    }
    & $line '## Item properties'
    & $line
    $aliases = @((Get-PieMenuData -Name 'Items.Schema').Aliases.GetEnumerator() | Sort-Object Name | ForEach-Object { '{0} = {1}' -f $_.Name, $_.Value })
    & $line ('Items can be strings, hashtables or objects. Accepted aliases: ' + ($aliases -join ', ') + '.')
    & $line
    & $line '| Property | Type | Default | Since | Description |'
    & $line '|---|---|---|---|---|'
    Initialize-PieItemSchema
    foreach ($p in $Script:ItemProps) {
        $type = [string]$p.Type
        if ($p.ContainsKey('Choices')) { $type += ': ' + (@($p.Choices) -join ', ') }
        if ($p.ContainsKey('Runtime') -and $p.Runtime) { $type += ' (run time only)' }
        & $line ('| `{0}` | {1} | `{2}` | {3} | {4} |' -f $p.Name, (& $cell $type), (& $cell (& $lit $p.Default)), $p.Since, (& $cell $p.Tip))
    }
    & $line
    & $line '## Item kinds'
    & $line
    & $line '| Kind | Description |'
    & $line '|---|---|'
    foreach ($k in (Get-PieMenuData -Name 'Items.Schema').Kinds) { & $line ('| `{0}` | {1} |' -f $k.Name, (& $cell $k.Tip)) }
    & $line
    & $line '## Gestures and keys'
    & $line
    & $line 'Mouse gestures: `[Ctrl+][Shift+][Alt+]<Button><Action>` with Button = Left, Right, Middle, X1, X2 and Action = Click, DoubleClick, Drag, Hold, Press; or `[modifiers]Wheel[Up|Down]`; or `None`. Examples: `RightClick`, `Ctrl+RightDrag`, `Ctrl+Wheel`, `MiddleHold`.'
    & $line
    & $line 'Keys use WPF key names with optional modifiers, for example `Ctrl+P`, `F2`, `Shift+Tab`.'
    & $line
    & $line '| Key | Action while the menu is open |'
    & $line '|---|---|'
    & $line '| Arrows, number pad 1-9 | Point at the item in that direction (KeyboardNav) |'
    & $line '| Tab, Shift+Tab, Home, End | Next, previous, first, last item (KeyboardNav) |'
    & $line '| Enter | Pick the pointed item |'
    & $line '| Space | Toggle the pointed item |'
    & $line '| Esc | Close the open cascade, then the menu (EscBack) |'
    & $line '| Backspace | Close the open cascade |'
    & $line '| Ctrl+Plus, Ctrl+Minus, Ctrl+0 | Grow, shrink, reset the size |'
    & $line '| PinKey (Ctrl+P) | Pin or unpin |'
    & $line '| Letters, digits | Access keys (AccessKeys) |'
    & $line
    & $line '## Bundles'
    & $line
    foreach ($kind in @('Layouts', 'Themes', 'Borders', 'Fonts', 'Palettes')) {
        & $line ('### {0}' -f $kind)
        & $line
        & $line '| Name | Label | Description |'
        & $line '|---|---|---|'
        foreach ($n in (Get-PieMenuBundle -Kind $kind)) {
            $b = Get-PieMenuBundle -Kind $kind -Name $n
            $tip = ''
            if ($b.Contains('Tip')) { $tip = [string]$b.Tip }
            if ($kind -eq 'Palettes') { $tip = (@($b.Colors) -join ' ') }
            if ($kind -eq 'Fonts') { $tip = '{0} {1} {2}' -f $b.Settings.FontFamily, $b.Settings.FontSize, $b.Settings.FontWeight }
            if ($kind -eq 'Borders') { $tip = '{0}; thickness {1}' -f $tip, $b.Settings.BorderThickness }
            & $line ('| `{0}` | {1} | {2} |' -f $n, (& $cell $b.Label), (& $cell $tip))
        }
        & $line
    }
    & $line '## Presets'
    & $line
    & $line '| Name | Category | Description |'
    & $line '|---|---|---|'
    foreach ($p in (Get-PieMenuData -Name 'Presets').Presets) {
        & $line ('| `{0}` | {1} | {2} |' -f $p.Name, $p.Category, (& $cell $p.Description))
    }
    return $sb.ToString()
}

Export-ModuleMember -Function @(
    'Get-PieMenuCoreVersion', 'Get-PieMenuData', 'Set-PieMenuData', 'Get-PieMenuSchema', 'Get-PieMenuBundle', 'Get-PieSettingChoices',
    'Copy-PieMenuObject', 'ConvertTo-PieHashtable', 'ConvertTo-PieBool', 'ConvertTo-PieNumber', 'Get-PieClamp',
    'ConvertFrom-PieColor', 'ConvertTo-PieColorText', 'Test-PieColorText', 'Get-PieColorBlend', 'Get-PieLuminance',
    'Get-PieContrastColor', 'Get-PieAutoColor', 'ConvertFrom-PieHsv', 'ConvertTo-PieIconText',
    'Get-PieMenuDefaultSettings', 'Merge-PieMenuSettings', 'Update-PieMenuSettings', 'Compare-PieMenuSettings', 'Test-PieSameValue',
    'Test-PieMenuSettings', 'Export-PieMenuSettings', 'Import-PieMenuSettings',
    'ConvertTo-PieMenuModel', 'Get-PieMenuNodes', 'Get-PieMenuNode', 'Get-PieMenuLevel', 'ConvertTo-PieMenuItemData',
    'Get-PieCannedItems', 'Get-PieMenuPreset', 'Save-PieMenuPreset',
    'Get-PieLayout', 'Get-PieHit', 'Select-PieWedgeByAngle', 'Select-PieNextWedge', 'Find-PieAccessKeyItem',
    'Get-PieCascadePlacement', 'Get-PieValue2D',
    'ConvertFrom-PieGesture', 'ConvertTo-PieGestureText', 'Resolve-PieGesture', 'ConvertFrom-PieKeyGesture', 'Resolve-PieKey',
    'New-PieSession', 'Invoke-PieAction', 'New-PieMenuResult', 'Test-PieItemChecked', 'Test-PieItemSelected', 'Invoke-PieCallback',
    'ConvertTo-PieMenuLiteral', 'Export-PieMenuSettingsDoc'
)
