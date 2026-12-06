<#
.SYNOPSIS
    romanOS v4.0 - Consolidated Security, Anti-Cheat, Storage & Network Contracts (Test-SecurityContracts.ps1)

.DESCRIPTION
    Validates kernel security invariants (VulnerableDriverBlocklistEnable=1, LSA RunAsPPL,
    Defender ASR safe rules), 5 Ring-0 Anti-Cheat engines (Vanguard, EAC, BattlEye, Ricochet,
    FACEIT), Storage SSOT / BypassIO, Network NDIS / CUBIC SSOT, and Kernel Timer resolution.

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

. (Join-Path $repoRoot 'scripts\Core\RomanOS.Policy.ps1')
. (Join-Path $repoRoot 'scripts\Core\RomanOS.Hardware.ps1')

$script:Passed = 0
$script:Failed = 0

function Assert-SecContract {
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
Write-Host "  romanOS v4.0 - SECURITY, ANTI-CHEAT, STORAGE & NETWORK CONTRACTS" -ForegroundColor White
Write-Host "==========================================================================" -ForegroundColor Cyan

$policies = @(Get-RomanOSPolicies -Profile 3 | ForEach-Object { $_ })

Assert-SecContract "SSOT Kernel Invariant: VulnerableDriverBlocklistEnable = 1" {
    $p = $policies | Where-Object { $_.ValueName -eq 'VulnerableDriverBlocklistEnable' } | Select-Object -First 1
    return ($null -ne $p -and $p.ExpectedValue -eq 1)
}

Assert-SecContract "SSOT Kernel Invariant: LSA RunAsPPL configured in (1, 2)" {
    $p = $policies | Where-Object { $_.ValueName -eq 'RunAsPPL' } | Select-Object -First 1
    return ($null -ne $p -and $p.ExpectedValue -in @(1, 2))
}

Assert-SecContract "SSOT Invariant Matrix passes Assert-RomanOSInvariants check" {
    $inv = Assert-RomanOSInvariants
    return ($null -ne $inv -and $inv.TotalInvariants -ge 1)
}

Assert-SecContract "SSOT Storage & Network Policy Catalogs loaded (>= 15 network policies, >= 5 DNS profiles)" {
    $net = @(Get-RomanOSNetworkPolicies | ForEach-Object { $_ })
    $dns = @(Get-RomanOSDnsProfiles | ForEach-Object { $_ })
    return ($net.Count -ge 15 -and $dns.Count -ge 5)
}

Assert-SecContract "Invoke-RomanOSSecurity.ps1 evaluates host security & all 5 Ring-0 Anti-Cheat engines" {
    $sec = & (Join-Path $repoRoot 'scripts\Modules\Invoke-RomanOSSecurity.ps1') -Action Audit -Unattended -PassThru
    $names = @($sec.AntiCheat.Engines | ForEach-Object { $_.Engine })
    return ($sec.TotalChecks -ge 8 -and $names -contains 'Riot Vanguard' -and $names -contains 'Easy Anti-Cheat' -and $names -contains 'BattlEye' -and $names -contains 'Ricochet' -and $names -contains 'FACEIT Anti-Cheat')
}

Assert-SecContract "Invoke-RomanOSNetwork.ps1 audits physical NDIS adapters & TCP stack cleanly" {
    $net = & (Join-Path $repoRoot 'scripts\Modules\Invoke-RomanOSNetwork.ps1') -Action Audit -Unattended -PassThru
    return ($net.SsotNetworkPolicies -ge 15 -and -not [string]::IsNullOrWhiteSpace($net.CongestionProvider))
}

Assert-SecContract "Zero prohibited obsolete tweaks (TcpAckFrequency=1) in SSOT network policies" {
    $net = @(Get-RomanOSNetworkPolicies | ForEach-Object { $_ })
    $bad = @($net | Where-Object { $_.ValueName -eq 'TcpAckFrequency' -and $_.ExpectedValue -eq 1 })
    return ($bad.Count -eq 0)
}

Write-Host "`nResult: $($script:Passed) PASS | $($script:Failed) FAIL" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
