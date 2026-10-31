# PLAN-0165: Plan Maestro Integral de Ingeniería y Verificación E2E de OptimizedISO (romanOS)

**Fecha de Creación:** 2026-10-30  
**Estado:** PENDIENTE (DISEÑADO Y LISTO PARA EJECUCIÓN FUTURA)  
**Ámbito:** Repo-wide — 100% del ciclo de vida del producto `OptimizedISO`  
**Marco de Gobernanza:** `.agents/AGENTS.md` (Reglas 0 a 21) | `CONSTRAINTS.md` (L1 a L4) | `.agents/GOVERNANCE-MATRIX.md`

---

## 1. Identidad, Misión y Filosofía de OptimizedISO

### 1.1 ¿Qué es OptimizedISO (romanOS)?
`OptimizedISO` es una plataforma industrial de ingeniería de sistemas concebida para **construir, transformar, empaquetar y certificar imágenes ISO booteables de Windows 11 (24H2/25H2/26H2)** de alto rendimiento, reproducibles y 100% desatendidas.

El producto no se limita a scripts de escritorio: abarca desde la extracción y servicing offline del archivo WIM de instalación hasta el despliegue automatizado en máquinas virtuales y la suite de optimización en vivo que viaja preinstalada en el sistema.

### 1.2 Usuarios Objetivo
1. **Gamers Competitivos y Sim-Racers:** Latencia DPC/ISR en microsegundos, frame pacing estable (1% Low FPS), eliminación de micro-tirones y optimización TCP/IP.
2. **Workstations (Desarrolladores, Creadores y Streamers):** Entrega sostenida de potencia multicore en compilación y renderizado, con cero telemetría parásita y estabilidad 24/7.
3. **Power Users y SysAdmins:** Windows 11 sin bloatware ni publicidad, con bypass nativo de cuenta Microsoft (OOBE offline), conservando compatibilidad total con drivers WHQL oficiales y **motores Anti-Cheat a nivel de Kernel Ring-0 (Vanguard, EAC, BattlEye, Ricochet, FACEIT)**.

### 1.3 Los Cuatro Invariantes Fundacionales
* **Invariante 1 (Cero Placebos y Respaldo Oficial Primario):** Prohibido incorporar o mantener directivas obsoletas (XP/7) o mitos de la comunidad. Toda clave debe validarse contra especificaciones de Microsoft Learn, Intel SDM, AMD PPR, arquitectura WDDM o RFCs.
* **Invariante 2 (Conciencia de Silicio Multi-Hardware):** Prohibidas las reglas fijas universales destructivas. La lógica debe detectar la topología física real (Intel P/E Cores vs AMD X3D; APU integrada vs dGPU PCIe; NVMe DirectStorage vs HDD mecánico; Ethernet vs Wi-Fi).
* **Invariante 3 (Principio Fail-Visible - CWE-390):** Cero bloques `catch { }` vacíos y cero supresión ciega de errores. Toda incompatibilidad de hardware debe ser reportada de forma visible en logs y consola.
* **Invariante 4 (Soberanía y Hermeticidad):** Las dependencias críticas (`wimlib-imagex.exe`, `oscdimg.exe`, `sigcheck64.exe`, `Coreinfo64.exe`) residen localmente en `tools/` y `scripts/Core/`, garantizando reproducibilidad sin depender de descargas volátiles.

---

## 2. Arquitectura de las 6 Fases del Proyecto

El ciclo de vida completo de `OptimizedISO` se organiza en 6 fases secuenciales e integradas:

