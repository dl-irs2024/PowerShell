# MyPieMenu WPF testing checklist

## Static checks performed

- [x] Source files and usage documentation created.
- [x] XAML XML syntax parsed successfully (Python XML parser on build host).
- [x] Required named controls used in the demo exist in its XAML.
- [x] Geometry equations verified for 2, 4, 6, 8, 12 slices: clockwise rotation, nonzero ring thickness, no sector overlaps, and valid arc radii.
- [ ] Runtime execution in Windows PowerShell 5.1: **not available in build host**.
- [ ] Runtime execution in PowerShell 7.x on Windows: **not available in build host**.

## Windows functional checks to perform

1. Open `Demo-MyPieMenu.ps1` using `powershell.exe -NoProfile -STA -File ...`.
2. Verify the window displays a triangle, grid, and matrix readout.
3. Right-click the canvas; verify the circular six-sector Popup opens near the pointer.
4. Hover each sector; confirm highlighting, center label, and tooltip.
5. Select each command; confirm the polygon and numerical matrix both change.
6. Choose Reset; confirm identity matrix is restored.
7. Click the central CLOSE hub; confirm no transformation runs.
8. Click elsewhere outside the menu; confirm it closes automatically.
9. Press Esc while the menu has keyboard focus; confirm dismissal.
10. Open near all four monitor edges; verify placement is acceptable.
11. Repeat on multiple displays, including mixed 100%/150% scaling if available.
12. Run from a PowerShell 7.x Windows session. Verify feature parity.
13. Close the main window, reopen, and check that event handlers do not generate errors.
14. Test with a WPF host application that has its own right-click menu to avoid accidental double activation.
15. Test with 2, 4, 6, 8, and 12 items; confirm labels remain readable and command matching is correct.

## Known limitations to decide before production reuse

- Full keyboard navigation and screen-reader support is not included.
- Per-user persistent settings, animations beyond WPF popup fade, multilevel menus, touch gestures, and icons are not included.
- WPF Popup and transparent content may behave differently at high DPI or with security controls.
- No signing or packaging is done; follow agency script-signing requirements.
