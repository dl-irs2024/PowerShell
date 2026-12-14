#requires -Version 5.1
<#
.SYNOPSIS
    Reusable mouse-operated radial / pie menu for WPF on Windows PowerShell 5.1 and PowerShell 7.x.
.DESCRIPTION
    Uses only standard WPF geometry, Canvas, and Popup. No external modules or compiled assembly.
    Import-Module (Join-Path $PSScriptRoot 'MyPieMenu.psm1') -Force
    $menu = New-MyPieMenu -Items @(@{Id='rotate';Label='Rotate'},@{Id='reset';Label='Reset'}) -OnInvoke {
        param($item)
        Write-Host "Invoked $($item.Id)"
    }
    Show-MyPieMenu -Menu $menu
.NOTES
    Requires Windows, WPF, and a single-threaded apartment (STA) UI thread.
    Commands are New-MyPieMenu, Show-MyPieMenu, Hide-MyPieMenu.
#>
Set-StrictMode -Version 2.0

if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
    throw 'MyPieMenu requires an STA thread. Start PowerShell with -STA.'
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction Stop

function Get-MyPieItemProperty {
    param(
        [Parameter(Mandatory = $true)] [object] $Item,
        [Parameter(Mandatory = $true)] [string] $Name,
        [object] $DefaultValue = $null
    )
    if ($Item -is [string]) {
        if ($Name -eq 'Label') { return $Item }
        return $DefaultValue
    }
    if ($Item -is [System.Collections.IDictionary]) {
        if ($Item.Contains($Name)) { return $Item[$Name] }
        return $DefaultValue
    }
    $property = $Item.PSObject.Properties[$Name]
    if ($null -ne $property) { return $property.Value }
    return $DefaultValue
}

function ConvertTo-MyPieBrush {
    param([Parameter(Mandatory = $true)] [string] $Color)
    $converter = [System.Windows.Media.BrushConverter]::new()
    return $converter.ConvertFromString($Color)
}

function New-MyPieSectorGeometry {
    param(
        [Parameter(Mandatory = $true)] [double] $Center,
        [Parameter(Mandatory = $true)] [double] $InnerRadius,
        [Parameter(Mandatory = $true)] [double] $OuterRadius,
        [Parameter(Mandatory = $true)] [double] $StartAngle,
        [Parameter(Mandatory = $true)] [double] $SweepAngle
    )
    # X grows right, Y grows down; angles increase clockwise on the canvas.
    $a0 = $StartAngle * [Math]::PI / 180.0
    $a1 = ($StartAngle + $SweepAngle) * [Math]::PI / 180.0
    $outerStart = [System.Windows.Point]::new(
        $Center + $OuterRadius * [Math]::Cos($a0),
        $Center + $OuterRadius * [Math]::Sin($a0))
    $outerEnd = [System.Windows.Point]::new(
        $Center + $OuterRadius * [Math]::Cos($a1),
        $Center + $OuterRadius * [Math]::Sin($a1))
    $innerEnd = [System.Windows.Point]::new(
        $Center + $InnerRadius * [Math]::Cos($a1),
        $Center + $InnerRadius * [Math]::Sin($a1))
    $innerStart = [System.Windows.Point]::new(
        $Center + $InnerRadius * [Math]::Cos($a0),
        $Center + $InnerRadius * [Math]::Sin($a0))

    $figure = [System.Windows.Media.PathFigure]::new()
    $figure.StartPoint = $outerStart
    $figure.IsClosed = $true
    $figure.IsFilled = $true
    $largeArc = ($SweepAngle -gt 180.0)
    [void] $figure.Segments.Add([System.Windows.Media.ArcSegment]::new(
        $outerEnd,
        [System.Windows.Size]::new($OuterRadius, $OuterRadius),
        0.0, $largeArc, [System.Windows.Media.SweepDirection]::Clockwise, $true))
    [void] $figure.Segments.Add([System.Windows.Media.LineSegment]::new($innerEnd, $true))
    [void] $figure.Segments.Add([System.Windows.Media.ArcSegment]::new(
        $innerStart,
        [System.Windows.Size]::new($InnerRadius, $InnerRadius),
        0.0, $largeArc, [System.Windows.Media.SweepDirection]::Counterclockwise, $true))
    [void] $figure.Segments.Add([System.Windows.Media.LineSegment]::new($outerStart, $true))
    $geometry = [System.Windows.Media.PathGeometry]::new()
    [void] $geometry.Figures.Add($figure)
    return $geometry
}

