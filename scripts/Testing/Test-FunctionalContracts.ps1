<#
.SYNOPSIS
    romanOS v4.0 - End-to-End Ecosystem & Bootstrapper Contracts (Test-FunctionalContracts.ps1)

.DESCRIPTION
    Validates core architecture contracts across the entire romanOS v4.0 repository:
      - Root entrypoints: romanOS.ps1 (ASCII No-BOM) + Lanzar-romanOS.ps1 (5-line shim) + Start-romanOS-*.cmd
      - All 6 canonical scripts\Core\RomanOS.*.ps1 engines (zero legacy shims or loose probes)
      - Bilingual i18n layer: locales\en-US.json & locales\es-ES.json (100% key parity, live switch)
      - Repository-wide universal product invariant (zero hardcoded C:\OptimizedISO paths)
      - Exact v4.0 clean folder taxonomy (Core, App, Modules, Builder, Testing + locales + presets)

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

$script:Passed = 0
$script:Failed = 0

function Assert-Contract {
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
Write-Host "  romanOS v4.0 - ECOSYSTEM & BOOTSTRAPPER FUNCTIONAL CONTRACTS" -ForegroundColor White
Write-Host "==========================================================================" -ForegroundColor Cyan

# 1. Clean Folder Taxonomy (zero legacy folders GUI, Desktop-Helpers, Drivers, Host-Tools)
Assert-Contract "scripts/ contains strictly the 5 canonical v4.0 domains (App, Builder, Core, Modules, Testing)" {
    $dirs = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'scripts') -Directory | Select-Object -ExpandProperty Name | Sort-Object)
    $expected = @('App', 'Builder', 'Core', 'Modules', 'Testing')
    return ($dirs.Count -eq 5 -and (Compare-Object $dirs $expected).Count -eq 0)
}

# 2. Exactly 6 Core Engines (zero temporary shims or probes)
Assert-Contract "scripts/Core/ contains strictly the 6 canonical RomanOS.*.ps1 engines" {
    $files = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'scripts\Core') -Filter '*.ps1' -File | Select-Object -ExpandProperty Name | Sort-Object)
    $expected = @('RomanOS.Hardware.ps1', 'RomanOS.Locale.ps1', 'RomanOS.Policy.ps1', 'RomanOS.Sysinternals.ps1', 'RomanOS.UI.ps1', 'RomanOS.WimLib.ps1')
    return ($files.Count -eq 6 -and (Compare-Object $files $expected).Count -eq 0)
}

# 3. Root Bootstrappers (romanOS.ps1 + 5-line Lanzar-romanOS.ps1 shim) - Pure ASCII No-BOM
foreach ($boot in @('romanOS.ps1', 'Lanzar-romanOS.ps1')) {
    Assert-Contract "$boot : strictly pure ASCII (0 bytes > 127), No-BOM, 0 AST errors" {
        $fp = Join-Path $repoRoot $boot
        if (-not (Test-Path -LiteralPath $fp)) { return $false }
        $bytes = [System.IO.File]::ReadAllBytes($fp)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        $nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count
        $tok = $null; $err = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($fp, [ref]$tok, [ref]$err)
        return (-not $hasBom -and $nonAscii -eq 0 -and $err.Count -eq 0)
    }
}

Assert-Contract "romanOS.ps1 resolves ControlCenter, Studio & Audit cleanly in -NoGui mode" {
    foreach ($m in @('ControlCenter', 'Studio', 'Audit')) {
        $d = & (Join-Path $repoRoot 'romanOS.ps1') -Mode $m -NoGui -SkipElevation -PassThru
        if (-not $d.Success -or -not (Test-Path -LiteralPath $d.TargetScript)) { return $false }
    }
    return $true
}

Assert-Contract "Lanzar-romanOS.ps1 compatibility shim delegates cleanly to romanOS.ps1" {
    $d = & (Join-Path $repoRoot 'Lanzar-romanOS.ps1') -Mode ControlCenter -NoGui -SkipElevation -PassThru
    return ($d.Success -and $d.TargetScript -match 'scripts\\App\\ControlCenter\.ps1$')
}

