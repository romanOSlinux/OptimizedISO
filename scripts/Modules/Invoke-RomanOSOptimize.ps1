<#
.SYNOPSIS
    romanOS Unified System Optimization & Debloat Engine (Invoke-RomanOSOptimize.ps1)

.DESCRIPTION
    Single canonical 1-click persistent optimization module absorbing:
      - Win11-Debloat-v3-Adaptive.ps1 (SSOT policy sync, AppX debloat, telemetry tasks, hardware-aware base tuning)
      - Optimize-WebBrowsers.ps1 (Edge, Chrome, Firefox, Brave official GPO hardening)
      - Optimize-GamingAndApps.ps1 (Steam, Discord, Spotify tuning + GPU shader purge + BAM invariant)
      - Optimize-StartupEcosystem.ps1 (Demand services & third-party autostart cleanup via SSOT)
      - Add-OptimizedContextMenus.ps1 (Win11 classic/modern menu toggle & power-user shell verbs)

    Supports selective switches (-Debloat, -Browsers, -Startup, -Apps, -ContextMenus) or
    1-click unified mode (-All), plus read-only audit (-AuditOnly) and full -WhatIf support.
    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$All,
    [switch]$Debloat,
    [switch]$Browsers,
    [switch]$Startup,
    [switch]$Apps,
    [switch]$ContextMenus,

    [ValidateSet(1, 2, 3)]
    [int]$Profile = 3,

    [ValidateSet('All', 'Edge', 'Chrome', 'Firefox', 'Brave')]
    [string]$Browser = 'All',

    [ValidateSet('Audit', 'Optimize', 'Restore')]
    [string]$StartupAction = 'Optimize',

    [ValidateSet('Apply', 'Remove')]
    [string]$ContextMenuAction = 'Apply',

    [ValidateSet('AllUsers', 'CurrentUser')]
    [string]$ContextMenuScope = 'AllUsers',

    [switch]$EnableClassicMenu,
    [switch]$RestoreModernMenu,
    [switch]$RestartExplorer,
    [switch]$PurgeShaders,
    [switch]$AuditOnly,
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
$isSimulated = ($PSBoundParameters.ContainsKey('WhatIf') -or $WhatIfPreference)

$script:ExplicitSubsystemSelected = ($All -or $Debloat -or $Browsers -or $Startup -or $Apps -or $ContextMenus)
# Default to -All when unattended/audit or when no specific subsystem switch is selected in non-interactive runs
if (-not $script:ExplicitSubsystemSelected -and ($Unattended -or $AuditOnly -or $Quiet -or $isSimulated)) {
    $All = $true
}
if ($All) {
    $Debloat      = $true
    $Browsers     = $true
    $Startup      = $true
    $Apps         = $true
    $ContextMenus = $true
}

# -----------------------------------------------------------------------------
# 0. RESOLVE CORE ENGINES (RomanOS.Policy, RomanOS.Hardware, RomanOS.UI)
# -----------------------------------------------------------------------------
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$coreDirs = @(
    (Join-Path (Split-Path $scriptDir -Parent) 'Core'),
    (Join-Path $scriptDir 'Core'),
    (Join-Path $env:SystemRoot 'Setup\Scripts\Core')
)

function Resolve-RomanOSCoreScript {
    param([string]$FileName)
    foreach ($d in $coreDirs) {
        if ($d -and (Test-Path -LiteralPath $d)) {
            $cand = Join-Path $d $FileName
            if (Test-Path -LiteralPath $cand) { return (Resolve-Path -LiteralPath $cand).Path }
        }
    }
    return $null
}

$uiPath = Resolve-RomanOSCoreScript 'RomanOS.UI.ps1'
if ($uiPath) { . $uiPath } else {
    function Show-UnifiedBanner { param($Title, $Subtitle, [switch]$ShowSystemInfo, [switch]$NoClear) Write-Host "`n=== $Title ($Subtitle) ===`n" -ForegroundColor Cyan }
    function Write-StepHeader   { param($StepNumber, $TotalSteps, $Message) Write-Host "`n>>> [$StepNumber/$TotalSteps] $Message" -ForegroundColor Cyan }
    function Write-SubStep      { param($Message) Write-Host "  -> $Message" -ForegroundColor Gray }
    function Write-OK           { param($Message) Write-Host "  [OK] $Message" -ForegroundColor Green }
    function Write-Warn         { param($Message) Write-Host "  [WARN] $Message" -ForegroundColor Yellow }
    function Write-ErrorMsg     { param($Message) Write-Host "  [ERROR] $Message" -ForegroundColor Red }
    function Write-Info         { param($Message) Write-Host "  [i] $Message" -ForegroundColor DarkGray }
}

$policyPath = Resolve-RomanOSCoreScript 'RomanOS.Policy.ps1'
if (-not $policyPath) {
    Write-Error "[Invoke-RomanOSOptimize] CRITICAL: Unable to locate scripts\Core\RomanOS.Policy.ps1."
    exit 1
}
. $policyPath

