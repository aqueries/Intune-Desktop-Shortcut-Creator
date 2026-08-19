@echo off
setlocal

rem Launcher for the Shortcut Creator GUI.
rem   start.cmd          launch normally (no console window behind the GUI)
rem   start.cmd debug    keep the console open so PowerShell errors stay readable

rem Work from this file's own folder, so double-clicking it works no matter what
rem the current directory happens to be.
cd /d "%~dp0"

set "SCRIPT=%~dp0ShortCut_CreatorV3_3.ps1"
if exist "%SCRIPT%" goto :run

rem Fall back to whatever ShortCut_Creator*.ps1 is alongside this file, so
rem renaming the script for a new version does not break the launcher.
set "SCRIPT="
set /a COUNT=0
for %%F in ("%~dp0ShortCut_Creator*.ps1") do (
    set /a COUNT+=1
    set "SCRIPT=%%~fF"
)

if %COUNT% EQU 0 (
    echo.
    echo   Could not find a ShortCut_Creator*.ps1 script next to this file.
    echo   Looked in: %~dp0
    echo.
    pause
    exit /b 1
)

if %COUNT% GTR 1 (
    echo.
    echo   Found more than one ShortCut_Creator*.ps1 script here:
    for %%F in ("%~dp0ShortCut_Creator*.ps1") do echo       %%~nxF
    echo.
    echo   Keep only the one you want to run, or set SCRIPT in this file.
    echo.
    pause
    exit /b 1
)

:run
if /i not "%~1"=="debug" goto :normal

rem Debug: run in the foreground and report the exit code.
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%SCRIPT%"
echo.
echo   Script exited with code %ERRORLEVEL%.
pause
exit /b %ERRORLEVEL%

:normal
rem Detach so cmd closes immediately and no console sits behind the GUI.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%SCRIPT%"
exit /b 0
