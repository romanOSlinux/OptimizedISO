<#
.SYNOPSIS
    [TEMPORARY COMPATIBILITY SHIM - PLAN-0168 Fases 1-6]
    Delegates to Get-RomanOSHostTelemetry in scripts\Core\RomanOS.Hardware.ps1.
    Removed in Fase 7 once all consumers call RomanOS.Hardware.ps1 directly.
#>

[CmdletBinding()]
param(
    [switch]$AsJson,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'RomanOS.Hardware.ps1')

$telemetry = Get-RomanOSHostTelemetry -AsJson:$AsJson -Quiet:$Quiet
if ($AsJson) {
    return $telemetry
}

if (-not $Quiet) {
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host "   romanOS - VERIFIED HOST TELEMETRY (SSOT)" -ForegroundColor Cyan
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host "  OS         : $($telemetry.Caption)" -ForegroundColor White
    Write-Host "  Edition    : $($telemetry.EditionID) (GPO: $($telemetry.SupportsGpoEngine) | Workstation/Ent: $($telemetry.SupportsUltimatePerformance))" -ForegroundColor White
    Write-Host "  Release    : $($telemetry.DisplayVersion) [Family: $($telemetry.ReleaseFamily) | 24H2+: $($telemetry.Is24H2OrNewer)]" -ForegroundColor Green
    Write-Host "  Build      : $($telemetry.FullBuild) ($($telemetry.Architecture))" -ForegroundColor Cyan
    Write-Host "  Memory RAM : $($telemetry.UsedPhysicalRAM) GB used / $($telemetry.TotalVisibleRAM) GB total ($($telemetry.FreePhysicalRAM) GB free)" -ForegroundColor White
    Write-Host "  Source     : $($telemetry.VerifiedSource)" -ForegroundColor DarkGray
    Write-Host "==========================================================" -ForegroundColor Cyan
}

return $telemetry
