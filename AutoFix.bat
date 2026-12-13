@echo off
setlocal
rem Auto-Fixer launcher. Asks for administrator rights once, then opens the
rem menu with the Windows PowerShell 5.1 built into Windows 10 and 11.
rem Nothing to install. -ExecutionPolicy Bypass applies to this one run only.

set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"

rem Read the options first. -Plain and NO_COLOR must reach the menu after the
rem administrator prompt too, which starts a new window without them (gate 10).
set "AF_ELEVATED="
set "AF_PLAIN="
:args
if "%~1"=="" goto argsdone
if /i "%~1"=="--elevated" set "AF_ELEVATED=1"
if /i "%~1"=="--no-color" set "NO_COLOR=1"
if /i "%~1"=="-Plain" set "AF_PLAIN=1"
if /i "%~1"=="/Plain" set "AF_PLAIN=1"
shift
goto args
:argsdone

rem fltmc only succeeds for an administrator. --elevated stops a second request.
"%SystemRoot%\System32\fltmc.exe" >nul 2>&1
if not errorlevel 1 goto run
if defined AF_ELEVATED goto noadmin

echo.
echo   Auto-Fixer asks for administrator rights to read crash dumps, the CBS and
echo   DISM logs and the device install log. The scan only reads logs and changes
echo   nothing. Windows will ask you once.
rem Wait for a key so this text can be read before the Windows prompt covers it.
if not defined AUTOFIX_CI (
    echo.
    echo   Press any key to continue. Windows will then ask for administrator rights.
    pause >nul
)
set "AF_SELF=%~f0"
set "AF_PASS=--elevated"
if defined AF_PLAIN set "AF_PASS=%AF_PASS% -Plain"
if defined NO_COLOR set "AF_PASS=%AF_PASS% --no-color"
"%PS%" -NoProfile -Command "try { Start-Process -FilePath $env:AF_SELF -ArgumentList $env:AF_PASS -Verb RunAs -ErrorAction Stop; exit 0 } catch { exit 1 }"
if not errorlevel 1 exit /b 0

:noadmin
echo.
echo   Continuing without administrator rights. Crash dumps, the CBS and DISM logs
echo   and the device install log will be skipped.
if not defined AUTOFIX_CI (
    echo   Press any key to continue.
    pause >nul
)

:run
rem CI runs one scan without the menu or the report window.
set "ARGS=-Open"
if defined AUTOFIX_CI set "ARGS=-NoMenu"
if defined AF_PLAIN set "ARGS=%ARGS% -Plain"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start-AutoFixer.ps1" %ARGS%
set "RC=%ERRORLEVEL%"
rem The menu keeps the window open; pause only so an error stays readable.
if not defined AUTOFIX_CI if not "%RC%"=="0" (
    echo.
    echo   Auto-Fixer stopped with exit code %RC%.
    pause
)
exit /b %RC%
