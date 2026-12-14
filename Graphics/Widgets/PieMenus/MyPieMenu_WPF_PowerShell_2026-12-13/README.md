# MyPieMenu — WPF radial / pie menus in PowerShell

**Version:** 0.1 teaching prototype  
**Date:** Sunday, December 13, 2026  
**Platform:** Windows 11; Windows PowerShell 5.1 or PowerShell 7.x on Windows, using built-in WPF  
**Dependencies:** No PowerShell Gallery modules, CLI, SDK, Visual Studio, administrator installation, or network access.

## Files

| File | Purpose |
|---|---|
| `MyPieMenu.psm1` | Reusable WPF pie menu module with three exported commands. |
| `Demo-MyPieMenu.ps1` | Complete standalone demonstration: right-click a Cartesian grid and transform a triangle. |
| `INTEGRATION.md` | How to attach the module to the earlier Linear Algebra Explorer / Graphics Transformation Studio apps. |
| `TEST_CHECKLIST.md` | Manual checks for PowerShell 5.1 / 7.x and various Windows display configurations. |

## Start

Extract this directory anywhere your policy permits and open an authorized PowerShell session.

```powershell
# Windows PowerShell 5.1
powershell.exe -NoProfile -STA -File .\Demo-MyPieMenu.ps1

# PowerShell 7.x on Windows
pwsh.exe -NoProfile -STA -File .\Demo-MyPieMenu.ps1
```

Use the **Open Pie Menu** button or **right-click the grid**. Click a wedge to apply a real matrix transformation. Click the hub to close the wheel, press Esc, or click outside it.

Do not bypass organizational execution policy or script-signing requirements. Have your internal team review/sign the source if required.

## Reusable API

```powershell
Import-Module (Join-Path $PSScriptRoot 'MyPieMenu.psm1') -Force

$items = @(
    @{ Id = 'rotate'; Label = 'Rotate'; Hint = 'Rotate the current selection' }
    @{ Id = 'scale' ; Label = 'Scale';  Hint = 'Change the object scale' }
    @{ Id = 'reset' ; Label = 'Reset';  Color = '#71513C' }
    @{ Id = 'move'  ; Label = 'Move';   Enabled = $true }
)

$onChoice = {
    param($item)
    # The callback receives an object with Id, Label, Hint, Enabled, Index, and Source.
    Write-Host "User selected: $($item.Id)"
}.GetNewClosure()

$pie = New-MyPieMenu -Items $items -Diameter 300 -InnerRadius 54 `
    -StartAngle -90 -GapDegrees 2 -OnInvoke $onChoice

# Call this inside the existing WPF window's mouse or button event:
Show-MyPieMenu -Menu $pie -PlacementTarget $yourWpfCanvas

# Explicitly dismiss it:
Hide-MyPieMenu -Menu $pie
```

### Exported commands

| Command | Function |
|---|---|
| `New-MyPieMenu` | Build sector geometry, text labels, cancel hub and callbacks; return a menu object. |
| `Show-MyPieMenu` | Open the menu, approximately centered at the current mouse position. |
| `Hide-MyPieMenu` | Close the menu. |

The menu object exposes `Popup`, `Visual` (Canvas), `Items` (normalized command definitions), `Wedges` (Path controls), `Diameter`, `CenterLabel`, and `OnInvoke`.

### Item attributes

`Label` is the visible label. `Id` is a stable command identifier. `Hint` becomes the tooltip. `Enabled = $false` disables command selection. `Color` is a WPF-compatible color string (for example `#1A617A`). Item definitions may be strings, hashtables, or objects.

You can create independent menus for different parts of an application, e.g., one for vector editing and one for camera controls. Popups are opened on the existing WPF UI thread.

## Architecture and geometry

The outer wedge is a closed WPF `Path`:

1. Line from the inner point to the outer point at the first angle.
2. Clockwise `ArcSegment` along the outer circumference.
3. Line from outer edge to inner edge at the ending angle.
4. Counterclockwise `ArcSegment` along the inner circumference.

For each angle theta (in radians), x = cx + r*cos(theta) and y = cy + r*sin(theta). Screen y increases downward, so angles here increase clockwise.

The `Canvas` is placed in a `Popup` with `AllowsTransparency = True` and `StaysOpen = False`; a transparent native window is not needed. Each `Path` receives its own mouse events and hit testing. The item text is not hit-testable so it cannot obscure its sector.

## Boundaries of this prototype

- Intended as **a small, mouse-first, reusable demonstration**, not a complete, accessible replacement for WPF `ContextMenu`.
- Keyboard focus and Esc handling are included; full keyboard navigation, accessible automation peers, mnemonic keys, screen-reader testing, gamepad support, and touch gesture handling are still future work.
- For readable labels, use **4–8 short commands**. The module supports 2–12 sectors but 9–12 can be crowded.
- No built-in nested submenus. The next feature would be a second radial ring or replacement menu for a selected category.
- Placement near screen edges uses the WPF `Popup` behavior; verify high-DPI and multi-monitor positioning.
- WPF must be running on an **STA thread**. Add the WPF menu to the same UI thread as its owning application; don't create/modify the visual tree from background jobs or runspaces.
- No compiled controls or third-party UI libraries are needed, but performance and window focus must be tested in the actual Windows environment.
- This package is not executed on Windows in the build environment; **the code and XAML received static checks only**.

## Reference documentation

- Microsoft WPF Geometry overview: https://learn.microsoft.com/dotnet/desktop/wpf/graphics-multimedia/geometry-overview
- Microsoft WPF Popup overview: https://learn.microsoft.com/dotnet/desktop/wpf/controls/popup-overview
- Microsoft WPF popup placement: https://learn.microsoft.com/dotnet/desktop/wpf/controls/popup-placement-behavior
- Microsoft WPF hit testing: https://learn.microsoft.com/dotnet/desktop/wpf/graphics-multimedia/hit-testing-in-the-visual-layer