function New-MyPieMenu {
    <#
    .SYNOPSIS
        Creates a reusable popup pie-menu object but does not open it.
    .PARAMETER Items
        2-12 strings, hashtables or objects with Label and optional Id, Hint, Enabled, Color.
    .PARAMETER OnInvoke
        Optional scriptblock called with the normalized selected item (Id, Label, Hint, Index, Source).
        Capture outer variables using .GetNewClosure() in caller if needed.
    .PARAMETER Diameter
        Visual menu size, in device-independent pixels. Default 300.
    .PARAMETER InnerRadius
        Radius of the center cancel area, in device-independent pixels. Default 54.
    .PARAMETER StartAngle
        Beginning angle in degrees; -90 places the first wedge boundary at the top.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [object[]] $Items,
        [ValidateRange(180, 640)] [int] $Diameter = 300,
        [ValidateRange(24, 150)] [double] $InnerRadius = 54,
        [ValidateRange(-360, 360)] [double] $StartAngle = -90,
        [ValidateRange(0, 12)] [double] $GapDegrees = 2.0,
        [scriptblock] $OnInvoke
    )
    if ($Items.Count -lt 2 -or $Items.Count -gt 12) {
        throw 'Pie menu must contain from 2 to 12 items. For readability, 4 to 8 is recommended.'
    }
    $radius = ($Diameter / 2.0) - 6.0
    if ($InnerRadius -ge ($radius - 24.0)) {
        throw 'InnerRadius must leave at least 24 pixels for the outer ring.'
    }
    $step = 360.0 / $Items.Count
    if ($GapDegrees -ge ($step - 2.0)) {
        throw 'GapDegrees is too large for the number of menu items.'
    }

    $popup = [System.Windows.Controls.Primitives.Popup]::new()
    $popup.AllowsTransparency = $true
    $popup.StaysOpen = $false
    $popup.PopupAnimation = [System.Windows.Controls.Primitives.PopupAnimation]::Fade
    $popup.Placement = [System.Windows.Controls.Primitives.PlacementMode]::MousePoint

    $canvas = [System.Windows.Controls.Canvas]::new()
    $canvas.Width = $Diameter
    $canvas.Height = $Diameter
    $canvas.Background = $null  # Empty corners do not have a painted background.
    $canvas.Focusable = $true
    $popup.Child = $canvas

    $center = $Diameter / 2.0
    $colors = @('#19465D', '#235872', '#19465D', '#235872')
    $hover = ConvertTo-MyPieBrush '#167D9C'
    $textBrush = ConvertTo-MyPieBrush '#F7FAFC'
    $disabledBrush = ConvertTo-MyPieBrush '#48525D'
    $strokeBrush = ConvertTo-MyPieBrush '#0E2635'
    $state = [pscustomobject] @{
        Popup = $popup
        Visual = $canvas
        Diameter = $Diameter
        OnInvoke = $OnInvoke
        CenterLabel = $null
        Items = [System.Collections.ArrayList]::new()
        Wedges = [System.Collections.ArrayList]::new()
    }

    for ($i = 0; $i -lt $Items.Count; $i++) {
        $source = $Items[$i]
        $label = [string] (Get-MyPieItemProperty -Item $source -Name 'Label' -DefaultValue "Item $($i + 1)")
        $id = [string] (Get-MyPieItemProperty -Item $source -Name 'Id' -DefaultValue $label)
        $hint = [string] (Get-MyPieItemProperty -Item $source -Name 'Hint' -DefaultValue $label)
        $enabled = [bool] (Get-MyPieItemProperty -Item $source -Name 'Enabled' -DefaultValue $true)
        $color = [string] (Get-MyPieItemProperty -Item $source -Name 'Color' -DefaultValue $colors[$i % $colors.Count])
        $item = [pscustomobject] @{
            Id = $id
            Label = $label
            Hint = $hint
            Enabled = $enabled
            Index = $i
            Source = $source
        }
        [void] $state.Items.Add($item)

        $start = $StartAngle + $i * $step + $GapDegrees / 2.0
        $sweep = $step - $GapDegrees
        $path = [System.Windows.Shapes.Path]::new()
        $path.Data = New-MyPieSectorGeometry -Center $center -InnerRadius $InnerRadius `
            -OuterRadius $radius -StartAngle $start -SweepAngle $sweep
        $normal = if ($enabled) { ConvertTo-MyPieBrush $color } else { $disabledBrush }
        $path.Fill = $normal
        $path.Stroke = $strokeBrush
        $path.StrokeThickness = 1.5
        $path.SnapsToDevicePixels = $true
        $path.Cursor = if ($enabled) { [System.Windows.Input.Cursors]::Hand } else { [System.Windows.Input.Cursors]::Arrow }
        [System.Windows.Controls.ToolTipService]::SetToolTip($path, $hint)

        # Keep per-wedge data on the shape so callbacks do not rely on transient PowerShell scopes.
        $path.Tag = @{
            State = $state
            Item = $item
            Normal = $normal
            Hover = $hover
        }
        $path.Add_MouseEnter({
            param($sender, $eventArgs)
            $ctx = $sender.Tag
            if ($ctx['Item'].Enabled) {
                $sender.Fill = $ctx['Hover']
                $ctx['State'].CenterLabel.Text = $ctx['Item'].Label
            }
        }.GetNewClosure())
        $path.Add_MouseLeave({
            param($sender, $eventArgs)
            $ctx = $sender.Tag
            $sender.Fill = $ctx['Normal']
            $ctx['State'].CenterLabel.Text = 'CLOSE'
        }.GetNewClosure())
        $path.Add_MouseLeftButtonUp({
            param($sender, $eventArgs)
            $ctx = $sender.Tag
            if (-not $ctx['Item'].Enabled) { return }
            $ctx['State'].Popup.IsOpen = $false
            $eventArgs.Handled = $true
            $handler = $ctx['State'].OnInvoke
            if ($null -ne $handler) {
                try {
                    & $handler $ctx['Item']
                }
                catch {
                    [void] [System.Windows.MessageBox]::Show(
                        "Pie-menu command failed:`n$($_.Exception.Message)",
                        'Pie menu command error')
                }
            }
        }.GetNewClosure())
        [void] $canvas.Children.Add($path)
        [void] $state.Wedges.Add($path)

        # Labels are non-hit-testable, so their underlying sector receives the mouse event.
        $mid = ($start + $sweep / 2.0) * [Math]::PI / 180.0
        $labelRadius = ($InnerRadius + $radius) / 2.0
        $labelWidth = [Math]::Min(108.0, [Math]::Max(55.0, ($radius - $InnerRadius) * 1.22))
        $text = [System.Windows.Controls.TextBlock]::new()
        $text.Text = $label
        $text.Width = $labelWidth
        $text.TextAlignment = [System.Windows.TextAlignment]::Center
        $text.TextWrapping = [System.Windows.TextWrapping]::Wrap
        $text.FontSize = if ($Items.Count -ge 9) { 10.0 } else { 12.0 }
        $text.FontWeight = [System.Windows.FontWeights]::SemiBold
        $text.Foreground = if ($enabled) { $textBrush } else { ConvertTo-MyPieBrush '#B9C2CB' }
        $text.IsHitTestVisible = $false
        [System.Windows.Controls.Canvas]::SetLeft($text, $center + $labelRadius * [Math]::Cos($mid) - $labelWidth / 2.0)
        [System.Windows.Controls.Canvas]::SetTop($text, $center + $labelRadius * [Math]::Sin($mid) - 13.0)
        [void] $canvas.Children.Add($text)
    }

    # Hub: click anywhere inside the inner circle to close without selecting a command.
    $hub = [System.Windows.Shapes.Ellipse]::new()
    $hub.Width = 2.0 * $InnerRadius - 5.0
    $hub.Height = 2.0 * $InnerRadius - 5.0
    $hub.Fill = ConvertTo-MyPieBrush '#102C3D'
    $hub.Stroke = ConvertTo-MyPieBrush '#5BD6E8'
    $hub.StrokeThickness = 2.0
    $hub.Cursor = [System.Windows.Input.Cursors]::Hand
    $hub.Tag = $state
    [System.Windows.Controls.Canvas]::SetLeft($hub, $center - $hub.Width / 2.0)
    [System.Windows.Controls.Canvas]::SetTop($hub, $center - $hub.Height / 2.0)
    $hub.Add_MouseLeftButtonUp({
        param($sender, $eventArgs)
        $sender.Tag.Popup.IsOpen = $false
        $eventArgs.Handled = $true
    }.GetNewClosure())
    [void] $canvas.Children.Add($hub)

    $hubLabel = [System.Windows.Controls.TextBlock]::new()
    $hubLabel.Text = 'CLOSE'
    $hubLabel.Width = 2.0 * $InnerRadius - 14.0
    $hubLabel.TextAlignment = [System.Windows.TextAlignment]::Center
    $hubLabel.TextWrapping = [System.Windows.TextWrapping]::Wrap
    $hubLabel.FontSize = 11.0
    $hubLabel.FontWeight = [System.Windows.FontWeights]::Bold
    $hubLabel.Foreground = $textBrush
    $hubLabel.IsHitTestVisible = $false
    [System.Windows.Controls.Canvas]::SetLeft($hubLabel, $center - $hubLabel.Width / 2.0)
    [System.Windows.Controls.Canvas]::SetTop($hubLabel, $center - 9.0)
    [void] $canvas.Children.Add($hubLabel)
    $state.CenterLabel = $hubLabel

    $canvas.Tag = $state
    $canvas.Add_PreviewKeyDown({
        param($sender, $eventArgs)
        if ($eventArgs.Key -eq [System.Windows.Input.Key]::Escape) {
            $sender.Tag.Popup.IsOpen = $false
            $eventArgs.Handled = $true
        }
    }.GetNewClosure())

    return $state
}

