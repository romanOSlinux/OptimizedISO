<#
.SYNOPSIS
    romanOS Gaming-Safe Security Hardening & Ring-0 Anti-Cheat Engine (Invoke-RomanOSSecurity.ps1)

.DESCRIPTION
    Canonical security module absorbing:
      - scripts\Modules\Invoke-WindowsSecurityHardening.ps1 (Defender ASR safe rules, LSA RunAsPPL,
        VulnerableDriverBlocklist, Secure Boot, TPM 2.0 with Medium-IL PnP fallback, UAC, Firewall, SMBv1)
      - scripts\Core\Test-AntiCheatCompatibility.ps1 (Ring-0 certification for Riot Vanguard,
        Easy Anti-Cheat, BattlEye, Ricochet, and FACEIT Anti-Cheat)

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Audit', 'HardenSafe', 'HardenStrict', 'AntiCheat')]
    [string]$Action = 'Audit',

    [switch]$AuditOnly,
    [switch]$ApplySafeHardening,
    [switch]$ApplyStrictHardening,
    [string]$OutputDir = '',
    [switch]$DesktopOutput,
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Continue'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
if ($AuditOnly)            { $Action = 'Audit' }
if ($ApplySafeHardening)   { $Action = 'HardenSafe' }
if ($ApplyStrictHardening) { $Action = 'HardenStrict' }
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
    if (Test-Path -LiteralPath $polCand) { . $polCand; break }
}

# Gaming-Safe Microsoft Defender ASR GUIDs (Zero False Positives on Games/Anti-Cheats)
$script:SafeAsrRules = @(
    @{ Guid = 'be9ba2d9-53ea-4cdc-84e5-9b1eeee46550'; Name = 'Block executable content from email/webmail' },
    @{ Guid = 'd4f940ab-401b-4efc-aadc-ad5f3c50688a'; Name = 'Block Office child processes' },
    @{ Guid = '3b576869-a4ec-4529-8536-b80a7769e899'; Name = 'Block Office creating executable content' },
    @{ Guid = '75668c1f-73b5-4cf0-bb93-3ecf5cb7cc84'; Name = 'Block Office code injection' },
    @{ Guid = 'd3e037e1-3eb8-44c8-a917-57927947596d'; Name = 'Block JS/VBS launching downloaded executables' },
    @{ Guid = '5beb7efe-fd9a-4556-801d-275e5ffc04cc'; Name = 'Block obfuscated scripts' },
    @{ Guid = '9e6c4e1f-7d60-472f-ba1a-a39ef669e4b2'; Name = 'Block credential stealing from LSASS' },
    @{ Guid = 'b2b3f03d-6a65-4f7b-a9c7-1c7ef74a9ba4'; Name = 'Block untrusted/unsigned USB processes' },
    @{ Guid = '26190899-1602-49e8-8b27-eb1d0a1ce869'; Name = 'Block Adobe Reader child processes' },
    @{ Guid = 'e6db77e5-3df2-4cf1-b95a-636979351e5b'; Name = 'Block WMI event subscription persistence' }
)

function Get-RomanOSTpmStatus {
    $tpmReady = $false; $tpmDetail = 'Unavailable'
    try {
        $tpm = Get-Tpm -ErrorAction Stop
        if ($tpm -and $tpm.TpmPresent -and $tpm.TpmReady) {
            $tpmReady = $true; $tpmDetail = 'TPM 2.0 Ready (Get-Tpm)'
        }
    } catch {
        # Fallback for Medium IL sessions where Get-Tpm requires elevation
        try {
            $pnpTpm = Get-PnpDevice -Class SecurityDevices -ErrorAction Stop | Where-Object { $_.Status -eq 'OK' -and $_.FriendlyName -match 'TPM|Trusted Platform|Plataforma Segura' } | Select-Object -First 1
            if ($pnpTpm) {
                $tpmReady = $true; $tpmDetail = "$($pnpTpm.FriendlyName) (PnP SecurityDevices OK)"
            }
        } catch {
            Write-Warning "[Security] TPM inspection failed: $($_.Exception.Message)"
        }
    }
    return [PSCustomObject]@{ Ready = $tpmReady; Detail = $tpmDetail }
}

