<a name="top"></a>

# WpfJpegViewer Help

PowerShell 5.1 WPF image viewer for JPEG and SVG files (`WpfJpegViewer.Paste.SVG.Caption.Dec2026.ps1`)

---

## Table of Contents

1. [Overview](#section1)
2. [Adding and Removing Files](#section2)
3. [File List](#section3)
4. [Image Viewer and Zoom](#section4)
5. [Navigation](#section5)
6. [Maximize Mode](#section6)
7. [Image Properties](#section7)
8. [Comment Editing](#section8)
9. [Paste Image From Clipboard](#section9)
10. [Caption](#section10)
11. [SVG Support](#section11)
12. [Keyboard and Mouse Shortcuts](#section12)
13. [Status Bar](#section13)
14. [Settings File](#section14)
15. [About Dialog and Splash Screen](#section15)

---

<a name="section1"></a>
## 1. Overview
[▲ Top](#top)

WpfJpegViewer is a single-file PowerShell 5.1 WPF application for browsing, viewing and annotating `.jpg`, `.jpeg`, `.jfif` and `.svg` files. Run the `.ps1` script directly; nothing needs to be installed.

Main features:

- A file list that switches between Card and Table layouts depending on its width.
- Zoom (Fit, Fit Width, Fit Height, custom) and pan.
- A Maximize mode that shows only the image and its comment.
- Inline comment editing for JPEG and SVG.
- Pasting clipboard images as JPEG files, with an automatic file name and comment.
- A caption generator that saves a captioned JPEG copy.

Window positions, the file list and viewer preferences are saved when the app closes.

---

<a name="section2"></a>
## 2. Adding and Removing Files
[▲ Top](#top)

The top toolbar has these buttons:

- **Add Files** - pick one or more `.jpg`, `.jpeg`, `.jfif` or `.svg` files.
- **Add Folder** - adds every supported image in the chosen folder. Sub-folders are not included.
- **Paste** - saves a clipboard image as a new JPEG file. See [Paste Image From Clipboard](#section9).
- **Clear** - empties the file list and resets the viewer.

You can also:

- **Drag and drop** files or folders onto the window or onto the file list. Folders add their supported images, without sub-folders.
- **Right-click the list and choose Remove File From List** to remove the selected file(s) from the list. The files on disk are not touched.

Files are added to the current list and duplicates are skipped. When the app closes, the list and the selected file are saved; files that still exist are restored at the next start.

---

<a name="section3"></a>
## 3. File List
[▲ Top](#top)

The list on the left switches layout automatically by width. There is no toggle button.

- **Card layout** (narrow list) - each card shows:
  - The file type and name, and the date modified.
  - Pills for the format (JPEG/SVG), **W**, **H** and **DPI**.
  - A dark purple **Caption** pill, to the right of DPI, when captioned (see below).
  - The standard resolution name when it matches one (e.g. *Full HD*, *QHD/2K*).
  - The file size and the compression ratio.
  - A yellow note icon when the image has a comment. Hover over it to see the comment.
- **Table layout** (list wider than about 500 px) - columns:
  - **C** (comment icon), **Type**, **Name**, **Modified**, **W**, **H**, **DPI**.
  - **Captioned**, **Resolution**, **Size**, **Ratio**.

**Sorting (Table layout):** click a column header to sort, and click it again to reverse. These columns sort: Name, Modified, W, H, DPI, Captioned, Resolution, Size and Ratio.

**When an image counts as captioned.** The **Caption** pill and the **Captioned** column appear when the file name contains the word `caption` in any letter case, for example `photo.caption.jpg` or `My Caption Notes.svg`. Nothing else is checked.

**Resizing the panes:**

- **Double-click the splitter** between the list and the viewer to cycle the list width through 50%, 25% and the original width.
- The splitter between the image and the properties/comment area cycles the same way.

---

<a name="section4"></a>
## 4. Image Viewer and Zoom
[▲ Top](#top)

Selecting a file shows it in the viewer on the right.

Toolbar buttons:

- **Fit** - shows the whole image.
- **Fit Width** - fills the viewer width. Shortcut: `Ctrl+2`.
- **Fit Height** - fills the viewer height.
- **R** - resets the view: Fit, then scrolls to the top-left.
- **-** and **+** - zoom out or in by 20%. The current zoom is shown as *Zoom: NN%*.

Mouse:

- **Mouse wheel** over the image - zoom in or out (12% per step).
- **Click and drag** - pan the image.
- **Double-click the image** - Fit Width.

**Zoom is remembered.** The zoom mode (Fit, Fit Width, Fit Height or custom) applies to every image you select. It is also saved when the app closes, along with the custom zoom level, and restored at the next start.

---

<a name="section5"></a>
## 5. Navigation
[▲ Top](#top)

- **Prev** and **Next** toolbar buttons.
- The **&lt;** and **&gt;** arrows that appear when you hover over the image.
- **Left Arrow** and **Right Arrow** keys.
- Clicking any item in the file list.

Navigation wraps around: Next on the last file goes to the first, and Prev on the first goes to the last.

---

<a name="section6"></a>
## 6. Maximize Mode
[▲ Top](#top)

**Maximize** fills the screen with the image and the comment panel:

- The window becomes borderless, topmost and maximized.
- The toolbar, file list, properties grid and status bar are hidden.
- The comment panel stays at the bottom.

To leave Maximize mode, click **Close Maximized** or press `Esc`.

For an SVG that the embedded viewer cannot zoom, **Maximize** opens the file in Microsoft Edge instead (or in the default app if Edge is unavailable).

---

<a name="section7"></a>
## 7. Image Properties
[▲ Top](#top)

The **Image Properties** grid shows these values for the selected file:

- File type and name, comment source, full path and size.
- Date created and date modified.
- Pixel width and height.
- For JPEG: horizontal and vertical DPI, and the raw format.

Any URLs in the comment are listed as **Comment URL** rows. Click a URL row to open it in your browser.

Toolbar buttons:

- **Copy Properties** - copies the grid in the format chosen in the drop-down: *Text*, *PSObject format*, *CSV* or *TSV Tab separated*. The choice is remembered.
- **Caption** - opens the caption dialog. JPEG only; see [Caption](#section10).
- **Copy Image** - copies the displayed JPEG to the clipboard. Not available for SVG yet.

---

<a name="section8"></a>
## 8. Comment Editing
[▲ Top](#top)

The **Image Comment** panel shows the comment stored in the file, and has these buttons:

- **Edit** - makes the comment box editable.
- **Save** - writes the comment to the file.
- **Revert** - discards your edits.
- **Copy Comment** - copies the comment text to the clipboard.

How the comment is stored:

- **JPEG:** written to the EXIF `ImageDescription` (ASCII) and `XPComment` (Unicode) fields. The file is re-saved in place at JPEG quality 100.
- **SVG:** stored in a `<metadata>` element (`x-viewer-comment:v1`). Adding a comment renames the file with a `.note` suffix, for example `diagram.note.svg`. Clearing the comment removes the suffix.

> **Note:** If you select another file while editing, unsaved edits are discarded.

---

<a name="section9"></a>
## 9. Paste Image From Clipboard
[▲ Top](#top)

Click **Paste**, or press `Ctrl+V` in the main window, to open the **Paste JPEG From Clipboard** dialog.

- `Ctrl+V` only opens the dialog when the clipboard holds an image. Otherwise the status bar says so.
- While you are typing in an editable text box, such as when editing a comment, `Ctrl+V` pastes text as usual.

The dialog loads the clipboard image automatically. **Paste From Clipboard** reloads it.

**File name** box - pre-filled and editable:

```
PasteImage_<App>_<W>x<H>_<dpi>dpi_<Day>_<yyyy-MM-dd_HHmmss>_<TZ>.jpg
e.g. PasteImage_msedge_1920x1080_96dpi_Fri_2026-12-04_154512_EST.jpg
```

- *App* is the last app you used before switching back to the viewer, for example `msedge`, `OUTLOOK` or `SnippingTool`.
- If no app was recorded, *App* is the app that owns the clipboard, otherwise `Unknown`.
- Taskbar, desktop, Alt+Tab and Start/Search windows are ignored.

**JPEG Comment** box - pre-filled:

```
<file name> | <W> x <H> px | <dpi> DPI | <Day> <yyyy-MM-dd HH:mm:ss> <time zone> (UTC±hh:mm)
```

- While you leave the comment unchanged, it follows edits to the file name. Once you type in it, your text is kept.

**Save:**

1. The Windows Save dialog opens with the file name already filled in. The folder is the selected image's folder; if there is none, the last paste folder; otherwise Pictures. A `Captioned\` folder is replaced by its parent, so saving a caption copy doesn't move you into `Captioned\`. **Add Files** and **Add Folder** start in the same folder.
2. The image is written once at JPEG quality 100, with its DPI and the comment embedded.
3. The new file is added to the list and selected.

---

<a name="section10"></a>
## 10. Caption
[▲ Top](#top)

**Caption** (Image Properties toolbar, JPEG only) opens **Add Caption to JPEG**. It adds a colored gradient band with a title and subtitle at the top of the image. The original file is never changed.

**Caption Title**

- Taken from the file name, without suffixes such as `.note`, `.caption`, `(2)` and `_2x`.
- Only the text before the first ` - ` is used. It is title-cased and limited to 7 words.
- For pasted files (`PasteImage_...`), the title is **Pasted from &lt;App&gt;** unless more text follows the time stamp.

**Subtitle**

- A short summary of the comment, taken from the first line or sentence.
- URLs and filler words (*the, a, an, this, very, just...*) are removed.
- At most 45 characters, ending on a whole word.
- For pasted files, the automatic metadata line is skipped. If no other text exists, the subtitle is the paste date and time, for example `Fri 2026-12-04 15:45 EST`.

**Placement**

- *Extend - make image taller* (default) - the band is added above the full image.
- *Overlay - same size (semi-transparent)* - the band is drawn over the top of the image.

**Color Theme**

- *Auto (from image)* samples the top of the image and picks Navy Blue, Maroon or Twilight Purple for contrast.
- Or pick Navy Blue, Forest Green, Maroon, Slate / Dark or Twilight Purple.

**Add contrasting border** - draws a thin border around the whole image.

**Preview** - updates shortly after each change. It is downscaled for speed.

**Save Copy**

- Writes `Captioned\<base>.caption.jpg` next to the original at full resolution and JPEG quality 100, keeping the original's comment.
- The `Captioned\` folder is created if needed. A source already inside `Captioned\` is saved in that same folder.
- Existing names are numbered, for example `photo.caption (1).jpg`.
- The copy is added to the list and selected, and the original gets the **Caption** pill.
- Placement, theme and border choices are remembered.

---

<a name="section11"></a>
## 11. SVG Support
[▲ Top](#top)

SVG files are shown in an embedded WPF `WebBrowser` control (the Internet Explorer engine).

- **Zoom:** the zoom buttons, Fit modes and mouse wheel work for SVG through browser zoom.
- **If the browser cannot zoom:** the zoom buttons are hidden, the zoom readout shows *Zoom: external (Edge)*, and **Maximize** opens the SVG in Microsoft Edge.
- **Comments:** SVG comments are supported; see [Comment Editing](#section8).
- **Not available for SVG:** Caption and Copy Image.

---

<a name="section12"></a>
## 12. Keyboard and Mouse Shortcuts
[▲ Top](#top)

| Key / Mouse | Action |
|-------------|--------|
| `Ctrl+V` | Open the Paste dialog (when the clipboard has an image and no editable text box has focus). The **Paste** button shows a small yellow `V` badge. |
| `Ctrl+2` | Fit Width. The **Fit Width** button shows a small yellow `2` badge. |
| `Left Arrow` | Previous image (wraps) |
| `Right Arrow` | Next image (wraps) |
| `Esc` | Leave Maximize mode |
| Mouse wheel over image | Zoom in / out |
| Click + drag image | Pan |
| Double-click image | Fit Width |
| Double-click a splitter | Cycle pane size: 50% / 25% / original |
| Right-click file list | Remove File From List |

---

<a name="section13"></a>
## 13. Status Bar
[▲ Top](#top)

From left to right:

- **About** - opens the About dialog.
- **?** - opens this help (`WpfJpegViewer.Help.html`) in your default browser.
- **Version** - a toolbox emoji followed by the version, build and the script's last-modified date, e.g. `v1.0.0 build 2 · 2026-12-04`. Hover over it to see the script file name.
- **Current** - the selected file.
- **Files / Total Size / Disk Free** - for the loaded list.
- **Status** - the result of the latest action.

---

<a name="section14"></a>
## 14. Settings File
[▲ Top](#top)

Settings are saved to `WpfJpegViewer.Settings.json`, next to the script, when the app closes. If that file is missing, the older `WpfJpegViewer.Prompts.Settings.json` is read instead.

| Key | Contents |
|-----|----------|
| `Window` | Main window position, size and state |
| `DebugWindow`, `AboutWindow`, `PasteWindow`, `CaptionWindow` | Dialog positions and sizes |
| `LastFiles`, `LastSelectedFile` | File list restored at startup |
| `LastCopyFormat` | Copy Properties format |
| `Caption` | `Placement`, `ColorTheme`, `BorderEnabled`, `OverlayOpacity` |
| `LastPasteFolder` | Fallback folder for the Paste Save dialog |
| `View` | `ZoomMode` (Fit, FitWidth, FitHeight, Custom) and `Zoom` (custom zoom level) |

To reset everything, close the app, delete `WpfJpegViewer.Settings.json` and start again.

---

<a name="section15"></a>
## 15. About Dialog and Splash Screen
[▲ Top](#top)

At startup the About dialog appears as a splash screen and closes after 5 seconds. The **About** button opens it at any time.

The dialog shows:

- The app description, supported formats and the PowerShell version.
- A toggle for technical references and display notes.
- Links to the JPEG specification, the EXIF specification and the Windows Imaging Component documentation.

When it is opened from the About button, an **Append Test URL** button adds a test URL to the current comment. The **Debug** button is disabled (under construction).

---

*WpfJpegViewer - PowerShell 5.1 WPF - Help updated December 4, 2026*
