# PLAN-0166: Limpieza Estructural, Decomisionamiento de Legacy y Ordenamiento del Repositorio

- **Fecha:** 2026-11-10
- **Estado:** COMPLETADO
- **Fase:** BUILD → VERIFY → SHIP
- **Skills Activas:** `architecture-consolidation`, `ecosystem-sync`, `powershell-windows`, `code-review`
- **Certificación Empírica:** `Test-OptimizedISO-v2.ps1` (`668/668 PASS`, `ExitCode = 0`), `Test-FunctionalContracts.ps1` (`116/116 PASS`, `ExitCode = 0`), `Invoke-RomanOSHarness.ps1` (`14/14 PASS`, `ExitCode = 0`), y 5 suites unitarias (`5/5 PASS`).

---

## 1. Objetivo Técnico
Ejecutar la limpieza estructural integral del repositorio `OptimizedISO` en **6 bloques coordinados**, erradicando artefactos no versionados en disco, reportes HTML obsoletos en la raíz, lanzadores `.cmd`/`.cs`/`.exe` duplicados o inalcanzables, el menú CLI legado de las Eras 1-2 (`romanOS-Toolkit.ps1` / `.cmd`), corrigiendo las 3 rutas rotas (`404`) del bootstrapper web `Lanzar-romanOS.ps1` y consolidando la documentación en `docs/`.

---

## 2. Bloques de Ejecución

### Bloque 1: Basura Local No Versionada en Disco
- Eliminar `ShowOS Tools - dprojects/` (competencia externa desempaquetada).
- Eliminar binarios compilados sueltos: `Lanzar-romanOS-ControlCenter.exe`, `Lanzar-romanOS-Studio.exe` y `dist/`.
- Purgar `Log/*` históricos conservando únicamente los logs de la sesión activa (`20261109` / `20261110`).
- Purgar `scratch/*` conservando únicamente `parse_showos_registry.py` (abierto en el editor), `cc_live_baseline.json` y `Capture-LiveState.ps1`.

### Bloque 2: Reportes `.html` en la Raíz del Proyecto
- Eliminar con `git rm` los 6 reportes `.html` estáticos sin consumidores (`AUDITORIA_INTEGRAL_PRODUCCION_UNIVERSAL_2026.html`, `AUDITORIA_LATENCIA_KERNEL_2026.html`, `AUDITORIA_RENDIMIENTO_GLOBAL_2026.html`, `AUDITORIA_SEGURIDAD_ANTICHEAT_2026.html`, `AUDITORIA_TECNICA_EXHAUSTIVA_2026.html`, `Reporte-Auditoria-Y-Roadmap-Produccion.html`).
- Reubicar con `git mv` los 2 reportes activos hacia `docs/auditorias/` (`Auditoria-Ecosistema.html`, `Auditoria-GUIs-romanOS.html`) y sincronizar `Invoke-EcosystemAudit.ps1`, `Test-FunctionalContracts.ps1` y `Test-GuiIntegrityAndFunctionality.ps1`.

### Bloque 3: Racionalización de Lanzadores y Decomisionamiento C# JIT
- Eliminar lanzadores `.cmd` huérfanos en `scripts/` (`Activar-Modo-Juego.cmd`, `Restaurar-Modo-Normal.cmd`, `Auditar-Optimizacion-PC.cmd`) y el duplicado `scripts/GUI/Lanzar-romanOS-ControlCenter.cmd`.
- Eliminar compiladores C# JIT obsoletos (`scripts/GUI/romanOS-ControlCenter-Launcher.cs`, `scripts/GUI/romanOS-Studio-Launcher.cs`) y su auditoría aislada `docs/AUDITORIA_TECNICA_LANZADOR_CONTROLCENTER.md`.
- Simplificar `Lanzar-romanOS-ControlCenter.cmd` (raíz) y `Lanzar-romanOS.cmd` (raíz) eliminando ramas inalcanzables a `.exe` y compilación JIT `csc.exe`.
- Actualizar `New-OptimizedWindowsISO-v2.ps1` y `Test-OptimizedISO-v2.ps1`.

### Bloque 4: Decomisionamiento del CLI Legado (`romanOS-Toolkit`)
- Eliminar `Lanzar-romanOS-Toolkit.cmd`, `scripts/Modules/romanOS-Toolkit.cmd` y `scripts/Modules/romanOS-Toolkit.ps1`.
- Redirigir `New-OptimizedWindowsISO-v2.ps1` y las 7 suites de `scripts/Testing/` (`Test-FunctionalContracts.ps1`, `Test-OptimizedISO-v2.ps1`, `Test-InterruptAffinity.ps1`, `Test-LiveSandbox.ps1`, `Test-MSMGIntegration.ps1`, `Test-StartupEcosystem.ps1`, `Test-WatchdogServiceDrift.ps1`) hacia `romanOS-ControlCenter.ps1` y `Lanzar-romanOS.ps1`.

### Bloque 5: Reparación de Rutas Rotas (`404`) en `Lanzar-romanOS.ps1` y `README.md`
- En `Lanzar-romanOS.ps1`: crear subdirectorio `$tempDir\Host-Tools`, apuntar `Purge-PendingWindowsUpdate.ps1` a `Host-Tools`, y apuntar `Test-StorageStackBypassIO.ps1` y `Test-NetworkOffloadsAndRSS.ps1` a `Core`. Preservar codificación `ASCII / UTF-8 sin BOM` estricta (Regla 4).
- En `README.md`: corregir ruta de `Optimize-InterruptAffinity.ps1` a `scripts/Modules/`.

### Bloque 6: Consolidación de Documentación (`docs/`)
- Actualizar `docs/USAGE.md` al flujo actual (`Lanzar-romanOS.ps1`, `romanOS-ControlCenter.ps1`, `romanOS-Studio.ps1`).
- Eliminar con `git rm` los 7 manuales redundantes/obsoletos en `docs/` (`MANUAL_DE_USO.md`, `GUIA_DE_EJECUCION_Y_COMANDOS.md`, `COMMANDS.md`, `PASOS_PUBLICACION_Y_USO.md`, `AUDITORIA_GUIA.md`, `ANTIGRAVITY_WINDOWS_BOOTSTRAP.md`, `WINDOWS_ENVIRONMENT_SETUP.md`).

