#requires -Version 5.1
<#
    Demo of the portable MyPieMenu PowerShell WPF module.
    Right-click the grid or press the button to open six pie-shaped commands.
    The commands apply real WPF 2D matrix transformations to a triangle.
    Run with: powershell.exe -NoProfile -STA -File .\Demo-MyPieMenu.ps1
         or: pwsh.exe -NoProfile -STA -File .\Demo-MyPieMenu.ps1
#>
Set-StrictMode -Version 2.0
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Import-Module (Join-Path $PSScriptRoot 'MyPieMenu.psm1') -Force

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="MyPieMenu - WPF Radial Menu and Linear Algebra Demo"
        Width="850" Height="680" MinWidth="760" MinHeight="630"
        WindowStartupLocation="CenterScreen" Background="#E8EFF5">
  <DockPanel>
    <Border DockPanel.Dock="Top" Background="#143248" Padding="18">
      <StackPanel>
        <TextBlock Foreground="White" FontWeight="Bold" FontSize="22" Text="PIE MENU + MATRIX TRANSFORMS"/>
        <TextBlock Foreground="#C8E4F1" FontSize="13" Margin="0,5,0,0"
                   Text="Right-click anywhere in the plot, or use the Open Pie Menu button."/>
      </StackPanel>
    </Border>
    <StackPanel DockPanel.Dock="Bottom" Orientation="Vertical" Background="#FFFFFF" Margin="10" >
      <TextBlock Name="Status" Margin="10,9,10,3" FontSize="14"
                 Text="Ready. Right-click the dark canvas to choose a transformation." />
      <TextBox Name="MatrixView" Margin="10,2,10,10" FontFamily="Consolas" FontSize="13"
               IsReadOnly="True" Background="#F0F5FA" BorderThickness="0" Height="48" />
    </StackPanel>
    <Grid Margin="10">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto" />
        <RowDefinition Height="*" />
      </Grid.RowDefinitions>
      <StackPanel Grid.Row="0" Orientation="Horizontal" Margin="4,0,0,7">
        <Button Name="OpenMenu" Content="Open Pie Menu" Padding="16,7" Margin="0,0,12,0"/>
        <TextBlock VerticalAlignment="Center" Foreground="#465B6A" Text="Rotate  |  Scale  |  Shear  |  Mirror  |  Move  |  Reset"/>
      </StackPanel>
      <Border Grid.Row="1" BorderBrush="#496173" BorderThickness="1" CornerRadius="5" Background="#111F2E">
        <Canvas Name="Scene" Width="620" Height="460" Background="#111F2E"/>
      </Border>
    </Grid>
  </DockPanel>
</Window>
'@
$reader = [System.Xml.XmlNodeReader]::new($xaml)
$window = [System.Windows.Markup.XamlReader]::Load($reader)
$scene = $window.FindName('Scene')
$status = $window.FindName('Status')
$matrixView = $window.FindName('MatrixView')
$openButton = $window.FindName('OpenMenu')

# Draw a reusable coordinate grid to make matrix effects visible.
for ($x = 0; $x -le 620; $x += 40) {
    $line = [System.Windows.Shapes.Line]::new()
    $line.X1 = $x; $line.Y1 = 0; $line.X2 = $x; $line.Y2 = 460
    $line.Stroke = [System.Windows.Media.Brushes]::SlateGray
    $line.Opacity = 0.25
    [void] $scene.Children.Add($line)
}
for ($y = 0; $y -le 460; $y += 40) {
    $line = [System.Windows.Shapes.Line]::new()
    $line.X1 = 0; $line.Y1 = $y; $line.X2 = 620; $line.Y2 = $y
    $line.Stroke = [System.Windows.Media.Brushes]::SlateGray
    $line.Opacity = 0.25
    [void] $scene.Children.Add($line)
}
foreach ($coordinates in @(@(0,240,620,240),@(300,0,300,460))) {
    $axis = [System.Windows.Shapes.Line]::new()
    $axis.X1 = $coordinates[0]; $axis.Y1 = $coordinates[1]
    $axis.X2 = $coordinates[2]; $axis.Y2 = $coordinates[3]
    $axis.Stroke = [System.Windows.Media.Brushes]::LightSteelBlue
    $axis.StrokeThickness = 2.0
    $axis.Opacity = 0.7
    [void] $scene.Children.Add($axis)
}

