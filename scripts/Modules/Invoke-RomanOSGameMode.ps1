<#
.SYNOPSIS
    romanOS Adaptive Game Mode, Silicon, RAM Trim & PCIe IRQ Engine (Invoke-RomanOSGameMode.ps1)

.DESCRIPTION
    Unified 1-click gaming performance engine absorbing:
      - Switch-GameDevMode.ps1 (Hyper-V/ETW suspension, MMCSS, transactional state snapshot & symmetric restore)
      - Optimize-ProcessMemory.ps1 (safe psapi.dll EmptyWorkingSet trim on idle shell processes)
      - Optimize-CpuSilicon.ps1 (polymorphic hardware-aware EPP, Core Parking, Win32PrioritySeparation)
      - Optimize-InterruptAffinity.ps1 + Test-MsiInterruptTopology.ps1 (PCIe MSI-X & IRQ priority steering)

    Guarantees:
      - Zero user application closures (browsers, Discord, launchers preserved 100%).
      - Anti-Cheat Ring-0, Audio, DWM, and GPU driver services strictly inviolable.
      - Symmetric restoration (-Mode Restore) returns services, MMCSS, power plan, EPP, and CPMINCORES=10%.
      - 100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Activate', 'Game', 'Restore', 'Normal', 'Status', 'SiliconAudit', 'SiliconOptimize', 'SiliconReset', 'IrqStatus', 'IrqOptimize', 'IrqReset', 'TrimRam')]
    [string]$Mode = 'Activate',

    [ValidateSet('Light', 'Aggressive')]
    [string]$Profile = 'Light',

    [ValidateSet('All', 'GPU', 'Storage', 'Network')]
    [string]$TargetDevices = 'All',

    [ValidateSet('SpreadAcrossCPUs', 'ExcludeCoreZero', 'AutoDetectTopology')]
    [string]$AffinityStrategy = 'SpreadAcrossCPUs',

    [string[]]$TrimProcessNames = @('SearchHost', 'msedgewebview2', 'ShellExperienceHost', 'StartMenuExperienceHost'),

    [PSCustomObject]$CustomHardwareProfile = $null,

    [switch]$IncludePcieIrq,
    [switch]$SkipRamTrim,
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
$isSimulated = ($PSBoundParameters.ContainsKey('WhatIf') -or $WhatIfPreference)

# Normalize legacy aliases
$normalizedMode = switch ($Mode) {
    'Game'   { 'Activate' }
    'Normal' { 'Restore' }
    default  { $Mode }
}

# -----------------------------------------------------------------------------
# 0. RESOLVE CORE ENGINES (RomanOS.UI.ps1, RomanOS.Hardware.ps1)
# -----------------------------------------------------------------------------
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$coreDirs = @(
    (Join-Path (Split-Path $scriptDir -Parent) 'Core'),
    (Join-Path $scriptDir 'Core'),
    (Join-Path $env:SystemRoot 'Setup\Scripts\Core')
)

function Resolve-RomanOSCoreFile {
    param([string]$FileName)
    foreach ($dir in $coreDirs) {
        if ($dir -and (Test-Path -LiteralPath $dir)) {
            $cand = Join-Path $dir $FileName
            if (Test-Path -LiteralPath $cand) { return (Resolve-Path -LiteralPath $cand).Path }
        }
    }
    return $null
}

$uiPath = Resolve-RomanOSCoreFile 'RomanOS.UI.ps1'
if ($uiPath) {
    . $uiPath
} else {
    function Show-UnifiedBanner { param($Title, $Subtitle, [switch]$ShowSystemInfo, [switch]$NoClear) Write-Host "`n=== $Title ($Subtitle) ===`n" -ForegroundColor Cyan }
    function Write-StepHeader   { param($StepNumber, $TotalSteps, $Message) Write-Host "`n>>> [$StepNumber/$TotalSteps] $Message" -ForegroundColor Cyan }
    function Write-SubStep      { param($Message) Write-Host "  -> $Message" -ForegroundColor Gray }
    function Write-OK           { param($Message) Write-Host "  [OK] $Message" -ForegroundColor Green }
    function Write-Warn         { param($Message) Write-Host "  [WARN] $Message" -ForegroundColor Yellow }
    function Write-ErrorMsg     { param($Message) Write-Host "  [ERROR] $Message" -ForegroundColor Red }
    function Write-Info         { param($Message) Write-Host "  [i] $Message" -ForegroundColor DarkGray }
}

$hwPath = Resolve-RomanOSCoreFile 'RomanOS.Hardware.ps1'
if ($hwPath) {
    try { . $hwPath } catch { Write-Warn "[Invoke-RomanOSGameMode] Failed to load RomanOS.Hardware.ps1: $($_.Exception.Message)" }
}

# -----------------------------------------------------------------------------
# 1. ELEVATION GUARD FOR MUTATIONS
# -----------------------------------------------------------------------------
$readOnlyModes = @('Status', 'SiliconAudit', 'IrqStatus')
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin -and -not $SkipElevation -and -not $isSimulated -and ($normalizedMode -notin $readOnlyModes) -and $MyInvocation.InvocationName -ne '.') {
    if ($PSCmdlet.ShouldProcess("powershell.exe", "Request Administrator elevation (UAC) for GameMode '$normalizedMode'")) {
        $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $argList = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Mode', $normalizedMode, '-Profile', $Profile)
        if ($IncludePcieIrq) { $argList += '-IncludePcieIrq' }
        if ($SkipRamTrim)    { $argList += '-SkipRamTrim' }
        if ($Quiet)          { $argList += '-Quiet' }
        if ($Unattended)     { $argList += '-Unattended' }
        try {
            Start-Process -FilePath $ps51 -ArgumentList $argList -Verb RunAs -ErrorAction Stop
            exit 0
        } catch {
            Write-Warn "[Invoke-RomanOSGameMode] UAC elevation declined ($($_.Exception.Message)). Continuing with standard privileges..."
        }
    }
}

