<#
.SYNOPSIS
    PieMenu demo: matrix transforms of a triangle, driven by a pie menu built on the pinned modules.

.DESCRIPTION
    Right-click the dark scene to open the pie.
      - Cascades: Rotate, Scale, Shear and Mirror open beside the pie (rest on them to open by hover).
      - View holds toggles, Fill holds radio colors, and Opacity takes its value from the distance to the center.
      - While the pie is open: right-drag moves it, Ctrl+Wheel resizes it, middle-click pins it,
        and holding the wheel button picks any color (angle = hue, distance = saturation).
      - Esc goes back one level, then closes.
    The toolbar switches the theme and cascade style, or shows the same menu as a standard context menu.
    Every result appears in the status line, in the same form whichever renderer produced it.

.PARAMETER SelfTest
    Builds the window, drives the menu through Invoke-PiePointer and checks the transforms, then exits
    with 0 (pass) or 1 (fail).

.EXAMPLE
    powershell -NoProfile -File .\Demo-PieMenu.ps1
.EXAMPLE
    pwsh -NoProfile -File .\Demo-PieMenu.ps1 -SelfTest
#>
[CmdletBinding()]
param([switch]$SelfTest)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    & (Get-Process -Id $PID).Path -NoProfile -STA -File $PSCommandPath @PSBoundParameters
    exit $LASTEXITCODE
}
& (Join-Path $PSScriptRoot 'Import-PieMenuModules.ps1') -Module Core, Wpf

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="PieMenu Demo - matrix transforms" Width="860" Height="660" Background="#E8EFF5"
        FontFamily="Segoe UI" FontSize="12" WindowStartupLocation="CenterScreen">
  <DockPanel>
    <Border DockPanel.Dock="Top" Background="#143248" Padding="14,10">
      <StackPanel>
        <TextBlock Text="PieMenu Demo" Foreground="White" FontSize="18" FontWeight="SemiBold"/>
        <TextBlock x:Name="Help" Foreground="#CFE3EE" TextWrapping="Wrap" Margin="0,4,0,0"
                   Text="Right-click the scene. Right-drag moves an open pie, Ctrl+Wheel resizes it, middle-click pins it, hold the wheel button for any color, Esc goes back."/>
      </StackPanel>
    </Border>
    <Border DockPanel.Dock="Top" Background="#D9E4EC" Padding="10,6">
      <StackPanel Orientation="Horizontal">
        <TextBlock Text="Theme" VerticalAlignment="Center" Margin="0,0,6,0"/>
        <ComboBox x:Name="ThemeBox" Width="190" ToolTip="Color theme of the pie"/>
        <TextBlock Text="Cascades" VerticalAlignment="Center" Margin="16,0,6,0"/>
        <ComboBox x:Name="CascadeBox" Width="90" ToolTip="Offset: a new pie beside the parent. Ring: an outer arc. Replace: in place.">
          <ComboBoxItem Content="Offset" IsSelected="True"/>
          <ComboBoxItem Content="Ring"/>
          <ComboBoxItem Content="Replace"/>
        </ComboBox>
        <CheckBox x:Name="StandardBox" Content="Standard context menu" VerticalAlignment="Center" Margin="16,0,0,0"
                  ToolTip="Show the same menu model as a regular WPF ContextMenu; results are identical"/>
        <Button x:Name="ResetButton" Content="Reset shape" Margin="16,0,0,0" Padding="10,2"/>
      </StackPanel>
    </Border>
    <Border DockPanel.Dock="Bottom" Background="#ECECEC" Padding="10,6">
      <TextBlock x:Name="Status" Text="Ready." TextWrapping="Wrap" FontFamily="Consolas"/>
    </Border>
    <Border Margin="14" Background="#111F2E" CornerRadius="6" ClipToBounds="True">
      <Canvas x:Name="Scene" Background="#111F2E" ClipToBounds="True">
        <Path x:Name="GridLines" Stroke="#24394D" StrokeThickness="1"/>
        <Path x:Name="Axes" Stroke="#5BD6E8" StrokeThickness="1.5" Opacity="0.7"/>
        <Polygon x:Name="Shape" Fill="#2BB3C0" Stroke="#F7FAFC" StrokeThickness="2" Points="0,-70 64,46 -64,46">
          <Polygon.RenderTransform><MatrixTransform x:Name="ShapeTransform"/></Polygon.RenderTransform>
        </Polygon>
      </Canvas>
    </Border>
  </DockPanel>
</Window>
'@

$window = [System.Windows.Markup.XamlReader]::Parse($xaml)
$ui = @{}
foreach ($n in @('Help', 'ThemeBox', 'CascadeBox', 'StandardBox', 'ResetButton', 'Status', 'Scene', 'GridLines', 'Axes', 'Shape', 'ShapeTransform')) { $ui[$n] = $window.FindName($n) }

