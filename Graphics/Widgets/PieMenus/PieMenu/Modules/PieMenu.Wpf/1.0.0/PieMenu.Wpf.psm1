#requires -Version 5.1
<#
    PieMenu.Wpf
    WPF renderer for PieMenu.Core. Draws the model as pie levels on one surface hosted in a Popup
    (transient, light dismiss) or a small borderless window (pinned or torn off). Every mouse and
    key event is turned into Invoke-PiePointer / Invoke-PieKey calls with plain coordinates; those
    use the Core hit test and session, so the pie and the standard ContextMenu renderer return the
    same PieMenuResult objects.

    Rules for this file (see EXTENDING.md):
      - Windows PowerShell 5.1 syntax, ASCII only (glyphs come from code points).
      - No PowerShell classes, no 'using namespace' (Standalone code generation embeds this source).
      - Event handlers find their menu through $sender.Tag and never use GetNewClosure(), so they
        keep running in this module's scope and can call its private functions.
#>
Set-StrictMode -Version 2.0
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$Script:Registered   = @{}      # target element -> menu (Register-PieMenu)
$Script:BrushCache   = @{}
$Script:MeasureFace  = $null    # typeface used by $Script:MeasureText during layout
$Script:MeasureText  = {
    param([string]$Text, [double]$FontSize)
    if (-not $Script:MeasureFace) { return $Text.Length * $FontSize * 0.56 + 4 }
    $ft = [System.Windows.Media.FormattedText]::new($Text, [System.Globalization.CultureInfo]::CurrentUICulture,
        [System.Windows.FlowDirection]::LeftToRight, $Script:MeasureFace, $FontSize, [System.Windows.Media.Brushes]::Black, 1.0)
    return $ft.WidthIncludingTrailingWhitespace + 4
}
$Script:Glyph = @{
    Check = [string][char]0x2713; Dot = [string][char]0x25CF; Chevron = [string][char]0x25B8
    Pin = [char]::ConvertFromUtf32(0x1F4CC); Move = [string][char]0x2725; Back = [string][char]0x2190
}

function Get-PieMenuWpfVersion {
    <# .SYNOPSIS Version of the loaded PieMenu.Wpf ('0.0' when embedded in a standalone script). #>
    $m = $ExecutionContext.SessionState.Module
    if ($m -and $m.Version -and $m.Version.Major -gt 0) { return $m.Version.ToString() }
    return '0.0'
}

function Assert-PieSta {
    if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
        throw 'PieMenu.Wpf needs an STA thread. Start PowerShell with -STA (the default for powershell.exe 5.1 and pwsh 7).'
    }
}

# ---- Colors and brushes ---------------------------------------------------------------------------

function ConvertTo-PieWpfColor {
    <# .SYNOPSIS '#hex', a color name or 'SystemColors.<Name>' to a System.Windows.Media.Color. #>
    param([Parameter(Mandatory)][string]$Color)
    if ($Color -match '^SystemColors\.([A-Za-z]+)$') {
        $prop = [System.Windows.SystemColors].GetProperty($Matches[1] + 'Color')
        if (-not $prop) { throw "Unknown system color '$Color'." }
        return [System.Windows.Media.Color]$prop.GetValue($null, $null)
    }
    return [System.Windows.Media.Color][System.Windows.Media.ColorConverter]::ConvertFromString($Color)
}

function ConvertTo-PieHexColor {
    <# .SYNOPSIS Any color text to '#AARRGGBB' (resolves names and system colors) so Core color math can use it. #>
    param([Parameter(Mandatory)][string]$Color)
    if (ConvertFrom-PieColor $Color) { return $Color }
    $c = ConvertTo-PieWpfColor $Color
    return ('#{0:X2}{1:X2}{2:X2}{3:X2}' -f $c.A, $c.R, $c.G, $c.B)
}

function ConvertTo-PieBrush {
    <# .SYNOPSIS A frozen SolidColorBrush for color text (cached). #>
    param([Parameter(Mandatory)][string]$Color)
    if ($Script:BrushCache.ContainsKey($Color)) { return $Script:BrushCache[$Color] }
    $b = New-Object System.Windows.Media.SolidColorBrush (ConvertTo-PieWpfColor $Color)
    $b.Freeze()
    $Script:BrushCache[$Color] = $b
    return $b
}

function Resolve-PieColorSetting {
    # A color setting that may be 'Auto' (derived from the wedge's own color).
    param([hashtable]$Settings, [string]$Key, [string]$BaseHex, [string]$Role)
    $v = [string]$Settings[$Key]
    if ($v -ne 'Auto') { return $v }
    $accent = ConvertTo-PieHexColor ([string]$Settings.AccentColor)
    if ($Role -eq 'HoverText') { return Get-PieAutoColor -Role Text -Base (Get-PieAutoColor -Role Hover -Base $BaseHex) }
    return Get-PieAutoColor -Role $Role -Base $BaseHex -Accent $accent
}

function New-PieFillBrush {
    # Solid, radial or linear brush made from one base color, in level-canvas coordinates.
    param([hashtable]$Settings, [string]$Color, $Layout)
    $mode = [string]$Settings.GradientMode
    $k = [double]$Settings.GradientStrength
    if ($mode -eq 'None' -or $k -le 0 -or -not (ConvertFrom-PieColor (ConvertTo-PieHexColor $Color))) { return ConvertTo-PieBrush $Color }
    $hex = ConvertTo-PieHexColor $Color
    $light = ConvertTo-PieWpfColor (Get-PieColorBlend $hex '#FFFFFF' ($k * 0.9))
    $base = ConvertTo-PieWpfColor $hex
    $dark = ConvertTo-PieWpfColor (Get-PieColorBlend $hex '#000000' ($k * 0.6))
    $cx = [double]$Layout.CenterX; $cy = [double]$Layout.CenterY
    $r = [Math]::Max(1.0, [double]$Layout.OuterRadius)
    if ($mode -eq 'Radial') {
        $b = New-Object System.Windows.Media.RadialGradientBrush
        $b.MappingMode = [System.Windows.Media.BrushMappingMode]::Absolute
        $b.Center = [System.Windows.Point]::new($cx, $cy)
        $b.GradientOrigin = $b.Center
        $b.RadiusX = $r; $b.RadiusY = $r
        $hubFrac = [Math]::Min(0.95, [double]$Layout.HubRadius / $r)
        [void]$b.GradientStops.Add([System.Windows.Media.GradientStop]::new($light, $hubFrac))
        [void]$b.GradientStops.Add([System.Windows.Media.GradientStop]::new($base, ($hubFrac + 1) / 2))
        [void]$b.GradientStops.Add([System.Windows.Media.GradientStop]::new($dark, 1.0))
    }
    else {
        $b = New-Object System.Windows.Media.LinearGradientBrush
        $b.MappingMode = [System.Windows.Media.BrushMappingMode]::Absolute
        $b.StartPoint = [System.Windows.Point]::new($cx - $r, $cy - $r)
        $b.EndPoint = [System.Windows.Point]::new($cx + $r, $cy + $r)
        [void]$b.GradientStops.Add([System.Windows.Media.GradientStop]::new($light, 0.0))
        [void]$b.GradientStops.Add([System.Windows.Media.GradientStop]::new($base, 0.5))
        [void]$b.GradientStops.Add([System.Windows.Media.GradientStop]::new($dark, 1.0))
    }
    $b.Freeze()
    return $b
}

function Get-PieWedgeBaseColor {
    # Item color, else palette color by ColorIndex, else the theme's alternating wedge colors.
    param([hashtable]$Settings, $Wedge)
    $item = $Wedge.Item
    if ($item.Color) { return [string]$item.Color }
    $pal = @($Settings.PaletteColors)
    if ($pal.Count -gt 0 -and $Wedge.ColorIndex -ge 0) { return [string]$pal[$Wedge.ColorIndex % $pal.Count] }
    if ((($Wedge.Index + $Wedge.Ring) % 2) -eq 0) { return [string]$Settings.WedgeFill }
    return [string]$Settings.WedgeFillAlt
}

# ---- Geometry -------------------------------------------------------------------------------------

function New-PieSectorGeometry {
    <# .SYNOPSIS Annular sector (angles in degrees, clockwise on screen); a full circle becomes a ring. #>
    param([double]$CenterX, [double]$CenterY, [double]$InnerRadius, [double]$OuterRadius, [double]$StartAngle, [double]$SweepAngle)
    $c = [System.Windows.Point]::new($CenterX, $CenterY)
    if ($SweepAngle -ge 359.99) {
        $outer = New-Object System.Windows.Media.EllipseGeometry ($c, $OuterRadius, $OuterRadius)
        $inner = New-Object System.Windows.Media.EllipseGeometry ($c, $InnerRadius, $InnerRadius)
        $g = New-Object System.Windows.Media.CombinedGeometry ([System.Windows.Media.GeometryCombineMode]::Exclude, $outer, $inner)
        $g.Freeze()
        return $g
    }
    $a0 = $StartAngle * [Math]::PI / 180.0
    $a1 = ($StartAngle + $SweepAngle) * [Math]::PI / 180.0
    $p = {
        param([double]$r, [double]$a)
        [System.Windows.Point]::new($CenterX + $r * [Math]::Cos($a), $CenterY + $r * [Math]::Sin($a))
    }
    $large = ($SweepAngle -gt 180.0)
    $fig = New-Object System.Windows.Media.PathFigure
    $fig.StartPoint = & $p $OuterRadius $a0
    $fig.IsClosed = $true
    $fig.IsFilled = $true
    [void]$fig.Segments.Add([System.Windows.Media.ArcSegment]::new((& $p $OuterRadius $a1), [System.Windows.Size]::new($OuterRadius, $OuterRadius),
        0.0, $large, [System.Windows.Media.SweepDirection]::Clockwise, $true))
    [void]$fig.Segments.Add([System.Windows.Media.LineSegment]::new((& $p $InnerRadius $a1), $true))
    [void]$fig.Segments.Add([System.Windows.Media.ArcSegment]::new((& $p $InnerRadius $a0), [System.Windows.Size]::new($InnerRadius, $InnerRadius),
        0.0, $large, [System.Windows.Media.SweepDirection]::Counterclockwise, $true))
    $g = New-Object System.Windows.Media.PathGeometry
    [void]$g.Figures.Add($fig)
    $g.Freeze()
    return $g
}

function New-PieArcGeometry {
    # Open arc along a circle (the hover-delay cue).
    param([double]$CenterX, [double]$CenterY, [double]$Radius, [double]$StartAngle, [double]$SweepAngle)
    $sweep = [Math]::Max(0.1, [Math]::Min(359.9, $SweepAngle))
    $a0 = $StartAngle * [Math]::PI / 180.0
    $a1 = ($StartAngle + $sweep) * [Math]::PI / 180.0
    $fig = New-Object System.Windows.Media.PathFigure
    $fig.StartPoint = [System.Windows.Point]::new($CenterX + $Radius * [Math]::Cos($a0), $CenterY + $Radius * [Math]::Sin($a0))
    $fig.IsClosed = $false
    $fig.IsFilled = $false
    [void]$fig.Segments.Add([System.Windows.Media.ArcSegment]::new(
        [System.Windows.Point]::new($CenterX + $Radius * [Math]::Cos($a1), $CenterY + $Radius * [Math]::Sin($a1)),
        [System.Windows.Size]::new($Radius, $Radius), 0.0, ($sweep -gt 180), [System.Windows.Media.SweepDirection]::Clockwise, $true))
    $g = New-Object System.Windows.Media.PathGeometry
    [void]$g.Figures.Add($fig)
    $g.Freeze()
    return $g
}

# ---- Text helpers ---------------------------------------------------------------------------------

function Get-PieFontWeight {
    param([string]$Name)
    switch ($Name) {
        'Medium' { return [System.Windows.FontWeights]::Medium }
        'SemiBold' { return [System.Windows.FontWeights]::SemiBold }
        'Bold' { return [System.Windows.FontWeights]::Bold }
        default { return [System.Windows.FontWeights]::Normal }
    }
}

function New-PieTextBlock {
    param([string]$Text, [string]$Font, [double]$Size, $Weight, $Brush, [double]$MaxWidth = 0, [switch]$Wrap)
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text
    $t.FontFamily = New-Object System.Windows.Media.FontFamily $Font
    $t.FontSize = $Size
    if ($Weight) { $t.FontWeight = $Weight }
    $t.Foreground = $Brush
    $t.TextAlignment = [System.Windows.TextAlignment]::Center
    $t.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
    if ($MaxWidth -gt 0) { $t.MaxWidth = $MaxWidth }
    if ($Wrap) { $t.TextWrapping = [System.Windows.TextWrapping]::Wrap }
    $t.TextTrimming = [System.Windows.TextTrimming]::CharacterEllipsis
    $t.IsHitTestVisible = $false
    return $t
}