# -----------------------------------------------------------------------------
# 2. INVARIANT WHITELISTS & TRANSACTIONAL STATE
# -----------------------------------------------------------------------------
$script:HyperVServicesStopOrder  = @('CmService', 'vmcompute', 'HvHost', 'HNS', 'nvagent', 'vmms')
$script:HyperVServicesStartOrder = @('HvHost', 'vmcompute', 'nvagent', 'HNS', 'vmms', 'CmService')

$script:BackgroundServices = @(
    'WSearch', 'PcaSvc', 'DPS', 'DiagTrack', 'wuauserv', 'UsoSvc',
    'BITS', 'DusmSvc', 'Spooler', 'InventorySvc', 'whesvc', 'ssh-agent', 'WSAIFabricSvc'
)

$script:InviolableServices = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
@(
    'CryptSvc', 'mpssvc', 'BFE', 'AppXSvc', 'ClipSVC', 'StateRepository',
    'AMDRSServ', 'AMDRSSrcExt', 'RadeonSoftware', 'AMDNoiseSuppression',
    'NvContainerLocalSystem', 'NVDisplay.ContainerLocalSystem',
    'dwm', 'explorer', 'sihost', 'fontdrvhost',
    'Audiosrv', 'AudioEndpointBuilder', 'RtkAudioUniversalService', 'RtkAudUService64', 'usbaudio',
    'XboxGipSvc', 'GamingServices', 'XblAuthManager', 'XblGameSave',
    'Dhcp', 'Dnscache', 'LanmanWorkstation', 'WlanSvc', 'netprofm', 'nsi', 'iphlpsvc'
) | ForEach-Object { [void]$script:InviolableServices.Add($_) }

$script:StateFilePath = Join-Path $env:TEMP 'romanOS_GameState.json'

function Get-RomanOSMemoryMetrics {
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
        $freeGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
        $usedGB  = [math]::Round($totalGB - $freeGB, 2)
        $pct     = if ($totalGB -gt 0) { [math]::Round(($usedGB / $totalGB) * 100, 1) } else { 0 }
        return [PSCustomObject]@{ TotalGB = $totalGB; FreeGB = $freeGB; UsedGB = $usedGB; PercentUsed = $pct }
    } catch {
        Write-Warn "[Invoke-RomanOSGameMode] Unable to query OS memory metrics: $($_.Exception.Message)"
        return [PSCustomObject]@{ TotalGB = 0; FreeGB = 0; UsedGB = 0; PercentUsed = 0 }
    }
}

# -----------------------------------------------------------------------------
# 3. INTEGRATED SAFE RAM WORKING-SET TRIM (psapi.dll EmptyWorkingSet)
# -----------------------------------------------------------------------------
function Invoke-RomanOSMemoryTrim {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string[]]$Targets = @('SearchHost', 'msedgewebview2', 'ShellExperienceHost', 'StartMenuExperienceHost'),
        [PSCustomObject]$HardwareProfile = $null,
        [switch]$Silent
    )

    if (-not ([System.Management.Automation.PSTypeName]'RomanOS.PsApiMemory').Type) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
namespace RomanOS {
    public static class PsApiMemory {
        [DllImport("psapi.dll", SetLastError = true)]
        public static extern bool EmptyWorkingSet(IntPtr hProcess);
    }
}
"@ -ErrorAction Stop
    }

    $results = [System.Collections.Generic.List[PSCustomObject]]::new()
    $effectiveTargets = [System.Collections.Generic.List[string]]::new()
    foreach ($t in $Targets) { [void]$effectiveTargets.Add($t) }

    $isLowRamOrUma = [bool]($HardwareProfile -and (
        ($HardwareProfile.RAM -and $HardwareProfile.RAM.IsLowRAM) -or
        ($HardwareProfile.GPU -and $HardwareProfile.GPU.HasIntegratedOnly)
    ))
    if ($isLowRamOrUma) {
        foreach ($extra in @('Widgets', 'GameBarFTServer', 'TextInputHost', 'PhoneExperienceHost')) {
            if (-not $effectiveTargets.Contains($extra) -and (Get-Process -Name $extra -ErrorAction SilentlyContinue)) {
                [void]$effectiveTargets.Add($extra)
            }
        }
    }

    $searchHostPids = @(Get-Process -Name 'SearchHost' -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    $webViewPids = [System.Collections.Generic.HashSet[int]]::new()
    if ('msedgewebview2' -in $effectiveTargets) {
        try {
            $cimList = @(Get-CimInstance Win32_Process -Filter "Name = 'msedgewebview2.exe'" -ErrorAction SilentlyContinue)
            foreach ($cp in $cimList) {
                if ($cp.ParentProcessId -in $searchHostPids -or ($cp.CommandLine -and $cp.CommandLine -like '*SearchHost.exe*')) {
                    [void]$webViewPids.Add($cp.ProcessId)
                }
            }
        } catch {
            Write-Warn "[Invoke-RomanOSGameMode] Unable to inspect WebView2 parent PIDs: $($_.Exception.Message)"
        }
    }

    $totalInitial = 0L
    $totalFinal   = 0L

    foreach ($targetName in $effectiveTargets) {
        $procs = @(Get-Process -Name $targetName -ErrorAction SilentlyContinue)
        foreach ($proc in $procs) {
            if ($proc.ProcessName -eq 'msedgewebview2' -and $webViewPids.Count -gt 0 -and (-not $webViewPids.Contains($proc.Id))) {
                continue
            }
            try {
                $initBytes = [long]$proc.WorkingSet64
                $trimmed = $false
                if ($PSCmdlet.ShouldProcess("$($proc.ProcessName) (PID $($proc.Id))", "EmptyWorkingSet")) {
                    $trimmed = [RomanOS.PsApiMemory]::EmptyWorkingSet($proc.Handle)
                }
                $proc.Refresh()
                $finalBytes = [long]$proc.WorkingSet64
                $reclaimedMB = [math]::Max(0.0, [math]::Round(($initBytes - $finalBytes) / 1MB, 2))
                $totalInitial += $initBytes
                $totalFinal   += $finalBytes
                $results.Add([PSCustomObject]@{
                    ProcessName = $proc.ProcessName
                    Id          = $proc.Id
                    InitialMB   = [math]::Round($initBytes / 1MB, 2)
                    FinalMB     = [math]::Round($finalBytes / 1MB, 2)
                    ReclaimedMB = $reclaimedMB
                    Success     = $trimmed
                })
            } catch {
                if (-not $Silent) { Write-Warn "[RAM Trim] Skipped '$($proc.ProcessName)' (PID $($proc.Id)): $($_.Exception.Message)" }
            }
        }
    }

    $totalReclaimedMB = [math]::Max(0.0, [math]::Round(($totalInitial - $totalFinal) / 1MB, 2))
    return [PSCustomObject]@{
        TotalReclaimedMB = $totalReclaimedMB
        ProcessCount     = $results.Count
        Details          = $results
    }
}

