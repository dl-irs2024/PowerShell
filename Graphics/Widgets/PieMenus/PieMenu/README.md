# PieMenu: WPF pie menus for PowerShell 5.1 and 7.x

Pie menus (radial context menus) for PowerShell WPF apps. They come as three side-by-side versioned modules, plus a Workbench that builds menus and writes commented XAML and PowerShell to paste into your next app.

- **PieMenu.Core** holds no UI code. It covers items, settings, layouts, hit testing, gestures and the menu session. Results look the same whichever renderer is used.
- **PieMenu.Wpf** is the renderer. It draws the pie in a popup or a pinned or torn-off window. It can also show the same model as a standard WPF ContextMenu.
- **PieMenu.Builder** provides code panes (colors, line numbers, zoom) and code generation.

What the menus can do:
- **Look:** themes (including dark and high contrast), gradients, palettes and color categories, borders, fonts, and transparency.
- **Structure:** cascades that open beside the parent without covering your data, concentric rings, and canned layouts (compass, clock, calendar, color wheel, dial, fans).
- **Item types:** toggles, radio groups, multi-select, and values taken from the distance to the center.
- **Mouse and keyboard:** a 2D value while the wheel button is held, moving with a right-drag, resizing with Ctrl+Wheel, pin and tear-off, and full keyboard control.

The spec this follows is [`../PieMenus.Specs.md`](../PieMenus.Specs.md). [SPEC_COVERAGE.md](SPEC_COVERAGE.md) maps every spec line to code and tests.

## Run it

| What | How |
|---|---|
| Menu of everything | `Launch.bat` |
| Workbench | `powershell -NoProfile -File .\PieMenu.Workbench.ps1` or `pwsh -NoProfile -File .\PieMenu.Workbench.ps1` |
| Demo | `powershell -NoProfile -File .\Demo-PieMenu.ps1` |
| Tests | `Launch.bat`, option 5. It runs every suite below on both engines. |

Requirements:
- Windows with Windows PowerShell 5.1, PowerShell 7.2 or later, or both.
- Nothing is installed: the scripts load the modules from `Modules\` for their own process only.
- The execution policy must allow local scripts. If it doesn't, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

### Using the Workbench

1. **Presets & Builder.** Pick a preset on the left, then right-click the dark preview to try it. The Builder on the right changes any setting or item, and the preview and code update as you type.
2. **Wizard.** The same settings and items, one step at a time in this order: Start, Items, Layout & Structure, Presentation, Theme, Behavior, Mouse & Keyboard, Code.
3. **Settings.** Global mouse, keyboard and look defaults, saved to `UserData\Settings.json`.
4. **Versions.** The loaded module versions, the side-by-side versions on disk, the pins, and links to these docs.

The strip on top sets the generated code's options:
- **Engine:** 5.1 or 7.x.
- **Output:** Module imports the pinned modules; Standalone embeds them so the script needs no other files.
- **Comments:** All lists every setting with a comment; Changed lists only what differs from the defaults.

It also has buttons to copy the XAML, the PowerShell part or the whole runnable `.ps1`, to save it, and to run it. The code panes color and number the code. Copying never includes the line numbers. Zoom with - / % / + or Ctrl+Wheel.

## Use it in your own script

```powershell
& "$PSScriptRoot\PieMenu\Import-PieMenuModules.ps1" -Module Core, Wpf   # pinned versions, this process only

