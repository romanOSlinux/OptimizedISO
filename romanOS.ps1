<#
.SYNOPSIS
    romanOS Universal Tri-Modal Bootstrapper (romanOS.ps1)

.DESCRIPTION
    Canonical entry point for romanOS v4.0 (Windows 11).
    Supports 3 automatic launch modes:
      1. Local / USB Offline: Runs directly from repository or portable USB package.
      2. Web 1-Liner (irm .../romanOS.ps1 | iex): Downloads v4.0 Core, Modules, App, and locales.
      3. Deployed Post-Install: Launches from %WINDIR%\Setup\Scripts.

    Strict Rule 4 exception: Pure ASCII (bytes <= 127), UTF-8 No-BOM so Windows PowerShell 5.1
    Invoke-RestMethod | Invoke-Expression executes with zero \uFEFF parse errors.

.PARAMETER Mode
    Target interface: ControlCenter (default), Studio, or Audit (read-only CLI audit).
.PARAMETER Language
    Interface language override: auto (detects $PSUICulture), en-US, or es-ES.
.PARAMETER Offline
    Enforces strictly offline/local execution without remote downloads.
.PARAMETER SkipElevation
    Skips automatic UAC elevation prompt (useful for read-only audits and tests).
.PARAMETER NoGui
    Validates environment and returns diagnostic bootstrap object without launching WPF GUI.
.PARAMETER RepoUrl
    Base raw repository URL for Web 1-Liner payload synchronization.
.PARAMETER PassThru
    Returns structured bootstrap diagnostic object.
#>

#Requires -Version 5.1

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('ControlCenter', 'Studio', 'Audit')]
    [string]$Mode = 'ControlCenter',

    [ValidateSet('auto', 'en-US', 'es-ES', 'en', 'es')]
    [string]$Language = 'auto',

    [switch]$Offline,
    [switch]$SkipElevation,
    [switch]$NoGui,
    [string]$RepoUrl = 'https://raw.githubusercontent.com/romanOSlinux/OptimizedISO/main',
    [switch]$PassThru
)