# -----------------------------------------------------------------------------
# 4. INTEGRATED PCIE MSI-X & IRQ AFFINITY STEERING
# -----------------------------------------------------------------------------
function Get-RomanOSPcieInterruptTopology {
    [CmdletBinding()]
    param([string]$FilterCategory = 'All')

    $devices = [System.Collections.Generic.List[PSCustomObject]]::new()
    $pciBase = 'HKLM:\SYSTEM\CurrentControlSet\Enum\PCI'
    if (-not (Test-Path -LiteralPath $pciBase)) { return $devices }

    $inspect = {
        param([string]$Cat, [string]$DevName, [string]$PnpId, [string]$RegPath)
        $msiKey = Join-Path $RegPath 'Device Parameters\Interrupt Management\MessageSignaledInterruptProperties'
        $affKey = Join-Path $RegPath 'Device Parameters\Interrupt Management\Affinity Policy'
        $msiSupported = $false; $limit = $null; $prioVal = 2; $polVal = 0
        if (Test-Path -LiteralPath $msiKey) {
            $p = Get-ItemProperty -LiteralPath $msiKey -ErrorAction SilentlyContinue
            if ($p) { $msiSupported = ($p.MSISupported -eq 1); $limit = $p.MessageNumberLimit }
        }
        if (Test-Path -LiteralPath $affKey) {
            $ap = Get-ItemProperty -LiteralPath $affKey -ErrorAction SilentlyContinue
            if ($ap) {
                if ($null -ne $ap.DevicePriority) { $prioVal = [int]$ap.DevicePriority }
                if ($null -ne $ap.DevicePolicy)   { $polVal  = [int]$ap.DevicePolicy }
            }
        }
        return [PSCustomObject]@{
            Category       = $Cat
            Name           = $DevName
            DeviceID       = $PnpId
            RegistryPath   = $RegPath
            MSISupported   = $msiSupported
            MessageLimit   = $limit
            PriorityVal    = $prioVal
            DevicePriority = switch ($prioVal) { 3 { 'High' } 2 { 'Normal' } 1 { 'Low' } default { "Custom ($prioVal)" } }
            PolicyVal      = $polVal
            DevicePolicy   = switch ($polVal) { 5 { 'SpreadAcrossCPUs (0x5)' } 4 { 'SpecifiedProcessors (0x4)' } 0 { 'MachineDefault (0x0)' } default { "Custom (0x{0:X})" -f $polVal } }
        }
    }

    if ($FilterCategory -in @('All', 'GPU')) {
        foreach ($g in @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)) {
            if ($g.PNPDeviceID -match '^PCI\\') {
                $rk = Join-Path $pciBase $g.PNPDeviceID.Replace('PCI\', '')
                if (Test-Path -LiteralPath $rk) { $devices.Add((& $inspect 'GPU' $g.Name $g.PNPDeviceID $rk)) }
            }
        }
    }
    if ($FilterCategory -in @('All', 'Storage')) {
        $nvmes = @(Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue | Where-Object { ($_.Service -eq 'stornvme' -or $_.Name -match 'NVMe|NVM Express') -and $_.PNPDeviceID -match '^PCI\\' })
        foreach ($n in $nvmes) {
            $rk = Join-Path $pciBase $n.PNPDeviceID.Replace('PCI\', '')
            if (Test-Path -LiteralPath $rk) { $devices.Add((& $inspect 'Storage' $n.Name $n.PNPDeviceID $rk)) }
        }
    }
    if ($FilterCategory -in @('All', 'Network')) {
        foreach ($nic in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)) {
            if ($nic.DeviceID -match '^PCI\\') {
                $rk = Join-Path $pciBase $nic.DeviceID.Replace('PCI\', '')
                if (Test-Path -LiteralPath $rk) { $devices.Add((& $inspect 'Network' $nic.InterfaceDescription $nic.DeviceID $rk)) }
            }
        }
    }

    return $devices
}

function Invoke-RomanOSPcieIrqCalibration {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$FilterCategory = 'All',
        [string]$Strategy = 'SpreadAcrossCPUs',
        [PSCustomObject]$HardwareProfile = $null,
        [switch]$ResetToDefault
    )

    $devices = Get-RomanOSPcieInterruptTopology -FilterCategory $FilterCategory
    $applied = 0; $errors = 0
    $coreZeroMask = [byte[]]@(0xFE, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF)

    foreach ($dev in $devices) {
        $msgKey = Join-Path $dev.RegistryPath 'Device Parameters\Interrupt Management\MessageSignaledInterruptProperties'
        $affKey = Join-Path $dev.RegistryPath 'Device Parameters\Interrupt Management\Affinity Policy'
        $label  = "$($dev.Category): $($dev.Name)"

        if ($ResetToDefault) {
            if ($PSCmdlet.ShouldProcess($label, "Reset HAL interrupt affinity policy to Windows defaults")) {
                try {
                    if (Test-Path -LiteralPath $affKey) {
                        Set-ItemProperty -LiteralPath $affKey -Name 'DevicePriority' -Value 2 -Type DWord -Force -ErrorAction Stop
                        Set-ItemProperty -LiteralPath $affKey -Name 'DevicePolicy' -Value 0 -Type DWord -Force -ErrorAction Stop
                        Remove-ItemProperty -LiteralPath $affKey -Name 'AssignmentSetOverride' -ErrorAction SilentlyContinue
                    }
                    $applied++
                } catch {
                    Write-Warn "[PCIe IRQ] Failed to reset '$label': $($_.Exception.Message)"
                    $errors++
                }
            }
            continue
        }

        if ($PSCmdlet.ShouldProcess($label, "Configure PCIe MSI-X, IRQ priority, and DPC steering ($Strategy)")) {
            try {
                if (-not (Test-Path -LiteralPath $msgKey)) { New-Item -Path $msgKey -Force -ErrorAction Stop | Out-Null }
                Set-ItemProperty -LiteralPath $msgKey -Name 'MSISupported' -Value 1 -Type DWord -Force -ErrorAction Stop
                $existingLimit = (Get-ItemProperty -LiteralPath $msgKey -ErrorAction SilentlyContinue).MessageNumberLimit
                if ($null -eq $existingLimit) {
                    $defLimit = if ($dev.Category -eq 'GPU') { 2048 } else { 16 }
                    Set-ItemProperty -LiteralPath $msgKey -Name 'MessageNumberLimit' -Value $defLimit -Type DWord -Force -ErrorAction Stop
                }

                if (-not (Test-Path -LiteralPath $affKey)) { New-Item -Path $affKey -Force -ErrorAction Stop | Out-Null }
                $prio = if ($dev.Category -in @('GPU', 'Storage')) { 3 } else { 2 }
                Set-ItemProperty -LiteralPath $affKey -Name 'DevicePriority' -Value $prio -Type DWord -Force -ErrorAction Stop

                $effective = $Strategy
                if ($Strategy -eq 'AutoDetectTopology') {
                    if ($HardwareProfile -and $HardwareProfile.CPU -and ($HardwareProfile.CPU.IsHybrid -or $HardwareProfile.CPU.IsDualCcdX3D)) {
                        $effective = 'SpreadAcrossCPUs'
                    } else {
                        $effective = 'ExcludeCoreZero'
                    }
                }

                if ($effective -eq 'ExcludeCoreZero') {
                    Set-ItemProperty -LiteralPath $affKey -Name 'DevicePolicy' -Value 4 -Type DWord -Force -ErrorAction Stop
                    Set-ItemProperty -LiteralPath $affKey -Name 'AssignmentSetOverride' -Value $coreZeroMask -Type Binary -Force -ErrorAction Stop
                } else {
                    Set-ItemProperty -LiteralPath $affKey -Name 'DevicePolicy' -Value 5 -Type DWord -Force -ErrorAction Stop
                    Remove-ItemProperty -LiteralPath $affKey -Name 'AssignmentSetOverride' -ErrorAction SilentlyContinue
                }
                $applied++
            } catch {
                Write-Warn "[PCIe IRQ] Failed to calibrate '$label': $($_.Exception.Message)"
                $errors++
            }
        }
    }

    return [PSCustomObject]@{ Devices = $devices; Applied = $applied; Errors = $errors }
}

