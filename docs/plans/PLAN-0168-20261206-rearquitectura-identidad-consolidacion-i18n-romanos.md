# PLAN-0168 — Re-Arquitectura Integral, Consolidación 1-Clic, Identidad `romanOS` v4.0 y Capa Bilingüe (`EN` / `ES`)

- **ID:** `PLAN-0168`
- **Fecha:** `2026-12-06`
- **Estado:** `COMPLETADO` *(Ejecutado en 8 fases verificadas sobre `refactor/romanos-v4-architecture` y fusionado a `main` con 100% PASS en PS 5.1)*
- **Rama Base:** `main` (`204d8ae`) → Ejecución aislada en rama `refactor/romanos-v4-architecture`
- **Gobernanza:** `.agents/AGENTS.md` (Reglas 0–22) · `CONSTRAINTS.md` (L1–L4) · Skills `architecture-consolidation` y `ecosystem-sync`

---

## 1. Diagnóstico Cuantitativo (100% del Inventario Auditado)

| Métrica Medida en Vivo | Estado Actual (v3.x) | Objetivo (`romanOS` v4.0) | Impacto |
| :--- | :---: | :---: | :---: |
| **Scripts `.ps1` totales (fuera de `tools/` / `.agents/`)** | **`90`** (`57,684` líneas) | **`36`** *(+ `1` shim `Lanzar-romanOS.ps1`)* | **`-60%` menos dispersión** |
| **Archivos `.cmd` (fuera de `tools/`)** | **`63`** (`5` raíz + `58` internos) | **`3`** | **`-95%` menos wrappers basura** |
| **Total de archivos ejecutables** | **`153`** | **`39`** *(+ `1` shim = `40` en disco)* | **`-74%` reducción estructural** |
| **Carpetas bajo `scripts/`** | `8` carpetas solapadas | **`5`** (`Core`, `App`, `Modules`, `Builder`, `Testing`) + `locales/` + `presets/` | Estructura canónica clara |
| **Nomenclatura canónica inglesa** | `58 / 90` (`64.4%` `Verb-Noun`) | **`100%`** (`Verb-Noun` en `Modules`/`Builder`/`Testing` + `RomanOS.<Motor>` en `Core/` + `App/`) | Identidad unificada `romanOS` |
| **Idioma de código vs. UI** | Mezcla ES/EN (`23,766` bytes no-ASCII; `40%` falla AST sin BOM) | **Código 100% Inglés ASCII** + **`locales/en-US.json` & `es-ES.json`** | `0` tildes en `.ps1` + GUI bilingüe real |

---

## 2. Arquitectura Objetivo (`romanOS` v4.0 Clean Domain)

