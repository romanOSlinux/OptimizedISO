# PLAN-0165: Marco de Verificación Avanzada, Segura y Protocolo de Pruebas Guiadas por Subsistemas

**Fecha:** 2026-10-30  
**Estado:** EN PROGRESO  
**Ámbito:** Repo-wide (romanOS Control Center, Módulos Core, SSOT y Arnés de Certificación)  
**Marco de Gobernanza:** `.agents/AGENTS.md` (Reglas 0 a 21) | `CONSTRAINTS.md` (L1 a L4) | Skills `holistic-audit`, `powershell-windows`, `iso-security-hardening`

---

## 1. Declaración de Misión y Filosofía del Proyecto

### ¿Para qué existe romanOS / OptimizedISO?
romanOS no es un script informal de debloat ni una ISO recortada destructiva (*Tiny11*). Es un **entorno operativo industrial de alto rendimiento** concebido para:
1. **Gamers Competitivos y Sim-Racers:** Minimizar el retraso de entrada (*input lag*), la latencia del kernel (*DPC/ISR*), la variación de fotogramas (*1% Low FPS*) y el *jitter* de red.
2. **Workstations (Creadores, Streamers y Desarrolladores):** Máxima entrega de potencia sostenida de CPU/GPU y almacenamiento sin procesos parásitos de telemetría, garantizando estabilidad total 24/7 sin pantallas azules.
3. **Power Users y SysAdmins:** Un Windows 11 moderno (24H2/25H2/26H2) despojado de publicidad y bloatware corporativo, pero **100% compatible con drivers oficiales WHQL, actualizaciones de seguridad y motores Anti-Cheat a nivel de Kernel Ring-0 (Vanguard, EAC, BattlEye, FACEIT)**.

### Filosofía Operativa
* **Cero Suposiciones y Cero Placebos:** Toda política o tweak debe respaldarse en especificaciones oficiales primarias (Microsoft Learn, Intel SDM, AMD PPR, arquitectura WDDM y RFCs de IETF).
* **Conciencia de Silicio (Hardware-Awareness):** La optimización se adapta a la topología física detectada en caliente (Intel híbrido vs AMD X3D; APU integrada vs GPU dedicada; NVMe DirectStorage vs HDD mecánico; Ethernet vs Wi-Fi).
* **Fail-Visible (CWE-390):** Jamás silenciar errores ni usar capturas vacías; reportar fallos y propiedades de hardware no publicitadas con claridad técnica.
* **Inviolabilidad y Reversibilidad:** Mantener mitigaciones de seguridad obligatorias y permitir la reversión de cualquier ajuste en 1-clic.

---

## 2. Los 5 Vectores de Verificación Técnica Profunda

Toda prueba guiada en este plan somete al script a los siguientes cinco filtros:

```
[VECTOR 1] EFICACIA REAL (D3)        -> Medir empíricamente el impacto (milisegundos, MB, RTT, DPC).
[VECTOR 2] SEGURIDAD RING-0          -> Cero conflictos con Anti-Cheats (Vanguard, EAC) y drivers WHQL.
[VECTOR 3] HARDWARE-AWARE            -> Lógica polimórfica según silicio, memoria, almacenamiento y red.
[VECTOR 4] FAIL-VISIBLE (CWE-390)    -> Manejo estricto de excepciones; cero fallos silenciosos.
[VECTOR 5] TRIPLE ENTORNO            -> Mocks en memoria -> Host físico en vivo -> Despliegue en VM.
```

---

## 3. Hoja de Ruta: Batería de Pruebas Guiadas Paso a Paso

El proceso de verificación se estructura en **5 Subsistemas Modulares**, guiados secuencialmente por el agente:

```mermaid
flowchart LR
    S1["Subsistema 1: Red y Latencia"] --> S2["Subsistema 2: Silicio y CPU"]
    S2 --> S3["Subsistema 3: RAM, GPU y Shaders"]
    S3 --> S4["Subsistema 4: Almacenamiento y BypassIO"]
    S4 --> S5["Subsistema 5: Kernel y Anti-Cheat"]
```

