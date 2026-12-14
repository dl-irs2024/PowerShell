<#
.SYNOPSIS
    Interactive WPF tests for PieMenu.Wpf: real popups and windows, driven by Invoke-PiePointer and
    Invoke-PieKey (the same functions the mouse and keyboard handlers call).

.DESCRIPTION
    A small test window appears for a few seconds. Only failures and one summary line are printed;
    the exit code is 0 when every test passes. Tests are tagged with spec IDs (see SPEC_COVERAGE.md).

.EXAMPLE
    powershell -NoProfile -File Tests\Invoke-PieMenuWpfTests.ps1
.EXAMPLE
    pwsh -NoProfile -File Tests\Invoke-PieMenuWpfTests.ps1 -Filter '*cascade*'
#>
[CmdletBinding()]
param([string]$Filter = '*', [switch]$ListSpecs)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    & (Get-Process -Id $PID).Path -NoProfile -STA -File $PSCommandPath @PSBoundParameters
    exit $LASTEXITCODE
}
$Root = Split-Path -Parent $PSScriptRoot
$pins = Import-PowerShellDataFile -Path (Join-Path $Root 'PieMenu.Versions.psd1')
& (Join-Path $Root 'Import-PieMenuModules.ps1') -Module Core, Wpf
$WpfModule = Get-Module PieMenu.Wpf

$Script:Results = New-Object System.Collections.ArrayList
$Script:SpecHits = @{}
$Script:CallbackErrors = New-Object System.Collections.ArrayList
$Script:Invoked = $null
$Script:Toggled = $null
$Script:ValueUpdates = 0

function Test-Case {
    param([Parameter(Mandatory, Position = 0)][string]$Name, [Parameter(Mandatory, Position = 1)][scriptblock]$Body, [string[]]$Spec = @())
    if ($Name -notlike $Filter) { return }
    $ok = $true
    $msg = ''
    try { [void](& $Body) }
    catch { $ok = $false; $msg = "$($_.Exception.Message) [line $($_.InvocationInfo.ScriptLineNumber)]" }
    finally { foreach ($m in @($Script:OpenMenus)) { try { Hide-PieMenu -Menu $m } catch { } }; $Script:OpenMenus.Clear() }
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
    param([double]$Expected, [double]$Actual, [double]$Tolerance = 0.01, [string]$Message = '')
    if ([Math]::Abs($Expected - $Actual) -gt $Tolerance) { throw "Expected $Expected (+/- $Tolerance) but got $Actual. $Message" }
}

function Invoke-Pump {
    # Lets the dispatcher run (timers, layout, rendering) for about $Ms milliseconds.
    param([int]$Ms = 0)
    $end = [DateTime]::Now.AddMilliseconds($Ms)
    do {
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] { }, [System.Windows.Threading.DispatcherPriority]::Background)
        if ($Ms -gt 0) { Start-Sleep -Milliseconds 10 }
    } while ([DateTime]::Now -lt $end)
}

$Script:OpenMenus = New-Object System.Collections.ArrayList
function New-TestPie {
    param([string]$Preset = '', [hashtable]$Extra = @{}, [object[]]$Items)
    $layers = @()
    $its = $Items
    if ($Preset) {
        $p = Get-PieMenuPreset -Name $Preset
        $layers += , $p.Settings
        if (-not $its) { $its = $p.Items }
    }
    $layers += , @{ Animation = 'None' }
    $layers += , $Extra
    $m = New-PieMenu -Items $its -Settings $layers `
        -OnError { param($e) [void]$Script:CallbackErrors.Add($e) } `
        -OnInvoke { param($r) $Script:Invoked = $r } `
        -OnToggle { param($r) $Script:Toggled = $r } `
        -OnValue { param($r) $Script:ValueUpdates++ }
    $m.InjectOnly = $true
    [void]$Script:OpenMenus.Add($m)
    return $m
}
function Open-TestPie {
    param($Menu, [double]$X = 380, [double]$Y = 280)
    Show-PieMenu -Menu $Menu -Target $Script:Canvas -At ([System.Windows.Point]::new($X, $Y))
    Invoke-Pump
}
function Invoke-TestClick {
    param($Menu, $Point, [string]$Button = 'Left')
    if (-not $Point) { throw 'No point to click.' }
    Invoke-PiePointer -Menu $Menu -Action Move -X $Point.X -Y $Point.Y
    Invoke-PiePointer -Menu $Menu -Action Down -X $Point.X -Y $Point.Y -Button $Button
    Invoke-PiePointer -Menu $Menu -Action Up -X $Point.X -Y $Point.Y -Button $Button
    Invoke-Pump
}
function Get-HubControlPoint {
    param($Menu, [string]$Name)
    $lv = $Menu.Levels[0]
    $c = $lv.Controls[$Name]
    return @{ X = $lv.Left + $c.X; Y = $lv.Top + $c.Y }
}