```text
OptimizedISO/
├── romanOS.ps1                         # Bootstrapper universal Web 1-Liner (ASCII No-BOM)
├── Lanzar-romanOS.ps1                  # Shim retrocompatible de 5 lineas -> romanOS.ps1 (0 errores 404)
├── Start-romanOS-ControlCenter.cmd     # Lanzador 1-clic GUI Live OS (-STA + UAC)
├── Start-romanOS-Studio.cmd            # Lanzador 1-clic Fabrica de ISOs (-STA + UAC)
├── locales/                            # Capa i18n desacoplada (UTF-8 JSON, auto $PSUICulture + selector EN/ES)
│   ├── en-US.json
│   └── es-ES.json
├── presets/                            # Presets JSON centralizados (fuera de la raiz)
│   ├── Gaming.json
│   ├── Workstation.json
│   └── Studio.json
└── scripts/
    ├── Core/                           # 6 Motores internos SSOT (sin sondas de diagnostico mezcladas)
    │   ├── RomanOS.Policy.ps1          # ex Policy-Engine.ps1
    │   ├── RomanOS.Hardware.ps1        # ex Hardware-Engine.ps1 + Get-HostTelemetry.ps1
    │   ├── RomanOS.Locale.ps1          # [NUEVO] Cargador bilingue EN/ES (Get-RomanOSText)
    │   ├── RomanOS.UI.ps1              # ex UI-Engine.ps1
    │   ├── RomanOS.WimLib.ps1          # ex WimLib-Helper.ps1
    │   └── RomanOS.Sysinternals.ps1    # ex Sysinternals-Helper.ps1
    ├── App/                            # 2 Interfaces WPF bilingues (EN/ES en vivo)
    │   ├── ControlCenter.ps1           # ex romanOS-ControlCenter.ps1
    │   └── Studio.ps1                  # ex romanOS-Studio.ps1
    ├── Modules/                        # 11 Modulos cohesivos de accion 1-clic (absorben 36 scripts + 6 sondas Core)
    │   ├── Invoke-RomanOSOptimize.ps1      # Debloat + SSOT + Browsers + Startup + GamingApps + ContextMenus
    │   ├── Invoke-RomanOSGameMode.ps1      # GameMode + CPU Silicon + RAM Trim + PCIe MSI-X IRQ + Restore
    │   ├── Invoke-RomanOSAudit.ps1         # SystemAudit + PostInstall + Footprint + Drift + Storage/Kernel/Registry
    │   ├── Invoke-RomanOSMaintenance.ps1   # Maintenance + WinSxS + Shaders + TRIM + PurgePendingWU
    │   ├── Invoke-RomanOSSecurity.ps1      # SecurityHardening + AntiCheatCompatibility
    │   ├── Invoke-RomanOSNetwork.ps1       # NetworkOptimizer + NetworkOffloadsAndRSS
    │   ├── Invoke-RomanOSTelemetry.ps1     # TraceLatency + MonitorThermalEnergy
    │   ├── Set-RomanOSFeature.ps1          # Desktop-Helpers + 8 Toggles + FeatureUpdateDeferral
    │   ├── Invoke-RomanOSDrivers.ps1       # Backup + DownloadCritical + CleanDriverStore (+ Drivers-Manifest.json)
    │   ├── Invoke-RomanOSSnapshot.ps1      # Manage-SystemSnapshots
    │   └── Invoke-RomanOSWorkspace.ps1     # DeployAppProfiles + DesplegarSetupHost + LiveSandbox + ProfileMigration
    ├── Builder/                        # 6 Scripts limpios de Fabrica de ISOs (sin -v2 ni espanol)
    │   ├── New-RomanOSImage.ps1        # ex New-OptimizedWindowsISO-v2.ps1 (copia de carpetas limpia)
    │   ├── Optimize-RomanOSWim.ps1     # ex Optimize-OfflineWim.ps1 + Limpiar-ResiduosWinISO.ps1
    │   ├── Get-RomanOSWindowsISO.ps1   # ex Get-OfficialWindowsISO.ps1
    │   ├── Get-RomanOSUpdates.ps1      # ex Get-WindowsUpdates.ps1
    │   ├── Get-RomanOSRuntimes.ps1     # ex Get-EssentialRuntimes.ps1
    │   └── New-RomanOSPackage.ps1      # ex Build-ProductionPackage.ps1
    └── Testing/                        # 10 Scripts consolidados: 8 suites + 2 Hyper-V (absorben 29 scripts + 15 .cmd)
        ├── Invoke-RomanOSHarness.ps1   # + Invoke-TestSuite + Assert-PhysicalArtifacts + Test-SupplyChainIntegrity
        ├── Test-PreFlightEnvironment.ps1
        ├── Test-FunctionalContracts.ps1
        ├── Test-ImageBuilder.ps1       # OptimizedISO-v2 + UnattendXml + OfflineWim + MSMG + WinUtil
        ├── Test-HardwareMocks.ps1      # HardwareEngine + TopologyMocks + CpuSiliconMocks + HostTelemetry
        ├── Test-SecurityContracts.ps1  # SecurityAndAntiCheat + StorageAndNetwork + KernelLatency
        ├── Test-ModuleContracts.ps1    # 8 suites unitarias de modulos unificadas
        ├── Test-GuiContracts.ps1       # GuiIntegrity + EcosystemAudit
        └── HyperV/
            ├── New-RomanOSTestVM.ps1   # + New-RomanOSTestVM.cmd (UAC)
            └── Watch-RomanOSTestVM.ps1
```

