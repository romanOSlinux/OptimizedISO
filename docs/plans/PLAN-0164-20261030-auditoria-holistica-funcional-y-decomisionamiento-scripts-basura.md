# PLAN-0164: Auditoría Holística de Integridad y Clasificación de Scripts Basura / Redundantes

**Fecha:** 2026-10-30  
**Estado:** COMPLETADO  
**Ámbito:** Repo-wide (174 scripts rastreados en Git)  
**Marco de Gobernanza:** `.agents/AGENTS.md` (Reglas 0 a 21) | `CONSTRAINTS.md` (L1 a L3) | Skill `architecture-consolidation`

---

## 1. Resumen Ejecutivo y Motivación

A petición del usuario, se realizó una auditoría forense exhaustiva sobre la **totalidad de los scripts del proyecto** (`scripts/Core`, `scripts/Builder`, `scripts/Modules`, `scripts/GUI`, `scripts/Desktop-Helpers`, `scripts/Drivers`, `scripts/Host-Tools`, `scripts/Testing` y raíz del repositorio).

Los objetivos fueron:
1. **Verificar Integridad y Funcionalidad Absoluta:** Garantizar que ningún script posea fallos de sintaxis en el runtime nativo de destino (**Windows PowerShell 5.1**), problemas de codificación (**UTF-8 con BOM** en `.ps1` y **No-BOM** en `.cmd`), ni excepciones ocultas (**CWE-390 / bloques catch vacíos**).
2. **Identificar Scripts Basura / Redundantes / Obsoletos:** Aplicar el principio de la Cerca de Chesterton y el protocolo de triage en 4 categorías para aislar código muerto de las Eras 1 y 2, hotfixes provisionales olvidados, y scripts CLI monolíticos superados por **romanOS Control Center (WPF)** y **Policy-Engine.ps1 (SSOT)**.

---

## 2. Métricas de Integridad Mecánica (174 Scripts Rastreados)

Se procesaron los 174 scripts controlados en Git mediante introspección estática de Árbol de Sintaxis Abstracta (AST) y lectura de cabeceras de bytes:

| Métrica de Integridad | Scripts Evaluados | Defectos Iniciales | Defectos Finales | Estado |
| :--- | :--- | :--- | :--- | :--- |
| **Codificación UTF-8 con BOM (`.ps1`)** | 97 scripts | 0 | 0 | **100% PASS** |
| **Codificación Sin BOM (`.cmd` / `.bat`)** | 77 scripts | 0 | 0 | **100% PASS** |
| **Análisis Sintáctico AST (PowerShell 5.1)** | 97 scripts | 0 | 0 | **100% PASS** |
| **Erradicación de Fallos Silenciosos (CWE-390)** | 174 scripts | 3 residuales | 0 | **100% PASS** |
| **Evaluation & Assurance Harness (`Invoke-RomanOSHarness.ps1`)** | Repo-wide (14 Tiers) | 0 fallos | 0 fallos | **14/14 PASS (100%)** |

> **Corrección CWE-390 Aplicada en Commit `9249b7f`:**
> 1. `Lanzar-romanOS.ps1:215`: Catch vacío en la descarga web diferida reemplazado por `Write-Verbose` estructurado.
> 2. `scripts/Testing/Test-AppProfilesManager.ps1:108`: Catch con comentario ficticio `# Fail visible` reemplazado por `Write-Warning` visible.
> 3. `scripts/Testing/Watch-TestVMDeployment.ps1:171`: Catch vacío de sincronización de integración Hyper-V reemplazado por `Write-Verbose` explicativo.

---

## 3. Matriz de Triage y Detección de Scripts Basura / Redundantes

Conforme al estándar del skill `architecture-consolidation`, todo script del repositorio se clasifica en 4 categorías:

```
[VITAL-SSOT]            -> Núcleo soberano, insustituible (Mantener y blindar)
[REFACTOR-BUILDER]      -> Pipeline de construcción de ISO (Mantener y optimizar)
[CONSOLIDAR]            -> Lógica duplicada o dispersa (Absorber hacia módulo canónico)
[DEPRECAR / BASURA]     -> Código muerto, hotfixes pasados o CLI superado por la GUI (Decomisionar)
```

### Tabla de Scripts Clasificados como `[DEPRECAR / BASURA]` o `[CONSOLIDAR]`

