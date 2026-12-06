<#
.SYNOPSIS
    romanOS Real-Time DPC Latency, Thermal & Energy Telemetry Profiler (Invoke-RomanOSTelemetry.ps1)

.DESCRIPTION
    Canonical telemetry profiler absorbing:
      - scripts\Modules\Trace-SystemLatency.ps1 (real-time DPC/ISR time & kernel timer resolution)
      - scripts\Modules\Monitor-ThermalEnergy.ps1 (thermal zones, AC/DC power state, wake timers & armed devices)

    100% read-only diagnostics by default.
    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('All', 'Latency', 'Thermal', 'Energy', 'WakeTimers')]
    [string]$Mode = 'All',

    [ValidateRange(1, 60)]
    [int]$DurationSeconds = 3,

    [switch]$DisableWakeTimers,
    [string]$ExportReport = '',
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.

function Get-RomanOSDpcLatencySample {
    param([int]$Seconds = 3)

    $dpcVals = [System.Collections.Generic.List[double]]::new()
    $isrVals = [System.Collections.Generic.List[double]]::new()
    try {
        # Locale-agnostic CIM performance class (works on EN, ES, DE, JP, etc. Windows hosts)
        for ($i = 0; $i -lt $Seconds; $i++) {
            $sample = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
            if ($sample) {
                $dpcVals.Add([double]$sample.PercentDPCTime)
                $isrVals.Add([double]$sample.PercentInterruptTime)
            }
            if ($i -lt ($Seconds - 1)) { Start-Sleep -Milliseconds 500 }
        }
    } catch {
        Write-Warning "[Telemetry] CIM DPC/ISR sampling warning: $($_.Exception.Message)"
    }

    $dpcAvg = if ($dpcVals.Count -gt 0) { [math]::Round(($dpcVals | Measure-Object -Average).Average, 3) } else { 0.0 }
    $dpcMax = if ($dpcVals.Count -gt 0) { [math]::Round(($dpcVals | Measure-Object -Maximum).Maximum, 3) } else { 0.0 }
    $isrAvg = if ($isrVals.Count -gt 0) { [math]::Round(($isrVals | Measure-Object -Average).Average, 3) } else { 0.0 }

    $timerMs = $null
    if (-not ([System.Management.Automation.PSTypeName]'RomanOS.NtTimerTel').Type) {
        try {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
namespace RomanOS {
    public static class NtTimerTel {
        [DllImport("ntdll.dll", SetLastError = true)]
        public static extern int NtQueryTimerResolution(out uint Min, out uint Max, out uint Cur);
    }
}
"@ -ErrorAction Stop
        } catch {
            Write-Warning "[Telemetry] NtQueryTimerResolution load failed: $($_.Exception.Message)"
        }
    }
    if (([System.Management.Automation.PSTypeName]'RomanOS.NtTimerTel').Type) {
        [uint32]$mi = 0; [uint32]$ma = 0; [uint32]$cu = 0
        if ([RomanOS.NtTimerTel]::NtQueryTimerResolution([ref]$mi, [ref]$ma, [ref]$cu) -eq 0) {
            $timerMs = [math]::Round($cu / 10000.0, 3)
        }
    }

    $health = if ($dpcMax -lt 2.0) { 'Optimal' } elseif ($dpcMax -lt 5.0) { 'Moderate' } else { 'Elevated' }
    return [PSCustomObject]@{
        SampleSeconds   = $Seconds
        DpcAvgPercent   = $dpcAvg
        DpcMaxPercent   = $dpcMax
        IsrAvgPercent   = $isrAvg
        KernelTimerMs   = $timerMs
        LatencyHealth   = $health
    }
}