# 4. Core Engines Functional Checks
. (Join-Path $repoRoot 'scripts\Core\RomanOS.Policy.ps1')
. (Join-Path $repoRoot 'scripts\Core\RomanOS.Locale.ps1')
. (Join-Path $repoRoot 'scripts\Core\RomanOS.WimLib.ps1')
. (Join-Path $repoRoot 'scripts\Core\RomanOS.Sysinternals.ps1')

Assert-Contract "RomanOS.Policy.ps1 exports Invoke-RomanOSPolicySync, >= 80 OS policies & >= 80 browser policies" {
    $osPol = @(Get-RomanOSPolicies -Profile 3 | ForEach-Object { $_ })
    $brPol = @(Get-RomanOSBrowserPolicies -Browser 'All' | ForEach-Object { $_ })
    $hasSync = ($null -ne (Get-Command 'Invoke-RomanOSPolicySync' -ErrorAction SilentlyContinue))
    return ($hasSync -and $osPol.Count -ge 80 -and $brPol.Count -ge 80)
}

Assert-Contract "RomanOS.Locale.ps1 enforces 100% EN <-> ES dictionary key parity (>= 80 keys)" {
    $parity = Test-RomanOSLocaleParity
    return ($parity.IsValid -and $parity.BaseKeyCount -ge 80)
}

Assert-Contract "RomanOS.WimLib.ps1 & RomanOS.Sysinternals.ps1 resolve canonical tools/ binaries (Rule 18)" {
    $wim = Get-WimLibPath
    $sig = Get-SysinternalsToolPath -ToolName 'sigcheck64.exe'
    $cor = Get-SysinternalsToolPath -ToolName 'Coreinfo64.exe'
    $aut = Get-SysinternalsToolPath -ToolName 'autorunsc64.exe'
    return ($wim -and (Test-Path -LiteralPath $wim) -and $sig -and $cor -and $aut)
}

# 5. Exact v4.0 Executable Budget (37 .ps1 [36 primary + 1 shim] + 3 .cmd = 40 total outside tools/.agents)
Assert-Contract "Repository executable count strictly meets PLAN-0168 target (<= 37 .ps1 and exactly 3 .cmd)" {
    $ps1s = @(Get-ChildItem -LiteralPath $repoRoot -Filter '*.ps1' -Recurse -File | Where-Object { $_.FullName -notmatch '\\(tools|\.agents|\.git|scratch|dist|Log)\\' })
    $cmds = @(Get-ChildItem -LiteralPath $repoRoot -Filter '*.cmd' -Recurse -File | Where-Object { $_.FullName -notmatch '\\(tools|\.agents|\.git|scratch|dist|Log)\\' })
    Write-Host "    [Metrics] Production/Testing .ps1 = $($ps1s.Count) | .cmd = $($cmds.Count) | Total = $($ps1s.Count + $cmds.Count)" -ForegroundColor DarkGray
    return ($ps1s.Count -eq 37 -and $cmds.Count -eq 3)
}

# 6. Universal Product Invariant (Zero hardcoded C:\OptimizedISO paths in production scripts)
Assert-Contract "Zero hardcoded C:\OptimizedISO or D:\OptimizedISO paths in production scripts" {
    $prodFiles = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'scripts') -Filter '*.ps1' -Recurse -File | Where-Object { $_.FullName -notmatch '\\Testing\\' })
    $prodFiles += (Get-Item -LiteralPath (Join-Path $repoRoot 'romanOS.ps1'))
    $hits = @($prodFiles | Select-String -Pattern 'C:\\OptimizedISO|D:\\OptimizedISO')
    return ($hits.Count -eq 0)
}

Write-Host "`nResult: $($script:Passed) PASS | $($script:Failed) FAIL" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
