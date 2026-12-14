<#
.SYNOPSIS
    Headless tests for PieMenu.Core, the spec coverage file, SETTINGS.md and side-by-side versions.

.DESCRIPTION
    Runs without WPF on Windows PowerShell 5.1 and PowerShell 7.x. Only failures and one summary
    line are printed; the exit code is 0 when every test passes. Each test is tagged with the spec
    IDs it checks (see SPEC_COVERAGE.md), and the summary counts the IDs that have automated checks.

.PARAMETER UpdateDocs
    Regenerate SETTINGS.md from the schemas before testing it.

.PARAMETER Filter
    Run only tests whose name matches this wildcard.

.EXAMPLE
    powershell -NoProfile -File Tests\Invoke-PieMenuTests.ps1
.EXAMPLE
    pwsh -NoProfile -File Tests\Invoke-PieMenuTests.ps1 -UpdateDocs
#>
[CmdletBinding()]
param(
    [switch]$UpdateDocs,
    [string]$Filter = '*',
    [switch]$SkipSideBySide,
    [switch]$ListSpecs
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$Root = Split-Path -Parent $PSScriptRoot
$pins = Import-PowerShellDataFile -Path (Join-Path $Root 'PieMenu.Versions.psd1')
# PowerShell 7 on Windows loads the WPF assemblies at startup; note what is there before Core arrives.
$Script:WpfNames = @('PresentationFramework', 'PresentationCore', 'WindowsBase')
$Script:WpfAtStart = @([AppDomain]::CurrentDomain.GetAssemblies() | ForEach-Object { $_.GetName().Name } | Where-Object { $Script:WpfNames -contains $_ })
& (Join-Path $Root 'Import-PieMenuModules.ps1') -Module Core

$Script:Results = New-Object System.Collections.ArrayList
$Script:SpecHits = @{}

function Test-Case {
    param([Parameter(Mandatory, Position = 0)][string]$Name, [Parameter(Mandatory, Position = 1)][scriptblock]$Body, [string[]]$Spec = @())
    if ($Name -notlike $Filter) { return }
    $ok = $true
    $msg = ''
    try { [void](& $Body) }
    catch { $ok = $false; $msg = "$($_.Exception.Message) [line $($_.InvocationInfo.ScriptLineNumber)]" }
    [void]$Script:Results.Add([pscustomobject]@{ Name = $Name; Spec = $Spec; Passed = $ok; Message = $msg })
    if ($ok) { foreach ($s in $Spec) { $Script:SpecHits[$s] = 1 + [int]$Script:SpecHits[$s] } }
    else { Write-Host "FAIL  $Name : $msg" -ForegroundColor Red }
}

function Assert-True { param($Condition, [string]$Message = 'Expected true') if (-not $Condition) { throw $Message } }
function Assert-Equal {
    param($Expected, $Actual, [string]$Message = '')
    if (-not (Test-PieSameValue $Expected $Actual)) { throw "Expected <$Expected> but got <$Actual>. $Message" }
}
function Assert-Near {
    param([double]$Expected, [double]$Actual, [double]$Tolerance = 0.001, [string]$Message = '')
    if ([Math]::Abs($Expected - $Actual) -gt $Tolerance) { throw "Expected $Expected (+/- $Tolerance) but got $Actual. $Message" }
}
function Assert-Throws {
    param([scriptblock]$Body, [string]$Like = '*')
    $threw = $false
    try { [void](& $Body) } catch { $threw = $true; $m = $_.Exception.Message }
    if (-not $threw) { throw 'Expected an exception.' }
    if ($m -notlike $Like) { throw "Threw '$m'; expected text like '$Like'." }
}
function Get-Issue { param($Issues, [string]$Key) @($Issues | Where-Object { $_.Key -eq $Key -and $_.Severity -eq 'Error' }) }
function New-TestLayout {
    param($Items, [hashtable]$Settings = @{}, [string]$Path = '')
    $s = Merge-PieMenuSettings $Settings
    $m = ConvertTo-PieMenuModel $Items
    [pscustomobject]@{ Settings = $s; Model = $m; Layout = (Get-PieLayout -Model $m -Settings $s -ParentPath $Path) }
}
function Get-PointAt {
    # Canvas point at angle (degrees) and radius from the layout center.
    param($Layout, [double]$Angle, [double]$Radius)
    $r = $Angle * [Math]::PI / 180
    @{ X = $Layout.CenterX + $Radius * [Math]::Cos($r); Y = $Layout.CenterY + $Radius * [Math]::Sin($r) }
}
function Get-HitAt {
    param($Layout, [double]$Angle, [double]$Radius)
    $p = Get-PointAt $Layout $Angle $Radius
    Get-PieHit -Layout $Layout -X $p.X -Y $p.Y
}
function New-PresetSession {
    param([string]$Preset, [hashtable]$Extra = @{}, [string]$Renderer = 'Pie')
    $p = Get-PieMenuPreset -Name $Preset
    $s = Merge-PieMenuSettings @($p.Settings, $Extra)
    $m = ConvertTo-PieMenuModel $p.Items -Name $p.Name
    New-PieSession -Model $m -Settings $s -Renderer $Renderer
}

$coreDir = Join-Path $Root ("Modules\PieMenu.Core\{0}" -f $pins['PieMenu.Core'])

# ---- Data, schema and bundles ------------------------------------------------------------------

Test-Case 'Import helper loads exactly the pinned Core version' -Spec 'R1', 'R2' {
    $m = @(Get-Module PieMenu.Core)
    Assert-Equal 1 $m.Count 'one PieMenu.Core loaded'
    Assert-Equal $pins['PieMenu.Core'] $m[0].Version.ToString()
    Assert-Equal $pins['PieMenu.Core'] (Get-PieMenuCoreVersion)
}

Test-Case 'Module sources and data files are ASCII and load' -Spec 'R2' {
    $files = @(Get-ChildItem -Path (Join-Path $Root 'Modules') -Recurse -Include '*.psm1', '*.psd1', '*.ps1')
    $files += @(Get-ChildItem -Path $Root -Filter '*.ps1')
    Assert-True ($files.Count -ge 8) 'expected module files'
    foreach ($f in $files) {
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        $bad = @($bytes | Where-Object { $_ -gt 127 })
        Assert-True ($bad.Count -eq 0) "$($f.Name) contains non-ASCII bytes"
    }
    foreach ($d in @(Get-ChildItem -Path (Join-Path $coreDir 'Data') -Filter '*.psd1')) { [void](Import-PowerShellDataFile -Path $d.FullName) }
}

Test-Case 'Every setting has a key, wizard step, type, default, tip and version' -Spec 'R5' {
    $steps = @(Get-PieMenuSchema -Kind Steps | ForEach-Object { $_.Key })
    Assert-Equal 'Start,Items,Layout,Presentation,Theme,Behavior,Input,Code' ($steps -join ',')
    $seen = @{}
    $lastStep = 0
    foreach ($e in (Get-PieMenuSchema -Kind Settings)) {
        foreach ($f in @('Key', 'Step', 'Type', 'Tip', 'Since')) { Assert-True ($e.ContainsKey($f) -and "$($e[$f])" -ne '') "$($e.Key) lacks $f" }
        Assert-True ($e.ContainsKey('Default')) "$($e.Key) lacks Default"
        Assert-True (-not $seen.ContainsKey($e.Key)) "duplicate key $($e.Key)"
        $seen[$e.Key] = $true
        $pos = [Array]::IndexOf($steps, $e.Step)
        Assert-True ($pos -ge 0) "$($e.Key) has unknown step $($e.Step)"
        Assert-True ($pos -ge $lastStep) "$($e.Key) is out of wizard order"
        $lastStep = $pos
        Assert-True ((Get-PieMenuSchema -Kind Settings | Where-Object { $_.Key -eq $e.Key }).Tip -match '^[\x20-\x7E]+$') "$($e.Key) tip is not ASCII"
    }
    Assert-True ($seen.Count -ge 100) "expected 100+ settings, found $($seen.Count)"
}

Test-Case 'Schema defaults pass validation' -Spec 'R5' {
    $issues = @(Test-PieMenuSettings (Get-PieMenuDefaultSettings))
    Assert-Equal 0 $issues.Count (($issues | ForEach-Object { $_.Message }) -join '; ')
}

Test-Case 'Defaults are the original MyPieMenu colors and geometry' -Spec 'U1' {
    $s = Get-PieMenuDefaultSettings
    $expect = @{ WedgeFill = '#19465D'; WedgeFillAlt = '#235872'; HoverFill = '#167D9C'; WedgeStroke = '#0E2635'; TextColor = '#F7FAFC'
                 DisabledFill = '#48525D'; DisabledText = '#B9C2CB'; HubFill = '#102C3D'; HubStroke = '#5BD6E8'
                 Diameter = 300; HubRadius = 54; StartAngle = -90; GapDegrees = 2; Theme = 'Default' }
    foreach ($k in $expect.Keys) { Assert-Equal $expect[$k] $s[$k] $k }
    # The Default theme bundle must agree with the schema defaults for every key it sets.
    $theme = (Get-PieMenuBundle -Kind Themes -Name Default).Settings
    foreach ($k in $theme.Keys) { Assert-Equal $s[$k] $theme[$k] "Default theme vs schema for $k" }
    $merged = Merge-PieMenuSettings @{ Theme = 'Default' }
    Assert-Equal 0 @(Compare-PieMenuSettings -Settings $merged).Count 'Theme=Default changes nothing'
}

Test-Case 'Every layout, theme, border, font and palette bundle resolves and validates' -Spec 'U5', 'U6', 'U7', 'U8', 'L2' {
    $keyFor = @{ Layouts = 'Layout'; Themes = 'Theme'; Borders = 'Border'; Fonts = 'FontPreset'; Palettes = 'Palette' }
    $minimum = @{ Layouts = 10; Themes = 10; Borders = 7; Fonts = 10; Palettes = 8 }
    foreach ($kind in $keyFor.Keys) {
        $names = @(Get-PieMenuBundle -Kind $kind)
        Assert-True ($names.Count -ge $minimum[$kind]) "$kind has $($names.Count) entries"
        foreach ($n in $names) {
            $s = Merge-PieMenuSettings @{ ($keyFor[$kind]) = $n }
            Assert-Equal $n $s[$keyFor[$kind]]
            $errs = @(Test-PieMenuSettings $s | Where-Object { $_.Severity -eq 'Error' })
            Assert-Equal 0 $errs.Count ("$kind $n : " + (($errs | ForEach-Object { $_.Message }) -join '; '))
        }
    }
    Assert-Throws { Merge-PieMenuSettings @{ Theme = 'NoSuchTheme' } } '*Unknown Themes entry*'
}

Test-Case 'High contrast uses system colors; AutoHighContrast applies it' -Spec 'U7' {
    $hc = Merge-PieMenuSettings @{ Theme = 'HighContrast' }
    foreach ($k in @('WedgeFill', 'HoverFill', 'TextColor', 'HoverText', 'HubStroke')) { Assert-True ($hc[$k] -like 'SystemColors.*') "$k = $($hc[$k])" }
    $auto = Merge-PieMenuSettings @{ Theme = 'Ocean' } -HighContrast
    Assert-Equal 'HighContrast' $auto.Theme
    Assert-Equal 'None' $auto.GradientMode 'gradients are off in high contrast'
    $off = Merge-PieMenuSettings @{ Theme = 'Ocean'; AutoHighContrast = $false } -HighContrast
    Assert-Equal 'Ocean' $off.Theme
    $dark = Merge-PieMenuSettings @{ Theme = 'Dark' }
    Assert-True ((Get-PieLuminance $dark.WedgeFill) -lt 0.05) 'dark theme wedges are dark'
    Assert-True ((Get-PieLuminance $dark.TextColor) -gt 0.7) 'dark theme text is light'
    $by = Merge-PieMenuSettings @{ Theme = 'HCBlackYellow' }
    Assert-Equal '#FFFF00' $by.TextColor
    Assert-Equal 'Bold' $by.Border
}

Test-Case 'Gradient themes bring gradients, palettes and borders' -Spec 'U8', 'U5' {
    $o = Merge-PieMenuSettings @{ Theme = 'Ocean' }
    Assert-Equal 'Radial' $o.GradientMode
    Assert-Equal 8 @($o.PaletteColors).Count
    Assert-Equal 'Glow' $o.Border
    Assert-True ($o.GlowRadius -gt 0) 'Glow border sets a glow radius'
    $su = Merge-PieMenuSettings @{ Theme = 'Sunset' }
    Assert-Equal 'Linear' $su.GradientMode
    Assert-Equal 'Sunset' $su.Palette
}

Test-Case 'Explicit keys beat bundles in a layer; a later bundle restyles' -Spec 'U8', 'M1' {
    $s = Merge-PieMenuSettings @{ Theme = 'Dark'; HoverFill = '#FF8800' }
    Assert-Equal '#FF8800' $s.HoverFill
    Assert-Equal '#2D2D30' $s.WedgeFill
    $s2 = Merge-PieMenuSettings @(@{ HoverFill = '#FF8800' }, @{ Theme = 'Mono' })
    Assert-Equal '#6E6E6E' $s2.HoverFill
    $s3 = Merge-PieMenuSettings @(@{ Palette = 'Pastel' }, @{ PaletteColors = @('#000000', '#FFFFFF') })
    Assert-Equal 2 @($s3.PaletteColors).Count
}

Test-Case 'Opacity for menu, wedges, hover, selection and dimming' -Spec 'U4', 'U9' {
    $idx = @{}
    foreach ($e in (Get-PieMenuSchema -Kind Settings)) { $idx[$e.Key] = $e }
    foreach ($k in @('MenuOpacity', 'WedgeOpacity', 'HoverOpacity', 'SelectionOpacity', 'DimOpacity')) {
        Assert-True $idx.ContainsKey($k) "$k missing"
        Assert-True ([double]$idx[$k].Max -eq 1 -and [double]$idx[$k].Min -gt 0) "$k range"
    }
    Assert-Equal 1 @(Get-Issue (Test-PieMenuSettings @{ HoverOpacity = 1.5 }) 'HoverOpacity').Count
    $g = Merge-PieMenuSettings @{ Theme = 'Glass' }
    Assert-True ($g.MenuOpacity -lt 1 -and $g.WedgeOpacity -lt 1) 'Glass is translucent'
    foreach ($k in @('LockParent', 'DimParent')) { Assert-True $idx.ContainsKey($k) "$k missing" }
}

Test-Case 'Border presets set thickness, dash, double ring and glow' -Spec 'U5' {
    Assert-Equal 0 (Merge-PieMenuSettings @{ Border = 'None' }).BorderThickness
    Assert-Equal 3 (Merge-PieMenuSettings @{ Border = 'Bold' }).BorderThickness
    Assert-Equal '4 2' (Merge-PieMenuSettings @{ Border = 'Dashed' }).BorderDash
    Assert-Equal $true (Merge-PieMenuSettings @{ Border = 'DoubleRing' }).BorderDouble
    Assert-True ((Merge-PieMenuSettings @{ Border = 'Glow' }).GlowRadius -gt 0) 'glow'
}

Test-Case 'Font presets and icon fonts are installed families' -Spec 'U6', 'U3' {
    Add-Type -AssemblyName System.Drawing
    $installed = @{}
    foreach ($f in (New-Object System.Drawing.Text.InstalledFontCollection).Families) { $installed[$f.Name] = $true }
    foreach ($n in (Get-PieMenuBundle -Kind Fonts)) {
        $fam = (Get-PieMenuBundle -Kind Fonts -Name $n).Settings.FontFamily
        Assert-True $installed.ContainsKey($fam) "font preset $n uses $fam, which is not installed"
    }
    foreach ($fam in ((Get-PieMenuDefaultSettings).IconFont -split ',')) {
        Assert-True $installed.ContainsKey($fam.Trim()) "icon font $fam is not installed"
    }
}

Test-Case 'Validation catches bad types, ranges, choices, colors, gestures and keys' -Spec 'M1' {
    $bad = Test-PieMenuSettings @{ Diameter = 'big'; Sweep = 400; Direction = 'Up'; WedgeFill = 'blue!'; TextColor = 'Auto'
                                   HoverFill = 'Auto'; OpenGesture = 'RightWiggle'; PinKey = 'Ctrl+?'; Theme = 'Nope'; ShowPin = 'yes'; Bogus = 1 }
    foreach ($k in @('Diameter', 'Sweep', 'Direction', 'WedgeFill', 'OpenGesture', 'PinKey', 'Theme', 'ShowPin')) {
        Assert-Equal 1 @(Get-Issue $bad $k).Count "error for $k"
    }
    Assert-Equal 0 @(Get-Issue $bad 'TextColor').Count 'TextColor allows Auto'
    Assert-Equal 0 @(Get-Issue $bad 'HoverFill').Count 'HoverFill allows Auto'
    Assert-Equal 1 @($bad | Where-Object { $_.Key -eq 'Bogus' -and $_.Severity -eq 'Warning' }).Count
    Assert-Equal 1 @(Get-Issue (Test-PieMenuSettings @{ WedgeStroke = 'Auto' }) 'WedgeStroke').Count 'WedgeStroke does not allow Auto'
    Assert-Equal 1 @(Get-Issue (Test-PieMenuSettings @{ MinDiameter = 500; MaxDiameter = 300 }) 'MinDiameter').Count
    Assert-Equal 1 @(Get-Issue (Test-PieMenuSettings @{ Diameter = 200; HubRadius = 95 }) 'HubRadius').Count
}

Test-Case 'Duplicate gesture bindings are reported' -Spec 'M1' {
    $i = Test-PieMenuSettings (Merge-PieMenuSettings @{ PinGesture = 'rightdrag' })
    $e = @($i | Where-Object { $_.Severity -eq 'Error' })
    Assert-Equal 1 $e.Count
    Assert-True ($e[0].Message -like '*MoveGesture*PinGesture*' -or $e[0].Message -like '*PinGesture*MoveGesture*') $e[0].Message
}

Test-Case 'Press-drag-release cannot share the move drag' -Spec 'M1' {
    $i = @(Test-PieMenuSettings (Merge-PieMenuSettings @{ OpenMode = 'PressDragRelease' }) | Where-Object { $_.Severity -eq 'Error' })
    Assert-Equal 'MoveGesture' $i[0].Key
    $ok = @(Test-PieMenuSettings (Merge-PieMenuSettings @{ OpenMode = 'PressDragRelease'; MoveGesture = 'Ctrl+RightDrag' }) | Where-Object { $_.Severity -eq 'Error' })
    Assert-Equal 0 $ok.Count
}

Test-Case 'Gesture text is parsed into a canonical form' -Spec 'M1' {
    Assert-Equal 'Ctrl+Shift+RightDrag' (ConvertFrom-PieGesture 'shift+ctrl+rightdrag').Text
    Assert-Equal 'Ctrl+Wheel' (ConvertFrom-PieGesture 'CTRL+WHEEL').Text
    Assert-Equal 'WheelUp' (ConvertFrom-PieGesture 'wheelup').Text
    Assert-Equal 'Alt+X2Click' (ConvertFrom-PieGesture 'Alt+X2Click').Text
    Assert-Equal $true (ConvertFrom-PieGesture 'None').None
    Assert-Equal $null (ConvertFrom-PieGesture 'RightWiggle')
    Assert-Equal 'Ctrl+P' (ConvertFrom-PieKeyGesture 'ctrl+p').Text
    Assert-Equal 'Shift+F12' (ConvertFrom-PieKeyGesture 'Shift+f12').Text
    Assert-Equal $null (ConvertFrom-PieKeyGesture 'Hyper+P')
}

Test-Case 'Mouse gestures resolve to menu actions' -Spec 'M1', 'M2', 'S1', 'S2', 'M4' {
    $s = Get-PieMenuDefaultSettings
    $map = [ordered]@{ RightClick = 'Open'; LeftClick = 'Invoke'; RightDrag = 'Move'; 'Ctrl+WheelUp' = 'Resize'; 'Ctrl+WheelDown' = 'Resize'
                       WheelUp = 'CycleItems'; MiddleClick = 'Pin'; MiddleHold = 'Value'; 'Shift+LeftClick' = '' }
    foreach ($g in $map.Keys) { Assert-Equal $map[$g] (Resolve-PieGesture -Settings $s -Gesture $g) $g }
    $s.WheelAction = 'CycleRings'
    Assert-Equal 'CycleRings' (Resolve-PieGesture -Settings $s -Gesture 'WheelDown')
}

Test-Case 'Per-menu input settings override the global ones' -Spec 'M1' {
    $global = @{ MoveGesture = 'Ctrl+RightDrag'; PinGesture = 'X1Click' }
    $menu = @{ MoveGesture = 'Shift+RightDrag' }
    $s = Merge-PieMenuSettings @($global, @{}, $menu)
    Assert-Equal 'Move' (Resolve-PieGesture -Settings $s -Gesture 'Shift+RightDrag')
    Assert-Equal '' (Resolve-PieGesture -Settings $s -Gesture 'Ctrl+RightDrag')
    Assert-Equal 'Pin' (Resolve-PieGesture -Settings $s -Gesture 'X1Click')
}

Test-Case 'Keys resolve to menu actions like a regular menu' -Spec 'B2', 'M1' {
    $s = Get-PieMenuDefaultSettings
    $dir = @{ Up = 270; Right = 0; Down = 90; Left = 180; NumPad9 = 315; NumPad1 = 135 }
    foreach ($k in $dir.Keys) {
        $r = Resolve-PieKey -Settings $s -Key $k
        Assert-Equal 'Direction' $r.Action $k
        Assert-Equal $dir[$k] $r.Angle $k
    }
    Assert-Equal 'Next' (Resolve-PieKey -Settings $s -Key Tab).Action
    Assert-Equal 'Previous' (Resolve-PieKey -Settings $s -Key Tab -Shift).Action
    Assert-Equal 'Activate' (Resolve-PieKey -Settings $s -Key Return).Action
    Assert-Equal 'Activate' (Resolve-PieKey -Settings $s -Key Enter).Action
    Assert-Equal 'Toggle' (Resolve-PieKey -Settings $s -Key Space).Action
    Assert-Equal 'Back' (Resolve-PieKey -Settings $s -Key Escape).Action
    Assert-Equal 'Grow' (Resolve-PieKey -Settings $s -Key OemPlus -Ctrl).Action
    Assert-Equal 'Shrink' (Resolve-PieKey -Settings $s -Key Subtract -Ctrl).Action
    Assert-Equal 'Pin' (Resolve-PieKey -Settings $s -Key P -Ctrl).Action
    $a = Resolve-PieKey -Settings $s -Key C
    Assert-Equal 'AccessKey' $a.Action
    Assert-Equal 'C' $a.Char
    $s.EscBack = $false
    $s.AccessKeys = $false
    Assert-Equal 'Close' (Resolve-PieKey -Settings $s -Key Escape).Action
    Assert-Equal '' (Resolve-PieKey -Settings $s -Key C).Action
}

Test-Case 'Settings from MyPieMenu v0.1 migrate (InnerRadius becomes HubRadius)' -Spec 'R2' {
    $m = Update-PieMenuSettings @{ InnerRadius = 40; Diameter = 280 }
    Assert-Equal 40 $m.HubRadius
    Assert-True (-not $m.ContainsKey('InnerRadius')) 'old key removed'
    Assert-Equal 1 $m.SchemaVersion
    Assert-Equal 40 (Merge-PieMenuSettings @{ SchemaVersion = 0; InnerRadius = 40 }).HubRadius
    Assert-Equal 54 (Update-PieMenuSettings @{ SchemaVersion = 0; InnerRadius = 40; HubRadius = 54 }).HubRadius
}

Test-Case 'Settings round-trip through JSON' -Spec 'R2', 'M1' {
    $file = Join-Path ([IO.Path]::GetTempPath()) ("piemenu-test-{0}.json" -f [guid]::NewGuid().ToString('N'))
    try {
        $s = Merge-PieMenuSettings @{ Theme = 'OkabeIto'; MoveGesture = 'Ctrl+RightDrag'; Diameter = 333.5; ShowPin = $false }
        Export-PieMenuSettings -Settings $s -Path $file
        $back = Merge-PieMenuSettings (Import-PieMenuSettings -Path $file)
        Assert-Equal 0 @(Compare-PieMenuSettings -Settings $back -Baseline $s).Count ((@(Compare-PieMenuSettings -Settings $back -Baseline $s)) -join ', ')
        Assert-Equal 8 @($back.PaletteColors).Count
        Assert-Equal 1 ((Get-Content -LiteralPath $file -Raw) | ConvertFrom-Json).SchemaVersion
        Assert-Equal 0 (Import-PieMenuSettings -Path ($file + '.missing')).Count
    }
    finally { Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue }
}

# ---- Item model ----------------------------------------------------------------------------------

Test-Case 'Strings, hashtables and objects become items' -Spec 'B2' {
    $m = ConvertTo-PieMenuModel @('Cut', @{ Header = 'Copy'; ToolTip = 'Copy it'; IsEnabled = $false }, [pscustomobject]@{ Label = 'Paste'; Icon = 'U+1F4CB' })
    Assert-Equal 'Cut,Copy,Paste' (($m.Items | ForEach-Object { $_.Id }) -join ',')
    Assert-Equal 'Copy it' $m.Items[1].Hint
    Assert-Equal $false $m.Items[1].Enabled
    Assert-Equal 'Command' $m.Items[2].Kind
    Assert-Equal 'U+1F4CB' $m.Items[2].Icon
    Assert-Equal 1.0 $m.Items[0].Weight
}

Test-Case 'Item kinds are inferred: Submenu, Radio, Toggle, Command' -Spec 'M3', 'P3' {
    $m = ConvertTo-PieMenuModel @(@{ Label = 'Sub'; Children = @('a') }, @{ Label = 'R'; Group = 'G' }, @{ Label = 'T'; IsChecked = $false }, 'C', @{ Label = 'V'; Kind = 'value' })
    Assert-Equal 'Submenu,Radio,Toggle,Command,Value' (($m.Items | ForEach-Object { $_.Kind }) -join ',')
    Assert-Throws { ConvertTo-PieMenuModel @(@{ Label = 'x'; Kind = 'Slider' }) } '*unknown Kind*'
    $r = ConvertTo-PieMenuModel @(@{ Label = 'P'; Children = @(@{ Label = 'a'; Kind = 'Radio' }) })
    Assert-Equal 'P' $r.Items[0].Children[0].Group 'radio without a group uses its parent path'
}

Test-Case 'Ids are unique among siblings and paths nest' -Spec 'B3' {
    $m = ConvertTo-PieMenuModel @('Copy', 'Copy', 'A/B', @{ Id = 'Transform'; Children = @(@{ Id = 'Rotate'; Children = @('+15', '-15') }) })
    Assert-Equal 'Copy,Copy-2,A-B,Transform' (($m.Items | ForEach-Object { $_.Id }) -join ',')
    $n = Get-PieMenuNode $m 'Transform/Rotate/+15'
    Assert-True $n 'nested path'
    Assert-Equal 2 $n.Depth
    Assert-Equal 'Transform/Rotate' $n.ParentPath
    Assert-Equal 7 @(Get-PieMenuNodes $m).Count
}

Test-Case 'Item data round-trips without defaults' -Spec 'R5' {
    $p = Get-PieMenuPreset -Name Transform
    $m = ConvertTo-PieMenuModel $p.Items
    $data = @(ConvertTo-PieMenuItemData -Items $m.Items)
    Assert-True (-not $data[0].Contains('Enabled')) 'defaults are left out'
    $m2 = ConvertTo-PieMenuModel $data
    $a = (@(Get-PieMenuNodes $m) | ForEach-Object { "$($_.Path):$($_.Kind):$($_.IsChecked)" }) -join '|'
    $b = (@(Get-PieMenuNodes $m2) | ForEach-Object { "$($_.Path):$($_.Kind):$($_.IsChecked)" }) -join '|'
    Assert-Equal $a $b
}

Test-Case 'Icon code points become characters' -Spec 'U3' {
    $pin = ConvertTo-PieIconText 'U+1F4CC'
    Assert-Equal 2 $pin.Length 'surrogate pair'
    Assert-Equal 0x1F4CC ([char]::ConvertToUtf32($pin, 0))
    Assert-Equal 2 (ConvertTo-PieIconText 'U+2702 U+FE0F').Length
    Assert-Equal 'He' (ConvertTo-PieIconText 'He')
    Assert-Equal '' (ConvertTo-PieIconText '')
}

Test-Case 'Every preset validates, builds a model and lays out its items' -Spec 'R4', 'U8', 'L2' {
    $presets = @(Get-PieMenuPreset)
    Assert-True ($presets.Count -ge 18) "found $($presets.Count) presets"
    foreach ($p in $presets) {
        $s = Merge-PieMenuSettings $p.Settings
        $errs = @(Test-PieMenuSettings $s | Where-Object { $_.Severity -eq 'Error' })
        Assert-Equal 0 $errs.Count ("$($p.Name): " + (($errs | ForEach-Object { $_.Message }) -join '; '))
        $m = ConvertTo-PieMenuModel $p.Items -Name $p.Name
        $l = Get-PieLayout -Model $m -Settings $s
        $visible = @($m.Items | Where-Object { $_.Visible }).Count
        Assert-True ($l.Wedges.Count -ge [Math]::Min($visible, [int]$s.MaxItemsPerRing)) "$($p.Name) wedges"
        foreach ($n in (Get-PieMenuNodes $m)) {
            if ($n.Icon -match '^U\+') { [void](ConvertTo-PieIconText $n.Icon) }
        }
    }
}

Test-Case 'Canned layouts generate directional, time, date, color and dial items' -Spec 'L2' {
    $counts = [ordered]@{ Compass4 = 4; Compass8 = 8; Clock = 24; Calendar = 19; Months = 12; Weekdays = 7; ColorWheel = 12; Dial = 11 }
    foreach ($n in $counts.Keys) { Assert-Equal $counts[$n] @(Get-PieCannedItems -Name $n).Count $n }
    $clock = ConvertTo-PieMenuModel @(Get-PieCannedItems -Name Clock)
    Assert-Equal 12 @($clock.Items | Where-Object { $_.Ring -eq 1 -and $_.Group -eq 'Minute' }).Count
    $wheel = @(Get-PieCannedItems -Name ColorWheel)
    Assert-Equal '#FF0000' $wheel[0].Color
    Assert-Equal '#00FFFF' $wheel[6].Color
}

Test-Case 'Calendar labels follow the culture; Ids stay invariant' -Spec 'L2' {
    $de = [System.Globalization.CultureInfo]::GetCultureInfo('de-DE')
    $months = @(Get-PieCannedItems -Name Months -Culture $de)
    Assert-Equal 'Mar' $months[2].Id
    # .NET Framework (NLS) and .NET (ICU) abbreviate German months differently; compare with the culture itself.
    Assert-Equal $de.DateTimeFormat.AbbreviatedMonthNames[2] $months[2].Label
    Assert-True ($months[2].Label -ne 'Mar') 'label is localized'
    $days = @(Get-PieCannedItems -Name Weekdays -Culture $de)
    Assert-Equal 'Mon' $days[0].Id 'de-DE weeks start on Monday'
}

# ---- Layout and hit testing ----------------------------------------------------------------------

Test-Case 'Clockwise and counterclockwise order' -Spec 'L3' {
    $cw = (New-TestLayout @('A', 'B', 'C', 'D')).Layout
    Assert-Near -90 $cw.Wedges[0].Mid
    Assert-Near 0 $cw.Wedges[1].Mid
    $ccw = (New-TestLayout @('A', 'B', 'C', 'D') @{ Direction = 'CounterClockwise' }).Layout
    Assert-Near -90 $ccw.Wedges[0].Mid
    Assert-Near -180 $ccw.Wedges[1].Mid
    Assert-Equal 'B' (Get-HitAt $cw 0 100).Path
    Assert-Equal 'B' (Get-HitAt $ccw 180 100).Path
    $start = (New-TestLayout @('A', 'B', 'C', 'D') @{ CenterFirst = $false }).Layout
    Assert-Near -90 $start.Wedges[0].Start
}

Test-Case 'Wedges tile the full circle for 2 to 24 items and hit at their centers' -Spec 'L2', 'L3' {
    foreach ($n in 2..24) {
        $items = @(1..$n | ForEach-Object { "I$_" })
        $l = (New-TestLayout $items @{ AutoFit = $false }).Layout
        $sum = 0.0
        foreach ($w in $l.Wedges) { $sum += $w.Sweep }
        Assert-Near 360 $sum 0.0001 "n=$n"
        foreach ($w in $l.Wedges) {
            Assert-Equal $w.Path (Get-HitAt $l $w.Mid (($w.Inner + $w.Outer) / 2)).Path "n=$n $($w.Path)"
            Assert-Equal $w.Path (Get-HitAt $l ($w.Start + 0.01) (($w.Inner + $w.Outer) / 2)).Path "start edge n=$n"
        }
    }
}

Test-Case 'Half and quarter fans cover only their sweep' -Spec 'L2' {
    $half = (New-TestLayout @('A', 'B', 'C', 'D', 'E') @{ Layout = 'HalfFan' }).Layout
    Assert-Near 180 $half.Wedges[0].Start
    Assert-Near 360 ($half.Wedges[4].Start + $half.Wedges[4].Sweep)
    Assert-Equal 'C' (Get-HitAt $half 270 100).Path
    Assert-Equal 'Empty' (Get-HitAt $half 90 100).Region
    $q = (New-TestLayout @('A', 'B', 'C') @{ Layout = 'QuarterFan' }).Layout
    Assert-Near 30 $q.Wedges[0].Sweep
    Assert-Equal 'Empty' (Get-HitAt $q 135 100).Region
}

Test-Case 'Item weights size the wedges; gaps are visual only' -Spec 'L2' {
    $l = (New-TestLayout @(@{ Label = 'Big'; Weight = 2 }, 'a', 'b') @{ CenterFirst = $false; GapDegrees = 4 }).Layout
    Assert-Near 180 $l.Wedges[0].Sweep
    Assert-Near 90 $l.Wedges[1].Sweep
    Assert-Near 176 $l.Wedges[0].DrawSweep
    $boundary = $l.Wedges[1].Start
    Assert-True ((Get-HitAt $l ($boundary - 0.05) 100).Path -eq 'Big') 'left of boundary'
    Assert-True ((Get-HitAt $l ($boundary + 0.05) 100).Path -eq 'a') 'right of boundary'
}

Test-Case 'Hub, rings and pointing beyond the edge' -Spec 'L4', 'L5' {
    $t = New-TestLayout (Get-PieMenuPreset -Name TwoRings).Items (Get-PieMenuPreset -Name TwoRings).Settings
    $l = $t.Layout
    Assert-Equal 2 $l.Rings.Count
    Assert-Equal 'Hub' (Get-HitAt $l 10 ($l.HubRadius - 1)).Region
    $r0 = $l.Rings[0]; $r1 = $l.Rings[1]
    Assert-Equal 0 (Get-HitAt $l -90 (($r0.Inner + $r0.Outer) / 2)).Ring
    Assert-Equal 1 (Get-HitAt $l -90 (($r1.Inner + $r1.Outer) / 2)).Ring
    Assert-Equal 0 (Get-HitAt $l -90 ($r0.Outer + $l.RingGap / 2 - 0.05)).Ring 'inner half of the ring gap'
    Assert-Equal 1 (Get-HitAt $l -90 ($r0.Outer + $l.RingGap / 2 + 0.05)).Ring 'outer half of the ring gap'
    $far = Get-HitAt $l -90 ($r1.Outer + 40)
    Assert-Equal 'Beyond' $far.Region
    Assert-Equal 1 $far.Ring
    $t.Settings.HitBeyondRing = $false
    $l2 = Get-PieLayout -Model $t.Model -Settings $t.Settings
    Assert-Equal 'Outside' (Get-HitAt $l2 -90 ($r1.Outer + 40)).Region
}

Test-Case 'Distance from the center is a 0 to 1 value' -Spec 'L4' {
    $l = (New-TestLayout @('A', 'B', 'C')).Layout
    Assert-Near 0 (Get-HitAt $l 0 $l.HubRadius).NormalizedDistance
    Assert-Near 0.5 (Get-HitAt $l 0 (($l.HubRadius + $l.OuterRadius) / 2)).NormalizedDistance
    Assert-Near 1 (Get-HitAt $l 0 ($l.OuterRadius + 30)).NormalizedDistance
    Assert-Near 30 (Get-HitAt $l 0 30).Distance
}

Test-Case 'Independent rings group items by Ring; colors by index, ring and category' -Spec 'L5', 'U2' {
    $p = Get-PieMenuPreset -Name TwoRings
    $t = New-TestLayout $p.Items $p.Settings
    Assert-Equal 4 $t.Layout.Rings[0].Wedges.Count
    Assert-Equal 6 $t.Layout.Rings[1].Wedges.Count
    Assert-Equal 'File,View,Options' ($t.Model.Categories -join ',')
    Assert-Equal '0,0,0,0,1,1,1,1,2,2' (($t.Layout.Wedges | ForEach-Object { $_.ColorIndex }) -join ',')
    $byRing = (New-TestLayout $p.Items @{ Layout = 'TwoRing' }).Layout
    Assert-Equal '0,0,0,0,1,1,1,1,1,1' (($byRing.Wedges | ForEach-Object { $_.ColorIndex }) -join ',')
    $byIndex = (New-TestLayout $p.Items @{ Layout = 'TwoRing'; ColorBy = 'Index' }).Layout
    Assert-Equal '0,1,2,3,4,5,6,7,8,9' (($byIndex.Wedges | ForEach-Object { $_.ColorIndex }) -join ',')
}

Test-Case 'Too many items: AutoFit grows the pie, then labels float outside' -Spec 'P1' {
    $p = Get-PieMenuPreset -Name Elements
    $t = New-TestLayout $p.Items $p.Settings
    $l = $t.Layout
    Assert-True ($l.Diameter -gt 300 -and $l.Diameter -le 460) "diameter $($l.Diameter)"
    Assert-Equal $true $l.Floating
    Assert-Equal 24 $l.Wedges.Count
    foreach ($w in $l.Wedges) {
        $lead = [Math]::Sqrt([Math]::Pow($w.LeadX2 - $l.CenterX, 2) + [Math]::Pow($w.LeadY2 - $l.CenterY, 2))
        Assert-True ($lead -gt $l.OuterRadius) 'leader line ends outside the ring'
        Assert-True (@('Left', 'Right', 'Center') -contains $w.FloatAlign) 'alignment'
    }
    Assert-True ($l.Width -gt $l.OuterRadius * 2 + 60) 'canvas has room for floating labels'
    $split = (New-TestLayout $p.Items @{ Overflow = 'SplitRings'; MaxItemsPerRing = 12 }).Layout
    Assert-Equal 2 $split.Rings.Count
    $more = New-TestLayout $p.Items @{ Overflow = 'More'; MaxItemsPerRing = 12 }
    Assert-Equal 12 $more.Layout.Wedges.Count
    $last = $more.Layout.Wedges[11].Item
    Assert-Equal $true $last.Synthetic
    Assert-Equal 13 @($last.Children).Count
    Assert-Equal 'Mg' $last.Children[0].Path 'overflow items keep their real paths'
    $none = (New-TestLayout $p.Items @{ Overflow = 'None'; MaxDiameter = 300 }).Layout
    Assert-Equal $false $none.Floating
}

Test-Case 'The hub radius trades label room for hub room' -Spec 'P1' {
    $items = @('A rather long label', 'Two', 'Three')
    $small = (New-TestLayout $items @{ HubRadius = 30; AutoFit = $false }).Layout
    $big = (New-TestLayout $items @{ HubRadius = 110; AutoFit = $false }).Layout
    Assert-True ($small.RingWidth -gt $big.RingWidth) 'smaller hub, wider ring'
    $fit = (New-TestLayout $items @{ HubRadius = 110 }).Layout
    Assert-True ($fit.Diameter -gt 300 -or $fit.FontSize -lt 13) 'AutoFit reacts to a large hub'
}

Test-Case 'Explode offsets point out along each wedge' -Spec 'P2' {
    $l = (New-TestLayout @('A', 'B', 'C', 'D', 'E', 'F') @{ Explode = 'All'; ExplodeOffset = 10 }).Layout
    foreach ($w in $l.Wedges) {
        Assert-Near 10 ([Math]::Sqrt($w.ExplodeX * $w.ExplodeX + $w.ExplodeY * $w.ExplodeY)) 0.0001
        $dir = [Math]::Atan2($w.ExplodeY, $w.ExplodeX) * 180 / [Math]::PI
        Assert-Near 0 (((($w.Mid - $dir) % 360) + 540) % 360 - 180) 0.0001 "explode direction for $($w.Path)"
    }
}

Test-Case 'Hierarchical rings show the children of the expanded item' -Spec 'L5', 'L1' {
    $p = Get-PieMenuPreset -Name Hierarchy
    $s = Merge-PieMenuSettings $p.Settings
    $m = ConvertTo-PieMenuModel $p.Items
    $plain = Get-PieLayout -Model $m -Settings $s
    $l = Get-PieLayout -Model $m -Settings $s -ExpandedPath 'File'
    Assert-Equal $plain.Width $l.Width 'canvas reserved room for the child ring'
    $child = @($l.Rings | Where-Object { $_.IsChildRing })
    Assert-Equal 1 $child.Count
    Assert-Equal 4 $child[0].Wedges.Count
    $file = @($l.Wedges | Where-Object { $_.Path -eq 'File' })[0]
    $mids = @($child[0].Wedges | ForEach-Object { $_.Mid })
    Assert-Near $file.Mid (($mids | Measure-Object -Average).Average) 0.001 'arc centered on the parent'
    $w = $child[0].Wedges[1]
    Assert-Equal 'File/Open' (Get-HitAt $l $w.Mid (($w.Inner + $w.Outer) / 2)).Path
}

# ---- Keyboard targets ----------------------------------------------------------------------------

Test-Case 'Arrow directions pick the wedge in that direction' -Spec 'B2', 'L2' {
    $l = (New-TestLayout (Get-PieCannedItems -Name Compass8)).Layout
    Assert-Equal 'N' (Select-PieWedgeByAngle -Layout $l -Angle 270).Path
    Assert-Equal 'E' (Select-PieWedgeByAngle -Layout $l -Angle 0).Path
    Assert-Equal 'SE' (Select-PieWedgeByAngle -Layout $l -Angle 45).Path
    Assert-Equal 'W' (Select-PieWedgeByAngle -Layout $l -Angle 181).Path
}

Test-Case 'Tab cycles enabled wedges and access keys pick items' -Spec 'B2' {
    $p = Get-PieMenuPreset -Name Edit
    $t = New-TestLayout $p.Items $p.Settings
    Assert-Equal 'Cut' (Select-PieNextWedge -Layout $t.Layout -Path 'Redo').Path 'disabled Properties is skipped'
    Assert-Equal 'Redo' (Select-PieNextWedge -Layout $t.Layout -Path 'Cut' -Step -1).Path
    Assert-Equal 'Cut' (Select-PieNextWedge -Layout $t.Layout).Path
    Assert-Equal 'Paste' (Find-PieAccessKeyItem -Items $t.Model.Items -Char 'p').Id
    Assert-Equal $null (Find-PieAccessKeyItem -Items $t.Model.Items -Char 'O') 'disabled item'
    $plain = ConvertTo-PieMenuModel @('Alpha', 'Beta')
    Assert-Equal 'Beta' (Find-PieAccessKeyItem -Items $plain.Items -Char 'b').Id 'first letter fallback'
}

Test-Case 'Wheel CycleRings moves to the closest wedge on the next ring' -Spec 'L5' {
    $p = Get-PieMenuPreset -Name TwoRings
    $l = (New-TestLayout $p.Items $p.Settings).Layout
    $n = Select-PieNextWedge -Layout $l -Path 'New' -NextRing
    Assert-Equal 1 $n.Ring
    Assert-Equal 'ZoomIn' $n.Path
}

# ---- Cascade placement and values ----------------------------------------------------------------

Test-Case 'Auto cascades stay on screen and off the data under the pointer' -Spec 'L1' {
    $s = Get-PieMenuDefaultSettings
    $screen = @{ X = 0; Y = 0; Width = 1600; Height = 900 }
    # The data under the pointer sits just right of the parent pie, where a wedge-direction cascade would go.
    $avoid = @{ X = 380; Y = 380; Width = 200; Height = 140 }
    $p = Get-PieCascadePlacement -ParentX 200 -ParentY 450 -ParentRadius 150 -ChildRadius 120 -WedgeAngle 0 -Settings $s -AvoidBounds $avoid -Screen $screen
    Assert-Equal $true $p.Fits
    Assert-True ($p.Angle -ne 0) 'moved away from the wedge direction'
    $rect = @{ X = $p.X - 120; Y = $p.Y - 120; Width = 240; Height = 240 }
    Assert-True ($rect.X -ge 0 -and $rect.Y -ge 0 -and $rect.X + 240 -le 1600 -and $rect.Y + 240 -le 900) 'on screen'
    $ox = [Math]::Min($rect.X + 240, 580) - [Math]::Max($rect.X, 380)
    $oy = [Math]::Min($rect.Y + 240, 520) - [Math]::Max($rect.Y, 380)
    Assert-True ($ox -le 0 -or $oy -le 0) 'not over the data'
    $free = Get-PieCascadePlacement -ParentX 200 -ParentY 450 -ParentRadius 150 -ChildRadius 120 -WedgeAngle 0 -Settings $s -Screen $screen
    Assert-Near 0 $free.Angle 0.001 'with nothing to avoid it follows the wedge'
    $edge = Get-PieCascadePlacement -ParentX 1500 -ParentY 450 -ParentRadius 150 -ChildRadius 120 -WedgeAngle 0 -Settings $s -Screen $screen
    Assert-True ($edge.X + 120 -le 1600) 'flips away from the right screen edge'
}

Test-Case 'Fixed cascade directions: down-right, custom and wedge' -Spec 'L1' {
    $s = Get-PieMenuDefaultSettings
    $s.CascadeDirection = 'DownRight'
    $d = Get-PieCascadePlacement -ParentX 0 -ParentY 0 -ParentRadius 100 -ChildRadius 100 -WedgeAngle 200 -Settings $s
    Assert-Near 35 $d.Angle
    Assert-Near (200 * 0.85) $d.Distance
    Assert-True ($d.X -gt 0 -and $d.Y -gt 0) 'down and to the right'
    $s.CascadeDirection = 'Custom'; $s.CascadeAngle = 120
    Assert-Near 120 (Get-PieCascadePlacement -ParentX 0 -ParentY 0 -ParentRadius 100 -ChildRadius 100 -Settings $s).Angle
    $s.CascadeDirection = 'Wedge'
    Assert-Near 200 (Get-PieCascadePlacement -ParentX 0 -ParentY 0 -ParentRadius 100 -ChildRadius 100 -WedgeAngle 200 -Settings $s).Angle
}

Test-Case '2D values: color wheel hue and saturation, dual index column and row' -Spec 'M4' {
    $t = New-TestLayout (Get-PieCannedItems -Name ColorWheel) @{ Layout = 'ColorWheel' }
    $l = $t.Layout
    $top = Get-PointAt $l -90 $l.OuterRadius
    $v = Get-PieValue2D -Layout $l -X $top.X -Y $top.Y -Settings $t.Settings
    Assert-Equal 'ColorWheel' $v.Mode
    Assert-Near 0 $v.Hue 0.01
    Assert-Near 1 $v.Saturation 0.01
    Assert-Equal '#FF0000' $v.Color
    $right = Get-PointAt $l 0 $l.HubRadius
    $v2 = Get-PieValue2D -Layout $l -X $right.X -Y $right.Y -Settings $t.Settings
    Assert-Near 90 $v2.Hue 0.01
    Assert-Equal '#FFFFFF' $v2.Color 'zero saturation at the hub edge'
    $d = New-TestLayout (Get-PieCannedItems -Name Months) @{ Value2DMode = 'DualIndex'; ValueColumns = 12; ValueRows = 4 }
    $pt = Get-PointAt $d.Layout 0 ($d.Layout.HubRadius + 0.6 * ($d.Layout.OuterRadius - $d.Layout.HubRadius))
    $dv = Get-PieValue2D -Layout $d.Layout -X $pt.X -Y $pt.Y -Settings $d.Settings
    Assert-Equal 3 $dv.Column 'right = fourth month (Apr)'
    Assert-Equal 2 $dv.Row
    Assert-Equal 'Apr' (Get-PieHit -Layout $d.Layout -X $pt.X -Y $pt.Y).Path 'column matches the wedge'
}

# ---- Session and results -------------------------------------------------------------------------

Test-Case 'A command pick returns a result and closes' -Spec 'B2', 'B3' {
    $ses = New-PresetSession Edit
    $o = Invoke-PieAction -Session $ses -Action Activate -Path 'Copy'
    Assert-Equal $true $o.Close
    Assert-Equal 'Copy' $o.Result.Id
    Assert-Equal 'Command' $o.Result.Kind
    Assert-Equal $false $o.Result.Cancelled
    Assert-Equal 'Copy' $ses.Result.Id
    Assert-Equal 'Closed' (Invoke-PieAction -Session $ses -Action Activate -Path 'Cut').Ignored
}

Test-Case 'Cascades return the full path, like nested menus' -Spec 'B3', 'L1' {
    $ses = New-PresetSession Transform
    $o = Invoke-PieAction -Session $ses -Action Activate -Path 'Rotate'
    Assert-Equal 'Rotate' $o.Open.Path
    Assert-Equal 2 $ses.Stack.Count
    $r = (Invoke-PieAction -Session $ses -Action Activate -Path 'Rotate/+15').Result
    Assert-Equal '+15' $r.Id
    Assert-Equal 'Rotate/+15' $r.Path
    Assert-Equal 'Rotate +15' ("$($r.Item.ParentPath) $($r.Id)")
}

Test-Case 'Back closes the cascade, then cancels; a sibling submenu replaces the cascade' -Spec 'B2' {
    $ses = New-PresetSession Transform
    [void](Invoke-PieAction -Session $ses -Action Activate -Path 'Rotate')
    $o = Invoke-PieAction -Session $ses -Action Activate -Path 'Scale'
    Assert-Equal 1 $o.Popped
    Assert-Equal 'Scale' $ses.Stack[1].Path
    $b = Invoke-PieAction -Session $ses -Action Back
    Assert-Equal 'Scale' $b.Back.Path
    Assert-Equal $false $b.Close
    $c = Invoke-PieAction -Session $ses -Action Back
    Assert-Equal $true $c.Close
    Assert-Equal $true $c.Result.Cancelled
}

Test-Case 'Toggles flip and keep the menu open' -Spec 'M3', 'P3' {
    $ses = New-PresetSession Transform
    Assert-Equal $true (Test-PieItemChecked -Session $ses -Node (Get-PieMenuNode $ses.Model 'View/Grid'))
    $o = Invoke-PieAction -Session $ses -Action Activate -Path 'View/Grid'
    Assert-Equal 'Toggle' $o.Result.Kind
    Assert-Equal $false $o.Result.IsChecked
    Assert-Equal $false $o.Result.States['View/Grid']
    Assert-Equal $true $o.Result.States['View/Axes']
    Assert-Equal $false $o.Close
    $ses2 = New-PresetSession Transform @{ StaysOpenOnToggle = $false }
    Assert-Equal $true (Invoke-PieAction -Session $ses2 -Action Activate -Path 'View/Snap').Close
}

Test-Case 'Radio items pick one per group' -Spec 'M3', 'P3' {
    $ses = New-PresetSession Transform
    Assert-Equal 'Teal' $ses.States['Fill']
    $o = Invoke-PieAction -Session $ses -Action Activate -Path 'Fill/Amber'
    Assert-Equal 'Radio' $o.Result.Kind
    Assert-Equal 'Amber' $o.Result.States['Fill']
    Assert-Equal $false (Test-PieItemChecked -Session $ses -Node (Get-PieMenuNode $ses.Model 'Fill/Teal'))
    Assert-Equal '#F2A541' $o.Result.Item.Color
}

Test-Case 'Multi-select collects items, then Done commits them' -Spec 'P4' {
    $ses = New-PresetSession MapLayers
    foreach ($p in @('Buildings', 'Water', 'Buildings', 'Roads')) { Assert-Equal $false (Invoke-PieAction -Session $ses -Action Activate -Path $p).Close }
    Assert-Equal $true (Test-PieItemSelected -Session $ses -Node (Get-PieMenuNode $ses.Model 'Water'))
    $o = Invoke-PieAction -Session $ses -Action CommitMulti
    Assert-Equal 'Multi' $o.Result.Kind
    Assert-Equal 'Water,Roads' ($o.Result.Ids -join ',')
    Assert-Equal $true $o.Close
}

Test-Case 'Clock: two radio rings, then Done returns both picks' -Spec 'L5', 'L2' {
    $ses = New-PresetSession Clock
    [void](Invoke-PieAction -Session $ses -Action Activate -Path 'H3')
    [void](Invoke-PieAction -Session $ses -Action Activate -Path 'M15')
    $r = (Invoke-PieAction -Session $ses -Action CommitMulti).Result
    Assert-Equal 'H3' $r.States['Hour']
    Assert-Equal 'M15' $r.States['Minute']
}

Test-Case 'Value items return a value by distance from the center' -Spec 'L4' {
    $ses = New-PresetSession Transform
    $hit = @{ NormalizedDistance = 0.5; Ring = 0 }
    $o = Invoke-PieAction -Session $ses -Action Activate -Path 'Opacity' -Hit $hit
    Assert-Equal 'Value' $o.Result.Kind
    Assert-Near 0.6 $o.Result.Value
    Assert-Near 0.5 $o.Result.Distance
}

Test-Case 'Value gesture: begin, live updates, commit' -Spec 'M4' {
    $ses = New-PresetSession ColorWheel
    $seen = New-Object System.Collections.ArrayList
    $ses.Callbacks.OnValue = { param($r) [void]$seen.Add($r.Value.Color) }.GetNewClosure()
    [void](Invoke-PieAction -Session $ses -Action BeginValue)
    Assert-Equal 'ColorWheel' $ses.ValueMode
    $u = Invoke-PieAction -Session $ses -Action UpdateValue -Value @{ Color = '#FF0000'; Hue = 0 }
    Assert-Equal $true $u.Preview
    Assert-Equal 0 @(Invoke-PieCallback -Session $ses -Outcome $u).Count
    Assert-Equal '#FF0000' $seen[0]
    $c = Invoke-PieAction -Session $ses -Action CommitValue
    Assert-Equal 'Value' $c.Result.Kind
    Assert-Equal '#FF0000' $c.Result.Value.Color
    Assert-Equal $true $c.Close
}

Test-Case 'Disabled and label items cannot be picked' -Spec 'B2' {
    $ses = New-PresetSession Edit
    Assert-Equal 'Disabled' (Invoke-PieAction -Session $ses -Action Activate -Path 'Properties').Ignored
    $m = ConvertTo-PieMenuModel @(@{ Label = 'Title'; Kind = 'Label' }, 'Go')
    $s2 = New-PieSession -Model $m -Settings (Get-PieMenuDefaultSettings)
    Assert-Equal 'Label' (Invoke-PieAction -Session $s2 -Action Activate -Path 'Title').Ignored
}

Test-Case 'A pinned (persistent) menu stays open after picks' -Spec 'B4' {
    $ses = New-PresetSession Edit
    $ses.Persistent = $true
    $o = Invoke-PieAction -Session $ses -Action Activate -Path 'Copy'
    Assert-Equal $false $o.Close
    Assert-Equal 'Copy' $o.Result.Id
    Assert-Equal 'Cut' (Invoke-PieAction -Session $ses -Action Activate -Path 'Cut').Result.Id
    Assert-Equal $true (Invoke-PieAction -Session $ses -Action Cancel).Close
}

Test-Case 'Callbacks run for invoke, toggle, cancel and close; errors are collected' -Spec 'B1' {
    $log = New-Object System.Collections.ArrayList
    $p = Get-PieMenuPreset -Name Transform
    $ses = New-PieSession -Model (ConvertTo-PieMenuModel $p.Items) -Settings (Merge-PieMenuSettings $p.Settings) `
        -OnInvoke { param($r) [void]$log.Add("invoke $($r.Path)") }.GetNewClosure() `
        -OnToggle { param($r) [void]$log.Add("toggle $($r.Path)") }.GetNewClosure() `
        -OnCancel { param($r) [void]$log.Add('cancel') }.GetNewClosure() `
        -OnClosed { param($r) [void]$log.Add('closed') }.GetNewClosure()
    foreach ($a in @(@('Activate', 'View/Grid'), @('Activate', 'Reset'))) {
        $o = Invoke-PieAction -Session $ses -Action $a[0] -Path $a[1]
        [void](Invoke-PieCallback -Session $ses -Outcome $o)
    }
    Assert-Equal 'toggle View/Grid|invoke Reset|closed' ($log -join '|')
    $ses2 = New-PieSession -Model (ConvertTo-PieMenuModel @('A')) -Settings (Get-PieMenuDefaultSettings) -OnInvoke { throw 'boom' }
    $errs = @(Invoke-PieCallback -Session $ses2 -Outcome (Invoke-PieAction -Session $ses2 -Action Activate -Path 'A'))
    Assert-Equal 1 $errs.Count
    Assert-True ($errs[0].Exception.Message -eq 'boom') 'error kept'
}

Test-Case 'Pie and ContextMenu sessions give the same results' -Spec 'B1', 'B2', 'B3' {
    $steps = @(@('Activate', 'View'), @('Activate', 'View/Snap'), @('Back', ''), @('Activate', 'Rotate'), @('Activate', 'Rotate/-45'))
    $out = @{}
    foreach ($renderer in @('Pie', 'ContextMenu')) {
        $ses = New-PresetSession Transform @{} $renderer
        foreach ($st in $steps) { $last = Invoke-PieAction -Session $ses -Action $st[0] -Path $st[1] }
        $out[$renderer] = $last.Result
    }
    $a = $out['Pie']; $b = $out['ContextMenu']
    Assert-Equal (($a.PSObject.Properties | ForEach-Object { $_.Name }) -join ',') (($b.PSObject.Properties | ForEach-Object { $_.Name }) -join ',')
    foreach ($k in @('Id', 'Path', 'Kind', 'Cancelled', 'Menu')) { Assert-Equal $a.$k $b.$k $k }
    Assert-Equal ($a.States.Keys | Sort-Object | ForEach-Object { "$_=$($a.States[$_])" }) ($b.States.Keys | Sort-Object | ForEach-Object { "$_=$($b.States[$_])" })
    Assert-Equal 'Pie' $a.Renderer
    Assert-Equal 'ContextMenu' $b.Renderer
    Assert-Equal 'PieMenu.Result' $a.PSObject.TypeNames[0]
}

# ---- Code literals, docs and the spec ------------------------------------------------------------

Test-Case 'Code literals: ASCII for 5.1, `u{} escapes for 7.x' -Spec 'R5' {
    $text = 'M' + [char]0x00E4 + 'rz ' + [char]::ConvertFromUtf32(0x1F4CC) + " it's `$5"
    $l51 = ConvertTo-PieMenuLiteral $text -Engine '5.1'
    Assert-True ($l51 -match '^[\x20-\x7E]+$') "5.1 literal is ASCII: $l51"
    Assert-Equal $text ([scriptblock]::Create($l51).Invoke()[0])
    $l7 = ConvertTo-PieMenuLiteral $text -Engine '7.x'
    Assert-True ($l7 -like '*`u{E4}*' -and $l7 -like '*`u{1F4CC}*') $l7
    if ($PSVersionTable.PSVersion.Major -ge 7) { Assert-Equal $text ([scriptblock]::Create($l7).Invoke()[0]) }
    Assert-Equal "'it''s'" (ConvertTo-PieMenuLiteral "it's")
    Assert-Equal '@(1, 0.5, $true, $null)' (ConvertTo-PieMenuLiteral @(1, 0.5, $true, $null))
    $h = [scriptblock]::Create((ConvertTo-PieMenuLiteral ([ordered]@{ A = 1; 'B C' = 'x' }))).Invoke()[0]
    Assert-Equal 'x' $h['B C']
}

Test-Case 'SETTINGS.md matches the schemas' -Spec 'R3' {
    $doc = Join-Path $Root 'SETTINGS.md'
    $gen = Export-PieMenuSettingsDoc
    if ($UpdateDocs) { [IO.File]::WriteAllText($doc, $gen, (New-Object System.Text.UTF8Encoding($false))) }
    Assert-True (Test-Path -LiteralPath $doc) 'SETTINGS.md exists (run with -UpdateDocs)'
    $disk = [IO.File]::ReadAllText($doc, [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")
    Assert-True ($disk -eq $gen.Replace("`r`n", "`n")) 'SETTINGS.md is stale: run Tests\Invoke-PieMenuTests.ps1 -UpdateDocs'
    foreach ($e in (Get-PieMenuSchema -Kind Settings)) { Assert-True ($disk.Contains('`' + $e.Key + '`')) "$($e.Key) missing from SETTINGS.md" }
}

$specFile = Join-Path (Split-Path -Parent $Root) 'PieMenus.Specs.md'
$coverageFile = Join-Path $Root 'SPEC_COVERAGE.md'
$Script:SpecIds = @()
if (Test-Path -LiteralPath $coverageFile) {
    $Script:SpecIds = @([regex]::Matches([IO.File]::ReadAllText($coverageFile, [System.Text.Encoding]::UTF8), '(?m)^\| ([RUBSMLP][0-9]+) \|') | ForEach-Object { $_.Groups[1].Value })
}

Test-Case 'Every requirement line of PieMenus.Specs.md is covered in SPEC_COVERAGE.md' {
    Assert-True (Test-Path -LiteralPath $coverageFile) 'SPEC_COVERAGE.md exists'
    $coverage = [IO.File]::ReadAllText($coverageFile, [System.Text.Encoding]::UTF8)
    Assert-Equal 36 $Script:SpecIds.Count 'spec IDs in SPEC_COVERAGE.md'
    Assert-Equal 36 @($Script:SpecIds | Sort-Object -Unique).Count 'spec IDs are unique'
    if (-not (Test-Path -LiteralPath $specFile)) { Write-Warning "PieMenus.Specs.md not found next to the PieMenu folder; spec drift not checked."; return }
    $lines = @([IO.File]::ReadAllText($specFile, [System.Text.Encoding]::UTF8) -split "`r?`n" | ForEach-Object { $_.Trim() })
    $start = [Array]::IndexOf($lines, 'Requirements:')
    Assert-True ($start -ge 0) "'Requirements:' heading not found in the spec"
    $reqs = @($lines[($start + 1)..($lines.Count - 1)] | Where-Object { $_ -and -not $_.EndsWith(':') })
    Assert-Equal 36 $reqs.Count 'requirement lines in the spec'
    $missing = @($reqs | Where-Object { -not $coverage.Contains($_) })
    Assert-Equal 0 $missing.Count ("not in SPEC_COVERAGE.md: " + ($missing -join ' / '))
}

# ---- Side-by-side versions (child processes) ----------------------------------------------------

if (-not $SkipSideBySide) {
    Test-Case 'Side by side: pinned 1.0.0 still loads when 1.0.1 sits next to it' -Spec 'R2', 'R1' {
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ("piemenu-sxs-{0}" -f [guid]::NewGuid().ToString('N'))
        try {
            $mods = Join-Path $tmp 'Modules'
            Copy-Item -Path (Join-Path $Root 'Modules') -Destination $mods -Recurse
            $src = Join-Path $mods 'PieMenu.Core\1.0.0'
            $dst = Join-Path $mods 'PieMenu.Core\1.0.1'
            Copy-Item -Path $src -Destination $dst -Recurse
            $psd = Join-Path $dst 'PieMenu.Core.psd1'
            [IO.File]::WriteAllText($psd, ([IO.File]::ReadAllText($psd) -replace "ModuleVersion\s*=\s*'1\.0\.0'", "ModuleVersion        = '1.0.1'"))
            $exe = (Get-Process -Id $PID).Path
            $probe = {
                param($Command)
                $full = "`$ErrorActionPreference = 'Stop'; `$env:PSModulePath = '$mods' + [IO.Path]::PathSeparator + `$env:PSModulePath; $Command"
                $outText = & $exe -NoProfile -NonInteractive -Command $full 2>&1
                (@($outText) | ForEach-Object { "$_" }) -join ' '
            }
            Assert-Equal '1.0.0' (& $probe "(Import-Module PieMenu.Core -RequiredVersion 1.0.0 -PassThru).Version.ToString()") 'pinned Core'
            Assert-Equal '1.0.0' (& $probe "Import-Module PieMenu.Wpf -RequiredVersion 1.0.0; (Get-Module PieMenu.Core).Version.ToString()") 'Wpf pins Core 1.0.0'
            Assert-Equal '1.0.1' (& $probe "(Import-Module PieMenu.Core -RequiredVersion 1.0.1 -PassThru).Version.ToString()") 'new version loads when asked'
            Assert-Equal '1.0.1' (& $probe "(Import-Module PieMenu.Core -PassThru).Version.ToString()") 'without a pin the newest wins'
            $helper = Join-Path $Root 'Import-PieMenuModules.ps1'
            $tmpRoot = Join-Path $tmp 'Root'
            [void](New-Item -ItemType Directory -Path $tmpRoot)
            Copy-Item -Path $helper, (Join-Path $Root 'PieMenu.Versions.psd1') -Destination $tmpRoot
            Move-Item -Path $mods -Destination (Join-Path $tmpRoot 'Modules')
            $mods = Join-Path $tmpRoot 'Modules'
            $viaHelper = & $probe ("(& '{0}' -Module Core -PassThru).Version.ToString()" -f (Join-Path $tmpRoot 'Import-PieMenuModules.ps1'))
            Assert-Equal '1.0.0' $viaHelper 'the import helper follows PieMenu.Versions.psd1'
        }
        finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# ---- B1 last: nothing above may have loaded WPF --------------------------------------------------

Test-Case 'PieMenu.Core loads no WPF assembly' -Spec 'B1' {
    $now = @([AppDomain]::CurrentDomain.GetAssemblies() | ForEach-Object { $_.GetName().Name } | Where-Object { $Script:WpfNames -contains $_ })
    $new = @($now | Where-Object { $Script:WpfAtStart -notcontains $_ })
    Assert-Equal 0 $new.Count ("loaded during the Core tests: " + ($new -join ', '))
    # And the source itself never reaches for WPF (pwsh 7 preloads it, so the check above is weaker there).
    $src = [IO.File]::ReadAllText((Join-Path $coreDir 'PieMenu.Core.psm1'))
    foreach ($word in @('System.Windows', 'PresentationFramework', 'PresentationCore', 'WindowsBase', 'XamlReader')) {
        Assert-True (-not $src.Contains($word)) "PieMenu.Core.psm1 mentions $word"
    }
}

# ---- Summary -------------------------------------------------------------------------------------

$failed = @($Script:Results | Where-Object { -not $_.Passed })
$passed = @($Script:Results | Where-Object { $_.Passed }).Count
$covered = @($Script:SpecIds | Where-Object { $Script:SpecHits.ContainsKey($_) })
$notHere = @($Script:SpecIds | Where-Object { -not $Script:SpecHits.ContainsKey($_) })
if ($ListSpecs) {
    foreach ($id in $Script:SpecIds) { '{0,-4} {1}' -f $id, ($(if ($Script:SpecHits.ContainsKey($id)) { "$($Script:SpecHits[$id]) test(s)" } else { 'not in the Core tests' })) }
}
$ver = $PSVersionTable.PSVersion.ToString()
if ($failed.Count -eq 0) {
    Write-Host ("CORE TESTS OK passed={0} failed=0 spec={1}/{2} (others: {3}) (PowerShell {4})" -f $passed, $covered.Count, $Script:SpecIds.Count, ($notHere -join ' '), $ver) -ForegroundColor Green
    exit 0
}
Write-Host ("CORE TESTS FAILED passed={0} failed={1} (PowerShell {2})" -f $passed, $failed.Count, $ver) -ForegroundColor Red
exit 1
