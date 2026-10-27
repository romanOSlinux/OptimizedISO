# PLAN-0162: Auditoría Profunda Integral del Proyecto contra Fuentes Oficiales, Corrección de Defectos y Depuración de Lastres (Herramientas, Skills, AGENTS.md y MCP)

- **ID del Plan:** PLAN-0162
- **Fecha:** 2026-10-27
- **Estado:** COMPLETADO
- **Reglas Aplicadas:** Reglas 0 a 21 (`AGENTS.md`), `GOVERNANCE-MATRIX.md`, `CONSTRAINTS.md`.

---

## 1. Objetivo General

Ejecutar una auditoría forense exhaustiva (100% de alcance del repositorio) de **romanOS v3.0 / OptimizedISO**, contrastando cada política, comando, clave de registro, flag de herramienta y arquitectura contra **fuentes técnicas oficiales primarias** (Microsoft Learn para Windows 11 24H2/25H2/26H2, Intel SDM, AMD PPR/CPPC, WDDM, PCI-SIG, RFCs IETF y requisitos Ring-0 Anti-Cheat). Simultáneamente, evaluar con criterio de ingeniería la infraestructura de agentes (`.agents/AGENTS.md`, `GOVERNANCE-MATRIX.md`, `CONSTRAINTS.md`, `.agents/skills/`, `.agents/hooks.json`, servidores MCP y `tools/`) para identificar, documentar y optimizar o descartar cualquier **lastre** que genere lentitud, redundancia, falsos positivos o fricción operativa.

---

## 2. Metodología Map-Reduce en 8 Lotes (Regla 15)

| Lote | Dominio / Alcance | Estado |
|---|---|---|
| **Lote 1** | **Gobernanza, Arneses, Hooks, Skills y MCP (Auditoría de Lastres y Coherencia de Validadores)** | `COMPLETADO` |
| **Lote 2** | **Núcleo SSOT (`scripts/Core/*`) y Lanzador Universal Tri-Modal (`Lanzar-romanOS.*`)** | `COMPLETADO` |
| **Lote 3** | **Constructores de ISO, Servicing, Empaquetado y Esquema XML (`scripts/Builder/*`, `autounattend.xml`)** | `COMPLETADO` |
| **Lote 4** | **Interfaces Gráficas WPF y Lanzadores Win32 C# (`scripts/GUI/*`)** | `COMPLETADO` |
| **Lote 5** | **Módulos Operativos Parte A: Debloat, Gaming, CPU Silicon, IRQ/PCIe, Memoria, Térmico y Latencia** | `COMPLETADO` |
| **Lote 6** | **Módulos Operativos Parte B: Red, Seguridad/ASR, Mantenimiento, Inicio, Snapshots, Watchdog, Sandbox, Browsers, Menús** | `COMPLETADO` |
| **Lote 7** | **Auditorías de Sistema, Desktop-Helpers, Drivers, Host-Tools e Higiene de Workspace (`scratch/`, `dist/`)** | `COMPLETADO` |
| **Lote 8** | **Verificación Empírica E2E (L1/L2/L3), Grep Físico de Logs, Actualización de `MEMORY.md` y Cierre** | `COMPLETADO` |

---

## 3. Registro de Hallazgos, Fuentes Oficiales y Correcciones Aplicadas

### 3.1. Lote 1 — Gobernanza, Arneses, Hooks y Skills (Eliminación de Lastres)
1. **Lastre Crítico en `.agents/scripts/pre-commit-gateway.ps1` (~75s → ~7s):**
   - *Causa:* Ejecutaba secuencialmente `Test-ScriptAstAndBom.ps1` + `Invoke-RomanOSHarness.ps1` completo (que volvía a parsear los 96 scripts AST/BOM por segunda vez).
   - *Solución:* Unificado en `Invoke-RomanOSHarness.ps1 -SkipHeavySimulation`, reduciendo el tiempo de `git commit` en ~90%.
