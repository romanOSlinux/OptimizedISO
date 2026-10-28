# PLAN-0163: Auditoría Individual e Inteligencia Contextual (SO + Hardware Conectado) en Scripts del Control Center

- **ID:** PLAN-0163
- **Fecha:** 2026-10-27
- **Estado:** COMPLETADO
- **Objetivo:** Auditar de forma individual y profunda todos los scripts asociados a `romanOS-ControlCenter.ps1`, contrastando cada directiva, comando y API con fuentes oficiales primarias para Windows 11 en su totalidad (`21H2`/`22H2`/`23H2`/`24H2`/`25H2`/`26H2` y todas las ediciones `Home`/`Pro`/`Workstation`/`Enterprise`), y dotando a cada módulo de inteligencia real para reconocer el SO y el hardware conectado (CPU, GPU/UMA, Almacenamiento multi-volumen NVMe/SSD/HDD/ReFS, Red Ethernet/Wi-Fi, Batería AC/DC y Periféricos PnP) antes de optimizar, limpiar, mantener o reparar.

---

## Certificación y Resultados de Ejecución

### Fase 1: El Cerebro Unificado de Detección (`scripts/Core/`) — [COMPLETADO]
- `scripts/Core/Get-HostTelemetry.ps1`: Clasificación completa de builds (21H2..26H2), ediciones y capacidades. Test suite `Test-HostTelemetry.ps1` **12/12 PASS**.
- `scripts/Core/Hardware-Engine.ps1`: Sub-objetos `.OS`, `.Platform` (batería/AC en tiempo real), `.Disk` (CIM multi-volumen y físico `HasAnyHDD`/`HasPhysicalHDD`/`HasAnyNVMe`), `.Network` (NDIS Physical Medium), `.Peripherals` (PnP activos: USB Audio DACs, Bluetooth, Audio, Biometría, Webcams, Gamepads, TPM 2.0). Test suites `Test-HardwareEngine.ps1` **24/24 PASS**, `Test-HardwareTopologyMocks.ps1` **17/17 PASS**.

### Fase 2: Mantenimiento, Limpieza Profunda, Reparación y Drivers — [COMPLETADO]
- `scripts/Modules/Invoke-WindowsMaintenance.ps1`: Guardia energética de batería DC, guardia CBS `0x800f0806`, purga multi-vendor Vulkan/OpenGL, limpieza multi-perfil Chromium, escaneo NTFS online sin tocar ReFS, ReTrim/Defrag según medio magnético vs flash, preservación de VSS reciente.
- `scripts/Drivers/Clean-DriverStore.ps1`: Corrección del bug crítico de ordenamiento alfabético plano por casteo tipado `[version]` y `[datetime]`.
- `scripts/Drivers/Backup-HardwareDrivers.ps1` & `Get-CriticalDrivers.ps1`: Huella de hardware y telemetría de SO en manifiestos.
- `scripts/Host-Tools/Purge-PendingWindowsUpdate.ps1`: Erradicación de bloques catch silenciosos en snippet C# (`CbsKeyObliterator`), purga de staging `$WINDOWS.~BT`/`$WINDOWS.~WS` y `RevertPendingActions`.

### Fase 3: Optimización Adaptativa de Silicio, Memoria, IRQ e Inicio — [COMPLETADO]
- `scripts/Modules/Optimize-CpuSilicon.ps1`: Telemetría de SO y silicio (AMD Zen con CPPC2 y dGPU activa vs APU vs Intel P/E), scheduler awareness de Windows 11 24H2+, guardia de batería baja. Mocks `Test-CpuSiliconTopologyMocks.ps1` **29/29 PASS**.
- `scripts/Modules/Optimize-ProcessMemory.ps1`: Integración con `Get-RomanOSMemoryTier`, ajuste adaptativo de Working Set según tier de RAM y presencia de APU/UMA vs dGPU, prevención de page-fault thrashing en sistemas entusiastas (>16GB).
- `scripts/Modules/Optimize-InterruptAffinity.ps1`: Implementación de `AutoDetectTopology` respetando microarquitecturas híbridas (Intel) y X3D (AMD), protección explícita de DACs y dispositivos USB Audio activos.
- `scripts/Modules/Optimize-StartupEcosystem.ps1`: Carga de `Hardware-Engine.ps1`, guardias dinámicas en demanda (preservación de `Spooler` si hay impresoras y servicios Bluetooth si hay adaptador activo).
- `scripts/Modules/Win11-Debloat-v3-Adaptive.ps1`: Integración de `$hasAnyHDD` para proteger indexación y SysMain si existen discos magnéticos secundarios, guardias de biometría e impresoras.

### Fase 4: Red NDIS, Gaming, Navegadores, Modos y Perfiles — [COMPLETADO]
- `scripts/Modules/Win11-Network-Diagnostics-Optimizer.ps1`: Carga de `Hardware-Engine.ps1`, telemetría NDIS, preservación estricta de RFC 1122 (Delayed ACK) en enlaces gigabit/fibra óptica.
- `scripts/Modules/Optimize-GamingAndApps.ps1`: Telemetría de GPU dedicada vs APU, purga de shader cache Vulkan (`VkCache`), ratificación de invariantes anti-cheat (`VulnerableDriverBlocklistEnable = 1`) y scheduler `bam`.
- `scripts/Modules/Optimize-WebBrowsers.ps1`: SSOT de directivas GPO para Edge, Chrome, Firefox y Brave.
- `scripts/Modules/Switch-GameDevMode.ps1`: Telemetría MMCSS, LargeSystemCache = 0 y DPC shield.
- `scripts/Modules/Deploy-AppProfiles.ps1`: Detección adaptativa de GPU y aceleradores NPU AI PC.