---

### SUBSISTEMA 1: Pila de Red, Latencia y Sincronización Multi-Interfaz
* **Módulos bajo prueba:**
  - `scripts/Modules/Win11-Network-Diagnostics-Optimizer.ps1`
  - `scripts/GUI/romanOS-ControlCenter.ps1` (Panel Red & Latencia)
* **Objetivos de Verificación Guiada:**
  1. **Aislamiento Físico de Interfaces:** Comprobar que adaptadores Ethernet (802.3) y Wi-Fi (802.11) reciban únicamente los ajustes que sus respectivos drivers y hardware soportan (ej. omitir Green Ethernet en Wi-Fi).
  2. **Benchmark RTT DNS Empírico:** Ejecutar sondeo en tiempo real contra los 4 grandes resolutores mundiales y certificar la latencia física real en el host.
  3. **Conmutación 1-Clic Sincronizada:** Asignar un perfil DNS (ej. Google 5 ms / Quad9 5.3 ms) y verificar que ambas interfaces activas queden unificadas sin causar *configuration drift*.
  4. **Fail-Visible en Propiedades de Hardware:** Certificar que propiedades no publicitadas por el chip de red (ej. Flow Control o UDPRSC) sean reportadas como *"No soportado por hardware (omitido)"* sin arrojar errores falsos.
  5. **Reversibilidad:** Restauración instantánea a configuración dinámica DHCP.

---

### SUBSISTEMA 2: Silicio, Planificador y CPU Multi-Hardware
* **Módulos bajo prueba:**
  - `scripts/Core/Hardware-Engine.ps1`
  - `scripts/Modules/Optimize-CpuSilicon.ps1`
  - `scripts/Modules/Switch-GameDevMode.ps1`
* **Objetivos de Verificación Guiada:**
  1. **Telemetría de Silicio en Frío:** Inspeccionar con `Get-HostTelemetry.ps1` y `Hardware-Engine.ps1` la detección del procesador (fabricante, conteo de núcleos, topología híbrida big.LITTLE vs simétrica vs AMD Dual-CCD 3D V-Cache).
  2. **Invariante de Planificador (`Win32PrioritySeparation`):** Verificar que el script **no fuerce un quantum estático `38 (0x26)`** en CPUs heterogéneas, protegiendo *Intel Thread Director* y *AMD CPPC*.
  3. **Conmutador Dinámico Modo Juego vs Modo Dev/Normal:** Probar la conmutación en caliente de prioridades de procesos multimedia y de juegos (`MMCSS`), verificando que los registros BCD y directivas vuelvan a su estado nominal al salir.
  4. **Certificación por Mocks Sintéticos:** Ejecutar `scripts/Testing/Test-CpuSiliconTopologyMocks.ps1` para simular silicio ajeno al host y comprobar que el algoritmo responda correctamente.

---

### SUBSISTEMA 3: Memoria RAM, VRAM de GPU y Caché de Shaders
* **Módulos bajo prueba:**
  - `scripts/Modules/Optimize-ProcessMemory.ps1`
  - `scripts/Modules/Optimize-GamingAndApps.ps1`
  - `scripts/Modules/Invoke-WindowsMaintenance.ps1`
