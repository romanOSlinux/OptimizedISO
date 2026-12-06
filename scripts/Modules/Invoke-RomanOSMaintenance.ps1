<#
.SYNOPSIS
    romanOS Unified Deep Maintenance, Repair & WU Queue Purger (Invoke-RomanOSMaintenance.ps1)

.DESCRIPTION
    Canonical maintenance module absorbing:
      - scripts\Modules\Invoke-WindowsMaintenance.ps1 (Temp/Shaders/WinSxS cleanup, SSD-only TRIM, DISM/SFC repair)
      - scripts\Host-Tools\Purge-PendingWindowsUpdate.ps1 (safe Windows Update queue & SoftwareDistribution reset)

    Hardware-aware storage protection: executes ReTrim exclusively on SSD/NVMe volumes (never defrags SSDs).
    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Analyze', 'Express', 'Deep', 'Repair', 'PurgeWU', 'Shaders', 'Trim')]
    [string]$Mode = 'Analyze',

    [switch]$IncludeWinSxS,
    [switch]$IncludeRepair,
    [switch]$IncludeTrim,
    [switch]$IncludeShaders,
    [switch]$IncludePurgeWU,
    [switch]$IncludeWinUpdate,
    [switch]$IncludeDriverStore,
    [switch]$IncludeCbsLogs,
    [switch]$IncludeDeployment,
    [switch]$IncludeTemp,
    [switch]$IncludeWerDumps,
    [switch]$IncludeAppxOrphans,
    [switch]$IncludeCryptNet,
    [switch]$IncludeBrowsers,
    [switch]$IncludeRecycleBin,
    [switch]$IncludeNgen,
    [switch]$ResetBase,
    [switch]$NoRestartServices,
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
$isSimulated = ($PSBoundParameters.ContainsKey('WhatIf') -or $WhatIfPreference)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# Expand preset mode flags
switch ($Mode) {
    'Express' { $IncludeShaders = $true; $IncludeTrim = $true }
    'Deep'    { $IncludeShaders = $true; $IncludeTrim = $true; $IncludeWinSxS = $true }
    'Repair'  { $IncludeRepair = $true }
    'PurgeWU' { $IncludePurgeWU = $true }
    'Shaders' { $IncludeShaders = $true }
    'Trim'    { $IncludeTrim = $true }
}

function Measure-DirectoryBytes {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return 0L }
    $sum = (Get-ChildItem -LiteralPath $Path -File -Recurse -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    if ($null -eq $sum) { return 0L }
    return [long]$sum
}

function Clear-DirectorySafely {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([string]$Path, [string]$Label)

    if (-not (Test-Path -LiteralPath $Path)) { return 0L }
    $freed = 0L
    $files = @(Get-ChildItem -LiteralPath $Path -File -Recurse -ErrorAction SilentlyContinue)
    foreach ($f in $files) {
        if ($PSCmdlet.ShouldProcess($f.FullName, "Clean $Label")) {
            try {
                $len = [long]$f.Length
                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                $freed += $len
            } catch {
                Write-Verbose "[Maintenance] In-use file skipped in ${Label}: $($f.Name)"
            }
        }
    }
    return $freed
}

function Invoke-RomanOSPendingWindowsUpdatePurge {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([switch]$SkipServiceRestart)

    if (-not $isAdmin -and -not $isSimulated) {
        throw "Administrator privileges are required to purge pending Windows Update queues."
    }

    $services = @('wuauserv', 'bits', 'cryptsvc', 'msiserver')
    $freedBytes = 0L

    if ($PSCmdlet.ShouldProcess('Windows Update Services & Cache', 'Stop WU services and purge SoftwareDistribution/Download')) {
        foreach ($s in $services) {
            $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
            if ($svc -and $svc.Status -eq 'Running') {
                try { Stop-Service -Name $s -Force -ErrorAction Stop } catch {
                    Write-Warning "[PurgeWU] Could not stop service '$s': $($_.Exception.Message)"
                }
            }
        }

        $dlPath = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
        $freedBytes += Clear-DirectorySafely -Path $dlPath -Label 'WindowsUpdateDownload'

        $pendingXml = Join-Path $env:SystemRoot 'WinSxS\pending.xml'
        if (Test-Path -LiteralPath $pendingXml) {
            Write-Warning "[PurgeWU] pending.xml detected in WinSxS; reboot is recommended to let CBS commit safely rather than deleting pending.xml."
        }

        if (-not $SkipServiceRestart) {
            foreach ($s in @('cryptsvc', 'bits', 'wuauserv')) {
                try { Start-Service -Name $s -ErrorAction Stop } catch {
                    Write-Warning "[PurgeWU] Could not restart service '$s': $($_.Exception.Message)"
                }
            }
        }
    }

    return [PSCustomObject]@{ Purged = $true; FreedMB = [math]::Round($freedBytes / 1MB, 2) }
}

