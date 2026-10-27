@echo off
:: =============================================================================
:: LANZADOR MAESTRO - romanOS Studio (WPF Builder)
:: Sin ventana de consola. Resolucion automatica de rutas.
:: =============================================================================
setlocal

set "ROOT=%~dp0"
set "SCRIPT_PATH="

if exist "%ROOT%scripts\GUI\romanOS-Studio.ps1" (
    set "SCRIPT_PATH=%ROOT%scripts\GUI\romanOS-Studio.ps1"
    goto :FoundScript
)
if exist "%ROOT%romanOS-Studio.ps1" (
    set "SCRIPT_PATH=%ROOT%romanOS-Studio.ps1"
    goto :FoundScript
)
if exist "%WINDIR%\Setup\Scripts\GUI\romanOS-Studio.ps1" (
    set "SCRIPT_PATH=%WINDIR%\Setup\Scripts\GUI\romanOS-Studio.ps1"
    goto :FoundScript
)

mshta "javascript:var sh=new ActiveXObject('WScript.Shell');sh.Popup('No se encontro romanOS-Studio.ps1 en el repositorio ni en el sistema.', 0, 'romanOS Studio - Error', 16);close();"
exit /b 1

:FoundScript
:: Comprobar privilegios de Administrador antes de lanzar la GUI
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell.exe -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath '%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe' -ArgumentList '-STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File \"%SCRIPT_PATH%\"' -Verb RunAs"
    exit /b 0
)

start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%SCRIPT_PATH%"
exit /b 0
