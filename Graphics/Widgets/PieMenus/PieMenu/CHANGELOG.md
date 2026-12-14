# Changelog

All three modules follow SemVer ([VERSIONING.md](VERSIONING.md)). The newest entries are at the top.

## 1.0.0 - 2026-12-13

First release, built on the MyPieMenu v0.1 prototype (`../MyPieMenu_WPF_PowerShell_2026-12-13`). That prototype had a single module, a single ring and 2-12 text wedges.

### PieMenu.Core 1.0.0

- **Item model:** strings, hashtables or objects, nested through `Children`.
  - Kinds: Command, Toggle, Radio, Submenu, Value and Label. A Kind is inferred when omitted.
  - Every item gets a unique Id among its siblings and a Path such as `Rotate/+15`.
- **Settings:** 116 settings in 8 wizard steps, defined by `Data\Settings.Schema.psd1`.
  - Settings are layered (global, then preset, then menu), and bundle names (Layout, Theme, Border, FontPreset, Palette) apply first within a layer.
  - Commands: validation (`Test-PieMenuSettings`, which also reports gesture conflicts), migrations (`Update-PieMenuSettings`; MyPieMenu's `InnerRadius` becomes `HubRadius`) and JSON save/load.
- **Data:** 10 themes (including Dark, HighContrast, which follows Windows, and HC black/yellow), 7 borders, 12 font presets, 9 palettes, 11 layouts and 18 presets.
- **Layout:** start angle, direction, sweep (for fans), gaps, weights and concentric rings. Hierarchical rings and Ring cascades add an outer arc. Labels that don't fit are handled by auto-fit, then floating labels, split rings or a More submenu.
- **Hit testing:** gives ring, wedge, angle and distance; `HitBeyondRing` picks by direction past the edge.
- **Navigation and placement:** keyboard targets, access keys, and cascade placement (Auto stays on screen and off `-AvoidBounds`).
- **Values and input:** 2D values (color wheel, dual index, XY), and gesture and key resolution.
- **Session:** a state machine with one PieMenuResult shape for every renderer. Callbacks: OnInvoke, OnToggle, OnValue, OnCancel and OnClosed.
- **Helpers:** `Export-PieMenuSettingsDoc` (SETTINGS.md), and `ConvertTo-PieMenuLiteral` (ASCII literals for 5.1, `` `u{} `` escapes for 7.x).

### PieMenu.Wpf 1.0.0

- **Renderer:**
  - Palettes, item colors, auto-contrast text, radial and linear gradients, borders and glow.
  - Explode effects, floating labels with leader lines, check and radio marks, chevrons.
  - A hub that shows the hovered item's label and hint, and four opacities.
- **Hosts:** a light-dismiss Popup, or a borderless window when pinned or torn off. `Show-PieMenu -Wait` returns the result like a dialog.
- **Input:** all of it goes through `Invoke-PiePointer` and `Invoke-PieKey`, as automation does.
  - Mouse: clicks, right-drag to move, Ctrl+Wheel to resize, wheel cycling, middle-click to pin, and holding the wheel button for 2D values.
  - Press-drag-release opening, and keyboard navigation.
- **Cascades:** Offset, Ring and Replace modes. The parent is locked and dimmed while a cascade is open, and hover-open shows a progress cue.
- **Other:** the standard ContextMenu renderer with identical results, `ConvertFrom-WpfContextMenu`, PNG snapshots, `Get-PieMenuVisual`, and settings read from XAML resources.

### PieMenu.Builder 1.0.0

- **Code panes:** PowerShell and XAML colors, and a line-number gutter that is never copied. Zoom with - / % / + or Ctrl+Wheel.
- **`Export-PieMenuCode`:**
  - Writes commented XAML (a window plus `PieMenu.<Setting>` resources) and PowerShell for 5.1 or 7.x.
  - Module output pins the imports; Standalone output embeds the modules and their data.
  - Comments are All or Changed, and there are handler stubs for every item.

### Apps and tests

- `PieMenu.Workbench.ps1`: preset gallery, Builder, Wizard, item editor, global Settings tab and Versions tab; copy, save and run of the generated code; `-SelfTest`, `-Snapshots`.
- `Demo-PieMenu.ps1`: the matrix-transform demo on the pinned modules; `-SelfTest`.
- Tests: 64 headless Core tests and 25 interactive WPF tests, all tagged with spec IDs. The Core tests include a spec-drift check against `PieMenus.Specs.md` and a side-by-side version check.
