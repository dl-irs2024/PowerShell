# Test checklist

## Automated (run before every commit or new version)

`Launch.bat`, option 5, runs all of these on Windows PowerShell 5.1 and then on PowerShell 7.x. Each one prints a single OK or FAILED line and exits with 0 or 1.

| Suite | Command | Covers |
|---|---|---|
| Core | `Tests\Invoke-PieMenuTests.ps1` | Model, settings, bundles, migrations, layout, hit testing, gestures and session; spec drift; side-by-side versions; ASCII sources; SETTINGS.md up to date |
| WPF | `Tests\Invoke-PieMenuWpfTests.ps1` | Real popups and windows: hover labels, opacity, cascades with lock and dim, hover cue, resize, move, 2D values, pin and tear-off, multi-select, keyboard, `-Wait`, ContextMenu renderer and adapter, XAML resources, every theme rendered |
| Demo | `Demo-PieMenu.ps1 -SelfTest` | Transforms, toggles, radios, values by distance, 2D color, the standard context menu, themes |
| Workbench | `PieMenu.Workbench.ps1 -SelfTest` | Every tab, wizard step and preset; 18 presets x 2 engines x 2 output modes of generated code (parse, ASCII, comments, XAML); 4 generated scripts run in child processes; code panes; editors; item editor; global settings |
| Pictures | `PieMenu.Workbench.ps1 -Snapshots <folder>` | PNGs of every preset in every theme, for review |

The WPF suite and the self-tests show windows for a few seconds; don't use the mouse while they run.

## Manual checks

Run the Demo or the Workbench and tick each check. The IDs refer to [SPEC_COVERAGE.md](SPEC_COVERAGE.md).

### Mouse and feel

- [ ] **M2** Right-click the scene: the pie opens centered on the pointer. A right-click elsewhere reopens it there; clicking outside closes it.
- [ ] **S2** Right-drag an open pie: it follows the pointer smoothly, and nothing gets picked.
- [ ] **S1** Ctrl+Wheel over an open pie: it grows and shrinks in steps and stops at the minimum and maximum. It reopens at the new size (RememberSize).
- [ ] **L6** Rest on Rotate (Demo): a progress arc fills along the wedge edge, then the cascade opens. Moving away cancels it.
- [ ] **U9 L1** With the cascade open, the parent is dimmed and does not react to hover. The cascade opens beside the parent, away from the triangle, and stays on screen near every edge.
- [ ] **M4** Hold the wheel button on an open pie and move: the hub shows the live color and the triangle changes; releasing applies it.
- [ ] **B4** Middle-click (or the pin on the hub): the pie stays open after picks. Click the pin again to close it. Drag the move handle: the pie tears off and follows. The hub or Esc closes a torn-off pie.
- [ ] **L4** Opacity item (Demo): clicking near the hub gives a faint triangle, near the edge a solid one.
- [ ] **P4** MapLayers preset: several clicks, then Done in the hub; the result lists them.

### Keyboard (B2)

- [ ] The arrows and number pad point at items; Tab and Shift+Tab step through them; Enter picks; Space toggles.
- [ ] Letters pick their access keys (Edit preset: P pastes). Esc closes the cascade, then the menu.

### Looks

- [ ] **U3** The Reactions preset shows only icons; hovering shows the label in the hub and a tooltip. The emoji draw in one color (WPF has no color emoji) and stay readable on every theme.
- [ ] **U7** Turn on Windows high contrast (Settings > Accessibility > Contrast themes): new pies use the system colors with thick outlines. Turn it off again.
- [ ] **U2 U8 U5 U6** Workbench Theme step: every theme, palette, gradient, border and font preset looks right in the preview.
- [ ] **P1 P2** The Elements preset shows floating labels with leader lines and no overlap at the top and bottom. The Exploded preset separates the wedges evenly.
- [ ] **U4** The Glass theme: the scene shows through the menu.

### Displays

- [ ] At 100%, 150% and 200% display scaling, the pie is sharp and opens under the pointer, and a torn-off pie appears exactly where the popup was.
- [ ] On a second monitor with different scaling, opening, moving and tearing off behave the same.
- [ ] Near every screen edge and corner, the pie and its cascades stay fully visible.

### Workbench and code (R4 to R7, B1)

- [ ] Change a setting in the Builder: the preview and both code panes update within a moment.
- [ ] The Wizard steps follow a logical order, and Finish returns to the Builder.
- [ ] Copy XAML, Copy PS and Copy .ps1 paste without line numbers. Zoom - / % / + works, and so does Ctrl+Wheel over a pane.
- [ ] Run, with 5.1 and with 7.x, in both Module and Standalone output: the generated window opens, and right-clicking it shows the pie.
- [ ] Render as ContextMenu: the preview shows a standard context menu with the same items, checks and results.
- [ ] The Settings tab saves, loads and resets `UserData\Settings.json`; a menu with UseGlobalInput follows it.