function Invoke-RomanOSSecurityAudit {
    [CmdletBinding()]
    param()

    $checks = [System.Collections.Generic.List[PSCustomObject]]::new()
    $addCheck = {
        param([string]$Id, [string]$Category, [bool]$Passed, [int]$Weight, [string]$Detail)
        $checks.Add([PSCustomObject]@{ Id = $Id; Category = $Category; Passed = $Passed; Weight = $Weight; Detail = $Detail })
    }

    # 1. TPM 2.0
    $tpm = Get-RomanOSTpmStatus
    & $addCheck 'SEC_TPM' 'Hardware' $tpm.Ready 10 $tpm.Detail

    # 2. Secure Boot
    $sbEnabled = $false; $sbDetail = 'Disabled or Legacy BIOS'
    try {
        $sbVal = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -Name 'UEFISecureBootEnabled' -ErrorAction SilentlyContinue).UEFISecureBootEnabled
        if ($sbVal -eq 1) { $sbEnabled = $true; $sbDetail = 'UEFI Secure Boot Enabled' }
    } catch {
        Write-Warning "[Security] Secure Boot registry read failed: $($_.Exception.Message)"
    }
    & $addCheck 'SEC_SECUREBOOT' 'Hardware' $sbEnabled 10 $sbDetail

    # 3. Vulnerable Driver Blocklist (Rule 14 Invariant)
    $vdb = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config' -Name 'VulnerableDriverBlocklistEnable' -ErrorAction SilentlyContinue).VulnerableDriverBlocklistEnable
    & $addCheck 'SEC_VULN_DRIVERS' 'Kernel' ($vdb -eq 1) 15 "VulnerableDriverBlocklistEnable=$vdb"

    # 4. LSA Protection (RunAsPPL)
    $lsa = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name 'RunAsPPL' -ErrorAction SilentlyContinue).RunAsPPL
    & $addCheck 'SEC_LSA_PPL' 'Kernel' ($lsa -in @(1, 2)) 15 "RunAsPPL=$lsa"

    # 5. Defender Real-Time Protection & Firewall
    $mp = Get-MpComputerStatus -ErrorAction SilentlyContinue
    $defOk = [bool]($mp -and $mp.RealTimeProtectionEnabled)
    & $addCheck 'SEC_DEFENDER_RTP' 'Defender' $defOk 15 $(if ($defOk) { 'RealTimeProtection Active' } else { 'Inactive or Third-Party AV' })

    $fwProfiles = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue)
    $fwOk = ($fwProfiles.Count -gt 0 -and (@($fwProfiles | Where-Object { $_.Enabled -eq $true }).Count -eq $fwProfiles.Count))
    & $addCheck 'SEC_FIREWALL' 'Network' $fwOk 15 "$(@($fwProfiles | Where-Object { $_.Enabled }).Count)/$($fwProfiles.Count) profiles active"

    # 6. UAC Enabled
    $uac = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'EnableLUA' -ErrorAction SilentlyContinue).EnableLUA
    & $addCheck 'SEC_UAC' 'Identity' ($uac -eq 1) 10 "EnableLUA=$uac"

    # 7. SMBv1 Disabled
    $smb = Get-SmbServerConfiguration -ErrorAction SilentlyContinue
    $smb1Off = if ($smb) { -not $smb.EnableSMB1Protocol } else { $true }
    & $addCheck 'SEC_SMBV1_OFF' 'Network' $smb1Off 10 "EnableSMB1Protocol=$(-not $smb1Off)"

    $earned = ($checks | Where-Object { $_.Passed } | Measure-Object -Property Weight -Sum).Sum
    $maxPts = ($checks | Measure-Object -Property Weight -Sum).Sum
    $score  = if ($maxPts -gt 0) { [math]::Round(($earned / $maxPts) * 100, 0) } else { 0 }

    return [PSCustomObject]@{
        Score         = [int]$score
        PassedChecks  = @($checks | Where-Object { $_.Passed }).Count
        TotalChecks   = $checks.Count
        Checks        = $checks
    }
}

