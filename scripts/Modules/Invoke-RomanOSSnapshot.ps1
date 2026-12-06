<#
.SYNOPSIS
    romanOS Transactional System Snapshot & VSS Manager (Invoke-RomanOSSnapshot.ps1)

.DESCRIPTION
    Canonical snapshot engine replacing Manage-SystemSnapshots.ps1. Captures and
    restores Windows registry policies, service startup states, power plan GUIDs,
    and optional Windows Volume Shadow Copy (VSS) System Restore points.
    Supports Export/Import ZIP archives for portable configuration transfer.

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Status', 'List', 'Create', 'Restore', 'Delete', 'Export', 'Import')]
    [string]$Action = 'List',

    [string]$Name = '',
    [string]$Description = 'romanOS Transactional Snapshot',
    [string]$SnapshotId = '',
    [string]$SnapshotDirectory = '',
    [switch]$IncludeVSS,
    [string]$ExportZipPath = '',
    [string]$ImportZipPath = '',
    [switch]$Force,
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
$isSimulated = ($PSBoundParameters.ContainsKey('WhatIf') -or $WhatIfPreference)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# Default snapshot store under %ProgramData%\romanOS\Snapshots (fallback %LOCALAPPDATA%)
if ([string]::IsNullOrWhiteSpace($SnapshotDirectory)) {
    $baseData = if ($isAdmin -and $env:ProgramData) { $env:ProgramData } else { $env:LOCALAPPDATA }
    $SnapshotDirectory = Join-Path (Join-Path $baseData 'romanOS') 'Snapshots'
}

$script:TrackedRegistryKeys = @(
    'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile',
    'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games',
    'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl',
    'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management',
    'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel',
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection',
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
)

$script:TrackedServices = @(
    'DiagTrack', 'dmwappushservice', 'WSearch', 'SysMain', 'wuauserv', 'UsoSvc',
    'BITS', 'Spooler', 'bthserv', 'DPS', 'PcaSvc', 'DusmSvc', 'vmms', 'HNS', 'bam'
)