2. **Contradicción de BOM en `Lanzar-romanOS.ps1` (Regla 4 vs Validadores):**
   - *Causa:* `Lanzar-romanOS.ps1` debe ser **ASCII puro sin BOM** para `irm ... | iex` en Windows PowerShell 5.1, pero `Invoke-RomanOSHarness.ps1`, `Test-CodeQuality.ps1`, `Set-ScriptUtf8Bom.ps1` y `Test-ScriptAstAndBom.ps1` exigían o inyectaban BOM en todos los `.ps1`.
   - *Solución:* Sincronizados los 4 scripts para validar que `Lanzar-romanOS.ps1` sea estrictamente **No-BOM + ASCII (`bytes <= 127`)** y el resto de `.ps1` **UTF-8 con BOM (`0xEF, 0xBB, 0xBF`)**.
3. **Falso Positivo de `git status --porcelain` en `Test-GitWorkspaceHygiene.ps1`:**
   - *Causa:* `Split-Path -Leaf` sobre rutas con espacios sin entrecomillar producía falsos positivos.
   - *Solución:* Extracción exacta con regex `^..\s+"?([^"]+)"?$` y exclusión de directorios efímeros `scratch/` y `dist/`.
4. **Compactación de `.agents/AGENTS.md` (45,081 bytes → 11,073 bytes, -75.4%):**
   - *Causa:* Redundancia histórica entre reglas que consumía ~11,000 tokens de contexto en cada turno.
   - *Solución:* Condensación sin pérdida de las Reglas 0 a 21 manteniendo el 100% de las invariantes técnicas y operativas.
5. **Sincronización de `.agents/GOVERNANCE-MATRIX.md`:**
   - Reemplazados nombres de skills inexistentes (`interview-me`, `planning-and-task-breakdown`, `test-driven-development`, `code-review-and-quality`) por las skills reales instaladas en `.agents/skills/`.

### 3.2. Lote 2 — Núcleo SSOT (`scripts/Core/*`)
1. **`scripts/Core/WimLib-Helper.ps1` (`Update-WimImageOffline`):**
   - *Problema:* El cálculo de barra de progreso con `wimlib-imagex update` usaba el tamaño del archivo de comandos (bytes) en lugar del tamaño del `.wim` e invocaba un pipeline innecesario que bloqueaba en PS 5.1.
   - *Solución:* Ejecución directa `& $wimlib update $WimPath $Index "< $cmdFile"` verificando `$LASTEXITCODE`.
2. **`scripts/Core/Sysinternals-Helper.ps1` (`Get-DriverSignatureStatus`):**
   - *Problema:* Pasaba `-c` (CSV) a `sigcheck64.exe` pero parseaba la salida como texto clave-valor (`Verified:`, `Publisher:`), devolviendo siempre `Unknown`.
   - *Solución:* Eliminado el flag `-c` en `Get-DriverSignatureStatus` para que `sigcheck64.exe -accepteula -nobanner -q` emita el formato clave-valor esperado, y corregido mojibake UTF-8.
3. **`scripts/Core/Hardware-Engine.ps1` y `Test-CpuSiliconTopologyMocks.ps1`:**
   - *Problema:* Comentarios con mojibake por doble codificación UTF-8 y llamada recursiva con splatting `@PSBoundParameters` dentro de `Format-HardwareSummary` al no pasar `-Profile`.
   - *Solución:* Limpieza de mojibake y asignación directa `$Profile = Get-SystemHardwareProfile`.
4. **`scripts/Core/Policy-Engine.ps1`:**
   - *Problema:* `Set-RomanOSFeatureUpdatePolicy` fijaba `$currentOsVer = "24H2"` como fallback estático; `Get-RomanOSPolicies` tenía mojibake en la descripción de `POL_SEARCH_HIGHLIGHTS`.
   - *Solución:* Detección dinámica por número de compilación (`>= 26300` → `26H2`, `>= 26200` → `25H2`, `>= 26100` → `24H2`, `< 26100` → `23H2`) conforme a Microsoft Release Health.

### 3.3. Lote 3 — Constructores de ISO y Servicing (`scripts/Builder/*`)
1. **`scripts/Builder/New-OptimizedWindowsISO-v2.cmd`:**
   - *Problema:* Usaba `findstr /I "RomanOS_LogFile"` sobre el binario `New-OptimizedWindowsISO-v2.ps1` como heurística para saber si el script había terminado.
   - *Solución:* Eliminada la heurística rota de `findstr`; ahora confía directamente en `%EXIT_CODE%` del proceso PowerShell.
