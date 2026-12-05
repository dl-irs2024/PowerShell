## Plan: SVG Maximize Fallback to Edge

Implement SVG-specific toolbar behavior so embedded SVG controls remain available only when browser zoom is supported; otherwise hide fit/zoom controls for SVG and repurpose Maximize to Open in Edge. Keep raster/JPEG behavior unchanged.

**Steps**
1. Discovery baseline in script event flow
1. Confirm where SVG mode is detected and where toolbar state is currently static (`Load-Image`, `Set-Zoom`, `Apply-FitMode`, `Set-FullscreenMode`, toolbar button click handlers).
2. Identify all UI elements to toggle for SVG fallback state (`btnFit`, `btnFitWidth`, `btnFitHeight`, `btnResetView`, `btnZoomOut`, `btnZoomIn`, `btnToggleFullscreen`).

2. Add SVG browser capability detection
1. Introduce script state flag for SVG embedded zoom capability (e.g., `script:IsSvgBrowserZoomSupported`).
2. In SVG load completion, probe `svgViewer.Document` and DOM body/style availability required by `Apply-SvgBrowserZoom`.
3. Mark unsupported state when DOM zoom cannot be applied consistently; preserve status text hint for user transparency.

3. Add toolbar mode switcher
1. Add helper function to update toolbar controls by current image kind + capability (e.g., `Update-ViewerToolbarForCurrentImage`).
2. For raster images: keep all existing controls visible/enabled and Maximize semantics unchanged.
3. For SVG with supported embedded zoom: keep current fit/zoom controls and Maximize behavior.
4. For SVG with unsupported embedded zoom:
1. hide fit/zoom/reset controls
2. set Maximize button text to `Open in Edge`
3. update tooltip to explain external open fallback

4. Rewire Maximize button behavior
1. Update `btnToggleFullscreen` click handler to branch by current image kind + capability.
2. In SVG unsupported mode, launch selected SVG path in Microsoft Edge via `Start-Process` and skip fullscreen transitions.
3. Keep existing `Set-FullscreenMode` behavior fully intact for raster and supported SVG.

5. Keep state consistent across transitions
1. Call toolbar update helper from `Load-Image`, selection changes, clear list/reset flows, and fullscreen enter/exit points to avoid stale labels.
2. Ensure `btnCloseFullscreen` remains tied to fullscreen state only and not shown for Edge fallback mode.

6. Verification pass
1. Manual matrix:
1. JPEG file: fit/zoom visible; Maximize/Close Maximized behavior unchanged.
2. SVG with controllable embedded browser: fit/zoom visible; existing in-app behavior preserved.
3. SVG with unsupported embedded zoom: fit/zoom/reset hidden; Maximize reads Open in Edge and opens Edge.
2. Run diagnostics (`get_errors`) to confirm no new parse/runtime issues beyond existing analyzer warnings.

**Relevant files**
- `c:/Users/YMJNB/OneDrive - Internal Revenue Service/Documents/PowerShell 2025/PowerShell v5.1/WPF PowerShell NC/Viewers/WpfJpegViewer.Paste.SVG.ps1` — add capability detection, toolbar mode helper, Maximize branching, and state refresh points.

**Verification**
1. Open mixed image list and switch between JPEG and SVG repeatedly to verify toolbar text/visibility updates correctly.
2. Trigger unsupported SVG fallback path and confirm Edge launches current SVG file.
3. Confirm fullscreen close path still restores prior labels/tooltips for non-fallback modes.

**Decisions**
- For SVG, Maximize becomes Open in Edge only when embedded zoom is unsupported.
- No child window fallback; external Edge fallback only.
- Scope included: SVG toolbar behavior + Maximize action branching.
- Scope excluded: new window classes, non-Edge browser chooser, broad UI redesign.
