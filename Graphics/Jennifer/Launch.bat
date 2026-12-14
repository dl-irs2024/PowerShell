@echo off
REM Jennifer's Funbench launcher (Windows PowerShell 5.1 or PowerShell 7.x)

setlocal
set "SCRIPT=%~dp0Jennifers.Funbench.ps1"

echo.
echo ====================================
echo   Jennifer's Funbench (WPF)
echo ====================================
echo.
echo Select engine:
echo [1] Windows PowerShell 5.1
echo [2] PowerShell 7.x (pwsh)
echo [3] Saved setting (Engine in Funbench.settings.json)
echo [4] Self-test both engines (no UI left open)
echo [5] Exit
echo.

set /p choice="Enter your choice (1-5): "

if "%choice%"=="1" (
    powershell -NoProfile -STA -ExecutionPolicy Bypass -File "%SCRIPT%" -Engine Desktop
) else if "%choice%"=="2" (
    where pwsh >nul 2>nul
    if errorlevel 1 (
        echo PowerShell 7 ^(pwsh^) was not found on PATH.
        pause
        exit /b 1
    )
    pwsh -NoProfile -STA -ExecutionPolicy Bypass -File "%SCRIPT%" -Engine Core
) else if "%choice%"=="3" (
    powershell -NoProfile -STA -ExecutionPolicy Bypass -File "%SCRIPT%"
) else if "%choice%"=="4" (
    echo --- Windows PowerShell 5.1 ---
    powershell -NoProfile -STA -ExecutionPolicy Bypass -File "%SCRIPT%" -Engine Desktop -SelfTest
    echo --- PowerShell 7.x ---
    where pwsh >nul 2>nul && pwsh -NoProfile -STA -ExecutionPolicy Bypass -File "%SCRIPT%" -Engine Core -SelfTest
    pause
) else if "%choice%"=="5" (
    exit /b 0
) else (
    echo Invalid choice.
    pause
    exit /b 1
)