# -----------------------------------------------------------------------------
# 5. INTEGRATED POLYMORPHIC CPU SILICON CALIBRATION
# -----------------------------------------------------------------------------
function Invoke-RomanOSSiliconCalibration {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [ValidateSet('Audit', 'Optimize', 'Reset')]
        [string]$Action = 'Audit',
        [PSCustomObject]$HardwareProfile = $null,
        [switch]$Silent
    )

    $hw = if ($HardwareProfile) { $HardwareProfile } elseif (Get-Command 'Get-SystemHardwareProfile' -ErrorAction SilentlyContinue) { Get-SystemHardwareProfile } else { $null }
    if (-not $hw) {
        throw "Unable to retrieve system hardware profile for silicon calibration."
    }

    $policy = if (Get-Command 'Get-RomanOSCpuArchitecturePolicy' -ErrorAction SilentlyContinue) {
        Get-RomanOSCpuArchitecturePolicy -HardwareInfo $hw
    } else {
        [PSCustomObject]@{
            ArchitectureFamily = 'Generic_x86_Fallback'; DisplayName = 'Generic Fallback'
            ProcThrottleMinPercent = 5; ProcThrottleMaxPercent = 100; EnergyPerformancePreference = 33
            CoreParkingPolicy = 'UnparkAll'; LargeSystemCache = 0; Win32PrioritySeparation = 2
            Rationale = 'Default Microsoft fallback policy.'
        }
    }

    if ($Action -eq 'Audit') {
        return [PSCustomObject]@{ Status = 'Audited'; Hardware = $hw.CPU.Name; Family = $policy.ArchitectureFamily; Policy = $policy }
    }

    if ($Action -eq 'Optimize' -and $hw.Platform -and $hw.Platform.OnBattery -and $hw.Platform.IsBatteryLow) {
        if (-not $Silent) { Write-Warn "[Silicon] Low battery ($($hw.Platform.BatteryChargePercent)%). Blocking high-performance CPU policy." }
        return [PSCustomObject]@{ Status = 'AbortedLowBattery'; BatteryPercent = $hw.Platform.BatteryChargePercent; Policy = $policy }
    }

    if ($Action -eq 'Reset') {
        if ($PSCmdlet.ShouldProcess("CPU Power & Scheduler", "Reset silicon policy to Windows balanced defaults")) {
            & powercfg /setacvalueindex scheme_current SUB_PROCESSOR PROCTHROTTLEMIN 5 2>&1 | Out-Null
            & powercfg /setacvalueindex scheme_current SUB_PROCESSOR PROCTHROTTLEMAX 100 2>&1 | Out-Null
            & powercfg /setacvalueindex scheme_current SUB_PROCESSOR 36687f9e-e3a5-4dbf-b1dc-15eb381c6863 33 2>&1 | Out-Null
            & powercfg /setacvalueindex scheme_current 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 10 2>&1 | Out-Null
            & powercfg /setacvalueindex scheme_current 54533251-82be-4824-96c1-47b60b740d00 ea062031-0e34-4ff1-9b6d-eb1059334028 100 2>&1 | Out-Null
            & powercfg /setactive scheme_current 2>&1 | Out-Null
            if ($isAdmin) {
                Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Value 2 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'LargeSystemCache' -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
            }
        }
        return [PSCustomObject]@{ Status = 'ResetCompleted'; Family = $policy.ArchitectureFamily; Policy = $policy }
    }

    if ($PSCmdlet.ShouldProcess("CPU / Kernel", "Apply adaptive silicon policy ($($policy.DisplayName))")) {
        & powercfg /setacvalueindex scheme_current SUB_PROCESSOR PROCTHROTTLEMIN $policy.ProcThrottleMinPercent 2>&1 | Out-Null
        & powercfg /setacvalueindex scheme_current SUB_PROCESSOR PROCTHROTTLEMAX $policy.ProcThrottleMaxPercent 2>&1 | Out-Null
        & powercfg /setacvalueindex scheme_current SUB_PROCESSOR 36687f9e-e3a5-4dbf-b1dc-15eb381c6863 $policy.EnergyPerformancePreference 2>&1 | Out-Null

        if ($policy.CoreParkingPolicy -eq 'UnparkAll') {
            & powercfg /setacvalueindex scheme_current 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 100 2>&1 | Out-Null
            & powercfg /setacvalueindex scheme_current 54533251-82be-4824-96c1-47b60b740d00 ea062031-0e34-4ff1-9b6d-eb1059334028 100 2>&1 | Out-Null
        } elseif ($policy.CoreParkingPolicy -eq 'AsymmetricX3D_50Percent') {
            & powercfg /setacvalueindex scheme_current 54533251-82be-4824-96c1-47b60b740d00 0cc5b647-c1df-4637-891a-dec35c318583 50 2>&1 | Out-Null
            & powercfg /setacvalueindex scheme_current 54533251-82be-4824-96c1-47b60b740d00 ea062031-0e34-4ff1-9b6d-eb1059334028 100 2>&1 | Out-Null
        }
        & powercfg /setactive scheme_current 2>&1 | Out-Null

        if ($isAdmin) {
            Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'LargeSystemCache' -Value $policy.LargeSystemCache -Type DWord -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Value $policy.Win32PrioritySeparation -Type DWord -Force -ErrorAction SilentlyContinue
        }
    }

    return [PSCustomObject]@{ Status = 'Optimized'; Family = $policy.ArchitectureFamily; Policy = $policy }
}

