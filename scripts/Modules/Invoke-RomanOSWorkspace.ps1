<#
.SYNOPSIS
    romanOS Unified Workspace, App Profiles, Sandbox & Profile Migration Engine (Invoke-RomanOSWorkspace.ps1)

.DESCRIPTION
    Canonical post-install workspace provisioning module absorbing:
      - scripts\Modules\Deploy-AppProfiles.ps1 (curated WinGet app profiles & runtime deployment)
      - scripts\Host-Tools\Desplegar-Setup-Host.ps1 (post-install host provisioning orchestrator)
      - scripts\Modules\Invoke-LiveSandbox.ps1 (Windows Sandbox .wsb generator & launcher)
      - scripts\Modules\Migrar-Usuario-W11.ps1 (Windows 11 local user profile inspection & safe migration)

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Catalog', 'InstallApps', 'InstallRuntimes', 'Sandbox', 'SandboxStatus', 'MigrateUser', 'SetupHost')]
    [string]$Action = 'Catalog',

    [ValidateSet('Gaming', 'Workstation', 'Creator', 'Minimal', 'EsportsGamer', 'DevWorkstation', 'ContentCreator', 'SafeBase')]
    [string]$Profile = 'Gaming',

    [string[]]$Categories = @(),
    [string[]]$CustomPackages = @(),
    [switch]$AutoDetectHardware,
    [bool]$IncludeRuntimes = $true,

    [ValidateSet('Default', 'Hardened', 'Clean', 'SafeAnalysis', 'GameModding', 'DisposableBrowser')]
    [string]$SandboxPreset = 'Default',

    [string]$SharedFolder = '',
    [switch]$ReadOnlySharedFolder,
    [int]$MemoryInMB = 4096,
    [string]$OutputPath = '',

    [switch]$ListOnly,
    [string]$OldUser = '',
    [string]$NewUser = '',
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
$isSimulated = ($PSBoundParameters.ContainsKey('WhatIf') -or $WhatIfPreference)

$script:AppCatalog = @(
    [PSCustomObject]@{ Id = '7zip.7zip';                       Name = '7-Zip';                   Profiles = @('Gaming', 'Workstation', 'Creator', 'Minimal') },
    [PSCustomObject]@{ Id = 'Microsoft.VCRedist.2015+.x64';    Name = 'VC++ 2015-2022 x64';      Profiles = @('Gaming', 'Workstation', 'Creator', 'Minimal') },
    [PSCustomObject]@{ Id = 'Microsoft.DirectX';               Name = 'DirectX End-User Runtime';Profiles = @('Gaming', 'Creator') },
    [PSCustomObject]@{ Id = 'Valve.Steam';                     Name = 'Steam';                   Profiles = @('Gaming') },
    [PSCustomObject]@{ Id = 'Discord.Discord';                 Name = 'Discord';                 Profiles = @('Gaming', 'Creator') },
    [PSCustomObject]@{ Id = 'OBSProject.OBSStudio';            Name = 'OBS Studio';              Profiles = @('Gaming', 'Creator') },
    [PSCustomObject]@{ Id = 'Git.Git';                         Name = 'Git for Windows';         Profiles = @('Workstation') },
    [PSCustomObject]@{ Id = 'Microsoft.VisualStudioCode';      Name = 'Visual Studio Code';      Profiles = @('Workstation') },
    [PSCustomObject]@{ Id = 'Microsoft.PowerShell';            Name = 'PowerShell 7';            Profiles = @('Workstation') },
    [PSCustomObject]@{ Id = 'VideoLAN.VLC';                    Name = 'VLC Media Player';        Profiles = @('Gaming', 'Workstation', 'Creator') },
    [PSCustomObject]@{ Id = 'Brave.Brave';                     Name = 'Brave Browser';           Profiles = @('Gaming', 'Workstation', 'Creator') }
)

function New-RomanOSSandboxConfig {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Preset = 'Default',
        [string]$HostFolder = '',
        [switch]$ReadOnly,
        [int]$RamMB = 4096,
        [string]$OutFile = ''
    )

    if (-not $OutFile) {
        $OutFile = Join-Path $env:TEMP "romanOS_Sandbox_$Preset.wsb"
    }
    $vGpu = if ($Preset -in @('Hardened', 'SafeAnalysis')) { 'Disable' } else { 'Enable' }
    $net  = if ($Preset -in @('Hardened', 'SafeAnalysis')) { 'Disable' } else { 'Enable' }
    $clip = if ($Preset -in @('Hardened', 'SafeAnalysis')) { 'Disable' } else { 'Enable' }

    $mapXml = ''
    if ($HostFolder -and (Test-Path -LiteralPath $HostFolder)) {
        $roStr = if ($ReadOnly) { 'true' } else { 'false' }
        $mapXml = "  <MappedFolders><MappedFolder><HostFolder>$HostFolder</HostFolder><ReadOnly>$roStr</ReadOnly></MappedFolder></MappedFolders>`r`n"
    }

    $wsb = @"
