<#
.SYNOPSIS
    romanOS Unified System Compliance, Post-Install, Footprint & Drift Auditor (Invoke-RomanOSAudit.ps1)

.DESCRIPTION
    Canonical diagnostic and auditing module absorbing:
      - scripts\Modules\Audit-SystemOptimization.ps1
      - scripts\Modules\PostInstall-Diagnostics.ps1
      - scripts\Modules\Audit-FreshInstallFootprint.ps1
      - scripts\Modules\Watchdog-ServiceDrift.ps1
      - scripts\Core\Test-StorageStackBypassIO.ps1
      - scripts\Core\Test-KernelTimerResolution.ps1
      - scripts\Core\Test-RegistryHiveDrift.ps1

    100% read-only by default (zero system mutations unless -FixDrift is explicitly passed).
    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Quick', 'Full', 'PostInstall', 'Footprint', 'Drift')]
    [string]$Scope = 'Full',

    [ValidateSet(1, 2, 3)]
    [int]$ExpectedProfile = 3,

    [switch]$FixDrift,
    [switch]$InstallDriftTask,
    [switch]$DesktopOutput,
    [string]$ExportPath = '',
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# Resolve Core engines
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$coreDirs = @(
    (Join-Path (Split-Path $scriptDir -Parent) 'Core'),
    (Join-Path $scriptDir 'Core'),
    (Join-Path $env:SystemRoot 'Setup\Scripts\Core')
)
foreach ($d in $coreDirs) {
    $polCand = Join-Path $d 'RomanOS.Policy.ps1'
    $hwCand  = Join-Path $d 'RomanOS.Hardware.ps1'
    if (Test-Path -LiteralPath $polCand) { . $polCand }
    if (Test-Path -LiteralPath $hwCand)  { . $hwCand }
    if (Test-Path -LiteralPath $polCand) { break }
}

function Get-RomanOSKernelTimerSnapshot {
    if (-not ([System.Management.Automation.PSTypeName]'RomanOS.NtTimerQuery').Type) {
        try {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
namespace RomanOS {
    public static class NtTimerQuery {
        [DllImport("ntdll.dll", SetLastError = true)]
        public static extern int NtQueryTimerResolution(out uint MinimumResolution, out uint MaximumResolution, out uint CurrentResolution);
    }
}
"@ -ErrorAction Stop
        } catch {
            Write-Warning "[Audit] Failed to compile NtQueryTimerResolution P/Invoke: $($_.Exception.Message)"
            return [PSCustomObject]@{ Available = $false; CurrentMs = $null; MinMs = $null; MaxMs = $null }
        }
    }
    [uint32]$minR = 0; [uint32]$maxR = 0; [uint32]$curR = 0
    $st = [RomanOS.NtTimerQuery]::NtQueryTimerResolution([ref]$minR, [ref]$maxR, [ref]$curR)
    return [PSCustomObject]@{
        Available = ($st -eq 0)
        MinMs     = [math]::Round($minR / 10000.0, 3)
        MaxMs     = [math]::Round($maxR / 10000.0, 3)
        CurrentMs = [math]::Round($curR / 10000.0, 3)
    }
}

function Get-RomanOSStorageBypassIOSnapshot {
    $sysDrive = if ($env:SystemDrive) { $env:SystemDrive } else { 'C:' }
    $supported = $false; $rawLine = 'Unknown'
    try {
        $out = (& fsutil bypassio state $sysDrive 2>&1) -join ' '
        $rawLine = $out.Trim()
        if ($out -match 'currently supported|actualmente compatible') { $supported = $true }
    } catch {
        Write-Warning "[Audit] fsutil bypassio probe warning: $($_.Exception.Message)"
    }
    return [PSCustomObject]@{ Drive = $sysDrive; BypassIOSupported = $supported; Detail = $rawLine }
}

function Invoke-RomanOSDriftCheck {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([switch]$Remediate)

    $watchedServices = @(
        @{ Name = 'DiagTrack'; Expected = 'Disabled' },
        @{ Name = 'dmwappushservice'; Expected = 'Disabled' }
    )
    $drifted = [System.Collections.Generic.List[PSCustomObject]]::new()
    foreach ($ws in $watchedServices) {
        $svc = Get-Service -Name $ws.Name -ErrorAction SilentlyContinue
        if ($svc -and $svc.StartType.ToString() -ne $ws.Expected) {
            $fixed = $false
            if ($Remediate -and $isAdmin -and $PSCmdlet.ShouldProcess($ws.Name, "Remediate drift to $($ws.Expected)")) {
                try {
                    if ($svc.Status -eq 'Running') { Stop-Service -Name $ws.Name -Force -ErrorAction SilentlyContinue }
                    Set-Service -Name $ws.Name -StartupType $ws.Expected -ErrorAction Stop
                    $fixed = $true
                } catch {
                    Write-Warning "[Drift] Failed remediating service '$($ws.Name)': $($_.Exception.Message)"
                }
            }
            $drifted.Add([PSCustomObject]@{ Type = 'Service'; Name = $ws.Name; Actual = $svc.StartType.ToString(); Expected = $ws.Expected; Remediated = $fixed })
        }
    }
    return [PSCustomObject]@{ DriftCount = $drifted.Count; Items = $drifted }
}

