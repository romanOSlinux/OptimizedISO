@echo off
setlocal EnableExtensions
title romanOS Control Center

REM ======================================================================
REM  romanOS v4.0 - 1-Click Control Center Launcher (-STA + UAC)
REM  Encoding: Strict UTF-8 No-BOM / ASCII (Rule 4)
REM ======================================================================

if "%ROMANOS_DEV_TEST%"=="1" goto :RunApp
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [romanOS] Requesting Administrator privileges [UAC]...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process '%~f0' -Verb RunAs"
    exit /b
)

:RunApp
cd /d "%~dp0"
set "TARGET_PS1=%~dp0scripts\App\ControlCenter.ps1"
if not exist "%TARGET_PS1%" set "TARGET_PS1=%~dp0App\ControlCenter.ps1"
if not exist "%TARGET_PS1%" set "TARGET_PS1=%WINDIR%\Setup\Scripts\App\ControlCenter.ps1"

if not exist "%TARGET_PS1%" (
    echo [ERROR] Control Center script not found: "%TARGET_PS1%"
    if "%ROMANOS_DEV_TEST%"=="1" exit /b 1
    pause
    exit /b 1
)

if "%ROMANOS_DEV_TEST%"=="1" (
    echo [DEV-TEST] Target validated: "%TARGET_PS1%"
    exit /b 0
)

powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%TARGET_PS1%" %*
exit /b %errorlevel%
