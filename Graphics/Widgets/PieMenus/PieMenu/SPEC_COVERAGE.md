# Spec coverage

Each requirement line of [`../PieMenus.Specs.md`](../PieMenus.Specs.md) appears here word for word, with an ID, where it is implemented, and how it is checked.

- **Automated** names the test that covers the line. "Core:" tests run headless in `Tests\Invoke-PieMenuTests.ps1`. "Wpf:" tests open real popups and windows in `Tests\Invoke-PieMenuWpfTests.ps1`. "Workbench" and "Demo" checks run in each app's `-SelfTest`.
- **Manual** points to a step in [TEST_CHECKLIST.md](TEST_CHECKLIST.md), for things a person must look at or feel.
- The Core test run fails if the spec file gains a line that is not quoted here. Add the new line to this table, then implement it.
- `Tests\Invoke-PieMenuTests.ps1 -ListSpecs` lists how many Core tests check each ID.

## Requirements

| ID | Spec line (verbatim) | Implemented by | Automated | Manual |
|---|---|---|---|---|
| R1 | Demo and Workbench accesses PowerShell Modules. | `Import-PieMenuModules.ps1` + `PieMenu.Versions.psd1`, used by Demo, Workbench and tests | Core: Import helper loads exactly the pinned Core version; Side by side. Wpf: Pinned Core and Wpf versions are loaded. Demo -SelfTest: pinned Core. Workbench -SelfTest: every module loaded at its pinned version | Versions tab |
| R2 | Allow versionable Modules as we don't want breakage. | `Modules/<Name>/<Version>/` side by side, `-RequiredVersion` pins, manifests pin `RequiredModules`, settings `SchemaVersion` + migrations; VERSIONING.md | Core: Side by side: pinned 1.0.0 still loads when 1.0.1 sits next to it; Settings from MyPieMenu v0.1 migrate; Settings round-trip through JSON | Cut a 1.0.1 copy as in VERSIONING.md |
| R3 | Markdown that explains how to version and add settings, menu items. | VERSIONING.md, EXTENDING.md, generated SETTINGS.md (`Export-PieMenuSettingsDoc`) | Core: SETTINGS.md matches the schemas | Read VERSIONING.md and EXTENDING.md |
| R4 | Wizard or Builder that reside next to preset Pie Menus. | Workbench tab 1: preset gallery, live preview, Builder | Core: Every preset validates, builds a model and lays out its items. Workbench -SelfTest: visits every tab and wizard step and loads every preset through the gallery | Presets & Builder tab |
| R5 | Add a configuration wizard that gets all settings and presets in a logical order and presents the XAML and PowerShell 5.1 or 7.x (configurable) plus XAML and PowerShell comments - for pasting into next app. | Settings schema (wizard step order), Wizard tab, `Export-PieMenuCode` | Core: Every setting has a key, wizard step, type, default, tip and version; Code literals: ASCII for 5.1. Workbench -SelfTest: 18 presets x 2 engines x 2 modes parse, are ASCII for 5.1, carry XAML and PowerShell comments, load as XAML; a sample runs in child processes | Wizard tab, Copy and Run |
| R6 | Preview panes like the Animation PowerShell earlier - should have syntax color highlighting and Line numbers (line numbers don't get copy and pasted). | `New-PieCodePane`, `Set-PieCodePaneText` in PieMenu.Builder | Workbench -SelfTest: one gutter number per line; the copied text equals the code, without numbers | Copy from a pane |
| R7 | Code panes should have a + - zoom controls. | `Set-PieCodePaneZoom`, - / % / + buttons, Ctrl+Wheel | Workbench -SelfTest: zoom steps, clamps at 8 and 28, resets to 100% | Zoom a pane |

## UI

| ID | Spec line (verbatim) | Implemented by | Automated | Manual |
|---|---|---|---|---|
| U1 | Default colors. | Theme `Default` = the original MyPieMenu colors (schema defaults) | Core: Defaults are the original MyPieMenu colors and geometry | Snapshot |
| U2 | Color categories. Maybe assigned to concentric rings. | `Palette`, `PaletteColors`, `ColorBy` Index / Ring / Category / Item, item `Category` and `Color` | Core: Independent rings group items by Ring; colors by index, ring and category | TwoRings preset |
| U3 | Symbolic or emoji menus and show text as hover. | Item `Icon` ('U+1F4CC'), `DisplayMode` Icon, hub label and tooltip on hover | Core: Icon code points become characters; Font presets and icon fonts are installed families. Wpf: Icon menus show the label in the hub and tooltip on hover; Every preset icon has a glyph in the icon fonts | Reactions preset |
| U4 | Transparency for selection and hover and entire menu. | `MenuOpacity`, `WedgeOpacity`, `HoverOpacity`, `SelectionOpacity` (and `DimOpacity`) | Core: Opacity for menu, wedges, hover, selection and dimming. Wpf: Menu, wedge, hover and selection opacity follow the settings | Glass theme |
| U5 | Border settings, presets. | `Border` presets None, Hairline, Standard, Bold, DoubleRing, Glow, Dashed + thickness, dash, double, glow settings | Core: Border presets set thickness, dash, double ring and glow; every bundle validates | Theme tab |
| U6 | Default and preset fonts. | `FontPreset` (12 presets), `FontFamily`, `FontSize`, `FontWeight`, `IconFont` | Core: Font presets and icon fonts are installed families | Presentation step |
| U7 | High contracts and preset options such as dark mode. | Themes HighContrast (system colors, automatic with `AutoHighContrast`), HCBlackYellow, Dark | Core: High contrast uses system colors; AutoHighContrast applies it | Windows high contrast on |
| U8 | Gradient support and default themes and palettes. | 10 themes, 9 palettes, `GradientMode` Radial / Linear, `GradientStrength` | Core: Gradient themes bring gradients, palettes and borders; every bundle validates | Ocean and Sunset themes |
| U9 | A cascade would lock / freeze the prior pie menu and maybe dim it (configurable). | `LockParent`, `DimParent`, `DimOpacity` | Core: settings exist and validate. Wpf: Offset cascade: the parent is locked and dimmed; Clicking the frozen parent closes the cascade; Replace and Ring cascades | Open a cascade |

## Behavior

| ID | Spec line (verbatim) | Implemented by | Automated | Manual |
|---|---|---|---|---|
| B1 | IMPORTANT logically separate from UI - as if regular context menus were used, if possible. | PieMenu.Core (model, settings, layout, hit test, session) has no WPF; both renderers drive the same session | Core: PieMenu.Core loads no WPF assembly; Pie and ContextMenu sessions give the same results; Callbacks run. Wpf: The same model as a standard ContextMenu gives the same results; An existing WPF ContextMenu becomes a pie | Render as ContextMenu |
| B2 | Similar to regular menus. | Command / Toggle / Radio / Submenu kinds, access keys, shortcut text, keyboard navigation, Esc and Backspace go back | Core: Keys resolve to menu actions like a regular menu; Tab cycles enabled wedges and access keys pick items; Back closes the cascade, then cancels | Keyboard only |
| B3 | Cascade similar return values. | `PieMenuResult.Path` such as `Rotate/+15`; same result shape for every renderer | Core: Cascades return the full path, like nested menus; Pie and ContextMenu sessions give the same results | Status line in the Demo |
| B4 | Tear off pie menus similar to Windows menus. Pin effect. | Pin button and tear strip; torn-off borderless window; `Session.Persistent` keeps it open | Core: A pinned (persistent) menu stays open after picks. Wpf: Middle click pins: the menu tears off into a window and stays open after picks; Dragging the move handle tears the menu off | Pin and tear off |

## Sizeable defaults

| ID | Spec line (verbatim) | Implemented by | Automated | Manual |
|---|---|---|---|---|
| S1 | Option to allow mouse to size the visual radius. Maybe Ctrl+Wheel while pie menu is open. | `ResizeGesture` Ctrl+Wheel, `MinDiameter`, `MaxDiameter`, `ResizeStep`, `RememberSize`, Ctrl+Plus / Ctrl+Minus | Core: Mouse gestures resolve to menu actions. Wpf: Ctrl+Wheel resizes within MinDiameter and MaxDiameter | Ctrl+Wheel on an open pie |
| S2 | When pie menu open right click and drag to move the pie menu. | `MoveGesture` RightDrag, move handle on the hub ring | Core: Mouse gestures resolve to menu actions. Wpf: Right drag moves the open menu without picking | Right-drag an open pie |

## Mouse & Keyboard

| ID | Spec line (verbatim) | Implemented by | Automated | Manual |
|---|---|---|---|---|
| M1 | Configurable mouse buttons, wheel action, wheel click, and keyboard modifiers. Settings tab and per emitted Pie Menu. | Gesture settings with modifiers, `WheelAction`, `PinGesture`, `PinKey`; global layer (Settings tab) and per-menu layer | Core: Gesture text is parsed into a canonical form; Mouse gestures resolve; Per-menu input settings override the global ones; Duplicate gesture bindings are reported | Settings tab |
| M2 | Right Mouse button for context Pie menu (initial one). Pin and Move options. | `OpenGesture` RightClick, `Register-PieMenu`, pin and move handle on the hub | Core: RightClick resolves to Open. Wpf: Right click on a registered target opens the pie with pin and move controls | Right-click the Demo canvas |
| M3 | Color and menu item framework plus toggled items. | Item schema (`Color`, `Category`, kinds), Toggle and Radio items with states | Core: Item kinds are inferred; Toggles flip and keep the menu open; Radio items pick one per group | View and Fill submenus |
| M4 | Click mouse wheel and hold to get some 2D value like color selection or dual index drill down into data. | `ValueGesture` MiddleHold, `Value2DMode` ColorWheel / DualIndex / XY, `Get-PieValue2D` | Core: 2D values: color wheel hue and saturation, dual index column and row; Value gesture: begin, live updates, commit. Wpf: Wheel hold picks a 2D color; release commits it. Demo -SelfTest: wheel-hold color | Hold the wheel button |

## Structure and Visual Layout

| ID | Spec line (verbatim) | Implemented by | Automated | Manual |
|---|---|---|---|---|
| L1 | Layered or cascading. Cascading can be in a logical direction - such as slight down and right or to not obscure data. | `CascadeMode` Replace / Ring / Offset; `CascadeDirection` Auto / Wedge / DownRight / Custom; `Get-PieCascadePlacement -AvoidBounds -Screen` | Core: Auto cascades stay on screen and off the data under the pointer; Fixed cascade directions; Hierarchical rings | Demo Transform cascade |
| L2 | Canned layouts for directional, color wheels, time, maybe dates. | Layouts Radial, Compass4, Compass8, Clock, Calendar, ColorWheel, Dial, HalfFan, QuarterFan, TwoRing, Hierarchy; `Get-PieCannedItems` | Core: Canned layouts generate items; Calendar labels follow the culture; Half and quarter fans | Layout presets |
| L3 | Some nuance of direction like clockwise or counter clockwise | `Direction`, `StartAngle`, `CenterFirst`, `Sweep` | Core: Clockwise and counterclockwise order; Wedges tile the full circle | Layout step |
| L4 | Distance from center can be another dynamic metric or selection – such as right | `Result.Distance` (0 to 1), Value items (`ValueMin` to `ValueMax`), `NormalizedDistance` in hit tests | Core: Distance from the center is a 0 to 1 value; Value items return a value by distance | Opacity item in the Demo |
| L5 | Concentric selections option. logical rings. | Item `Ring`, `RingMode` Independent / Hierarchical, `RingGap`, radio groups per ring (Clock) | Core: Hub, rings and pointing beyond the edge; Clock: two radio rings | Clock and Hierarchy presets |
| L6 | Also hover to open cascade option - with visual cu. | `HoverOpen`, `HoverOpenMs`, `HoverCue` progress arc | Wpf: Hover opens a cascade after the delay, with a progress cue | Hover a submenu |

## How to Present Menu Items

| ID | Spec line (verbatim) | Implemented by | Automated | Manual |
|---|---|---|---|---|
| P1 | If too many choices ways to resize, control center radius to show labels. show floating labels. | `AutoFit` (grow, then shrink the font), `HubRadius`, `Overflow` FloatingLabels / SplitRings / More, `MaxItemsPerRing` | Core: Too many items: AutoFit grows the pie, then labels float outside; The hub radius trades label room for hub room | Elements preset |
| P2 | Allow exploded views. | `Explode` None / Hover / Selected / All, `ExplodeOffset` | Core: Explode offsets point out along each wedge | Exploded preset |
| P3 | Allow toggle choices. | Toggle and Radio items, `StaysOpenOnToggle` | Core: Toggles flip and keep the menu open; Radio items pick one per group | ViewToggles preset |
| P4 | Allow multi-select choice in pie menus. | `SelectionMode` Multiple, hub Done (n), `Result.Items` | Core: Multi-select collects items, then Done commits them. Wpf: Multi-select with Done in the hub | MapLayers preset |