```mermaid
flowchart TD
    subgraph F1["FASE 1: Ingesta y Cadena de Suministro"]
        I1["ISO Oficial Windows 11"]
        I2["Get-WindowsUpdates (SSU/LCU)"]
        I3["Get-EssentialRuntimes (VC++)"]
        I4["scripts/Drivers/ (Almacenamiento/Red)"]
    end

    subgraph F2["FASE 2: Pipeline de Compilación (Builder Engine)"]
        B1["New-OptimizedWindowsISO-v2.ps1"]
        B2["Servicing WIM (DISM / wimlib)"]
        B3["Inyección de Drivers en boot.wim"]
        B4["Inyección de Runtimes y Updates"]
        B5["Debloat Adaptativo Offline"]
        B6["Inyección SSOT ($OEM$) y SetupComplete"]
        B7["Generación de ISO Booteable (oscdimg)"]
    end

    subgraph F3["FASE 3: Despliegue Desatendido (Unattended Engine)"]
        U1["autounattend.xml (Esquema Oficial)"]
        U2["Particionado GPT UEFI Automatizado"]
        U3["BypassTPM, BypassSecureBoot, BypassRAM"]
        U4["BypassNRO (Cuenta Local Sin Red en OOBE)"]
    end

    subgraph F4["FASE 4: Certificación en VM (Hyper-V Gen2)"]
        V1["New-TestVM-HyperV.ps1 (Creación VM UEFI)"]
        V2["Arranque y Despliegue Desatendido"]
        V3["Watch-TestVMDeployment.ps1 (Telemetría)"]
        V4["Certificación OOBE y SetupComplete"]
    end

    subgraph F5["FASE 5: La Suite en Vivo (Live OS & Control Center)"]
        L1["romanOS Control Center (WPF/XAML)"]
        L2["Pila de Red y Latencia"]
        L3["Silicio y Planificador CPU"]
        L4["Memoria RAM, VRAM y Shaders"]
        L5["Almacenamiento y DirectStorage BypassIO"]
        L6["Ciberseguridad y Desktop Helpers"]
    end

    subgraph F6["FASE 6: Aseguramiento Industrial (Repo-Wide Harness)"]
        H1["Invoke-RomanOSHarness.ps1 (14 Tiers)"]
        H2["Nivel L1: AST, BOM, CWE-390, Soberanía"]
        H3["Nivel L2: SSOT, Esquema XML, Mocks Hardware"]
        H4["Nivel L3: Regresión Completa y Anti-Cheat"]
        H5["Nivel L4: Validación Física de ISO e Instalación"]
    end

    F1 --> F2
    F3 --> F2
    F2 --> F4
    F4 --> F5
    F6 -. Certifica Todas las Fases .-> F1
    F6 -. Certifica Todas las Fases .-> F2
    F6 -. Certifica Todas las Fases .-> F3
    F6 -. Certifica Todas las Fases .-> F4
    F6 -. Certifica Todas las Fases .-> F5
```

---

## 3. Desglose Técnico de Trabajo por Fase

### FASE 1: Cadena de Suministro, Ingesta y Prerrequisitos
* **Componentes:**
  - `tools/wimlib/wimlib-imagex.exe`
  - `tools/sysinternals/sigcheck64.exe`
  - `tools/sysinternals/Coreinfo64.exe`
  - `scripts/Host-Tools/Get-OfficialWindowsISO.ps1`
  - `scripts/Builder/Get-WindowsUpdates.ps1`
  - `scripts/Builder/Get-EssentialRuntimes.ps1`
  - `scripts/Drivers/Get-CriticalDrivers.ps1` y `Drivers-Manifest.json`
* **Tareas de Auditoría y Verificación:**
  1. Validar la presencia física e integridad Authenticode de los binarios portables en `tools/`.
  2. Verificar que `Get-WindowsUpdates.ps1` resuelva correctamente las dependencias de parches (SSU previo a LCU, paquete Checkpoint KB5043080 en 24H2).
  3. Auditar que `Get-EssentialRuntimes.ps1` descargue e integre los redistribuibles de Microsoft Visual C++ (2005 a 2022 x86/x64) con validación de hash SHA-256.
  4. Inspeccionar el manifiesto de drivers críticos (`Drivers-Manifest.json`) asegurando cobertura de controladores de almacenamiento NVMe/VMD (Intel RST, AMD RAID, VirtIO).

---

### FASE 2: Pipeline de Compilación de la ISO (Builder Engine)
* **Componentes:**
  - `scripts/Builder/New-OptimizedWindowsISO-v2.ps1` (485 KB)
  - `scripts/Builder/New-OptimizedWindowsISO-v2.cmd`
  - `scripts/Core/WimLib-Helper.ps1`
  - `Compilar-ISO-Universal.cmd` y `Lanzar-Builder-Con-Preset.cmd`