---

## 3. Matriz Completa de Disposición (90 / 90 `.ps1` Contabilizados)

| Acción | Cantidad | Detalle |
| :--- | :---: | :--- |
| **`[VITAL / RENOMBRAR]`** | `17` | `Lanzar-romanOS.ps1` → `romanOS.ps1`, `Policy-Engine`, `UI-Engine`, `WimLib-Helper`, `Sysinternals-Helper`, `ControlCenter`, `Studio`, `Manage-SystemSnapshots`, `New-OptimizedWindowsISO-v2`, `Get-OfficialWindowsISO`, `Get-WindowsUpdates`, `Get-EssentialRuntimes`, `Build-ProductionPackage`, `Test-PreFlightEnvironment`, `Test-FunctionalContracts`, `New-TestVM-HyperV`, `Watch-TestVMDeployment`. |
| **`[CONSOLIDAR / FUSIONAR]`** | `71` | `Hardware-Engine` + `Get-HostTelemetry` (2); `7` sondas `Core/Test-*.ps1` integradas en módulos/harness (7); `5` optimización estática en `Invoke-RomanOSOptimize` (5); `4` gaming/silicio/RAM/IRQ en `Invoke-RomanOSGameMode` (4); `4` auditorías en `Invoke-RomanOSAudit` (4); `2` mantenimiento/WU en `Invoke-RomanOSMaintenance` (2); `1` seguridad + `1` red + `2` telemetría (4); `9` Desktop-Helpers/Toggles en `Set-RomanOSFeature` (9); `3` Drivers en `Invoke-RomanOSDrivers` (3); `4` Workspace/Apps/Sandbox/Migración en `Invoke-RomanOSWorkspace` (4); `2` WIM/Limpieza en `Optimize-RomanOSWim` (2); `25` suites de `Testing/` en `6` suites consolidadas (25). |
| **`[MOVER A DEV]`** | `1` | `scripts/Host-Tools/Setup-AntigravityWindows.ps1` → `.agents/scripts/Initialize-DevEnvironment.ps1` *(herramienta de desarrollo, sale de producción e ISO)*. |
| **`[PURGAR]`** | `1` | `scripts/Host-Tools/Test-CodeQuality.ps1` *(100% huérfano, 0 referencias, superado por `Invoke-RomanOSHarness.ps1`)*. |
| **Total Contabilizado** | **`90`** | **100% del inventario de `.ps1` verificado por AST (`scratch/full_inventory_audit.json`).** |

*(Adicionalmente: de los `63` archivos `.cmd` fuera de `tools/`, `60` wrappers redundantes se eliminan manteniendo `Start-romanOS-ControlCenter.cmd`, `Start-romanOS-Studio.cmd` y `scripts/Testing/HyperV/New-RomanOSTestVM.cmd`).*

---

## 4. Plan de Ejecución Seguro en 8 Fases (`Fase 0`–`Fase 7`, Stop-the-Line / Cero Pérdida de Contexto)

Cada fase se ejecuta en un lote acotado dentro de la rama `refactor/romanos-v4-architecture`, cerrando obligatoriamente con:
1. Validación `ExitCode = 0` en Windows PowerShell 5.1 (`Invoke-RomanOSHarness.ps1` + contratos).
2. Commit atómico verificado por `git diff`.
3. Checkpoint actualizado en `PLAN-0168`, `MEMORY.md` y grafo MCP `romanos-core_memory`.
Si cualquier fase falla un contrato o presenta un bloqueo real, **se detiene inmediatamente y se reporta al usuario**.

