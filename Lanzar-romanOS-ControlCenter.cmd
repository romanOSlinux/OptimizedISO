@echo off
setlocal
:: =====================================================================
:: romanOS Control Center - Lanzador Oficial Win32 (STA Directo)
:: Regla 4: Estrictamente UTF-8 No-BOM / ANSI para cmd.exe
:: Compatible con entorno de desarrollo, C:\Windows\Setup\Scripts y Desktop
:: =====================================================================

set "ROOT=%~dp0"
set "PS1="

if exist "%ROOT%scripts\GUI\romanOS-ControlCenter.ps1" (
    set "PS1=%ROOT%scripts\GUI\romanOS-ControlCenter.ps1"
) else if exist "%ROOT%GUI\romanOS-ControlCenter.ps1" (
    set "PS1=%ROOT%GUI\romanOS-ControlCenter.ps1"
) else if exist "%ROOT%romanOS-ControlCenter.ps1" (
    set "PS1=%ROOT%romanOS-ControlCenter.ps1"
) else if exist "%WINDIR%\Setup\Scripts\GUI\romanOS-ControlCenter.ps1" (
    set "PS1=%WINDIR%\Setup\Scripts\GUI\romanOS-ControlCenter.ps1"
) else if exist "%WINDIR%\Setup\Scripts\romanOS-ControlCenter.ps1" (
    set "PS1=%WINDIR%\Setup\Scripts\romanOS-ControlCenter.ps1"
) else if exist "C:\Windows\Setup\Scripts\GUI\romanOS-ControlCenter.ps1" (
    set "PS1=C:\Windows\Setup\Scripts\GUI\romanOS-ControlCenter.ps1"
) else if exist "C:\Windows\Setup\Scripts\romanOS-ControlCenter.ps1" (
    set "PS1=C:\Windows\Setup\Scripts\romanOS-ControlCenter.ps1"
)

if defined PS1 (
    start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -STA -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
    exit /b 0
)

echo [ERROR] No se pudo encontrar romanOS-ControlCenter.ps1.
pause
exit /b 1