# ---- Test window -------------------------------------------------------------------------------------

$win = New-Object System.Windows.Window
$win.Title = 'PieMenu WPF tests'
$win.Width = 760; $win.Height = 560
$win.WindowStartupLocation = [System.Windows.WindowStartupLocation]::CenterScreen
$Script:Canvas = New-Object System.Windows.Controls.Canvas
$Script:Canvas.Background = ConvertTo-PieBrush '#E8EFF5'
$win.Content = $Script:Canvas
$win.Show()
Invoke-Pump 100

# ---- Tests ---------------------------------------------------------------------------------------------

Test-Case 'Pinned Core and Wpf versions are loaded' -Spec 'R1', 'R2' {
    Assert-Equal $pins['PieMenu.Core'] (Get-PieMenuCoreVersion)
    Assert-Equal $pins['PieMenu.Wpf'] (Get-PieMenuWpfVersion)
    Assert-Equal 1 @(Get-Module PieMenu.Wpf).Count
}

Test-Case 'Right click on a registered target opens the pie with pin and move controls' -Spec 'M2' {
    $pie = New-TestPie -Preset Edit
    Register-PieMenu -Menu $pie -Target $Script:Canvas
    $ev = New-Object System.Windows.Input.MouseButtonEventArgs ([System.Windows.Input.Mouse]::PrimaryDevice, 0, [System.Windows.Input.MouseButton]::Right)
    $ev.RoutedEvent = [System.Windows.UIElement]::MouseUpEvent
    $Script:Canvas.RaiseEvent($ev)
    Invoke-Pump
    Assert-Equal $true $pie.IsOpen 'menu open'
    Assert-Equal 'Popup' $pie.Host
    Assert-Equal $true $pie.Popup.IsOpen
    Assert-Equal $true $pie.SuppressContextMenu 'the target ContextMenu is suppressed'
    Assert-True ($pie.Levels[0].Controls.ContainsKey('Pin') -and $pie.Levels[0].Controls.ContainsKey('Move')) 'pin and move controls'
    Hide-PieMenu -Menu $pie
    Assert-Equal $false $pie.Popup.IsOpen
    Assert-Equal $true $pie.LastResult.Cancelled
    Unregister-PieMenu -Target $Script:Canvas
}

Test-Case 'Click picks a command, closes the popup and calls OnInvoke' -Spec 'B2', 'B3' {
    $pie = New-TestPie -Preset Edit
    Open-TestPie $pie
    $Script:Invoked = $null
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Copy')
    Assert-Equal $false $pie.IsOpen
    Assert-Equal $false $pie.Popup.IsOpen
    Assert-Equal 'Copy' $Script:Invoked.Id
    Assert-Equal 'Pie' $Script:Invoked.Renderer
    Assert-Equal 0 $Script:CallbackErrors.Count
}

Test-Case 'Icon menus show the label in the hub and tooltip on hover' -Spec 'U3' {
    $pie = New-TestPie -Preset Reactions
    Open-TestPie $pie
    $p = Get-PieMenuPoint -Menu $pie -Path 'Laugh'
    Invoke-PiePointer -Menu $pie -Action Move -X $p.X -Y $p.Y
    Assert-Equal 'Laugh' $pie.Levels[0].HubLabel.Text
    $wv = $pie.Levels[0].Wedges['Laugh']
    Assert-Equal $null $wv.Label 'icon mode shows no label on the wedge'
    Assert-True ([string][System.Windows.Controls.ToolTipService]::GetToolTip($wv.Shape) -like 'Laugh*') 'tooltip'
    Assert-Equal 'Laugh' ([System.Windows.Automation.AutomationProperties]::GetName($wv.Shape))
}

