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
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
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

function Get-RomanOSCurrentDns {
    [CmdletBinding()]
    param()

    $adapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.HardwareInterface -eq $true -or $_.Status -eq 'Up' })
    $profiles = if (Get-Command 'Get-RomanOSDnsProfiles' -ErrorAction SilentlyContinue) { @(Get-RomanOSDnsProfiles | ForEach-Object { $_ }) } else { @() }
    $output = [System.Collections.Generic.List[PSCustomObject]]::new()

    foreach ($a in $adapters) {
        try {
            $dns = Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction Stop
            $servers = @($dns.ServerAddresses | Where-Object { $_ })
            $matchedProfile = 'Custom / ISP'
            if ($servers.Count -eq 0) {
                $matchedProfile = 'DHCP Automatic'
            } else {
                foreach ($p in $profiles) {
                    $pIp = if ($p.PrimaryIPv4) { $p.PrimaryIPv4 } elseif ($p.IPv4 -and $p.IPv4.Count -gt 0) { $p.IPv4[0] } else { $null }
                    if ($pIp -and ($servers -contains $pIp)) {
                        $matchedProfile = $p.Name
                        break
                    }
                }
            }
            $output.Add([PSCustomObject]@{
                InterfaceAlias  = $a.Name
                InterfaceIndex  = $a.ifIndex
                Status          = "$($a.Status)"
                DnsServers      = ($servers -join ', ')
                DetectedProfile = $matchedProfile
            })
        } catch {
            Write-Verbose "[Invoke-RomanOSNetwork] Could not query DNS on '$($a.Name)': $($_.Exception.Message)"
        }
    }
    return $output.ToArray()
}

function Test-RomanOSDnsLatency {
    [CmdletBinding()]
    param(
        [int]$Samples = 2,
        [int]$TimeoutMs = 600
    )

    $profiles = if (Get-Command 'Get-RomanOSDnsProfiles' -ErrorAction SilentlyContinue) { @(Get-RomanOSDnsProfiles | ForEach-Object { $_ }) } else { @() }
    $bench = [System.Collections.Generic.List[PSCustomObject]]::new()
    foreach ($p in $profiles) {
        $ip = if ($p.PrimaryIPv4) { $p.PrimaryIPv4 } elseif ($p.IPv4 -and $p.IPv4.Count -gt 0) { $p.IPv4[0] } else { continue }
        $latencies = [System.Collections.Generic.List[double]]::new()
        for ($s = 0; $s -lt $Samples; $s++) {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $ar = $tcp.BeginConnect($ip, 53, $null, $null)
                if ($ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false) -and $tcp.Connected) {
                    $sw.Stop()
                    $latencies.Add($sw.Elapsed.TotalMilliseconds)
                }
            } catch {
                Write-Verbose "[TestDNS] Socket probe failed for ${ip}: $($_.Exception.Message)"
            } finally {
                $tcp.Close()
            }
        }
        $avgMs = if ($latencies.Count -gt 0) { [math]::Round((($latencies | Measure-Object -Average).Average), 1) } else { -1 }
        $lossPct = [math]::Round(((($Samples - $latencies.Count) / [double]$Samples) * 100.0), 0)
        $bench.Add([PSCustomObject]@{
            Id          = $p.Id
            Name        = $p.Name
            PrimaryIPv4 = $ip
            LatencyMs   = if ($avgMs -ge 0) { $avgMs } else { 9999 }
            AverageMs   = $avgMs
            PacketLoss  = $lossPct
            Status      = if ($avgMs -ge 0) { 'Online' } else { 'Timeout' }
            Recommended = $false
        })
    }
    $sorted = @($bench | Sort-Object LatencyMs)
    $best = $sorted | Where-Object { $_.AverageMs -ge 0 } | Select-Object -First 1
    if ($best) { $best.Recommended = $true }
    return $sorted
}

function Set-RomanOSDnsServer {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ProfileId,
        [string]$InterfaceAlias = '',
        [switch]$EnableDoH,
        [switch]$Quiet
    )

    $adapters = if ($InterfaceAlias) {
        @(Get-NetAdapter -Name $InterfaceAlias -ErrorAction SilentlyContinue)
    } else {
        @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
    }
    if ($adapters.Count -eq 0) {
        $adapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1)
    }

    $configured = 0
    if ($ProfileId -ieq 'DHCP') {
        foreach ($nic in $adapters) {
            if ($PSCmdlet.ShouldProcess($nic.Name, 'Reset DNS servers to DHCP automatic')) {
                Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ResetServerAddresses -ErrorAction Stop
                $configured++
            }
        }
        Clear-DnsClientCache -ErrorAction SilentlyContinue
        return ($configured -gt 0)
    }

    $profile = if (Get-Command 'Get-RomanOSDnsProfileById' -ErrorAction SilentlyContinue) { Get-RomanOSDnsProfileById -Id $ProfileId } else { $null }
    if (-not $profile) { throw "DNS profile '$ProfileId' not found in RomanOS.Policy.ps1 SSOT." }
    $servers = if ($profile.IPv4) { @($profile.IPv4) } else { @($profile.PrimaryIPv4, $profile.SecondaryIPv4) | Where-Object { $_ } }

    foreach ($nic in $adapters) {
        if ($PSCmdlet.ShouldProcess($nic.Name, "Set DNS to $($profile.Name) ($($servers -join ', '))")) {
            Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $servers -ErrorAction Stop
            if ($EnableDoH -and $profile.DoHTemplate -and (Get-Command 'Add-DnsClientDohServerAddress' -ErrorAction SilentlyContinue)) {
                foreach ($ip in $servers) {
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
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    return ($configured -gt 0)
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
            $sorted = Test-RomanOSDnsLatency
            if (-not $Quiet) {
                Write-Host "=== romanOS DNS LATENCY BENCHMARK ===" -ForegroundColor Cyan
                foreach ($b in $sorted) {
                    $tag = if ($b.Recommended) { ' [FASTEST]' } else { '' }
                    Write-Host ("  {0,-16} ({1,-15}) : {2} ms ({3}){4}" -f $b.Id, $b.PrimaryIPv4, $b.AverageMs, $b.Status, $tag) -ForegroundColor $(if ($b.Recommended) { 'Green' } else { 'White' })
                }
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
            $ok = Set-RomanOSDnsServer -ProfileId $DnsProvider -InterfaceAlias $InterfaceAlias -EnableDoH:$EnableDoH -Quiet:$Quiet
            if (-not $Quiet) { Write-Host "  [OK] DNS '$DnsProvider' configured (Success=$ok)." -ForegroundColor Green }
            if ($PassThru) { return [PSCustomObject]@{ Success = $ok; Provider = $DnsProvider } }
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
