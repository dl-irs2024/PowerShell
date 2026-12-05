## Plan: True Under-Cursor SVG Lens (WebView2)

Replace the current second-browser "magnifier" with a real lens that follows the pointer and zooms the SVG content directly under the cursor. Implement this by migrating SVG rendering from WPF `WebBrowser` to Edge `WebView2`, injecting a small JS/CSS lens overlay, and keeping robust fallback to current non-lens behavior when WebView2 is unavailable.

**Steps**
1. Phase 1: Add WebView2 runtime bootstrap (blocking)
1. Copy proven WebView2 assembly/loader resolution pattern from `Renderings/EdgeBrowserWpf.ps1` into `Viewers/WpfJpegViewer.Paste.SVG.ps1` as reusable helpers:
1. `Resolve-WebView2Assembly`
2. `Resolve-WebView2Loader`
3. `Import-NativeLibrary`
4. `Initialize-WebView2Environment`
2. Add script-level capability state:
1. `script:IsWebView2Available`
2. `script:IsSvgLensEnabled`
3. `script:IsSvgLensActive`
4. `script:SvgLensZoom`
5. `script:SvgLensSize`
3. Keep fallback behavior explicit: if WebView2 fails, preserve existing SVG fallback (`Open in Edge`) and hide lens controls.

2. Phase 2: Replace SVG host control path (depends on Phase 1)
1. In main XAML, replace `svgViewer` (`WebBrowser`) with `svgWebView` (`wv2:WebView2`) and add `xmlns:wv2` declaration.
2. Update `FindName` references and all SVG navigation/zoom handlers to use WebView2 APIs:
1. Navigation: `CoreWebView2.Navigate(file://...)`
2. Script execution: `ExecuteScriptAsync(...)`
3. Initialization guard: only call SVG operations after `EnsureCoreWebView2Async` succeeds.
3. Retire IE-DOM-specific zoom probes (`Document.body.style.zoom`) for SVG path; replace with WebView2 DOM script probes.

3. Phase 3: Implement true lens overlay in SVG document (depends on Phase 2)
1. On SVG load completion, inject lens JS/CSS exactly once per document:
1. Create floating lens `<div id="svgLens">` clipped with circular/rounded style.
2. Use cloned SVG fragment or transformed content surface inside lens, scaled by `script:SvgLensZoom`.
3. Track mousemove to set lens position centered on pointer and inverse-transform content to show area beneath cursor.
2. Bind wheel + +/- controls to lens zoom only (not whole document zoom while lens active).
3. Add toggle semantics for lens mode:
1. `btnSvgMagnifier` changes to `Lens On`/`Lens Off`.
2. Lens is available only for SVG + WebView2 ready.
3. Lens automatically deactivates on non-SVG selection.

4. Phase 4: Remove conflicting old magnifier path (parallel with late Phase 3 cleanup)
1. Remove/disable old child-window functions:
1. `Show-SvgMagnifier`
2. `Sync-SvgMagnifierToCurrentFile`
3. `Close-SvgMagnifier`
4. old magnifier state vars
2. Keep public button name (`btnSvgMagnifier`) to avoid broad UI churn; repurpose it to lens toggle.
3. Ensure no residual references close/open separate magnifier windows.

5. Phase 5: Lifecycle and fallback hardening (depends on Phases 2-4)
1. Update `Load-Image` and selection flows:
1. SVG load initializes lens infra and resets lens state.
2. JPEG load tears down SVG lens state cleanly.
2. Update `Update-ViewerToolbarForCurrentImage`:
1. Show lens toggle only when SVG + WebView2 available.
2. Preserve existing `Open in Edge` button semantics when embedded zoom/lens support unavailable.
3. Main window closing path should dispose WebView2-related state safely.

6. Phase 6: Validation
1. Manual:
1. Load SVG, enable lens, verify lens follows cursor and zooms underlying geometry/text crisply.
2. Verify +/- and wheel change lens zoom only.
3. Switch SVG files while lens on; lens remains functional on new file.
4. Switch to JPEG; lens controls hide and state resets.
5. Simulate WebView2 missing/unavailable; verify graceful fallback and no crashes.
2. Diagnostics:
1. Run `get_errors` on `Viewers/WpfJpegViewer.Paste.SVG.ps1`.
2. Confirm no new parser/runtime-blocking errors.

**Relevant files**
- `c:/Users/YMJNB/OneDrive - Internal Revenue Service/Documents/PowerShell 2025/PowerShell v5.1/WPF PowerShell NC/Viewers/WpfJpegViewer.Paste.SVG.ps1` — primary implementation for SVG host migration, lens logic, toolbar, lifecycle.
- `c:/Users/YMJNB/OneDrive - Internal Revenue Service/Documents/PowerShell 2025/PowerShell v5.1/WPF PowerShell NC/Renderings/EdgeBrowserWpf.ps1` — reference for stable WebView2 bootstrap and init sequence.

**Verification**
1. Execute SVG lens interaction matrix (move, zoom, toggle, file switch, format switch).
2. Validate fallback matrix (WebView2 available/unavailable).
3. Run analyzer/diagnostics using `get_errors` and confirm no new blocking issues.

**Decisions**
- Included: true in-app cursor-following lens for SVG via WebView2.
- Included: retain existing Open in Edge fallback when embedded features fail.
- Excluded: retaining child-window magnifier as primary path.
- Excluded: bitmap screenshot magnifier (does not meet vector-quality requirement).

**Further Considerations**
1. Lens shape default recommendation: circular 220px with 2.0x start zoom.
2. Optional enhancement after baseline: lock lens with click-to-freeze for inspection.
3. Optional enhancement after baseline: keyboard shortcuts (`M`, `+`, `-`) for lens control.
