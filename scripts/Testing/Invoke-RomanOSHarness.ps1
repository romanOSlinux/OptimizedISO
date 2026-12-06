<#
.SYNOPSIS
    romanOS v4.0 - Repo-Wide Evaluation & Assurance Harness (Invoke-RomanOSHarness.ps1)

.DESCRIPTION
    Canonical certification gate for romanOS v4.0 across 5 verification tiers:
      - Tier 1: Static AST, UTF-8 BOM / No-BOM (Rule 4), Fail-Visible anti-CWE-390, Rule 18 Tools
      - Tier 2: SSOT Policy Engine (RomanOS.Policy.ps1), Unattend XML, Bilingual locales/ Parity
      - Tier 3: Multi-Hardware Synthetic Mocks & Host Telemetry (Test-HardwareMocks.ps1)
      - Tier 4: Security Invariants, Anti-Cheat Ring-0, Storage & Network (Test-SecurityContracts.ps1)
      - Tier 5: 11 Modules, 2 Bilingual WPF GUIs, 6 ISO Builders & Ecosystem Contracts

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding()]
param(
    [switch]$Fast,
    [switch]$RequirePhysicalISO,
    [string]$ReportOut = ''
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$ps51     = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

$script:TotalAssertions = 0
$script:PassedAssertions = 0
$script:FailedAssertions = 0
$script:Results = [System.Collections.Generic.List[PSCustomObject]]::new()

function Assert-Harness {
    param(
        [string]$Tier,
        [string]$Title,
        [scriptblock]$Check
    )
    $script:TotalAssertions++
    try {
        $res = & $Check
        if ($res -eq $false) { throw "Assertion returned FALSE" }
        $script:PassedAssertions++
        Write-Host "  [PASS] $Title" -ForegroundColor Green
        $script:Results.Add([PSCustomObject]@{ Tier = $Tier; Title = $Title; Status = 'PASS'; Detail = '' })
    } catch {
        $script:FailedAssertions++
        Write-Host "  [FAIL] $Title -> $($_.Exception.Message)" -ForegroundColor Red
        $script:Results.Add([PSCustomObject]@{ Tier = $Tier; Title = $Title; Status = 'FAIL'; Detail = $_.Exception.Message })
    }
}

Write-Host "==========================================================================" -ForegroundColor Cyan
Write-Host "   romanOS v4.0 - EVALUATION & ASSURANCE HARNESS (REPO-WIDE)" -ForegroundColor Cyan
Write-Host "==========================================================================" -ForegroundColor Cyan
Write-Host "Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | Host: $env:COMPUTERNAME | PowerShell: $($PSVersionTable.PSVersion)`n" -ForegroundColor Gray

# ==============================================================================
# TIER 1: STATIC AST, ENCODING (RULE 4), ANTI-CWE-390 & RULE 18 TOOLS
# ==============================================================================
Write-Host ">>> [TIER 1] Static AST, Encoding (Rule 4), Fail-Visible & Tools Sovereignty..." -ForegroundColor Cyan

Assert-Harness 'Tier1_Static_AST' 'UTF-8 BOM in 100% of PowerShell scripts (No-BOM ASCII for romanOS.ps1 / Lanzar-romanOS.ps1)' {
    $psFiles = @(Get-ChildItem -Path $repoRoot -Include '*.ps1', '*.psm1' -Recurse -File | Where-Object { $_.FullName -notmatch '\\(scratch|\.git|dist|tools|Log)\\' })
    $bad = @()
    foreach ($f in $psFiles) {
        $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        if ($f.Name -ieq 'romanOS.ps1' -or $f.Name -ieq 'Lanzar-romanOS.ps1') {
            $nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count
            if ($hasBom -or $nonAscii -gt 0) { $bad += "$($f.Name) (must be ASCII No-BOM)" }
        } else {
            if (-not $hasBom) { $bad += "$($f.Name) (missing UTF-8 BOM)" }
        }
    }
    if ($bad.Count -gt 0) { throw ($bad -join '; ') }
    return $true
}

Assert-Harness 'Tier1_Static_AST' 'Strict No-BOM encoding in 100% of batch scripts (.cmd/.bat)' {
    $cmdFiles = @(Get-ChildItem -Path $repoRoot -Include '*.cmd', '*.bat' -Recurse -File | Where-Object { $_.FullName -notmatch '\\(scratch|\.git|dist|tools|Log)\\' })
    $bad = @()
    foreach ($f in $cmdFiles) {
        $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
        if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { $bad += $f.Name }
    }
    if ($bad.Count -gt 0) { throw "Forbidden BOM in: $($bad -join ', ')" }
    return $true
}

Assert-Harness 'Tier1_Static_AST' 'Zero PowerShell AST syntax errors across 100% of .ps1/.psm1 scripts' {
    $psFiles = @(Get-ChildItem -Path $repoRoot -Include '*.ps1', '*.psm1' -Recurse -File | Where-Object { $_.FullName -notmatch '\\(scratch|\.git|dist|tools|Log)\\' })
    $bad = @()
    foreach ($f in $psFiles) {
        $tok = $null; $err = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
        if ($err.Count -gt 0) { $bad += "$($f.Name) ($($err.Count) errors)" }
    }
    if ($bad.Count -gt 0) { throw ($bad -join '; ') }
    return $true
}

Assert-Harness 'Tier1_Static_AST' 'Zero empty catch blocks (CWE-390 / Fail-Visible)' {
    $psFiles = @(Get-ChildItem -Path $repoRoot -Include '*.ps1', '*.psm1' -Recurse -File | Where-Object { $_.FullName -notmatch '\\(scratch|\.git|dist|tools|\.agents|Log)\\' })
    $bad = @()
    foreach ($f in $psFiles) {
        $tok = $null; $err = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
        $emptyCatches = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CatchClauseAst] -and $n.Body.Statements.Count -eq 0 }, $true))
        if ($emptyCatches.Count -gt 0) { $bad += "$($f.Name) ($($emptyCatches.Count))" }
    }
    if ($bad.Count -gt 0) { throw "Empty catch blocks in: $($bad -join ', ')" }
    return $true
}

