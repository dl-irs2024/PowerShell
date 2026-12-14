## User

how to run .cmd file

## Assistant

You can start [Launch.cmd](C:/Davis/vibe/Graphics/Jennifer/Launch.cmd) in any of these ways. It just hands off to [Launch.bat](C:/Davis/vibe/Graphics/Jennifer/Launch.bat), which shows the menu.

**1. Double-click it.** In File Explorer, open `C:\Davis\vibe\Graphics\Jennifer` and double-click `Launch.cmd`. A console window opens with the menu.

**2. From PowerShell (including the VS Code terminal).** PowerShell won't run a file from the current folder unless you put `.\` in front of the name:
```powershell
cd C:\Davis\vibe\Graphics\Jennifer
.\Launch.cmd
```
You can also use the full path from any folder:
```powershell
& "C:\Davis\vibe\Graphics\Jennifer\Launch.cmd"
```

**3. From Command Prompt (cmd.exe).** Here you can type just the name:
```cmd
cd /d C:\Davis\vibe\Graphics\Jennifer
Launch.cmd
```

**4. From the Run dialog.** Press Win+R, paste `C:\Davis\vibe\Graphics\Jennifer\Launch.cmd` and press Enter.

When the menu appears, type 1 for Windows PowerShell 5.1, 2 for PowerShell 7, 3 for the engine saved in your settings, 4 to run SelfTest, or 5 to exit.

To skip the menu, run the script directly from PowerShell. The script's file name contains an apostrophe, so keep the double quotes around the path:
```powershell
powershell -STA -ExecutionPolicy Bypass -File ".\Jennifer's.Funbench.ps1" -Theme Friday
```
