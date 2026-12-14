# Extending PieMenu

Most extensions are data:
- **A setting** is one schema entry. The Builder, the Wizard, the code generator, validation and [SETTINGS.md](SETTINGS.md) all pick it up from the schema.
- **Themes, palettes, borders, fonts, layouts and presets** are one table entry each.

Code is needed only where a new setting or property has to change what the renderer or the session does.

Make changes in a new module version folder ([VERSIONING.md](VERSIONING.md)), not in a released one.

## Rules for module code

These apply to all three modules (`Modules\*\<version>\*.psm1`):
- **5.1 syntax and ASCII only.** No `??`, no ternary, no `-AsHashtable`, and no `` `u{} `` in module source. Write glyphs as code points: `'U+1F4CC'` in data, `[char]::ConvertFromUtf32(0x1F4CC)` in code. A Core test fails on any non-ASCII byte.
- **No PowerShell classes.** Two loaded versions would clash on class names.
- **No `using namespace`.** Standalone output embeds the source with `New-Module`.
- **No here-string that ends with `'@` at the start of a line.** The embedding would break.
- **Event handlers:**
  - Find their context through `$sender.Tag`.
  - Never use `.GetNewClosure()`. That cuts the handler off from the module scope, and it can no longer call the module's private functions.
- **Functions that return lists:**
  - Public functions emit items normally; callers wrap the call in `@()`.
  - Internal helpers may `return , $array`, and their callers assign the result without `@()`.
- **PieMenu.Core must not reference WPF.** A test checks this.

## Add a setting

Example: a `HubShadow` switch that draws a shadow under the hub.

1. **Schema.** In `Modules\PieMenu.Core\<version>\Data\Settings.Schema.psd1`, add an entry in the step it belongs to. The entry's position within its step is its position in the Wizard.

   ```powershell
   @{ Key = 'HubShadow'; Step = 'Theme'; Type = 'bool'; Default = $false; Since = '1.1.0'
      Tip = 'Draw a soft shadow under the hub.' }
   ```

   - Types are `bool`, `int`, `number`, `string`, `enum` (with `Choices`, or `ChoicesFrom` naming a data table), `color` (with `AllowAuto` when 'Auto' makes sense), `colorlist`, `font`, `gesture` and `key`.
   - Give numbers a `Min` and `Max`; the Builder's sliders use them.
   - Use `Scope = 'Codegen'` for settings that only steer code generation.
   - The `Default` must keep the old behavior.
2. **Use it.** Read `$Menu.Settings.HubShadow` in PieMenu.Wpf; the hub is drawn in `New-PieLevelVisual`. Settings that only change behavior are read by the Core session (`Invoke-PieAction`) or by `Invoke-PiePointer`.
3. **XAML resource (optional).** Colors and fonts automatically become `PieMenu.<Key>` resources in generated XAML. For a numeric look setting, add its key to `$Script:ResourceNumbers` in PieMenu.Builder.
4. **Docs.** Run `Tests\Invoke-PieMenuTests.ps1 -UpdateDocs`; this rewrites SETTINGS.md. The test run fails while SETTINGS.md is out of date.
5. **Tests.** The schema tests already check the new entry: its fields, its wizard order, and that the defaults validate. Add a test for its effect (Core tests for behavior, WPF tests for looks) and tag it with a spec ID.

Nothing else is needed:
- The Builder, the Wizard and the Settings tab show an editor generated from the type.
- Generated code lists the setting with its `Tip` as the comment.
- Saved settings and presets store it, and `Test-PieMenuSettings` validates it.

## Add menu items

Items are plain data, given to `New-PieMenu -Items`, `Export-PieMenuCode -Items` or a preset:

```powershell
$items = @(
    'Plain text item'                                        # a string is a Command with that label
    @{ Id = 'Save'; Icon = 'U+1F4BE'; Shortcut = 'Ctrl+S'; AccessKey = 'S'; Hint = 'Save the file' }
    @{ Id = 'View'; Children = @(                            # Children make a Submenu (a cascade)
        @{ Id = 'Grid'; Kind = 'Toggle'; IsChecked = $true }
        @{ Id = 'Small'; Group = 'Size' }                    # a Group makes Radio items
        @{ Id = 'Large'; Group = 'Size'; IsChecked = $true }
    ) }
    @{ Id = 'Volume'; Kind = 'Value'; ValueMin = 0; ValueMax = 100 }   # the value comes from the distance to the center
    @{ Id = 'Inner'; Ring = 0 }; @{ Id = 'Outer'; Ring = 1 }           # concentric rings
    @{ Id = 'Danger'; Color = '#C0392B'; Enabled = $false }
    @{ Id = 'Doc'; Tag = $someObject }                        # Tag: your own data, returned in $result.Item.Tag
)
```