Test-Case 'Every preset icon has a glyph in the icon fonts' -Spec 'U3', 'U6' {
    $faces = @()
    foreach ($f in ((Get-PieMenuDefaultSettings).IconFont -split ',')) {
        foreach ($tf in (New-Object System.Windows.Media.FontFamily ($f.Trim())).GetTypefaces()) {
            $gt = $null
            if ($tf.TryGetGlyphTypeface([ref]$gt)) { $faces += $gt; break }
        }
    }
    Assert-True ($faces.Count -ge 3) 'icon fonts found'
    $missing = @()
    foreach ($p in (Get-PieMenuPreset)) {
        foreach ($n in (Get-PieMenuNodes (ConvertTo-PieMenuModel $p.Items))) {
            if ($n.Icon -notmatch '^U\+') { continue }
            foreach ($m in [regex]::Matches($n.Icon, 'U\+([0-9A-Fa-f]+)')) {
                $cp = [Convert]::ToInt32($m.Groups[1].Value, 16)
                if ($cp -eq 0xFE0F) { continue }
                if (@($faces | Where-Object { $_.CharacterToGlyphMap.ContainsKey($cp) }).Count -eq 0) { $missing += "$($p.Name)/$($n.Path) U+$($m.Groups[1].Value)" }
            }
        }
    }
    Assert-Equal 0 $missing.Count ($missing -join ', ')
}

Test-Case 'Menu, wedge, hover and selection opacity follow the settings' -Spec 'U4' {
    $pie = New-TestPie -Preset ViewToggles -Extra @{ WedgeOpacity = 0.7; HoverOpacity = 0.9; SelectionOpacity = 0.8; MenuOpacity = 0.85 }
    Open-TestPie $pie
    $p = Get-PieMenuPoint -Menu $pie -Path 'Axes'
    Invoke-PiePointer -Menu $pie -Action Move -X $p.X -Y $p.Y
    $w = $pie.Levels[0].Wedges
    Assert-Near 0.9 $w['Axes'].Shape.Opacity 0.001 'hovered'
    Assert-Near 0.8 $w['Grid'].Shape.Opacity 0.001 'checked'
    Assert-Near 0.7 $w['Snap'].Shape.Opacity 0.001 'normal'
    Assert-Near 0.85 $pie.Surface.Opacity 0.001 'whole menu'
    Assert-True ($w['Grid'].Label.Text -like "$([char]0x2713)*") 'check mark on a checked toggle'
}

Test-Case 'Toggles stay open and update their check marks' -Spec 'M3', 'P3' {
    $pie = New-TestPie -Preset ViewToggles
    Open-TestPie $pie
    $Script:Toggled = $null
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Snap')
    Assert-Equal $true $pie.IsOpen
    Assert-Equal 'Snap' $Script:Toggled.Id
    Assert-Equal $true $Script:Toggled.IsChecked
    Assert-True ($pie.Levels[0].Wedges['Snap'].Label.Text -like "$([char]0x2713)*") 'check mark appears'
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'mm')
    Assert-Equal 'mm' $pie.Session.States['Units']
    Assert-True ($pie.Levels[0].Wedges['mm'].Label.Text -like "$([char]0x25CF)*") 'radio dot'
}

Test-Case 'Offset cascade: the parent is locked and dimmed; the child returns the full path' -Spec 'U9', 'L1', 'B3' {
    $pie = New-TestPie -Preset Transform -Extra @{ HoverOpen = $false; DimOpacity = 0.4 }
    Open-TestPie $pie
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Rotate')
    Assert-Equal 2 $pie.Levels.Count
    $parent = $pie.Levels[0]
    Assert-Equal $true $parent.Locked
    Assert-Near 0.4 $parent.Canvas.Opacity 0.001
    Assert-Equal $false ($parent.Wedges['Scale'].Shape.IsHitTestVisible) 'parent wedges ignore the mouse'
    $child = $pie.Levels[1]
    Assert-True ($child.Layout.Diameter -lt $parent.Layout.Diameter) 'cascade is smaller'
    $d = [Math]::Sqrt([Math]::Pow($child.Spec.CenterX, 2) + [Math]::Pow($child.Spec.CenterY, 2))
    Assert-True ($d -gt $parent.Layout.OuterRadius * 0.8) 'cascade sits beside the parent'
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Rotate/+15')
    Assert-Equal 'Rotate/+15' $pie.LastResult.Path
    Assert-Equal $false $pie.IsOpen
}