### Fase 5: Seguridad, Térmica, Latencia, Watchdog y Snapshots — [COMPLETADO]
- `scripts/Modules/Invoke-WindowsSecurityHardening.ps1`: Hardening bajo demanda sin procesos residentes.
- `scripts/Modules/Monitor-ThermalEnergy.ps1`: Telemetría de reloj, mitigación de estrangulamiento y timers de reactivación S0ix.
- `scripts/Modules/Trace-SystemLatency.ps1`: Profiler de latencia DPC/ISR nanosegundo vía Invariant TSC.
- `scripts/Modules/Watchdog-ServiceDrift.ps1`: 100% de paridad con el SSOT verificado en vivo.
- `scripts/Modules/Manage-SystemSnapshots.ps1`: Instantáneas transaccionales de registro y servicios.

### Fase 6: Certificación Integral Repo-Wide — [COMPLETADO]
- `Invoke-EcosystemAudit.ps1`: **158 scripts auditados**, 0 errores de codificación, **0 errores CWE-390**, 936/936 aserciones unitarias aprobadas (**100% PASS**).
- `Invoke-RomanOSHarness.ps1`: **14/14 pruebas aprobadas (100% PASS)** en todos los tiers (Tiers 1 a 5) en Windows PowerShell 5.1 nativo.

---

## Arquitectura de Ejecución en 6 Fases Individuales

### Fase 1: El Cerebro Unificado de Detección (`scripts/Core/`)
- `scripts/Core/Get-HostTelemetry.ps1`: Añadir clasificación de capacidades de SO (`Is24H2OrNewer`, `Is26H2OrNewer`, `IsHomeEdition`, `IsWorkstationOrEnterprise`, `SupportsGpoEngine`, `SupportsUltimatePerformance`, `SupportsNativeReFSDevDrive`, `SupportsBypassIO`).
- `scripts/Core/Hardware-Engine.ps1`: Enriquecer `Get-SystemHardwareProfile` con:
  1. Sub-objeto `.OS` (integrado con la telemetría de versión/build/edición de Windows 11).
  2. Estado energético en tiempo real en `.Platform` (`OnBattery`, `IsPluggedIn`, `BatteryChargePercent`, `BatteryStatusCode` según `Win32_Battery` de Microsoft Learn).
  3. Topología de almacenamiento multi-volumen en `.Disk` (`Volumes`, `HasAnyHDD`, `HasAnySSD`, `HasAnyNVMe`, `HasReFS`, `SystemDriveFreeGB`, `SystemDriveFreePercent`, `IsLowDiskSpace`) mapeando cada volumen fijo con su disco físico subyacente (`MSFT_Partition` / `MSFT_PhysicalDisk`).
  4. Topología de red activa en `.Network` (`HasEthernet`, `HasWiFi`, `ActiveAdapterType`, `ActiveLinkSpeedMbps`, `Adapters`).
  5. Mapa de periféricos conectados en `.Peripherals` (`HasBluetooth`, `HasPrinters`, `HasBiometrics`, `HasWebcam`, `HasGamepad`, `HasUsbAudio`).
- `scripts/Core/Policy-Engine.ps1`: Validar y sincronizar las guardas dinámicas por edición de SO y periféricos conectados.

### Fase 2: Mantenimiento, Limpieza Profunda, Reparación y Drivers (`scripts/Modules/` & `scripts/Drivers/`)
- `scripts/Modules/Invoke-WindowsMaintenance.ps1`
- `scripts/Drivers/Clean-DriverStore.ps1`
- `scripts/Drivers/Backup-HardwareDrivers.ps1`
- `scripts/Drivers/Get-CriticalDrivers.ps1`
- `scripts/Host-Tools/Purge-PendingWindowsUpdate.ps1`

### Fase 3: Optimización Adaptativa de Silicio, Memoria, IRQ e Inicio (`scripts/Modules/`)
- `scripts/Modules/Win11-Debloat-v3-Adaptive.ps1`
- `scripts/Modules/Optimize-CpuSilicon.ps1`
- `scripts/Modules/Optimize-ProcessMemory.ps1`
- `scripts/Modules/Optimize-InterruptAffinity.ps1`
- `scripts/Modules/Optimize-StartupEcosystem.ps1`

### Fase 4: Red NDIS, Gaming, Navegadores, Modos y Perfiles (`scripts/Modules/`)
- `scripts/Modules/Win11-Network-Diagnostics-Optimizer.ps1`
- `scripts/Modules/Optimize-GamingAndApps.ps1`
- `scripts/Modules/Optimize-WebBrowsers.ps1`
- `scripts/Modules/Switch-GameDevMode.ps1`
- `scripts/Modules/Deploy-AppProfiles.ps1`

### Fase 5: Seguridad, Térmica, Latencia, Watchdog, Snapshots y Toggles (`scripts/Modules/` & `scripts/Desktop-Helpers/`)
- `scripts/Modules/Invoke-WindowsSecurityHardening.ps1`
- `scripts/Modules/Monitor-ThermalEnergy.ps1`
- `scripts/Modules/Trace-SystemLatency.ps1`
- `scripts/Modules/Watchdog-ServiceDrift.ps1`
- `scripts/Modules/Manage-SystemSnapshots.ps1`
- `scripts/Modules/Desktop-Helpers.ps1` y `scripts/Desktop-Helpers/Toggle-*.ps1`

### Fase 6: Auditoría, Diagnósticos y Orquestación en `romanOS-ControlCenter.ps1`
- `scripts/Modules/Audit-SystemOptimization.ps1`
- `scripts/Modules/PostInstall-Diagnostics.ps1`
- `scripts/GUI/romanOS-ControlCenter.ps1`
- Certificación integral con `Invoke-RomanOSHarness.ps1` y suites de Mocks en Windows PowerShell 5.1.