1. **Fase 0 — Aislamiento en Rama de Seguridad:** crear rama `refactor/romanos-v4-architecture` desde `main` (`204d8ae`).
2. **Fase 1 — Infraestructura `locales/` (EN/ES) y Motores `scripts/Core/RomanOS.*.ps1`:** crear `RomanOS.Locale.ps1`, `locales/en-US.json`, `locales/es-ES.json`, unificar `RomanOS.Hardware.ps1` y renombrar `Core/` manteniendo shims temporales de compatibilidad controlada.
3. **Fase 2 — Limpieza de `.cmd` Redundantes, `presets/` y Purga de Huérfanos:** retirar `Test-CodeQuality.ps1`, mover `Setup-AntigravityWindows.ps1` a `.agents/scripts/Initialize-DevEnvironment.ps1`, mover `Preset_*.json` a `presets/`, y eliminar los `.cmd` internos sin uso.
4. **Fase 3 — Consolidación Lote A (`Modules/`):** crear `Invoke-RomanOSGameMode.ps1`, `Invoke-RomanOSOptimize.ps1` y `Set-RomanOSFeature.ps1` (absorbiendo `18` scripts operativos + `1` sonda `Core/`).
5. **Fase 4 — Consolidación Lote B (`Modules/`):** crear `Invoke-RomanOSAudit.ps1`, `Invoke-RomanOSMaintenance.ps1`, `Invoke-RomanOSSecurity.ps1`, `Invoke-RomanOSNetwork.ps1`, `Invoke-RomanOSTelemetry.ps1`, `Invoke-RomanOSDrivers.ps1`, `Invoke-RomanOSSnapshot.ps1` y `Invoke-RomanOSWorkspace.ps1` (absorbiendo `18` scripts operativos + `5` sondas `Core/`).
6. **Fase 5 — `Builder/` Limpio y Entrada Raíz `romanOS.ps1`:** migrar los `6` scripts de `Builder/`, simplificar el motor de copia `$OEM$`/`WIM` a copia por carpetas (`Core/`, `Modules/`, `App/`, `locales/`), crear `romanOS.ps1` + shim `Lanzar-romanOS.ps1` y los `2` `.cmd` raíz.
7. **Fase 6 — GUIs Bilingües (`App/ControlCenter.ps1` y `App/Studio.ps1`):** activar selector `EN / ES` en vivo respaldado por `locales/*.json` y despacho limpio a los `11` módulos y `6` builders.
8. **Fase 7 — `Testing/` Consolidado (`10` scripts), Certificación Integral `100% PASS`, Documentación y Merge Final:** consolidar `Testing/`, retirar shims temporales de Fase 1, certificar en frío PS 5.1 (`Test-PreFlightEnvironment`, `Invoke-RomanOSHarness`, `Test-FunctionalContracts`, `Test-ImageBuilder`), actualizar `README.md` + `README.es.md` + `docs/USAGE.md`, marcar `PLAN-0168` `COMPLETADO` y fusionar a `main`.

---

## 5. Certificación Empírica Final (Cold Windows PowerShell 5.1)

- **Inventario Final Verificado en Disco:** `37` `.ps1` (`36` principales + `1` shim `Lanzar-romanOS.ps1` de 5 líneas) + `3` `.cmd` = **`40` ejecutables totales** (reducción exacta del **`-74%`** desde `153`).
- **Taxonomía Canónica:** `scripts/{App (2), Builder (6), Core (6), Modules (11), Testing (10 + 1 .cmd)}` + `locales/{en-US.json, es-ES.json}` + `presets/{Gaming, Workstation, Studio, Drivers-Manifest}.json`.
- **Calidad de Código:** `11/11` módulos canónicos con `UTF-8 BOM`, **`0` bytes no-ASCII**, `0` errores AST, `0` bloques `catch {}` vacíos (verificado por AST `CatchClauseAst`), `0` rutas hardcodeadas `C:\OptimizedISO`.
- **GUIs Bilingües (`-STA` WPF):** `scripts/App/ControlCenter.ps1` y `scripts/App/Studio.ps1` instanciadas en vivo mediante `[Windows.Markup.XamlReader]::Load` con selector `cmbLanguageSelector` (`EN ↔ ES`) y paridad `100%` en `locales/*.json`.
- **Resultado del Arnés Integral:** `Test-PreFlightEnvironment.ps1` (**`100% PASS — 0 incidencias`**) + `Invoke-RomanOSHarness.ps1` (**`14/14 PASS — 100%`** en 30s cubriendo Tiers 1–5 y las 8 suites consolidadas).
