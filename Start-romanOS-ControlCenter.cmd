@echo off
setlocal EnableExtensions
REM ======================================================================
REM  romanOS v4.0 - Official Win32 Direct GUI Launcher (-STA + Hidden)
REM  Encoding: Strict UTF-8 No-BOM / ASCII with CRLF (Rule 4)
REM  Synchronous UAC handoff prevents Win11 WindowsTerminal AppX rundown
REM  from killing powershell.exe before aisvc spawns elevated GUI.
REM ======================================================================

set "ROOT=%~dp0"
set "TARGET_PS1="

if exist "%ROOT%scripts\App\ControlCenter.ps1" set "TARGET_PS1=%ROOT%scripts\App\ControlCenter.ps1"
if not defined TARGET_PS1 if exist "%ROOT%App\ControlCenter.ps1" set "TARGET_PS1=%ROOT%App\ControlCenter.ps1"
if not defined TARGET_PS1 if exist "%ROOT%ControlCenter.ps1" set "TARGET_PS1=%ROOT%ControlCenter.ps1"
if not defined TARGET_PS1 if exist "%WINDIR%\Setup\Scripts\App\ControlCenter.ps1" set "TARGET_PS1=%WINDIR%\Setup\Scripts\App\ControlCenter.ps1"
if not defined TARGET_PS1 if exist "C:\Windows\Setup\Scripts\App\ControlCenter.ps1" set "TARGET_PS1=C:\Windows\Setup\Scripts\App\ControlCenter.ps1"

if defined TARGET_PS1 goto :TargetReady
echo [ERROR] Control Center script not found.
if "%ROMANOS_DEV_TEST%"=="1" exit /b 1
pause
exit /b 1

:TargetReady
if not "%ROMANOS_DEV_TEST%"=="1" goto :CheckArgs
echo [DEV-TEST] Target validated: "%TARGET_PS1%" -STA -WindowStyle Hidden
exit /b 0

:CheckArgs
if /I "%~1"=="-SkipElevation" goto :LaunchDirect
if /I "%~1"=="-WhatIf" goto :LaunchDirect
net session >nul 2>&1
if %errorlevel% equ 0 goto :LaunchDirect

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -Command "Start-Process -FilePath \"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe\" -ArgumentList \"-WindowStyle Hidden -STA -NoProfile -ExecutionPolicy Bypass -File `\"%TARGET_PS1%`\"\" -WindowStyle Hidden -Verb RunAs"
exit /b 0

:LaunchDirect
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -STA -NoProfile -ExecutionPolicy Bypass -File "%TARGET_PS1%" %*
exit /b 0
