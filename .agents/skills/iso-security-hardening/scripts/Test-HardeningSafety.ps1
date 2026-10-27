<#
.SYNOPSIS
    Auditor de Políticas de Seguridad y Compatibilidad con Anti-Cheats (Gaming-Safe Hardening)
    Helper para skill iso-security-hardening conectado al SSOT Policy-Engine.ps1
#>
[CmdletBinding()]
param()

Write-Host ""
Write-Host "=== AUDITORIA DE HARDENING GAMING-SAFE Y ANTI-CHEATS ===" -ForegroundColor Cyan

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..\..")).Path
$policyEngine = Join-Path $repoRoot "scripts\Core\Policy-Engine.ps1"
if (Test-Path $policyEngine) {
    . $policyEngine
}

# 1. Auditoría LSA Protection (RunAsPPL)
$pplVal = $null
try {
    $pplVal = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" -Name RunAsPPL -ErrorAction Stop).RunAsPPL
} catch {
    $pplVal = 0
}
$pplStatus = if ($pplVal -eq 1 -or $pplVal -eq 2) { "Habilitado ($pplVal)" } else { "Estándar ($pplVal)" }
Write-Host "  🛡️ LSA RunAsPPL               : $pplStatus (Seguro para EAC / BattlEye)" -ForegroundColor Green

# 2. Auditoría Vulnerable Driver Blocklist (Requisito Riot Vanguard / EAC)
$vulnVal = $null
try {
    $vulnVal = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config" -Name VulnerableDriverBlocklistEnable -ErrorAction Stop).VulnerableDriverBlocklistEnable
} catch {
    $vulnVal = $null
}
$vulnStatus = if ($vulnVal -eq 1) { "Activo (1) [Anti-BYOVD]" } else { "No forzado ($vulnVal)" }
Write-Host "  🛡️ VulnerableDriverBlocklist  : $vulnStatus" -ForegroundColor $(if ($vulnVal -eq 1) { 'Green' } else { 'Yellow' })

# 3. Auditoría Servicio BAM (Background Activity Moderator - Requisito Anti-Cheat)
$bamStart = $null
try {
    $bamStart = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\bam" -Name Start -ErrorAction Stop).Start
} catch {
    $bamStart = $null
}
$bamOk = ($null -eq $bamStart -or $bamStart -ne 4)
Write-Host "  🛡️ Servicio Kernel BAM        : $(if ($bamOk) { "Intacto (Start=$bamStart)" } else { "DESHABILITADO [RIESGO ANTI-CHEAT]" })" -ForegroundColor $(if ($bamOk) { 'Green' } else { 'Red' })

# 4. Auditoría de Protocolos Inseguros (SMBv1 & LLMNR)
$smbv1 = $null
try {
    $smbv1 = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters" -Name SMB1 -ErrorAction Stop).SMB1
} catch {
    $smbv1 = $null
}
Write-Host "  🛡️ SMBv1 Legacy               : $(if ($smbv1 -eq 0) { 'Deshabilitado (Seguro)' } else { 'Default / No presente' })" -ForegroundColor $(if ($smbv1 -eq 0) { 'Green' } else { 'DarkGray' })

$llmnr = $null
try {
    $llmnr = (Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" -Name EnableMulticast -ErrorAction Stop).EnableMulticast
} catch {
    $llmnr = $null
}
Write-Host "  🛡️ LLMNR Multicast            : $(if ($llmnr -eq 0) { 'Deshabilitado (Seguro)' } else { 'Activo / Default' })" -ForegroundColor $(if ($llmnr -eq 0) { 'Green' } else { 'DarkGray' })

if (-not $bamOk) {
    Write-Host "`n>> [FAIL] El servicio BAM está deshabilitado, lo que rompe motores Anti-Cheat Ring-0." -ForegroundColor Red
    exit 1
}

Write-Host "`n>> AUDITORIA COMPLETADA: Configuración validada contra invariantes Gaming-Safe Ring-0." -ForegroundColor Green
exit 0