function Get-RomanOSSnapshotList {
    [CmdletBinding()]
    param([string]$StoreDir)

    if (-not (Test-Path -LiteralPath $StoreDir)) { return @() }
    $items = [System.Collections.Generic.List[PSCustomObject]]::new()
    foreach ($dir in @(Get-ChildItem -LiteralPath $StoreDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        $metaPath = Join-Path $dir.FullName 'snapshot.json'
        if (Test-Path -LiteralPath $metaPath) {
            try {
                $doc = [System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                $items.Add([PSCustomObject]@{
                    Id          = $doc.Id
                    Name        = $doc.Name
                    Description = $doc.Description
                    Timestamp   = $doc.Timestamp
                    HasVSS      = [bool]$doc.HasVSS
                    Path        = $dir.FullName
                })
            } catch {
                Write-Warning "[Invoke-RomanOSSnapshot] Unreadable metadata '$metaPath': $($_.Exception.Message)"
            }
        }
    }
    return @($items)
}

function New-RomanOSTransactionalSnapshot {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$StoreDir,
        [string]$SnapName,
        [string]$SnapDesc,
        [switch]$WithVSS
    )

    $id = "SNAP-" + (Get-Date -Format 'yyyyMMdd_HHmmss')
    if (-not $SnapName) { $SnapName = $id }
    $snapDir = Join-Path $StoreDir $id

    $regCapture = [ordered]@{}
    foreach ($rk in $script:TrackedRegistryKeys) {
        if (Test-Path -LiteralPath $rk) {
            try {
                $props = Get-ItemProperty -LiteralPath $rk -ErrorAction Stop
                $vals = [ordered]@{}
                foreach ($p in $props.PSObject.Properties) {
                    if ($p.Name -notin @('PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider')) {
                        $vals[$p.Name] = $p.Value
                    }
                }
                $regCapture[$rk] = $vals
            } catch {
                Write-Warning "[Invoke-RomanOSSnapshot] Failed reading registry '$rk': $($_.Exception.Message)"
            }
        }
    }

    $svcCapture = [ordered]@{}
    foreach ($svcName in $script:TrackedServices) {
        $s = Get-Service -Name $svcName -ErrorAction SilentlyContinue
        if ($s) { $svcCapture[$svcName] = @{ Status = $s.Status.ToString(); StartType = $s.StartType.ToString() } }
    }

    $powerGuid = ''
    try {
        $out = & powercfg /getactivescheme 2>&1
        if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { $powerGuid = $matches[1] }
    } catch {
        Write-Warning "[Invoke-RomanOSSnapshot] Failed reading active power plan: $($_.Exception.Message)"
    }

    $vssCreated = $false
    if ($PSCmdlet.ShouldProcess($snapDir, "Create transactional snapshot '$SnapName'")) {
        if (-not (Test-Path -LiteralPath $snapDir)) { New-Item -ItemType Directory -Path $snapDir -Force | Out-Null }

        if ($WithVSS -and $isAdmin) {
            try {
                Checkpoint-Computer -Description "romanOS: $SnapName" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
                $vssCreated = $true
            } catch {
                Write-Warning "[Invoke-RomanOSSnapshot] VSS Checkpoint-Computer warning: $($_.Exception.Message)"
            }
        }

        $payload = [ordered]@{
            Id              = $id
            Name            = $SnapName
            Description     = $SnapDesc
            Timestamp       = (Get-Date).ToString('o')
            ComputerName    = $env:COMPUTERNAME
            HasVSS          = $vssCreated
            ActivePowerGuid = $powerGuid
            Registry        = $regCapture
            Services        = $svcCapture
        }
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText((Join-Path $snapDir 'snapshot.json'), ($payload | ConvertTo-Json -Depth 6), $utf8NoBom)
    }

    return [PSCustomObject]@{ Id = $id; Name = $SnapName; Path = $snapDir; HasVSS = $vssCreated; RegistryKeys = $regCapture.Count; Services = $svcCapture.Count }
}

function Restore-RomanOSTransactionalSnapshot {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$StoreDir,
        [string]$TargetId
    )

    $snaps = Get-RomanOSSnapshotList -StoreDir $StoreDir
    $target = if ($TargetId) { $snaps | Where-Object { $_.Id -ieq $TargetId -or $_.Name -ieq $TargetId } | Select-Object -First 1 } else { $snaps | Select-Object -First 1 }
    if (-not $target) {
        throw "Snapshot '$TargetId' not found in '$StoreDir'."
    }

    $metaPath = Join-Path $target.Path 'snapshot.json'
    $doc = [System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $regRestored = 0; $svcRestored = 0

    if ($PSCmdlet.ShouldProcess($target.Id, "Restore snapshot '$($target.Name)'")) {
        foreach ($rkProp in $doc.Registry.PSObject.Properties) {
            $rk = $rkProp.Name
            if (-not (Test-Path -LiteralPath $rk)) { New-Item -Path $rk -Force -ErrorAction SilentlyContinue | Out-Null }
            foreach ($vp in $rkProp.Value.PSObject.Properties) {
                try {
                    Set-ItemProperty -LiteralPath $rk -Name $vp.Name -Value $vp.Value -Force -ErrorAction Stop
                    $regRestored++
                } catch {
                    Write-Warning "[Restore] Failed setting '$rk\$($vp.Name)': $($_.Exception.Message)"
                }
            }
        }
        foreach ($sp in $doc.Services.PSObject.Properties) {
            try {
                if ($sp.Value.StartType) {
                    Set-Service -Name $sp.Name -StartupType $sp.Value.StartType -ErrorAction Stop
                    $svcRestored++
                }
            } catch {
                Write-Warning "[Restore] Failed restoring service '$($sp.Name)': $($_.Exception.Message)"
            }
        }
        if ($doc.ActivePowerGuid) {
            & powercfg /setactive $doc.ActivePowerGuid 2>&1 | Out-Null
        }
    }

    return [PSCustomObject]@{ Success = $true; Id = $target.Id; RegistryRestored = $regRestored; ServicesRestored = $svcRestored }
}

if ($MyInvocation.InvocationName -ne '.') {
    switch ($Action) {
        { $_ -in @('List', 'Status') } {
            $list = @(Get-RomanOSSnapshotList -StoreDir $SnapshotDirectory)
            if (-not $Quiet) {
                Write-Host "=== romanOS SYSTEM SNAPSHOTS ($($list.Count) found) ===" -ForegroundColor Cyan
                Write-Host "  Store : $SnapshotDirectory" -ForegroundColor DarkGray
                foreach ($s in $list) {
                    Write-Host ("  - {0} | {1} | {2} | VSS={3}" -f $s.Id, $s.Name, $s.Timestamp, $s.HasVSS) -ForegroundColor White
                }
            }
            if ($PassThru) { return $list }
            return
        }
        'Create' {
            $res = New-RomanOSTransactionalSnapshot -StoreDir $SnapshotDirectory -SnapName $Name -SnapDesc $Description -WithVSS:$IncludeVSS
            if (-not $Quiet) { Write-Host "  [OK] Snapshot created: $($res.Id) ($($res.Name)) | RegKeys=$($res.RegistryKeys) | Services=$($res.Services) | VSS=$($res.HasVSS)" -ForegroundColor Green }
            if ($PassThru) { return $res }
            return
        }
        'Restore' {
            $res = Restore-RomanOSTransactionalSnapshot -StoreDir $SnapshotDirectory -TargetId $SnapshotId
            if (-not $Quiet) { Write-Host "  [OK] Snapshot restored: $($res.Id) | RegValues=$($res.RegistryRestored) | Services=$($res.ServicesRestored)" -ForegroundColor Green }
            if ($PassThru) { return $res }
            return
        }
        'Delete' {
            if (-not $SnapshotId) { throw "Parameter -SnapshotId is required for Delete action." }
            $targetPath = Join-Path $SnapshotDirectory $SnapshotId
            if ((Test-Path -LiteralPath $targetPath) -and $PSCmdlet.ShouldProcess($targetPath, 'Delete snapshot')) {
                Remove-Item -LiteralPath $targetPath -Recurse -Force -ErrorAction Stop
                if (-not $Quiet) { Write-Host "  [OK] Snapshot deleted: $SnapshotId" -ForegroundColor Green }
            }
            if ($PassThru) { return [PSCustomObject]@{ Deleted = $SnapshotId; Success = $true } }
            return
        }
        'Export' {
            if (-not $ExportZipPath) { $ExportZipPath = Join-Path $env:TEMP "romanOS_Snapshot_$(Get-Date -Format 'yyyyMMdd_HHmmss').zip" }
            $snaps = @(Get-RomanOSSnapshotList -StoreDir $SnapshotDirectory)
            $target = if ($SnapshotId) { $snaps | Where-Object { $_.Id -ieq $SnapshotId } | Select-Object -First 1 } else { $snaps | Select-Object -First 1 }
            if (-not $target) { throw "No snapshot available to export." }
            if ($PSCmdlet.ShouldProcess($ExportZipPath, "Export snapshot $($target.Id)")) {
                Compress-Archive -Path "$($target.Path)\*" -DestinationPath $ExportZipPath -Force
            }
            if ($PassThru) { return [PSCustomObject]@{ Success = $true; ZipPath = $ExportZipPath; SnapshotId = $target.Id } }
            return
        }
        'Import' {
            if (-not $ImportZipPath -or -not (Test-Path -LiteralPath $ImportZipPath)) { throw "Valid -ImportZipPath is required." }
            $destId = "SNAP_IMPORT_" + (Get-Date -Format 'yyyyMMdd_HHmmss')
            $destDir = Join-Path $SnapshotDirectory $destId
            if ($PSCmdlet.ShouldProcess($destDir, "Import snapshot from $ImportZipPath")) {
                New-Item -ItemType Directory -Path $destDir -Force | Out-Null
                Expand-Archive -LiteralPath $ImportZipPath -DestinationPath $destDir -Force
            }
            if ($PassThru) { return [PSCustomObject]@{ Success = $true; ImportedId = $destId; Path = $destDir } }
            return
        }
    }
}