function Get-RomanOSThermalAndEnergySnapshot {
    $scheme = 'Unknown'
    try {
        $out = (& powercfg /getactivescheme 2>&1) -join ' '
        if ($out -match '\(([^)]+)\)') { $scheme = $matches[1].Trim() }
    } catch {
        Write-Warning "[Telemetry] Active power scheme query failed: $($_.Exception.Message)"
    }

    $tempsC = @()
    try {
        $zones = @(Get-CimInstance -Namespace 'root/wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
        foreach ($z in $zones) {
            if ($z.CurrentTemperature -gt 2732) {
                $tempsC += [math]::Round(($z.CurrentTemperature / 10.0) - 273.15, 1)
            }
        }
    } catch {
        Write-Verbose "[Telemetry] ACPI thermal zone requires elevation or unsupported by board: $($_.Exception.Message)"
    }

    $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    $powerSource = if ($battery) {
        if ($battery.BatteryStatus -eq 1) { "Battery ($($battery.EstimatedChargeRemaining)%)" } else { "AC Power ($($battery.EstimatedChargeRemaining)%)" }
    } else { 'Desktop AC Power' }

    $wakeArmed = @(& powercfg /devicequery wake_armed 2>&1 | Where-Object { $_ -and "$_".Trim() -ne '' -and "$_".Trim() -notmatch '^NONE$|^NINGUNO$' })
    $wakeTimers = @(& powercfg /waketimers 2>&1 | Where-Object { $_ -match 'Timer set by|Temporizador establecido' })

    return [PSCustomObject]@{
        ActivePowerPlan = $scheme
        PowerSource     = $powerSource
        ThermalZonesC   = $tempsC
        MaxTempC        = if ($tempsC.Count -gt 0) { ($tempsC | Measure-Object -Maximum).Maximum } else { $null }
        WakeArmedCount  = $wakeArmed.Count
        WakeArmedList   = $wakeArmed
        WakeTimerCount  = $wakeTimers.Count
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($DisableWakeTimers) {
        if ($PSCmdlet.ShouldProcess('Power Scheme Sleep SubGroup', 'Disable RTC Wake Timers (AC/DC)')) {
            & powercfg /setacvalueindex scheme_current SUB_SLEEP RTCWAKE 0 2>&1 | Out-Null
            & powercfg /setdcvalueindex scheme_current SUB_SLEEP RTCWAKE 0 2>&1 | Out-Null
            & powercfg /setactive scheme_current 2>&1 | Out-Null
            if (-not $Quiet) { Write-Host "  [OK] RTC Wake Timers disabled on AC and DC power." -ForegroundColor Green }
        }
    }
    $latency = if ($Mode -in @('All', 'Latency')) { Get-RomanOSDpcLatencySample -Seconds $DurationSeconds } else { $null }
    $thermal = if ($Mode -in @('All', 'Thermal', 'Energy', 'WakeTimers')) { Get-RomanOSThermalAndEnergySnapshot } else { $null }

    $result = [PSCustomObject]@{
        Timestamp = (Get-Date).ToString('o')
        Mode      = $Mode
        Latency   = $latency
        Energy    = $thermal
    }

    if ($ExportReport) {
        try {
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($ExportReport, ($result | ConvertTo-Json -Depth 4), $utf8NoBom)
        } catch {
            Write-Warning "[Telemetry] Failed exporting report '$ExportReport': $($_.Exception.Message)"
        }
    }

    if (-not $Quiet) {
        Write-Host "=== romanOS LATENCY & THERMAL TELEMETRY ($Mode) ===" -ForegroundColor Cyan
        if ($latency) {
            Write-Host "  DPC Time    : Avg=$($latency.DpcAvgPercent)% | Max=$($latency.DpcMaxPercent)% | ISR=$($latency.IsrAvgPercent)% | Health=$($latency.LatencyHealth)" -ForegroundColor Green
            Write-Host "  KernelTimer : $($latency.KernelTimerMs) ms" -ForegroundColor Cyan
        }
        if ($thermal) {
            Write-Host "  Power Plan  : $($thermal.ActivePowerPlan) ($($thermal.PowerSource))" -ForegroundColor White
            Write-Host "  Wake Devices: $($thermal.WakeArmedCount) armed | Active Wake Timers: $($thermal.WakeTimerCount)" -ForegroundColor Gray
        }
    }
    if ($PassThru) { return $result }
}