Test-Case 'Clicking the frozen parent closes the cascade; Esc goes back, then closes' -Spec 'U9', 'B2' {
    $pie = New-TestPie -Preset Transform -Extra @{ HoverOpen = $false }
    Open-TestPie $pie
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Rotate')
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Mirror' -Level 0)
    Assert-Equal 1 $pie.Levels.Count 'back to the parent'
    Assert-Equal $true $pie.IsOpen
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Rotate')
    Assert-Equal $true (Invoke-PieKey -Menu $pie -Key Escape)
    Assert-Equal 1 $pie.Levels.Count
    [void](Invoke-PieKey -Menu $pie -Key Escape)
    Assert-Equal $false $pie.IsOpen
    Assert-Equal $true $pie.LastResult.Cancelled
}

Test-Case 'Replace and Ring cascades' -Spec 'L1', 'U9' {
    $pie = New-TestPie -Preset Transform -Extra @{ HoverOpen = $false; CascadeMode = 'Replace' }
    Open-TestPie $pie
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Scale')
    Assert-Equal 1 $pie.Levels.Count
    Assert-Equal 'Scale' $pie.Levels[0].Spec.ParentPath
    Assert-True ($pie.Levels[0].HubLabel.Text -like '*Back') 'hub offers Back'
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Hub)
    Assert-Equal '' $pie.Levels[0].Spec.ParentPath
    Hide-PieMenu $pie
    $ring = New-TestPie -Preset Transform -Extra @{ HoverOpen = $false; CascadeMode = 'Ring'; DimOpacity = 0.5 }
    Open-TestPie $ring
    Invoke-TestClick $ring (Get-PieMenuPoint -Menu $ring -Path 'Fill')
    $lv = $ring.Levels[0]
    Assert-Equal 1 $ring.Levels.Count
    Assert-Equal 1 @($lv.Layout.Rings | Where-Object { $_.IsChildRing }).Count 'outer arc'
    Assert-Equal $true $lv.InnerLocked
    Assert-True ($lv.Wedges['Rotate'].Shape.Opacity -lt 0.6) 'inner ring dimmed'
    Invoke-TestClick $ring (Get-PieMenuPoint -Menu $ring -Path 'Fill/Rose')
    Assert-Equal 'Rose' $ring.Session.States['Fill']
}

Test-Case 'Hover opens a cascade after the delay, with a progress cue' -Spec 'L6' {
    $pie = New-TestPie -Preset Transform -Extra @{ HoverOpen = $true; HoverOpenMs = 200 }
    Open-TestPie $pie
    $p = Get-PieMenuPoint -Menu $pie -Path 'Scale'
    Invoke-PiePointer -Menu $pie -Action Move -X $p.X -Y $p.Y
    Assert-Equal ([System.Windows.Visibility]::Visible) $pie.Levels[0].Cue.Visibility 'cue shown'
    Assert-Equal 1 $pie.Levels.Count 'not yet'
    Invoke-Pump 450
    Assert-Equal 2 $pie.Levels.Count 'opened by hovering'
    Assert-Equal 'Scale' $pie.Levels[1].Spec.ParentPath
}

