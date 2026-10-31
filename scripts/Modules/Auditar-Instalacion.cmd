@echo off
:: ==============================================================================
:: romanOS - Lanzador de Auditoria y Diagnostico Post-Instalacion (Shim Seguro)
:: Redirige canonicamente a PostInstall-Diagnostics.cmd (PLAN-0164)
:: ==============================================================================
call "%~dp0PostInstall-Diagnostics.cmd" %*
exit /b %errorlevel%