Assert-Harness 'Tier1_Static_AST' 'Canonical Local Tools Sovereignty in tools/ (Rule 18)' {
    $req = @(
        'tools\wimlib\wimlib-imagex.exe',
        'tools\sysinternals\sigcheck64.exe',
        'tools\sysinternals\Coreinfo64.exe',
        'tools\sysinternals\autorunsc64.exe',
        'tools\everything\es.exe'
    )
    $missing = @($req | Where-Object { -not (Test-Path -LiteralPath (Join-Path $repoRoot $_)) })
    if ($missing.Count -gt 0) { throw "Missing tools: $($missing -join ', ')" }
    return $true
}

if (-not $Fast) {
    # ==========================================================================
    # TIER 2: SSOT POLICY ENGINE & BILINGUAL LOCALE PARITY
    # ==========================================================================
    Write-Host "`n>>> [TIER 2] SSOT Policy Catalog & Bilingual i18n Parity..." -ForegroundColor Cyan

    Assert-Harness 'Tier2_SSOT' 'Master SSOT Policy Catalog Integrity (RomanOS.Policy.ps1)' {
        $polPath = Join-Path $repoRoot 'scripts\Core\RomanOS.Policy.ps1'
        . $polPath
        $pols = @(Get-RomanOSPolicies -Profile 3 | ForEach-Object { $_ })
        if ($pols.Count -lt 80) { throw "Expected >= 80 policies, got $($pols.Count)" }
        return $true
    }

    Assert-Harness 'Tier2_SSOT' 'Bilingual Locale Dictionary Parity (locales/en-US.json <-> es-ES.json)' {
        . (Join-Path $repoRoot 'scripts\Core\RomanOS.Locale.ps1')
        $p = Test-RomanOSLocaleParity
        if (-not $p.IsValid) { throw "MissingInEs=$($p.MissingInEs.Count) ExtraInEs=$($p.ExtraInEs.Count)" }
        return $true
    }

    # ==========================================================================
    # TIER 3-5: DELEGATED CONSOLIDATED SUITES (COLD PS 5.1 SUBPROCESSES)
    # ==========================================================================
    Write-Host "`n>>> [TIER 3] Multi-Hardware Topology Mocks & Host Telemetry..." -ForegroundColor Cyan
    Assert-Harness 'Tier3_Hardware' 'Test-HardwareMocks.ps1 (Synthetic CPU/GPU Mocks + Rule 21 Telemetry)' {
        $out = & $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-HardwareMocks.ps1') 2>&1
        if ($LASTEXITCODE -ne 0) { throw (($out | Select-Object -Last 6) -join ' | ') }
        return $true
    }

    Write-Host "`n>>> [TIER 4] Security Hardening, Ring-0 Anti-Cheat, Storage & Network..." -ForegroundColor Cyan
    Assert-Harness 'Tier4_Security' 'Test-SecurityContracts.ps1 (Kernel Invariants, Anti-Cheat, NDIS/CUBIC)' {
        $out = & $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-SecurityContracts.ps1') 2>&1
        if ($LASTEXITCODE -ne 0) { throw (($out | Select-Object -Last 6) -join ' | ') }
        return $true
    }

    Write-Host "`n>>> [TIER 5] Modules (11), Bilingual GUIs (2), Image Builder (6) & Ecosystem..." -ForegroundColor Cyan
    Assert-Harness 'Tier5_Modules' 'Test-ModuleContracts.ps1 (All 11 Canonical Modules ASCII/AST/Live)' {
        $out = & $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-ModuleContracts.ps1') 2>&1
        if ($LASTEXITCODE -ne 0) { throw (($out | Select-Object -Last 6) -join ' | ') }
        return $true
    }

    Assert-Harness 'Tier5_GUI' 'Test-GuiContracts.ps1 (STA WPF XAML Instantiation + EN/ES Switcher)' {
        $out = & $ps51 -STA -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-GuiContracts.ps1') 2>&1
        if ($LASTEXITCODE -ne 0) { throw (($out | Select-Object -Last 6) -join ' | ') }
        return $true
    }

    Assert-Harness 'Tier5_Builder' 'Test-ImageBuilder.ps1 (6 Builder Scripts, Presets, Unattend XML)' {
        $out = & $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-ImageBuilder.ps1') 2>&1
        if ($LASTEXITCODE -ne 0) { throw (($out | Select-Object -Last 6) -join ' | ') }
        return $true
    }

    Assert-Harness 'Tier5_Ecosystem' 'Test-FunctionalContracts.ps1 (v4.0 Taxonomy, Bootstrappers, Zero Hardcoded Paths)' {
        $out = & $ps51 -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-FunctionalContracts.ps1') 2>&1
        if ($LASTEXITCODE -ne 0) { throw (($out | Select-Object -Last 6) -join ' | ') }
        return $true
    }

    Assert-Harness 'Tier5_PhysicalISO' 'Physical Base ISO Check (L4 Readiness)' {
        $isos = @(Get-ChildItem -LiteralPath $repoRoot -Filter '*.iso' -File -ErrorAction SilentlyContinue)
        if ($RequirePhysicalISO -and $isos.Count -eq 0) { throw "No official Windows 11 base ISO found in '$repoRoot' (-RequirePhysicalISO)." }
        return $true
    }
} else {
    Write-Host "`n[INFO] -Fast mode active (L1 pre-commit gate). Skipping Tiers 2-5." -ForegroundColor DarkGray
}