Test-Case 'Hierarchical rings follow the hovered item' -Spec 'L5' {
    $pie = New-TestPie -Preset Hierarchy
    Open-TestPie $pie
    $p = Get-PieMenuPoint -Menu $pie -Path 'File'
    Invoke-PiePointer -Menu $pie -Action Move -X $p.X -Y $p.Y
    $child = @($pie.Levels[0].Layout.Rings | Where-Object { $_.IsChildRing })
    Assert-Equal 4 $child[0].Wedges.Count
    $p = Get-PieMenuPoint -Menu $pie -Path 'Edit'
    Invoke-PiePointer -Menu $pie -Action Move -X $p.X -Y $p.Y
    $child = @($pie.Levels[0].Layout.Rings | Where-Object { $_.IsChildRing })
    Assert-Equal 3 $child[0].Wedges.Count
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Edit/Paste')
    Assert-Equal 'Edit/Paste' $pie.LastResult.Path
}

Test-Case 'Ctrl+Wheel resizes within MinDiameter and MaxDiameter' -Spec 'S1' {
    $pie = New-TestPie -Preset Edit
    Open-TestPie $pie
    $c = Get-PieMenuPoint -Menu $pie -Hub
    $d0 = $pie.Diameter
    Invoke-PiePointer -Menu $pie -Action Wheel -X $c.X -Y $c.Y -Delta 120 -Ctrl
    Assert-Near ($d0 + 20) $pie.Diameter
    Assert-Near ($d0 + 20) $pie.Levels[0].Layout.Diameter 0.01 'redrawn at the new size'
    for ($i = 0; $i -lt 40; $i++) { Invoke-PiePointer -Menu $pie -Action Wheel -X $c.X -Y $c.Y -Delta 120 -Ctrl }
    Assert-Near 720 $pie.Diameter
    for ($i = 0; $i -lt 60; $i++) { Invoke-PiePointer -Menu $pie -Action Wheel -X $c.X -Y $c.Y -Delta -120 -Ctrl }
    Assert-Near 160 $pie.Diameter
    [void](Invoke-PieKey -Menu $pie -Key OemPlus -Ctrl)
    Assert-Near 180 $pie.Diameter
    $before = $pie.Session.Stack[0].Hover
    Invoke-PiePointer -Menu $pie -Action Wheel -X $c.X -Y $c.Y -Delta -120
    Assert-True ($pie.HoverPath) 'plain wheel cycles the pointed item'
}

Test-Case 'Right drag moves the open menu without picking' -Spec 'S2' {
    $pie = New-TestPie -Preset Edit
    Open-TestPie $pie
    $p = Get-PieMenuPoint -Menu $pie -Path 'Cut'
    $x0 = $pie.Popup.HorizontalOffset; $y0 = $pie.Popup.VerticalOffset
    Invoke-PiePointer -Menu $pie -Action Down -X $p.X -Y $p.Y -Button Right
    Invoke-PiePointer -Menu $pie -Action Move -X ($p.X + 60) -Y ($p.Y + 40)
    Invoke-PiePointer -Menu $pie -Action Up -X ($p.X + 60) -Y ($p.Y + 40) -Button Right
    Assert-Near ($x0 + 60) $pie.Popup.HorizontalOffset
    Assert-Near ($y0 + 40) $pie.Popup.VerticalOffset
    Assert-Equal $true $pie.IsOpen 'still open'
    Assert-Equal $null $pie.LastResult 'nothing picked'
}

Test-Case 'Wheel hold picks a 2D color; release commits it' -Spec 'M4' {
    $pie = New-TestPie -Preset ColorWheel
    Open-TestPie $pie
    $c = Get-PieMenuPoint -Menu $pie -Hub
    $Script:ValueUpdates = 0
    Invoke-PiePointer -Menu $pie -Action Down -X $c.X -Y $c.Y -Button Middle
    Invoke-PiePointer -Menu $pie -Action Hold -X $c.X -Y $c.Y -Button Middle
    Assert-Equal 'Value' $pie.Pointer.Mode
    $top = @{ X = $c.X; Y = $c.Y - $pie.Levels[0].Layout.OuterRadius }
    Invoke-PiePointer -Menu $pie -Action Move -X $top.X -Y $top.Y
    Assert-Equal '#FF0000' $pie.Levels[0].HubLabel.Text 'live preview in the hub'
    Invoke-PiePointer -Menu $pie -Action Up -X $top.X -Y $top.Y -Button Middle
    Assert-Equal 'Value' $pie.LastResult.Kind
    Assert-Equal '#FF0000' $pie.LastResult.Value.Color
    Assert-True ($Script:ValueUpdates -ge 2) 'OnValue ran for live updates'
    Assert-Equal $false $pie.IsOpen
}

