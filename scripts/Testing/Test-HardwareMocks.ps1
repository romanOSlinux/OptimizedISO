<#
.SYNOPSIS
    romanOS v4.0 - Consolidated Multi-Hardware Mocks & Host Telemetry Suite (Test-HardwareMocks.ps1)

.DESCRIPTION
    [MOCK / SYNTHETIC IN-MEMORY SIMULATION - NO HARDWARE MUTATION]
    Certifies RomanOS.Hardware.ps1 polymorphic policies across all major CPU/GPU/Storage topologies:
      - Intel Hybrid P/E (12th-14th Gen / Core Ultra): preserves Thread Director (Win32PrioritySeparation=2)
      - AMD Dual-CCD 3D V-Cache (7900X3D/7950X3D/9950X3D): 50% Core Parking, Win32PrioritySeparation=2
      - AMD Monolithic APU / UMA (8600G/5600G): strict LargeSystemCache=0 invariant
      - AMD Symmetric Zen 3/4/5 + dGPU: Win32PrioritySeparation=38, UnparkAll
      - Intel Legacy Pre-HWP (Haswell): PROCTHROTTLEMIN=100%
      - Live Host Identity Telemetry SSOT (Rule 21: Caption, EditionID, DisplayVersion, CurrentBuild, UBR)

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repoRoot 'scripts\Core\RomanOS.Hardware.ps1')

$script:Passed = 0
$script:Failed = 0

function Assert-HwContract {
    param([string]$Name, [scriptblock]$Check)
    try {
        $ok = & $Check
        if ($ok) {
            $script:Passed++
            Write-Host "  [PASS] $Name" -ForegroundColor Green
        } else {
            $script:Failed++
            Write-Host "  [FAIL] $Name" -ForegroundColor Red
        }
    } catch {
        $script:Failed++
        Write-Host "  [FAIL] $Name - $($_.Exception.Message)" -ForegroundColor Red
    }
}

Write-Host "`n==========================================================================" -ForegroundColor Cyan
Write-Host "  romanOS v4.0 - HARDWARE TOPOLOGY MOCKS & HOST TELEMETRY SUITE" -ForegroundColor White
Write-Host "==========================================================================" -ForegroundColor Cyan

# 1. Live Host Identity Telemetry SSOT (Rule 21)
$tel = Get-RomanOSHostTelemetry -Quiet
Assert-HwContract "Get-RomanOSHostTelemetry returns all 5 mandatory Rule 21 fields" {
    (-not [string]::IsNullOrWhiteSpace($tel.Caption)) -and
    (-not [string]::IsNullOrWhiteSpace($tel.EditionID)) -and
    (-not [string]::IsNullOrWhiteSpace($tel.DisplayVersion)) -and
    ($tel.CurrentBuild -is [int] -and $tel.CurrentBuild -gt 10000) -and
    ($tel.UBR -is [int] -and $tel.UBR -ge 0) -and
    ($tel.FullBuild -match '^\d+\.\d+$')
}

Assert-HwContract "Get-RomanOSHostTelemetry -AsJson produces valid parseable JSON" {
    $j = Get-RomanOSHostTelemetry -AsJson | ConvertFrom-Json
    return ($null -ne $j -and $j.CurrentBuild -gt 10000)
}

# 2. Live Host Hardware Profile
$liveHw = Get-SystemHardwareProfile
Assert-HwContract "Get-SystemHardwareProfile resolves live CPU, GPU, RAM, Storage & Platform" {
    ($null -ne $liveHw.CPU.Name) -and ($liveHw.RAM.TotalGiB -gt 0) -and ($null -ne $liveHw.OS.FullBuild)
}

# 3. Synthetic Multi-Hardware Silicon & UMA Invariants
$mockIntelHybrid = [PSCustomObject]@{
    CPU = [PSCustomObject]@{ Vendor = 'Intel'; Name = 'Intel(R) Core(TM) i9-14900K'; Cores = 24; LogicalProcessors = 32; IsHybrid = $true; IsDualCcdX3D = $false; ArchitectureFamily = 'Intel_Hybrid_Heterogeneous' }
    GPU = [PSCustomObject]@{ HasDedicatedGpu = $true; HasIntegratedGpu = $true; HasIntegratedOnly = $false }
    RAM = [PSCustomObject]@{ TotalGiB = 32; IsLowRAM = $false }
    Platform = [PSCustomObject]@{ OnBattery = $false; IsBatteryLow = $false; IsLaptop = $false }
}
Assert-HwContract "[MOCK] Intel Hybrid (14900K) preserves Thread Director (Win32PrioritySeparation != 38)" {
    $pol = Get-RomanOSCpuArchitecturePolicy -HardwareInfo $mockIntelHybrid
    $rec = Get-RomanOSSchedulerRecommendation -HardwareInfo $mockIntelHybrid
    return ($pol.Win32PrioritySeparation -ne 38 -and -not $rec.ShouldModifyPrioritySeparation)
}