| Script Relativo | Tamaño | Categoría | Diagnóstico Técnico (Por qué es Basura o Redundante) | Acción Recomendada |
| :--- | :--- | :--- | :--- | :--- |
| `scripts/Aplicar-Hotfix-Menus.cmd` | 2.4 KB | **`[BASURA]`** | Hotfix manual temporal creado en PLAN-0031 para registrar menús contextuales en máquinas vivas. Los menús ya están integrados en `SetupComplete.cmd`, `Add-OptimizedContextMenus.ps1` y Control Center. | **Purgar / Eliminar de Git.** |
| `scripts/Lanzar-romanOS-ControlCenter.cmd` | 1.0 KB | **`[BASURA]`** | Tercer lanzador redundante de Control Center en la raíz de `scripts/`. Ya existen dos puntos canónicos: la raíz del repo (`Lanzar-romanOS-ControlCenter.cmd`) y `scripts/GUI/Lanzar-romanOS-ControlCenter.cmd`. | **Purgar / Eliminar de Git.** |
| `scripts/Modules/romanOS-Toolkit.ps1` | 51.3 KB | **`[BASURA-LEGACY]`** | Orquestador monolítico por consola de texto de las Eras 1 y 2. Sus 51 KB duplican código y compiten directamente con **romanOS Control Center (WPF)** y los módulos desacoplados. | **Decomisionar:** Reemplazar por shim de redirección hacia Control Center. |
| `scripts/Modules/romanOS-Toolkit.cmd` | 1.3 KB | **`[BASURA-LEGACY]`** | Lanzador batch del Toolkit legado. | **Decomisionar:** Reemplazar por invocación a Control Center. |
| `Lanzar-romanOS-Toolkit.cmd` (en raíz) | 1.1 KB | **`[BASURA-LEGACY]`** | Acceso directo raíz al Toolkit legado. | **Decomisionar:** Redirigir a `Lanzar-romanOS-ControlCenter.cmd`. |
| `scripts/Modules/Audit-SystemOptimization.ps1` | 57.5 KB | **`[CONSOLIDAR]`** | Auditor de la Era 2 de 57 KB. Sus diagnósticos fueron 100% absorbidos y superados por `PostInstall-Diagnostics.ps1` (que incluye SSOT y dashboards HTML). | **Consolidar:** Redirigir hacia `PostInstall-Diagnostics.ps1`. |
| `scripts/Modules/Audit-SystemOptimization.cmd` | 1.0 KB | **`[CONSOLIDAR]`** | Lanzador del auditor anterior. | **Consolidar:** Redirigir a `PostInstall-Diagnostics.cmd`. |
| `scripts/Auditar-Optimizacion-PC.cmd` | 3.3 KB | **`[CONSOLIDAR]`** | Lanzador en la raíz de `scripts/` que llama a `Audit-SystemOptimization.ps1`. | **Consolidar:** Redirigir a `PostInstall-Diagnostics.ps1`. |
| `scripts/Modules/Auditar-Instalacion.cmd` | 2.0 KB | **`[CONSOLIDAR]`** | Duplicado idéntico de `PostInstall-Diagnostics.cmd`. `New-OptimizedWindowsISO-v2.ps1` lo inyecta en el escritorio de la ISO. | **Shim Seguro:** Convertir en un shim de 1 línea que llame a `PostInstall-Diagnostics.cmd` para no romper la ISO. |
| `scripts/Desktop-Helpers/romanOS-Helpers-Menu.ps1` | 1.1 KB | **`[BASURA]`** | Menú interactivo por consola para conmutar helpers. Totalmente reemplazado por el panel visual y conmutadores en tiempo real de Control Center. | **Purgar / Eliminar.** |
| `scripts/Desktop-Helpers/romanOS-Helpers-Menu.cmd` | 1.4 KB | **`[BASURA]`** | Lanzador del menú CLI de helpers. | **Purgar / Eliminar.** |
| `scripts/Host-Tools/Lanzar-y-Guardar-Preset.cmd` | 1.0 KB | **`[BASURA]`** | Script de 30 líneas que solo añade `-SavePreset`. En la raíz ya existe `Lanzar-Builder-Con-Preset.cmd` que maneja presets con autodescubrimiento y drag-and-drop. | **Purgar / Eliminar.** |

---

## 4. Estado de los Componentes `[VITAL-SSOT]` (Aprobados)