Test-Case 'Middle click pins: the menu tears off into a window and stays open after picks' -Spec 'B4' {
    $pie = New-TestPie -Preset Edit
    Open-TestPie $pie
    $c = Get-PieMenuPoint -Menu $pie -Hub
    Invoke-PiePointer -Menu $pie -Action Down -X $c.X -Y $c.Y -Button Middle
    Invoke-PiePointer -Menu $pie -Action Up -X $c.X -Y $c.Y -Button Middle
    Invoke-Pump
    Assert-Equal $true $pie.Pinned
    Assert-Equal 'Window' $pie.Host
    Assert-Equal $true $pie.Window.IsVisible
    Assert-Equal $false $pie.Popup.IsOpen
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Copy')
    Assert-Equal 'Copy' $pie.LastResult.Id
    Assert-Equal $true $pie.IsOpen 'pinned menus stay open'
    Invoke-TestClick $pie (Get-HubControlPoint $pie 'Pin')
    Assert-Equal $false $pie.IsOpen 'unpin closes'
    Assert-Equal $null $pie.Window
}

Test-Case 'Dragging the move handle tears the menu off' -Spec 'B4', 'S2' {
    $pie = New-TestPie -Preset Edit
    Open-TestPie $pie
    $h = Get-HubControlPoint $pie 'Move'
    Invoke-PiePointer -Menu $pie -Action Down -X $h.X -Y $h.Y -Button Left
    Invoke-PiePointer -Menu $pie -Action Move -X ($h.X + 40) -Y $h.Y
    # No pump until the button is up: the surface holds the real mouse capture, and real moves would mix in.
    Assert-Equal 'Window' $pie.Host
    $left = $pie.Window.Left
    Invoke-PiePointer -Menu $pie -Action Move -X ($h.X + 20) -Y $h.Y
    Invoke-PiePointer -Menu $pie -Action Up -X ($h.X + 20) -Y $h.Y -Button Left
    Assert-Near ($left - 20) $pie.Window.Left 0.5 'the torn-off window follows the drag'
    Assert-Equal $true $pie.IsOpen
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Hub)
    Assert-Equal $false $pie.IsOpen 'the hub closes a torn-off menu'
}

Test-Case 'Multi-select with Done in the hub' -Spec 'P4' {
    $pie = New-TestPie -Preset MapLayers
    Open-TestPie $pie
    foreach ($id in @('Trees', 'Roads', 'Water', 'Trees')) { Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path $id) }
    Assert-Equal 'Trees' $pie.Levels[0].HubLabel.Text 'the hub shows the hovered item'
    $hub = Get-PieMenuPoint -Menu $pie -Hub
    Invoke-PiePointer -Menu $pie -Action Move -X $hub.X -Y $hub.Y
    Assert-Equal 'Done (2)' $pie.Levels[0].HubLabel.Text
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Hub)
    Assert-Equal 'Multi' $pie.LastResult.Kind
    Assert-Equal 'Roads,Water' ($pie.LastResult.Ids -join ',')
}

Test-Case 'Keyboard: arrows point, Enter picks, access keys pick' -Spec 'B2', 'M1' {
    $pie = New-TestPie -Preset Compass8
    Open-TestPie $pie
    [void](Invoke-PieKey -Menu $pie -Key Right)
    Assert-Equal 'E' $pie.HoverPath
    [void](Invoke-PieKey -Menu $pie -Key NumPad7)
    Assert-Equal 'NW' $pie.HoverPath
    [void](Invoke-PieKey -Menu $pie -Key Return)
    Assert-Equal 'NW' $pie.LastResult.Id
    $edit = New-TestPie -Preset Edit
    Open-TestPie $edit
    [void](Invoke-PieKey -Menu $edit -Key P)
    Assert-Equal 'Paste' $edit.LastResult.Id
}