$items = @(
    @{ Id = 'Cut';   Icon = 'U+2702';  Shortcut = 'Ctrl+X' }
    @{ Id = 'Copy';  Icon = 'U+1F4C4'; Shortcut = 'Ctrl+C' }
    @{ Id = 'Paste'; Icon = 'U+1F4CB'; Shortcut = 'Ctrl+V' }
    @{ Id = 'View';  Children = @(
        @{ Id = 'Grid'; Kind = 'Toggle'; IsChecked = $true }
        @{ Id = 'Snap'; Kind = 'Toggle' }
    ) }
)
$pie = New-PieMenu -Items $items -Settings @{ Theme = 'Dark' } -OnInvoke {
    param($result)                      # a PieMenuResult
    switch ($result.Path) {
        'Cut'  { <# ... #> }
        'Copy' { <# ... #> }
    }
} -OnToggle {
    param($result)
    if ($result.Path -eq 'View/Grid') { $grid.Visibility = if ($result.IsChecked) { 'Visible' } else { 'Collapsed' } }
}
Register-PieMenu -Menu $pie -Target $canvas        # right-click $canvas opens it
```

The quickest start is to generate this code in the Workbench (Copy .ps1) and edit the handler stubs.

### Results

Every handler gets the same result object from the pie and from the ContextMenu renderer:

| Property | Meaning |
|---|---|
| `Kind` | `Command`, `Toggle`, `Radio`, `Value`, `Multi` or `Cancel` |
| `Id`, `Path`, `Label` | the picked item; `Path` joins nested Ids, for example `Rotate/+15` |
| `Item` | the item itself (all properties, including your own `Tag`) |
| `Items`, `Ids` | multi-select picks (Done in the hub) |
| `IsChecked`, `States` | toggle and radio state; `States` holds toggles by Path and radio groups by Group |
| `Value` | a Value item's number, or the 2D value (`Color`, `Hue`, `Saturation`, `Column`, `Row`, `X`, `Y`) |
| `Distance`, `Ring` | 0..1 from the hub to the outer edge, and the ring that was hit |
| `Cancelled`, `Renderer`, `Gesture`, `Menu`, `Time` | the rest |

`Show-PieMenu -Wait` returns the result like a dialog.

### Main commands

| Module | Commands |
|---|---|
| Core | `ConvertTo-PieMenuModel`, `Merge-PieMenuSettings`, `Test-PieMenuSettings`, `Get-PieMenuPreset`, `Get-PieCannedItems`, `Get-PieLayout`, `Get-PieHit`, `New-PieSession`, `Invoke-PieAction`, `Resolve-PieGesture`, `Export-PieMenuSettingsDoc` |
| Wpf | `New-PieMenu`, `Show-PieMenu`, `Hide-PieMenu`, `Register-PieMenu`, `Set-PieMenuSettings`, `Set-PieMenuTheme`, `Switch-PieMenuPin`, `Save-PieMenuSnapshot`, `ConvertTo-PieContextMenu`, `Show-PieContextMenu`, `ConvertFrom-WpfContextMenu`, `Invoke-PieWpfMenuItem`, `Invoke-PiePointer`, `Invoke-PieKey` |
| Builder | `Export-PieMenuCode`, `New-PieCodePane`, `Set-PieCodePaneText`, `Set-PieCodePaneZoom`, `Copy-PieText` |

`Get-Help <command>` shows the details. [SETTINGS.md](SETTINGS.md) lists every setting, item property, gesture and bundle.

### Mouse and keyboard while a pie is open (defaults)

| Gesture | Action |
|---|---|
| Click, or a right-button release | pick the item under the pointer |
| Rest on a submenu (when `HoverOpen` is on) | open it; a progress arc shows the delay |
| Right-drag | move the menu |
| Ctrl+Wheel, Ctrl+Plus / Ctrl+Minus | resize it |
| Wheel | step through the items |
| Middle click, Ctrl+P, the pin on the hub | pin it; it tears off into a small window that stays open |
| Drag the move handle on the hub | tear it off and move it |
| Hold the wheel button | pick a 2D value (a color, or a column and row); release to commit |
| Arrows, number pad, Tab, Enter, Space, letters | point, step, pick, toggle, access keys |
| Esc, Backspace | close the cascade, then the menu |

All of these are settings. Change them globally on the Settings tab, or per menu in the Builder or the generated code.

## Folder

```
Modules\PieMenu.Core\1.0.0\      model, settings, layout, session (no WPF); Data\*.psd1 schemas, themes, presets
Modules\PieMenu.Wpf\1.0.0\       renderer, hosts, input, ContextMenu renderer and adapter
Modules\PieMenu.Builder\1.0.0\   code panes and code generation
PieMenu.Versions.psd1            pinned versions used by the Demo, Workbench, tests and generated code
Import-PieMenuModules.ps1        loads the pinned versions for this process
PieMenu.Workbench.ps1            presets, Builder, Wizard, Settings, Versions; -SelfTest, -Snapshots
Demo-PieMenu.ps1                 matrix-transform demo; -SelfTest
Tests\Invoke-PieMenuTests.ps1    headless Core tests (-UpdateDocs regenerates SETTINGS.md)
Tests\Invoke-PieMenuWpfTests.ps1 interactive WPF tests
UserData\                        Settings.json, saved presets, generated scripts (created on first save)
```

## More

- [VERSIONING.md](VERSIONING.md): side-by-side versions, pinning, cutting a new version, settings migrations.
- [EXTENDING.md](EXTENDING.md): adding settings, item properties, presets, themes, palettes, layouts and input actions.
- [SETTINGS.md](SETTINGS.md): the generated reference of every setting and item property.
- [TEST_CHECKLIST.md](TEST_CHECKLIST.md): automated suites and the manual checks.
- [CHANGELOG.md](CHANGELOG.md): what changed in each version.