$hwPath = Resolve-RomanOSCoreScript 'RomanOS.Hardware.ps1'
if ($hwPath) {
    try { . $hwPath } catch { Write-Warn "[Invoke-RomanOSOptimize] Failed to load RomanOS.Hardware.ps1: $($_.Exception.Message)" }
}

# -----------------------------------------------------------------------------
# 1. ELEVATION GUARD FOR MUTATIONS
# -----------------------------------------------------------------------------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $AuditOnly -and -not $SkipElevation -and -not $isSimulated -and $MyInvocation.InvocationName -ne '.') {
    if ($PSCmdlet.ShouldProcess("powershell.exe", "Request Administrator elevation (UAC) for System Optimization")) {
        $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $argList = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Profile', $Profile, '-Browser', $Browser)
        if ($All)               { $argList += '-All' }
        if ($Debloat)           { $argList += '-Debloat' }
        if ($Browsers)          { $argList += '-Browsers' }
        if ($Startup)           { $argList += '-Startup' }
        if ($Apps)              { $argList += '-Apps' }
        if ($ContextMenus)      { $argList += '-ContextMenus' }
        if ($EnableClassicMenu) { $argList += '-EnableClassicMenu' }
        if ($RestoreModernMenu) { $argList += '-RestoreModernMenu' }
        if ($PurgeShaders)      { $argList += '-PurgeShaders' }
        if ($Quiet)             { $argList += '-Quiet' }
        if ($Unattended)        { $argList += '-Unattended' }
        try {
            Start-Process -FilePath $ps51 -ArgumentList $argList -Verb RunAs -ErrorAction Stop
            exit 0
        } catch {
            Write-Warn "[Invoke-RomanOSOptimize] UAC elevation declined ($($_.Exception.Message)). Continuing with current permissions..."
        }
    }
}

# -----------------------------------------------------------------------------
# 2. SUBSYSTEM A: DEBLOAT, SSOT POLICY SYNC & HARDWARE-AWARE BASE TUNING
# -----------------------------------------------------------------------------
function Invoke-RomanOSDebloatAndPolicySync {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TargetProfile = 3,
        [switch]$ReadOnly,
        [PSCustomObject]$HardwareProfile = $null,
        [switch]$Silent
    )

    $summary = [PSCustomObject]@{
        PoliciesCompliant = 0
        PoliciesTotal     = 0
        AppxRemoved       = 0
        TasksDisabled     = 0
        InvariantsPassed  = $true
    }

    if ($ReadOnly) {
        $policies = Get-RomanOSPolicies -Profile "$TargetProfile"
        $summary.PoliciesTotal = @($policies).Count
        foreach ($pol in $policies) {
            try {
                $r = Test-RomanOSPolicy -Policy $pol
                if ($r.IsApplied) { $summary.PoliciesCompliant++ }
            } catch {
                Write-Warn "[Debloat Audit] Policy '$($pol.Id)' check error: $($_.Exception.Message)"
            }
        }
        return $summary
    }

    # 2.1 Sync full SSOT policy catalog via canonical Invoke-RomanOSPolicySync
    if ($PSCmdlet.ShouldProcess("Windows Registry & Policy SSOT", "Synchronize romanOS policies (Profile $TargetProfile)")) {
        $syncRes = Invoke-RomanOSPolicySync -Profile "$TargetProfile" -VerboseOutput:(-not $Silent)
        if ($syncRes) {
            $summary.PoliciesTotal     = $syncRes.Total
            $summary.PoliciesCompliant = $syncRes.Applied + $syncRes.AlreadyCompliant
        }
    }

    # 2.2 Remove non-essential AppX packages from SSOT catalog (preserving Store, Xbox, Terminal, Codecs)
    $appxList = if (Get-Command 'Get-RomanOSAppxRemovalList' -ErrorAction SilentlyContinue) { Get-RomanOSAppxRemovalList } else { @() }
    foreach ($pattern in $appxList) {
        $pkgs = @(Get-AppxPackage -AllUsers -Name "*$pattern*" -ErrorAction SilentlyContinue)
        foreach ($pkg in $pkgs) {
            if ($PSCmdlet.ShouldProcess($pkg.Name, "Remove bloatware AppX package")) {
                try {
                    Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
                    $summary.AppxRemoved++
                } catch {
                    Write-Warn "[Debloat] Could not remove AppX '$($pkg.Name)': $($_.Exception.Message)"
                }
            }
        }
    }

    # 2.3 Disable telemetry scheduled tasks from SSOT catalog
    $taskPaths = if (Get-Command 'Get-RomanOSDisabledScheduledTasks' -ErrorAction SilentlyContinue) { Get-RomanOSDisabledScheduledTasks } else { @() }
    foreach ($tp in $taskPaths) {
        $taskName = Split-Path -Leaf $tp
        $taskDir  = (Split-Path -Parent $tp)
        if (-not $taskDir.EndsWith('\')) { $taskDir += '\' }
        $task = Get-ScheduledTask -TaskPath $taskDir -TaskName $taskName -ErrorAction SilentlyContinue
        if ($task -and $task.State -ne 'Disabled') {
            if ($PSCmdlet.ShouldProcess($tp, "Disable telemetry scheduled task")) {
                try {
                    Disable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null
                    $summary.TasksDisabled++
                } catch {
                    Write-Warn "[Debloat] Could not disable scheduled task '$tp': $($_.Exception.Message)"
                }
            }
        }
    }

    # 2.4 Hardware-aware base invariants (UMA LargeSystemCache=0, MMCSS SystemResponsiveness=10, BAM active)
    if ($PSCmdlet.ShouldProcess("System Invariants & Hardware-Aware Base", "Enforce BAM, MMCSS=10, and UMA RAM safety")) {
        $mmKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
        if (Test-Path -LiteralPath $mmKey) {
            Set-ItemProperty -LiteralPath $mmKey -Name 'SystemResponsiveness' -Value 10 -Type DWord -Force -ErrorAction SilentlyContinue
        }
        $memKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
        if (Test-Path -LiteralPath $memKey) {
            Set-ItemProperty -LiteralPath $memKey -Name 'LargeSystemCache' -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        }
        if (Get-Command 'Assert-RomanOSInvariants' -ErrorAction SilentlyContinue) {
            $inv = Assert-RomanOSInvariants -AutoRemediate
            $summary.InvariantsPassed = [bool]$inv.Passed
        }
    }

    return $summary
}

# -----------------------------------------------------------------------------
# 3. SUBSYSTEM B: WEB BROWSERS HARDENING (SSOT GPO)
# -----------------------------------------------------------------------------
function Invoke-RomanOSBrowserOptimization {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$TargetBrowser = 'All',
        [switch]$ReadOnly,
        [switch]$Silent
    )

    if ($ReadOnly) {
        $bPolicies = @(Get-RomanOSBrowserPolicies -Browser $TargetBrowser)
        $ok = 0
        foreach ($bp in $bPolicies) {
            try {
                $chk = Test-RomanOSPolicy -Policy $bp
                if ($chk.IsApplied) { $ok++ }
            } catch {
                Write-Warn "[Browser Audit] Policy '$($bp.Id)' check error: $($_.Exception.Message)"
            }
        }
        return [PSCustomObject]@{ Mode = 'Audit'; Browser = $TargetBrowser; Compliant = $ok; Total = $bPolicies.Count }
    }

    if ($PSCmdlet.ShouldProcess("Web Browsers ($TargetBrowser)", "Apply official GPO performance & privacy policies")) {
        $res = Apply-RomanOSBrowserPolicies -Browser $TargetBrowser -VerboseOutput:(-not $Silent)
        return [PSCustomObject]@{ Mode = 'Apply'; Browser = $TargetBrowser; Result = $res }
    }

    return [PSCustomObject]@{ Mode = 'Simulated'; Browser = $TargetBrowser }
}