$pct = if ($script:TotalAssertions -gt 0) { [math]::Round(($script:PassedAssertions / $script:TotalAssertions) * 100, 1) } else { 0 }
Write-Host "`n==========================================================================" -ForegroundColor Cyan
Write-Host "               romanOS v4.0 EVALUATION HARNESS SUMMARY" -ForegroundColor Cyan
Write-Host "==========================================================================" -ForegroundColor Cyan
Write-Host " Total Assertions : $($script:TotalAssertions)"
Write-Host " Passed           : $($script:PassedAssertions)" -ForegroundColor Green
Write-Host " Failed           : $($script:FailedAssertions)" -ForegroundColor $(if ($script:FailedAssertions -eq 0) { 'Green' } else { 'Red' })
Write-Host " Compliance       : $pct%" -ForegroundColor $(if ($script:FailedAssertions -eq 0) { 'Green' } else { 'Red' })
Write-Host "==========================================================================" -ForegroundColor Cyan

$reportFile = if ($ReportOut) { $ReportOut } else { Join-Path $repoRoot 'scratch\RomanOS-Harness-Report.json' }
try {
    $repDir = Split-Path -Parent $reportFile
    if (-not (Test-Path -LiteralPath $repDir)) { New-Item -ItemType Directory -Path $repDir -Force | Out-Null }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($reportFile, (@{ Timestamp = (Get-Date).ToString('o'); Total = $script:TotalAssertions; Passed = $script:PassedAssertions; Failed = $script:FailedAssertions; CompliancePct = $pct; Results = $script:Results } | ConvertTo-Json -Depth 4), $utf8NoBom)
} catch {
    Write-Warning "[Harness] Unable to write JSON report '$reportFile': $($_.Exception.Message)"
}

exit $(if ($script:FailedAssertions -eq 0) { 0 } else { 1 })