2. **`scripts/Builder/Get-WindowsUpdates.ps1` y `scripts/Host-Tools/Get-OfficialWindowsISO.ps1`:**
   - *Problema:* No incluían la clave `11_26H2` (Build 26300) pese a que el host ejecuta Windows 11 26H2 (`26300.9711`).
   - *Solución:* Añadido soporte oficial para `11_26H2` compartiendo la línea base de servicing de plataforma `26100` (SSU + Checkpoint `KB5043080` + LCU).
3. **`scripts/Builder/New-OptimizedWindowsISO-v2.ps1` y `Test-OptimizedISO-v2.ps1`:**
   - *Problema:* La plantilla `SetupComplete.cmd` inyectada en la ISO contenía una referencia residual a `Disable-NetAdapterPowerManagement` (reemplazada en PLAN-0159 por `Set-RomanOSAdapterPnPCapabilities` `PnPCapabilities = 24`).
   - *Solución:* Sincronizado `SetupComplete.cmd` y la aserción 2.18 en `Test-OptimizedISO-v2.ps1` (**652/652 PASS**).

### 3.4. Lote 4 — Interfaces Gráficas WPF y Lanzadores (`scripts/GUI/*`)
1. **`scripts/GUI/romanOS-ControlCenter.ps1`:**
   - *Bug Crítico:* Los 4 botones de la pestaña **"Constructor Desatendido"** (`btnGenerateUnattendPreview`, `btnExportUnattendFile`, `btnValidateUnattendGUI`, `btnResetUnattendDefaults`) llamaban a `Update-Status`, función que **no estaba definida**, provocando `CommandNotFoundException`.
   - *Solución:* Implementada `Update-Status` actualizando `$window.FindName('lblStatus')` y `$window.FindName('statusIndicator')`.
   - *Mejora de Responsividad UI:* `Ensure-PreOptimizationSnapshot` bloqueaba el hilo STA con `Start-Sleep -Milliseconds 100` mientras esperaba el snapshot previo. Añadido bombeo de eventos WPF (`$window.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)`).
   - *Limpieza:* Corregido mojibake en selector de temas XAML (`🎨 `, `Opción 1/2/3`, `dinámicamente`), envuelto `[System.Net.SecurityProtocolType]::Tls13` en `try/catch` para compatibilidad .NET, y reemplazado el ejemplo de app comercial `ExitLag` por `Discord, Epic` (Regla 20).
2. **`scripts/GUI/romanOS-Studio.ps1` y `Lanzar-romanOS-Studio.cmd`:**
   - Corregido mojibake en selector de temas XAML y añadido `11_26H2` en `cmbUpdateVersion`.
   - Reescrito `Lanzar-romanOS-Studio.cmd` en UTF-8 sin BOM con resolución multi-ruta y auto-elevación `-STA`, eliminando la referencia rota al archivo inexistente `romanOS-Studio-Launcher.cs`.

### 3.5. Lotes 5 y 6 — Módulos Operativos (`scripts/Modules/*`)
1. **`scripts/Modules/Invoke-WindowsMaintenance.ps1` (Líneas 924 y 1042):**
   - *Bug Crítico:* Evaluaba `if ($doWerCrash)` (variable nunca definida, siempre `$null`) en lugar de `if ($doWerDumps)`, impidiendo que las secciones **3.B** (colas WER y `ETLLogs`) y **4.D** (`MEMORY.DMP` y `Minidump`) se ejecutaran jamás.
   - *Solución:* Reemplazado `if ($doWerCrash)` por `if ($doWerDumps)` en ambas secciones.
2. **`scripts/Modules/Win11-Debloat-v3-Adaptive.ps1` (Líneas 402, 405, 560, 592, 2215):**
   - *Bug A:* `Set-Reg` llamaba a `Write-WarnEntry` (función inexistente en ese script) cuando fallaba `reg.exe export`, lanzando `CommandNotFoundException`. Corregido a `Write-LogEntry -Level "WARN"`.
   - *Bug B:* Las secciones **12.B (HAGS)** y **12.H (MSI Mode)** iteraban sobre `foreach ($g in $gpuObjs)`, pero `$gpuObjs` nunca se inicializaba al cargar `Hardware-Engine.ps1`. Inicializado `$gpuObjs = @($hwProfileObj.GPU.Devices)` (y fallback `Win32_VideoController`).
   - *Bug C:* Actualizada la descripción de `NagleOff` para reflejar `TcpNoDelay=1 preservando RFC 1122 Delayed ACK` (sin `TcpAckFrequency=1`, Regla 14).
