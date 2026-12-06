# romanOS v4.0 Universal

> **Suite adaptativa de optimización para Windows 11, Modo Juego de baja latencia, endurecimiento seguro y fábrica de ISOs desatendidas — Interfaz Bilingüe (`EN` / `ES`) y Topología Hardware-Aware.**

[🇺🇸 Read in English (README.md)](README.md)

[![Lint & Validate](https://github.com/romanOSlinux/OptimizedISO/actions/workflows/lint.yml/badge.svg)](https://github.com/romanOSlinux/OptimizedISO/actions/workflows/lint.yml)
[![Latest Release](https://img.shields.io/github/v/release/romanOSlinux/OptimizedISO?color=blue&label=Release)](https://github.com/romanOSlinux/OptimizedISO/releases/latest)
[![PowerShell 5.1 & 7+](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-blue.svg)](https://microsoft.com/powershell)
[![Interfaz Bilingüe](https://img.shields.io/badge/UI-English%20%7C%20Espa%C3%B1ol-00E5FF.svg)](locales/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

---

## Inicio Rápido en 1 Clic

### Opción A — Web 1-Liner (Sin Descarga Previa)
Abre PowerShell en Windows 11 y ejecuta:
```powershell
irm https://raw.githubusercontent.com/romanOSlinux/OptimizedISO/main/romanOS.ps1 | iex
```
*(La URL anterior `Lanzar-romanOS.ps1` sigue funcionando mediante un shim retrocompatible de 5 líneas — cero errores HTTP 404.)*

### Opción B — Local / USB Portable (Offline)
- Haz doble clic en **`Start-romanOS-ControlCenter.cmd`** para abrir **romanOS Control Center** (Optimización en vivo, Modo Juego, Mantenimiento, Seguridad y Diagnóstico).
- Haz doble clic en **`Start-romanOS-Studio.cmd`** para abrir **romanOS Studio** (Fábrica de ISOs desatendidas Windows 11, Servicing WIM offline y validación en Hyper-V Gen2).
- Cambia el idioma de la interfaz en vivo entre **Español (`ES`)** e **Inglés (`EN`)** directamente desde la barra superior (respaldado por `locales/es-ES.json` y `locales/en-US.json`).

---

## Arquitectura Limpia por Dominios (`romanOS` v4.0)

Consolidado de `153` archivos dispersos a **`39` ejecutables principales (`-74%`)**, con código fuente 100% Inglés ASCII (`UTF-8 BOM` para máxima fiabilidad en Windows PowerShell 5.1 y ASCII puro `No-BOM` en lanzadores web) y capa visual bilingüe desacoplada:

```text
OptimizedISO/
├── romanOS.ps1                         # Lanzador Universal Tri-Modal (ASCII puro No-BOM)
├── Lanzar-romanOS.ps1                  # Shim retrocompatible de 5 líneas -> romanOS.ps1
├── Start-romanOS-ControlCenter.cmd     # Lanzador 1-Clic de Control Center (-STA + UAC)
├── Start-romanOS-Studio.cmd            # Lanzador 1-Clic de Studio ISO Factory (-STA + UAC)
├── locales/                            # Diccionarios i18n desacoplados (en-US.json, es-ES.json)
├── presets/                            # Perfiles de compilación ISO (Gaming, Workstation, Studio)
└── scripts/
    ├── Core/                           # 6 Motores SSOT: Policy, Hardware, Locale, UI, WimLib, Sysinternals
    ├── App/                            # 2 Apps WPF bilingües: ControlCenter.ps1, Studio.ps1
    ├── Modules/                        # 11 Módulos cohesivos de acción 1-clic
    ├── Builder/                        # 6 Scripts limpios de Fábrica de ISOs / WIM
    └── Testing/                        # 8 Suites consolidadas de verificación + validadores HyperV/
```

### Los 11 Módulos Canónicos (`scripts/Modules/`)

| Módulo | Acción Integrada 1-Clic |
| :--- | :--- |
| **`Invoke-RomanOSOptimize.ps1`** | Debloat adaptativo al hardware, sincronización SSOT, GPOs de navegadores (Edge/Chrome/Brave/Firefox), limpieza de inicio, apps gaming y menús contextuales. |
| **`Invoke-RomanOSGameMode.ps1`** | Modo Juego adaptativo: pausa de Hyper-V/ETW, calibración de silicio EPP/Unpark, poda segura de RAM integrada (`psapi.dll`), PCIe MSI-X IRQ y restauración simétrica. |
| **`Invoke-RomanOSAudit.ps1`** | Auditoría de solo lectura: catálogo SSOT, navegadores, BypassIO en discos, temporizador del kernel, deriva de servicios y huella de RAM/disco. |
| **`Invoke-RomanOSMaintenance.ps1`** | Limpieza de temporales y shaders GPU, TRIM exclusivo en SSD/NVMe, limpieza WinSxS, reparación DISM/SFC y purga de cola pendiente de Windows Update. |
| **`Invoke-RomanOSSecurity.ps1`** | Hardening gaming-safe con reglas ASR de Defender, LSA `RunAsPPL`, bloqueo de drivers vulnerables, TPM 2.0 y certificación de 5 Anti-Cheats Ring-0 (Vanguard, EAC, BattlEye, Ricochet, FACEIT). |
| **`Invoke-RomanOSNetwork.ps1`** | Auditoría NDIS 6.85+ (Offloads/RSS/UDP-RSC), optimización TCP/IP CUBIC + ECN, benchmark DNS y configuración DoH cifrada. |
| **`Invoke-RomanOSTelemetry.ps1`** | Profiler de latencia DPC/ISR vía CIM agnóstico de idioma, reloj del kernel, zonas térmicas y auditoría de wake timers. |
| **`Set-RomanOSFeature.ps1`** | Conmutador universal 1-clic para Windows Update, Defender, Bluetooth, Impresión, Compartir Archivos SMB, VBS/Core Isolation, Recall y aplazamiento de versiones mayores. |
| **`Invoke-RomanOSDrivers.ps1`** | Respaldo WHQL de controladores del host, limpieza semántica de DriverStore y descarga de drivers críticos Intel VMD / VirtIO. |
| **`Invoke-RomanOSSnapshot.ps1`** | Instantáneas transaccionales de registro/servicios/energía + soporte VSS y exportación/importación ZIP. |
| **`Invoke-RomanOSWorkspace.ps1`** | Perfiles curados de apps con WinGet, generador desechable Windows Sandbox (`.wsb`), diagnóstico de host y migración de perfil de usuario. |

---

## Certificación y Pruebas Automatizadas

Ejecuta el arnés completo de 5 niveles en frío con Windows PowerShell 5.1:
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Testing\Test-PreFlightEnvironment.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Testing\Invoke-RomanOSHarness.ps1
```