$isSimulated = ($null -ne $PSCmdlet -and $PSCmdlet.MyInvocation.BoundParameters.ContainsKey('WhatIf')) -or [bool]$WhatIfPreference
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# ------------------------------------------------------------------------------
# 1. UAC Elevation Guard (Skipped for Audit / NoGui / SkipElevation / WhatIf)
# ------------------------------------------------------------------------------
if (-not $isAdmin -and -not $SkipElevation -and -not $isSimulated -and -not $NoGui -and $Mode -ne 'Audit') {
    Write-Host "[romanOS] Administrator privileges required. Requesting UAC elevation..." -ForegroundColor Yellow
    $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    try {
        if ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath)) {
            $argList = "-WindowStyle Hidden -STA -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Mode $Mode -Language $Language"
            if ($Offline) { $argList += ' -Offline' }
            Start-Process -FilePath $ps51 -ArgumentList $argList -WindowStyle Hidden -Verb RunAs -ErrorAction Stop
            exit 0
        } else {
            $webCmd = "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13; `$r = irm '$RepoUrl/romanOS.ps1'; iex (`$r.TrimStart([char]0xFEFF))"
            Start-Process -FilePath $ps51 -ArgumentList "-WindowStyle Hidden -STA -NoProfile -ExecutionPolicy Bypass -Command `"$webCmd`"" -WindowStyle Hidden -Verb RunAs -ErrorAction Stop
            exit 0
        }
    } catch {
        Write-Warning "[romanOS] UAC elevation declined or unavailable: $($_.Exception.Message). Continuing in standard mode..."
    }
}

# ------------------------------------------------------------------------------
# 2. Local / Deployed Workspace Resolution (Zero Hardcoded Repo Paths)
# ------------------------------------------------------------------------------
$baseDirs = @()
if ($PSScriptRoot) { $baseDirs += $PSScriptRoot }
if ($env:WINDIR)   { $baseDirs += (Join-Path $env:WINDIR 'Setup\Scripts') }
$baseDirs += (Get-Location).Path

$appScript = $null
$auditScript = $null
$policyScript = $null
$hardwareScript = $null
$resolvedRoot = $null

$targetRelPaths = switch ($Mode) {
    'Studio'        { @('scripts\App\Studio.ps1', 'App\Studio.ps1', 'scripts\GUI\romanOS-Studio.ps1', 'GUI\romanOS-Studio.ps1') }
    'Audit'         { @('scripts\Modules\Invoke-RomanOSAudit.ps1', 'Modules\Invoke-RomanOSAudit.ps1') }
    default         { @('scripts\App\ControlCenter.ps1', 'App\ControlCenter.ps1', 'scripts\GUI\romanOS-ControlCenter.ps1', 'GUI\romanOS-ControlCenter.ps1') }
}

foreach ($dir in $baseDirs) {
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { continue }
    foreach ($rel in $targetRelPaths) {
        $cand = Join-Path $dir $rel
        if ((Test-Path -LiteralPath $cand) -and -not $appScript) {
            $appScript = (Resolve-Path -LiteralPath $cand).Path
            $resolvedRoot = $dir
            break
        }
    }
    foreach ($polRel in @('scripts\Core\RomanOS.Policy.ps1', 'Core\RomanOS.Policy.ps1', 'scripts\Core\Policy-Engine.ps1')) {
        $pc = Join-Path $dir $polRel
        if ((Test-Path -LiteralPath $pc) -and -not $policyScript) { $policyScript = (Resolve-Path -LiteralPath $pc).Path; break }
    }
    foreach ($hwRel in @('scripts\Core\RomanOS.Hardware.ps1', 'Core\RomanOS.Hardware.ps1', 'scripts\Core\Hardware-Engine.ps1')) {
        $hc = Join-Path $dir $hwRel
        if ((Test-Path -LiteralPath $hc) -and -not $hardwareScript) { $hardwareScript = (Resolve-Path -LiteralPath $hc).Path; break }
    }
    if ($appScript) { break }
}

$executionMode = if ($appScript) { 'Local-USB-Offline' } else { 'Web-Remote-Bootstrap' }

# ------------------------------------------------------------------------------
# 3. Web 1-Liner Remote Synchronization (Clean v4.0 Manifest)
# ------------------------------------------------------------------------------
if ($executionMode -eq 'Web-Remote-Bootstrap') {
    if ($Offline) {
        Write-Error "[romanOS] Local payload not found and -Offline was specified."
        exit 1
    }

    if (-not $isSimulated) {
        Write-Host "[romanOS] Web 1-Liner mode detected. Synchronizing romanOS v4.0 modules..." -ForegroundColor Cyan
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
        $tempRoot = Join-Path $env:TEMP 'romanOS_v4'
        foreach ($sub in @('locales', 'presets', 'scripts\Core', 'scripts\App', 'scripts\Modules')) {
            $subPath = Join-Path $tempRoot $sub
            if (-not (Test-Path -LiteralPath $subPath)) { New-Item -ItemType Directory -Path $subPath -Force | Out-Null }
        }

        $manifest = @(
            'locales/en-US.json', 'locales/es-ES.json',
            'scripts/Core/RomanOS.Locale.ps1', 'scripts/Core/RomanOS.Policy.ps1',
            'scripts/Core/RomanOS.Hardware.ps1', 'scripts/Core/RomanOS.UI.ps1',
            'scripts/Core/RomanOS.WimLib.ps1', 'scripts/Core/RomanOS.Sysinternals.ps1',
            'scripts/App/ControlCenter.ps1', 'scripts/App/Studio.ps1',
            'scripts/Modules/Invoke-RomanOSOptimize.ps1', 'scripts/Modules/Invoke-RomanOSGameMode.ps1',
            'scripts/Modules/Invoke-RomanOSAudit.ps1', 'scripts/Modules/Invoke-RomanOSMaintenance.ps1',
            'scripts/Modules/Invoke-RomanOSSecurity.ps1', 'scripts/Modules/Invoke-RomanOSNetwork.ps1',
            'scripts/Modules/Invoke-RomanOSTelemetry.ps1', 'scripts/Modules/Set-RomanOSFeature.ps1',
            'scripts/Modules/Invoke-RomanOSDrivers.ps1', 'scripts/Modules/Invoke-RomanOSSnapshot.ps1',
            'scripts/Modules/Invoke-RomanOSWorkspace.ps1'
        )
        foreach ($rel in $manifest) {
            $localFile = Join-Path $tempRoot ($rel -replace '/', '\')
            if (-not (Test-Path -LiteralPath $localFile) -or (Get-Item -LiteralPath $localFile).Length -eq 0) {
                try {
                    Invoke-WebRequest -Uri "$RepoUrl/$rel" -OutFile $localFile -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop
                } catch {
                    Write-Warning "[romanOS] Remote fetch skipped for '$rel': $($_.Exception.Message)"
                }
            }
        }
        $resolvedRoot   = $tempRoot
        $policyScript   = Join-Path $tempRoot 'scripts\Core\RomanOS.Policy.ps1'
        $hardwareScript = Join-Path $tempRoot 'scripts\Core\RomanOS.Hardware.ps1'
        $appScript      = if ($Mode -eq 'Studio') { Join-Path $tempRoot 'scripts\App\Studio.ps1' } elseif ($Mode -eq 'Audit') { Join-Path $tempRoot 'scripts\Modules\Invoke-RomanOSAudit.ps1' } else { Join-Path $tempRoot 'scripts\App\ControlCenter.ps1' }
    }
}

$diag = [PSCustomObject]@{
    Mode           = $Mode
    Language       = $Language
    ExecutionMode  = $executionMode
    IsAdmin        = $isAdmin
    ResolvedRoot   = $resolvedRoot
    TargetScript   = $appScript
    PolicyEngine   = $policyScript
    HardwareEngine = $hardwareScript
    Success        = ($null -ne $appScript -or $isSimulated)
}

if ($NoGui -or $isSimulated) {
    if ($PassThru) { return $diag }
    Write-Host "[romanOS] Bootstrap ready ($executionMode) -> Target: $appScript" -ForegroundColor Green
    return
}

if (-not $appScript -or -not (Test-Path -LiteralPath $appScript)) {
    Write-Error "[romanOS] Target script could not be resolved for mode '$Mode'."
    exit 1
}

if ($Mode -eq 'Audit') {
    & $appScript -Scope Full -PassThru:$PassThru
    return
}

# Launch WPF GUI in mandatory STA mode (Rule 4) without console window
$ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$launchArgs = @('-WindowStyle', 'Hidden', '-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScript)
if ($SkipElevation)      { $launchArgs += '-SkipElevation' }
if ($Language -ne 'auto') { $launchArgs += @('-Language', $Language) }
& $ps51 @launchArgs
if ($PassThru) { return $diag }