* **Objetivos de Verificación Guiada:**
  1. **Poda Quirúrgica de Working Set (Sin Placebos de RAM):** Ejecutar `Optimize-ProcessMemory.ps1` contra procesos en segundo plano comprobando que se consuma la API oficial `EmptyWorkingSet` de `psapi.dll`, liberando memoria física sin expulsar páginas del kernel ni generar tirones de disco.
  2. **Detección de Topología de GPU:** Distinguir entre gráficos integrados (APU/UMA) y tarjeta dedicada PCIe (dGPU).
  3. **Invariante de Memoria Compartida:** Asegurar que `LargeSystemCache = 0` estricto se mantenga en configuraciones con gráficos integrados para no ahogar el búfer de VRAM.
  4. **Purga Multi-Vendor de Shaders:** Validar la limpieza selectiva de cachés de compilación DirectX/Vulkan en las rutas oficiales de los 3 fabricantes: NVIDIA (`GLCache`, `NV_Cache`), AMD (`GLCache`) e Intel (`ShaderCache`, `IGC`), sin tocar archivos bloqueados en uso por juegos en ejecución.

---

### SUBSISTEMA 4: Almacenamiento, DirectStorage y Sistema de Archivos
* **Módulos bajo prueba:**
  - `scripts/Core/Test-StorageStackBypassIO.ps1`
  - `scripts/Modules/Invoke-WindowsMaintenance.ps1`
  - `scripts/Core/Policy-Engine.ps1`
* **Objetivos de Verificación Guiada:**
  1. **Detección Volumen por Volumen:** Clasificar cada unidad de disco conectada (`NVMe`, `SATA SSD`, `HDD Mecánico`).
  2. **Compatibilidad DirectStorage BypassIO:** Ejecutar el diagnóstico de la pila de almacenamiento para comprobar si el controlador NVMe y los controladores de filtro (antivirus/cifrado) admiten el canal de bypass de alta velocidad para juegos de última generación.
  3. **Protección de Discos Mecánicos:** Comprobar que directivas de deshabilitación de indexación no se apliquen globalmente si se detecta al menos un disco mecánico conectado.
  4. **Mantenimiento Seguro de Almacenamiento:** Ejecución de TRIM optimizado sin forzar desfragmentación en SSDs.

---

### SUBSISTEMA 5: Ciberseguridad, Integridad de Kernel y Compatibilidad Ring-0
* **Módulos bajo prueba:**
  - `scripts/Core/Test-AntiCheatCompatibility.ps1`
  - `scripts/Core/Test-SupplyChainIntegrity.ps1`
  - `scripts/Modules/Desktop-Helpers.ps1`
* **Objetivos de Verificación Guiada:**
  1. **Invariantes de Ciberseguridad Ring-0:** Certificar la presencia activa de `VulnerableDriverBlocklistEnable = 1` y protección LSA (`RunAsPPL = 1`).
  2. **Matriz de Compatibilidad Anti-Cheat:** Comprobar que las optimizaciones del SSOT no interfieran con los 5 motores anti-trampas de referencia (*Riot Vanguard*, *Easy Anti-Cheat*, *BattlEye*, *Ricochet*, *FACEIT*).
  3. **Conmutadores de Seguridad en Caliente (Desktop Helpers):** Validar la conmutación segura y aislada de los helpers (`Toggle-Defender`, `Toggle-VBS-CoreIsolation`, `Toggle-Recall`, `Toggle-WindowsUpdate`), asegurando que no dejen llaves huérfanas ni corrompan el arranque.
  4. **Reversibilidad y Salud General:** Ejecutar el harness repo-wide final certificando cero regresiones.

---

## 4. Dinámica de Ejecución de la Prueba Guiada

Para cada subsistema:
1. **Paso A (Inspección y Diagnóstico):** El agente ejecuta la introspección del subsistema en el host y reporta la telemetría real (datos crudos, latencias, estados de registro).
2. **Paso B (Ejecución de la Optimización / Prueba):** El agente invoca el módulo o función correspondiente con trazabilidad completa.
3. **Paso C (Verificación de Eficacia y Seguridad):** Se contrastan las métricas antes/después y se certifica la ausencia de fallos silenciosos y la preservación de invariantes de hardware.
4. **Paso D (Confirmación y Conclusión del Subsistema):** El agente entrega el reporte del subsistema con el veredicto técnico y avanza de forma guiada al siguiente.
