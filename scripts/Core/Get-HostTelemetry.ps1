<#
.SYNOPSIS
    romanOS Host Telemetry Single Source of Truth (SSOT) - Get-HostTelemetry.ps1
    Inspector Canónico e Inviolable de Telemetría, Capacidades e Identidad del Sistema Operativo Host (Regla 21)

.DESCRIPTION
    Provee una fuente de verdad única, determinista y matemáticamente verificada sobre el
    sistema operativo host físico, cubriendo Windows 11 en su totalidad (21H2, 22H2, 23H2,
    24H2, 25H2, 26H2 y todas las ediciones: Home/Core, Pro, Pro for Workstations, Enterprise,
    Education e IoT Enterprise LTSC).
    Cumple con el estándar de codificación UTF-8 con BOM y compatibilidad nativa con Windows PowerShell 5.1.

.PARAMETER AsJson
    Devuelve los datos estructurados en formato JSON para consumo por herramientas o pipelines.

.PARAMETER Quiet
    Suprime la salida visual formateada y retorna exclusivamente el objeto PSCustomObject.

.EXAMPLE
    .\Get-HostTelemetry.ps1
    Muestra la telemetría formateada en consola con colores e información del host.

.EXAMPLE
    $hostInfo = .\Get-HostTelemetry.ps1 -Quiet
    Obtiene el objeto tipado en memoria.
#>

[CmdletBinding()]
param(
    [switch]$AsJson,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

function Get-RomanOSHostTelemetry {
    [CmdletBinding()]
    param()

    # 1. Consulta canónica a CIM (Win32_OperatingSystem y Win32_ComputerSystem)
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop

    # 2. Consulta canónica al Registro de Windows (HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion)
    $cvPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $cv = Get-ItemProperty -Path $cvPath -ErrorAction Stop

    # 3. Cálculo de Uptime y Memoria
    $bootTime = $os.LastBootUpTime
    $uptime = (Get-Date) - $bootTime
    $totalRAM_GB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
    $freeRAM_GB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    $usedRAM_GB = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 2)

    # 4. Clasificación de Build y Familia de Lanzamiento (Microsoft Learn Windows 11 Release Information)
    $buildNum = [int]$cv.CurrentBuild
    $ubrNum   = if ($null -ne $cv.UBR) { [int]$cv.UBR } else { 0 }
    $dispVer  = if ($cv.DisplayVersion) { "$($cv.DisplayVersion)".Trim() } else { "N/A" }
    $edId     = if ($cv.EditionID) { "$($cv.EditionID)".Trim() } else { "Professional" }

    $releaseFamily = if ($buildNum -ge 26300) { "26H2" }
                     elseif ($buildNum -ge 26200) { "25H2" }
                     elseif ($buildNum -ge 26100) { "24H2" }
                     elseif ($buildNum -ge 22631) { "23H2" }
                     elseif ($buildNum -ge 22621) { "22H2" }
                     elseif ($buildNum -ge 22000) { "21H2" }
                     else { $dispVer }

    # 5. Clasificación de Edición y Capacidades Oficiales (Microsoft Learn Policy CSP / Edition Matrix)
    $isHomeEdition           = ($edId -match '^Core')
    $isProEdition            = ($edId -match '^Professional$' -or $edId -match '^ProfessionalN$')
    $isWorkstationEdition    = ($edId -match 'Workstation')
    $isEnterpriseOrEducation = ($edId -match 'Enterprise|Education|IoT|Server')

    $is22H2OrNewer = ($buildNum -ge 22621)
    $is23H2OrNewer = ($buildNum -ge 22631)
    $is24H2OrNewer = ($buildNum -ge 26100)
    $is25H2OrNewer = ($buildNum -ge 26200)
    $is26H2OrNewer = ($buildNum -ge 26300)

    # Capacidades de Subsistema según Edición y Build:
    # - AllowTelemetry = 0 (Security) solo es respetado por DiagTrack en Enterprise/Education/IoT/Server; en Home/Pro el piso oficial es 1 (Required).
    # - Motor GPO local y BitLocker completo requieren edición distinta de Home (Core).
    # - BypassIO requiere Windows 11 22H2+ (Build 22621+).
    # - Dev Drive (ReFS optimizado) requiere Windows 11 23H2+ (Build 22631+).
    $supportsGpoEngine            = (-not $isHomeEdition)
    $supportsTelemetryLevelZero   = $isEnterpriseOrEducation
    $recommendedMinTelemetryLevel = if ($isEnterpriseOrEducation) { 0 } else { 1 }
    $supportsUltimatePerformance  = ($isWorkstationEdition -or $isEnterpriseOrEducation)
    $supportsBypassIO             = $is22H2OrNewer
    $supportsDevDrive             = $is23H2OrNewer

    # 6. Construcción del Objeto Canónico Inmutable
    return [PSCustomObject]@{
        Caption                      = $os.Caption
        EditionID                    = $edId
        DisplayVersion               = $dispVer
        ReleaseFamily                = $releaseFamily
        CurrentBuild                 = $buildNum
        UBR                          = $ubrNum
        FullBuild                    = "$buildNum.$ubrNum"
        Architecture                 = $os.OSArchitecture
        IsHomeEdition                = $isHomeEdition
        IsProEdition                 = $isProEdition
        IsWorkstationEdition         = $isWorkstationEdition
        IsEnterpriseOrEducation      = $isEnterpriseOrEducation
        Is22H2OrNewer                = $is22H2OrNewer
        Is23H2OrNewer                = $is23H2OrNewer
        Is24H2OrNewer                = $is24H2OrNewer
        Is25H2OrNewer                = $is25H2OrNewer
        Is26H2OrNewer                = $is26H2OrNewer
        SupportsGpoEngine            = $supportsGpoEngine
        SupportsTelemetryLevelZero   = $supportsTelemetryLevelZero
        RecommendedMinTelemetryLevel = $recommendedMinTelemetryLevel
        SupportsUltimatePerformance  = $supportsUltimatePerformance
        SupportsBypassIO             = $supportsBypassIO
        SupportsDevDrive             = $supportsDevDrive
        RegisteredOwner              = $cv.RegisteredOwner
        InstallDate                  = $os.InstallDate
        LastBootUpTime               = $bootTime
        UptimeMinutes                = [math]::Round($uptime.TotalMinutes, 1)
        TotalVisibleRAM              = $totalRAM_GB
        FreePhysicalRAM              = $freeRAM_GB
        UsedPhysicalRAM              = $usedRAM_GB
        Manufacturer                 = $cs.Manufacturer
        Model                        = $cs.Model
        VerifiedSource               = "CIM (Win32_OperatingSystem) + Registry ($cvPath)"
        Timestamp                    = Get-Date
    }
}