# -----------------------------------------------------------------------------
# 4. SUBSYSTEM C: STARTUP ECOSYSTEM & DEMAND SERVICES
# -----------------------------------------------------------------------------
function Invoke-RomanOSStartupOptimization {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [ValidateSet('Audit', 'Optimize', 'Restore')]
        [string]$Action = 'Audit',
        [switch]$Silent
    )

    $demandDefs     = if (Get-Command 'Get-RomanOSDemandServices' -ErrorAction SilentlyContinue) { Get-RomanOSDemandServices } else { @() }
    $thirdPartyDefs = if (Get-Command 'Get-RomanOSStartupThirdPartyCatalog' -ErrorAction SilentlyContinue) { Get-RomanOSStartupThirdPartyCatalog } else { @() }
    $backupPath     = Join-Path $env:TEMP 'romanOS_StartupBackup.json'

    $svcTotal = 0; $svcOptimized = 0; $tpDetected = 0; $tpDisabled = 0

    if ($Action -eq 'Audit') {
        foreach ($def in $demandDefs) {
            $svc = Get-Service -Name $def.Name -ErrorAction SilentlyContinue
            if ($svc) {
                $svcTotal++
                if ($svc.StartType -eq [System.ServiceProcess.ServiceStartMode]::Manual) { $svcOptimized++ }
            }
        }
        foreach ($tp in $thirdPartyDefs) {
            foreach ($rName in $tp.RunKeyNames) {
                $inCu = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name $rName -ErrorAction SilentlyContinue
                $inLm = Get-ItemProperty -Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run' -Name $rName -ErrorAction SilentlyContinue
                if ($inCu -or $inLm) { $tpDetected++; break }
            }
        }
        return [PSCustomObject]@{ Action = 'Audit'; ServicesTotal = $svcTotal; ServicesOptimized = $svcOptimized; ThirdPartyActive = $tpDetected }
    }

    if ($Action -eq 'Restore') {
        if (-not (Test-Path -LiteralPath $backupPath)) {
            if (-not $Silent) { Write-Warn "[Startup] No startup backup snapshot found at '$backupPath'." }
            return [PSCustomObject]@{ Action = 'Restore'; Restored = 0 }
        }
        $restored = 0
        try {
            $bak = [System.IO.File]::ReadAllText($backupPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            foreach ($entry in @($bak.Services)) {
                if ($PSCmdlet.ShouldProcess("Service $($entry.Name)", "Restore StartType=$($entry.StartType)")) {
                    Set-Service -Name $entry.Name -StartupType $entry.StartType -ErrorAction SilentlyContinue
                    $restored++
                }
            }
        } catch {
            Write-Warn "[Startup] Restore error: $($_.Exception.Message)"
        }
        return [PSCustomObject]@{ Action = 'Restore'; Restored = $restored }
    }

    # Optimize
    $bakServices = @()
    foreach ($def in $demandDefs) {
        $svc = Get-Service -Name $def.Name -ErrorAction SilentlyContinue
        if ($svc) {
            $svcTotal++
            $bakServices += @{ Name = $def.Name; StartType = $svc.StartType.ToString() }
            if ($svc.StartType -ne [System.ServiceProcess.ServiceStartMode]::Manual) {
                if ($PSCmdlet.ShouldProcess("Service $($def.Name)", "Set StartupType to Manual (Demand Start)")) {
                    try {
                        Set-Service -Name $def.Name -StartupType Manual -ErrorAction Stop
                        $svcOptimized++
                    } catch {
                        Write-Warn "[Startup] Could not set '$($def.Name)' to Manual: $($_.Exception.Message)"
                    }
                }
            }
        }
    }

    foreach ($tp in $thirdPartyDefs) {
        if (-not $tp.CanDisableSafe) { continue }
        foreach ($rName in $tp.RunKeyNames) {
            $cuPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
            if ((Get-ItemProperty -Path $cuPath -Name $rName -ErrorAction SilentlyContinue).$rName) {
                if ($PSCmdlet.ShouldProcess("HKCU\Run\$rName", "Remove non-essential startup entry")) {
                    try {
                        Remove-ItemProperty -Path $cuPath -Name $rName -Force -ErrorAction Stop
                        $tpDisabled++
                    } catch {
                        Write-Warn "[Startup] Failed to remove HKCU\Run\$rName : $($_.Exception.Message)"
                    }
                }
            }
        }
    }

    if (-not $isSimulated) {
        try {
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($backupPath, (@{ Timestamp = (Get-Date).ToString('o'); Services = $bakServices } | ConvertTo-Json -Depth 4), $utf8NoBom)
        } catch {
            Write-Warn "[Startup] Failed to save backup snapshot: $($_.Exception.Message)"
        }
    }

    return [PSCustomObject]@{ Action = 'Optimize'; ServicesEvaluated = $svcTotal; ServicesSetManual = $svcOptimized; RunKeysDisabled = $tpDisabled }
}