function Test-RomanOSAntiCheatMatrix {
    [CmdletBinding()]
    param()

    $engines = @(
        @{ Name = 'Riot Vanguard';     Services = @('CryptSvc', 'PlugPlay', 'RpcSs', 'DcomLaunch'); RequireSecureBoot = $true },
        @{ Name = 'Easy Anti-Cheat';   Services = @('CryptSvc', 'EventLog', 'BFE');                  RequireSecureBoot = $false },
        @{ Name = 'BattlEye';          Services = @('PlugPlay', 'CryptSvc');                         RequireSecureBoot = $false },
        @{ Name = 'Ricochet';          Services = @('mpssvc', 'BFE', 'CryptSvc');                    RequireSecureBoot = $false },
        @{ Name = 'FACEIT Anti-Cheat'; Services = @('CryptSvc', 'BFE');                              RequireSecureBoot = $true }
    )

    $sbVal = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -Name 'UEFISecureBootEnabled' -ErrorAction SilentlyContinue).UEFISecureBootEnabled
    $sbOk  = ($sbVal -eq 1)
    $vdb   = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config' -Name 'VulnerableDriverBlocklistEnable' -ErrorAction SilentlyContinue).VulnerableDriverBlocklistEnable
    $results = [System.Collections.Generic.List[PSCustomObject]]::new()

    foreach ($eng in $engines) {
        $issues = [System.Collections.Generic.List[string]]::new()
        foreach ($svcName in $eng.Services) {
            $s = Get-Service -Name $svcName -ErrorAction SilentlyContinue
            if (-not $s -or $s.StartType -eq 'Disabled') { $issues.Add("Service '$svcName' is disabled/missing") }
        }
        if ($eng.RequireSecureBoot -and -not $sbOk) { $issues.Add('UEFI Secure Boot is disabled in firmware') }
        if ($vdb -ne 1) { $issues.Add('VulnerableDriverBlocklistEnable is not set to 1') }

        $results.Add([PSCustomObject]@{
            Engine     = $eng.Name
            Compatible = ($issues.Count -eq 0)
            Issues     = @($issues)
        })
    }

    return [PSCustomObject]@{
        CompatibleCount = @($results | Where-Object { $_.Compatible }).Count
        TotalEngines    = $results.Count
        Engines         = $results
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($Action -eq 'AntiCheat') {
        $ac = Test-RomanOSAntiCheatMatrix
        if (-not $Quiet) {
            Write-Host "=== romanOS RING-0 ANTI-CHEAT COMPATIBILITY ($($ac.CompatibleCount)/$($ac.TotalEngines)) ===" -ForegroundColor Cyan
            foreach ($e in $ac.Engines) {
                $tag = if ($e.Compatible) { '[PASS]' } else { '[WARN]' }
                $col = if ($e.Compatible) { 'Green' } else { 'Yellow' }
                Write-Host "  $tag $($e.Engine) $(if ($e.Issues.Count -gt 0) { '- ' + ($e.Issues -join '; ') })" -ForegroundColor $col
            }
        }
        if ($PassThru) { return $ac }
        return
    }

    if ($Action -in @('HardenSafe', 'HardenStrict')) {
        if (-not $isAdmin -and -not $isSimulated) {
            Write-Warning "[Invoke-RomanOSSecurity] Administrator privileges required to apply security hardening."
            if ($PassThru) { return [PSCustomObject]@{ Success = $false; Error = 'ElevationRequired' } }
            exit 1
        }
        if ($PSCmdlet.ShouldProcess('Kernel & Defender ASR', "Apply $Action security hardening")) {
            Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config' -Name 'VulnerableDriverBlocklistEnable' -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
            $pplVal = if ($Action -eq 'HardenStrict') { 2 } else { 1 }
            Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name 'RunAsPPL' -Value $pplVal -Type DWord -Force -ErrorAction SilentlyContinue
            try {
                $ids = @($script:SafeAsrRules | ForEach-Object { $_.Guid })
                $acts = @($script:SafeAsrRules | ForEach-Object { 1 })
                Set-MpPreference -AttackSurfaceReductionRules_Ids $ids -AttackSurfaceReductionRules_Actions $acts -ErrorAction Stop
            } catch {
                Write-Warning "[Invoke-RomanOSSecurity] Defender ASR configuration warning: $($_.Exception.Message)"
            }
        }
    }

    $audit = Invoke-RomanOSSecurityAudit
    $ac    = Test-RomanOSAntiCheatMatrix
    $combined = [PSCustomObject]@{
        Action        = $Action
        SecurityScore = $audit.Score
        PassedChecks  = $audit.PassedChecks
        TotalChecks   = $audit.TotalChecks
        Checks        = $audit.Checks
        AntiCheat     = $ac
    }

    if (-not $Quiet) {
        Write-Host "=== romanOS SECURITY & ANTI-CHEAT REPORT ===" -ForegroundColor Cyan
        Write-Host "  Security Score : $($audit.Score)/100 ($($audit.PassedChecks)/$($audit.TotalChecks) checks)" -ForegroundColor $(if ($audit.Score -ge 80) { 'Green' } else { 'Yellow' })
        Write-Host "  Anti-Cheat OK  : $($ac.CompatibleCount)/$($ac.TotalEngines) Ring-0 engines" -ForegroundColor Cyan
        foreach ($chk in $audit.Checks) {
            $stTag = if ($chk.Passed) { '[OK]  ' } else { '[WARN]' }
            Write-Host "    $stTag $($chk.Id) ($($chk.Category)): $($chk.Detail)" -ForegroundColor $(if ($chk.Passed) { 'Green' } else { 'Yellow' })
        }
    }
    if ($DesktopOutput -or $OutputDir) {
        try {
            $targetDir = if ($OutputDir) { $OutputDir } else {
                $pd = [Environment]::GetFolderPath('CommonDesktopDirectory')
                if (-not $pd -or -not (Test-Path -LiteralPath $pd)) { Join-Path $env:PUBLIC 'Desktop' } else { $pd }
            }
            if (-not (Test-Path -LiteralPath $targetDir)) { New-Item -ItemType Directory -Path $targetDir -Force | Out-Null }
            $secHtml = Join-Path $targetDir 'INFORME_SEGURIDAD.html'
            $rowsHtml = ($audit.Checks | ForEach-Object { "<tr><td>$($_.Id)</td><td>$($_.Category)</td><td>$(if($_.Passed){'PASS'}else{'WARN'})</td><td>$($_.Detail)</td></tr>" }) -join ''
            $htmlDoc = "<html><head><meta charset='utf-8'><title>romanOS Security Report</title><style>body{font-family:Segoe UI,sans-serif;background:#0d1117;color:#f0f6fc;padding:24px;}h1{color:#00e5ff;}table{border-collapse:collapse;width:100%;max-width:820px;}td,th{border:1px solid #30363d;padding:8px 12px;text-align:left;}</style></head><body><h1>romanOS v4.0 Security &amp; Anti-Cheat Report</h1><p>Score: <strong>$($audit.Score)/100</strong> | Ring-0 Anti-Cheat Compatible: <strong>$($ac.CompatibleCount)/$($ac.TotalEngines)</strong></p><table><tr><th>Check</th><th>Category</th><th>Status</th><th>Detail</th></tr>$rowsHtml</table></body></html>"
            [System.IO.File]::WriteAllText($secHtml, $htmlDoc, (New-Object System.Text.UTF8Encoding($false)))
            if (-not $Quiet) { Write-Host "  [OK] HTML security report saved to: $secHtml" -ForegroundColor Green }
        } catch {
            Write-Warning "[Invoke-RomanOSSecurity] Could not write HTML security report: $($_.Exception.Message)"
        }
    }
    if ($PassThru) { return $combined }
}
