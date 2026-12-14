# Versioning

Apps that use PieMenu load an exact module version, so a newer PieMenu never breaks them. Several versions live side by side, and each app moves to a new one when its author decides to.

## Layout

```
Modules\
  PieMenu.Core\1.0.0\PieMenu.Core.psd1, PieMenu.Core.psm1, Data\*.psd1
  PieMenu.Core\1.1.0\...                 <- a newer version next to the old one
  PieMenu.Wpf\1.0.0\PieMenu.Wpf.psd1     RequiredModules: PieMenu.Core = 1.0.0 (exact)
  PieMenu.Builder\1.0.0\...              RequiredModules: PieMenu.Core = 1.0.0, PieMenu.Wpf = 1.0.0
PieMenu.Versions.psd1                    pins for the Demo, Workbench, tests and generated code
```

The folder name, the manifest's `ModuleVersion` and the pins must match. PowerShell finds a version folder through `$env:PSModulePath`. `Import-PieMenuModules.ps1` adds this `Modules` folder for the current process only; nothing is installed.

## Version numbers (SemVer)

| Change | Bump | Examples |
|---|---|---|
| Fix, with no change in behavior or settings | patch: 1.0.0 to 1.0.1 | a hit-test rounding fix, a better default color |
| Additions that keep every old script working | minor: 1.0.x to 1.1.0 | a new setting (with a default that keeps the old look), a new theme, preset, layout or command |
| Anything an existing script could notice | major: 1.x to 2.0.0 | a renamed or removed setting or command, a changed result shape or default behavior |

Rules that keep old scripts working:
- **New settings** need a `Default` that reproduces the old behavior, and `Since` set to the new version.
- **Renaming a setting** needs a migration (below). Keep accepting the old name until the next major version.
- **PieMenuResult** properties are only ever added.
- **Item properties and Kinds** are only added, never renamed, in minor versions.

## Cutting a new version

1. Copy the module folder, for example `Modules\PieMenu.Core\1.0.0` to `Modules\PieMenu.Core\1.1.0`. Leave 1.0.0 alone; apps pinned to it keep using it.
2. In the new folder's `.psd1`, set `ModuleVersion = '1.1.0'`. Keep the `GUID`: it identifies the module, not the version.
3. Make the changes in the new folder only. Remember the rules for module code in [EXTENDING.md](EXTENDING.md).
4. If modules depend on the new version, give them new versions too. For example, a `PieMenu.Wpf\1.1.0` would get `RequiredModules = @(@{ ModuleName = 'PieMenu.Core'; RequiredVersion = '1.1.0'; GUID = '...' })`.
5. Update `PieMenu.Versions.psd1` once you want the Demo, the Workbench, the tests and newly generated code to use the new version.
6. Add the new version to [CHANGELOG.md](CHANGELOG.md).
7. Run every suite on both engines (`Launch.bat`, option 5). If you changed a schema, also run `Tests\Invoke-PieMenuTests.ps1 -UpdateDocs`.

The Core tests include a side-by-side check. They copy `Modules` to a temp folder, add a fake 1.0.1, and confirm that a pinned import still loads 1.0.0, while asking for 1.0.1 or giving no pin loads the newer one.

## Pinning in an app

Load exact versions in any of these ways:

```powershell
# 1. The helper (uses PieMenu.Versions.psd1, or -Pins to override one)
& .\PieMenu\Import-PieMenuModules.ps1 -Module Core, Wpf
& .\PieMenu\Import-PieMenuModules.ps1 -Pins @{ 'PieMenu.Core' = '1.1.0'; 'PieMenu.Wpf' = '1.1.0' }

# 2. Plain PowerShell (what generated Module output does)
$env:PSModulePath = 'C:\path\to\PieMenu\Modules' + [IO.Path]::PathSeparator + $env:PSModulePath
Import-Module PieMenu.Core -RequiredVersion 1.0.0
Import-Module PieMenu.Wpf  -RequiredVersion 1.0.0

# 3. At the top of a script
#Requires -Modules @{ ModuleName = 'PieMenu.Wpf'; RequiredVersion = '1.0.0' }
```

Without `-RequiredVersion`, PowerShell loads the newest version it finds. That is fine for experiments but not for apps.

Generated code records the versions it was built with, in the header comment and the `Import-Module -RequiredVersion` lines. Standalone output embeds the source of those versions, so it never changes.

## Settings versions and migrations

Settings carry `SchemaVersion`, currently 1. Saved files such as `UserData\Settings.json` and presets store it.
- `Update-PieMenuSettings` (called by `Merge-PieMenuSettings` and `Import-PieMenuSettings`) upgrades older layers step by step.
- A layer without `SchemaVersion` counts as current, unless it uses an old key name. For example, `InnerRadius` from MyPieMenu v0.1 marks it as schema 0, and it migrates to `HubRadius`.

To rename a setting in a new version:
1. Raise `SchemaVersion` in `Data\Settings.Schema.psd1` and `$Script:SchemaVersion` in `PieMenu.Core.psm1`.
2. Add a migration from the previous version to `$Script:Migrations`, and the old key to `$Script:LegacyKeys`:

   ```powershell
   $Script:Migrations[1] = { param([hashtable]$S); if ($S.ContainsKey('OldName')) { $S.NewName = $S.OldName; $S.Remove('OldName') }; $S }
   ```
3. Add a Core test that migrates an old layer.
