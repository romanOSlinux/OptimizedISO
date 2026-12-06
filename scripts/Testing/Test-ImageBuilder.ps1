<#
.SYNOPSIS
    romanOS v4.0 - Consolidated ISO Image Builder, Unattend XML & Presets Suite (Test-ImageBuilder.ps1)

.DESCRIPTION
    Validates all 6 canonical scripts\Builder\*RomanOS*.ps1 scripts, presets\{Gaming,Workstation,Studio}.json,
    Unattend XML schema generation via RomanOS.Policy.ps1, v4.0 folder payload injection,
    and SetupComplete.cmd mutex / SystemResponsiveness=10 parity.

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding()]
param(
    [Alias('Path')]
    [string]$UnattendXmlPath = ''
)

$ErrorActionPreference = 'Stop'
$repoRoot   = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$builderDir = Join-Path $repoRoot 'scripts\Builder'
$presetsDir = Join-Path $repoRoot 'presets'

$script:Passed = 0
$script:Failed = 0

function Assert-BuildContract {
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
Write-Host "  romanOS v4.0 - IMAGE BUILDER, UNATTEND XML & PRESETS SUITE" -ForegroundColor White
Write-Host "==========================================================================" -ForegroundColor Cyan

# Optional direct validation of an exported autounattend.xml file (invoked from Control Center)
if ($UnattendXmlPath) {
    Assert-BuildContract "External Unattend XML '$UnattendXmlPath' exists & passes XML schema structure" {
        if (-not (Test-Path -LiteralPath $UnattendXmlPath)) { return $false }
        $rawXml = [System.IO.File]::ReadAllText($UnattendXmlPath, [System.Text.Encoding]::UTF8)
        [xml]$doc = $rawXml
        $passes = @($doc.unattend.settings | ForEach-Object { $_.pass })
        return ($passes -contains 'windowsPE' -and $passes -contains 'specialize' -and $passes -contains 'oobeSystem' -and ($rawXml -notmatch 'WillContinueOnFailure'))
    }
    Write-Host "`nResult: $($script:Passed) PASS | $($script:Failed) FAIL" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
    exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
}

$expectedBuilders = @(
    'New-RomanOSImage.ps1',
    'Optimize-RomanOSWim.ps1',
    'Get-RomanOSWindowsISO.ps1',
    'Get-RomanOSUpdates.ps1',
    'Get-RomanOSRuntimes.ps1',
    'New-RomanOSPackage.ps1'
)

$actualBuilders = @(Get-ChildItem -LiteralPath $builderDir -Filter '*.ps1' -File | Select-Object -ExpandProperty Name | Sort-Object)
Assert-BuildContract "Exactly 6 canonical scripts exist in scripts/Builder/ (zero -v2 or legacy files)" {
    $actualBuilders.Count -eq 6 -and ((Compare-Object $actualBuilders ($expectedBuilders | Sort-Object)).Count -eq 0)
}

foreach ($bName in $expectedBuilders) {
    $bp = Join-Path $builderDir $bName
    Assert-BuildContract "$bName : UTF-8 BOM & 0 AST syntax errors" {
        $bytes = [System.IO.File]::ReadAllBytes($bp)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        $tok = $null; $err = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($bp, [ref]$tok, [ref]$err)
        return ($hasBom -and $err.Count -eq 0)
    }
}

# Presets validation
foreach ($pFile in @('Gaming.json', 'Workstation.json', 'Studio.json')) {
    Assert-BuildContract "presets/$pFile : exists & valid JSON schema" {
        $pp = Join-Path $presetsDir $pFile
        if (-not (Test-Path -LiteralPath $pp)) { return $false }
        $obj = [System.IO.File]::ReadAllText($pp, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        return ($null -ne $obj.OptimizationProfile -and $null -ne $obj.Architecture -and $obj.DriversPath -eq 'Drivers')
    }
}

# New-RomanOSImage.ps1 structural invariants
$imgContent = [System.IO.File]::ReadAllText((Join-Path $builderDir 'New-RomanOSImage.ps1'), [System.Text.Encoding]::UTF8)
Assert-BuildContract "New-RomanOSImage.ps1 injects clean v4.0 folders (Core, Modules, App, locales, presets)" {
    ($imgContent -match "Rel\s*=\s*'Core'") -and ($imgContent -match "Rel\s*=\s*'Modules'") -and
    ($imgContent -match "Rel\s*=\s*'App'") -and ($imgContent -match "Rel\s*=\s*'locales'") -and
    ($imgContent -match "Rel\s*=\s*'presets'")
}

Assert-BuildContract "New-RomanOSImage.ps1 enforces SetupComplete.cmd mutex (.setup_completed) & no SystemResponsiveness=0 conflict" {
    $hasMutex = ($imgContent -match '\.setup_completed')
    $hasZero  = ($imgContent -match '/v\s+SystemResponsiveness\s+/t\s+REG_DWORD\s+/d\s+0\b')
    return ($hasMutex -and -not $hasZero)
}

Assert-BuildContract "New-RomanOSImage.ps1 has 0 deleted v3 script paths & valid v4.0 SetupComplete.cmd invocations" {
    $legacyPattern = 'Win11-Debloat-v3-Adaptive|PostInstall-Diagnostics|Add-OptimizedContextMenus|Optimize-WebBrowsers|Audit-SystemOptimization|Invoke-WindowsMaintenance|Win11-Network-Diagnostics|Invoke-WindowsSecurityHardening|GUI\\romanOS-ControlCenter|Lanzar-romanOS-ControlCenter|Desplegar-Setup-Host|Optimize-InterruptAffinity|Optimize-StartupEcosystem|Get-EssentialRuntimes|Get-WindowsUpdates|UI-Engine|Policy-Engine'
    $hasLegacy = ($imgContent -match $legacyPattern)
    $hasV4Ctx  = ($imgContent -match 'Modules\\Invoke-RomanOSOptimize\.ps1"\s+-ContextMenus\s+-ContextMenuAction\s+Apply\s+-EnableClassicMenu\s+-Unattended')
    $hasV4Aud  = ($imgContent -match 'Modules\\Invoke-RomanOSAudit\.ps1"\s+-Scope\s+PostInstall\s+-DesktopOutput')
    $hasV4Irq  = ($imgContent -match 'Modules\\Invoke-RomanOSGameMode\.ps1"\s+-Mode\s+IrqOptimize\s+-Unattended')
    $hasV4Sta  = ($imgContent -match 'Modules\\Invoke-RomanOSOptimize\.ps1"\s+-Startup\s+-StartupAction\s+Optimize\s+-Unattended')
    return (-not $hasLegacy -and $hasV4Ctx -and $hasV4Aud -and $hasV4Irq -and $hasV4Sta)
}

Assert-BuildContract "Optimize-RomanOSWim.ps1 exports Clear-RomanOSBuildResiduals helper" {
    $wimRaw = [System.IO.File]::ReadAllText((Join-Path $builderDir 'Optimize-RomanOSWim.ps1'), [System.Text.Encoding]::UTF8)
    return ($wimRaw -match 'function\s+Clear-RomanOSBuildResiduals')
}

# Unattend XML generation test via RomanOS.Policy.ps1
. (Join-Path $repoRoot 'scripts\Core\RomanOS.Policy.ps1')
Assert-BuildContract "New-RomanOSUnattendXml generates valid XML with windowsPE, specialize, and oobeSystem passes" {
    $xmlStr = New-RomanOSUnattendXml -Profile '3' -LocalUser 'AdminUser' -Language 'en-US' -Timezone 'UTC' -Architecture 'amd64'
    [xml]$doc = $xmlStr
    $passes = @($doc.unattend.settings | ForEach-Object { $_.pass })
    return ($passes -contains 'windowsPE' -and $passes -contains 'specialize' -and $passes -contains 'oobeSystem' -and ($xmlStr -notmatch 'WillContinueOnFailure'))
}

Write-Host "`nResult: $($script:Passed) PASS | $($script:Failed) FAIL" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