function Set-PieCenteredAt {
    # Measures an element and places its center at (X, Y) on its canvas.
    param($Element, [double]$X, [double]$Y)
    $Element.Measure([System.Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
    $sz = $Element.DesiredSize
    [System.Windows.Controls.Canvas]::SetLeft($Element, $X - $sz.Width / 2)
    [System.Windows.Controls.Canvas]::SetTop($Element, $Y - $sz.Height / 2)
}

function Get-PieItemText {
    # Label text with a check mark (Toggle) or dot (Radio) when checked, or a check when multi-selected.
    param($Menu, $Item)
    $label = [string]$Item.Label
    if (-not (ConvertTo-PieBool $Menu.Settings.ShowCheckMarks) -or -not $Menu.Session) { return $label }
    if (($Item.Kind -eq 'Toggle' -or $Item.Kind -eq 'Radio') -and (Test-PieItemChecked -Session $Menu.Session -Node $Item)) {
        if ($Item.Kind -eq 'Toggle') { return "$($Script:Glyph.Check) $label" }
        return "$($Script:Glyph.Dot) $label"
    }
    if (Test-PieItemSelected -Session $Menu.Session -Node $Item) { return "$($Script:Glyph.Check) $label" }
    return $label
}

# ---- One pie level ---------------------------------------------------------------------------------

function New-PieLevelVisual {
    <#
        Builds the visuals of one pie level from its Core layout: hit disc, backdrop, wedges with icon
        and label, chevrons, floating labels, hub, hub controls (root only) and the hover-delay cue.
        Spec: Key, ParentPath, ExpandedPath, ExpandedAngle, ExpandedSweep, Diameter, CenterX, CenterY, IsRoot.
    #>
    param($Menu, $Spec)
    $s = $Menu.Settings
    $Script:MeasureFace = New-Object System.Windows.Media.Typeface ((New-Object System.Windows.Media.FontFamily ([string]$s.FontFamily)),
        [System.Windows.FontStyles]::Normal, (Get-PieFontWeight ([string]$s.FontWeight)), [System.Windows.FontStretches]::Normal)
    $layout = Get-PieLayout -Model $Menu.Model -Settings $s -ParentPath $Spec.ParentPath -Diameter $Spec.Diameter `
        -ExpandedPath $Spec.ExpandedPath -ExpandedAngle $Spec.ExpandedAngle -ExpandedSweep $Spec.ExpandedSweep -MeasureText $Script:MeasureText
    $cx = [double]$layout.CenterX
    $cy = [double]$layout.CenterY
    $canvas = New-Object System.Windows.Controls.Canvas
    $canvas.Width = $layout.Width
    $canvas.Height = $layout.Height
    $canvas.Background = $null
    $canvas.SnapsToDevicePixels = $true
    $outerMost = [double]$layout.OuterRadius
    foreach ($r in $layout.Rings) { if ($r.Outer -gt $outerMost) { $outerMost = [double]$r.Outer } }

    $addCircle = {
        param([double]$Radius, $Fill, $Stroke, [double]$Thickness, [bool]$HitTest)
        $e = New-Object System.Windows.Shapes.Ellipse
        $e.Width = 2 * $Radius; $e.Height = 2 * $Radius
        $e.Fill = $Fill; $e.Stroke = $Stroke; $e.StrokeThickness = $Thickness
        $e.IsHitTestVisible = $HitTest
        [System.Windows.Controls.Canvas]::SetLeft($e, $cx - $Radius)
        [System.Windows.Controls.Canvas]::SetTop($e, $cy - $Radius)
        [void]$canvas.Children.Add($e)
        $e
    }
    # Transparent disc: catches the wheel, right-drag and clicks in the gaps; outside it a click dismisses.
    [void](& $addCircle ($outerMost + 18) ([System.Windows.Media.Brushes]::Transparent) $null 0 $true)
    $backdrop = ConvertTo-PieWpfColor ([string]$s.BackdropFill)
    if ($backdrop.A -gt 0) { [void](& $addCircle ($outerMost + 4) (ConvertTo-PieBrush ([string]$s.BackdropFill)) $null 0 $false) }
    $strokeBrush = ConvertTo-PieBrush ([string]$s.WedgeStroke)
    $thick = [double]$s.BorderThickness
    if (ConvertTo-PieBool $s.BorderDouble) { [void](& $addCircle ([double]$layout.OuterRadius + 4) $null $strokeBrush ([Math]::Max(1, $thick)) $false) }
    $dash = $null
    if ([string]$s.BorderDash) {
        $dash = New-Object System.Windows.Media.DoubleCollection
        foreach ($v in ([string]$s.BorderDash -split '[\s,]+')) { if ($v) { [void]$dash.Add([double]$v) } }
    }

    $weight = Get-PieFontWeight ([string]$s.FontWeight)
    $mode = [string]$s.DisplayMode
    $wedges = [ordered]@{}
    foreach ($w in $layout.Wedges) {
        $item = $w.Item
        $baseText = Get-PieWedgeBaseColor -Settings $s -Wedge $w
        $baseHex = ConvertTo-PieHexColor $baseText
        $hoverText = Resolve-PieColorSetting -Settings $s -Key 'HoverFill' -BaseHex $baseHex -Role 'Hover'
        $selText = Resolve-PieColorSetting -Settings $s -Key 'SelectedFill' -BaseHex $baseHex -Role 'Selected'
        $fgText = Resolve-PieColorSetting -Settings $s -Key 'TextColor' -BaseHex $baseHex -Role 'Text'
        $fgHoverText = Resolve-PieColorSetting -Settings $s -Key 'HoverText' -BaseHex $baseHex -Role 'HoverText'
        $brushes = @{
            Normal = New-PieFillBrush -Settings $s -Color $baseText -Layout $layout
            Hover = New-PieFillBrush -Settings $s -Color $hoverText -Layout $layout
            Selected = New-PieFillBrush -Settings $s -Color $selText -Layout $layout
            Disabled = ConvertTo-PieBrush ([string]$s.DisabledFill)
            Text = ConvertTo-PieBrush $fgText
            HoverText = ConvertTo-PieBrush $fgHoverText
            SelectedText = ConvertTo-PieBrush (Resolve-PieColorSetting -Settings $s -Key 'TextColor' -BaseHex (ConvertTo-PieHexColor $selText) -Role 'Text')
            DisabledText = ConvertTo-PieBrush ([string]$s.DisabledText)
        }
        $shift = New-Object System.Windows.Media.TranslateTransform
        $shape = New-Object System.Windows.Shapes.Path
        $shape.Data = New-PieSectorGeometry -CenterX $cx -CenterY $cy -InnerRadius $w.Inner -OuterRadius $w.Outer -StartAngle $w.DrawStart -SweepAngle $w.DrawSweep
        $shape.Fill = $brushes.Normal
        if ($thick -gt 0) { $shape.Stroke = $strokeBrush; $shape.StrokeThickness = $thick }
        if ($dash) { $shape.StrokeDashArray = $dash }
        $shape.RenderTransform = $shift
        $shape.Tag = $w.Path
        if ($item.Enabled) { $shape.Cursor = [System.Windows.Input.Cursors]::Hand }
        $tip = [string]$item.Label
        if ($item.Hint) { $tip += "`n" + [string]$item.Hint }
        if ($item.Shortcut) { $tip += "  ($($item.Shortcut))" }
        if (ConvertTo-PieBool $s.ShowTooltips) { [System.Windows.Controls.ToolTipService]::SetToolTip($shape, $tip) }
        [System.Windows.Automation.AutomationProperties]::SetName($shape, [string]$item.Label)
        [System.Windows.Automation.AutomationProperties]::SetHelpText($shape, [string]$item.Hint)
        [void]$canvas.Children.Add($shape)

        # Icon and label, stacked and centered on the label anchor.
        $panel = New-Object System.Windows.Controls.StackPanel
        $panel.IsHitTestVisible = $false
        $panel.RenderTransform = $shift
        $iconText = ConvertTo-PieIconText ([string]$item.Icon)
        $iconBlock = $null
        $labelBlock = $null
        if ($iconText -and $mode -ne 'Text') {
            $font = [string]$s.IconFont
            if ($item.IconFont) { $font = [string]$item.IconFont }
            $iconBlock = New-PieTextBlock -Text $iconText -Font $font -Size ([double]$s.IconSize) -Brush $brushes.Text
            [void]$panel.Children.Add($iconBlock)
        }
        $showLabel = (-not $w.Floating) -and ($mode -ne 'Icon' -or -not $iconText)
        if ($showLabel) {
            $labelBlock = New-PieTextBlock -Text ([string]$item.Label) -Font ([string]$s.FontFamily) -Size ([double]$layout.FontSize) -Weight $weight `
                -Brush $brushes.Text -MaxWidth ([Math]::Max(24, [double]$w.BoxWidth)) -Wrap
            [void]$panel.Children.Add($labelBlock)
        }
        [void]$canvas.Children.Add($panel)
        Set-PieCenteredAt $panel $w.LabelX $w.LabelY

        $chevron = $null
        if ($item.Kind -eq 'Submenu' -and (ConvertTo-PieBool $s.ShowChevrons)) {
            $chevron = New-PieTextBlock -Text $Script:Glyph.Chevron -Font 'Segoe UI Symbol' -Size 10 -Brush $brushes.Text
            $rad = $w.Mid * [Math]::PI / 180
            $rr = [double]$w.Outer - 8
            $tg = New-Object System.Windows.Media.TransformGroup
            [void]$tg.Children.Add((New-Object System.Windows.Media.RotateTransform ([double]$w.Mid)))
            [void]$tg.Children.Add($shift)
            $chevron.RenderTransformOrigin = [System.Windows.Point]::new(0.5, 0.5)
            $chevron.RenderTransform = $tg
            [void]$canvas.Children.Add($chevron)
            Set-PieCenteredAt $chevron ($cx + $rr * [Math]::Cos($rad)) ($cy + $rr * [Math]::Sin($rad))
        }

        $float = $null
        if ($w.Floating) {
            $line = New-Object System.Windows.Shapes.Line
            $line.X1 = $w.LeadX1; $line.Y1 = $w.LeadY1; $line.X2 = $w.LeadX2; $line.Y2 = $w.LeadY2
            $line.Stroke = ConvertTo-PieBrush ([string]$s.HubStroke)
            $line.StrokeThickness = 1
            $line.IsHitTestVisible = $false
            [void]$canvas.Children.Add($line)
            $float = New-Object System.Windows.Controls.Border
            $float.Background = ConvertTo-PieBrush ([string]$s.HubFill)
            $float.BorderBrush = ConvertTo-PieBrush ([string]$s.HubStroke)
            $float.BorderThickness = [System.Windows.Thickness]::new(1)
            $float.CornerRadius = [System.Windows.CornerRadius]::new(3)
            $float.Padding = [System.Windows.Thickness]::new(4, 1, 4, 1)
            $float.IsHitTestVisible = $false
            $labelBlock = New-PieTextBlock -Text ([string]$item.Label) -Font ([string]$s.FontFamily) -Size ([double]$layout.FontSize) -Weight $weight -Brush (ConvertTo-PieBrush ([string]$s.HubText))
            $float.Child = $labelBlock
            [void]$canvas.Children.Add($float)
            $float.Measure([System.Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
            $fw = $float.DesiredSize.Width; $fh = $float.DesiredSize.Height
            switch ($w.FloatAlign) {
                'Left'  { $fx = $w.FloatX; $fy = $w.FloatY - $fh / 2 }
                'Right' { $fx = $w.FloatX - $fw; $fy = $w.FloatY - $fh / 2 }
                default { $fx = $w.FloatX - $fw / 2; if ([Math]::Sin($w.Mid * [Math]::PI / 180) -lt 0) { $fy = $w.FloatY - $fh } else { $fy = $w.FloatY } }
            }
            [System.Windows.Controls.Canvas]::SetLeft($float, $fx)
            [System.Windows.Controls.Canvas]::SetTop($float, $fy)
        }
        $wedges[$w.Path] = @{
            Wedge = $w; Item = $item; Shape = $shape; Panel = $panel; Icon = $iconBlock; Label = $labelBlock; Chevron = $chevron
            Float = $float; Shift = $shift; Brushes = $brushes; Text = ''
        }
    }

    # Hub with label and hint.
    $hubR = [double]$layout.HubRadius
    $hub = & $addCircle ($hubR - 2) (ConvertTo-PieBrush ([string]$s.HubFill)) (ConvertTo-PieBrush ([string]$s.HubStroke)) ([double]$s.HubStrokeThickness) $true
    $hub.Cursor = [System.Windows.Input.Cursors]::Hand
    [System.Windows.Automation.AutomationProperties]::SetName($hub, 'Hub')
    $hubPanel = New-Object System.Windows.Controls.StackPanel
    $hubPanel.IsHitTestVisible = $false
    $hubPanel.Width = [Math]::Max(30, $hubR * 1.6)
    $hubBrush = ConvertTo-PieBrush ([string]$s.HubText)
    $hubLabel = New-PieTextBlock -Text 'Close' -Font ([string]$s.FontFamily) -Size ([Math]::Max(9, [double]$s.FontSize - 1)) `
        -Weight ([System.Windows.FontWeights]::Bold) -Brush $hubBrush -MaxWidth ([Math]::Max(30, $hubR * 1.6)) -Wrap
    $hubHint = New-PieTextBlock -Text '' -Font ([string]$s.FontFamily) -Size ([Math]::Max(8, [double]$s.FontSize - 3)) -Brush $hubBrush -MaxWidth ([Math]::Max(30, $hubR * 1.6)) -Wrap
    $hubHint.Opacity = 0.8
    $hubHint.MaxHeight = $hubR * 0.8
    [void]$hubPanel.Children.Add($hubLabel)
    [void]$hubPanel.Children.Add($hubHint)
    [void]$canvas.Children.Add($hubPanel)

    # Hub controls on the root level: pin (upper right) and move handle (upper left).
    $controls = @{}
    if ($Spec.IsRoot -and $hubR -ge 30) {
        $ctl = @()
        if (ConvertTo-PieBool $s.ShowPin) { $ctl += , @('Pin', -45.0, $Script:Glyph.Pin, 'Pin: keep this menu open') }
        if (ConvertTo-PieBool $s.ShowMoveHandle) { $ctl += , @('Move', -135.0, $Script:Glyph.Move, 'Drag to move; drag far to tear off') }
        foreach ($c in $ctl) {
            $rad = $c[1] * [Math]::PI / 180
            $x = $cx + ($hubR - 13) * [Math]::Cos($rad)
            $y = $cy + ($hubR - 13) * [Math]::Sin($rad)
            $t = New-PieTextBlock -Text $c[2] -Font ([string]$s.IconFont) -Size 11 -Brush $hubBrush
            $t.ToolTip = $c[3]
            $t.Opacity = 0.75
            [void]$canvas.Children.Add($t)
            Set-PieCenteredAt $t $x $y
            $controls[$c[0]] = @{ Element = $t; X = $x; Y = $y }
        }
    }

    # Hover-delay cue: an arc along the outer edge of the wedge, grown by the cue timer.
    $cue = New-Object System.Windows.Shapes.Path
    $cue.Stroke = ConvertTo-PieBrush ([string]$s.AccentColor)
    $cue.StrokeThickness = 4
    $cue.StrokeStartLineCap = [System.Windows.Media.PenLineCap]::Round
    $cue.StrokeEndLineCap = [System.Windows.Media.PenLineCap]::Round
    $cue.IsHitTestVisible = $false
    $cue.Visibility = [System.Windows.Visibility]::Collapsed
    [void]$canvas.Children.Add($cue)

    if ([double]$s.GlowRadius -gt 0) {
        $fx = New-Object System.Windows.Media.Effects.DropShadowEffect
        $fx.ShadowDepth = 0
        $fx.BlurRadius = 2 * [double]$s.GlowRadius
        $fx.Color = ConvertTo-PieWpfColor ([string]$s.GlowColor)
        $fx.Opacity = 0.85
        $canvas.Effect = $fx
    }
    $level = [ordered]@{
        Spec = $Spec; Key = [string]$Spec.Key; Layout = $layout; Canvas = $canvas; Wedges = $wedges
        Hub = $hub; HubPanel = $hubPanel; HubLabel = $hubLabel; HubHint = $hubHint; HubBrush = (ConvertTo-PieBrush ([string]$s.HubFill))
        Controls = $controls; Cue = $cue; Left = 0.0; Top = 0.0; Locked = $false; Dimmed = $false; InnerLocked = $false
        Signature = (Get-PieSpecSignature $Menu $Spec)
    }
    $canvas.Tag = $level
    return $level
}

function Get-PieSpecSignature {
    param($Menu, $Spec)
    return ('{0}|{1}|{2}|{3:F1}|{4:F2}|{5:F2}|{6}' -f $Spec.ParentPath, $Spec.ExpandedPath, $Spec.IsRoot, [double]$Spec.Diameter, [double]$Spec.CenterX, [double]$Spec.CenterY, $Menu.SettingsVersion)
}

function Update-PieLevelStyle {
    # Applies hover, checked, selected, disabled and locked looks, explode offsets and the hub text.
    param($Menu, $Level, [bool]$IsTop)
    $s = $Menu.Settings
    $ses = $Menu.Session
    $explode = [string]$s.Explode
    $reduce = ConvertTo-PieBool $s.ReduceMotion
    $wedgeOp = [double]$s.WedgeOpacity
    $hoverOp = [double]$s.HoverOpacity
    $selOp = [double]$s.SelectionOpacity
    $dimOp = [double]$s.DimOpacity
    $hoverPath = ''
    if ($Menu.HoverLevel -eq $Level) { $hoverPath = [string]$Menu.HoverPath }
    $childRing = -1
    foreach ($r in $Level.Layout.Rings) { if ($r.IsChildRing) { $childRing = [int]$r.Index } }
    foreach ($wv in $Level.Wedges.Values) {
        $item = $wv.Item
        $w = $wv.Wedge
        $checked = $false
        $selected = $false
        if ($ses) {
            $checked = ($item.Kind -eq 'Toggle' -or $item.Kind -eq 'Radio') -and (Test-PieItemChecked -Session $ses -Node $item)
            $selected = Test-PieItemSelected -Session $ses -Node $item
        }
        $hovered = ($hoverPath -and $hoverPath -eq [string]$item.Path)
        $b = $wv.Brushes
        if (-not $item.Enabled) { $fill = $b.Disabled; $fg = $b.DisabledText; $op = $wedgeOp }
        elseif ($hovered) { $fill = $b.Hover; $fg = $b.HoverText; $op = $hoverOp }
        elseif ($checked -or $selected) { $fill = $b.Selected; $fg = $b.SelectedText; $op = $selOp }
        else { $fill = $b.Normal; $fg = $b.Text; $op = $wedgeOp }
        # Ring cascade: the inner rings are the frozen parent while the child arc is open.
        if ($Level.InnerLocked -and $childRing -ge 0 -and $w.Ring -lt $childRing -and (ConvertTo-PieBool $s.DimParent)) { $op = $op * $dimOp }
        $wv.Shape.Fill = $fill
        $wv.Shape.Opacity = $op
        $wv.Panel.Opacity = [Math]::Max($op, 0.6)
        if ($wv.Icon) { $wv.Icon.Foreground = $fg }
        if ($wv.Label -and -not $wv.Float) { $wv.Label.Foreground = $fg }
        if ($wv.Chevron) { $wv.Chevron.Foreground = $fg }
        $text = Get-PieItemText -Menu $Menu -Item $item
        if ($wv.Label -and $wv.Text -ne $text) {
            $wv.Label.Text = $text
            $wv.Text = $text
            if (-not $wv.Float) { Set-PieCenteredAt $wv.Panel $w.LabelX $w.LabelY }
        }
        $out = $false
        if ($explode -eq 'All') { $out = $true }
        elseif ($explode -eq 'Hover' -and $hovered -and -not $reduce) { $out = $true }
        elseif ($explode -eq 'Selected' -and ($checked -or $selected)) { $out = $true }
        if ($out) { $wv.Shift.X = $w.ExplodeX; $wv.Shift.Y = $w.ExplodeY } else { $wv.Shift.X = 0; $wv.Shift.Y = 0 }
    }
    # Whole-level lock and dim (Offset cascades): the parent pie is frozen and faded.
    if ($Level.Dimmed) { $Level.Canvas.Opacity = $dimOp } else { $Level.Canvas.Opacity = 1.0 }
    foreach ($wv in $Level.Wedges.Values) { $wv.Shape.IsHitTestVisible = -not $Level.Locked }

    # Hub text.
    $label = 'Close'
    $hint = ''
    $hubFill = $Level.HubBrush
    $hoverItem = $null
    if ($hoverPath -and $Level.Wedges.Contains($hoverPath)) { $hoverItem = $Level.Wedges[$hoverPath].Item }
    if ($ses -and $ses.ValueMode -and $IsTop) {
        $v = $ses.Value
        $label = 'Value'
        if ($v) {
            if ($v.Contains('Color') -and $v.Color) { $label = [string]$v.Color; $hubFill = ConvertTo-PieBrush ([string]$v.Color) }
            elseif ($v.Contains('Column')) { $label = 'Col {0}  Row {1}' -f $v.Column, $v.Row }
            else { $label = 'X {0:N2}  Y {1:N2}' -f $v.X, $v.Y }
            $hint = 'Release to pick'
        }
    }
    elseif ($hoverItem -and (ConvertTo-PieBool $s.ShowHubLabel)) {
        $label = [string]$hoverItem.Label
        $hint = [string]$hoverItem.Hint
        if (-not $hoverItem.Enabled) { $hint = 'Unavailable' }
    }
    elseif (-not $IsTop) { $label = 'Back' }
    elseif ($ses -and [string]$s.SelectionMode -eq 'Multiple') { $label = 'Done ({0})' -f $ses.Selected.Count; $hint = 'Click to finish' }
    elseif ($ses -and $ses.Stack.Count -gt 1) {
        $label = "$($Script:Glyph.Back) Back"
        $hint = [string]$ses.Stack[$ses.Stack.Count - 1].Path
    }
    $Level.Hub.Fill = $hubFill
    if ($Level.HubLabel.Text -ne $label -or $Level.HubHint.Text -ne $hint) {
        $Level.HubLabel.Text = $label
        $Level.HubHint.Text = $hint
        if ($hint) { $Level.HubHint.Visibility = [System.Windows.Visibility]::Visible } else { $Level.HubHint.Visibility = [System.Windows.Visibility]::Collapsed }
    }
    Set-PieCenteredAt $Level.HubPanel $Level.Layout.CenterX $Level.Layout.CenterY
    if ($Level.Controls.Contains('Pin')) {
        $pin = $Level.Controls.Pin.Element
        if ($Menu.Pinned) { $pin.Opacity = 1.0; $pin.Foreground = ConvertTo-PieBrush ([string]$s.AccentColor) } else { $pin.Opacity = 0.75; $pin.Foreground = ConvertTo-PieBrush ([string]$s.HubText) }
    }
}

function Update-PieMenuStyles {
    param($Menu)
    $n = $Menu.Levels.Count
    for ($i = 0; $i -lt $n; $i++) { Update-PieLevelStyle -Menu $Menu -Level $Menu.Levels[$i] -IsTop ($i -eq $n - 1) }
}

# ---- Levels from the session stack (cascades) ------------------------------------------------------

function Find-PieLayoutWedge {
    param($Layout, [string]$Path)
    foreach ($w in $Layout.Wedges) { if ($w.Path -eq $Path) { return $w } }
    return $null
}

function Update-PieMenuVisual {
    <#
        Rebuilds the visible levels from the session stack. Replace swaps the content of the current
        pie, Ring adds an outer arc to it, Offset opens a new pie placed by Get-PieCascadePlacement.
        Unchanged levels are reused. Parents are locked and dimmed per LockParent / DimParent.
    #>
    param($Menu)
    $s = $Menu.Settings
    $stack = @()
    if ($Menu.Session) { $stack = @($Menu.Session.Stack) }
    if ($stack.Count -eq 0) { $stack = @([ordered]@{ Path = ''; Node = $null }) }
    $mode = [string]$s.CascadeMode
    $hier = ([string]$s.RingMode -eq 'Hierarchical')
    $old = @{}
    foreach ($lv in $Menu.Levels) { $old[$lv.Signature] = $lv }
    $new = New-Object System.Collections.ArrayList
    $spec = [ordered]@{ Key = ''; ParentPath = ''; ExpandedPath = ''; ExpandedAngle = [double]::NaN; ExpandedSweep = 0.0
                        Diameter = [double]$Menu.Diameter; CenterX = 0.0; CenterY = 0.0; IsRoot = $true; InnerLocked = $false }
    $i = 1
    while ($true) {
        # Replace and Ring cascades change the current pie instead of opening a new one.
        while ($i -lt $stack.Count -and ($mode -eq 'Replace' -or $mode -eq 'Ring')) {
            $node = $stack[$i].Node
            if ($mode -eq 'Replace') { $spec.ParentPath = [string]$node.Path; $spec.ExpandedPath = ''; $spec.ExpandedAngle = [double]::NaN }
            else {
                $probe = Get-PieLayout -Model $Menu.Model -Settings $s -ParentPath $spec.ParentPath -Diameter $spec.Diameter `
                    -ExpandedPath $spec.ExpandedPath -ExpandedAngle $spec.ExpandedAngle -ExpandedSweep $spec.ExpandedSweep
                $pw = Find-PieLayoutWedge $probe ([string]$node.Path)
                if ($pw) { $spec.ExpandedAngle = [double]$pw.Mid; $spec.ExpandedSweep = [double]$pw.Sweep }
                $spec.ExpandedPath = [string]$node.Path
                $spec.InnerLocked = $true
            }
            $i++
        }
        if ($hier -and -not $spec.ExpandedPath -and $Menu.HoverExpand.Contains($spec.Key)) {
            $spec.ExpandedPath = [string]$Menu.HoverExpand[$spec.Key]
            $spec.ExpandedAngle = [double]::NaN
        }
        $sig = Get-PieSpecSignature $Menu $spec
        if ($old.ContainsKey($sig)) { $level = $old[$sig]; $old.Remove($sig) }
        else { $level = New-PieLevelVisual -Menu $Menu -Spec $spec }
        $level.InnerLocked = [bool]$spec.InnerLocked
        [void]$new.Add($level)
        if ($i -ge $stack.Count) { break }

        # Offset cascade: a new, smaller pie beside its parent.
        $node = $stack[$i].Node
        $pw = Find-PieLayoutWedge $level.Layout ([string]$node.Path)
        $angle = 0.0
        if ($pw) { $angle = [double]$pw.Mid }
        $childD = [Math]::Max([double]$s.MinDiameter, [double]$spec.Diameter * [double]$s.CascadeScale)
        $key = [string]$node.Path
        if ($Menu.Placements.Contains($key)) { $pos = $Menu.Placements[$key] }
        else {
            $parentR = [double]$level.Layout.OuterRadius
            $avoid = $null
            if ($Menu.AvoidBounds) {
                $a = $Menu.AvoidBounds
                $avoid = @{ X = $a.X - $Menu.Anchor.X; Y = $a.Y - $Menu.Anchor.Y; Width = $a.Width; Height = $a.Height }
            }
            $screen = Get-PieScreenBounds $Menu
            $p = Get-PieCascadePlacement -ParentX $spec.CenterX -ParentY $spec.CenterY -ParentRadius $parentR -ChildRadius ($childD / 2) `
                -WedgeAngle $angle -Settings $s -AvoidBounds $avoid -Screen $screen
            $pos = @{ X = $p.X; Y = $p.Y }
            $Menu.Placements[$key] = $pos
        }
        $spec = [ordered]@{ Key = $key; ParentPath = $key; ExpandedPath = ''; ExpandedAngle = [double]::NaN; ExpandedSweep = 0.0
                            Diameter = $childD; CenterX = [double]$pos.X; CenterY = [double]$pos.Y; IsRoot = $false; InnerLocked = $false }
        $i++
    }
    # Swap the canvases on the surface.
    foreach ($lv in $old.Values) { [void]$Menu.Surface.Children.Remove($lv.Canvas) }
    $lock = ConvertTo-PieBool $s.LockParent
    $dim = ConvertTo-PieBool $s.DimParent
    for ($k = 0; $k -lt $new.Count; $k++) {
        $lv = $new[$k]
        $parent = ($k -lt $new.Count - 1)
        $lv.Locked = $parent -and $lock
        $lv.Dimmed = $parent -and $dim
        if (-not $Menu.Surface.Children.Contains($lv.Canvas)) { [void]$Menu.Surface.Children.Add($lv.Canvas) }
        [System.Windows.Controls.Panel]::SetZIndex($lv.Canvas, $k)
    }
    $Menu.Levels = $new
    if ($Menu.HoverLevel -and -not $new.Contains($Menu.HoverLevel)) { $Menu.HoverLevel = $null; $Menu.HoverPath = '' }
    Update-PieSurface $Menu
    Update-PieMenuStyles $Menu
}

function Get-PieScreenBounds {
    # Work area in surface-logical coordinates (root center = 0,0), for cascade placement.
    param($Menu)
    $wa = [System.Windows.SystemParameters]::WorkArea
    $origin = $null
    try {
        if ($Menu.Host -eq 'Window' -and $Menu.Window) { $origin = @{ X = $Menu.Anchor.X; Y = $Menu.Anchor.Y } }
        elseif ($Menu.Target -and [System.Windows.PresentationSource]::FromVisual($Menu.Target)) {
            $src = [System.Windows.PresentationSource]::FromVisual($Menu.Target)
            $pt = $Menu.Target.PointToScreen([System.Windows.Point]::new($Menu.Anchor.X, $Menu.Anchor.Y))
            $dip = $src.CompositionTarget.TransformFromDevice.Transform($pt)
            $origin = @{ X = $dip.X; Y = $dip.Y }
        }
    }
    catch { $origin = $null }
    if (-not $origin) { return $null }
    return @{ X = $wa.X - $origin.X; Y = $wa.Y - $origin.Y; Width = $wa.Width; Height = $wa.Height }
}

function Update-PieSurface {
    # Sizes the surface around all levels and keeps the root pie's center on its anchor.
    param($Menu)
    $minX = [double]::MaxValue; $minY = [double]::MaxValue; $maxX = [double]::MinValue; $maxY = [double]::MinValue
    foreach ($lv in $Menu.Levels) {
        $l = [double]$lv.Spec.CenterX - $lv.Layout.Width / 2
        $t = [double]$lv.Spec.CenterY - $lv.Layout.Height / 2
        $minX = [Math]::Min($minX, $l); $minY = [Math]::Min($minY, $t)
        $maxX = [Math]::Max($maxX, $l + $lv.Layout.Width); $maxY = [Math]::Max($maxY, $t + $lv.Layout.Height)
    }
    if ($Menu.Levels.Count -eq 0) { $minX = 0; $minY = 0; $maxX = 1; $maxY = 1 }
    $Menu.Origin = @{ X = $minX; Y = $minY }
    $Menu.Surface.Width = [Math]::Ceiling($maxX - $minX)
    $Menu.Surface.Height = [Math]::Ceiling($maxY - $minY)
    foreach ($lv in $Menu.Levels) {
        $lv.Left = [double]$lv.Spec.CenterX - $lv.Layout.Width / 2 - $minX
        $lv.Top = [double]$lv.Spec.CenterY - $lv.Layout.Height / 2 - $minY
        [System.Windows.Controls.Canvas]::SetLeft($lv.Canvas, $lv.Left)
        [System.Windows.Controls.Canvas]::SetTop($lv.Canvas, $lv.Top)
    }
    $Menu.Surface.Opacity = [double]$Menu.Settings.MenuOpacity
    Update-PieHostPosition $Menu
}

function Update-PieHostPosition {
    param($Menu)
    $x = [double]$Menu.Anchor.X + [double]$Menu.Origin.X
    $y = [double]$Menu.Anchor.Y + [double]$Menu.Origin.Y
    if ($Menu.Host -eq 'Popup') { $Menu.Popup.HorizontalOffset = $x; $Menu.Popup.VerticalOffset = $y }
    elseif ($Menu.Host -eq 'Window' -and $Menu.Window) { $Menu.Window.Left = $x; $Menu.Window.Top = $y }
}

# ---- The menu object ------------------------------------------------------------------------------

function ConvertFrom-PieResources {
    <# .SYNOPSIS Reads PieMenu.<Setting> keys from a ResourceDictionary (generated XAML) into a settings layer. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Windows.ResourceDictionary]$Resources)
    $layer = @{}
    foreach ($e in (Get-PieMenuSchema -Kind Settings)) {
        $k = 'PieMenu.' + $e.Key
        if (-not $Resources.Contains($k)) { continue }
        $v = $Resources[$k]
        if ($v -is [System.Windows.Media.SolidColorBrush]) { $c = $v.Color; $v = '#{0:X2}{1:X2}{2:X2}{3:X2}' -f $c.A, $c.R, $c.G, $c.B }
        elseif ($v -is [System.Windows.Media.Color]) { $v = '#{0:X2}{1:X2}{2:X2}{3:X2}' -f $v.A, $v.R, $v.G, $v.B }
        elseif ($v -is [System.Windows.Media.FontFamily]) { $v = $v.Source }
        $layer[$e.Key] = $v
    }
    return $layer
}

function New-PieMenu {
    <#
    .SYNOPSIS Creates a pie menu (not shown yet) from items or a model plus settings layers.
    .DESCRIPTION
        -Settings takes one hashtable or several layers (applied after -GlobalSettings); -Resources reads
        PieMenu.<Setting> keys from a ResourceDictionary, for example the one in generated XAML.
        Callbacks receive a PieMenuResult: OnInvoke (commands, values, multi-select), OnToggle (toggle
        and radio items), OnValue (live 2D value updates), OnCancel, OnClosed. OnError receives the
        error record when a callback throws (default: a message box).
    .EXAMPLE
        $pie = New-PieMenu -Items 'Cut', 'Copy', 'Paste' -Settings @{ Theme = 'Dark' } -OnInvoke { param($r) $r.Id }
        Register-PieMenu -Menu $pie -Target $canvas
    #>
    [CmdletBinding(DefaultParameterSetName = 'Items')]
    param(
        [Parameter(ParameterSetName = 'Items', Mandatory, Position = 0)][AllowEmptyCollection()][object[]]$Items,
        [Parameter(ParameterSetName = 'Model', Mandatory)]$Model,
        [AllowNull()][object[]]$Settings = @(),
        [hashtable]$GlobalSettings,
        [System.Windows.ResourceDictionary]$Resources,
        [string]$Name,
        [scriptblock]$OnInvoke, [scriptblock]$OnToggle, [scriptblock]$OnValue, [scriptblock]$OnCancel, [scriptblock]$OnClosed,
        [scriptblock]$OnError,
        [hashtable]$States
    )
    Assert-PieSta
    $layers = New-Object System.Collections.ArrayList
    if ($GlobalSettings) { [void]$layers.Add($GlobalSettings) }
    foreach ($l in @($Settings)) { if ($null -ne $l) { [void]$layers.Add($l) } }
    if ($Resources) { [void]$layers.Add((ConvertFrom-PieResources -Resources $Resources)) }
    $resolved = Merge-PieMenuSettings $layers.ToArray() -HighContrast:([System.Windows.SystemParameters]::HighContrast)
    if (-not $Name) { $Name = [string]$resolved.Name }
    if ($PSCmdlet.ParameterSetName -eq 'Items') { $Model = ConvertTo-PieMenuModel $Items -Name $Name }

    $surface = New-Object System.Windows.Controls.Canvas
    $surface.Background = $null
    $surface.Focusable = $true
    $surface.FocusVisualStyle = $null
    $surface.ClipToBounds = $false
    $popup = New-Object System.Windows.Controls.Primitives.Popup
    $popup.AllowsTransparency = $true
    $popup.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Relative
    $hold = New-Object System.Windows.Threading.DispatcherTimer
    $cue = New-Object System.Windows.Threading.DispatcherTimer
    $cue.Interval = [TimeSpan]::FromMilliseconds(30)

    $menu = [ordered]@{
        MenuType = 'PieMenu'; Name = $Name; Model = $Model; Layers = $layers.ToArray(); Settings = $resolved; SettingsVersion = 0
        Callbacks = @{ OnInvoke = $OnInvoke; OnToggle = $OnToggle; OnValue = $OnValue; OnCancel = $OnCancel; OnClosed = $OnClosed }
        OnError = $OnError; States = $States; Session = $null
        Diameter = [double]$resolved.Diameter
        Surface = $surface; Levels = (New-Object System.Collections.ArrayList); Placements = @{}; HoverExpand = @{}; Origin = @{ X = 0.0; Y = 0.0 }
        Host = 'None'; Popup = $popup; Window = $null; Target = $null; Owner = $null; Anchor = @{ X = 0.0; Y = 0.0 }; AvoidBounds = $null
        IsOpen = $false; Pinned = $false; TornOff = $false
        Pointer = @{ Down = $false; Button = ''; StartX = 0.0; StartY = 0.0; LastX = 0.0; LastY = 0.0; FixedX = 0.0; FixedY = 0.0
                     Moved = $false; Mode = ''; Control = ''; Ctrl = $false; Shift = $false; Alt = $false; ValueLevel = $null }
        HoverPath = ''; HoverLevel = $null; PressOpen = ''
        HoldTimer = $hold; CueTimer = $cue; Cue = @{ Path = ''; Level = $null; Started = [DateTime]::MinValue }
        Frame = $null; LastResult = $null; LastOutcome = $null; Errors = (New-Object System.Collections.ArrayList)
        SuppressContextMenu = $false; ContextMenu = $null; AvoidProvider = $null
        InjectOnly = $false   # automation: ignore the real mouse; only Invoke-PiePointer drives the menu
    }
    $surface.Tag = $menu
    $popup.Tag = $menu
    $hold.Tag = $menu
    $cue.Tag = $menu

    $surface.Add_MouseMove({ param($sender, $e) Receive-PieMouse $sender $e 'Move' })
    $surface.Add_MouseDown({ param($sender, $e) Receive-PieMouse $sender $e 'Down' })
    $surface.Add_MouseUp({ param($sender, $e) Receive-PieMouse $sender $e 'Up' })
    $surface.Add_MouseWheel({ param($sender, $e) Receive-PieMouse $sender $e 'Wheel' })
    $surface.Add_MouseLeave({ param($sender, $e) Receive-PieMouse $sender $e 'Leave' })
    $surface.Add_PreviewKeyDown({ param($sender, $e) Receive-PieKey $sender $e })
    $surface.Add_LostMouseCapture({ param($sender, $e) $m = $sender.Tag; if ($m.Pointer.Mode -eq 'Move' -or $m.Pointer.Mode -eq 'Value') { Stop-PiePointerMode $m } })
    $popup.Add_Closed({ param($sender, $e) $m = $sender.Tag; if ($m.IsOpen -and $m.Host -eq 'Popup') { Close-PieMenuFromOutside $m } })
    $hold.Add_Tick({
        param($sender, $e)
        $sender.Stop()
        $m = $sender.Tag
        $p = $m.Pointer
        Invoke-PiePointer -Menu $m -Action Hold -X $p.LastX -Y $p.LastY -Button $p.Button -Ctrl:$p.Ctrl -Shift:$p.Shift -Alt:$p.Alt
    })
    $cue.Add_Tick({ param($sender, $e) Update-PieHoverCue $sender.Tag })
    return $menu
}

function Set-PieMenuSettings {
    <#
    .SYNOPSIS Applies another settings layer (or replaces all layers with -Replace) and redraws an open menu.
    .EXAMPLE Set-PieMenuSettings -Menu $pie -Settings @{ Diameter = 360; Theme = 'Ocean' }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [Parameter(Mandatory)][object[]]$Settings, [switch]$Replace)
    if ($Replace) { $Menu.Layers = @($Settings | Where-Object { $null -ne $_ }) }
    else { $Menu.Layers = @($Menu.Layers) + @($Settings | Where-Object { $null -ne $_ }) }
    $Menu.Settings = Merge-PieMenuSettings $Menu.Layers -HighContrast:([System.Windows.SystemParameters]::HighContrast)
    $Menu.Diameter = [double]$Menu.Settings.Diameter
    $Menu.SettingsVersion++
    $Menu.Placements = @{}
    if ($Menu.Session) { $Menu.Session.Settings = $Menu.Settings }
    if ($Menu.IsOpen) { Update-PieMenuVisual $Menu }
}

function Set-PieMenuTheme {
    <# .SYNOPSIS Switches the theme of a menu (and redraws it if open). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [Parameter(Mandatory)][string]$Theme)
    [void](Get-PieMenuBundle -Kind Themes -Name $Theme)
    Set-PieMenuSettings -Menu $Menu -Settings @{ Theme = $Theme }
}

function Report-PieError {
    param($Menu, $ErrorRecord)
    [void]$Menu.Errors.Add($ErrorRecord)
    if ($Menu.OnError) { try { [void](& $Menu.OnError $ErrorRecord) } catch { Write-Warning $_.Exception.Message }; return }
    [void][System.Windows.MessageBox]::Show("Pie menu command failed:`n$($ErrorRecord.Exception.Message)", 'Pie menu')
}

# ---- Showing and closing --------------------------------------------------------------------------

function Show-PieMenu {
    <#
    .SYNOPSIS Opens the pie centered on -At (a point in -Target coordinates; default: the mouse).
    .DESCRIPTION
        -Wait blocks in a nested dispatcher frame until the menu closes and returns the PieMenuResult,
        like a dialog. -AvoidBounds (a Rect in Target coordinates) is kept clear by Auto cascades.
        With Settings.Renderer = ContextMenu the same model opens as a standard WPF ContextMenu.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Menu,
        [System.Windows.UIElement]$Target,
        $At,
        [switch]$Wait,
        $AvoidBounds,
        [string]$PressButton = ''
    )
    Assert-PieSta
    if ($Menu.IsOpen) { Hide-PieMenu -Menu $Menu }
    if (-not $Target) { $Target = $Menu.Target }
    if (-not $Target) { throw 'Show-PieMenu needs -Target, or call Register-PieMenu first.' }
    $Menu.Target = $Target
    if ($null -eq $At) { $At = [System.Windows.Input.Mouse]::GetPosition($Target) }
    if ([string]$Menu.Settings.Renderer -eq 'ContextMenu') {
        return Show-PieContextMenu -Menu $Menu -Target $Target -Wait:$Wait
    }
    $hc = [System.Windows.SystemParameters]::HighContrast
    if ($hc -ne ([string]$Menu.Settings.Theme -eq 'HighContrast') -and (ConvertTo-PieBool $Menu.Settings.AutoHighContrast)) {
        $Menu.Settings = Merge-PieMenuSettings $Menu.Layers -HighContrast:$hc
        $Menu.SettingsVersion++
    }
    $cb = $Menu.Callbacks
    $Menu.Session = New-PieSession -Model $Menu.Model -Settings $Menu.Settings -Renderer 'Pie' -States $Menu.States `
        -OnInvoke $cb.OnInvoke -OnToggle $cb.OnToggle -OnValue $cb.OnValue -OnCancel $cb.OnCancel -OnClosed $cb.OnClosed
    if (-not (ConvertTo-PieBool $Menu.Settings.RememberSize)) { $Menu.Diameter = [double]$Menu.Settings.Diameter }
    $Menu.Placements = @{}
    $Menu.HoverExpand = @{}
    $Menu.HoverPath = ''
    $Menu.HoverLevel = $null
    $Menu.Pinned = $false
    $Menu.TornOff = $false
    $Menu.PressOpen = ''
    $Menu.Pointer.Down = $false
    $Menu.Pointer.Mode = ''
    $Menu.AvoidBounds = $AvoidBounds
    $Menu.Anchor = @{ X = [double]$At.X; Y = [double]$At.Y }
    $Menu.Owner = [System.Windows.Window]::GetWindow($Target)
    $Menu.IsOpen = $true
    $Menu.Host = 'Popup'
    Update-PieMenuVisual $Menu

    $p = $Menu.Popup
    $p.PlacementTarget = $Target
    $p.StaysOpen = -not (ConvertTo-PieBool $Menu.Settings.LightDismiss)
    $anim = [string]$Menu.Settings.Animation
    if (ConvertTo-PieBool $Menu.Settings.ReduceMotion) { $anim = 'None' }
    if ($anim -like '*Fade*') { $p.PopupAnimation = [System.Windows.Controls.Primitives.PopupAnimation]::Fade }
    else { $p.PopupAnimation = [System.Windows.Controls.Primitives.PopupAnimation]::None }
    $p.Child = $Menu.Surface
    Update-PieHostPosition $Menu
    $p.IsOpen = $true
    if ($anim -like '*Scale*' -and [int]$Menu.Settings.AnimationMs -gt 0) {
        $st = New-Object System.Windows.Media.ScaleTransform (0.85, 0.85, (-[double]$Menu.Origin.X), (-[double]$Menu.Origin.Y))
        $Menu.Surface.RenderTransform = $st
        $da = New-Object System.Windows.Media.Animation.DoubleAnimation (0.85, 1.0, ([System.Windows.Duration]([TimeSpan]::FromMilliseconds([int]$Menu.Settings.AnimationMs))))
        $st.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $da)
        $st.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $da)
    }
    else { $Menu.Surface.RenderTransform = $null }
    [void]$Menu.Surface.Focus()
    [void][System.Windows.Input.Keyboard]::Focus($Menu.Surface)
    if ($PressButton) {
        # Press-drag-release: the button that opened the menu is still down; its release picks.
        $Menu.PressOpen = $PressButton
        $c = Get-PieRootCenter $Menu
        $pt = $Menu.Pointer
        $pt.Down = $true; $pt.Button = $PressButton; $pt.Moved = $false; $pt.Mode = ''; $pt.Control = ''
        $pt.StartX = $c.X; $pt.StartY = $c.Y; $pt.LastX = $c.X; $pt.LastY = $c.Y
        $pt.FixedX = $c.X + $Menu.Anchor.X + $Menu.Origin.X; $pt.FixedY = $c.Y + $Menu.Anchor.Y + $Menu.Origin.Y
    }
    if ($Wait) {
        $Menu.Frame = New-Object System.Windows.Threading.DispatcherFrame
        [System.Windows.Threading.Dispatcher]::PushFrame($Menu.Frame)
        $Menu.Frame = $null
        return $Menu.Session.Result
    }
}

function Hide-PieMenu {
    <# .SYNOPSIS Closes the menu as a cancel (OnCancel and OnClosed run). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu)
    if (-not $Menu.IsOpen) { return }
    if ($Menu.Session -and -not $Menu.Session.Closed) {
        $o = Invoke-PieAction -Session $Menu.Session -Action Close
        Complete-PieOutcome -Menu $Menu -Outcome $o
    }
    else { Close-PieMenuHost $Menu }
}

function Close-PieMenuFromOutside {
    # The popup closed by itself (light dismiss, window deactivation): treat it as a cancel.
    param($Menu)
    if ($Menu.Session -and -not $Menu.Session.Closed) {
        $o = Invoke-PieAction -Session $Menu.Session -Action Close
        Complete-PieOutcome -Menu $Menu -Outcome $o
    }
    else { Close-PieMenuHost $Menu }
}

function Close-PieMenuHost {
    param($Menu)
    $Menu.HoldTimer.Stop()
    Stop-PieHoverCue $Menu
    if ($Menu.Surface.IsMouseCaptured) { $Menu.Surface.ReleaseMouseCapture() }
    $Menu.Pointer.Down = $false
    $Menu.Pointer.Mode = ''
    $Menu.IsOpen = $false
    $hostKind = $Menu.Host
    $Menu.Host = 'None'
    if ($hostKind -eq 'Popup') {
        if ($Menu.Popup.IsOpen) { $Menu.Popup.IsOpen = $false }
        $Menu.Popup.Child = $null
    }
    elseif ($hostKind -eq 'Window' -and $Menu.Window) {
        $w = $Menu.Window
        $Menu.Window = $null
        $w.Content = $null
        $w.Close()
    }
    elseif ($hostKind -eq 'ContextMenu' -and $Menu.ContextMenu) {
        $cm = $Menu.ContextMenu
        $Menu.ContextMenu = $null
        if ($cm.IsOpen) { $cm.IsOpen = $false }
    }
    if ($Menu.Frame) { $Menu.Frame.Continue = $false }
}

function Complete-PieOutcome {
    # After a session action: close the UI first (so slow callbacks do not hold it open), redraw, run callbacks.
    param($Menu, $Outcome)
    $Menu.LastOutcome = $Outcome
    if ($Outcome.Result -and -not $Outcome.Preview) { $Menu.LastResult = $Outcome.Result }
    if ($Menu.Session) { $Menu.States = $Menu.Session.States }
    if ($Outcome.Close) { Close-PieMenuHost $Menu }
    elseif ($Menu.Host -eq 'ContextMenu') { }
    elseif ($Outcome.Open -or $Outcome.Back) { Stop-PieHoverCue $Menu; Update-PieMenuVisual $Menu }
    elseif ($Outcome.Changed -or $Outcome.Result) { Update-PieMenuStyles $Menu }
    foreach ($err in @(Invoke-PieCallback -Session $Menu.Session -Outcome $Outcome)) { Report-PieError -Menu $Menu -ErrorRecord $err }
}

# ---- Hit resolution and actions ---------------------------------------------------------------------

function Get-PieRootCenter {
    param($Menu)
    return @{ X = - [double]$Menu.Origin.X; Y = - [double]$Menu.Origin.Y }
}

function Find-PieTarget {
    # The level and Core hit under a surface point; the top level wins, unlocked parents are checked after it.
    param($Menu, [double]$X, [double]$Y)
    $n = $Menu.Levels.Count
    $topHit = $null
    for ($i = $n - 1; $i -ge 0; $i--) {
        $lv = $Menu.Levels[$i]
        $hit = Get-PieHit -Layout $lv.Layout -X ($X - $lv.Left) -Y ($Y - $lv.Top)
        if ($hit.Region -eq 'Wedge' -or $hit.Region -eq 'Hub') { return @{ Level = $lv; Index = $i; Hit = $hit } }
        if ($i -eq $n - 1) { $topHit = $hit }
    }
    if ($n -eq 0) { return $null }
    return @{ Level = $Menu.Levels[$n - 1]; Index = $n - 1; Hit = $topHit }
}

function New-PieWedgeHit {
    # A hit at the middle of a wedge (keyboard and wheel navigation).
    param($Wedge)
    return [ordered]@{
        Region = 'Wedge'; Ring = $Wedge.Ring; Index = $Wedge.Index; Item = $Wedge.Item; Wedge = $Wedge; Path = $Wedge.Path
        Angle = $Wedge.Mid; Distance = ($Wedge.Inner + $Wedge.Outer) / 2; NormalizedDistance = 0.5; RingDistance = 0.5; X = 0.0; Y = 0.0
    }
}

function Find-PieHubControl {
    param($Menu, [double]$X, [double]$Y)
    if ($Menu.Levels.Count -eq 0) { return '' }
    $root = $Menu.Levels[0]
    foreach ($k in $root.Controls.Keys) {
        $c = $root.Controls[$k]
        $dx = $X - ($root.Left + $c.X); $dy = $Y - ($root.Top + $c.Y)
        if (($dx * $dx + $dy * $dy) -le 121) { return [string]$k }
    }
    return ''
}

function Set-PieHover {
    param($Menu, $Target)
    $path = ''
    $lv = $null
    $item = $null
    if ($Target -and $Target.Hit -and $Target.Hit.Item -and ($Target.Hit.Region -eq 'Wedge' -or $Target.Hit.Region -eq 'Beyond')) {
        $item = $Target.Hit.Item
        $path = [string]$item.Path
        $lv = $Target.Level
    }
    if ($path -eq $Menu.HoverPath -and $lv -eq $Menu.HoverLevel) { return }
    $Menu.HoverPath = $path
    $Menu.HoverLevel = $lv
    if ($Menu.Session -and -not $Menu.Session.Closed) { [void](Invoke-PieAction -Session $Menu.Session -Action Hover -Node $item) }
    Stop-PieHoverCue $Menu
    $s = $Menu.Settings
    $rebuilt = $false
    # Hierarchical rings: the outer ring follows the hovered submenu of the inner ring.
    if ($item -and $lv -and [string]$s.RingMode -eq 'Hierarchical' -and -not $lv.Locked) {
        $isChild = $false
        foreach ($r in $lv.Layout.Rings) { if ($r.IsChildRing -and $Target.Hit.Ring -eq $r.Index) { $isChild = $true } }
        if (-not $isChild) {
            $want = ''
            if ($item.Kind -eq 'Submenu' -and @($item.Children).Count -gt 0) { $want = [string]$item.Path }
            $have = ''
            if ($Menu.HoverExpand.Contains($lv.Key)) { $have = [string]$Menu.HoverExpand[$lv.Key] }
            if ($want -ne $have) {
                if ($want) { $Menu.HoverExpand[$lv.Key] = $want } else { $Menu.HoverExpand.Remove($lv.Key) }
                Update-PieMenuVisual $Menu
                $rebuilt = $true
            }
        }
    }
    if (-not $rebuilt) { Update-PieMenuStyles $Menu }
    # Hover to open a cascade, with a progress cue.
    if ($item -and $lv -and -not $lv.Locked -and $item.Kind -eq 'Submenu' -and $item.Enabled -and (ConvertTo-PieBool $s.HoverOpen) -and
        [string]$s.RingMode -ne 'Hierarchical') {
        Start-PieHoverCue -Menu $Menu -Level $lv -Path $path
    }
}

function Invoke-PieHubAction {
    param($Menu, $Level)
    $ses = $Menu.Session
    if ($Level -ne $Menu.Levels[$Menu.Levels.Count - 1]) { Invoke-PieBackTo -Menu $Menu -Level $Level; return }
    if ([string]$Menu.Settings.SelectionMode -eq 'Multiple') { $o = Invoke-PieAction -Session $ses -Action CommitMulti -Gesture 'Hub' }
    elseif ($ses.Stack.Count -gt 1) { $o = Invoke-PieAction -Session $ses -Action Back -Gesture 'Hub' }
    else { $o = Invoke-PieAction -Session $ses -Action Cancel -Gesture 'Hub' }
    Complete-PieOutcome -Menu $Menu -Outcome $o
}

function Invoke-PieBackTo {
    # Closes cascades until Level is the top again (clicking a frozen parent).
    param($Menu, $Level)
    $ses = $Menu.Session
    $target = [string]$Level.Spec.ParentPath
    $last = $null
    while ($ses.Stack.Count -gt 1 -and [string]$ses.Stack[$ses.Stack.Count - 1].Path -ne $target) {
        $last = Invoke-PieAction -Session $ses -Action Back
    }
    if ($Level.Spec.ExpandedPath -and $ses.Stack.Count -gt 1) { $last = Invoke-PieAction -Session $ses -Action Back }
    if ($last) { Complete-PieOutcome -Menu $Menu -Outcome $last }
}

function Invoke-PieActivate {
    param($Menu, $Target, [string]$Gesture)
    if (-not $Target -or -not $Target.Hit) { return }
    $hit = $Target.Hit
    $lv = $Target.Level
    if ($hit.Region -eq 'Hub') { Invoke-PieHubAction -Menu $Menu -Level $lv; return }
    if (-not $hit.Item -or ($hit.Region -ne 'Wedge' -and $hit.Region -ne 'Beyond')) { return }
    if ($lv.Locked) { Invoke-PieBackTo -Menu $Menu -Level $lv; return }
    if ($lv.InnerLocked -and (ConvertTo-PieBool $Menu.Settings.LockParent)) {
        $childRing = -1
        foreach ($r in $lv.Layout.Rings) { if ($r.IsChildRing) { $childRing = [int]$r.Index } }
        if ($childRing -ge 0 -and $hit.Ring -lt $childRing) {
            Complete-PieOutcome -Menu $Menu -Outcome (Invoke-PieAction -Session $Menu.Session -Action Back -Gesture $Gesture)
            return
        }
    }
    Stop-PieHoverCue $Menu
    $o = Invoke-PieAction -Session $Menu.Session -Action Activate -Node $hit.Item -Hit $hit -Gesture $Gesture
    Complete-PieOutcome -Menu $Menu -Outcome $o
}

function Set-PieMenuDiameter {
    <# .SYNOPSIS Resizes an open (or closed) menu, clamped to MinDiameter..MaxDiameter. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [Parameter(Mandatory)][double]$Diameter)
    $s = $Menu.Settings
    $d = Get-PieClamp $Diameter ([double]$s.MinDiameter) ([double]$s.MaxDiameter)
    if ([Math]::Abs($d - [double]$Menu.Diameter) -lt 0.01) { return }
    $Menu.Diameter = $d
    if (ConvertTo-PieBool $s.RememberSize) { $s.Diameter = $d }
    $Menu.Placements = @{}
    if ($Menu.IsOpen) { Update-PieMenuVisual $Menu }
}

function Move-PieMenu {
    <# .SYNOPSIS Moves an open menu by (DeltaX, DeltaY) device-independent pixels. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [double]$DeltaX, [double]$DeltaY)
    $Menu.Anchor = @{ X = [double]$Menu.Anchor.X + $DeltaX; Y = [double]$Menu.Anchor.Y + $DeltaY }
    Update-PieHostPosition $Menu
}

# ---- Pointer and keyboard state machine -----------------------------------------------------------------

function Start-PieCapture {
    param($Menu)
    if ($Menu.Host -eq 'Popup') { $Menu.Popup.StaysOpen = $true }
    # InjectOnly (automation): input comes only from Invoke-PiePointer, so no real capture is taken.
    if (-not $Menu.InjectOnly -and -not $Menu.Surface.IsMouseCaptured) { [void]$Menu.Surface.CaptureMouse() }
}

function Stop-PiePointerMode {
    param($Menu)
    $Menu.Pointer.Mode = ''
    $Menu.Pointer.Down = $false
    if ($Menu.Surface.IsMouseCaptured) { $Menu.Surface.ReleaseMouseCapture() }
    if ($Menu.Host -eq 'Popup' -and $Menu.IsOpen) { $Menu.Popup.StaysOpen = -not (ConvertTo-PieBool $Menu.Settings.LightDismiss) }
}

function Get-PieModifierPrefix {
    param([bool]$Ctrl, [bool]$Shift, [bool]$Alt)
    $p = ''
    if ($Ctrl) { $p += 'Ctrl+' }
    if ($Shift) { $p += 'Shift+' }
    if ($Alt) { $p += 'Alt+' }
    return $p
}

function Invoke-PiePointer {
    <#
    .SYNOPSIS Feeds one pointer event (surface coordinates) to an open menu; real mouse events use it too.
    .DESCRIPTION
        Actions: Move, Down, Up, Wheel (Delta > 0 is away from the user), Hold (the hold timer), Leave.
        Clicks, drags, holds and wheel turns are resolved with Resolve-PieGesture, so the bindings in
        the settings decide what each one does (invoke, move, resize, pin, 2D value, cycle).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Menu,
        [Parameter(Mandatory)][ValidateSet('Move', 'Down', 'Up', 'Wheel', 'Hold', 'Leave')][string]$Action,
        [double]$X = 0, [double]$Y = 0,
        [ValidateSet('', 'Left', 'Right', 'Middle', 'X1', 'X2')][string]$Button = '',
        [int]$Delta = 0,
        [switch]$Ctrl, [switch]$Shift, [switch]$Alt
    )
    if (-not $Menu.IsOpen -or -not $Menu.Session -or $Menu.Session.Closed) { return }
    $s = $Menu.Settings
    $pt = $Menu.Pointer
    $mods = Get-PieModifierPrefix $Ctrl $Shift $Alt
    $fx = $X + [double]$Menu.Anchor.X + [double]$Menu.Origin.X
    $fy = $Y + [double]$Menu.Anchor.Y + [double]$Menu.Origin.Y
    switch ($Action) {
        'Down' {
            $pt.Down = $true; $pt.Button = $Button; $pt.Moved = $false; $pt.Mode = ''
            $pt.StartX = $X; $pt.StartY = $Y; $pt.LastX = $X; $pt.LastY = $Y; $pt.FixedX = $fx; $pt.FixedY = $fy
            $pt.Ctrl = [bool]$Ctrl; $pt.Shift = [bool]$Shift; $pt.Alt = [bool]$Alt
            $pt.Control = Find-PieHubControl $Menu $X $Y
            if ($pt.Control -eq 'Move') { $pt.Mode = 'Move'; Start-PieCapture $Menu; return }
            if ((Resolve-PieGesture -Settings $s -Gesture "$mods$($Button)Hold") -eq 'Value' -and [string]$s.Value2DMode -ne 'None') {
                $Menu.HoldTimer.Interval = [TimeSpan]::FromMilliseconds([int]$s.HoldMs)
                $Menu.HoldTimer.Start()
            }
        }
        'Move' {
            if ($pt.Down -and $pt.Mode -eq '') {
                $dx = $fx - $pt.FixedX; $dy = $fy - $pt.FixedY
                if ([Math]::Sqrt($dx * $dx + $dy * $dy) -ge [double]$s.DragThreshold) {
                    $pt.Moved = $true
                    $Menu.HoldTimer.Stop()
                    $act = Resolve-PieGesture -Settings $s -Gesture "$(Get-PieModifierPrefix $pt.Ctrl $pt.Shift $pt.Alt)$($pt.Button)Drag"
                    if ($Menu.PressOpen -and $pt.Button -eq $Menu.PressOpen) { $pt.Mode = 'Select' }
                    elseif ($act -eq 'Move') { $pt.Mode = 'Move'; Start-PieCapture $Menu }
                    else { $pt.Mode = 'Drag' }
                }
            }
            if ($pt.Mode -eq 'Move') {
                $ddx = $fx - $pt.FixedX; $ddy = $fy - $pt.FixedY
                if ($pt.Control -eq 'Move' -and -not $Menu.TornOff -and (ConvertTo-PieBool $s.AllowTearOff) -and [Math]::Sqrt($ddx * $ddx + $ddy * $ddy) -ge 24) {
                    # The window opens where the popup was; later moves are measured in screen coordinates.
                    Invoke-PieTearOff $Menu
                    $pt.FixedX = $X + [double]$Menu.Anchor.X + [double]$Menu.Origin.X
                    $pt.FixedY = $Y + [double]$Menu.Anchor.Y + [double]$Menu.Origin.Y
                }
                elseif ($pt.Control -ne 'Move' -or $Menu.TornOff -or -not (ConvertTo-PieBool $s.AllowTearOff)) {
                    Move-PieMenu -Menu $Menu -DeltaX $ddx -DeltaY $ddy
                    $pt.FixedX = $fx; $pt.FixedY = $fy
                }
            }
            elseif ($pt.Mode -eq 'Value') { Update-PieValueAt -Menu $Menu -X $X -Y $Y }
            else { Set-PieHover -Menu $Menu -Target (Find-PieTarget $Menu $X $Y) }
            $pt.LastX = $X; $pt.LastY = $Y
        }
        'Up' {
            $Menu.HoldTimer.Stop()
            if (-not $pt.Down) { return }
            $mode = $pt.Mode
            $moved = $pt.Moved
            $ctl = $pt.Control
            $btn = $pt.Button
            $pmods = Get-PieModifierPrefix $pt.Ctrl $pt.Shift $pt.Alt
            $pt.Down = $false
            if ($mode -eq 'Move') { Stop-PiePointerMode $Menu; return }
            if ($mode -eq 'Value') {
                Stop-PiePointerMode $Menu
                Update-PieValueAt -Menu $Menu -X $X -Y $Y
                Complete-PieOutcome -Menu $Menu -Outcome (Invoke-PieAction -Session $Menu.Session -Action CommitValue -Gesture "$($pmods)$($btn)Hold")
                return
            }
            $pt.Mode = ''
            $target = Find-PieTarget $Menu $X $Y
            if ($Menu.PressOpen -and $btn -eq $Menu.PressOpen) {
                $Menu.PressOpen = ''
                if ($moved -and $target -and $target.Hit.Item) { Invoke-PieActivate -Menu $Menu -Target $target -Gesture "$($pmods)$($btn)Press" }
                return
            }
            if ($ctl -eq 'Pin' -and -not $moved) { Switch-PiePin $Menu; return }
            if ($moved -and $mode -eq 'Drag') { return }
            $act = Resolve-PieGesture -Settings $s -Gesture "$pmods$($btn)Click"
            # While the menu is open the open button picks too, as in a regular context menu.
            if ($act -eq 'Invoke' -or $act -eq 'Open') { Invoke-PieActivate -Menu $Menu -Target $target -Gesture "$pmods$($btn)Click" }
            elseif ($act -eq 'Pin') { Switch-PiePin $Menu }
        }
        'Hold' {
            if (-not $pt.Down -or $pt.Moved -or $pt.Mode -ne '') { return }
            if ((Resolve-PieGesture -Settings $s -Gesture "$mods$($Button)Hold") -ne 'Value' -or [string]$s.Value2DMode -eq 'None') { return }
            $pt.Mode = 'Value'
            $t = Find-PieTarget $Menu $X $Y
            $pt.ValueLevel = $Menu.Levels[$Menu.Levels.Count - 1]
            $node = $null
            if ($t -and $t.Hit.Item -and $t.Hit.Item.Kind -eq 'Value') { $node = $t.Hit.Item }
            Start-PieCapture $Menu
            [void](Invoke-PieAction -Session $Menu.Session -Action BeginValue -Node $node)
            Update-PieValueAt -Menu $Menu -X $X -Y $Y
        }
        'Wheel' {
            $dir = 'Down'
            if ($Delta -gt 0) { $dir = 'Up' }
            $act = Resolve-PieGesture -Settings $s -Gesture "$($mods)Wheel$dir"
            $sign = 1
            if ($Delta -lt 0) { $sign = -1 }
            switch ($act) {
                'Resize' { Set-PieMenuDiameter -Menu $Menu -Diameter ([double]$Menu.Diameter + $sign * [double]$s.ResizeStep) }
                'CycleItems' { Step-PieHover -Menu $Menu -Step (-$sign) }
                'CycleRings' { Step-PieHover -Menu $Menu -Step (-$sign) -NextRing }
            }
        }
        'Leave' {
            if (-not $pt.Down) { Set-PieHover -Menu $Menu -Target $null }
        }
    }
}

function Update-PieValueAt {
    param($Menu, [double]$X, [double]$Y)
    $lv = $Menu.Pointer.ValueLevel
    if (-not $lv) { $lv = $Menu.Levels[$Menu.Levels.Count - 1] }
    $v = Get-PieValue2D -Layout $lv.Layout -X ($X - $lv.Left) -Y ($Y - $lv.Top) -Settings $Menu.Settings -Mode ([string]$Menu.Session.ValueMode)
    $o = Invoke-PieAction -Session $Menu.Session -Action UpdateValue -Value $v -Gesture 'Value'
    Complete-PieOutcome -Menu $Menu -Outcome $o
}

function Step-PieHover {
    param($Menu, [int]$Step, [switch]$NextRing, [switch]$First, [switch]$Last)
    $top = $Menu.Levels[$Menu.Levels.Count - 1]
    $cur = ''
    if ($Menu.HoverLevel -eq $top) { $cur = [string]$Menu.HoverPath }
    $ws = @($top.Layout.Wedges | Where-Object { $_.Item.Enabled -and $_.Item.Kind -ne 'Label' })
    if ($ws.Count -eq 0) { return }
    if ($First) { $w = $ws[0] }
    elseif ($Last) { $w = $ws[$ws.Count - 1] }
    else { $w = Select-PieNextWedge -Layout $top.Layout -Path $cur -Step $Step -NextRing:$NextRing }
    if ($w) { Set-PieHover -Menu $Menu -Target @{ Level = $top; Index = $Menu.Levels.Count - 1; Hit = (New-PieWedgeHit $w) } }
}

function Invoke-PieKey {
    <#
    .SYNOPSIS Feeds one key press (WPF Key name) to an open menu; returns $true when the menu used it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [Parameter(Mandatory)][string]$Key, [switch]$Ctrl, [switch]$Shift, [switch]$Alt)
    if (-not $Menu.IsOpen -or -not $Menu.Session -or $Menu.Session.Closed) { return $false }
    $s = $Menu.Settings
    $r = Resolve-PieKey -Settings $s -Key $Key -Ctrl:$Ctrl -Shift:$Shift -Alt:$Alt
    $top = $Menu.Levels[$Menu.Levels.Count - 1]
    $hoverTarget = $null
    if ($Menu.HoverPath -and $Menu.HoverLevel) {
        $w = Find-PieLayoutWedge $Menu.HoverLevel.Layout $Menu.HoverPath
        if ($w) { $hoverTarget = @{ Level = $Menu.HoverLevel; Index = 0; Hit = (New-PieWedgeHit $w) } }
    }
    switch ($r.Action) {
        'Direction' {
            $ring = -1
            if ($hoverTarget -and $Menu.HoverLevel -eq $top) { $ring = [int]$hoverTarget.Hit.Ring }
            $w = Select-PieWedgeByAngle -Layout $top.Layout -Angle $r.Angle -Ring $ring
            if ($w) { Set-PieHover -Menu $Menu -Target @{ Level = $top; Index = 0; Hit = (New-PieWedgeHit $w) } }
        }
        'Next' { Step-PieHover -Menu $Menu -Step 1 }
        'Previous' { Step-PieHover -Menu $Menu -Step -1 }
        'First' { Step-PieHover -Menu $Menu -Step 1 -First }
        'Last' { Step-PieHover -Menu $Menu -Step 1 -Last }
        { $_ -eq 'Activate' -or $_ -eq 'Toggle' } {
            if ($hoverTarget) { Invoke-PieActivate -Menu $Menu -Target $hoverTarget -Gesture "Key$($r.Action)" }
            else { Invoke-PieHubAction -Menu $Menu -Level $top }
        }
        'Back' { Complete-PieOutcome -Menu $Menu -Outcome (Invoke-PieAction -Session $Menu.Session -Action Back -Gesture 'Key') }
        'Close' { Complete-PieOutcome -Menu $Menu -Outcome (Invoke-PieAction -Session $Menu.Session -Action Cancel -Gesture 'Key') }
        'Pin' { Switch-PiePin $Menu }
        'Grow' { Set-PieMenuDiameter -Menu $Menu -Diameter ([double]$Menu.Diameter + [double]$s.ResizeStep) }
        'Shrink' { Set-PieMenuDiameter -Menu $Menu -Diameter ([double]$Menu.Diameter - [double]$s.ResizeStep) }
        'ResetSize' { Set-PieMenuDiameter -Menu $Menu -Diameter ([double](Merge-PieMenuSettings $Menu.Layers).Diameter) }
        'AccessKey' {
            $items = @($top.Layout.Wedges | ForEach-Object { $_.Item })
            $hit = Find-PieAccessKeyItem -Items $items -Char $r.Char
            if (-not $hit) { return $false }
            $w = Find-PieLayoutWedge $top.Layout ([string]$hit.Path)
            Invoke-PieActivate -Menu $Menu -Target @{ Level = $top; Index = 0; Hit = (New-PieWedgeHit $w) } -Gesture "Key$($r.Char)"
        }
        default { return $false }
    }
    return $true
}

function Receive-PieMouse {
    param($Surface, $MouseArgs, [string]$Kind)
    $m = $Surface.Tag
    if ($m.InjectOnly) { return }
    $p = $MouseArgs.GetPosition($Surface)
    $mods = [System.Windows.Input.Keyboard]::Modifiers
    $ctrl = ($mods -band [System.Windows.Input.ModifierKeys]::Control) -ne 0
    $shift = ($mods -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0
    $alt = ($mods -band [System.Windows.Input.ModifierKeys]::Alt) -ne 0
    $btn = ''
    if ($Kind -eq 'Down' -or $Kind -eq 'Up') {
        switch ([string]$MouseArgs.ChangedButton) { 'XButton1' { $btn = 'X1' } 'XButton2' { $btn = 'X2' } default { $btn = [string]$MouseArgs.ChangedButton } }
    }
    $delta = 0
    if ($Kind -eq 'Wheel') { $delta = [int]$MouseArgs.Delta }
    Invoke-PiePointer -Menu $m -Action $Kind -X $p.X -Y $p.Y -Button $btn -Delta $delta -Ctrl:$ctrl -Shift:$shift -Alt:$alt
    if ($Kind -ne 'Move' -and $Kind -ne 'Leave') { $MouseArgs.Handled = $true }
}

function Receive-PieKey {
    param($Surface, $KeyArgs)
    $k = [string]$KeyArgs.Key
    if ($k -eq 'System') { $k = [string]$KeyArgs.SystemKey }
    $mods = [System.Windows.Input.Keyboard]::Modifiers
    $used = Invoke-PieKey -Menu $Surface.Tag -Key $k -Ctrl:(($mods -band [System.Windows.Input.ModifierKeys]::Control) -ne 0) `
        -Shift:(($mods -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0) -Alt:(($mods -band [System.Windows.Input.ModifierKeys]::Alt) -ne 0)
    if ($used) { $KeyArgs.Handled = $true }
}

# ---- Hover-to-open cue --------------------------------------------------------------------------------

function Start-PieHoverCue {
    param($Menu, $Level, [string]$Path)
    $Menu.Cue = @{ Path = $Path; Level = $Level; Started = [DateTime]::Now }
    if (ConvertTo-PieBool $Menu.Settings.HoverCue) { $Level.Cue.Visibility = [System.Windows.Visibility]::Visible }
    Update-PieHoverCue $Menu
    $Menu.CueTimer.Start()
}

function Stop-PieHoverCue {
    param($Menu)
    $Menu.CueTimer.Stop()
    if ($Menu.Cue.Level) { $Menu.Cue.Level.Cue.Visibility = [System.Windows.Visibility]::Collapsed }
    $Menu.Cue = @{ Path = ''; Level = $null; Started = [DateTime]::MinValue }
}

function Update-PieHoverCue {
    # Grows the cue arc; when the delay has passed, opens the submenu.
    param($Menu, [double]$ElapsedMs = -1)
    $c = $Menu.Cue
    if (-not $c.Level -or -not $Menu.IsOpen) { Stop-PieHoverCue $Menu; return }
    $w = Find-PieLayoutWedge $c.Level.Layout $c.Path
    if (-not $w) { Stop-PieHoverCue $Menu; return }
    $ms = [Math]::Max(1, [int]$Menu.Settings.HoverOpenMs)
    if ($ElapsedMs -lt 0) { $ElapsedMs = ([DateTime]::Now - $c.Started).TotalMilliseconds }
    $f = Get-PieClamp ($ElapsedMs / $ms) 0 1
    $c.Level.Cue.Data = New-PieArcGeometry -CenterX $c.Level.Layout.CenterX -CenterY $c.Level.Layout.CenterY -Radius ([double]$w.Outer - 3) `
        -StartAngle ([double]$w.DrawStart) -SweepAngle ([Math]::Max(0.5, [double]$w.DrawSweep * $f))
    $wv = $c.Level.Wedges[$c.Path]
    $c.Level.Cue.RenderTransform = $wv.Shift
    if ($f -ge 1) {
        $target = @{ Level = $c.Level; Index = 0; Hit = (New-PieWedgeHit $w) }
        Stop-PieHoverCue $Menu
        Invoke-PieActivate -Menu $Menu -Target $target -Gesture 'HoverOpen'
    }
}

# ---- Pin and tear-off ---------------------------------------------------------------------------------

function Get-PieSurfaceScreenPoint {
    # Top-left of the surface in screen device-independent pixels.
    param($Menu)
    try {
        $src = [System.Windows.PresentationSource]::FromVisual($Menu.Surface)
        if ($src) {
            $d = $src.CompositionTarget.TransformFromDevice.Transform($Menu.Surface.PointToScreen([System.Windows.Point]::new(0, 0)))
            return @{ X = $d.X; Y = $d.Y }
        }
        if ($Menu.Target) {
            $tsrc = [System.Windows.PresentationSource]::FromVisual($Menu.Target)
            if ($tsrc) {
                $p = $Menu.Target.PointToScreen([System.Windows.Point]::new([double]$Menu.Anchor.X + [double]$Menu.Origin.X, [double]$Menu.Anchor.Y + [double]$Menu.Origin.Y))
                $d = $tsrc.CompositionTarget.TransformFromDevice.Transform($p)
                return @{ X = $d.X; Y = $d.Y }
            }
        }
    }
    catch { Write-Verbose $_.Exception.Message }
    return @{ X = 100.0; Y = 100.0 }
}

function Invoke-PieMenuTearOff {
    <#
    .SYNOPSIS Moves an open pie from its popup into a small borderless window that stays open (torn off).
    .DESCRIPTION Picks then return results without closing it; the hub or Esc closes it. Used by pin and the move handle.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu)
    if (-not $Menu.IsOpen -or $Menu.TornOff -or $Menu.Host -ne 'Popup') { return }
    $tl = Get-PieSurfaceScreenPoint $Menu
    $captured = $Menu.Surface.IsMouseCaptured
    $Menu.Host = 'Switching'
    $Menu.Popup.IsOpen = $false
    $Menu.Popup.Child = $null
    $w = New-Object System.Windows.Window
    $w.WindowStyle = [System.Windows.WindowStyle]::None
    $w.AllowsTransparency = $true
    $w.Background = [System.Windows.Media.Brushes]::Transparent
    $w.ShowInTaskbar = $false
    $w.ResizeMode = [System.Windows.ResizeMode]::NoResize
    $w.SizeToContent = [System.Windows.SizeToContent]::WidthAndHeight
    $w.Topmost = ConvertTo-PieBool $Menu.Settings.TearOffTopmost
    $w.Title = [string]$Menu.Name
    if ($Menu.Owner -and $Menu.Owner.IsVisible) { $w.Owner = $Menu.Owner }
    $w.Content = $Menu.Surface
    $w.Tag = $Menu
    $w.Add_Closed({ param($sender, $e) $m = $sender.Tag; if ($m.IsOpen -and $m.Host -eq 'Window' -and $m.Window -eq $sender) { $m.Window = $null; Close-PieMenuFromOutside $m } })
    $Menu.Window = $w
    $Menu.Host = 'Window'
    $Menu.TornOff = $true
    $Menu.Session.Persistent = $true
    $Menu.Anchor = @{ X = $tl.X - [double]$Menu.Origin.X; Y = $tl.Y - [double]$Menu.Origin.Y }
    $w.WindowStartupLocation = [System.Windows.WindowStartupLocation]::Manual
    Update-PieHostPosition $Menu
    $w.Show()
    if (-not $Menu.InjectOnly -and ($captured -or $Menu.Pointer.Mode -eq 'Move')) { [void]$Menu.Surface.CaptureMouse() }
    [void]$Menu.Surface.Focus()
    $Menu.Pointer.FixedX = [double]$Menu.Pointer.LastX + [double]$Menu.Anchor.X + [double]$Menu.Origin.X
    $Menu.Pointer.FixedY = [double]$Menu.Pointer.LastY + [double]$Menu.Anchor.Y + [double]$Menu.Origin.Y
    Update-PieMenuStyles $Menu
}

function Switch-PieMenuPin {
    <# .SYNOPSIS Pins an open menu (it tears off in place and stays open) or unpins it (it closes). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu)
    if (-not $Menu.IsOpen) { return }
    if ($Menu.Pinned) {
        $Menu.Pinned = $false
        $Menu.Session.Persistent = $false
        Complete-PieOutcome -Menu $Menu -Outcome (Invoke-PieAction -Session $Menu.Session -Action Cancel -Gesture 'Unpin')
        return
    }
    Invoke-PieMenuTearOff $Menu
    $Menu.Pinned = $true
    Update-PieMenuStyles $Menu
}

function Switch-PiePin { param($Menu) Switch-PieMenuPin -Menu $Menu }
function Invoke-PieTearOff { param($Menu) Invoke-PieMenuTearOff -Menu $Menu }

# ---- Registering targets ----------------------------------------------------------------------------

function Register-PieMenu {
    <#
    .SYNOPSIS Opens the menu on Target with its OpenGesture (default: right click), instead of Target's ContextMenu.
    .DESCRIPTION
        -AvoidBounds is an optional scriptblock { param($Point) ... } returning a Rect (Target coordinates)
        of the data under the pointer; Auto cascades keep clear of it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [Parameter(Mandatory)][System.Windows.UIElement]$Target, [scriptblock]$AvoidBounds)
    $first = -not $Script:Registered.ContainsKey($Target)
    $Script:Registered[$Target] = $Menu
    $Menu.Target = $Target
    $Menu.AvoidProvider = $AvoidBounds
    if ($first) {
        $Target.AddHandler([System.Windows.UIElement]::MouseDownEvent,
            [System.Windows.Input.MouseButtonEventHandler] { param($sender, $e) Receive-PieTargetMouse $sender $e 'Down' }, $true)
        $Target.AddHandler([System.Windows.UIElement]::MouseUpEvent,
            [System.Windows.Input.MouseButtonEventHandler] { param($sender, $e) Receive-PieTargetMouse $sender $e 'Up' }, $true)
        $Target.AddHandler([System.Windows.FrameworkElement]::ContextMenuOpeningEvent,
            [System.Windows.Controls.ContextMenuEventHandler] {
                param($sender, $e)
                $m = $Script:Registered[$sender]
                if ($m -and $m.SuppressContextMenu) { $e.Handled = $true; $m.SuppressContextMenu = $false }
            }, $true)
    }
}

function Unregister-PieMenu {
    <# .SYNOPSIS Stops opening a menu on Target. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Windows.UIElement]$Target)
    $Script:Registered[$Target] = $null
}

function Receive-PieTargetMouse {
    param($Target, $MouseArgs, [string]$Kind)
    $m = $Script:Registered[$Target]
    if (-not $m) { return }
    $s = $m.Settings
    $g = ConvertFrom-PieGesture -Gesture ([string]$s.OpenGesture)
    if (-not $g -or $g.None -or $g.Wheel) { return }
    $btn = [string]$MouseArgs.ChangedButton
    if ($btn -eq 'XButton1') { $btn = 'X1' } elseif ($btn -eq 'XButton2') { $btn = 'X2' }
    if ($btn -ne $g.Button) { return }
    $mods = [System.Windows.Input.Keyboard]::Modifiers
    if ((($mods -band [System.Windows.Input.ModifierKeys]::Control) -ne 0) -ne $g.Ctrl) { return }
    if ((($mods -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0) -ne $g.Shift) { return }
    if ((($mods -band [System.Windows.Input.ModifierKeys]::Alt) -ne 0) -ne $g.Alt) { return }
    $pos = $MouseArgs.GetPosition($Target)
    $avoid = $null
    if ($m.AvoidProvider) { try { $avoid = & $m.AvoidProvider $pos } catch { $avoid = $null } }
    $open = $false
    if ([string]$s.OpenMode -eq 'PressDragRelease') {
        if ($Kind -eq 'Down') { Show-PieMenu -Menu $m -Target $Target -At $pos -AvoidBounds $avoid -PressButton $btn; $open = $true }
    }
    elseif ($g.Action -eq 'Click') { if ($Kind -eq 'Up') { Show-PieMenu -Menu $m -Target $Target -At $pos -AvoidBounds $avoid; $open = $true } }
    elseif ($g.Action -eq 'DoubleClick') { if ($Kind -eq 'Down' -and $MouseArgs.ClickCount -eq 2) { Show-PieMenu -Menu $m -Target $Target -At $pos -AvoidBounds $avoid; $open = $true } }
    elseif ($Kind -eq 'Down') { Show-PieMenu -Menu $m -Target $Target -At $pos -AvoidBounds $avoid; $open = $true }
    if ($open) {
        if ($btn -eq 'Right') { $m.SuppressContextMenu = $true }
        $MouseArgs.Handled = $true
    }
}

# ---- Snapshots and automation ------------------------------------------------------------------------

function Get-PieMenuPoint {
    <#
    .SYNOPSIS Surface point of a wedge (by Path) or of a level's hub, for automation with Invoke-PiePointer.
    .DESCRIPTION -Radius picks the distance from that level's center (default: the middle of the ring).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [string]$Path = '', [switch]$Hub, [int]$Level = -1, [double]$Radius = -1)
    $n = $Menu.Levels.Count
    if ($n -eq 0) { return $null }
    if ($Hub) {
        $i = $n - 1
        if ($Level -ge 0) { $i = $Level }
        $lv = $Menu.Levels[$i]
        return @{ X = $lv.Left + $lv.Layout.CenterX; Y = $lv.Top + $lv.Layout.CenterY }
    }
    for ($i = $n - 1; $i -ge 0; $i--) {
        if ($Level -ge 0 -and $i -ne $Level) { continue }
        $lv = $Menu.Levels[$i]
        $w = Find-PieLayoutWedge $lv.Layout $Path
        if (-not $w) { continue }
        $r = ($w.Inner + $w.Outer) / 2
        if ($Radius -ge 0) { $r = $Radius }
        $a = $w.Mid * [Math]::PI / 180
        return @{ X = $lv.Left + $lv.Layout.CenterX + $r * [Math]::Cos($a); Y = $lv.Top + $lv.Layout.CenterY + $r * [Math]::Sin($a) }
    }
    return $null
}

function Save-PieMenuSnapshot {
    <#
    .SYNOPSIS Renders a menu level to a PNG file (no window needed): -ParentPath, -HoverPath, -ExpandedPath.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Menu, [Parameter(Mandatory)][string]$Path,
        [string]$ParentPath = '', [string]$HoverPath = '', [string]$ExpandedPath = '', [string]$Background = '', [double]$Scale = 1.0
    )
    Assert-PieSta
    $canvas = Get-PieMenuVisual -Menu $Menu -ParentPath $ParentPath -HoverPath $HoverPath -ExpandedPath $ExpandedPath
    $grid = New-Object System.Windows.Controls.Grid
    if ($Background) { $grid.Background = ConvertTo-PieBrush $Background }
    [void]$grid.Children.Add($canvas)
    $grid.Opacity = [double]$Menu.Settings.MenuOpacity
    if ($Scale -ne 1.0) { $grid.LayoutTransform = New-Object System.Windows.Media.ScaleTransform ($Scale, $Scale) }
    $w = [int][Math]::Ceiling($canvas.Width * $Scale)
    $h = [int][Math]::Ceiling($canvas.Height * $Scale)
    $grid.Measure([System.Windows.Size]::new($w, $h))
    $grid.Arrange([System.Windows.Rect]::new(0, 0, $w, $h))
    $grid.UpdateLayout()
    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ($w, $h, 96.0, 96.0, [System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($grid)
    $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $fs = [IO.File]::Create($Path)
    try { $enc.Save($fs) } finally { $fs.Dispose() }
    $grid.Children.Clear()
    return $Path
}

function Get-PieMenuVisual {
    <#
    .SYNOPSIS A detached canvas showing one level of the menu (not interactive), for images, printing or XAML export.
    .DESCRIPTION The canvas carries no PowerShell objects in its Tag properties, so XamlWriter can save it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [string]$ParentPath = '', [string]$HoverPath = '', [string]$ExpandedPath = '')
    Assert-PieSta
    $hadSession = $Menu.Session
    if (-not $Menu.Session) { $Menu.Session = New-PieSession -Model $Menu.Model -Settings $Menu.Settings -States $Menu.States }
    try {
        $spec = [ordered]@{ Key = 'snapshot'; ParentPath = $ParentPath; ExpandedPath = $ExpandedPath; ExpandedAngle = [double]::NaN; ExpandedSweep = 0.0
                            Diameter = [double]$Menu.Diameter; CenterX = 0.0; CenterY = 0.0; IsRoot = $true; InnerLocked = $false }
        $lv = New-PieLevelVisual -Menu $Menu -Spec $spec
        $saved = @($Menu.HoverPath, $Menu.HoverLevel)
        $Menu.HoverPath = $HoverPath
        $Menu.HoverLevel = $lv
        try { Update-PieLevelStyle -Menu $Menu -Level $lv -IsTop $true }
        finally { $Menu.HoverPath = $saved[0]; $Menu.HoverLevel = $saved[1] }
    }
    finally { if (-not $hadSession) { $Menu.Session = $null } }
    $canvas = $lv.Canvas
    $canvas.Tag = $null
    foreach ($child in $canvas.Children) { if ($child -is [System.Windows.FrameworkElement]) { $child.Tag = $null } }
    return $canvas
}

# ---- Standard ContextMenu renderer and adapter ---------------------------------------------------------

function ConvertTo-PieAccessHeader {
    # Label for a MenuItem header: underscores doubled, '_' before the access key letter.
    param($Node)
    $label = ([string]$Node.Label).Replace('_', '__')
    $key = [string]$Node.AccessKey
    if (-not $key) { return $label }
    $i = $label.IndexOf($key.Substring(0, 1), [StringComparison]::OrdinalIgnoreCase)
    if ($i -lt 0) { return "$label (_$($key.Substring(0, 1)))" }
    return $label.Insert($i, '_')
}

function New-PieMenuItem {
    param($Menu, $Node)
    $mi = New-Object System.Windows.Controls.MenuItem
    $mi.Header = ConvertTo-PieAccessHeader $Node
    $mi.Tag = @{ Menu = $Menu; Path = [string]$Node.Path }
    $mi.IsEnabled = [bool]$Node.Enabled -and $Node.Kind -ne 'Label'
    if ($Node.Shortcut) { $mi.InputGestureText = [string]$Node.Shortcut }
    if ($Node.Hint) { $mi.ToolTip = [string]$Node.Hint }
    [System.Windows.Automation.AutomationProperties]::SetName($mi, [string]$Node.Label)
    $icon = ConvertTo-PieIconText ([string]$Node.Icon)
    if ($icon) {
        $font = [string]$Menu.Settings.IconFont
        if ($Node.IconFont) { $font = [string]$Node.IconFont }
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = $icon
        $t.FontFamily = New-Object System.Windows.Media.FontFamily $font
        $t.FontSize = 14
        $t.TextAlignment = [System.Windows.TextAlignment]::Center
        $mi.Icon = $t
    }
    elseif ($Node.Color) {
        $sw = New-Object System.Windows.Shapes.Rectangle
        $sw.Width = 12; $sw.Height = 12
        $sw.Fill = ConvertTo-PieBrush ([string]$Node.Color)
        $mi.Icon = $sw
    }
    if ($Node.Kind -eq 'Toggle' -or $Node.Kind -eq 'Radio') {
        $mi.IsChecked = Test-PieItemChecked -Session $Menu.Session -Node $Node
        $mi.StaysOpenOnClick = (ConvertTo-PieBool $Menu.Settings.StaysOpenOnToggle) -or [bool]$Node.StaysOpen
    }
    elseif ($Node.Kind -ne 'Submenu') {
        $mi.StaysOpenOnClick = [bool]$Node.StaysOpen -or [string]$Menu.Settings.SelectionMode -eq 'Multiple'
        if ([string]$Menu.Settings.SelectionMode -eq 'Multiple') { $mi.IsChecked = Test-PieItemSelected -Session $Menu.Session -Node $Node }
    }
    if ($Node.Kind -eq 'Submenu') {
        foreach ($c in @(Get-PieMenuLevel -Model $Menu.Model -Path $Node.Path)) { [void]$mi.Items.Add((New-PieMenuItem $Menu $c)) }
    }
    elseif ($Node.Kind -ne 'Label') {
        $mi.Add_Click({ param($sender, $e) Receive-PieMenuItemClick $sender $e })
    }
    return $mi
}

function Update-PieContextMenuChecks {
    param($Menu, $Items)
    foreach ($mi in $Items) {
        if ($mi -isnot [System.Windows.Controls.MenuItem]) { continue }
        $node = $Menu.Model.ByPath[[string]$mi.Tag.Path]
        if ($node -and ($node.Kind -eq 'Toggle' -or $node.Kind -eq 'Radio')) { $mi.IsChecked = Test-PieItemChecked -Session $Menu.Session -Node $node }
        elseif ($node -and [string]$Menu.Settings.SelectionMode -eq 'Multiple' -and $node.Kind -ne 'Submenu') { $mi.IsChecked = Test-PieItemSelected -Session $Menu.Session -Node $node }
        if ($mi.Items.Count -gt 0) { Update-PieContextMenuChecks -Menu $Menu -Items $mi.Items }
    }
}

function Receive-PieMenuItemClick {
    param($Item, $ClickArgs)
    $ctx = $Item.Tag
    $m = $ctx.Menu
    if (-not $m.Session -or $m.Session.Closed) { return }
    $node = $m.Model.ByPath[$ctx.Path]
    $o = Invoke-PieAction -Session $m.Session -Action Activate -Node $node -Gesture 'MenuClick'
    if ($m.ContextMenu) { Update-PieContextMenuChecks -Menu $m -Items $m.ContextMenu.Items }
    Complete-PieOutcome -Menu $m -Outcome $o
    $ClickArgs.Handled = $true
}

function ConvertTo-PieContextMenu {
    <#
    .SYNOPSIS Builds a standard WPF ContextMenu for a pie menu's model; picks use the same session, so
              results match the pie (Renderer = 'ContextMenu'). Multi-select menus get a Done item.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu)
    if (-not $Menu.Session) {
        $cb = $Menu.Callbacks
        $Menu.Session = New-PieSession -Model $Menu.Model -Settings $Menu.Settings -Renderer 'ContextMenu' -States $Menu.States `
            -OnInvoke $cb.OnInvoke -OnToggle $cb.OnToggle -OnValue $cb.OnValue -OnCancel $cb.OnCancel -OnClosed $cb.OnClosed
    }
    $cm = New-Object System.Windows.Controls.ContextMenu
    $cm.Tag = $Menu
    foreach ($n in @(Get-PieMenuLevel -Model $Menu.Model)) { [void]$cm.Items.Add((New-PieMenuItem $Menu $n)) }
    if ([string]$Menu.Settings.SelectionMode -eq 'Multiple') {
        [void]$cm.Items.Add((New-Object System.Windows.Controls.Separator))
        $done = New-Object System.Windows.Controls.MenuItem
        $done.Header = '_Done'
        $done.Tag = $Menu
        $done.Add_Click({
            param($sender, $e)
            $m = $sender.Tag
            if ($m.Session -and -not $m.Session.Closed) { Complete-PieOutcome -Menu $m -Outcome (Invoke-PieAction -Session $m.Session -Action CommitMulti -Gesture 'MenuDone') }
        })
        [void]$cm.Items.Add($done)
    }
    $cm.Add_Closed({ param($sender, $e) $m = $sender.Tag; if ($m.IsOpen -and $m.Host -eq 'ContextMenu') { Close-PieMenuFromOutside $m } })
    return $cm
}

function Show-PieContextMenu {
    <# .SYNOPSIS Shows the menu's model as a standard ContextMenu at the mouse; -Wait returns the result. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Menu, [System.Windows.UIElement]$Target, [switch]$Wait)
    if ($Menu.IsOpen) { Hide-PieMenu -Menu $Menu }
    if (-not $Target) { $Target = $Menu.Target }
    $cb = $Menu.Callbacks
    $Menu.Session = New-PieSession -Model $Menu.Model -Settings $Menu.Settings -Renderer 'ContextMenu' -States $Menu.States `
        -OnInvoke $cb.OnInvoke -OnToggle $cb.OnToggle -OnValue $cb.OnValue -OnCancel $cb.OnCancel -OnClosed $cb.OnClosed
    $cm = ConvertTo-PieContextMenu -Menu $Menu
    $Menu.ContextMenu = $cm
    $Menu.Host = 'ContextMenu'
    $Menu.IsOpen = $true
    if ($Target) { $cm.PlacementTarget = $Target }
    $cm.Placement = [System.Windows.Controls.Primitives.PlacementMode]::MousePoint
    $cm.IsOpen = $true
    if ($Wait) {
        $Menu.Frame = New-Object System.Windows.Threading.DispatcherFrame
        [System.Windows.Threading.Dispatcher]::PushFrame($Menu.Frame)
        $Menu.Frame = $null
        return $Menu.Session.Result
    }
}

function Get-PieHeaderText {
    param($Header)
    if ($null -eq $Header) { return '' }
    if ($Header -is [string]) { return $Header }
    if ($Header -is [System.Windows.Controls.TextBlock]) { return $Header.Text }
    if ($Header -is [System.Windows.Controls.ContentControl]) { return (Get-PieHeaderText $Header.Content) }
    return [string]$Header
}

function ConvertFrom-PieWpfItems {
    param($Items)
    foreach ($x in $Items) {
        if ($x -isnot [System.Windows.Controls.MenuItem]) { continue }
        if ($x.Visibility -ne [System.Windows.Visibility]::Visible) { continue }
        $raw = Get-PieHeaderText $x.Header
        $access = ''
        $m = [regex]::Match($raw, '(?<!_)_([^_])')
        if ($m.Success) { $access = $m.Groups[1].Value }
        $label = ([regex]::Replace($raw, '(?<!_)_([^_])', '$1')).Replace('__', '_')
        $h = @{ Label = $label; Enabled = [bool]$x.IsEnabled; Tag = $x }
        if ($x.Name) { $h.Id = $x.Name }
        if ($access) { $h.AccessKey = $access }
        if ($x.InputGestureText) { $h.Shortcut = [string]$x.InputGestureText }
        if ($x.ToolTip -is [string]) { $h.Hint = [string]$x.ToolTip }
        if ($x.Icon -is [System.Windows.Controls.TextBlock]) { $h.Icon = $x.Icon.Text }
        if ($x.IsCheckable) { $h.Kind = 'Toggle'; $h.IsChecked = [bool]$x.IsChecked }
        if ($x.Items.Count -gt 0) { $h.Children = @(ConvertFrom-PieWpfItems $x.Items) }
        $h
    }
}

function ConvertFrom-WpfContextMenu {
    <#
    .SYNOPSIS Turns an existing ContextMenu (or Menu) into pie items. Each item keeps its MenuItem in Tag;
              pass the results to Invoke-PieWpfMenuItem to raise the original Click or run its Command.
    .EXAMPLE
        $items = ConvertFrom-WpfContextMenu $canvas.ContextMenu
        $pie = New-PieMenu -Items $items -OnInvoke { param($r) Invoke-PieWpfMenuItem $r } -OnToggle { param($r) Invoke-PieWpfMenuItem $r }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)][System.Windows.Controls.ItemsControl]$ContextMenu)
    ConvertFrom-PieWpfItems $ContextMenu.Items
}

function Invoke-PieWpfMenuItem {
    <# .SYNOPSIS Raises the Click event of the MenuItem behind a result (and runs its Command; syncs IsChecked). #>
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)]$Result)
    if (-not $Result -or -not $Result.Item) { return }
    $mi = $Result.Item.Tag
    if ($mi -isnot [System.Windows.Controls.MenuItem]) { return }
    if ($mi.IsCheckable -and $null -ne $Result.IsChecked) { $mi.IsChecked = [bool]$Result.IsChecked }
    $mi.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.MenuItem]::ClickEvent, $mi)))
    $cmd = $mi.Command
    if ($cmd -and $cmd.CanExecute($mi.CommandParameter)) { $cmd.Execute($mi.CommandParameter) }
}

Export-ModuleMember -Function @(
    'Get-PieMenuWpfVersion', 'New-PieMenu', 'Show-PieMenu', 'Hide-PieMenu', 'Register-PieMenu', 'Unregister-PieMenu',
    'Set-PieMenuSettings', 'Set-PieMenuTheme', 'Set-PieMenuDiameter', 'Move-PieMenu', 'Switch-PieMenuPin', 'Invoke-PieMenuTearOff',
    'Invoke-PiePointer', 'Invoke-PieKey', 'Get-PieMenuPoint', 'Save-PieMenuSnapshot', 'Get-PieMenuVisual',
    'ConvertTo-PieContextMenu', 'Show-PieContextMenu', 'ConvertFrom-WpfContextMenu', 'Invoke-PieWpfMenuItem',
    'ConvertFrom-PieResources', 'ConvertTo-PieBrush', 'ConvertTo-PieWpfColor', 'New-PieSectorGeometry'
)
