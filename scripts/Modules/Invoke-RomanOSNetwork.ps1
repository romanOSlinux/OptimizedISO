<#
.SYNOPSIS
    romanOS Unified Network Diagnostics, NDIS Offloads & DNS Optimizer (Invoke-RomanOSNetwork.ps1)

.DESCRIPTION
    Canonical network module absorbing:
      - scripts\Modules\Win11-Network-Diagnostics-Optimizer.ps1 (TCP/IP CUBIC, AutoTuning, ECN, DNS/DoH SSOT, FlushDNS)
      - scripts\Core\Test-NetworkOffloadsAndRSS.ps1 (NDIS 6.85+ UDP RSC/URO, RSS queue & offload diagnostics)

    Strictly avoids obsolete/harmful tweaks (no TcpAckFrequency=1 on gigabit/fiber).
    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Audit', 'Optimize', 'FlushDNS', 'SetDNS', 'TestDNS')]
    [string]$Action = 'Audit',

    [string]$DnsProvider = 'Cloudflare',
    [string]$InterfaceAlias = '',
    [switch]$EnableDoH,
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
if ($Unattended) { $Quiet = $true }
$isSimulated = ($PSBoundParameters.ContainsKey('WhatIf') -or $WhatIfPreference)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# Resolve Core engines
$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$coreDirs = @(
    (Join-Path (Split-Path $scriptDir -Parent) 'Core'),
    (Join-Path $scriptDir 'Core'),
    (Join-Path $env:SystemRoot 'Setup\Scripts\Core')
)
foreach ($d in $coreDirs) {
    $polCand = Join-Path $d 'RomanOS.Policy.ps1'
    $hwCand  = Join-Path $d 'RomanOS.Hardware.ps1'
    if (Test-Path -LiteralPath $polCand) { . $polCand }
    if (Test-Path -LiteralPath $hwCand)  { . $hwCand }
    if (Test-Path -LiteralPath $polCand) { break }
}