<Configuration>
  <VGpu>$vGpu</VGpu>
  <Networking>$net</Networking>
  <ClipboardRedirection>$clip</ClipboardRedirection>
  <MemoryInMB>$RamMB</MemoryInMB>
$mapXml</Configuration>
"@

    if ($PSCmdlet.ShouldProcess($OutFile, "Write Windows Sandbox .wsb config ($Preset)")) {
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($OutFile, $wsb, $utf8NoBom)
    }

    $sandboxExe = Join-Path $env:SystemRoot 'System32\WindowsSandbox.exe'
    return [PSCustomObject]@{
        Preset           = $Preset
        WsbPath          = $OutFile
        SandboxInstalled = (Test-Path -LiteralPath $sandboxExe)
        MemoryInMB       = $RamMB
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $normProfile = switch ($Profile) {
        'EsportsGamer'   { 'Gaming' }
        'DevWorkstation' { 'Workstation' }
        'ContentCreator' { 'Creator' }
        'SafeBase'       { 'Minimal' }
        default          { $Profile }
    }

    switch ($Action) {
        'Catalog' {
            $filtered = @($script:AppCatalog | Where-Object { $_.Profiles -contains $normProfile })
            if (-not $Quiet) {
                Write-Host "=== romanOS WORKSPACE APP CATALOG (Profile: $normProfile - $($filtered.Count) apps) ===" -ForegroundColor Cyan
                foreach ($a in $filtered) { Write-Host ("  - {0,-32} ({1})" -f $a.Name, $a.Id) -ForegroundColor White }
            }
            if ($PassThru) { return $filtered }
            return
        }

        'InstallRuntimes' {
            $rtTargets = @('Microsoft.VCRedist.2015+.x64', 'Microsoft.DirectX')
            $installed = 0; $failed = 0
            foreach ($pkgId in $rtTargets) {
                if ($PSCmdlet.ShouldProcess($pkgId, 'Install essential runtime via WinGet')) {
                    $null = & winget.exe install --id $pkgId --exact --silent --accept-package-agreements --accept-source-agreements 2>&1
                    if ($LASTEXITCODE -eq 0) { $installed++ } else { $failed++ }
                }
            }
            if (-not $Quiet) { Write-Host "  [OK] Essential runtimes processed: Installed=$installed | Skipped/Failed=$failed" -ForegroundColor Green }
            if ($PassThru) { return [PSCustomObject]@{ Action = 'InstallRuntimes'; Installed = $installed; Failed = $failed } }
            return
        }

        'SandboxStatus' {
            $sandboxExe = Join-Path $env:SystemRoot 'System32\WindowsSandbox.exe'
            $installed = (Test-Path -LiteralPath $sandboxExe)
            if (-not $Quiet) { Write-Host "  Windows Sandbox Status: $(if ($installed) { 'Available (Installed)' } else { 'Not Installed (Enable Containers-DisposableClientVM)' })" -ForegroundColor $(if ($installed) { 'Green' } else { 'Yellow' }) }
            if ($PassThru) { return [PSCustomObject]@{ SandboxInstalled = $installed; Executable = $sandboxExe } }
            return
        }

        'InstallApps' {
            $winget = Get-Command 'winget.exe' -ErrorAction SilentlyContinue
            $targets = if ($CustomPackages.Count -gt 0) { $CustomPackages } else { @($script:AppCatalog | Where-Object { $_.Profiles -contains $normProfile } | ForEach-Object { $_.Id }) }
            $installed = 0; $failed = 0
            if (-not $winget -and -not $isSimulated) {
                Write-Warning "[Workspace] winget.exe is not installed on this host."
                if ($PassThru) { return [PSCustomObject]@{ Success = $false; Error = 'WinGetMissing'; Targets = $targets.Count } }
                return
            }
            foreach ($pkgId in $targets) {
                if ($PSCmdlet.ShouldProcess($pkgId, 'Install package via WinGet')) {
                    $null = & winget.exe install --id $pkgId --exact --silent --accept-package-agreements --accept-source-agreements 2>&1
                    if ($LASTEXITCODE -eq 0) { $installed++ } else { $failed++ }
                }
            }
            if (-not $Quiet) { Write-Host "  [OK] App deployment finished: Installed=$installed | Skipped/Failed=$failed" -ForegroundColor Green }
            if ($PassThru) { return [PSCustomObject]@{ Profile = $Profile; Targets = $targets.Count; Installed = $installed; Failed = $failed } }
            return
        }

        'Sandbox' {
            $sb = New-RomanOSSandboxConfig -Preset $SandboxPreset -HostFolder $SharedFolder -ReadOnly:$ReadOnlySharedFolder -RamMB $MemoryInMB -OutFile $OutputPath
            if (-not $Quiet) { Write-Host "  [OK] Sandbox config generated: $($sb.WsbPath) | Installed=$($sb.SandboxInstalled)" -ForegroundColor Green }
            if ($sb.SandboxInstalled -and -not $ListOnly -and $PSCmdlet.ShouldProcess($sb.WsbPath, 'Launch WindowsSandbox.exe')) {
                Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsSandbox.exe') -ArgumentList "`"$($sb.WsbPath)`""
            }
            if ($PassThru) { return $sb }
            return
        }

        'MigrateUser' {
            $profiles = @(Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue | Where-Object { -not $_.Special } | Select-Object LocalPath, SID, Loaded)
            if (-not $ListOnly -and -not ($OldUser -and $NewUser) -and -not $Unattended -and -not $Quiet -and -not $isSimulated -and -not [Console]::IsInputRedirected) {
                Write-Host "=== romanOS INTERACTIVE USER PROFILE MIGRATION WIZARD ===" -ForegroundColor Cyan
                foreach ($p in $profiles) { Write-Host "  - $($p.LocalPath) | Loaded=$($p.Loaded)" -ForegroundColor White }
                Write-Host ""
                $OldUser = (Read-Host '  Enter SOURCE username folder (under C:\Users, or Enter to cancel)').Trim()
                if (-not $OldUser) { return }
                $NewUser = (Read-Host '  Enter DESTINATION username folder (under C:\Users)').Trim()
                if (-not $NewUser) { return }
                $ans = Read-Host "  Sync Desktop/Documents/Downloads/Pictures/Music/Videos from '$OldUser' -> '$NewUser'? [Y/N]"
                if ($ans -notmatch '^[YySs]') {
                    Write-Host '  [i] Migration cancelled by user.' -ForegroundColor Yellow
                    $null = Read-Host '  Press Enter to close'
                    return
                }
            }
            if ($ListOnly -or -not ($OldUser -and $NewUser)) {
                if (-not $Quiet) {
                    Write-Host "=== romanOS USER PROFILES ($($profiles.Count) detected) ===" -ForegroundColor Cyan
                    foreach ($p in $profiles) { Write-Host "  - $($p.LocalPath) | Loaded=$($p.Loaded)" -ForegroundColor White }
                }
                if ($PassThru) { return $profiles }
                return
            }
            $srcPath = Join-Path "$env:SystemDrive\Users" $OldUser
            $dstPath = Join-Path "$env:SystemDrive\Users" $NewUser
            if (-not (Test-Path -LiteralPath $srcPath)) { throw "Source user folder not found: $srcPath" }
            $folders = @('Desktop', 'Documents', 'Downloads', 'Pictures', 'Music', 'Videos')
            $copied = 0
            foreach ($f in $folders) {
                $s = Join-Path $srcPath $f; $d = Join-Path $dstPath $f
                if ((Test-Path -LiteralPath $s) -and $PSCmdlet.ShouldProcess($s, "Robocopy user folder '$f' -> $d")) {
                    & robocopy.exe $s $d /E /COPY:DAT /R:1 /W:1 /NP /NFL /NDL 2>&1 | Out-Null
                    $copied++
                }
            }
            if (-not $Quiet) { Write-Host "  [OK] User profile folders synchronized ($copied folders): $OldUser -> $NewUser" -ForegroundColor Green }
            if (-not $Unattended -and -not $Quiet -and -not $isSimulated -and -not [Console]::IsInputRedirected) {
                $null = Read-Host '  Press Enter to close'
            }
            if ($PassThru) { return [PSCustomObject]@{ OldUser = $OldUser; NewUser = $NewUser; FoldersSynced = $copied } }
            return
        }

        'SetupHost' {
            $hv = Get-WindowsOptionalFeature -Online -FeatureName 'Microsoft-Hyper-V' -ErrorAction SilentlyContinue
            $npu = Get-PnpDevice -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'NPU|Compute Accelerator' } | Select-Object -First 1
            $info = [PSCustomObject]@{
                ComputerName  = $env:COMPUTERNAME
                HyperVState   = if ($hv) { "$($hv.State)" } else { 'Unavailable/NonAdmin' }
                AiAccelerator = if ($npu) { $npu.FriendlyName } else { 'None/dGPU' }
                WingetReady   = [bool](Get-Command 'winget.exe' -ErrorAction SilentlyContinue)
            }
            if (-not $Quiet) {
                Write-Host "=== romanOS HOST SETUP DIAGNOSTICS ===" -ForegroundColor Cyan
                Write-Host "  Hyper-V       : $($info.HyperVState)" -ForegroundColor White
                Write-Host "  AI NPU/Accel  : $($info.AiAccelerator)" -ForegroundColor White
                Write-Host "  WinGet Ready  : $($info.WingetReady)" -ForegroundColor Green
            }
            if ($PassThru) { return $info }
            return
        }
    }
}
