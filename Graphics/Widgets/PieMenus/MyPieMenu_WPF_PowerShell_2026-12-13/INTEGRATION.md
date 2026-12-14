# Integrating MyPieMenu with Linear Algebra Explorer and Graphics Transformation Studio

The original PowerShell/WPF starter applications use named WPF controls. A `Popup` radial menu can be attached to those controls without changing their layout.

## Graphics Transformation Studio: 2D tab

In `GraphicsTransformationStudio.ps1`, after loading `MyPieMenu.psm1`, constructing the WPF window, and retrieving `Canvas2`, `Angle2`, `Sx2`, etc., add:

```powershell
# Place the module next to your application's .ps1 file, or adjust its relative path.
Import-Module (Join-Path $PSScriptRoot 'MyPieMenu.psm1') -Force

$angleSlider = $window.FindName('Angle2')
$scaleXSlider = $window.FindName('Sx2')
$scaleYSlider = $window.FindName('Sy2')
$canvas2d = $window.FindName('Canvas2')

$onCommand = {
    param($item)
    switch ($item.Id) {
        'rotPlus'  { $angleSlider.Value = [Math]::Min(180, $angleSlider.Value + 15) }
        'rotMinus' { $angleSlider.Value = [Math]::Max(-180, $angleSlider.Value - 15) }
        'scaleUp'  {
            $scaleXSlider.Value = [Math]::Min(3.0, $scaleXSlider.Value * 1.1)
            $scaleYSlider.Value = [Math]::Min(3.0, $scaleYSlider.Value * 1.1)
        }
        'scaleDown' {
            $scaleXSlider.Value = [Math]::Max(0.2, $scaleXSlider.Value / 1.1)
            $scaleYSlider.Value = [Math]::Max(0.2, $scaleYSlider.Value / 1.1)
        }
    }
}.GetNewClosure()

$pie = New-MyPieMenu -Items @(
    @{ Id = 'rotPlus';   Label = 'Rotate +15' }
    @{ Id = 'rotMinus';  Label = 'Rotate -15' }
    @{ Id = 'scaleUp';   Label = 'Scale Up' }
    @{ Id = 'scaleDown'; Label = 'Scale Down' }
) -OnInvoke $onCommand

$canvas2d.Add_MouseRightButtonUp({
    param($sender, $e)
    Show-MyPieMenu -Menu $pie -PlacementTarget $canvas2d
    $e.Handled = $true
}.GetNewClosure())
```

The sliders already have their own scene-update handlers in that app, so this example changes application state rather than reimplementing the renderer. Adjust the code placement to ensure the referenced WPF controls exist and to avoid overloading existing right-click commands.

## Linear Algebra Explorer: proposed context menus

| Selection context | Suggested command sectors |
|---|---|
| A vector | Normalize, Rotate, Project, Dot, Length, Remove |
| 2x2 matrix | Multiply, Inverse, Transpose, Determinant, Eigen, Reset |
| Basis grid | Rotate, Scale, Shear, Reflect, Snap, Reset |
| PCA scatter plot | New points, Covariance, PC1, PC2, Noise, Reset |
| Lattice | New basis, Rotate, Reduce, Modulus, Points, Reset |
| 3D object | Orbit, Rotate, Scale, Translate, World/local, Reset |

## Extension steps

1. Add optional SVG/XAML icons for sectors, retaining text alternatives.
2. Add menu commands bound to native WPF `ICommand` instances.
3. Add hierarchical submenus and an optional second ring.
4. Provide full keyboard/screen-reader navigation.
5. Add touch-friendly sizing and gesture selection.
6. Allow a selected wedge to be dragged to control a continuously changing parameter (rotation dial or radius).

**Security note:** Do not bind a sector directly to unchecked text containing arbitrary PowerShell. Route each menu item to a predefined command in the application.