* **Tareas de Auditoría y Verificación:**
  1. **Aislamiento de Rutas y Portabilidad:** Verificar que el script no contenga rutas personales fijas (`C:\OptimizedISO`, nombres de usuario hardcodeados) y opere mediante `$PSScriptRoot` o parámetros dinámicos.
  2. **Pipeline de Servicing WIM:**
     - Validación del flujo con `tools\wimlib\wimlib-imagex.exe` para exportación directa sin fugas de espacio en `%TEMP%`.
     - Inyección de drivers en el índice 2 de `boot.wim` (Windows Setup PE) para garantizar detección de discos durante la instalación.
     - Inyección de parches acumulativos y runtimes en el índice seleccionado de `install.wim`.
  3. **Debloat Adaptativo Offline:** Auditar que la remoción de paquetes AppX en la colmena offline no suprima aplicaciones esenciales del sistema (Xbox Identity Provider, Game Bar, Calculator, Paint, Terminal).
  4. **Inyección Física del Catálogo SSOT (`$OEM$`):**
     - Estructura `$OEM$\$$\Setup\Scripts\Core` con `Policy-Engine.ps1` y `Hardware-Engine.ps1`.
     - Inyección de `SetupComplete.cmd` para el aprovisionamiento de primer inicio.
  5. **Creación de Medios Booteables:** Validar la invocación de `oscdimg.exe` con los flags correctos para arranque dual BIOS (El Torito 0x0) y UEFI (El Torito 0xEF con `efisys.bin`).

---

### FASE 3: Motor de Despliegue Desatendido (Unattended Engine)
* **Componentes:**
  - `autounattend.xml` (en raíz del medio)
  - `scripts/Testing/Test-UnattendXml.ps1`
* **Tareas de Auditoría y Verificación:**
  1. **Validación de Esquema XML:** Comprobar que el archivo XML valide formalmente contra `urn:schemas-microsoft-com:unattend`.
  2. **Pase `windowsPE`:**
     - Verificación del particionado GPT UEFI automatizado (Disco 0: Partición EFI de 260 MB, MSR de 16 MB, Partición del SO Windows con formato NTFS y Partición de Recuperación).
     - Validación de claves `BypassTPMCheck = 1`, `BypassSecureBootCheck = 1`, `BypassRAMCheck = 1`, `BypassCPUCheck = 1`.
  3. **Pase `specialize`:**
     - Inyección de directivas de optimización del núcleo del sistema operativo.
  4. **Pase `oobeSystem`:**
     - Verificación de la directiva `BypassNRO = 1` en `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE` para evitar el bloqueo de conexión obligatoria a Internet y cuenta Microsoft.
     - Creación automatizada de usuario local administrador.
     - Registro de llamadas a `SetupComplete.cmd` en el primer inicio de sesión.

---

### FASE 4: Certificación de Despliegue en Máquina Virtual (Hyper-V Gen2)
* **Componentes:**
  - `scripts/Testing/New-TestVM-HyperV.ps1`
  - `scripts/Testing/New-TestVM-HyperV.cmd`
  - `scripts/Testing/Watch-TestVMDeployment.ps1`
* **Tareas de Auditoría y Verificación:**
  1. **Aprovisionamiento Automático:** Comprobar la creación de una VM Hyper-V Generación 2 con arranque seguro UEFI, 4 GB+ de RAM, disco virtual VHDX dinámico y montaje automático de la ISO compilada.
  2. **Monitoreo de Instalación en Frío:**
     - Ejecutar `Watch-TestVMDeployment.ps1` para medir los tiempos de las fases de setup: copia de archivos, expansión de imagen, OOBE y ejecución de `SetupComplete.cmd`.
  3. **Certificación de Escritorio Limpio:** Comprobar que la máquina virtual llegue al escritorio interactivo con 0 mensajes de error, usuario local activo, y los iconos y scripts de soporte disponibles en `%WINDIR%\Setup\Scripts`.

---

### FASE 5: La Suite de Rendimiento en Vivo (Live OS & Control Center)
* **Componentes:**
  - `scripts/GUI/romanOS-ControlCenter.ps1` (WPF / XAML)
  - `scripts/Core/Policy-Engine.ps1` y `Hardware-Engine.ps1`
  - Módulos en `scripts/Modules/` (Red, CPU, Memoria, Modo Juego, Mantenimiento, Seguridad)
  - Conmutadores en `scripts/Desktop-Helpers/`
