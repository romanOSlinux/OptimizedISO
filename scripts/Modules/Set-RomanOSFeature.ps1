<#
.SYNOPSIS
    romanOS Unified Windows Feature Switcher (Set-RomanOSFeature.ps1)

.DESCRIPTION
    Single canonical feature switcher replacing Desktop-Helpers.ps1 and all 8 legacy
    Desktop-Helpers/*.ps1 wrappers. Governs Windows Update, Defender, Bluetooth,
    Printing, SMB File Sharing, VBS/Core Isolation, Windows Recall, and Feature
    Update Deferral under RomanOS.Policy.ps1 (SSOT) with invariant protection.

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('WindowsUpdate', 'Defender', 'Bluetooth', 'Printing', 'FileSharing', 'VBS', 'Recall', 'FeatureUpdateDeferral', 'All')]
    [Alias('HelperName', 'Name')]
    [string]$Feature = '',

    [ValidateSet('Toggle', 'Enable', 'Disable', 'Status', 'Immediate', 'Defer15', 'Defer30', 'Defer60', 'Defer90', 'Defer180', 'LockCurrentVersion')]
    [string]$Action = 'Status',

    [switch]$AssertInvariants,
    [switch]$Quiet,
    [switch]$PassThru,
    [switch]$Unattended,
    [switch]$SkipElevation
)

$ErrorActionPreference = 'Stop'
# -Unattended suppresses interactive prompts only; -Quiet controls console output.
$isSimulated = ($PSBoundParameters.ContainsKey('WhatIf') -or $WhatIfPreference)

# -----------------------------------------------------------------------------
# 1. RESOLVE CORE SSOT ENGINE (RomanOS.Policy.ps1)
# -----------------------------------------------------------------------------
$scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$policyCandidates = @(
    (Join-Path $scriptRoot '..\Core\RomanOS.Policy.ps1'),
    (Join-Path $scriptRoot 'Core\RomanOS.Policy.ps1'),
    (Join-Path $scriptRoot 'RomanOS.Policy.ps1'),
    (Join-Path $env:SystemRoot 'Setup\Scripts\Core\RomanOS.Policy.ps1')
)

$policyLoaded = $false
foreach ($cand in $policyCandidates) {
    if ($cand -and (Test-Path -LiteralPath $cand)) {
        . $cand
        $policyLoaded = $true
        break
    }
}

if (-not $policyLoaded) {
    Write-Error "[Set-RomanOSFeature] CRITICAL: Unable to locate scripts\Core\RomanOS.Policy.ps1."
    exit 1
}

# -----------------------------------------------------------------------------
# 2. UAC ELEVATION GUARD FOR MUTATIONS
# -----------------------------------------------------------------------------
$isMutation = ($Action -ne 'Status' -or $AssertInvariants)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($isMutation -and -not $isAdmin -and -not $SkipElevation -and -not $isSimulated -and $MyInvocation.InvocationName -ne '.') {
    if ($PSCmdlet.ShouldProcess("powershell.exe", "Request Administrator elevation (UAC) for feature '$Feature' ($Action)")) {
        $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $argList = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
        if ($Feature)          { $argList += @('-Feature', $Feature) }
        if ($Action)           { $argList += @('-Action', $Action) }
        if ($AssertInvariants) { $argList += '-AssertInvariants' }
        if ($Quiet)            { $argList += '-Quiet' }
        if ($Unattended)       { $argList += '-Unattended' }
        try {
            Start-Process -FilePath $ps51 -ArgumentList $argList -Verb RunAs -ErrorAction Stop
            exit 0
        } catch {
            Write-Error "[Set-RomanOSFeature] UAC elevation failed: $($_.Exception.Message)"
            exit 1
        }
    }
}

# -----------------------------------------------------------------------------
# 3. CORE FEATURE OPERATIONS
# -----------------------------------------------------------------------------
function Invoke-RomanOSFeatureAction {
    [CmdletBinding(SupportsShouldProcess = $true)]
    [Alias('Invoke-DesktopHelperToggle')]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FeatureName,

        [string]$FeatureAction = 'Status',
        [switch]$QuietOutput,
        [switch]$PassThruOutput
    )

    # Branch A: Feature Update Deferral (TargetReleaseVersion / DeferFeatureUpdatesPeriodInDays)
    if ($FeatureName -eq 'FeatureUpdateDeferral') {
        if ($FeatureAction -eq 'Status') {
            $pol = Get-RomanOSFeatureUpdatePolicy
            if (-not $QuietOutput) {
                Write-Host "=== romanOS: FEATURE UPDATE DEFERRAL POLICY ===" -ForegroundColor Cyan
                Write-Host "  Active Mode   : $($pol.Mode)" -ForegroundColor Yellow
                Write-Host "  Deferral Days : $(if ($pol.DeferEnabled) { "$($pol.DeferDays) days" } else { 'Disabled (0 days)' })" -ForegroundColor White
                Write-Host "  Version Lock  : $(if ($pol.IsVersionLocked) { "LOCKED at $($pol.TargetVersion)" } else { 'Unlocked' })" -ForegroundColor White
                Write-Host "  Host OS Build : $($pol.CurrentOSVersion)" -ForegroundColor DarkGray
            }
            if ($PassThruOutput) { return $pol }
            return $pol
        }

        $deferModes = @('Immediate', 'Defer15', 'Defer30', 'Defer60', 'Defer90', 'Defer180', 'LockCurrentVersion')
        if ($FeatureAction -notin $deferModes) {
            throw "Invalid action '$FeatureAction' for FeatureUpdateDeferral. Valid actions: $($deferModes -join ', '), Status."
        }

        if ($PSCmdlet.ShouldProcess("Windows Update Feature Policy", "Apply mode '$FeatureAction'")) {
            Set-RomanOSFeatureUpdatePolicy -Mode $FeatureAction -Quiet:$QuietOutput
            $updated = Get-RomanOSFeatureUpdatePolicy
            if ($PassThruOutput) { return $updated }
            return $true
        }
        return $false
    }

    # Branch B: Standard SSOT Feature Toggle (WindowsUpdate, Defender, Bluetooth, Printing, FileSharing, VBS, Recall)
    $helper = Get-RomanOSDesktopHelperDef -Name $FeatureName
    if (-not $helper) {
        Write-Warning "[Set-RomanOSFeature] Unknown feature '$FeatureName' in RomanOS.Policy.ps1 catalog."
        return $false
    }

    $stateObj = Get-RomanOSDesktopHelperState -Name $FeatureName
    $currentState = if ($stateObj -is [int]) { $stateObj } elseif ($stateObj -and $null -ne $stateObj.State) { [int]$stateObj.State } else { 0 }

    if ($FeatureAction -eq 'Status') {
        $statusLabel = if ($currentState -eq 1) { 'Enabled' } else { 'Disabled' }
        if (-not $QuietOutput) {
            Write-Host "[$FeatureName] $($helper.Title): $statusLabel (Value: $currentState)" -ForegroundColor Cyan
        }
        $obj = [PSCustomObject]@{
            Feature  = $FeatureName
            Helper   = $FeatureName
            Title    = $helper.Title
            State    = $currentState
            IsActive = ($currentState -eq 1)
            Status   = $statusLabel
            Success  = $true
        }
        if ($PassThruOutput) { return $obj }
        return ($currentState -eq 1)
    }

    $targetState = switch ($FeatureAction) {
        'Enable'  { 1 }
        'Disable' { 0 }
        'Toggle'  { if ($currentState -eq 1) { 0 } else { 1 } }
        default   { throw "Invalid action '$FeatureAction' for feature '$FeatureName'. Valid actions: Toggle, Enable, Disable, Status." }
    }

    if ($PSCmdlet.ShouldProcess("$($helper.Title) (TargetState=$targetState)", "Switch Windows Feature")) {
        Set-RomanOSDesktopHelperState -Name $FeatureName -State $targetState -Quiet:$QuietOutput
        if ($PassThruOutput) {
            $newStateObj = Get-RomanOSDesktopHelperState -Name $FeatureName
            $newState = if ($newStateObj -is [int]) { $newStateObj } elseif ($newStateObj -and $null -ne $newStateObj.State) { [int]$newStateObj.State } else { $targetState }
            return [PSCustomObject]@{
                Feature  = $FeatureName
                Helper   = $FeatureName
                Title    = $helper.Title
                State    = $newState
                IsActive = ($newState -eq 1)
                Status   = if ($newState -eq 1) { 'Enabled' } else { 'Disabled' }
                Success  = $true
            }
        }
        return $true
    }

    return $false
}

function Show-RomanOSFeatureMenu {
    [CmdletBinding()]
    param()

    $helpers = Get-RomanOSDesktopHelperDef
    while ($true) {
        try { Clear-Host } catch { Write-Verbose "[Set-RomanOSFeature] Clear-Host skipped in non-interactive console." }
        Write-Host "==========================================================================" -ForegroundColor Cyan
        Write-Host "                 romanOS - WINDOWS FEATURE CONTROL CENTER                 " -ForegroundColor White
        Write-Host "==========================================================================" -ForegroundColor Cyan

        $i = 1
        foreach ($h in $helpers) {
            $stObj = Get-RomanOSDesktopHelperState -Name $h.Name
            $stVal = if ($stObj -is [int]) { $stObj } elseif ($stObj -and $null -ne $stObj.State) { [int]$stObj.State } else { 0 }
            $badge = if ($stVal -eq 1) { '[ ENABLED  ]' } else { '[ DISABLED ]' }
            $color = if ($stVal -eq 1) { 'Green' } else { 'Yellow' }
            Write-Host "  $i. " -NoNewline -ForegroundColor White
            Write-Host "$badge " -NoNewline -ForegroundColor $color
            Write-Host "$($h.Title)" -ForegroundColor White
            $i++
        }

        Write-Host "--------------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host "  A. Audit System Invariants (Assert-RomanOSInvariants)" -ForegroundColor Cyan
        Write-Host "  Q. Quit" -ForegroundColor Red
        Write-Host "==========================================================================" -ForegroundColor Cyan

        $choice = Read-Host "  Select option [1-$($helpers.Count), A, Q]"
        if ($choice -match '^\d+$' -and [int]$choice -ge 1 -and [int]$choice -le $helpers.Count) {
            $selected = $helpers[[int]$choice - 1]
            $null = Invoke-RomanOSFeatureAction -FeatureName $selected.Name -FeatureAction 'Toggle'
            Start-Sleep -Seconds 1
        } elseif ($choice -ieq 'A') {
            $audit = Assert-RomanOSInvariants -AutoRemediate
            Write-Host "  Invariants Passed: $($audit.Passed) (Total: $($audit.TotalInvariants) | Violations: $($audit.ViolationsCount))" -ForegroundColor Cyan
            $null = Read-Host "  Press Enter to continue"
        } elseif ($choice -ieq 'Q') {
            break
        }
    }
}

# -----------------------------------------------------------------------------
# 4. CLI ENTRYPOINT
# -----------------------------------------------------------------------------
if ($MyInvocation.InvocationName -ne '.') {
    if ($AssertInvariants) {
        $auditRes = if ($PSCmdlet.ShouldProcess("System Invariants", "Audit and auto-remediate SSOT invariants")) {
            Assert-RomanOSInvariants -AutoRemediate
        } else {
            Assert-RomanOSInvariants
        }
        if (-not $Quiet) {
            Write-Host "[Invariants] Passed=$($auditRes.Passed) | Total=$($auditRes.TotalInvariants) | Violations=$($auditRes.ViolationsCount)" -ForegroundColor $(if ($auditRes.Passed) { 'Green' } else { 'Yellow' })
        }
        if ($PassThru) { return $auditRes }
        return
    }

    if ($Feature -eq 'All') {
        $allFeatures = @('WindowsUpdate', 'Defender', 'Bluetooth', 'Printing', 'FileSharing', 'VBS', 'Recall')
        $results = @()
        foreach ($f in $allFeatures) {
            $results += Invoke-RomanOSFeatureAction -FeatureName $f -FeatureAction 'Status' -QuietOutput:$Quiet -PassThruOutput
        }
        $results += [PSCustomObject]@{
            Feature  = 'FeatureUpdateDeferral'
            Helper   = 'FeatureUpdateDeferral'
            Title    = 'Feature Update Deferral'
            State    = (Get-RomanOSFeatureUpdatePolicy).DeferDays
            IsActive = (Get-RomanOSFeatureUpdatePolicy).DeferEnabled
            Status   = (Get-RomanOSFeatureUpdatePolicy).Mode
            Success  = $true
        }
        if ($PassThru) { return $results }
        return
    }

    if (-not [string]::IsNullOrWhiteSpace($Feature)) {
        $res = Invoke-RomanOSFeatureAction -FeatureName $Feature -FeatureAction $Action -QuietOutput:$Quiet -PassThruOutput:$PassThru
        if ($PassThru) { return $res }
    } elseif (-not $Quiet -and $Host.Name -notmatch 'ServerRemoteHost' -and -not [Console]::IsInputRedirected) {
        Show-RomanOSFeatureMenu
    }
}