Test-Case 'Press-drag-release picks on release' -Spec 'M1' {
    $pie = New-TestPie -Preset Edit -Extra @{ OpenMode = 'PressDragRelease'; MoveGesture = 'Ctrl+RightDrag' }
    Show-PieMenu -Menu $pie -Target $Script:Canvas -At ([System.Windows.Point]::new(380, 280)) -PressButton Right
    Invoke-Pump
    $p = Get-PieMenuPoint -Menu $pie -Path 'Undo'
    Invoke-PiePointer -Menu $pie -Action Move -X $p.X -Y $p.Y
    Invoke-PiePointer -Menu $pie -Action Up -X $p.X -Y $p.Y -Button Right
    Assert-Equal 'Undo' $pie.LastResult.Id
}

Test-Case 'Show-PieMenu -Wait returns the result like a dialog' -Spec 'B2' {
    $pie = New-TestPie -Preset Edit
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(150)
    $t.Tag = $pie
    $t.Add_Tick({
        param($sender, $e)
        $sender.Stop()
        $m = $sender.Tag
        $p = Get-PieMenuPoint -Menu $m -Path 'Redo'
        Invoke-PiePointer -Menu $m -Action Down -X $p.X -Y $p.Y -Button Left
        Invoke-PiePointer -Menu $m -Action Up -X $p.X -Y $p.Y -Button Left
    })
    $t.Start()
    $r = Show-PieMenu -Menu $pie -Target $Script:Canvas -At ([System.Windows.Point]::new(380, 280)) -Wait
    Assert-Equal 'Redo' $r.Id
}

Test-Case 'The same model as a standard ContextMenu gives the same results' -Spec 'B1', 'B2', 'B3' {
    $pie = New-TestPie -Preset Transform -Extra @{ HoverOpen = $false }
    Open-TestPie $pie
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Rotate')
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Rotate/-45')
    $pieResult = $pie.LastResult
    Show-PieContextMenu -Menu $pie -Target $Script:Canvas
    Invoke-Pump
    $cm = $pie.ContextMenu
    Assert-True ($cm -and $cm.IsOpen) 'context menu open'
    $rotate = @($cm.Items | Where-Object { $_ -is [System.Windows.Controls.MenuItem] -and $_.Tag.Path -eq 'Rotate' })[0]
    $view = @($cm.Items | Where-Object { $_ -is [System.Windows.Controls.MenuItem] -and $_.Tag.Path -eq 'View' })[0]
    $grid = @($view.Items | Where-Object { $_.Tag.Path -eq 'View/Grid' })[0]
    Assert-Equal $true $grid.IsChecked 'toggle state shown'
    $grid.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.MenuItem]::ClickEvent, $grid)))
    Assert-Equal $false $grid.IsChecked 'toggle flipped'
    Assert-Equal $true $pie.IsOpen 'toggles keep the context menu open'
    $item = @($rotate.Items | Where-Object { $_.Tag.Path -eq 'Rotate/-45' })[0]
    $item.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.MenuItem]::ClickEvent, $item)))
    Invoke-Pump
    $cmResult = $pie.LastResult
    Assert-Equal 'ContextMenu' $cmResult.Renderer
    Assert-Equal $pieResult.Path $cmResult.Path
    Assert-Equal (($pieResult.PSObject.Properties | ForEach-Object { $_.Name }) -join ',') (($cmResult.PSObject.Properties | ForEach-Object { $_.Name }) -join ',')
    Assert-Equal $false $pie.IsOpen
    Assert-Equal $false $cm.IsOpen
}