Los siguientes componentes constituyen el núcleo activo, moderno y soberano del proyecto:

1. **Motores Centrales (`scripts/Core/`):**
   - `Policy-Engine.ps1` (243 KB): SSOT canónico de todas las optimizaciones y directivas de registro.
   - `Hardware-Engine.ps1` (93 KB): Topología dinámica de hardware (Intel P/E, AMD X3D, APU/UMA, PCIe, Storage, RAM).
   - `UI-Engine.ps1` (48 KB): Renderizado unificado de consola, temas visuales y telemetría.
   - `Get-HostTelemetry.ps1` (8 KB): Identificación inviolable del host en 5 campos oficiales.
   - `WimLib-Helper.ps1` y `Sysinternals-Helper.ps1`: Soberanía de herramientas locales (Regla 18).
2. **Interfaces Gráficas Modernas (`scripts/GUI/`):**
   - `romanOS-ControlCenter.ps1` (202 KB): Hub maestro de optimización en vivo, gaming, red y mantenimiento con interfaz WPF/XAML.
   - `romanOS-Studio.ps1` (81 KB): Fábrica de compilación de ISOs asistida por interfaz visual.
3. **Pipeline de Construcción (`scripts/Builder/`):**
   - `New-OptimizedWindowsISO-v2.ps1` (485 KB): Compilador universal de imágenes de Windows 11.
   - `Build-ProductionPackage.ps1`, `Get-EssentialRuntimes.ps1`, `Get-WindowsUpdates.ps1`.
4. **Módulos Especializados Activos (`scripts/Modules/`):**
   - `Switch-GameDevMode.ps1`, `Win11-Network-Diagnostics-Optimizer.ps1`, `Invoke-WindowsMaintenance.ps1`, `Win11-Debloat-v3-Adaptive.ps1`, `PostInstall-Diagnostics.ps1`, `Optimize-ProcessMemory.ps1`, `Optimize-GamingAndApps.ps1`, `Manage-SystemSnapshots.ps1`, `Invoke-WindowsSecurityHardening.ps1`, `Invoke-LiveSandbox.ps1`, `Trace-SystemLatency.ps1`, `Deploy-AppProfiles.ps1`, `Desktop-Helpers.ps1`.
5. **Arnés de Calidad y Pruebas (`scripts/Testing/`):**
   - `Invoke-RomanOSHarness.ps1` y las suites de certificación multi-hardware y ciberseguridad Ring-0.


---

## 5. Ejecución de la Purga y Certificación Final

Con la autorización explícita del usuario, se ejecutó la purga física y consolidación en Git:

1. **Scripts Eliminados de Git (`git rm`):**
   - `scripts/Aplicar-Hotfix-Menus.cmd`: Residuo de hotfix temporal de menús contextuales.
   - `scripts/Lanzar-romanOS-ControlCenter.cmd`: Lanzador duplicado en la raíz de `scripts/`.
   - `scripts/Host-Tools/Lanzar-y-Guardar-Preset.cmd`: Lanzador redundante superado por `Lanzar-Builder-Con-Preset.cmd`.
   - `scripts/Desktop-Helpers/romanOS-Helpers-Menu.ps1`: Menú CLI textual superado por Control Center.
   - `scripts/Desktop-Helpers/romanOS-Helpers-Menu.cmd`: Lanzador del menú CLI de helpers.

2. **Scripts Consolidados con Shim Seguro (Chesterton's Fence):**
   - `scripts/Modules/Auditar-Instalacion.cmd`: Reemplazado por un shim seguro de 3 líneas que redirige a `PostInstall-Diagnostics.cmd`, garantizando que los accesos directos creados en el escritorio de la ISO durante `SetupComplete.cmd` continúen funcionando sin duplicar código.

3. **Sincronización en Cascada de Pruebas Unitarias:**
   - `scripts/Testing/Test-DesktopHelpers.ps1`: Saneado para verificar exclusivamente los 7 conmutadores activos y operativos. Resultado: **75 de 75 pruebas aprobadas (100% PASS)**.

4. **Certificación del Arnés Repo-Wide:**
   - `scripts/Testing/Invoke-RomanOSHarness.ps1`: Ejecutado en frío contra Windows PowerShell 5.1 nativo.
   - **Resultado: 14 de 14 pruebas aprobadas (100% PASS, ExitCode 0)**.