# ---- Scene ---------------------------------------------------------------------------------------------

$Script:Matrix = [System.Windows.Media.Matrix]::Identity
$Script:Center = @{ X = 400.0; Y = 230.0 }

function Update-Scene {
    $scene = $ui.Scene
    $w = [Math]::Max(200, $scene.ActualWidth)
    $h = [Math]::Max(200, $scene.ActualHeight)
    $Script:Center = @{ X = $w / 2; Y = $h / 2 }
    $g = New-Object System.Windows.Media.StreamGeometry
    $ctx = $g.Open()
    for ($x = ($w / 2) % 40; $x -lt $w; $x += 40) { $ctx.BeginFigure([System.Windows.Point]::new($x, 0), $false, $false); $ctx.LineTo([System.Windows.Point]::new($x, $h), $true, $false) }
    for ($y = ($h / 2) % 40; $y -lt $h; $y += 40) { $ctx.BeginFigure([System.Windows.Point]::new(0, $y), $false, $false); $ctx.LineTo([System.Windows.Point]::new($w, $y), $true, $false) }
    $ctx.Close()
    $ui.GridLines.Data = $g
    $a = New-Object System.Windows.Media.StreamGeometry
    $ctx = $a.Open()
    $ctx.BeginFigure([System.Windows.Point]::new(0, $h / 2), $false, $false); $ctx.LineTo([System.Windows.Point]::new($w, $h / 2), $true, $false)
    $ctx.BeginFigure([System.Windows.Point]::new($w / 2, 0), $false, $false); $ctx.LineTo([System.Windows.Point]::new($w / 2, $h), $true, $false)
    $ctx.Close()
    $ui.Axes.Data = $a
    Update-ShapeTransform
}

function Update-ShapeTransform {
    $m = $Script:Matrix
    $m.Translate($Script:Center.X, $Script:Center.Y)
    $ui.ShapeTransform.Matrix = $m
}

function Invoke-MatrixStep {
    # Applies one operation to the shape's matrix (about the shape's own origin).
    param([string]$Path)
    $m = $Script:Matrix
    switch -Regex ($Path) {
        '^Rotate/([+-]\d+)$' { $m.Rotate([double]$Matches[1]) }
        '^Scale/Up$'   { $m.Scale(1.25, 1.25) }
        '^Scale/Down$' { $m.Scale(0.8, 0.8) }
        '^Scale/Wide$' { $m.Scale(1.25, 1) }
        '^Scale/Tall$' { $m.Scale(1, 1.25) }
        '^Shear/Left$' { $m.Skew(-14, 0) }
        '^Shear/Right$' { $m.Skew(14, 0) }
        '^Shear/Up$'   { $m.Skew(0, -14) }
        '^Shear/Down$' { $m.Skew(0, 14) }
        '^Mirror/X$'   { $m.Scale(-1, 1) }
        '^Mirror/Y$'   { $m.Scale(1, -1) }
        '^Reset$'      { $m = [System.Windows.Media.Matrix]::Identity }
        default { return $false }
    }
    $Script:Matrix = $m
    Update-ShapeTransform
    return $true
}

function Format-Result {
    param($r)
    $v = ''
    if ($null -ne $r.Value) {
        if ($r.Value -is [System.Collections.IDictionary]) { $v = ' value=' + (($r.Value.Keys | ForEach-Object { '{0}={1}' -f $_, $r.Value[$_] }) -join ' ') }
        else { $v = ' value={0:N2}' -f [double]$r.Value }
    }
    $d = ''
    if ($null -ne $r.Distance) { $d = ' distance={0:N2}' -f $r.Distance }
    $m = $Script:Matrix
    '{0} {1} "{2}"{3}{4}  [{5}]  matrix=({6:N2} {7:N2} {8:N2} {9:N2})' -f $r.Kind, $r.Path, $r.Label, $v, $d, $r.Renderer, $m.M11, $m.M12, $m.M21, $m.M22
}

function Set-Status { param([string]$Text) $ui.Status.Text = $Text }

# ---- The pie menu --------------------------------------------------------------------------------------