- **Paths.** `Id` defaults to the label and must not contain `/`; Ids are made unique among siblings. `Path` joins Ids through the levels, for example `View/Grid`, and handlers usually `switch ($result.Path)`.
- **Aliases.** Familiar names work too: `Header`, `Text`, `ToolTip`, `Checked`, `IsEnabled`, `Items`.
- **An existing WPF ContextMenu.** `ConvertFrom-WpfContextMenu $menu` turns it into items. Pass the results to `Invoke-PieWpfMenuItem`, which raises the original Click events.

## Add an item property

1. Add it to `Properties` in `Data\Items.Schema.psd1` (Name, Type, Default, Tip, Since). `ConvertTo-PieMenuModel` then fills it on every item, and the Workbench item editor shows it.
2. Use it in the renderer (`New-PieLevelVisual`, `Update-PieLevelStyle`) or the session (`Invoke-PieAction`).
3. Run `-UpdateDocs` and add a test.

To add a new item **Kind**, add it to `Kinds` in the same file. Then handle it in `Invoke-PieAction`, the session's `Activate` branch. Also handle it in `New-PieMenuItem`, which builds the ContextMenu renderer's items, so both renderers return the same results.

## Add a preset

- **Without code:** in the Workbench, use *Save as preset*. This writes `UserData\Presets\<Name>.json`.
- **Built in:** add an entry to `Data\Presets.psd1`:

  ```powershell
  @{
      Name = 'Media'; Label = 'Media keys'; Category = 'Basics'
      Description = 'Play, pause and skip.'
      Settings = @{ Name = 'MediaMenu'; Layout = 'HalfFan'; Theme = 'Dark' }
      Items = @( @{ Id = 'Prev'; Icon = 'U+23EE' }, @{ Id = 'Play'; Icon = 'U+23EF' }, @{ Id = 'Next'; Icon = 'U+23ED' } )
  }
  ```

  Use `Canned = 'Clock'` (or another set from `Get-PieCannedItems`) instead of `Items` for a generated item set.

The tests load, validate and lay out every preset. The WPF tests check that every preset icon has a glyph in the icon fonts.

## Add a theme, border, font preset, palette or layout

These are bundles. Naming one in a settings layer, for example `Theme = 'Forest'`, copies its `Settings` into the layer first, and explicit keys in the same layer still win.

| Bundle | File and table | Entry |
|---|---|---|
| Theme | `Data\Themes.psd1`, `Themes` | `Label`, `Tip`, `Settings` with every color key (copy an existing theme); may name a `Palette` and a `Border` |
| Border | `Data\Themes.psd1`, `Borders` | `Settings`: BorderThickness, BorderDash, BorderDouble, GlowRadius, HubStrokeThickness |
| Font | `Data\Themes.psd1`, `Fonts` | `Settings`: FontFamily (an installed family), FontSize, FontWeight |
| Palette | `Data\Palettes.psd1` | `Label`, `Colors = @('#RRGGBB', ...)` |
| Layout | `Data\Layouts.psd1` | `Settings` (StartAngle, Sweep, CenterFirst, Direction, RingMode, ...), optional `Canned` item set |

Colors are `#RRGGBB`, `#AARRGGBB`, WPF color names, `SystemColors.<Name>` (for high contrast), or `Auto` where the schema allows it. The tests resolve and validate every bundle, check that font families are installed, and render every theme.

To add a canned item set, add its name to the `ValidateSet` of `Get-PieCannedItems` in PieMenu.Core and give it a case in the switch.

## Add an input gesture or action

Mouse gestures follow this grammar:
- `[Ctrl+][Shift+][Alt+]<Left|Right|Middle|X1|X2><Click|DoubleClick|Drag|Hold|Press>`
- or `[modifiers]Wheel[Up|Down]`
- or `None`

Keys are WPF key names, such as `Ctrl+P` or `F2`. Users can already bind any existing action to any gesture through the settings.

For a new action:
1. Add a `gesture` setting, for example `FlipGesture` in the `Input` step.
2. Map it to an action name in `$Script:GestureKeys` in PieMenu.Core. `Resolve-PieGesture` then returns that name, and `Test-PieMenuSettings` reports conflicting bindings.
3. Act on the name in `Invoke-PiePointer` in PieMenu.Wpf: the `Up` branch for clicks, `Move` for drags, `Hold` for holds, `Wheel` for the wheel.
4. Add Core tests for the resolution and WPF tests that inject the gesture with `Invoke-PiePointer`.

## Tests and the spec

- `Tests\Invoke-PieMenuTests.ps1` runs headless Core tests.
- `Tests\Invoke-PieMenuWpfTests.ps1` runs WPF tests that drive real popups through `Invoke-PiePointer` and `Invoke-PieKey`. Set `$menu.InjectOnly = $true` so the real mouse does not interfere.
- `Demo-PieMenu.ps1 -SelfTest` and `PieMenu.Workbench.ps1 -SelfTest` exercise the apps and the generated code.
- Tag tests with the spec IDs they check (`-Spec 'U4'`). When [`../PieMenus.Specs.md`](../PieMenus.Specs.md) gains a line, the Core test run fails until the line is quoted in [SPEC_COVERAGE.md](SPEC_COVERAGE.md) with its implementation and checks.