if ($MyInvocation.InvocationName -ne '.') {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $tempDirs = @(
        @{ Label = 'UserTemp';    Path = $env:TEMP },
        @{ Label = 'WindowsTemp'; Path = (Join-Path $env:SystemRoot 'Temp') },
        @{ Label = 'WERDumps';    Path = (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportArchive') }
    )
    $shaderDirs = @(
        @{ Label = 'D3DSCache';      Path = (Join-Path $env:LOCALAPPDATA 'D3DSCache') },
        @{ Label = 'NvidiaDXCache';  Path = (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache') },
        @{ Label = 'NvidiaGLCache';  Path = (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache') },
        @{ Label = 'AmdDxCache';     Path = (Join-Path $env:LOCALAPPDATA 'AMD\DxCache') },
        @{ Label = 'IntelShader';    Path = (Join-Path $env:LOCALAPPDATA 'Intel\ShaderCache') }
    )

    if ($Mode -eq 'Analyze') {
        $reclaimable = 0L
        $breakdown = [ordered]@{}
        foreach ($d in ($tempDirs + $shaderDirs)) {
            $b = Measure-DirectoryBytes -Path $d.Path
            $reclaimable += $b
            $breakdown[$d.Label] = [math]::Round($b / 1MB, 2)
        }
        $wuBytes = Measure-DirectoryBytes -Path (Join-Path $env:SystemRoot 'SoftwareDistribution\Download')
        $reclaimable += $wuBytes
        $breakdown['WindowsUpdateCache'] = [math]::Round($wuBytes / 1MB, 2)

        $res = [PSCustomObject]@{
            Mode            = 'Analyze'
            ReclaimableMB   = [math]::Round($reclaimable / 1MB, 2)
            BreakdownMB     = [PSCustomObject]$breakdown
            DurationSeconds = [math]::Round($sw.Elapsed.TotalSeconds, 2)
        }
        if (-not $Quiet) {
            Write-Host "=== romanOS MAINTENANCE STORAGE ANALYSIS ===" -ForegroundColor Cyan
            Write-Host "  Total Reclaimable Estimate : $($res.ReclaimableMB) MB" -ForegroundColor Yellow
            foreach ($k in $breakdown.Keys) { Write-Host ("  - {0,-22} : {1,8} MB" -f $k, $breakdown[$k]) -ForegroundColor Gray }
        }
        if ($PassThru) { return $res }
        return
    }

    $freedTotal = 0L
    $trimmedVolumes = @()
    $wuPurged = $null
    $repairExecuted = $false

    if ($Mode -in @('Express', 'Deep') -or $IncludeTemp -or $IncludeWerDumps -or $IncludeCbsLogs) {
        foreach ($d in $tempDirs) { $freedTotal += Clear-DirectorySafely -Path $d.Path -Label $d.Label }
    }
    if ($IncludeWinUpdate) { $IncludePurgeWU = $true }
    if ($IncludeRecycleBin) {
        if ($PSCmdlet.ShouldProcess('Recycle Bin', 'Clear-RecycleBin -Force')) {
            try { Clear-RecycleBin -Force -ErrorAction Stop } catch { Write-Warning "[Maintenance] Recycle Bin warning: $($_.Exception.Message)" }
        }
    }
    if ($IncludeNgen -and $isAdmin) {
        $ngenExe = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\ngen.exe'
        if ((Test-Path -LiteralPath $ngenExe) -and $PSCmdlet.ShouldProcess($ngenExe, 'Run ngen.exe executeQueuedItems')) {
            & $ngenExe executeQueuedItems 2>&1 | Out-Null
        }
    }
    if ($IncludeShaders) {
        foreach ($d in $shaderDirs) { $freedTotal += Clear-DirectorySafely -Path $d.Path -Label $d.Label }
    }
    if ($IncludePurgeWU) {
        $wuPurged = Invoke-RomanOSPendingWindowsUpdatePurge -SkipServiceRestart:$NoRestartServices
        $freedTotal += [long]($wuPurged.FreedMB * 1MB)
    }
    if ($IncludeTrim -and $isAdmin) {
        try {
            $ssdDisks = @(Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.MediaType -eq 'SSD' })
            foreach ($disk in $ssdDisks) {
                $vols = @(Get-Partition -DiskNumber $disk.DeviceId -ErrorAction SilentlyContinue | Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })
                foreach ($v in $vols) {
                    if ($PSCmdlet.ShouldProcess("$($v.DriveLetter):", 'Execute SSD/NVMe ReTrim')) {
                        Optimize-Volume -DriveLetter $v.DriveLetter -ReTrim -ErrorAction SilentlyContinue
                        $trimmedVolumes += "$($v.DriveLetter):"
                    }
                }
            }
        } catch {
            Write-Warning "[Maintenance] SSD ReTrim skipped: $($_.Exception.Message)"
        }
    }
    if ($IncludeWinSxS -and $isAdmin) {
        $dismArgs = @('/Online', '/Cleanup-Image', '/StartComponentCleanup')
        if ($ResetBase) { $dismArgs += '/ResetBase' }
        if ($PSCmdlet.ShouldProcess('WinSxS Component Store', "DISM $($dismArgs -join ' ')")) {
            & dism.exe @dismArgs 2>&1 | Out-Null
        }
    }
    if ($IncludeRepair -and $isAdmin) {
        if ($PSCmdlet.ShouldProcess('Windows System Image', 'DISM /RestoreHealth and sfc /scannow')) {
            & dism.exe /Online /Cleanup-Image /RestoreHealth 2>&1 | Out-Null
            & sfc.exe /scannow 2>&1 | Out-Null
            $repairExecuted = $true
        }
    }

    $sw.Stop()
    $out = [PSCustomObject]@{
        Mode            = $Mode
        FreedMB         = [math]::Round($freedTotal / 1MB, 2)
        TrimmedVolumes  = $trimmedVolumes
        PurgeWU         = $wuPurged
        RepairExecuted  = $repairExecuted
        DurationSeconds = [math]::Round($sw.Elapsed.TotalSeconds, 2)
    }
    if (-not $Quiet) {
        Write-Host "  [OK] Maintenance ($Mode) completed in $($out.DurationSeconds)s | Freed: $($out.FreedMB) MB | Trimmed SSDs: $($trimmedVolumes -join ', ')" -ForegroundColor Green
    }
    if ($PassThru) { return $out }
}