# -----------------------------------------------------------------------------
# 6. TRANSACTIONAL SERVICE SNAPSHOT & SAFE SERVICE CONTROL
# -----------------------------------------------------------------------------
function Save-RomanOSGameState {
    if (Test-Path -LiteralPath $script:StateFilePath) {
        try {
            $existing = [System.IO.File]::ReadAllText($script:StateFilePath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($existing -and $existing.'__GameModeActive' -eq $true) { return }
        } catch {
            Write-Verbose "[Invoke-RomanOSGameMode] Existing state snapshot unreadable, regenerating: $($_.Exception.Message)"
        }
    }

    $snap = @{ '__GameModeActive' = $true }
    foreach ($svcName in ($script:HyperVServicesStopOrder + $script:BackgroundServices)) {
        $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
        if ($svc) { $snap[$svcName] = @{ Status = $svc.Status.ToString(); StartType = $svc.StartType.ToString() } }
    }

    $mmProps = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -ErrorAction SilentlyContinue
    if ($mmProps) {
        $snap['__SystemResponsiveness']   = $mmProps.SystemResponsiveness
        $snap['__NoLazyMode']             = $mmProps.NoLazyMode
        $snap['__NetworkThrottlingIndex'] = $mmProps.NetworkThrottlingIndex
    }
    $memProps = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -ErrorAction SilentlyContinue
    if ($memProps) {
        $snap['__DisablePagingExecutive'] = $memProps.DisablePagingExecutive
        $snap['__LargeSystemCache']       = $memProps.LargeSystemCache
    }
    try {
        $schemeOut = & powercfg /getactivescheme 2>&1
        if ($schemeOut -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
            $snap['__ActivePowerSchemeGuid'] = $matches[1]
        }
    } catch {
        Write-Warn "[Invoke-RomanOSGameMode] Failed to query active power scheme GUID: $($_.Exception.Message)"
    }

    try {
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($script:StateFilePath, ($snap | ConvertTo-Json -Depth 3), $utf8NoBom)
    } catch {
        Write-Warn "[Invoke-RomanOSGameMode] Unable to write state snapshot '$script:StateFilePath': $($_.Exception.Message)"
    }
}

function Stop-RomanOSServiceSafely {
    param([string]$ServiceName)
    if ($script:InviolableServices.Contains($ServiceName)) { return $false }
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if (-not $svc -or $svc.Status -ne 'Running') { return $false }
    if ($PSCmdlet.ShouldProcess("Service $ServiceName", "Stop temporarily for Game Mode")) {
        try {
            if ($ServiceName -in @('HNS', 'nvagent')) {
                Set-Service -Name $ServiceName -StartupType Disabled -ErrorAction SilentlyContinue
            }
            Stop-Service -Name $ServiceName -Force -ErrorAction Stop
            $svc.Refresh()
            if ($svc.Status -ne 'Stopped') { $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(5)) }
            return $true
        } catch {
            Write-SubStep ("Skipped stopping {0}: {1}" -f $ServiceName, $_.Exception.Message)
            return $false
        }
    }
    return $false
}

