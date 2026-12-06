# romanOS v4.0 Universal

> **Adaptive Windows 11 Optimization, Low-Latency Gaming, Security Hardening & Unattended ISO Engineering Suite — Bilingual (`EN` / `ES`) & Hardware-Aware.**

[🇪🇸 Leer en Español (README.es.md)](README.es.md)

[![Lint & Validate](https://github.com/romanOSlinux/OptimizedISO/actions/workflows/lint.yml/badge.svg)](https://github.com/romanOSlinux/OptimizedISO/actions/workflows/lint.yml)
[![Latest Release](https://img.shields.io/github/v/release/romanOSlinux/OptimizedISO?color=blue&label=Release)](https://github.com/romanOSlinux/OptimizedISO/releases/latest)
[![PowerShell 5.1 & 7+](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-blue.svg)](https://microsoft.com/powershell)
[![Bilingual UI](https://img.shields.io/badge/UI-English%20%7C%20Espa%C3%B1ol-00E5FF.svg)](locales/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

---

## Quick Start (1-Click)

### Option A — Web 1-Liner (No Download Required)
Open PowerShell on Windows 11 and run:
```powershell
irm https://raw.githubusercontent.com/romanOSlinux/OptimizedISO/main/romanOS.ps1 | iex
```
*(Legacy URL `Lanzar-romanOS.ps1` remains supported via a 5-line ASCII compatibility shim — zero HTTP 404 errors.)*

### Option B — Local / Portable USB (Offline)
- Double-click **`Start-romanOS-ControlCenter.cmd`** to launch **romanOS Control Center** (Live OS Optimization, Game Mode, Maintenance, Security, Diagnostics).
- Double-click **`Start-romanOS-Studio.cmd`** to launch **romanOS Studio** (Unattended Windows 11 ISO Factory, Offline WIM Servicing & Hyper-V Gen2 Validation).
- Switch interface language live at any time between **English (`EN`)** and **Español (`ES`)** directly from the top header bar (backed by `locales/en-US.json` and `locales/es-ES.json`).

---

## Clean Domain Architecture (`romanOS` v4.0)

Consolidated from `153` scattered files down to **`39` primary executables (`-74%`)** with 100% English ASCII source code (`UTF-8 BOM` for Windows PowerShell 5.1 safety, pure ASCII `No-BOM` for web bootstrappers) and decoupled bilingual UI dictionaries:

```text
OptimizedISO/
├── romanOS.ps1                         # Universal Tri-Modal Bootstrapper (Pure ASCII No-BOM)
├── Lanzar-romanOS.ps1                  # 5-line compatibility shim -> romanOS.ps1
├── Start-romanOS-ControlCenter.cmd     # 1-Click Control Center launcher (-STA + UAC)
├── Start-romanOS-Studio.cmd            # 1-Click Studio ISO Factory launcher (-STA + UAC)
├── locales/                            # Decoupled i18n JSON dictionaries (en-US, es-ES)
├── presets/                            # ISO build presets (Gaming, Workstation, Studio)
└── scripts/
    ├── Core/                           # 6 SSOT engines: Policy, Hardware, Locale, UI, WimLib, Sysinternals
    ├── App/                            # 2 Bilingual WPF apps: ControlCenter.ps1, Studio.ps1
    ├── Modules/                        # 11 Cohesive 1-click operational modules
    ├── Builder/                        # 6 Clean ISO/WIM factory scripts
    └── Testing/                        # 8 Consolidated verification suites + HyperV/ VM validators
```

### The 11 Canonical Modules (`scripts/Modules/`)

| Module | 1-Click Capability |
| :--- | :--- |
| **`Invoke-RomanOSOptimize.ps1`** | Hardware-aware Debloat, SSOT Policy Sync, Browser GPOs (Edge/Chrome/Brave/Firefox), Startup Cleanup, Gaming Apps & Context Menus. |
| **`Invoke-RomanOSGameMode.ps1`** | Adaptive Game Mode: Hyper-V/ETW pause, polymorphic CPU Silicon EPP/Unpark, integrated safe RAM trim (`psapi.dll`), PCIe MSI-X IRQ steering & symmetric restore. |
| **`Invoke-RomanOSAudit.ps1`** | Read-only compliance audit across SSOT policies, browsers, storage BypassIO, kernel timer resolution, service drift & RAM/disk footprint. |
| **`Invoke-RomanOSMaintenance.ps1`** | Temp & GPU shader cleanup, SSD-only TRIM, WinSxS cleanup, DISM/SFC repair & pending Windows Update queue purge. |
| **`Invoke-RomanOSSecurity.ps1`** | Gaming-safe Defender ASR hardening, LSA `RunAsPPL`, Vulnerable Driver Blocklist, TPM 2.0 & 5 Ring-0 Anti-Cheat certifications (Vanguard, EAC, BattlEye, Ricochet, FACEIT). |
| **`Invoke-RomanOSNetwork.ps1`** | NDIS 6.85+ offload/RSS/UDP-RSC audit, TCP/IP CUBIC & ECN tuning, DNS benchmark & encrypted DoH setup. |
| **`Invoke-RomanOSTelemetry.ps1`** | Locale-agnostic CIM DPC/ISR latency profiler, kernel timer query, thermal zones & wake-timer diagnostics. |
| **`Set-RomanOSFeature.ps1`** | Universal 1-click switcher for Windows Update, Defender, Bluetooth, Printing, SMB Sharing, VBS/Core Isolation, Recall & Feature Update Deferral. |
| **`Invoke-RomanOSDrivers.ps1`** | WHQL host driver backup (`Export-WindowsDriver`), semantic DriverStore cleanup & critical Intel VMD / VirtIO storage driver downloader. |
| **`Invoke-RomanOSSnapshot.ps1`** | Transactional registry/service/power checkpoints + optional VSS System Restore & ZIP export/import. |
| **`Invoke-RomanOSWorkspace.ps1`** | Curated WinGet app profiles, disposable Windows Sandbox `.wsb` builder, host diagnostics & user profile migration. |

---

## Verification & Quality Gates

Run the complete 5-tier cold Windows PowerShell 5.1 certification harness:
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Testing\Test-PreFlightEnvironment.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\Testing\Invoke-RomanOSHarness.ps1
```
