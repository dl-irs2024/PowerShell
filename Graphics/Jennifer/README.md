# Jennifer's Funbench

A cartoonish, themed WPF workbench for Windows PowerShell 5.1 and PowerShell 7.x. The window has no border and is not rectangular: **JENNIFER** sticks out at the top, drawn with colorful nested letter outlines, and the body below is a rounded rectangle. The center work area is pluggable through PowerShell modules. The first plugin is **OneDrive Warrior**.

New here? Open **[StartTheFunHere.html](StartTheFunHere.html)** in a browser for a guided, animated (and noisy) tour with screenshots, a file table and troubleshooting help.

## Files

| Path | What it is |
| ---- | ---------- |
| `Jennifers.Funbench.ps1` | The app (single file, ASCII-only) |
| `Launch.bat` / `Launch.cmd` | Menu to pick the engine, or run the SelfTest |
| `StartTheFunHere.html` | Illustrated guide and troubleshooting |
| `docs\img\*.png` | Screenshots for the guide (made by `-SelfTest -SnapshotDir docs\img`) |
| `Modules\OneDriveWarrior\` | The first work area plugin |
| `Modules\_Template\` | A minimal sample plugin to copy |
| `Funbench.settings.json` | Saved settings (created on first save) |
| `Cursors\<Theme>\*.cur` | Generated themed cursors (arrow, hand, wait) |
| `Sounds\<Theme>\*.wav` | Generated themed sounds (safe to delete; regenerated) |

## Running

Double-click `Launch.bat`. Its menu offers:

1. Windows PowerShell 5.1 (`-Engine Desktop`)
2. PowerShell 7.x (`-Engine Core`)
3. The engine saved in your settings
4. SelfTest on both engines
5. Exit

Or run it directly:

```powershell
.\Jennifers.Funbench.ps1 [-Engine Auto|Desktop|Core] [-Theme Friday] [-CursorMode Cur|Overlay|System]
                        [-WorkArea OneDriveWarrior] [-SettingsPath file.json] [-SelfTest] [-SnapshotDir dir] [-Mute]
```

- **Engine**: `Auto` stays in the current engine. `Desktop` and `Core` relaunch the script in that engine (in STA mode). The `Engine` value in the settings file works the same way.
- **CursorMode**:
  - `Cur` uses real themed `.cur` files. The files are always generated.
  - `Overlay` draws the themed cursor image over the window. Use it for animated, larger cursors.
  - `System` uses the normal Windows cursors.
- **SelfTest**: builds the window, cycles every theme, cursor mode, plugin and view, clicks every shelf button, and checks the sound files and playback. It exits with code 0 if everything passed, 1 if anything failed. It never writes the settings file and never changes your files (it plays sounds at volume 0). Add `-SnapshotDir` to also save a PNG of the window for each theme and view.
- **Mute**: silences all sounds for this session without changing the saved sound settings.

Window controls: drag the logo or the body to move the window. Double-click to maximize or restore. Use the bottom-right grip to resize. The gear button opens Settings.

## Themes

| Theme | Mood |
| ----- | ---- |
| Business | Navy and gold, briefcase badge, "Quarterly fun, on budget." |
| Flourescent | Neon on black, glow effect, lightning badge |
| Chillax | Pastel teal, floating bubbles, sun badge |
| Friday | Party: confetti, hot gradients, bouncing logo |
| Monday | Sleepy: grey, drifting "z"s, coffee badge |

Each theme supplies:
- the logo outline colors and its badge
- a color palette, shown in the toolbar
- arrow, hand and busy cursors
- styled dropdowns, textboxes, scrollbars, tabs and list views
- shaped buttons: the OK pill, the round **GO**, the octagon **STOP**, the Analyze blob, the Visualize button, and four dashed placeholder slots
- screen tip colors: `TipBack` (two-color gradient), `TipBorder`, `TipTitle`, `TipText`, `TipFontSize` and `TipRadius`. If a theme leaves any out, the tip falls back to the theme's panel, accent and text colors.

## Screen tips

Hover over any area (toolbar, logo, palette, cursors, buttons, settings, log, status bar, or plugin content) to see a screen tip. Tips are rounded boxes in the theme's colors, with the theme emblem, a bold title, and text that is larger than the normal UI text. They change color when you switch themes. Turn them off with **Settings > Screen tips**; the setting is saved.

Plugins can add tips in three ways:

```powershell
& $ctx.Tip $element 'Title' 'Body text'          # rich themed tip
$element.ToolTip = 'Title|Body text'             # string shorthand, converted after the content loads
$ctx.Labels['Go.Tip'] = 'What GO does here'      # tip text for a shelf button
```

## Sounds

No audio files ship with the app. A small C# synthesizer inside the script renders every sound from note recipes the first time a theme is used, and caches them as WAV files in `Sounds\<Theme>\`. If that folder is not writable, it uses `%LOCALAPPDATA%\JennifersFunbench\Sounds\` instead. The files are regenerated automatically when the recipes change; delete the folder to force it.

| Theme | Clicks | Music loop | Random ambient sounds |
| ----- | ------ | ---------- | --------------------- |
| Business | marimba ticks | elevator jazz, 100 bpm | keyboard taps, email ding, elevator chime, paper shuffle |
| Flourescent | laser zaps | synthwave, 120 bpm | neon hum, laser pew, arcade blips, glitches |
| Chillax | bubble bloops | slow pads, 70 bpm | bubbles, wind chimes, ocean wave, bird chirps |
| Friday | cowbell | party beat, 124 bpm | cheers, party poppers, whistle, air horn, slide whistle |
| Monday | sleepy thuds | drone, 56 bpm | yawn, snore, coffee slurp, tick-tock, sigh |

Every theme also has GO, STOP, OK, error (Friday: a sad trombone) and theme-switch jingles. GO / STOP / OK play for the matching shelf buttons; every other button plays the click. Log errors play the error sound.

**Settings > Sound** (all saved, all applied immediately):

| Setting | Default | Meaning |
| ------- | ------- | ------- |
| `Sounds` | on | Click sounds and jingles |
| `Music` | off | Looping background music |
| `Ambient` | off | A random ambient sound every 8 to 40 seconds |
| `EffectsVolume` | 0.6 | 0 to 1, for clicks, jingles and ambient sounds |
| `MusicVolume` | 0.35 | 0 to 1, for the music loop |

The **Test sound** button plays a random jingle and ambient sound. Start with `-Mute` to silence one session. Playback uses WPF `MediaPlayer`; on Windows N editions install the Media Feature Pack.

## Plugin contract

Every folder in `Modules\<Name>\` that contains `<Name>.psm1` (or `.psd1`) is loaded. A plugin module exports two functions:

```powershell
Get-FunbenchPlugin   # -> @{ Name; DisplayName; Description; Views = @('A','B'); DefaultView;
                     #       Settings = @( @{ Name; Label; Type; Default; Choices; Description } ) }