$polygon = [System.Windows.Shapes.Polygon]::new()
$polygon.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#4DC5DA')
$polygon.Stroke = [System.Windows.Media.Brushes]::White
$polygon.StrokeThickness = 2.2
[void] $scene.Children.Add($polygon)

$state = @{
    Transform = [System.Windows.Media.Matrix]::Identity
    OriginalPoints = @(
        [System.Windows.Point]::new(240,280),
        [System.Windows.Point]::new(355,280),
        [System.Windows.Point]::new(300,170)
    )
    Polygon = $polygon
    MatrixView = $matrixView
    Status = $status
}

$redraw = {
    $points = [System.Windows.Media.PointCollection]::new()
    foreach ($point in $state.OriginalPoints) {
        [void] $points.Add($state.Transform.Transform($point))
    }
    $state.Polygon.Points = $points
    $m = $state.Transform
    $state.MatrixView.Text = ('WPF row-vector affine matrix:  [ {0,7:N3}  {1,7:N3}  0 ]  [ {2,7:N3}  {3,7:N3}  0 ]  [ {4,7:N3}  {5,7:N3}  1 ]' -f `
        $m.M11,$m.M12,$m.M21,$m.M22,$m.OffsetX,$m.OffsetY)
}.GetNewClosure()

$onInvoke = {
    param($item)
    $m = $state.Transform  # Matrix is a struct; modify a local copy, then assign back.
    switch ($item.Id) {
        'rotate' { $m.RotateAt(15.0, 300.0, 240.0) }
        'scale'  { $m.ScaleAt(1.20, 1.20, 300.0, 240.0) }
        'shear'  { $m.SkewAt(12.0, 0.0, 300.0, 240.0) }
        'mirror' { $m.ScaleAt(-1.0, 1.0, 300.0, 240.0) }
        'move'   { $m.Translate(20.0, 0.0) }
        'reset'  { $m = [System.Windows.Media.Matrix]::Identity }
    }
    $state.Transform = $m
    & $redraw
    $state.Status.Text = ('Selected: {0}.  Right-click to keep experimenting.' -f $item.Label)
}.GetNewClosure()

$menu = New-MyPieMenu -Diameter 308 -InnerRadius 53 -GapDegrees 3 -Items @(
    @{ Id='rotate'; Label='Rotate +15'; Hint='Rotate the triangle 15 degrees around its center.' }
    @{ Id='scale';  Label='Scale 1.2x'; Hint='Scale around the coordinate-axis center.' }
    @{ Id='shear';  Label='Shear X';   Hint='Skew the triangle by 12 degrees.' }
    @{ Id='mirror'; Label='Mirror X';  Hint='Reflect the triangle across a vertical axis.' }
    @{ Id='move';   Label='Move +20';  Hint='Translate the triangle 20 pixels right.' }
    @{ Id='reset';  Label='Reset';     Hint='Restore the identity matrix.'; Color='#71513C' }
) -OnInvoke $onInvoke

$scene.Add_MouseRightButtonUp({
    param($sender, $eventArgs)
    Show-MyPieMenu -Menu $menu -PlacementTarget $scene
    $eventArgs.Handled = $true
}.GetNewClosure())
$openButton.Add_Click({
    Show-MyPieMenu -Menu $menu -PlacementTarget $openButton
}.GetNewClosure())
$window.Add_PreviewKeyDown({
    param($sender, $eventArgs)
    if ($eventArgs.Key -eq [System.Windows.Input.Key]::Escape) {
        Hide-MyPieMenu -Menu $menu
        $eventArgs.Handled = $true
    }
}.GetNewClosure())
$window.Add_Closed({
    Hide-MyPieMenu -Menu $menu
}.GetNewClosure())

& $redraw
[void] $window.ShowDialog()