$preset = Get-PieMenuPreset -Name Transform
$Script:Pie = New-PieMenu -Items $preset.Items -Settings @($preset.Settings, @{ Name = 'DemoMenu' }) `
    -OnInvoke {
        param($r)
        if ($r.Kind -eq 'Value' -and $r.Path -eq 'Opacity') { $ui.Shape.Opacity = [double]$r.Value }
        elseif ($r.Kind -eq 'Value' -and $r.Value -is [System.Collections.IDictionary] -and $r.Value.Contains('Color')) {
            $ui.Shape.Fill = ConvertTo-PieBrush ([string]$r.Value.Color)
        }
        else { [void](Invoke-MatrixStep $r.Path) }
        Set-Status (Format-Result $r)
    } `
    -OnToggle {
        param($r)
        switch ($r.Path) {
            'View/Grid' { if ($r.IsChecked) { $ui.GridLines.Visibility = 'Visible' } else { $ui.GridLines.Visibility = 'Collapsed' } }
            'View/Axes' { if ($r.IsChecked) { $ui.Axes.Visibility = 'Visible' } else { $ui.Axes.Visibility = 'Collapsed' } }
        }
        if ($r.Kind -eq 'Radio' -and $r.Item.Color) { $ui.Shape.Fill = ConvertTo-PieBrush ([string]$r.Item.Color) }
        Set-Status (Format-Result $r)
    } `
    -OnValue {
        param($r)
        if ($r.Value -is [System.Collections.IDictionary] -and $r.Value.Contains('Color')) { $ui.Shape.Fill = ConvertTo-PieBrush ([string]$r.Value.Color) }
    } `
    -OnCancel { param($r) Set-Status ('Cancelled  [{0}]' -f $r.Renderer) }

# Auto cascades keep clear of the shape, so the menu never covers what it changes.
Register-PieMenu -Menu $Script:Pie -Target $ui.Scene -AvoidBounds {
    param($Point)
    $b = $ui.Shape.RenderTransform.TransformBounds($ui.Shape.RenderedGeometry.Bounds)
    [System.Windows.Rect]::new($b.X - 8, $b.Y - 8, $b.Width + 16, $b.Height + 16)
}

foreach ($t in (Get-PieMenuBundle -Kind Themes)) {
    $item = New-Object System.Windows.Controls.ComboBoxItem
    $item.Content = (Get-PieMenuBundle -Kind Themes -Name $t).Label
    $item.Tag = $t
    [void]$ui.ThemeBox.Items.Add($item)
    if ($t -eq 'Default') { $ui.ThemeBox.SelectedItem = $item }
}
$ui.ThemeBox.Add_SelectionChanged({ Set-PieMenuTheme -Menu $Script:Pie -Theme ([string]$ui.ThemeBox.SelectedItem.Tag) })
$ui.CascadeBox.Add_SelectionChanged({ Set-PieMenuSettings -Menu $Script:Pie -Settings @{ CascadeMode = [string]$ui.CascadeBox.SelectedItem.Content } })
$ui.StandardBox.Add_Click({
    $r = 'Pie'
    if ($ui.StandardBox.IsChecked) { $r = 'ContextMenu' }
    Set-PieMenuSettings -Menu $Script:Pie -Settings @{ Renderer = $r }
})
$ui.ResetButton.Add_Click({ [void](Invoke-MatrixStep 'Reset'); $ui.Shape.Opacity = 1; Set-Status 'Shape reset.' })
$ui.Scene.Add_SizeChanged({ Update-Scene })

# ---- Self-test ----------------------------------------------------------------------------------------