try {
    $telemetry = Get-RomanOSHostTelemetry

    if ($AsJson) {
        return ($telemetry | ConvertTo-Json -Depth 2)
    }

    if (-not $Quiet) {
        Write-Host "==========================================================" -ForegroundColor Cyan
        Write-Host "   romanOS - TELEMETRIA VERIFICADA DEL HOST (SSOT)" -ForegroundColor Cyan
        Write-Host "==========================================================" -ForegroundColor Cyan
        Write-Host "  Sistema Operativo: $($telemetry.Caption)" -ForegroundColor White
        Write-Host "  Edicion (Edition): $($telemetry.EditionID) (GPO: $($telemetry.SupportsGpoEngine) | Workstation/Ent: $($telemetry.SupportsUltimatePerformance))" -ForegroundColor White
        Write-Host "  Version (Release): $($telemetry.DisplayVersion) [Familia: $($telemetry.ReleaseFamily) | 24H2+: $($telemetry.Is24H2OrNewer)]" -ForegroundColor Green
        Write-Host "  Compilacion Build: $($telemetry.CurrentBuild)" -ForegroundColor Green
        Write-Host "  Revision (UBR):    $($telemetry.UBR)" -ForegroundColor Green
        Write-Host "  Build Completa:    $($telemetry.FullBuild)" -ForegroundColor Cyan
        Write-Host "  Arquitectura:      $($telemetry.Architecture)" -ForegroundColor White
        Write-Host "  Memoria RAM:       $($telemetry.UsedPhysicalRAM) GB en uso / $($telemetry.TotalVisibleRAM) GB total ($($telemetry.FreePhysicalRAM) GB libres)" -ForegroundColor White
        Write-Host "  Ultimo Arranque:   $($telemetry.LastBootUpTime) (Uptime: $($telemetry.UptimeMinutes) min)" -ForegroundColor White
        Write-Host "  Fuente de Verdad:  $($telemetry.VerifiedSource)" -ForegroundColor DarkGray
        Write-Host "==========================================================" -ForegroundColor Cyan
    }

    return $telemetry

} catch {
    # Guard Fail-Visible (CWE-390)
    Write-Error "[FAIL-VISIBLE] Error critico extrayendo telemetria canonica del host: $($_.Exception.Message)"
    throw
}
