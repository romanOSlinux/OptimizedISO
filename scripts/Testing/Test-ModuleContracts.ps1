<#
.SYNOPSIS
    romanOS v4.0 - Consolidated Module Contracts Suite (Test-ModuleContracts.ps1)

.DESCRIPTION
    Validates all 11 canonical romanOS v4.0 operational modules in scripts\Modules\:
      - UTF-8 BOM encoding & 100% pure English ASCII source (0 non-ASCII bytes)
      - Zero AST syntax errors in Windows PowerShell 5.1
      - Mandatory [switch]$Unattended and SupportsShouldProcess contracts
      - Live read-only / -WhatIf functional execution with structured PassThru validation

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot   = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$modulesDir = Join-Path $repoRoot 'scripts\Modules'

$script:Passed = 0
$script:Failed = 0

function Assert-ModContract {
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
Write-Host "  romanOS v4.0 - MODULE CONTRACTS SUITE (11 Canonical Modules)" -ForegroundColor White
Write-Host "==========================================================================" -ForegroundColor Cyan

$expectedModules = @(
    'Invoke-RomanOSOptimize.ps1',
    'Invoke-RomanOSGameMode.ps1',
    'Invoke-RomanOSAudit.ps1',
    'Invoke-RomanOSMaintenance.ps1',
    'Invoke-RomanOSSecurity.ps1',
    'Invoke-RomanOSNetwork.ps1',
    'Invoke-RomanOSTelemetry.ps1',
    'Set-RomanOSFeature.ps1',
    'Invoke-RomanOSDrivers.ps1',
    'Invoke-RomanOSSnapshot.ps1',
    'Invoke-RomanOSWorkspace.ps1'
)

$actualFiles = @(Get-ChildItem -LiteralPath $modulesDir -Filter '*.ps1' -File | Select-Object -ExpandProperty Name | Sort-Object)
Assert-ModContract "Exactly 11 canonical modules exist in scripts/Modules/ (zero legacy leftovers)" {
    $actualFiles.Count -eq 11 -and ((Compare-Object $actualFiles ($expectedModules | Sort-Object)).Count -eq 0)
}

foreach ($modName in $expectedModules) {
    $modPath = Join-Path $modulesDir $modName
    Assert-ModContract "$modName : UTF-8 BOM, 0 non-ASCII bytes, 0 AST errors, -Unattended & ShouldProcess" {
        if (-not (Test-Path -LiteralPath $modPath)) { return $false }
        $bytes = [System.IO.File]::ReadAllBytes($modPath)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        $nonAscii = @($bytes | Select-Object -Skip 3 | Where-Object { $_ -gt 127 }).Count
        $tok = $null; $err = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($modPath, [ref]$tok, [ref]$err)
        $hasUnattended = ($null -ne $ast.ParamBlock) -and (@($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Unattended' }).Count -eq 1)
        $raw = [System.IO.File]::ReadAllText($modPath, [System.Text.Encoding]::UTF8)
        $hasShouldProc = ($raw -match 'SupportsShouldProcess\s*=\s*\$true')
        return ($hasBom -and $nonAscii -eq 0 -and $err.Count -eq 0 -and $hasUnattended -and $hasShouldProc)
    }
}

# Live read-only / WhatIf behavioral assertions across key modules
Assert-ModContract "Set-RomanOSFeature.ps1 (-Feature All -Action Status) reports all 8 Windows features" {
    $res = @(& (Join-Path $modulesDir 'Set-RomanOSFeature.ps1') -Feature All -Action Status -Unattended -PassThru)
    return ($res.Count -eq 8)
}

Assert-ModContract "Invoke-RomanOSGameMode.ps1 (-Mode Status & -Mode Activate -WhatIf) returns structured state" {
    $st = & (Join-Path $modulesDir 'Invoke-RomanOSGameMode.ps1') -Mode Status -Unattended -PassThru -SkipElevation
    $wi = & (Join-Path $modulesDir 'Invoke-RomanOSGameMode.ps1') -Mode Activate -WhatIf -Unattended -PassThru -SkipElevation
    return ($null -ne $st.Mode -and $wi.Mode -eq 'Game' -and $wi.LargeSystemCache -eq 0)
}

Assert-ModContract "Invoke-RomanOSOptimize.ps1 (-All -AuditOnly) evaluates SSOT policies & browsers" {
    $res = & (Join-Path $modulesDir 'Invoke-RomanOSOptimize.ps1') -All -AuditOnly -Unattended -PassThru -SkipElevation
    return ($res.Debloat.PoliciesTotal -ge 50 -and $res.Browsers.Total -ge 50 -and $res.Apps.BamHealthy)
}

Assert-ModContract "Invoke-RomanOSAudit.ps1 (-Scope Full) reports Policies, Browsers, KernelTimer & Footprint" {
    $res = & (Join-Path $modulesDir 'Invoke-RomanOSAudit.ps1') -Scope Full -Unattended -PassThru
    return ($res.PoliciesTotal -ge 50 -and $res.BrowsersTotal -ge 50 -and $res.Footprint.ProcessCount -gt 10)
}

Assert-ModContract "Invoke-RomanOSMaintenance.ps1 (-Mode Analyze) computes reclaimable storage without mutation" {
    $res = & (Join-Path $modulesDir 'Invoke-RomanOSMaintenance.ps1') -Mode Analyze -Unattended -PassThru
    return ($res.Mode -eq 'Analyze' -and $null -ne $res.ReclaimableMB)
}

Assert-ModContract "Invoke-RomanOSSecurity.ps1 (-Action Audit) scores host security & 5 Ring-0 anti-cheat engines" {
    $res = & (Join-Path $modulesDir 'Invoke-RomanOSSecurity.ps1') -Action Audit -Unattended -PassThru
    return ($res.TotalChecks -ge 8 -and $res.AntiCheat.TotalEngines -eq 5)
}

Assert-ModContract "Invoke-RomanOSNetwork.ps1 (-Action Audit) inspects physical NICs & SSOT network policies" {
    $res = & (Join-Path $modulesDir 'Invoke-RomanOSNetwork.ps1') -Action Audit -Unattended -PassThru
    return ($res.SsotNetworkPolicies -ge 15)
}

Assert-ModContract "Invoke-RomanOSTelemetry.ps1 (-Mode All -DurationSeconds 1) samples locale-agnostic CIM DPC/ISR" {
    $res = & (Join-Path $modulesDir 'Invoke-RomanOSTelemetry.ps1') -Mode All -DurationSeconds 1 -Unattended -PassThru
    return ($null -ne $res.Latency -and $null -ne $res.Energy)
}

Assert-ModContract "Invoke-RomanOSDrivers.ps1 (-Action Status) audits active hardware & DriverStore OEM packages" {
    $res = & (Join-Path $modulesDir 'Invoke-RomanOSDrivers.ps1') -Action Status -Unattended -PassThru
    return ($res.ActiveHardwareDrivers -ge 1)
}

Assert-ModContract "Invoke-RomanOSSnapshot.ps1 (Create -> List in temp store) works transactionally" {
    $tmp = Join-Path $env:TEMP "romanOS_SnapTest_$([guid]::NewGuid().ToString('N'))"
    try {
        $c = & (Join-Path $modulesDir 'Invoke-RomanOSSnapshot.ps1') -Action Create -Name 'ContractCheck' -SnapshotDirectory $tmp -Unattended -PassThru
        $l = @(& (Join-Path $modulesDir 'Invoke-RomanOSSnapshot.ps1') -Action List -SnapshotDirectory $tmp -Unattended -PassThru)
        return ($null -ne $c.Id -and $l.Count -eq 1)
    } finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    }
}

Assert-ModContract "Invoke-RomanOSWorkspace.ps1 (Catalog + Hardened Sandbox -WhatIf) succeeds" {
    $cat = @(& (Join-Path $modulesDir 'Invoke-RomanOSWorkspace.ps1') -Action Catalog -Profile Gaming -Unattended -PassThru)
    $sb  = & (Join-Path $modulesDir 'Invoke-RomanOSWorkspace.ps1') -Action Sandbox -SandboxPreset Hardened -ListOnly -WhatIf -Unattended -PassThru
    return ($cat.Count -ge 4 -and $sb.Preset -eq 'Hardened')
}

Write-Host "`nResult: $($script:Passed) PASS | $($script:Failed) FAIL" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