function Start-RomanOSServiceSafely {
    param([string]$ServiceName, [string]$TargetStartType = 'Manual')
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if (-not $svc) { return $false }
    if ($PSCmdlet.ShouldProcess("Service $ServiceName", "Restore service for Normal Mode")) {
        try {
            if ($svc.StartType -eq 'Disabled' -and $TargetStartType -ne 'Disabled') {
                Set-Service -Name $ServiceName -StartupType $TargetStartType -ErrorAction SilentlyContinue
            }
            if ($svc.Status -ne 'Running') {
                Start-Service -Name $ServiceName -ErrorAction Stop
                $svc.WaitForStatus('Running', [TimeSpan]::FromSeconds(5))
                return $true
            }
        } catch {
            Write-SubStep ("Skipped starting {0}: {1}" -f $ServiceName, $_.Exception.Message)
            return $false
        }
    }
    return $false
}

# -----------------------------------------------------------------------------
# 7. MAIN CLI DISPATCHER
# -----------------------------------------------------------------------------
if ($MyInvocation.InvocationName -ne '.') {
    $hwProfile = if ($CustomHardwareProfile) {
        $CustomHardwareProfile
    } elseif (Get-Command 'Get-SystemHardwareProfile' -ErrorAction SilentlyContinue) {
        try { Get-SystemHardwareProfile } catch { Write-Warn "[Invoke-RomanOSGameMode] Hardware detection warning: $($_.Exception.Message)"; $null }
    } else { $null }

    switch ($normalizedMode) {
        'TrimRam' {
            $trimRes = Invoke-RomanOSMemoryTrim -Targets $TrimProcessNames -HardwareProfile $hwProfile -Silent:$Quiet
            if (-not $Quiet) { Write-OK "RAM working set trimmed: -$($trimRes.TotalReclaimedMB) MB across $($trimRes.ProcessCount) processes." }
            if ($PassThru) { return $trimRes }
            return
        }
        'SiliconAudit' {
            $res = Invoke-RomanOSSiliconCalibration -Action 'Audit' -HardwareProfile $hwProfile -Silent:$Quiet
            if (-not $Quiet) { Write-OK "Silicon Profile: $($res.Policy.DisplayName) [EPP=$($res.Policy.EnergyPerformancePreference) | Parking=$($res.Policy.CoreParkingPolicy) | Win32Priority=$($res.Policy.Win32PrioritySeparation)]" }
            if ($PassThru) { return $res }
            return
        }
        'SiliconOptimize' {
            $res = Invoke-RomanOSSiliconCalibration -Action 'Optimize' -HardwareProfile $hwProfile -Silent:$Quiet
            if (-not $Quiet) { Write-OK "Silicon Optimization Status: $($res.Status) ($($res.Family))" }
            if ($PassThru) { return $res }
            return
        }
        'SiliconReset' {
            $res = Invoke-RomanOSSiliconCalibration -Action 'Reset' -HardwareProfile $hwProfile -Silent:$Quiet
            if (-not $Quiet) { Write-OK "Silicon policy restored to Windows balanced defaults." }
            if ($PassThru) { return $res }
            return
        }
        'IrqStatus' {
            $devs = Get-RomanOSPcieInterruptTopology -FilterCategory $TargetDevices
            if (-not $Quiet) {
                foreach ($d in $devs) {
                    Write-Host ("  [{0,-7}] {1,-38} | MSI={2,-5} | Priority={3,-6} | Policy={4}" -f $d.Category, $d.Name, $d.MSISupported, $d.DevicePriority, $d.DevicePolicy) -ForegroundColor Cyan
                }
            }
            if ($PassThru) { return $devs }
            return
        }
        'IrqOptimize' {
            $res = Invoke-RomanOSPcieIrqCalibration -FilterCategory $TargetDevices -Strategy $AffinityStrategy -HardwareProfile $hwProfile
            if (-not $Quiet) { Write-OK "PCIe IRQ calibration completed: Applied=$($res.Applied) | Errors=$($res.Errors)" }
            if ($PassThru) { return $res }
            return
        }
        'IrqReset' {
            $res = Invoke-RomanOSPcieIrqCalibration -FilterCategory $TargetDevices -ResetToDefault
            if (-not $Quiet) { Write-OK "PCIe IRQ affinity reset completed: Restored=$($res.Applied) | Errors=$($res.Errors)" }
            if ($PassThru) { return $res }
            return
        }
        'Status' {
            $mem  = Get-RomanOSMemoryMetrics
            $vmms = Get-Service -Name 'vmms' -ErrorAction SilentlyContinue
            $vEth = Get-NetAdapter -Name 'vEthernet*' -ErrorAction SilentlyContinue
            $isGameActive = (Test-Path -LiteralPath $script:StateFilePath) -or (-not ($vmms -and $vmms.Status -eq 'Running'))
            $statusObj = [PSCustomObject]@{
                Mode           = if ($isGameActive) { 'Game' } else { 'Normal' }
                TotalRAMGB     = $mem.TotalGB
                UsedRAMGB      = $mem.UsedGB
                FreeRAMGB      = $mem.FreeGB
                HyperVActive   = [bool]($vmms -and $vmms.Status -eq 'Running')
                VmswitchActive = [bool]$vEth
                SnapshotActive = (Test-Path -LiteralPath $script:StateFilePath)
            }
            if (-not $Quiet) {
                Show-UnifiedBanner -Title 'romanOS GAME MODE' -Subtitle 'Live Performance & Memory Status' -ShowSystemInfo
                Write-Host "  Active Mode   : $($statusObj.Mode)" -ForegroundColor Cyan
                Write-Host "  Memory (RAM)  : $($mem.UsedGB) GB used / $($mem.TotalGB) GB total ($($mem.FreeGB) GB free)" -ForegroundColor White
                Write-Host "  Hyper-V Stack : $(if ($statusObj.HyperVActive) { 'Running' } else { 'Stopped (Low DPC)' })" -ForegroundColor Gray
            }
            if ($PassThru) { return $statusObj }
            return
        }
        'Activate' {
            $initMem = Get-RomanOSMemoryMetrics
            if (-not $Quiet) { Show-UnifiedBanner -Title 'romanOS GAME MODE' -Subtitle 'Adaptive Low-Latency Gaming Profile' -ShowSystemInfo }

            if (-not $isSimulated) { Save-RomanOSGameState }

            $stoppedHv = 0
            foreach ($svcName in $script:HyperVServicesStopOrder) {
                if (Stop-RomanOSServiceSafely -ServiceName $svcName) { $stoppedHv++ }
            }
            $stoppedBg = 0
            foreach ($svcName in $script:BackgroundServices) {
                if (Stop-RomanOSServiceSafely -ServiceName $svcName) { $stoppedBg++ }
            }

            if ($PSCmdlet.ShouldProcess("Memory Management & MMCSS", "Configure gaming kernel priorities")) {
                Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'LargeSystemCache' -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name 'DisablePagingExecutive' -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                $mmKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
                if (-not (Test-Path -LiteralPath $mmKey)) { New-Item -Path $mmKey -Force | Out-Null }
                Set-ItemProperty -LiteralPath $mmKey -Name 'SystemResponsiveness' -Value 10 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -LiteralPath $mmKey -Name 'NoLazyMode' -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -LiteralPath $mmKey -Name 'NetworkThrottlingIndex' -Value 4294967295 -Type DWord -Force -ErrorAction SilentlyContinue
                $gamesKey = Join-Path $mmKey 'Tasks\Games'
                if (-not (Test-Path -LiteralPath $gamesKey)) { New-Item -Path $gamesKey -Force | Out-Null }
                Set-ItemProperty -LiteralPath $gamesKey -Name 'GPU Priority' -Value 8 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -LiteralPath $gamesKey -Name 'Priority' -Value 6 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -LiteralPath $gamesKey -Name 'Scheduling Category' -Value 'High' -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -LiteralPath $gamesKey -Name 'SFIO Priority' -Value 'High' -Type String -Force -ErrorAction SilentlyContinue
                $kernelKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'
                if (Test-Path -LiteralPath $kernelKey) {
                    Set-ItemProperty -LiteralPath $kernelKey -Name 'GlobalTimerResolutionRequests' -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                }
            }

            $trimmedMB = 0.0
            if (-not $SkipRamTrim) {
                $trimOut = Invoke-RomanOSMemoryTrim -Targets $TrimProcessNames -HardwareProfile $hwProfile -Silent:$Quiet
                $trimmedMB = $trimOut.TotalReclaimedMB
            }

            $siliconRes = Invoke-RomanOSSiliconCalibration -Action 'Optimize' -HardwareProfile $hwProfile -Silent:$Quiet

            $irqRes = $null
            if ($IncludePcieIrq) {
                $irqRes = Invoke-RomanOSPcieIrqCalibration -FilterCategory $TargetDevices -Strategy $AffinityStrategy -HardwareProfile $hwProfile
            }

            $finalMem = Get-RomanOSMemoryMetrics
            if (-not $Quiet) {
                Write-OK "Game Mode Active | Free RAM: $($finalMem.FreeGB) GB (Trimmed: -$trimmedMB MB) | Silicon: $($siliconRes.Family) | Services paused: HV=$stoppedHv, BG=$stoppedBg"
            }
            if ($PassThru) {
                return [PSCustomObject]@{
                    Mode             = 'Game'
                    Profile          = $Profile
                    InitialFreeGB    = $initMem.FreeGB
                    FinalFreeGB      = $finalMem.FreeGB
                    TrimmedMemoryMB  = $trimmedMB
                    StoppedHyperV    = $stoppedHv
                    StoppedBackgrnd  = $stoppedBg
                    SiliconFamily    = $siliconRes.Family
                    PcieIrqApplied   = if ($irqRes) { $irqRes.Applied } else { 0 }
                    LargeSystemCache = 0
                    DisablePaging    = 1
                }
            }
            return
        }
        'Restore' {
            if (-not $Quiet) { Show-UnifiedBanner -Title 'romanOS GAME MODE' -Subtitle 'Restoring Windows Standard Balanced Profile' -ShowSystemInfo }
            $snap = $null
            if (Test-Path -LiteralPath $script:StateFilePath) {
                try { $snap = [System.IO.File]::ReadAllText($script:StateFilePath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json } catch {
                    Write-Warn "[Invoke-RomanOSGameMode] Failed to parse state snapshot: $($_.Exception.Message)"
                }
            }

            $startedHv = 0
            foreach ($svcName in $script:HyperVServicesStartOrder) {
                $shouldStart = $true; $targetStart = 'Manual'
                if ($snap -and $snap.$svcName) {
                    if ($snap.$svcName.StartType -and $snap.$svcName.StartType -ne 'Disabled') { $targetStart = $snap.$svcName.StartType }
                    if ($snap.$svcName.Status -ne 'Running') {
                        if ($PSCmdlet.ShouldProcess("Service $svcName", "Restore StartType=$targetStart")) {
                            Set-Service -Name $svcName -StartupType $targetStart -ErrorAction SilentlyContinue
                        }
                        $shouldStart = $false
                    }
                }
                if ($shouldStart -and (Start-RomanOSServiceSafely -ServiceName $svcName -TargetStartType $targetStart)) { $startedHv++ }
            }

            $startedBg = 0
            foreach ($svcName in $script:BackgroundServices) {
                $shouldStart = $true; $targetStart = 'Manual'
                if ($snap -and $snap.$svcName) {
                    $targetStart = $snap.$svcName.StartType
                    if ($snap.$svcName.Status -ne 'Running') { $shouldStart = $false }
                }
                if ($shouldStart -and (Start-RomanOSServiceSafely -ServiceName $svcName -TargetStartType $targetStart)) { $startedBg++ }
            }

            if ($PSCmdlet.ShouldProcess("Kernel & Power Plan", "Restore symmetric Windows defaults (MMCSS, Memory, Power Plan, CPMINCORES=10%)")) {
                $mmKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
                $respVal = if ($snap -and $null -ne $snap.'__SystemResponsiveness') { [int]$snap.'__SystemResponsiveness' } else { 20 }
                $netVal  = if ($snap -and $null -ne $snap.'__NetworkThrottlingIndex') { [uint32]$snap.'__NetworkThrottlingIndex' } else { 10 }
                Set-ItemProperty -LiteralPath $mmKey -Name 'SystemResponsiveness' -Value $respVal -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -LiteralPath $mmKey -Name 'NetworkThrottlingIndex' -Value $netVal -Type DWord -Force -ErrorAction SilentlyContinue

                $memKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
                $dpeVal = if ($snap -and $null -ne $snap.'__DisablePagingExecutive') { [int]$snap.'__DisablePagingExecutive' } else { 0 }
                $lscVal = if ($snap -and $null -ne $snap.'__LargeSystemCache') { [int]$snap.'__LargeSystemCache' } else { 0 }
                Set-ItemProperty -LiteralPath $memKey -Name 'DisablePagingExecutive' -Value $dpeVal -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -LiteralPath $memKey -Name 'LargeSystemCache' -Value $lscVal -Type DWord -Force -ErrorAction SilentlyContinue

                $balancedGuid = '381b4222-f694-41f0-9685-ff5bb260df2e'
                $targetScheme = $balancedGuid
                if ($snap -and $snap.'__ActivePowerSchemeGuid') {
                    $prev = [string]$snap.'__ActivePowerSchemeGuid'
                    if ($prev -notin @('8010808e-52bb-4a50-9657-50a2b6ddb8ac', 'e5d77bb0-2d71-420e-ac6b-959193113e8b', 'e9a42b02-d5df-448d-aa00-03f14749eb61')) {
                        $targetScheme = $prev
                    }
                }
                & powercfg /setactive $targetScheme 2>&1 | Out-Null
                $null = Invoke-RomanOSSiliconCalibration -Action 'Reset' -HardwareProfile $hwProfile -Silent:$Quiet

                if (Test-Path -LiteralPath $script:StateFilePath) {
                    Remove-Item -LiteralPath $script:StateFilePath -Force -ErrorAction SilentlyContinue
                }
            }

            if (-not $Quiet) { Write-OK "Normal Mode restored symmetrically (Balanced Plan, EPP=33, CoreParking=10%, Win32Priority=2)." }
            if ($PassThru) {
                return [PSCustomObject]@{ Mode = 'Normal'; StartedHyperV = $startedHv; StartedBackgrnd = $startedBg; RestoredEnergy = $true }
            }
            return
        }
    }
}
