

Viewers\WpfJpegViewer.Prompts.md




2:05 PM 8/16/2026

create a PowerShell 5.1 WPF jpeg file view that can handle .jpg and .jpeg image files. there should be a command line mode that can view one file - then iterate to next / previous file. That commmand line can be invoked with -CommandLine with -ImageFile as image parameter.
The viewwer should should current files on left, and allow drag and drop from Windows File Explorer. The Viewer should appear on right with default fit to pane.  There should be a vertical splitter.  The viewer should have Fit, Fit Width and Fit Heigh buttons as well as zoon in and out. Mouse wheel should zoon in and out.
All properties of the JPEG file should appear in a grid below.  The actual comment should be in a text box.  Any URLs in the commments should be appended to the properties grid and be clickable.
The viewer should have Previous and Next chevrons that show when mouse hovers - and iterates through all files in left files view.
The status bar should show number of files loaded, total size, current path, disk space free.

729 lines initial



3:00 PM 8/16/2026 Jpeg Viewer.

to right of JPEG Properites should be a Copy button. Copy with Combobox: Text, PSObject format, CSV, TSV Tab separated.
All screen controls should have screen tips.
The Chevrons look like some foreign character. use animated icons that pulsate.
The JPEG Comment at bottom should have Copy button and screen tip copy as text to clipboard.
there be a WpfJpegViewer.Prompts.Settings.json created or updated that has window position and size and other settings, including last files loaded.
When image first loaded - there should be a Fit operation that makes it visible.
Allow mouse left button click to move image as well.

1046 lines....


3:32 PM 8/16/2026
add a tiny Reset View button next (reset zoom to fit + scroll offsets to top-left) for quick recovery after heavy panning/zooming.

to right of Add Folder - add a Clear button with screen tip - clear files. The Fit (defualt) view should always show top edge of image and/or left edge of image.  Fit Width should show top edge abutting top of viewing areas. Fit height should do the same.
There should be a colorful JPEG logo splash screen for few seconds and a clickable link(s) to JPEG spec, comment spec and maybe Windows implementations.
The app should have an about buttom lower left that shows same splash screen. The About page should have a button - Append temporary test JPEG URL to Comment and update the Properties list.
In properties, after File name row - there should be at least one URL property and indicate None if no URLs.

3:50 PM 8/16/2026
the splash screen should stay at least 5 seconds unless mouse button clicked within.
The File list should have a new narrow column that has a yellow dog-eared document icon -only if there is a JPEG comment.  that same icon should appear to left of JPEG Comment at bottom.
The URL rows should be highlighted light blue.
The image still appears off screen. the top edge of image should always abut the top edge of the image viewing area (upon loading)




the top edge of image should always show when file clicked.
The About Folder locks up the app. 
The Prev Next should be a new control group that aligns with the image viewer (same width.  Then create another control group for 3 buttons: Add Files, Add Folder and Clear.


If the image still appears shifted for a specific file, send me that file’s dimensions/orientation metadata case and I’ll add an EXIF orientation normalization pass during load.


?? does Github strip JPEG comments?
