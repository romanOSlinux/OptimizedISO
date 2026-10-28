<#
.SYNOPSIS
    Backup-HardwareDrivers.ps1 - Respaldo Nativo de Controladores del Host para romanOS.

.DESCRIPTION
    Exporta todos los controladores de terceros (oem*.inf) activos en la máquina local
    hacia una carpeta de destino lista para ser inyectada en una imagen ISO de Windows.
    Utiliza de forma primaria el cmdlet oficial Export-WindowsDriver y fallback a pnputil.exe.

    100% compatible con Windows PowerShell 5.1 (powershell.exe) y PowerShell 7+ (pwsh).
    Codificación estricta UTF-8 con BOM.

.PARAMETER DestinationPath
    Ruta donde se guardarán los controladores exportados.
    Por defecto: carpeta 'Drivers' relativa a la ubicación de ejecución.

.PARAMETER IncludeInbox
    Si se especifica, incluye también controladores que vienen por defecto con Windows (inbox).
    Por defecto es $false (solo exporta drivers OEM de terceros).

.PARAMETER Quiet
    Suprime los mensajes informativos en consola para ejecución desatendida.

.EXAMPLE
    .\Backup-HardwareDrivers.ps1 -DestinationPath ".\Drivers"
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Position = 0)]
    [string]$DestinationPath = "",

    [Parameter()]
    [switch]$IncludeInbox,

    [Parameter()]
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

function Write-DriverLog {
    param([string]$Message, [string]$Color = "Gray")
    if (-not $Quiet) {
        Write-Host "  $Message" -ForegroundColor $Color
    }
}

# 1. Determinar ruta de destino
if ([string]::IsNullOrWhiteSpace($DestinationPath)) {
    if ($PSScriptRoot -and (Test-Path $PSScriptRoot)) {
        $DestinationPath = $PSScriptRoot
    } else {
        $DestinationPath = Join-Path (Get-Location) "Drivers"
    }
}

$DestinationPath = [System.IO.Path]::GetFullPath($DestinationPath)

if (-not (Test-Path $DestinationPath)) {
    if ($PSCmdlet.ShouldProcess($DestinationPath, "Crear directorio de destino para controladores")) {
        New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null
    }
}

if (-not $Quiet) {
    Write-Host ""
    Write-Host "  ╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "  ║        RESPALDO OFICIAL DE CONTROLADORES - romanOS           ║" -ForegroundColor Cyan
    Write-Host "  ╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""
    Write-DriverLog "Destino: $DestinationPath" "White"
}

$hwEngineCandidates = @(
    (Join-Path (Split-Path $PSScriptRoot -Parent) "Core\Hardware-Engine.ps1"),
    (Join-Path $PSScriptRoot "..\Core\Hardware-Engine.ps1"),
    "$env:WINDIR\Setup\Scripts\Core\Hardware-Engine.ps1"
)
foreach ($hwPath in $hwEngineCandidates) {
    if (Test-Path $hwPath) { . $hwPath; break }
}
$hwProfile = if (Get-Command "Get-SystemHardwareProfile" -ErrorAction SilentlyContinue) { Get-SystemHardwareProfile } else { $null }
if ($hwProfile -and -not $Quiet) {
    Write-DriverLog "Contexto SO      : $($hwProfile.OS.EditionID) $($hwProfile.OS.ReleaseFamily) (Build $($hwProfile.OS.FullBuild))" "Cyan"
    Write-DriverLog "Contexto Hardware: $($hwProfile.CPU.Name) | GPU: $($hwProfile.GPU.GpuSummary)" "Gray"
}

if ($PSCmdlet.ShouldProcess($DestinationPath, "Exportar controladores de terceros activos")) {
    $exportedCount = 0
    $exportMethod = "Export-WindowsDriver"
    $manifestData = [System.Collections.Generic.List[PSCustomObject]]::new()

    try {
        Write-DriverLog "Iniciando exportación mediante Export-WindowsDriver..." "Cyan"
        
        $drivers = Export-WindowsDriver -Online -Destination $DestinationPath -ErrorAction Stop
        
        if ($drivers) {
            $exportedCount = $drivers.Count
            foreach ($drv in $drivers) {
                $manifestData.Add([PSCustomObject]@{
                    Driver            = $drv.Driver
                    OriginalFileName  = $drv.OriginalFileName
                    ProviderName      = $drv.ProviderName
                    ClassName         = $drv.ClassName
                    Version           = $drv.Version
                    Date              = $drv.Date
                })
            }
        }
    } catch {
        Write-DriverLog "Export-WindowsDriver no disponible o arrojó advertencia: $($_.Exception.Message)" "Yellow"
        Write-DriverLog "Activando fallback oficial nativo con pnputil.exe..." "Cyan"
        $exportMethod = "pnputil.exe /export-driver"

        $pnpArgs = @("/export-driver", "*", "$DestinationPath")
        $pnpProcess = Start-Process -FilePath "pnputil.exe" -ArgumentList $pnpArgs -Wait -NoNewWindow -PassThru

        if ($pnpProcess.ExitCode -eq 0) {
            $infFiles = Get-ChildItem -Path $DestinationPath -Filter "*.inf" -Recurse -File -ErrorAction SilentlyContinue
            $exportedCount = $infFiles.Count
            foreach ($inf in $infFiles) {
                $manifestData.Add([PSCustomObject]@{
                    Driver            = $inf.Name
                    OriginalFileName  = $inf.Name
                    ProviderName      = "OEM / Third-Party"
                    ClassName         = "DriverPackage"
                    Version           = "Exported"
                    Date              = (Get-Date).ToString("yyyy-MM-dd")
                })
            }
        } else {
            Write-DriverLog "pnputil devolvió código de salida: $($pnpProcess.ExitCode)" "Red"
        }
    }

    # Crear Manifiesto JSON para trazabilidad y auditoría
    if ($exportedCount -gt 0) {
        $manifestPath = Join-Path $DestinationPath "Drivers-Manifest.json"
        try {
            $manifestOutput = [PSCustomObject]@{
                Timestamp       = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
                ComputerName    = $env:COMPUTERNAME
                OSVersion       = if ($hwProfile) { "$($hwProfile.OS.EditionID) $($hwProfile.OS.ReleaseFamily) ($($hwProfile.OS.FullBuild))" } else { "Windows 11" }
                CPU             = if ($hwProfile) { $hwProfile.CPU.Name } else { "Unknown" }
                GPU             = if ($hwProfile) { $hwProfile.GPU.GpuSummary } else { "Unknown" }
                ExportMethod    = $exportMethod
                TotalDrivers    = $exportedCount
                Drivers         = $manifestData
            }
            $manifestOutput | ConvertTo-Json -Depth 4 | Out-File -FilePath $manifestPath -Encoding UTF8 -Force
        } catch {
            Write-DriverLog "No se pudo guardar manifiesto JSON en ($manifestPath) - $($_.Exception.Message)" "Yellow"
        }

        Write-Host ""
        Write-Host "  [OK] Exportación exitosa: $exportedCount controlador(es) exportados en '$DestinationPath'." -ForegroundColor Green
        Write-Host "       Listos para integrarse automáticamente en la ISO." -ForegroundColor Gray
    } else {
        Write-Host ""
        Write-Host "  [!] No se pudieron exportar controladores o no se detectaron controladores OEM de terceros." -ForegroundColor Yellow
    }

    return [PSCustomObject]@{
        Success       = ($exportedCount -gt 0)
        TotalExported = $exportedCount
        Destination   = $DestinationPath
        Method        = $exportMethod
    }
}