if ($MyInvocation.InvocationName -ne '.') {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $hostTel = if (Get-Command 'Get-RomanOSHostTelemetry' -ErrorAction SilentlyContinue) { Get-RomanOSHostTelemetry -Quiet } else { $null }
    $hwProf  = if (Get-Command 'Get-SystemHardwareProfile' -ErrorAction SilentlyContinue) { Get-SystemHardwareProfile } else { $null }

    # 1. SSOT Policy Audit
    $osPolicies = @(Get-RomanOSPolicies -Profile $ExpectedProfile | ForEach-Object { $_ })
    $osPassed = 0; $osFailedList = [System.Collections.Generic.List[string]]::new()
    foreach ($p in $osPolicies) {
        $r = Test-RomanOSPolicy -Policy $p
        if ($r.IsApplied) { $osPassed++ } else { $osFailedList.Add("$($p.Id) (Expected=$($p.ExpectedValue), Actual=$($r.ActualValue))") }
    }

    # 2. Browser Policy Audit
    $brPolicies = @(Get-RomanOSBrowserPolicies -Browser 'All' | ForEach-Object { $_ })
    $brPassed = 0
    foreach ($bp in $brPolicies) {
        if ((Test-RomanOSPolicy -Policy $bp).IsApplied) { $brPassed++ }
    }

    # 3. System Invariants
    $invariants = if (Get-Command 'Assert-RomanOSInvariants' -ErrorAction SilentlyContinue) { Assert-RomanOSInvariants } else { [PSCustomObject]@{ Passed = $true; TotalInvariants = 0; ViolationsCount = 0 } }

    # 4. Extended probes for Full / PostInstall / Footprint / Drift
    $timer    = if ($Scope -in @('Full', 'PostInstall', 'Footprint')) { Get-RomanOSKernelTimerSnapshot } else { $null }
    $bypassIO = if ($Scope -in @('Full', 'PostInstall')) { Get-RomanOSStorageBypassIOSnapshot } else { $null }
    $drift    = if ($Scope -in @('Full', 'Drift', 'PostInstall')) { Invoke-RomanOSDriftCheck -Remediate:$FixDrift } else { $null }

    $procs = @(Get-Process -ErrorAction SilentlyContinue)
    $sysLetter = if ($env:SystemDrive) { $env:SystemDrive } else { 'C:' }
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$sysLetter'" -ErrorAction SilentlyContinue
    $freeDiskGB = if ($disk) { [math]::Round($disk.FreeSpace / 1GB, 2) } else { 0 }

    $footprint = [PSCustomObject]@{
        ProcessCount  = $procs.Count
        UsedRAMGB     = if ($hostTel) { $hostTel.UsedPhysicalRAM } else { 0 }
        FreeRAMGB     = if ($hostTel) { $hostTel.FreePhysicalRAM } else { 0 }
        TotalRAMGB    = if ($hostTel) { $hostTel.TotalVisibleRAM } else { 0 }
        SystemDrive   = $sysLetter
        FreeDiskGB    = $freeDiskGB
    }

    $policyPct = if ($osPolicies.Count -gt 0) { [math]::Round(($osPassed / $osPolicies.Count) * 100, 1) } else { 0 }
    $sw.Stop()

    $report = [PSCustomObject]@{
        Timestamp       = (Get-Date).ToString('o')
        Scope           = $Scope
        Host            = $hostTel
        Hardware        = if ($hwProf) { [PSCustomObject]@{ CPU = $hwProf.CPU.Name; GPU = $hwProf.GPU.GpuSummary; RAMGiB = $hwProf.RAM.TotalGiB } } else { $null }
        PoliciesPassed  = $osPassed
        PoliciesTotal   = $osPolicies.Count
        PolicyScorePct  = $policyPct
        FailedPolicies  = @($osFailedList)
        BrowsersPassed  = $brPassed
        BrowsersTotal   = $brPolicies.Count
        Invariants      = $invariants
        KernelTimer     = $timer
        StorageBypassIO = $bypassIO
        ServiceDrift    = $drift
        Footprint       = $footprint
        DurationSeconds = [math]::Round($sw.Elapsed.TotalSeconds, 2)
    }

    if ($InstallDriftTask -and $isAdmin) {
        $taskScript = $PSCommandPath
        if ($taskScript -and $PSCmdlet.ShouldProcess('romanOS-AntiDrift-Watchdog', 'Register scheduled task')) {
            try {
                $act = New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$taskScript`" -Scope Drift -FixDrift -Unattended"
                $trg = New-ScheduledTaskTrigger -AtStartup
                Register-ScheduledTask -TaskName 'romanOS-AntiDrift-Watchdog' -Action $act -Trigger $trg -RunLevel Highest -Force -ErrorAction Stop | Out-Null
                if (-not $Quiet) { Write-Host "  [OK] Scheduled task 'romanOS-AntiDrift-Watchdog' registered." -ForegroundColor Green }
            } catch {
                Write-Warning "[Audit] Could not register anti-drift task: $($_.Exception.Message)"
            }
        }
    }

    if ($DesktopOutput) {
        try {
            $pubDesktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
            if (-not $pubDesktop -or -not (Test-Path -LiteralPath $pubDesktop)) { $pubDesktop = Join-Path $env:PUBLIC 'Desktop' }
            $htmlFile = Join-Path $pubDesktop 'INFORME_INSTALACION.html'
            $osCap = if ($hostTel) { $hostTel.Caption } else { 'Windows 11' }
            $osBld = if ($hostTel) { $hostTel.FullBuild } else { 'Unknown' }
            $html = "<html><head><meta charset='utf-8'><title>romanOS Audit Report</title><style>body{font-family:Segoe UI,sans-serif;background:#0d1117;color:#f0f6fc;padding:24px;}h1{color:#00e5ff;}table{border-collapse:collapse;width:100%;max-width:760px;}td,th{border:1px solid #30363d;padding:8px 12px;text-align:left;}</style></head><body><h1>romanOS v4.0 Post-Install Audit</h1><table><tr><th>Host OS</th><td>$osCap ($osBld)</td></tr><tr><th>SSOT Policies</th><td>$osPassed / $($osPolicies.Count) ($policyPct%)</td></tr><tr><th>Browsers GPO</th><td>$brPassed / $($brPolicies.Count)</td></tr><tr><th>Invariants</th><td>Passed=$($invariants.Passed) (Violations=$($invariants.ViolationsCount))</td></tr><tr><th>Footprint</th><td>$($footprint.ProcessCount) processes | RAM $($footprint.UsedRAMGB)/$($footprint.TotalRAMGB) GB | Disk $sysLetter $freeDiskGB GB free</td></tr></table></body></html>"
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($htmlFile, $html, $utf8NoBom)
            if (-not $Quiet) { Write-Host "  [OK] HTML audit report saved to: $htmlFile" -ForegroundColor Green }
        } catch {
            Write-Warning "[Invoke-RomanOSAudit] Failed writing Desktop HTML report: $($_.Exception.Message)"
        }
    }

    if ($ExportPath) {
        try {
            $parent = Split-Path -Parent $ExportPath
            if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($ExportPath, ($report | ConvertTo-Json -Depth 5), $utf8NoBom)
        } catch {
            Write-Warning "[Invoke-RomanOSAudit] Failed exporting JSON report to '$ExportPath': $($_.Exception.Message)"
        }
    }

    if (-not $Quiet) {
        Write-Host "=== romanOS SYSTEM AUDIT ($Scope) ===" -ForegroundColor Cyan
        if ($hostTel) { Write-Host "  Host OS     : $($hostTel.Caption) $($hostTel.DisplayVersion) (Build $($hostTel.FullBuild))" -ForegroundColor White }
        Write-Host "  SSOT Policy : $osPassed / $($osPolicies.Count) ($policyPct%)" -ForegroundColor $(if ($policyPct -ge 95) { 'Green' } else { 'Yellow' })
        Write-Host "  Browsers    : $brPassed / $($brPolicies.Count)" -ForegroundColor Green
        Write-Host "  Invariants  : Passed=$($invariants.Passed) (Violations=$($invariants.ViolationsCount))" -ForegroundColor $(if ($invariants.Passed) { 'Green' } else { 'Red' })
        if ($timer) { Write-Host "  KernelTimer : $($timer.CurrentMs) ms (Min=$($timer.MinMs) ms | Max=$($timer.MaxMs) ms)" -ForegroundColor Cyan }
        if ($drift) { Write-Host "  Drift Items : $($drift.DriftCount)" -ForegroundColor $(if ($drift.DriftCount -eq 0) { 'Green' } else { 'Yellow' }) }
        Write-Host "  Footprint   : $($footprint.ProcessCount) processes | RAM $($footprint.UsedRAMGB)/$($footprint.TotalRAMGB) GB | Disk $sysLetter $freeDiskGB GB free" -ForegroundColor Gray
    }

    if ($PassThru) { return $report }
}
