<#
.SYNOPSIS
    romanOS Unified Hardware Driver Manager (Invoke-RomanOSDrivers.ps1)

.DESCRIPTION
    Canonical driver management module absorbing:
      - scripts\Drivers\Backup-HardwareDrivers.ps1 (Export-WindowsDriver + pnputil fallback + Drivers-Manifest.json)
      - scripts\Drivers\Clean-DriverStore.ps1 (semantic version/date pruning of obsolete oem*.inf while protecting active drivers)
      - scripts\Drivers\Get-CriticalDrivers.ps1 (Intel RST VMD F6 + Red Hat VirtIO Storage/NetKVM downloaders)

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Status', 'Backup', 'Clean', 'Download')]
    [string]$Action = 'Status',

    [ValidateSet('All', 'IntelVMD', 'VirtIO')]
    [string]$Package = 'All',

    [string]$DestinationPath = '',
    [switch]$IncludeInbox,
    [switch]$Force,
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
$isSimulated = ($PSBoundParameters.ContainsKey('WhatIf') -or $WhatIfPreference)

# Resolve Core engines
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$coreDirs = @(
    (Join-Path (Split-Path $scriptDir -Parent) 'Core'),
    (Join-Path $scriptDir 'Core'),
    (Join-Path $env:SystemRoot 'Setup\Scripts\Core')
)
foreach ($d in $coreDirs) {
    $hwCand = Join-Path $d 'RomanOS.Hardware.ps1'
    if (Test-Path -LiteralPath $hwCand) { . $hwCand; break }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$hwProfile = if (Get-Command 'Get-SystemHardwareProfile' -ErrorAction SilentlyContinue) {
    try { Get-SystemHardwareProfile } catch { Write-Warning "[Invoke-RomanOSDrivers] Hardware profile warning: $($_.Exception.Message)"; $null }
} else { $null }

# Resolve default driver storage directory
if ([string]::IsNullOrWhiteSpace($DestinationPath)) {
    $repoRoot = Split-Path (Split-Path $scriptDir -Parent) -Parent
    $DestinationPath = Join-Path $repoRoot 'Drivers'
}
$DestinationPath = [System.IO.Path]::GetFullPath($DestinationPath)

function Get-RomanOSDriverStoreInventory {
    [CmdletBinding()]
    param()

    $activeInf = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    try {
        foreach ($ad in @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop)) {
            if ($ad.InfName) { [void]$activeInf.Add($ad.InfName) }
        }
    } catch {
        Write-Warning "[Invoke-RomanOSDrivers] Win32_PnPSignedDriver query warning: $($_.Exception.Message)"
    }

    $pnpLines = & pnputil.exe /enum-drivers 2>&1
    $oemList = [System.Collections.Generic.List[PSCustomObject]]::new()
    $cur = $null
    foreach ($line in $pnpLines) {
        $t = "$line".Trim()
        if ($t -match '^(?:Published Name|Nombre publicado)\s*:\s*(oem\d+\.inf)$') {
            if ($cur) { $oemList.Add([PSCustomObject]$cur) }
            $cur = [ordered]@{
                PublishedName = $matches[1]; OriginalFileName = ''; ClassName = ''; ProviderName = ''
                DriverDate = ''; DriverVersion = ''; InUse = $false; ParsedVersion = [version]'0.0.0.0'; ParsedDate = [datetime]::MinValue
            }
        } elseif ($cur) {
            if     ($t -match '^(?:Original Name|Nombre original)\s*:\s*(.+)$')       { $cur.OriginalFileName = $matches[1].Trim() }
            elseif ($t -match '^(?:Class Name|Nombre de clase)\s*:\s*(.+)$')         { $cur.ClassName        = $matches[1].Trim() }
            elseif ($t -match '^(?:Provider Name|Nombre de proveedor)\s*:\s*(.+)$')  { $cur.ProviderName     = $matches[1].Trim() }
            elseif ($t -match '^(?:Driver Date|Fecha de controlador)\s*:\s*(.+)$')   { $cur.DriverDate       = $matches[1].Trim() }
            elseif ($t -match '^(?:Driver Version|Versi.+n de controlador)\s*:\s*(.+)$') { $cur.DriverVersion = $matches[1].Trim() }
        }
    }
    if ($cur) { $oemList.Add([PSCustomObject]$cur) }

    foreach ($oem in $oemList) {
        if ($activeInf.Contains($oem.PublishedName)) { $oem.InUse = $true }
        if ($oem.DriverVersion -match '(\d+\.\d+(?:\.\d+){0,2})') {
            try { $oem.ParsedVersion = [version]$matches[1] } catch { $oem.ParsedVersion = [version]'0.0.0.0' }
        }
        if ($oem.DriverDate -match '(\d{1,2}[\/\-]\d{1,2}[\/\-]\d{4}|\d{4}[\/\-]\d{1,2}[\/\-]\d{1,2})') {
            try { $oem.ParsedDate = [datetime]::Parse($matches[1], [System.Globalization.CultureInfo]::InvariantCulture) } catch { $oem.ParsedDate = [datetime]::MinValue }
        }
    }

    $obsolete = [System.Collections.Generic.List[PSCustomObject]]::new()
    foreach ($grp in ($oemList | Group-Object -Property OriginalFileName, ProviderName)) {
        if ($grp.Count -gt 1) {
            $sorted = @($grp.Group | Sort-Object -Property ParsedVersion, ParsedDate, DriverVersion -Descending)
            for ($i = 1; $i -lt $sorted.Count; $i++) {
                if (-not $sorted[$i].InUse) { $obsolete.Add($sorted[$i]) }
            }
        }
    }

    return [PSCustomObject]@{
        ActiveHardwareDrivers = $activeInf.Count
        TotalOemPackages      = $oemList.Count
        ObsoleteCandidates    = $obsolete
        AllPackages           = $oemList
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    switch ($Action) {
        'Status' {
            $inv = Get-RomanOSDriverStoreInventory
            if (-not $Quiet) {
                Write-Host "=== romanOS DRIVER STORE STATUS ===" -ForegroundColor Cyan
                Write-Host "  Active Hardware Drivers : $($inv.ActiveHardwareDrivers)" -ForegroundColor White
                Write-Host "  Total OEM Packages      : $($inv.TotalOemPackages)" -ForegroundColor White
                Write-Host "  Obsolete Duplicates     : $($inv.ObsoleteCandidates.Count)" -ForegroundColor $(if ($inv.ObsoleteCandidates.Count -gt 0) { 'Yellow' } else { 'Green' })
            }
            if ($PassThru) { return $inv }
            return
        }

        'Backup' {
            if (-not $isAdmin -and -not $isSimulated) {
                Write-Warning "[Invoke-RomanOSDrivers] Administrator privileges are required to export host drivers."
                if ($PassThru) { return [PSCustomObject]@{ Success = $false; Error = 'ElevationRequired' } }
                exit 1
            }
            if (-not (Test-Path -LiteralPath $DestinationPath)) {
                if ($PSCmdlet.ShouldProcess($DestinationPath, 'Create driver backup directory')) {
                    New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null
                }
            }
            $exported = 0; $method = 'Export-WindowsDriver'; $manifestList = [System.Collections.Generic.List[PSCustomObject]]::new()
            if ($PSCmdlet.ShouldProcess($DestinationPath, 'Export third-party host drivers')) {
                try {
                    $drivers = Export-WindowsDriver -Online -Destination $DestinationPath -ErrorAction Stop
                    $exported = @($drivers).Count
                    foreach ($drv in @($drivers)) {
                        $manifestList.Add([PSCustomObject]@{
                            Driver = $drv.Driver; OriginalFileName = $drv.OriginalFileName
                            ProviderName = $drv.ProviderName; ClassName = $drv.ClassName; Version = $drv.Version; Date = $drv.Date
                        })
                    }
                } catch {
                    Write-Warning "[Invoke-RomanOSDrivers] Export-WindowsDriver fallback to pnputil.exe: $($_.Exception.Message)"
                    $method = 'pnputil.exe /export-driver'
                    $proc = Start-Process -FilePath 'pnputil.exe' -ArgumentList @('/export-driver', '*', "`"$DestinationPath`"") -Wait -NoNewWindow -PassThru
                    if ($proc.ExitCode -eq 0) {
                        $infs = @(Get-ChildItem -LiteralPath $DestinationPath -Filter '*.inf' -Recurse -File -ErrorAction SilentlyContinue)
                        $exported = $infs.Count
                        foreach ($inf in $infs) {
                            $manifestList.Add([PSCustomObject]@{
                                Driver = $inf.Name; OriginalFileName = $inf.Name; ProviderName = 'OEM'
                                ClassName = 'DriverPackage'; Version = 'Exported'; Date = (Get-Date).ToString('yyyy-MM-dd')
                            })
                        }
                    }
                }
                if ($exported -gt 0) {
                    $manifestPath = Join-Path $DestinationPath 'Drivers-Manifest.json'
                    $manifest = [PSCustomObject]@{
                        Timestamp    = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
                        ComputerName = $env:COMPUTERNAME
                        ExportMethod = $method
                        TotalDrivers = $exported
                        Drivers      = $manifestList
                    }
                    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
                    [System.IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 4), $utf8NoBom)
                }
            }
            $out = [PSCustomObject]@{ Success = ($exported -gt 0 -or $isSimulated); TotalExported = $exported; Destination = $DestinationPath; Method = $method }
            if (-not $Quiet) { Write-Host "  [OK] Drivers exported: $exported -> $DestinationPath ($method)" -ForegroundColor Green }
            if ($PassThru) { return $out }
            return
        }

        'Clean' {
            if (-not $isAdmin -and -not $isSimulated) {
                Write-Warning "[Invoke-RomanOSDrivers] Administrator privileges required to prune DriverStore."
                if ($PassThru) { return [PSCustomObject]@{ Success = $false; Error = 'ElevationRequired'; RemovedCount = 0 } }
                return
            }
            if ($hwProfile -and $hwProfile.Platform -and $hwProfile.Platform.IsBatteryLow -and -not $isSimulated) {
                Write-Warning "[Invoke-RomanOSDrivers] Critical battery level ($($hwProfile.Platform.BatteryChargePercent)%). Skipping PnP removal."
                if ($PassThru) { return [PSCustomObject]@{ Success = $true; RemovedCount = 0; SkippedByBattery = $true } }
                return
            }
            $inv = Get-RomanOSDriverStoreInventory
            if (-not $Unattended -and -not $Force -and -not $isSimulated) {
                Write-Host "=== romanOS DRIVERSTORE MAINTENANCE ===" -ForegroundColor Cyan
                Write-Host "  Total Third-Party Drivers : $($inv.TotalDrivers)" -ForegroundColor White
                Write-Host "  Obsolete Driver Candidates: $($inv.ObsoleteCandidates.Count)" -ForegroundColor Yellow
                foreach ($c in $inv.ObsoleteCandidates) {
                    Write-Host "    - $($c.PublishedName) | $($c.ClassName) | $($c.ProviderName) | v$($c.DriverVersion)" -ForegroundColor Gray
                }
                if ($inv.ObsoleteCandidates.Count -eq 0) {
                    Write-Host "`n  [OK] DriverStore is already clean (0 obsolete duplicate packages)." -ForegroundColor Green
                    if (-not [Console]::IsInputRedirected) { $null = Read-Host '  Press Enter to close' }
                    if ($PassThru) { return [PSCustomObject]@{ Success = $true; Candidates = 0; RemovedCount = 0; FailedCount = 0 } }
                    return
                }
                $confirm = Read-Host "`n  Confirm removal of $($inv.ObsoleteCandidates.Count) obsolete driver package(s)? [Y/N]"
                if ($confirm -notmatch '^[YySs]') {
                    Write-Host "  [i] Operation cancelled by user. Zero drivers removed." -ForegroundColor Yellow
                    if (-not [Console]::IsInputRedirected) { $null = Read-Host '  Press Enter to close' }
                    return
                }
            }
            $removed = 0; $failed = 0
            foreach ($cand in $inv.ObsoleteCandidates) {
                if ($PSCmdlet.ShouldProcess($cand.PublishedName, "Remove obsolete driver $($cand.OriginalFileName) ($($cand.DriverVersion))")) {
                    $null = & pnputil.exe /delete-driver "$($cand.PublishedName)" /uninstall 2>&1
                    if ($LASTEXITCODE -eq 0) { $removed++ } else { $failed++ }
                }
            }
            if (-not $Quiet) { Write-Host "  [OK] DriverStore cleanup finished: Removed=$removed | Protected/Skipped=$failed | Candidates=$($inv.ObsoleteCandidates.Count)" -ForegroundColor Green }
            if (-not $Unattended -and -not $Force -and -not $isSimulated -and -not [Console]::IsInputRedirected) {
                $null = Read-Host '  Press Enter to close'
            }
            if ($PassThru) { return [PSCustomObject]@{ Success = $true; Candidates = $inv.ObsoleteCandidates.Count; RemovedCount = $removed; FailedCount = $failed } }
            return
        }

        'Download' {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $storageDir = Join-Path $DestinationPath 'Storage'
            if (-not (Test-Path -LiteralPath $storageDir) -and $PSCmdlet.ShouldProcess($storageDir, 'Create driver storage directory')) {
                New-Item -ItemType Directory -Path $storageDir -Force | Out-Null
            }
            $catalog = @(
                @{ Id = 'IntelVMD'; Name = 'Intel RST VMD F6 Floppy Driver (Gen 11-14)'; TargetDir = (Join-Path $storageDir 'Intel-VMD'); DownloadUrl = 'https://downloadmirror.intel.com/784365/f6vmdflpy-x64.zip'; FileName = 'f6vmdflpy-x64.zip' },
                @{ Id = 'VirtIO';   Name = 'Red Hat VirtIO Storage & NetKVM Drivers';     TargetDir = (Join-Path $storageDir 'VirtIO-Storage'); DownloadUrl = 'https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/latest-virtio/virtio-win.iso'; FileName = 'virtio-win.iso' }
            )
            $selected = if ($Package -eq 'All') { $catalog } else { @($catalog | Where-Object { $_.Id -eq $Package }) }
            foreach ($pkg in $selected) {
                if (-not (Test-Path -LiteralPath $pkg.TargetDir) -and $PSCmdlet.ShouldProcess($pkg.TargetDir, 'Create package directory')) {
                    New-Item -ItemType Directory -Path $pkg.TargetDir -Force | Out-Null
                }
                $existing = @(Get-ChildItem -LiteralPath $pkg.TargetDir -Filter '*.inf' -Recurse -File -ErrorAction SilentlyContinue)
                if ($existing.Count -gt 0) {
                    if (-not $Quiet) { Write-Host "  [OK] $($pkg.Id) already present ($($existing.Count) .inf files)." -ForegroundColor Green }
                    continue
                }
                if ($PSCmdlet.ShouldProcess($pkg.Name, "Download and extract from $($pkg.DownloadUrl)")) {
                    $tmpFile = Join-Path $env:TEMP $pkg.FileName
                    try {
                        $wc = New-Object System.Net.WebClient
                        $wc.Headers.Add('User-Agent', 'romanOS-DriverManager/4.0')
                        $wc.DownloadFile($pkg.DownloadUrl, $tmpFile)
                        if ($pkg.FileName.EndsWith('.zip')) {
                            Expand-Archive -LiteralPath $tmpFile -DestinationPath $pkg.TargetDir -Force
                        } elseif ($pkg.FileName.EndsWith('.iso')) {
                            $mnt = Mount-DiskImage -ImagePath $tmpFile -StorageType ISO -PassThru -ErrorAction Stop
                            try {
                                $dl = ($mnt | Get-Volume).DriveLetter
                                if ($dl) {
                                    $vioSrc = "${dl}:\viostor\w11\amd64"
                                    $netSrc = "${dl}:\NetKVM\w11\amd64"
                                    if (Test-Path -LiteralPath $vioSrc) { Copy-Item -Path "$vioSrc\*" -Destination $pkg.TargetDir -Recurse -Force }
                                    if (Test-Path -LiteralPath $netSrc) {
                                        $netDst = Join-Path $DestinationPath 'Network\VirtIO-Net'
                                        if (-not (Test-Path -LiteralPath $netDst)) { New-Item -ItemType Directory -Path $netDst -Force | Out-Null }
                                        Copy-Item -Path "$netSrc\*" -Destination $netDst -Recurse -Force
                                    }
                                }
                            } finally {
                                Dismount-DiskImage -ImagePath $tmpFile -ErrorAction SilentlyContinue | Out-Null
                            }
                        }
                    } catch {
                        Write-Warning "[Invoke-RomanOSDrivers] Download/extraction error for $($pkg.Id): $($_.Exception.Message)"
                    } finally {
                        if (Test-Path -LiteralPath $tmpFile) { Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue }
                    }
                }
            }
            if ($PassThru) { return $selected }
            return
        }
    }
}
