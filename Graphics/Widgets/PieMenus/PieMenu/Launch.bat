@echo off
REM PieMenu launcher: Workbench, Demo and tests on Windows PowerShell 5.1 or PowerShell 7.x

setlocal enabledelayedexpansion
set "HERE=%~dp0"

echo.
echo ====================================
echo PieMenu (WPF pie menus for PowerShell)
echo ====================================
echo.
echo [1] Workbench - Windows PowerShell 5.1
echo [2] Workbench - PowerShell 7.x (pwsh)
echo [3] Demo      - Windows PowerShell 5.1
echo [4] Demo      - PowerShell 7.x (pwsh)
echo [5] All tests and self-tests on both engines
echo [6] Exit
echo.

set /p choice="Enter your choice (1-6): "

if "%choice%"=="1" (
    powershell -NoProfile -STA -File "%HERE%PieMenu.Workbench.ps1"
) else if "%choice%"=="2" (
    call :needpwsh || exit /b 1
    pwsh -NoProfile -STA -File "%HERE%PieMenu.Workbench.ps1"
) else if "%choice%"=="3" (
    powershell -NoProfile -STA -File "%HERE%Demo-PieMenu.ps1"
) else if "%choice%"=="4" (
    call :needpwsh || exit /b 1
    pwsh -NoProfile -STA -File "%HERE%Demo-PieMenu.ps1"
) else if "%choice%"=="5" (
    set "FAILED=0"
    call :suite powershell
    where pwsh >nul 2>nul && call :suite pwsh
    echo.
    if "!FAILED!"=="0" (echo ALL PASSED) else (echo !FAILED! RUN^(S^) FAILED)
    pause
) else if "%choice%"=="6" (
    exit /b 0
) else (
    echo Invalid choice.
    pause
    exit /b 1
)
exit /b 0

:suite
echo.
echo ---- %1 ----
%1 -NoProfile -STA -File "%HERE%Tests\Invoke-PieMenuTests.ps1" || set /a FAILED+=1
%1 -NoProfile -STA -File "%HERE%Tests\Invoke-PieMenuWpfTests.ps1" || set /a FAILED+=1
%1 -NoProfile -STA -File "%HERE%Demo-PieMenu.ps1" -SelfTest || set /a FAILED+=1
%1 -NoProfile -STA -File "%HERE%PieMenu.Workbench.ps1" -SelfTest || set /a FAILED+=1
exit /b 0

:needpwsh
where pwsh >nul 2>nul
if errorlevel 1 (
    echo PowerShell 7 ^(pwsh^) was not found on PATH.
    pause
    exit /b 1
)
exit /b 0