# -----------------------------------------------------------------------------
# 5. SUBSYSTEM D: GAMING APPS (STEAM / DISCORD / SPOTIFY / SHADERS / BAM)
# -----------------------------------------------------------------------------
function Invoke-RomanOSGamingAppsOptimization {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [switch]$CleanShaders,
        [switch]$ReadOnly,
        [switch]$Silent
    )

    $stats = [PSCustomObject]@{ SteamTweaked = $false; ElectronTweaked = 0; ShadersFreedMB = 0.0; BamHealthy = $false }

    # Check BAM invariant (must never be disabled on Windows 11)
    $bam = Get-Service -Name 'bam' -ErrorAction SilentlyContinue
    $stats.BamHealthy = ($null -ne $bam -and $bam.StartType -ne 'Disabled')

    if ($ReadOnly) { return $stats }

    # Steam GPU-accelerated WebViews off
    $steamReg = Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue
    if ($steamReg -and $steamReg.SteamPath -and (Test-Path -LiteralPath $steamReg.SteamPath)) {
        if ($PSCmdlet.ShouldProcess("Steam Client", "Disable GPU-accelerated WebViews to save VRAM")) {
            try {
                Set-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name 'EnableGPUAcceleratedWebViews' -Value 0 -Type DWord -Force -ErrorAction Stop
                $stats.SteamTweaked = $true
            } catch {
                Write-Warn "[GamingApps] Steam registry update failed: $($_.Exception.Message)"
            }
        }
    }

    # Spotify hardware acceleration & autostart off
    $spotifyPrefs = Join-Path $env:APPDATA 'Spotify\prefs'
    if (Test-Path -LiteralPath $spotifyPrefs) {
        if ($PSCmdlet.ShouldProcess("Spotify prefs", "Disable hardware acceleration & autostart")) {
            try {
                $raw = Get-Content -LiteralPath $spotifyPrefs -Raw -ErrorAction SilentlyContinue
                $changed = $false
                if ($raw -notmatch 'app\.enable-hardware-acceleration=false') { Add-Content -LiteralPath $spotifyPrefs -Value "`napp.enable-hardware-acceleration=false"; $changed = $true }
                if ($raw -notmatch 'autostart\.mode=') { Add-Content -LiteralPath $spotifyPrefs -Value "`nautostart.mode=`"off`""; $changed = $true }
                if ($changed) { $stats.ElectronTweaked++ }
            } catch {
                Write-Warn "[GamingApps] Spotify prefs update failed: $($_.Exception.Message)"
            }
        }
    }

    # Discord hardware acceleration off (settings.json)
    $discordSettings = Join-Path $env:APPDATA 'discord\settings.json'
    if (Test-Path -LiteralPath $discordSettings) {
        if ($PSCmdlet.ShouldProcess("Discord settings.json", "Disable hardware acceleration & minimize-to-tray autostart")) {
            try {
                $dj = [System.IO.File]::ReadAllText($discordSettings, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                if ($dj) {
                    $dj | Add-Member -NotePropertyName 'MINIMIZE_TO_TRAY' -NotePropertyValue $false -Force
                    $dj | Add-Member -NotePropertyName 'OPEN_ON_STARTUP' -NotePropertyValue $false -Force
                    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
                    [System.IO.File]::WriteAllText($discordSettings, ($dj | ConvertTo-Json -Depth 5), $utf8NoBom)
                    $stats.ElectronTweaked++
                }
            } catch {
                Write-Warn "[GamingApps] Discord settings update failed: $($_.Exception.Message)"
            }
        }
    }

    # Optional GPU Shader Cache Purge
    if ($CleanShaders) {
        $shaderDirs = @(
            (Join-Path $env:LOCALAPPDATA 'D3DSCache'),
            (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'),
            (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache'),
            (Join-Path $env:LOCALAPPDATA 'AMD\DxCache'),
            (Join-Path $env:LOCALAPPDATA 'AMD\VkCache'),
            (Join-Path $env:LOCALAPPDATA 'Intel\ShaderCache')
        )
        $freedBytes = 0L
        foreach ($sd in $shaderDirs) {
            if (Test-Path -LiteralPath $sd) {
                $files = @(Get-ChildItem -LiteralPath $sd -File -Recurse -ErrorAction SilentlyContinue)
                foreach ($f in $files) {
                    if ($PSCmdlet.ShouldProcess($f.FullName, "Remove stale GPU shader cache file")) {
                        try {
                            $len = $f.Length
                            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                            $freedBytes += $len
                        } catch {
                            Write-Verbose "[ShaderPurge] In-use shader skipped: $($f.Name)"
                        }
                    }
                }
            }
        }
        $stats.ShadersFreedMB = [math]::Round($freedBytes / 1MB, 2)
    }

    return $stats
}

# -----------------------------------------------------------------------------
# 6. SUBSYSTEM E: CONTEXT MENUS (CLASSIC/MODERN + POWER-USER SHELL VERBS)
# -----------------------------------------------------------------------------
function Set-RomanOSShellVerb {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Scope = 'AllUsers',
        [string]$DisplayName = '',
        [string]$MUIVerb = '',
        [string]$Icon = '',
        [string]$Command = '',
        [string]$Position = '',
        [string]$SubCommands,
        [switch]$HasLUAShield
    )

    $psPath = $Path
    if ($Scope -eq 'CurrentUser') {
        $psPath = $psPath -replace '^HKLM:\\SOFTWARE\\Classes', 'HKCU:\Software\Classes'
    }

    if ($PSCmdlet.ShouldProcess($psPath, "Register shell context verb")) {
        if (-not (Test-Path -LiteralPath $psPath)) { New-Item -Path $psPath -Force | Out-Null }
        if ($PSBoundParameters.ContainsKey('SubCommands')) {
            Set-ItemProperty -LiteralPath $psPath -Name 'SubCommands' -Value $SubCommands -Force
            Set-ItemProperty -LiteralPath $psPath -Name '(default)' -Value '' -Force
        } else {
            Remove-ItemProperty -LiteralPath $psPath -Name 'SubCommands' -Force -ErrorAction SilentlyContinue
            if ($DisplayName) { Set-ItemProperty -LiteralPath $psPath -Name '(default)' -Value $DisplayName -Force }
            elseif ($MUIVerb) { Set-ItemProperty -LiteralPath $psPath -Name '(default)' -Value $MUIVerb -Force }
        }
        if ($MUIVerb)      { Set-ItemProperty -LiteralPath $psPath -Name 'MUIVerb' -Value $MUIVerb -Force }
        if ($Icon)         { Set-ItemProperty -LiteralPath $psPath -Name 'Icon' -Value $Icon -Force }
        if ($Position)     { Set-ItemProperty -LiteralPath $psPath -Name 'Position' -Value $Position -Force }
        if ($HasLUAShield) { Set-ItemProperty -LiteralPath $psPath -Name 'HasLUAShield' -Value '' -Force }
        if ($Command) {
            $cmdPath = Join-Path $psPath 'command'
            if (-not (Test-Path -LiteralPath $cmdPath)) { New-Item -Path $cmdPath -Force | Out-Null }
            Set-ItemProperty -LiteralPath $cmdPath -Name '(default)' -Value $Command -Force
        }
    }
}

function Invoke-RomanOSContextMenus {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [ValidateSet('Apply', 'Remove')]
        [string]$Action = 'Apply',
        [string]$Scope = 'AllUsers',
        [switch]$Classic,
        [switch]$Modern,
        [switch]$ReadOnly,
        [switch]$RestartShell
    )

    $clsidKey = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    if ($ReadOnly) {
        return [PSCustomObject]@{
            ClassicMenuActive = (Test-Path -LiteralPath $clsidKey)
            AdminTerminalVerb = (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Classes\Directory\Background\shell\PSAdmin') -or (Test-Path -LiteralPath 'HKCU:\Software\Classes\Directory\Background\shell\PSAdmin')
        }
    }

    $effectiveScope = if ($Scope -eq 'AllUsers' -and -not $isAdmin) { 'CurrentUser' } else { $Scope }

    if ($Classic) {
        if ($PSCmdlet.ShouldProcess($clsidKey, "Enable Classic Windows Context Menu")) {
            if (-not (Test-Path -LiteralPath $clsidKey)) { New-Item -Path $clsidKey -Force | Out-Null }
            Set-ItemProperty -LiteralPath $clsidKey -Name '(default)' -Value '' -Force
        }
    } elseif ($Modern) {
        $parentClsid = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}'
        if ((Test-Path -LiteralPath $parentClsid) -and $PSCmdlet.ShouldProcess($parentClsid, "Restore Modern Windows 11 Context Menu")) {
            Remove-Item -LiteralPath $parentClsid -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $verbRoots = @(
        'HKLM:\SOFTWARE\Classes\Directory\Background\shell\PSAdmin',
        'HKLM:\SOFTWARE\Classes\Directory\shell\PSAdmin',
        'HKLM:\SOFTWARE\Classes\DesktopBackground\Shell\RestartExplorer',
        'HKLM:\SOFTWARE\Classes\Directory\Background\shell\GamerTools',
        'HKLM:\SOFTWARE\Classes\Directory\Background\shell\SystemTools',
        'HKLM:\SOFTWARE\Classes\DesktopBackground\Shell\PowerOptions',
        'HKLM:\SOFTWARE\Classes\*\shell\TakeOwnership',
        'HKLM:\SOFTWARE\Classes\Directory\shell\TakeOwnership',
        'HKLM:\SOFTWARE\Classes\*\shell\HashSHA256'
    )

    if ($Action -eq 'Remove') {
        foreach ($vr in $verbRoots) {
            foreach ($p in @($vr, ($vr -replace '^HKLM:\\SOFTWARE\\Classes', 'HKCU:\Software\Classes'))) {
                if ((Test-Path -LiteralPath $p) -and $PSCmdlet.ShouldProcess($p, "Remove context menu verb")) {
                    Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    } else {
        $cmdPsBg  = "powershell.exe -Command `"Start-Process powershell.exe -ArgumentList '-NoExit','-Command','Set-Location -LiteralPath \`"%V\`"' -Verb RunAs`""
        $cmdPsDir = "powershell.exe -Command `"Start-Process powershell.exe -ArgumentList '-NoExit','-Command','Set-Location -LiteralPath \`"%1\`"' -Verb RunAs`""
        Set-RomanOSShellVerb -Path 'HKLM:\SOFTWARE\Classes\Directory\Background\shell\PSAdmin' -Scope $effectiveScope -DisplayName 'Terminal (Admin)' -Icon '%SystemRoot%\System32\imageres.dll,109' -Position 'Top' -HasLUAShield -Command $cmdPsBg
        Set-RomanOSShellVerb -Path 'HKLM:\SOFTWARE\Classes\Directory\shell\PSAdmin' -Scope $effectiveScope -DisplayName 'Terminal (Admin)' -Icon '%SystemRoot%\System32\imageres.dll,109' -Position 'Top' -HasLUAShield -Command $cmdPsDir
        Set-RomanOSShellVerb -Path 'HKLM:\SOFTWARE\Classes\DesktopBackground\Shell\RestartExplorer' -Scope $effectiveScope -DisplayName 'Restart Windows Explorer' -Icon '%SystemRoot%\System32\imageres.dll,178' -Position 'Top' -Command 'cmd.exe /c taskkill /f /im explorer.exe & start explorer.exe'
        Set-RomanOSShellVerb -Path 'HKLM:\SOFTWARE\Classes\*\shell\TakeOwnership' -Scope $effectiveScope -DisplayName 'Take Ownership' -Icon '%SystemRoot%\System32\imageres.dll,73' -Position 'Top' -HasLUAShield -Command 'cmd.exe /c takeown /f "%1" && icacls "%1" /grant *S-1-5-32-544:(F) *S-1-3-0:(F) /c /l /q'
        Set-RomanOSShellVerb -Path 'HKLM:\SOFTWARE\Classes\Directory\shell\TakeOwnership' -Scope $effectiveScope -DisplayName 'Take Ownership' -Icon '%SystemRoot%\System32\imageres.dll,73' -Position 'Top' -HasLUAShield -Command 'cmd.exe /c takeown /f "%1" /r /d y && icacls "%1" /grant *S-1-5-32-544:(OI)(CI)F *S-1-3-0:(OI)(CI)F /t /c /l /q'
        Set-RomanOSShellVerb -Path 'HKLM:\SOFTWARE\Classes\*\shell\HashSHA256' -Scope $effectiveScope -DisplayName 'Compute SHA-256 Hash' -Icon '%SystemRoot%\System32\imageres.dll,102' -Command 'cmd.exe /c certutil -hashfile "%1" SHA256 & pause'

        $pwrBase = 'HKLM:\SOFTWARE\Classes\DesktopBackground\Shell\PowerOptions'
        Set-RomanOSShellVerb -Path $pwrBase -Scope $effectiveScope -MUIVerb 'Power Options (romanOS)' -Icon '%SystemRoot%\System32\shell32.dll,27' -Position 'Bottom' -SubCommands ''
        Set-RomanOSShellVerb -Path "$pwrBase\shell\01_UEFI" -Scope $effectiveScope -MUIVerb 'Reboot to UEFI / BIOS' -Icon '%SystemRoot%\System32\shell32.dll,220' -HasLUAShield -Command 'shutdown.exe /r /fw /t 0'
        Set-RomanOSShellVerb -Path "$pwrBase\shell\02_Recovery" -Scope $effectiveScope -MUIVerb 'Reboot to Recovery' -Icon '%SystemRoot%\System32\shell32.dll,27' -Command 'shutdown.exe /r /o /t 0'
        Set-RomanOSShellVerb -Path "$pwrBase\shell\03_ColdShutdown" -Scope $effectiveScope -MUIVerb 'Full Cold Shutdown' -Icon '%SystemRoot%\System32\shell32.dll,27' -Command 'shutdown.exe /s /f /t 0'
    }

    if ($RestartShell -and $PSCmdlet.ShouldProcess('explorer.exe', 'Restart Windows Explorer')) {
        Stop-Process -Name 'explorer' -Force -ErrorAction SilentlyContinue
        Start-Process 'explorer.exe'
    }

    return [PSCustomObject]@{ Action = $Action; Scope = $effectiveScope; Classic = [bool]$Classic; Modern = [bool]$Modern }
}

# -----------------------------------------------------------------------------
# 7. MAIN CLI ORCHESTRATOR
# -----------------------------------------------------------------------------
if ($MyInvocation.InvocationName -ne '.') {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $hwProfile = if (Get-Command 'Get-SystemHardwareProfile' -ErrorAction SilentlyContinue) {
        try { Get-SystemHardwareProfile } catch { Write-Warn "[Invoke-RomanOSOptimize] Hardware introspection warning: $($_.Exception.Message)"; $null }
    } else { $null }

    if (-not $Quiet) {
        Show-UnifiedBanner -Title 'romanOS SYSTEM OPTIMIZER' -Subtitle $(if ($AuditOnly) { 'Read-Only Compliance Audit' } else { "Unified 1-Click Optimization (Profile $Profile)" }) -ShowSystemInfo
    }

    $isInteractiveWizard = (-not $script:ExplicitSubsystemSelected -and -not $Unattended -and -not $AuditOnly -and -not $Quiet -and -not $isSimulated)
    if ($isInteractiveWizard) {
        $choices = @(
            [PSCustomObject]@{ Key = 'Debloat';      Subsystem = '1. SSOT Policy Sync & Safe AppX Debloat'; Description = 'Applies Windows 11 SSOT GPOs, removes safe consumer bloatware, preserves Store/Xbox/Anti-Cheat' },
            [PSCustomObject]@{ Key = 'Browsers';     Subsystem = '2. Web Browsers GPO Optimization';        Description = 'Disables telemetry, bloat & background startup in Edge, Chrome, Brave, and Firefox' },
            [PSCustomObject]@{ Key = 'Startup';      Subsystem = '3. Startup Ecosystem & Demand Services';  Description = 'Sets non-critical background services to Manual/Demand without breaking Windows features' },
            [PSCustomObject]@{ Key = 'Apps';         Subsystem = '4. Gaming & Electron Apps Tuning';        Description = 'Optimizes Steam/Discord/Electron caches and verifies BAM invariant' },
            [PSCustomObject]@{ Key = 'ContextMenus'; Subsystem = '5. Power-User Context Menus';             Description = 'Adds Terminal (Admin), SHA-256, Take Ownership, and Power shortcuts' }
        )
        $selected = $null
        if (Get-Command 'Out-GridView' -ErrorAction SilentlyContinue) {
            try {
                $selected = @($choices | Out-GridView -Title 'romanOS Interactive Optimizer - Select subsystems to apply (Ctrl+Click, then OK)' -PassThru)
            } catch {
                Write-Warn "[Invoke-RomanOSOptimize] Out-GridView unavailable ($($_.Exception.Message)); falling back to console prompt."
            }
        }
        if ($null -eq $selected) {
            foreach ($c in $choices) { Write-Host "  [$($c.Key)] $($c.Subsystem) - $($c.Description)" -ForegroundColor White }
            $ans = Read-Host "`n  Apply all 5 optimization subsystems now? [Y/N]"
            if ($ans -match '^[YySs]') { $selected = $choices } else { $selected = @() }
        }
        if ($selected.Count -eq 0) {
            Write-Warn 'No subsystems selected. Exiting without system modifications.'
            if (-not [Console]::IsInputRedirected) { $null = Read-Host '  Press Enter to close' }
            return
        }
        $keys = @($selected | ForEach-Object { $_.Key })
        $Debloat      = ($keys -contains 'Debloat')
        $Browsers     = ($keys -contains 'Browsers')
        $Startup      = ($keys -contains 'Startup')
        $Apps         = ($keys -contains 'Apps')
        $ContextMenus = ($keys -contains 'ContextMenus')
    }

    $report = [ordered]@{
        Mode         = if ($AuditOnly) { 'AuditOnly' } else { 'Apply' }
        Profile      = $Profile
        Debloat      = $null
        Browsers     = $null
        Startup      = $null
        Apps         = $null
        ContextMenus = $null
    }

    if ($Debloat) {
        if (-not $Quiet) { Write-StepHeader -StepNumber 1 -TotalSteps 5 -Message 'SSOT Policy Sync, Debloat & System Invariants...' }
        $report.Debloat = Invoke-RomanOSDebloatAndPolicySync -TargetProfile $Profile -ReadOnly:$AuditOnly -HardwareProfile $hwProfile -Silent:$Quiet
        if (-not $Quiet) { Write-OK "Policies: $($report.Debloat.PoliciesCompliant)/$($report.Debloat.PoliciesTotal) | AppX Removed: $($report.Debloat.AppxRemoved) | Tasks Disabled: $($report.Debloat.TasksDisabled)" }
    }

    if ($Browsers) {
        if (-not $Quiet) { Write-StepHeader -StepNumber 2 -TotalSteps 5 -Message "Web Browser GPO Hardening ($Browser)..." }
        $report.Browsers = Invoke-RomanOSBrowserOptimization -TargetBrowser $Browser -ReadOnly:$AuditOnly -Silent:$Quiet
        if (-not $Quiet) { Write-OK "Browsers ($Browser) processed in mode: $($report.Browsers.Mode)" }
    }

    if ($Startup) {
        $effectiveStartupAct = if ($AuditOnly) { 'Audit' } else { $StartupAction }
        if (-not $Quiet) { Write-StepHeader -StepNumber 3 -TotalSteps 5 -Message "Startup Ecosystem & Demand Services ($effectiveStartupAct)..." }
        $report.Startup = Invoke-RomanOSStartupOptimization -Action $effectiveStartupAct -Silent:$Quiet
        if (-not $Quiet) { Write-OK "Startup Ecosystem ($effectiveStartupAct) completed." }
    }

    if ($Apps) {
        if (-not $Quiet) { Write-StepHeader -StepNumber 4 -TotalSteps 5 -Message 'Gaming & Electron Applications Tuning...' }
        $report.Apps = Invoke-RomanOSGamingAppsOptimization -CleanShaders:$PurgeShaders -ReadOnly:$AuditOnly -Silent:$Quiet
        if (-not $Quiet) { Write-OK "Apps tuned | BAM Healthy: $($report.Apps.BamHealthy) | Shaders Freed: $($report.Apps.ShadersFreedMB) MB" }
    }

    if ($ContextMenus) {
        if (-not $Quiet) { Write-StepHeader -StepNumber 5 -TotalSteps 5 -Message "Context Menus ($ContextMenuAction)..." }
        $report.ContextMenus = Invoke-RomanOSContextMenus -Action $ContextMenuAction -Scope $ContextMenuScope -Classic:$EnableClassicMenu -Modern:$RestoreModernMenu -ReadOnly:$AuditOnly -RestartShell:$RestartExplorer
        if (-not $Quiet) { Write-OK "Context menus processed." }
    }

    $sw.Stop()
    $report['DurationSeconds'] = [math]::Round($sw.Elapsed.TotalSeconds, 2)
    $finalObj = [PSCustomObject]$report

    if ($isInteractiveWizard -and -not [Console]::IsInputRedirected) {
        Write-Host "`n  [OK] Interactive optimization finished in $($report['DurationSeconds'])s." -ForegroundColor Green
        $null = Read-Host '  Press Enter to close'
    }

    if ($PassThru) { return $finalObj }
}