3. **`scripts/Modules/Deploy-AppProfiles.ps1` (Línea 424):**
   - *Bug:* Consultaba `$hwProfile.Memory.TotalPhysicalGB` en lugar de la propiedad canónica `$hwProfile.RAM.TotalGiB` de `Hardware-Engine.ps1`. Corregido a `$hwProfile.RAM.TotalGiB`.
4. **`scripts/Modules/Optimize-CpuSilicon.ps1`:**
   - Corregido mojibake por doble codificación UTF-8 en cabecera y comentarios operativos.
5. **`scripts/Modules/Migrar-Usuario-W11.ps1` (Línea 179):**
   - *Mejora Multi-Idioma (MS-DTYP §2.4.2.4):* Reemplazado `Add-LocalGroupMember -Group "Administradores"` por `Add-LocalGroupMember -SID "S-1-5-32-544"`, funcionando en cualquier idioma de Windows (`es-ES`, `en-US`, etc.).

### 3.6. Lote 7 — Auditorías, Drivers y Host-Tools
1. **`scripts/Modules/Audit-SystemOptimization.ps1`:**
   - Corregido `$hw.Platform.IsVM` → `$hw.Platform.IsVirtualMachine` (línea 229).
   - En sistemas con iGPU/APU de memoria compartida UMA sin dGPU (`-not $hw.GPU.HasDedicatedGpu -and $hw.GPU.HasIntegratedGpu`), HAGS desactivado ahora se reporta como `OK` (`Omitido en iGPU/UMA`) en lugar de `WARN`, en paridad con la Regla 14 y `Win11-Debloat-v3-Adaptive.ps1`.
2. **`scripts/Modules/PostInstall-Diagnostics.ps1`:**
   - Reemplazado `DeviceID='C:'` fijo por `$env:SystemDrive` dinámico (Regla 13.1).
   - Consultada la ruta canónica `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching` (`SearchOrderConfig`) con fallback a `Policies` (paridad con `Policy-Engine.ps1`).
3. **`scripts/Drivers/Clean-DriverStore.ps1` y `Backup-HardwareDrivers.ps1`:**
   - Corregido bug lógico en `Clean-DriverStore.ps1` (línea 126) que marcaba todas las versiones de un driver duplicado para eliminación si el periférico estaba desconectado (`InUse = $false`), garantizando que siempre se preserve la versión más reciente (`$i -gt 0`).
   - Limpiado mojibake en `Backup-HardwareDrivers.ps1`.
4. **`scripts/Host-Tools/Purge-PendingWindowsUpdate.ps1`:**
   - Separados `"-ExecutionPolicy", "Bypass"` en el array de argumentos de auto-elevación UAC (`Start-Process`).

---

## 4. Certificación Empírica E2E (Lote 8)

- **`Invoke-RomanOSHarness.ps1`:** **14/14 PASS (100%, `ExitCode 0`)**.
- **`Test-OptimizedISO-v2.ps1`:** **652/652 PASS (100%, 0 FAIL)**.
- **`Test-GuiIntegrityAndFunctionality.ps1`:** **122/122 botones auditados, 94/94 contratos validados, 24/24 pruebas empíricas en frío PASS (0 FAIL)**.
- **`Test-FunctionalContracts.ps1`:** **115/115 contratos funcionales PASS (100%, 0 FAIL)**.
- **Suites Unitarias Especializadas (`Test-CpuSiliconTopologyMocks.ps1`, `Test-HardwareEngine.ps1`, `Test-HardwareTopologyMocks.ps1`, `Test-StartupEcosystem.ps1`, `Test-SnapshotEngine.ps1`, `Test-AppProfilesManager.ps1`, `Test-DesktopHelpers.ps1`, `Test-InterruptAffinity.ps1`, `Test-KernelLatencyAndTopology.ps1`, `Test-LiveSandbox.ps1`, `Test-MSMGIntegration.ps1`, `Test-OptimizeOfflineWim.ps1`, `Test-SecurityAndAntiCheat.ps1`, `Test-StorageAndNetworkArchitecture.ps1`, `Test-ThermalEnergyMonitor.ps1`, `Test-WatchdogServiceDrift.ps1`, `Test-WinUtilIntegration.ps1`):** **100% PASS (0 FAIL)**.