function Get-RomanOSNetworkAudit {
    [CmdletBinding()]
    param()

    $offloadCaps = if (Get-Command 'Get-RomanOSNetworkOffloadCaps' -ErrorAction SilentlyContinue) {
        @(Get-RomanOSNetworkOffloadCaps)
    } else { @() }

    $netPolicies = if (Get-Command 'Get-RomanOSNetworkPolicies' -ErrorAction SilentlyContinue) {
        @(Get-RomanOSNetworkPolicies)
    } else { @() }

    $tcpGlobal = Get-NetTCPSetting -SettingName Internet -ErrorAction SilentlyContinue
    $netshGlobal = (& netsh int tcp show global 2>&1) -join "`n"
    $ecnActive = ($netshGlobal -match 'ECN Capability\s*:\s*enabled|Capacidad ECN\s*:\s*enabled|habilitada')

    return [PSCustomObject]@{
        Adapters             = $offloadCaps
        AdapterCount         = $offloadCaps.Count
        SsotNetworkPolicies  = $netPolicies.Count
        CongestionProvider   = if ($tcpGlobal) { "$($tcpGlobal.CongestionProvider)" } else { 'Unknown' }
        AutoTuningLevel      = if ($tcpGlobal) { "$($tcpGlobal.AutoTuningLevelLocal)" } else { 'Unknown' }
        EcnEnabled           = $ecnActive
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    switch ($Action) {
        'Audit' {
            $audit = Get-RomanOSNetworkAudit
            if (-not $Quiet) {
                Write-Host "=== romanOS NETWORK & NDIS AUDIT ===" -ForegroundColor Cyan
                Write-Host "  Physical Adapters : $($audit.AdapterCount) | SSOT Policies: $($audit.SsotNetworkPolicies)" -ForegroundColor White
                Write-Host "  TCP Congestion    : $($audit.CongestionProvider) | AutoTuning: $($audit.AutoTuningLevel) | ECN: $($audit.EcnEnabled)" -ForegroundColor Green
                foreach ($nic in $audit.Adapters) {
                    Write-Host ("  - {0} [{1}] | Link={2} | RSS={3} | UDP_RSC={4}" -f $nic.Name, $nic.Status, $nic.LinkSpeed, $nic.RssEnabled, $nic.UdpRscState) -ForegroundColor Gray
                }
            }
            if ($PassThru) { return $audit }
            return
        }

        'FlushDNS' {
            if ($PSCmdlet.ShouldProcess('DNS Resolver Cache', 'Clear-DnsClientCache')) {
                Clear-DnsClientCache -ErrorAction SilentlyContinue
                & ipconfig /flushdns 2>&1 | Out-Null
            }
            if (-not $Quiet) { Write-Host "  [OK] DNS resolver cache flushed." -ForegroundColor Green }
            if ($PassThru) { return [PSCustomObject]@{ Action = 'FlushDNS'; Success = $true } }
            return
        }

        'TestDNS' {
            $profiles = if (Get-Command 'Get-RomanOSDnsProfiles' -ErrorAction SilentlyContinue) { @(Get-RomanOSDnsProfiles) } else { @() }
            $bench = [System.Collections.Generic.List[PSCustomObject]]::new()
            foreach ($p in $profiles) {
                $ip = if ($p.IPv4 -and $p.IPv4.Count -gt 0) { $p.IPv4[0] } else { continue }
                $ms = 9999
                try {
                    $ping = Test-Connection -ComputerName $ip -Count 2 -ErrorAction Stop
                    $avg = ($ping | Measure-Object -Property ResponseTime -Average).Average
                    if ($null -ne $avg) { $ms = [math]::Round($avg, 1) }
                } catch {
                    $ms = 9999
                }
                $bench.Add([PSCustomObject]@{ Id = $p.Id; Name = $p.Name; PrimaryIPv4 = $ip; LatencyMs = $ms })
            }
            $sorted = @($bench | Sort-Object LatencyMs)
            if (-not $Quiet) {
                Write-Host "=== romanOS DNS LATENCY BENCHMARK ===" -ForegroundColor Cyan
                foreach ($b in $sorted) { Write-Host ("  {0,-16} ({1,-15}) : {2} ms" -f $b.Id, $b.PrimaryIPv4, $b.LatencyMs) -ForegroundColor White }
            }
            if ($PassThru) { return $sorted }
            return
        }

        'SetDNS' {
            if (-not $isAdmin -and -not $isSimulated) {
                Write-Warning "[Invoke-RomanOSNetwork] Administrator privileges required to configure DNS servers."
                if ($PassThru) { return [PSCustomObject]@{ Success = $false; Error = 'ElevationRequired' } }
                exit 1
            }
            $profile = if (Get-Command 'Get-RomanOSDnsProfileById' -ErrorAction SilentlyContinue) { Get-RomanOSDnsProfileById -Id $DnsProvider } else { $null }
            if (-not $profile) { throw "DNS profile '$DnsProvider' not found in RomanOS.Policy.ps1 SSOT." }

            $adapters = if ($InterfaceAlias) {
                @(Get-NetAdapter -Name $InterfaceAlias -ErrorAction SilentlyContinue)
            } else {
                @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
            }
            $configured = 0
            foreach ($nic in $adapters) {
                if ($PSCmdlet.ShouldProcess($nic.Name, "Set DNS to $($profile.Name) ($($profile.IPv4 -join ', '))")) {
                    Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $profile.IPv4 -ErrorAction Stop
                    if ($EnableDoH -and $profile.DoHTemplate -and (Get-Command 'Add-DnsClientDohServerAddress' -ErrorAction SilentlyContinue)) {
                        foreach ($ip in $profile.IPv4) {
                            try {
                                Add-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate $profile.DoHTemplate -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction SilentlyContinue | Out-Null
                            } catch {
                                Write-Warning "[SetDNS] DoH registration warning for ${ip}: $($_.Exception.Message)"
                            }
                        }
                    }
                    $configured++
                }
            }
            if (-not $Quiet) { Write-Host "  [OK] DNS '$($profile.Name)' configured on $configured active adapter(s)." -ForegroundColor Green }
            if ($PassThru) { return [PSCustomObject]@{ Success = $true; Provider = $profile.Id; AdaptersConfigured = $configured } }
            return
        }

        'Optimize' {
            if (-not $isAdmin -and -not $isSimulated) {
                Write-Warning "[Invoke-RomanOSNetwork] Administrator privileges required to optimize TCP/IP stack."
                if ($PassThru) { return [PSCustomObject]@{ Success = $false; Error = 'ElevationRequired' } }
                exit 1
            }
            if ($PSCmdlet.ShouldProcess('Windows TCP/IP Stack', 'Apply official CUBIC, Normal AutoTuning, RSS, and ECN policies')) {
                & netsh int tcp set global autotuninglevel=normal 2>&1 | Out-Null
                & netsh int tcp set global ecncapability=enabled 2>&1 | Out-Null
                & netsh int tcp set global rss=enabled 2>&1 | Out-Null
                & netsh int tcp set supplemental template=internet congestionprovider=cubic 2>&1 | Out-Null
                Clear-DnsClientCache -ErrorAction SilentlyContinue
            }
            $after = Get-RomanOSNetworkAudit
            if (-not $Quiet) { Write-Host "  [OK] Network stack optimized | Congestion=$($after.CongestionProvider) | AutoTuning=$($after.AutoTuningLevel) | ECN=$($after.EcnEnabled)" -ForegroundColor Green }
            if ($PassThru) { return $after }
            return
        }
    }
}