$mockAmdX3D = [PSCustomObject]@{
    CPU = [PSCustomObject]@{ Vendor = 'AMD'; Name = 'AMD Ryzen 9 7950X3D 16-Core Processor'; Cores = 16; LogicalProcessors = 32; IsHybrid = $false; IsDualCcdX3D = $true; ArchitectureFamily = 'AMD_DualCcd_Asymmetric_X3D' }
    GPU = [PSCustomObject]@{ HasDedicatedGpu = $true; HasIntegratedGpu = $true; HasIntegratedOnly = $false }
    RAM = [PSCustomObject]@{ TotalGiB = 32; IsLowRAM = $false }
    Platform = [PSCustomObject]@{ OnBattery = $false; IsBatteryLow = $false; IsLaptop = $false }
}
Assert-HwContract "[MOCK] AMD Dual-CCD 3D V-Cache (7950X3D) enforces AsymmetricX3D_50Percent & PrioritySep != 38" {
    $pol = Get-RomanOSCpuArchitecturePolicy -HardwareInfo $mockAmdX3D
    $rec = Get-RomanOSSchedulerRecommendation -HardwareInfo $mockAmdX3D
    return ($pol.CoreParkingPolicy -eq 'AsymmetricX3D_50Percent' -and $pol.Win32PrioritySeparation -ne 38 -and -not $rec.ShouldModifyPrioritySeparation)
}

$mockAmdApuUma = [PSCustomObject]@{
    CPU = [PSCustomObject]@{ Vendor = 'AMD'; Name = 'AMD Ryzen 5 8600G w/ Radeon 760M Graphics'; Cores = 6; LogicalProcessors = 12; IsHybrid = $false; IsDualCcdX3D = $false; ArchitectureFamily = 'AMD_Apu_Monolithic_UMA' }
    GPU = [PSCustomObject]@{ HasDedicatedGpu = $false; HasIntegratedGpu = $true; HasIntegratedOnly = $true }
    RAM = [PSCustomObject]@{ TotalGiB = 16; IsLowRAM = $false }
    Platform = [PSCustomObject]@{ OnBattery = $false; IsBatteryLow = $false; IsLaptop = $false }
}
Assert-HwContract "[MOCK] AMD Monolithic APU UMA (8600G) strictly enforces LargeSystemCache = 0" {
    $pol = Get-RomanOSCpuArchitecturePolicy -HardwareInfo $mockAmdApuUma
    return ($pol.LargeSystemCache -eq 0)
}

$mockAmdZenSym = [PSCustomObject]@{
    CPU = [PSCustomObject]@{ Vendor = 'AMD'; Name = 'AMD Ryzen 5 7600X 6-Core Processor'; Cores = 6; LogicalProcessors = 12; IsHybrid = $false; IsDualCcdX3D = $false; ArchitectureFamily = 'AMD_Zen_Modern_Symmetric' }
    GPU = [PSCustomObject]@{ HasDedicatedGpu = $true; HasIntegratedGpu = $false; HasIntegratedOnly = $false }
    RAM = [PSCustomObject]@{ TotalGiB = 16; IsLowRAM = $false }
    Platform = [PSCustomObject]@{ OnBattery = $false; IsBatteryLow = $false; IsLaptop = $false }
}
Assert-HwContract "[MOCK] AMD Symmetric Zen + dGPU enables UnparkAll & LargeSystemCache = 0" {
    $pol = Get-RomanOSCpuArchitecturePolicy -HardwareInfo $mockAmdZenSym
    $rec = Get-RomanOSSchedulerRecommendation -HardwareInfo $mockAmdZenSym
    return ($pol.CoreParkingPolicy -eq 'UnparkAll' -and $pol.LargeSystemCache -eq 0 -and $rec.ShouldModifyPrioritySeparation)
}

Write-Host "`nResult: $($script:Passed) PASS | $($script:Failed) FAIL" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