New-FunbenchContent -Context $ctx   # -> a WPF UIElement for $ctx.Settings.View
```

Setting `Type` can be `Choice`, `String`, `Int`, `Bool` or `Path`. Settings appear automatically in the Settings panel, and their values are saved per plugin.

### `$ctx` members

| Member | Use |
| ------ | --- |
| `Settings` | Effective values: defaults, then saved values, plus `View` |
| `Theme`, `ThemeName`, `Resources` | The current theme data and its WPF resources |
| `Actions`, `Labels` | Keys `OK`, `Go`, `Stop`, `Analyze`, `Visualize`, `P1`..`P4`, `Filter`. Set a scriptblock under a key in `Actions` to enable that button; set text under the same key in `Labels` to rename it. Set `Labels['<Key>.Tip']` to set the button's screen tip. `Filter` receives the text from the filter box. |
| `Log`, `Status` | `& $ctx.Log 'text' [Info\|Warn\|Error]`, `& $ctx.Status 'text'` |
| `RunAsync`, `CancelAsync`, `IsBusy` | `& $ctx.RunAsync { param($A, $Sync) ... } $args { param($result, $sync) ... }` runs the work in a background runspace. The work scriptblock must be self-contained. Stop sets `$Sync.Cancel`; set `$Sync.Message` or `$Sync.Progress` to report progress. |
| `Confirm` | Yes/no dialog. Always returns `$false` in SelfTest. |
| `Style`, `Bind`, `Brush` | Get a theme style, bind a property to a theme resource so it follows theme changes, or get a brush |
| `Tip` | `& $ctx.Tip $element 'Title' 'Body'` adds a themed screen tip |
| `SaveSetting`, `Rebuild`, `SetView` | Save a setting, rebuild the content, or switch views |
| `RebuildOnThemeChange` | Set to `$true` if your content draws theme colors directly |
| `SelfTest`, `ScriptRoot`, `DataRoot` | Whether SelfTest is running, the app folder, and a per-plugin data folder |

Keep plugin state in `$script:` variables. Do not call `.GetNewClosure()` on action scriptblocks, because they must stay bound to the module. See `Modules\_Template\_Template.psm1` for a complete small example.

## OneDrive Warrior

The scanner runs in a background runspace and reads only file attributes. **Cloud-only files are never downloaded or hashed.**

| View | What it does |
| ---- | ------------ |
| Dashboard (default) | Tiles: files, total size, on device, online-only, duplicates, large files. Bars for the top folders, file types and age. Warrior insights, an HTML report export, and copy summary. |
| Cleanup | Tabs for large, old and duplicate files. **Free up space** makes files online-only (`attrib +U -P`). **Keep on device** pins them (`+P -U`). **Recycle** sends files to the Recycle Bin. You can also reveal files in Explorer, export to CSV, and filter. Every destructive action asks for confirmation first. |
| Cartoon | The warrior fights clutter monsters (Duplicate Dragon, Mega-File Ogre, Ancient Dust Bunny). The Disk HP bar shows free space. |
| GraphAPI | Optional. Uses `Microsoft.Graph.Authentication` (`Connect-MgGraph`) to show drive quota, recent files and shared items. Uses delegated scopes from settings (default `Files.Read`). |

Settings: OneDrive folder, max items per list, large-file MB, old-file days, SHA-256 duplicate confirmation (local files only), max files to hash, Graph scopes.