if ($SelfTest) {
    $errors = New-Object System.Collections.ArrayList
    $check = { param([bool]$Ok, [string]$What) if (-not $Ok) { [void]$errors.Add($What) } }
    $pump = {
        param([int]$Ms = 0)
        $end = [DateTime]::Now.AddMilliseconds($Ms)
        do { [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([Action] { }, [System.Windows.Threading.DispatcherPriority]::Background); if ($Ms) { Start-Sleep -Milliseconds 10 } }
        while ([DateTime]::Now -lt $end)
    }
    $pie = $Script:Pie
    $pie.InjectOnly = $true
    $pie.OnError = { param($e) [void]$errors.Add("callback: $($e.Exception.Message)") }
    $click = {
        param([string]$Path, [switch]$Hub)
        if ($Hub) { $p = Get-PieMenuPoint -Menu $pie -Hub } else { $p = Get-PieMenuPoint -Menu $pie -Path $Path }
        if (-not $p) { [void]$errors.Add("no wedge $Path"); return }
        Invoke-PiePointer -Menu $pie -Action Move -X $p.X -Y $p.Y
        Invoke-PiePointer -Menu $pie -Action Down -X $p.X -Y $p.Y -Button Left
        Invoke-PiePointer -Menu $pie -Action Up -X $p.X -Y $p.Y -Button Left
        & $pump
    }
    $open = { Show-PieMenu -Menu $pie -Target $ui.Scene -At ([System.Windows.Point]::new(200, 140)); & $pump }
    try {
        $window.Show()
        & $pump 150
        & $check ((Get-PieMenuCoreVersion) -eq (Import-PowerShellDataFile (Join-Path $PSScriptRoot 'PieMenu.Versions.psd1'))['PieMenu.Core']) 'pinned Core version'
        Set-PieMenuSettings -Menu $pie -Settings @{ HoverOpen = $false; Animation = 'None' }
        & $open; & $click 'Rotate'; & $click 'Rotate/+45'
        & $check ([Math]::Abs($Script:Matrix.M11 - [Math]::Cos([Math]::PI / 4)) -lt 1e-6) 'rotate +45'
        & $check ($ui.Status.Text -like 'Command Rotate/+45*') "status: $($ui.Status.Text)"
        & $open; & $click 'View'; & $click 'View/Grid'
        & $check ($ui.GridLines.Visibility -eq 'Collapsed') 'grid toggled off'
        & $check ($pie.IsOpen) 'toggles keep the menu open'
        [void](Invoke-PieKey -Menu $pie -Key Escape); [void](Invoke-PieKey -Menu $pie -Key Escape)
        & $check (-not $pie.IsOpen) 'Esc twice closes'
        & $open; & $click 'Fill'; & $click 'Fill/Rose'
        & $check ($ui.Shape.Fill.Color.ToString() -eq '#FFE0607E') "fill rose: $($ui.Shape.Fill)"
        Hide-PieMenu -Menu $pie
        & $open
        $op = Get-PieMenuPoint -Menu $pie -Path 'Opacity' -Radius ($pie.Levels[0].Layout.HubRadius + 0.5 * ($pie.Levels[0].Layout.OuterRadius - $pie.Levels[0].Layout.HubRadius))
        Invoke-PiePointer -Menu $pie -Action Down -X $op.X -Y $op.Y -Button Left
        Invoke-PiePointer -Menu $pie -Action Up -X $op.X -Y $op.Y -Button Left
        & $check ([Math]::Abs($ui.Shape.Opacity - 0.6) -lt 0.02) "opacity by distance: $($ui.Shape.Opacity)"
        & $open
        $c = Get-PieMenuPoint -Menu $pie -Hub
        Invoke-PiePointer -Menu $pie -Action Down -X $c.X -Y $c.Y -Button Middle
        Invoke-PiePointer -Menu $pie -Action Hold -X $c.X -Y $c.Y -Button Middle
        $edge = @{ X = $c.X + $pie.Levels[0].Layout.OuterRadius; Y = $c.Y }
        Invoke-PiePointer -Menu $pie -Action Move -X $edge.X -Y $edge.Y
        Invoke-PiePointer -Menu $pie -Action Up -X $edge.X -Y $edge.Y -Button Middle
        & $check ($ui.Shape.Fill.Color.ToString() -eq '#FF80FF00') "wheel-hold color: $($ui.Shape.Fill)"
        $ui.StandardBox.IsChecked = $true
        $ui.StandardBox.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        Show-PieMenu -Menu $pie -Target $ui.Scene
        & $pump
        $mirror = @($pie.ContextMenu.Items | Where-Object { $_ -is [System.Windows.Controls.MenuItem] -and $_.Tag.Path -eq 'Mirror' })[0]
        $mx = @($mirror.Items | Where-Object { $_.Tag.Path -eq 'Mirror/X' })[0]
        $before = $Script:Matrix.M11
        $mx.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.MenuItem]::ClickEvent, $mx)))
        & $pump
        & $check ([Math]::Abs($Script:Matrix.M11 + $before) -lt 1e-6) 'mirror via the standard context menu'
        & $check ($ui.Status.Text -like '*`[ContextMenu`]*') "renderer in status: $($ui.Status.Text)"
        $ui.StandardBox.IsChecked = $false
        $ui.StandardBox.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        & $open; & $click 'Reset'
        & $check ($Script:Matrix.IsIdentity) 'reset'
        foreach ($t in @('Dark', 'HighContrast', 'Ocean')) { $ui.ThemeBox.SelectedItem = @($ui.ThemeBox.Items | Where-Object { $_.Tag -eq $t })[0]; & $open; & $pump; Hide-PieMenu -Menu $pie }
        & $check ([string]$pie.Settings.Theme -eq 'Ocean') 'theme switch'
    }
    catch { [void]$errors.Add("exception: $($_.Exception.Message) [line $($_.InvocationInfo.ScriptLineNumber)]") }
    finally { try { Hide-PieMenu -Menu $pie } catch { }; $window.Close() }
    $ver = $PSVersionTable.PSVersion.ToString()
    if ($errors.Count -eq 0) { Write-Host "DEMO SELFTEST OK (PowerShell $ver)" -ForegroundColor Green; exit 0 }
    foreach ($e in $errors) { Write-Host "FAIL  $e" -ForegroundColor Red }
    Write-Host "DEMO SELFTEST FAILED errors=$($errors.Count) (PowerShell $ver)" -ForegroundColor Red
    exit 1
}

[void]$window.ShowDialog()