Test-Case 'An existing WPF ContextMenu becomes a pie that raises the original clicks' -Spec 'B1', 'B2' {
    $src = New-Object System.Windows.Controls.ContextMenu
    $copy = New-Object System.Windows.Controls.MenuItem
    $copy.Header = '_Copy'; $copy.Name = 'CopyCmd'; $copy.InputGestureText = 'Ctrl+C'
    $Script:CopyClicks = 0
    $copy.Add_Click({ $Script:CopyClicks++ })
    $wrap = New-Object System.Windows.Controls.MenuItem
    $wrap.Header = 'Word _wrap'; $wrap.IsCheckable = $true
    [void]$src.Items.Add($copy)
    [void]$src.Items.Add((New-Object System.Windows.Controls.Separator))
    [void]$src.Items.Add($wrap)
    $items = @(ConvertFrom-WpfContextMenu $src)
    Assert-Equal 2 $items.Count
    Assert-Equal 'Copy' $items[0].Label
    Assert-Equal 'C' $items[0].AccessKey
    Assert-Equal 'Toggle' $items[1].Kind
    $pie = New-PieMenu -Items $items -Settings @{ Animation = 'None' } -OnInvoke { param($r) Invoke-PieWpfMenuItem $r } -OnToggle { param($r) Invoke-PieWpfMenuItem $r }
    $pie.InjectOnly = $true
    [void]$Script:OpenMenus.Add($pie)
    Open-TestPie $pie
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'CopyCmd')
    Assert-Equal 1 $Script:CopyClicks 'original Click raised'
    Open-TestPie $pie
    Invoke-TestClick $pie (Get-PieMenuPoint -Menu $pie -Path 'Word wrap')
    Assert-Equal $true $wrap.IsChecked 'original IsChecked synced'
}

Test-Case 'Settings from XAML resources apply to the menu' -Spec 'R5' {
    $xaml = '<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" xmlns:sys="clr-namespace:System;assembly=mscorlib">' +
            '<SolidColorBrush x:Key="PieMenu.HoverFill" Color="#FF8800"/><sys:Double x:Key="PieMenu.Diameter">333</sys:Double></ResourceDictionary>'
    $rd = [System.Windows.Markup.XamlReader]::Parse($xaml)
    $pie = New-PieMenu -Items 'A', 'B', 'C' -Resources $rd
    Assert-Equal '#FFFF8800' $pie.Settings.HoverFill
    Assert-Equal 333 $pie.Settings.Diameter
}

Test-Case 'Snapshots render every preset in every theme' -Spec 'U5', 'U8', 'U7' {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("piemenu-snap-{0}" -f [guid]::NewGuid().ToString('N'))
    try {
        $count = 0
        foreach ($theme in @(Get-PieMenuBundle -Kind Themes)) {
            foreach ($p in @(Get-PieMenuPreset | Select-Object -First 6)) {
                $m = New-PieMenu -Items $p.Items -Settings @($p.Settings, @{ Theme = $theme })
                $f = Save-PieMenuSnapshot -Menu $m -Path (Join-Path $dir "$theme-$($p.Name).png")
                Assert-True ((Get-Item -LiteralPath $f).Length -gt 1000) "$theme/$($p.Name) rendered"
                $count++
            }
        }
        foreach ($b in @(Get-PieMenuBundle -Kind Borders)) {
            $m = New-PieMenu -Items 'A', 'B', 'C', 'D' -Settings @{ Border = $b }
            [void](Save-PieMenuSnapshot -Menu $m -Path (Join-Path $dir "border-$b.png"))
            $count++
        }
        Assert-True ($count -ge 67) "rendered $count"
    }
    finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

$win.Close()

# ---- Summary ---------------------------------------------------------------------------------------------

$failed = @($Script:Results | Where-Object { -not $_.Passed })
$passed = @($Script:Results | Where-Object { $_.Passed }).Count
$ids = @($Script:SpecHits.Keys | Sort-Object)
if ($ListSpecs) { foreach ($id in $ids) { '{0,-4} {1} test(s)' -f $id, $Script:SpecHits[$id] } }
$ver = $PSVersionTable.PSVersion.ToString()
if ($failed.Count -eq 0 -and $Script:CallbackErrors.Count -eq 0) {
    Write-Host ("WPF TESTS OK passed={0} failed=0 spec ids: {1} (PowerShell {2})" -f $passed, ($ids -join ' '), $ver) -ForegroundColor Green
    exit 0
}
foreach ($e in $Script:CallbackErrors) { Write-Host "callback error: $($e.Exception.Message)" -ForegroundColor Red }
Write-Host ("WPF TESTS FAILED passed={0} failed={1} callbackErrors={2} (PowerShell {3})" -f $passed, $failed.Count, $Script:CallbackErrors.Count, $ver) -ForegroundColor Red
exit 1