function Show-MyPieMenu {
    <#
    .SYNOPSIS
        Opens a pie menu centered approximately on the mouse position.
    .PARAMETER PlacementTarget
        Optional UIElement to associate with the Popup (normally the parent window or canvas).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)] [psobject] $Menu,
        [System.Windows.UIElement] $PlacementTarget
    )
    $popup = $Menu.Popup
    if ($null -eq $popup) { throw 'Invalid menu object: missing Popup.' }
    $popup.IsOpen = $false
    if ($PSBoundParameters.ContainsKey('PlacementTarget')) {
        $popup.PlacementTarget = $PlacementTarget
    }
    $popup.Placement = [System.Windows.Controls.Primitives.PlacementMode]::MousePoint
    # Popup positions use WPF device-independent units; WPF adjusts near screen boundaries.
    $popup.HorizontalOffset = -([double] $Menu.Diameter / 2.0)
    $popup.VerticalOffset = -([double] $Menu.Diameter / 2.0)
    $Menu.CenterLabel.Text = 'CLOSE'
    $popup.IsOpen = $true
    [void] $Menu.Visual.Focus()
}

function Hide-MyPieMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)] [psobject] $Menu)
    if ($null -ne $Menu.Popup) { $Menu.Popup.IsOpen = $false }
}

Export-ModuleMember -Function New-MyPieMenu, Show-MyPieMenu, Hide-MyPieMenu