* **Tareas de Auditoría y Verificación:**
  1. **Subsistema 1: Red y Latencia:** Comprobar aislamiento de Ethernet y Wi-Fi, benchmark RTT de DNS en tiempo real y preservación de propiedades omitidas con seguridad.
  2. **Subsistema 2: Silicio y CPU:** Validar detección de P/E Cores (Intel) y 3D V-Cache (AMD), garantizando que no se aplique `Win32PrioritySeparation = 38` estático en topologías heterogéneas.
  3. **Subsistema 3: Memoria RAM y GPU:** Verificar que la poda de memoria use `EmptyWorkingSet` de `psapi.dll`, que en APUs se mantenga `LargeSystemCache = 0`, y la purga multimarca de shaders (NVIDIA, AMD, Intel).
  4. **Subsistema 4: Almacenamiento:** Validar detección volumen por volumen, soporte DirectStorage BypassIO en NVMe y protección contra desactivación ciega de indexación si hay discos mecánicos.
  5. **Subsistema 5: Ciberseguridad y Anti-Cheats:** Certificar `VulnerableDriverBlocklistEnable = 1`, LSA `RunAsPPL = 1`, compatibilidad con los 5 motores Anti-Cheat (Vanguard, EAC, BattlEye, Ricochet, FACEIT) y conmutación limpia de Desktop Helpers.

---

### FASE 6: Aseguramiento Industrial y Gobernanza (Repo-Wide Harness)
* **Componentes:**
  - `scripts/Testing/Invoke-RomanOSHarness.ps1`
  - `scripts/Testing/Invoke-TestSuite.ps1`
  - `.agents/scripts/pre-commit-gateway.ps1`
* **Tareas de Auditoría y Verificación:**
  1. Ejecución del Harness de 14 Tiers certificando 100% de cumplimiento.
  2. Auditoría AST en Windows PowerShell 5.1 con 0 excepciones de sintaxis.
  3. Auditoría de codificación estricta: UTF-8 BOM en scripts `.ps1` y No-BOM en scripts `.cmd`.
  4. Erradicación total de bloques `catch` vacíos (CWE-390).

---

## 4. Hoja de Ruta de Ejecución Futura (Protocolo Guiado Paso a Paso)

Cuando decidas ejecutar este plan en una sesión de trabajo posterior, seguiremos este protocolo metódico:

| Paso de Ejecución | Acción Principal | Comando / Script Canónico | Criterio de Éxito |
| :---: | :--- | :--- | :--- |
| **Paso 1** | Auditoría de Herramientas y Cadena de Suministro | `& "scripts\Testing\Invoke-RomanOSHarness.ps1" -Fast` | 5/5 PASS, binarios en `tools/` íntegros |
| **Paso 2** | Certificación del Esquema Desatendido | `& "scripts\Testing\Test-UnattendXml.ps1"` | XML válido, bypasses de TPM y NRO presentes |
| **Paso 3** | Auditoría del Motor Builder de la ISO | `& "scripts\Testing\Test-OptimizedISO-v2.ps1"` | Inyección `$OEM$`, runtimes y WIM aprobados |
| **Paso 4** | Prueba de Compilación / Simulación de ISO | `& "scripts\Builder\New-OptimizedWindowsISO-v2.cmd" -WhatIf` | Pipeline sin errores de resolución ni dependencias |
| **Paso 5** | Despliegue Automatizado en Hyper-V Gen2 | `& "scripts\Testing\New-TestVM-HyperV.cmd"` | VM aprovisionada e instalación UEFI completada |
| **Paso 6** | Verificación de la Suite en Vivo en el SO | `& "scripts\GUI\Lanzar-romanOS-ControlCenter.cmd"` | Control Center operativo en sus 5 subsistemas |
| **Paso 7** | Certificación Repo-Wide Final | `& "scripts\Testing\Invoke-RomanOSHarness.ps1"` | 14/14 PASS (`ExitCode = 0`), Git 100% limpio |
