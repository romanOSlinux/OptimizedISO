<#
.SYNOPSIS
    RomanOS.Hardware.ps1 - Motor de Introspección y Detección Contextual de Hardware y SO
    Estándar de clasificación y diagnóstico para romanOS / OptimizedISO.

.DESCRIPTION
    Proporciona introspección determinista y desacoplada del hardware y sistema operativo
    basada en estándares oficiales de la industria:
      - Microsoft Learn Windows 11 Build & Edition Matrix (21H2/22H2/23H2/24H2/25H2/26H2; Home/Pro/Workstation/Enterprise)
      - PCI-SIG Vendor IDs (NVIDIA 10DE, AMD 1002/1022, Intel 8086, VirtIO 1AF4, VMware 15AD)
      - DMTF SMBIOS System Enclosure Specification (ChassisTypes) y Win32_Battery (AC/DC state)
      - Microsoft Storage WMI/CIM Namespace (MSFT_PhysicalDisk, MSFT_Partition, Multi-Volume NVMe/SSD/HDD/ReFS)
      - DMTF SMBIOS Physical Memory (Win32_PhysicalMemory Canales/Frecuencia)
      - Topología WMI/CIM de CPU (P/E cores híbridos, AMD 3D V-Cache multi-CCD, timers)
      - WDDM 2.7+ / HAGS y Message Signaled Interrupts (MSI/MSI-X) para GPUs PCIe
      - NDIS Physical Medium (MSFT_NetAdapter Ethernet 802.3 vs Native 802.11 Wi-Fi) y Periféricos PnP activos

    100% compatible con Windows PowerShell 5.1 (powershell.exe) y PowerShell 7+ (pwsh).
    Codificación estricta UTF-8 con BOM.

.EXAMPLE
    . "$PSScriptRoot\Core\RomanOS.Hardware.ps1"
    $hw = Get-SystemHardwareProfile
    Format-HardwareSummary -Profile $hw
    Enable-GpuMsiMode -HardwareProfile $hw
#>

$global:RomanOS_Hardware_Engine_Loaded = $true

# Cache de perfil de hardware en la sesion actual
$script:CachedHardwareProfile = $null

# -----------------------------------------------------------------------------
# TABLAS DE REFERENCIA DE ESTANDARES DE LA INDUSTRIA
# -----------------------------------------------------------------------------

# PCI-SIG Vendor IDs Oficiales
$script:PCI_VENDORS = @{
    '10DE' = 'NVIDIA'
    '1002' = 'AMD'
    '1022' = 'AMD'
    '8086' = 'Intel'
    '1AF4' = 'Red Hat / VirtIO'
    '15AD' = 'VMware'
    '1414' = 'Microsoft'
    '80EE' = 'VirtualBox'
    '1013' = 'Cirrus Logic'
    '5333' = 'S3 Graphics'
    '102B' = 'Matrox'
}

# DMTF SMBIOS Chassis Types (DSP0134 Specification Section 7.4.1)
$script:DMTF_LAPTOP_TYPES  = @(8, 9, 10, 11, 12, 14, 30, 31, 32)
$script:DMTF_DESKTOP_TYPES = @(3, 4, 5, 6, 7, 15, 16, 24, 34, 35, 36)
$script:DMTF_SERVER_TYPES  = @(17, 23, 28, 29)

$script:DMTF_CHASSIS_NAMES = @{
    1  = 'Other'
    2  = 'Unknown'
    3  = 'Desktop'
    4  = 'Low Profile Desktop'
    5  = 'Pizza Box'
    6  = 'Mini Tower'
    7  = 'Tower'
    8  = 'Portable'
    9  = 'Laptop'
    10 = 'Notebook'
    11 = 'Hand Held'
    12 = 'Docking Station'
    13 = 'All in One'
    14 = 'Sub Notebook'
    15 = 'Space-saving'
    16 = 'Lunch Box'
    17 = 'Main Server Chassis'
    18 = 'Expansion Chassis'
    19 = 'SubChassis'
    20 = 'Bus Expansion Chassis'
    21 = 'Peripheral Chassis'
    22 = 'Storage Chassis'
    23 = 'Rack Mount Chassis'
    24 = 'Sealed-case PC'
    30 = 'Tablet'
    31 = 'Convertible'
    32 = 'Detachable'
    34 = 'Stick PC'
    35 = 'Mini PC / NUC'
    36 = 'All in One'
}

# SMBIOS Memory Types (DSP0134 Specification Section 7.18.2)
$script:SMBIOS_MEMORY_TYPES = @{
    20 = 'DDR'
    21 = 'DDR2'
    22 = 'DDR2 FB-DIMM'
    24 = 'DDR3'
    26 = 'DDR4'
    27 = 'LPDDR'
    28 = 'LPDDR2'
    29 = 'LPDDR3'
    30 = 'LPDDR4'
    31 = 'Logical non-volatile device'
    32 = 'HBM'
    33 = 'HBM2'
    34 = 'DDR5'
    35 = 'LPDDR5'
}

# -----------------------------------------------------------------------------
# FUNCION PRINCIPAL: Get-SystemHardwareProfile
# -----------------------------------------------------------------------------

function Get-SystemHardwareProfile {
    [CmdletBinding()]
    param(
        [Parameter()]
        [switch]$ForceRefresh
    )

    if (-not $ForceRefresh -and $null -ne $script:CachedHardwareProfile) {
        return $script:CachedHardwareProfile
    }

    # =========================================================================
    # 1. PLATAFORMA Y FACTOR DE FORMA (DMTF SMBIOS + Win32_Battery + PCSystemType)
    # =========================================================================
    $csys    = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $encl    = Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue
    $battery = Get-CimInstance Win32_Battery        -ErrorAction SilentlyContinue

    $compManufacturer = if ($csys -and $csys.Manufacturer) { $csys.Manufacturer.Trim() } else { 'Desconocido' }
    $compModel        = if ($csys -and $csys.Model)        { $csys.Model.Trim() }        else { 'Desconocido' }
    $systemFamily     = if ($csys -and $csys.SystemFamily) { $csys.SystemFamily.Trim() } else { '' }

    # Deteccion de Maquina Virtual
    $isVM   = $false
    $vmType = 'None'
    if ($compModel -match 'Virtual|Hyper-V|VMware|KVM|QEMU|VirtualBox|Bochs|Xen' -or
        $compManufacturer -match 'Microsoft Corporation|VMware|innotek|QEMU|Xen|Red Hat') {
        $isVM = $true
        if     ($compModel -match 'Hyper-V' -or $compManufacturer -match 'Microsoft') { $vmType = 'Hyper-V' }
        elseif ($compModel -match 'VMware'  -or $compManufacturer -match 'VMware')    { $vmType = 'VMware' }
        elseif ($compModel -match 'VirtualBox' -or $compManufacturer -match 'innotek') { $vmType = 'VirtualBox' }
        elseif ($compModel -match 'KVM|QEMU'   -or $compManufacturer -match 'QEMU|Red Hat') { $vmType = 'KVM/QEMU' }
        elseif ($compModel -match 'Xen'        -or $compManufacturer -match 'Xen')     { $vmType = 'Xen' }
        else   { $vmType = 'Virtual Machine' }
    }

    # Extraccion de tipos de chasis DMTF
    $chassisTypes = @()
    if ($encl -and $encl.ChassisTypes) {
        $chassisTypes = @($encl.ChassisTypes)
    }

    $chassisNames = @()
    foreach ($ct in $chassisTypes) {
        if ($script:DMTF_CHASSIS_NAMES.ContainsKey([int]$ct)) {
            $chassisNames += $script:DMTF_CHASSIS_NAMES[[int]$ct]
        } else {
            $chassisNames += "Tipo $ct"
        }
    }
    $chassisDesc = if ($chassisNames.Count -gt 0) { $chassisNames -join ', ' } else { 'Desktop / Estandar' }

    # Clasificacion DMTF
    $isLaptopByChassis  = $false
    $isDesktopByChassis = $false
    $isServerByChassis  = $false

    foreach ($ct in $chassisTypes) {
        $ctInt = [int]$ct
        if ($script:DMTF_LAPTOP_TYPES -contains $ctInt)  { $isLaptopByChassis  = $true }
        if ($script:DMTF_DESKTOP_TYPES -contains $ctInt) { $isDesktopByChassis = $true }
        if ($script:DMTF_SERVER_TYPES -contains $ctInt)  { $isServerByChassis  = $true }
    }

    # PCSystemType (Microsoft Learn)
    $pcType = if ($csys) { [int]$csys.PCSystemType } else { 0 }
    $isLaptopByType = ($pcType -eq 2)
    $hasBattery     = ($null -ne $battery)

    # Resolucion determinista Laptop vs Desktop con filtro de UPS USB
    $isLaptop = $false
    $laptopSrc = ''

    if ($isLaptopByChassis -and $hasBattery) {
        $isLaptop = $true
        $laptopSrc = "SMBIOS ($chassisDesc) + Bateria interna"
    } elseif ($isLaptopByChassis -and -not $hasBattery) {
        $isLaptop = $true
        $laptopSrc = "SMBIOS ($chassisDesc, sin bateria)"
    } elseif ($isLaptopByType -and $hasBattery) {
        $isLaptop = $true
        $laptopSrc = "PCSystemType=Mobile + Bateria"
    } elseif ($isLaptopByType -and -not $hasBattery) {
        $isLaptop = $true
        $laptopSrc = "PCSystemType=Mobile"
    } elseif (-not $isLaptopByChassis -and $hasBattery) {
        # Conflicto tipico: Chasis torre/desktop conectado a un SAI/UPS por USB
        $isLaptop = $false
        $laptopSrc = "Desktop SMBIOS ($chassisDesc) [Bateria detectada: Posible SAI/UPS USB -> Tratado como Desktop]"
    } else {
        $isLaptop = $false
        $laptopSrc = "Desktop / Torre SMBIOS ($chassisDesc)"
    }

    $isDesktop = (-not $isLaptop -and -not $isServerByChassis)
    $isServer  = ($isServerByChassis -or $pcType -in @(4, 5, 7))

    # Estado energetico en tiempo real (Win32_Battery - Microsoft Learn)
    # BatteryStatus: 1 = Discharging, 4 = Low, 5 = Critical (En bateria DC); 2,3,6,7,8,9 = Conectado a AC
    $firstBattery   = if ($battery) { @($battery)[0] } else { $null }
    $batStatusCode  = if ($firstBattery -and $null -ne $firstBattery.BatteryStatus) { [int]$firstBattery.BatteryStatus } else { 0 }
    $batChargePct   = if ($firstBattery -and $null -ne $firstBattery.EstimatedChargeRemaining) { [int]$firstBattery.EstimatedChargeRemaining } else { 100 }
    $onBattery      = ($isLaptop -and $hasBattery -and ($batStatusCode -in @(1, 4, 5)))
    $isPluggedIn    = (-not $onBattery)
    $isBatteryLow   = ($onBattery -and $batChargePct -lt 30)

    # Identidad y Capacidades del Sistema Operativo (Windows 11 Full-Spectrum)
    $osCaption   = 'Microsoft Windows 11'
    $osEditionId = 'Professional'
    $osDispVer   = '24H2'
    $osBuildNum  = 26100
    $osUbrNum    = 0
    try {
        $cvReg = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
        if ($cvReg) {
            if ($cvReg.ProductName)    { $osCaption   = "$($cvReg.ProductName)".Trim() }
            if ($cvReg.EditionID)      { $osEditionId = "$($cvReg.EditionID)".Trim() }
            if ($cvReg.DisplayVersion) { $osDispVer   = "$($cvReg.DisplayVersion)".Trim() }
            if ($cvReg.CurrentBuild)   { $osBuildNum  = [int]$cvReg.CurrentBuild }
            if ($null -ne $cvReg.UBR)  { $osUbrNum    = [int]$cvReg.UBR }
            if ($osBuildNum -ge 22000 -and $osCaption -match 'Windows 10') {
                $osCaption = $osCaption -replace 'Windows 10', 'Windows 11'
            }
        }
    } catch {
        Write-Warning "[Hardware-Engine] No se pudo leer CurrentVersion del registro: $($_.Exception.Message)"
    }

    $osReleaseFamily = if     ($osBuildNum -ge 26300) { '26H2' }
                       elseif ($osBuildNum -ge 26200) { '25H2' }
                       elseif ($osBuildNum -ge 26100) { '24H2' }
                       elseif ($osBuildNum -ge 22631) { '23H2' }
                       elseif ($osBuildNum -ge 22621) { '22H2' }
                       elseif ($osBuildNum -ge 22000) { '21H2' }
                       else   { $osDispVer }

    $isHomeEd           = ($osEditionId -match '^Core')
    $isProEd            = ($osEditionId -match '^Professional$' -or $osEditionId -match '^ProfessionalN$')
    $isWorkstationEd    = ($osEditionId -match 'Workstation')
    $isEnterpriseOrEd   = ($osEditionId -match 'Enterprise|Education|IoT|Server')
    $is22H2Plus         = ($osBuildNum -ge 22621)
    $is23H2Plus         = ($osBuildNum -ge 22631)
    $is24H2Plus         = ($osBuildNum -ge 26100)
    $is25H2Plus         = ($osBuildNum -ge 26200)
    $is26H2Plus         = ($osBuildNum -ge 26300)
    $supportsGpoEngine  = (-not $isHomeEd)
    $supportsTelZero    = $isEnterpriseOrEd
    $minTelemetryLevel  = if ($isEnterpriseOrEd) { 0 } else { 1 }
    $supportsUltPerf    = ($isWorkstationEd -or $isEnterpriseOrEd)

    # Modern Standby (S0ix Low Power Idle)
    $hasModernStandby = $false
    if ($isLaptop) {
        try {
            $powerPlatform = Get-CimInstance -Namespace root\cimv2\power -ClassName Win32_PowerPlatform -ErrorAction SilentlyContinue
            if ($powerPlatform -and ($powerPlatform.AoAc -or $powerPlatform.ModernStandby)) {
                $hasModernStandby = $true
            } else {
                $aoacReg = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power" -Name "PlatformAoAcOverride" -ErrorAction SilentlyContinue
                if ($aoacReg) { $hasModernStandby = $true }
            }
        } catch {
            Write-Warning "[Hardware-Engine] No se pudo interrogar Win32_PowerPlatform o registro de ModernStandby: $($_.Exception.Message)"
        }
    }

    # =========================================================================
    # 2. PROCESADOR Y TOPOLOGIA DE CPU (Win32_Processor)
    # =========================================================================
    $cpuObj      = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $cpuName     = if ($cpuObj -and $cpuObj.Name) { $cpuObj.Name.Trim() } else { 'Desconocido' }
    $cpuCores    = if ($cpuObj) { [int]$cpuObj.NumberOfCores } else { 0 }
    $cpuThreads  = if ($cpuObj) { [int]$cpuObj.NumberOfLogicalProcessors } else { 0 }
    $cpuMHz      = if ($cpuObj) { [int]$cpuObj.MaxClockSpeed } else { 0 }
    $cpuManuf    = if ($cpuObj -and $cpuObj.Manufacturer) { $cpuObj.Manufacturer } else { '' }

    # Vendor CPU
    $cpuVendor = 'Unknown'
    if     ($cpuManuf -match 'AuthenticAMD' -or $cpuName -match 'AMD|Ryzen|Athlon|Epyc|Threadripper') { $cpuVendor = 'AMD' }
    elseif ($cpuManuf -match 'GenuineIntel' -or $cpuName -match 'Intel|Core|Xeon|Pentium|Celeron')     { $cpuVendor = 'Intel' }
    elseif ($cpuManuf -match 'ARM|Qualcomm'  -or $cpuName -match 'Snapdragon|Ampere|ARM')               { $cpuVendor = 'ARM' }

    # CPU Moderna (Beneficiada por GlobalTimerResolutionRequests y optimizaciones de scheduler)
    # - Intel 12th Gen+ (Alder Lake, Raptor Lake, Meteor Lake, Arrow Lake, Lunar Lake)
    # - Intel Core Ultra (Series 1 & 2)
    # - Intel Core 3/5/7 (Series 1)
    # - Intel Processor N-Series (Alder Lake-N)
    # - AMD Ryzen 5000+ (Zen 3, Zen 4, Zen 5, Ryzen AI 300)
    $isIntel12thPlus = ($cpuName -match 'i[3579]-1[2-9][0-9]{3}') -or
                       ($cpuName -match 'i[3579]-[2-9][0-9]{4}') -or
                       ($cpuName -match 'Core.*Ultra') -or
                       ($cpuName -match 'Core\s+[3579]\s+[0-9]{3}') -or
                       ($cpuName -match '1[2-9]th Gen Intel') -or
                       ($cpuName -match 'Intel.*Processor.*N[0-9]{2,3}')
    $isRyzen5kPlus   = ($cpuName -match 'Ryzen [3579] [5-9][0-9]{3}') -or
                       ($cpuName -match 'Ryzen [3579] [1-9][0-9]{4}') -or
                       ($cpuName -match 'Ryzen.*AI')
    $isModernCPU     = ($isIntel12thPlus -or $isRyzen5kPlus)

    # Clasificacion de Arquitectura Intel
    # 1. Intel Hybrid (P-Cores + E-Cores gestionados por Intel Thread Director)
    #    - Intel Core Ultra Series 1 (Meteor Lake) y Series 2 (Arrow Lake / Lunar Lake sin Hyper-Threading en P-cores)
    #    - Intel 12th-14th Gen (i5/i7/i9 12xxx-14xxx con P+E cores)
    #    - Intel Core 3/5/7 Series 1 (e.g. Core 5 120U, Core 7 150U)
    $isIntelUltra     = ($cpuVendor -eq 'Intel' -and $cpuName -match 'Core.*Ultra')
    $isIntelCoreSer12 = ($cpuVendor -eq 'Intel' -and $cpuName -match 'Core(?:\(TM\))?\s+[3579]\s+[12][0-9]{2}[A-Z]?')
    $isIntelAlderRap  = ($cpuVendor -eq 'Intel' -and ($cpuName -match 'i[579]-1[2-4][0-9]{3}') -and (($cpuThreads -gt ($cpuCores * 1.15)) -or ($cpuCores -ge 10)) -and ($cpuCores -gt 4))
    $isHybridCPU      = ($isIntelUltra -or $isIntelCoreSer12 -or $isIntelAlderRap)

    # 2. Intel E-Core Only (Alder Lake-N: N95, N100, N200, N300, i3-N305)
    $isEcoreOnly      = ($cpuVendor -eq 'Intel' -and ($cpuName -match 'Processor\s+N[0-9]{2,3}' -or $cpuName -match 'i3-N[0-9]{3}'))

    # 3. Intel Legacy Core (1st - 11th Gen: Nehalem a Rocket Lake)
    $isLegacyIntel    = ($cpuVendor -eq 'Intel' -and ($cpuName -match 'i[3579]-[1-9][0-9]{2,3}' -or $cpuName -match '[1-9]th Gen Intel') -and -not $isIntel12thPlus)

    # 4. Intel Xeon (Workstation & Server con topologia Mesh / Multi-NUMA)
    $isIntelXeon      = ($cpuVendor -eq 'Intel' -and $cpuName -match 'Xeon')

    # 5. AMD 3D V-Cache multi-CCD asimetrico (7900X3D, 7950X3D, 9900X3D, 9950X3D)
    # Requiere que el driver AMD PPM Provisioning gestione el parking del CCD sin V-Cache
    $isDualCcdX3D     = ($cpuName -match 'Ryzen 9 (7900X3D|7950X3D|9900X3D|9950X3D)')

    # 6. CPU de Recursos Limitados / Low-End (Celeron, Atom, Pentium, Ryzen 3 1xxx-3xxx, i3 1st-6th Gen)
    $isLowEndCPU      = ($cpuName -match 'Celeron|Pentium|Atom|J[0-9]{4}' -or ($cpuName -match 'N[0-9]{4}' -and $cpuName -notmatch 'Processor\s+N')) -or
                        ($cpuName -match 'Ryzen 3 [1-4][0-9]{3}') -or
                        ($cpuName -match 'i3-[1-6][0-9]{3}' -and $cpuName -notmatch 'i3-[1-6][0-9]{4}') -or
                        ($cpuCores -le 2 -and $cpuMHz -le 2400)

    # Temperatura CPU en Idle (MSAcpi_ThermalZoneTemperature)
    $cpuTempC    = $null
    $cpuTempWarn = $false
    try {
        $thermalZones = Get-CimInstance -Namespace 'root/WMI' -ClassName 'MSAcpi_ThermalZoneTemperature' -ErrorAction Stop
        if ($thermalZones) {
            $rawTemp = ($thermalZones | Select-Object -First 1).CurrentTemperature
            if ($rawTemp -gt 2732) {
                $cpuTempC = [math]::Round(($rawTemp - 2732) / 10, 1)
                $cpuTempWarn = ($isLaptop -and $cpuTempC -gt 70)
            }
        }
    } catch {
        $cpuTempC = $null
    }

    # =========================================================================
    # 3. MEMORIA RAM Y CANALES (Win32_PhysicalMemory + Win32_ComputerSystem)
    # =========================================================================
    $ramBytes = if ($csys) { [long]$csys.TotalPhysicalMemory } else { 0 }
    $ramGiB   = [math]::Round($ramBytes / 1GB, 1)
    $isLowRAM = ($ramGiB -le 4.0)

    $ramModules    = @()
    $moduleCount   = 0
    $channelCount  = 0
    $isSingleChan  = $false
    $memoryTypeStr = 'Unknown'
    $ramSpeedMHz   = 0

    try {
        $ramModules  = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop)
        $moduleCount = $ramModules.Count

        if ($moduleCount -gt 0) {
            $firstMod = $ramModules[0]
            if ($firstMod.ConfiguredClockSpeed) { $ramSpeedMHz = [int]$firstMod.ConfiguredClockSpeed }
            elseif ($firstMod.Speed)            { $ramSpeedMHz = [int]$firstMod.Speed }

            $smbType = [int]$firstMod.SMBIOSMemoryType
            if ($script:SMBIOS_MEMORY_TYPES.ContainsKey($smbType)) {
                $memoryTypeStr = $script:SMBIOS_MEMORY_TYPES[$smbType]
            }

            # Deteccion de canales por BankLabel o DeviceLocator
            $distinctBanks = @($ramModules | Select-Object -ExpandProperty BankLabel -Unique | Where-Object { $_ })
            if ($distinctBanks.Count -gt 1) {
                $channelCount = $distinctBanks.Count
            } else {
                $distinctLocs = @($ramModules | Select-Object -ExpandProperty DeviceLocator -Unique | Where-Object { $_ })
                $channelCount = $distinctLocs.Count
            }

            if ($moduleCount -eq 1 -or $channelCount -le 1) {
                $isSingleChan = $true
                $channelModeStr = 'Single-Channel'
            } elseif ($channelCount -eq 2 -or $moduleCount -eq 2) {
                $isSingleChan = $false
                $channelModeStr = 'Dual-Channel'
            } elseif ($channelCount -ge 4 -or $moduleCount -ge 4) {
                $isSingleChan = $false
                $channelModeStr = 'Quad/Multi-Channel'
            } else {
                $isSingleChan = $false
                $channelModeStr = "$moduleCount Modulos"
            }
        }
    } catch {
        $moduleCount    = 0
        $channelCount   = 0
        $channelModeStr = 'Desconocido'
    }

    # =========================================================================
    # 4. ALMACENAMIENTO MULTI-VOLUMEN Y DIRECTSTORAGE (CIM MSFT_PhysicalDisk + MSFT_Partition + Win32_LogicalDisk)
    # =========================================================================
    $isHDD               = $false
    $isNVMe              = $false
    $isSATA              = $false
    $isSSD               = $false
    $diskBusType         = 'Desconocido'
    $diskMediaType       = 'Desconocido'
    $bootDiskNumber      = -1
    $bootModel           = 'Desconocido'
    $diskLabel           = 'Desconocido'
    $isBypassIOSupported = $false
    $directStorageStatus = 'No evaluado'
    $physicalDiskList    = [System.Collections.Generic.List[PSCustomObject]]::new()
    $volumeList          = [System.Collections.Generic.List[PSCustomObject]]::new()
    $hasAnyHdd           = $false
    $hasPhysicalHdd      = $false
    $hasAnySsd           = $false
    $hasAnyNvme          = $false
    $hasAnyRefs          = $false
    $sysFreeGB           = 0.0
    $sysFreePct          = 100.0
    $sysDriveLetter      = if ($env:SystemDrive) { $env:SystemDrive.TrimEnd(':') } else { 'C' }

    # Tablas canonicas MSFT_PhysicalDisk (Microsoft Learn Storage WMI Provider)
    $busTypeMap = @{
        1 = 'SCSI'; 2 = 'ATAPI'; 3 = 'ATA'; 7 = 'USB'; 8 = 'RAID';
        10 = 'SAS'; 11 = 'SATA'; 14 = 'Virtual'; 15 = 'FileBackedVirtual';
        16 = 'StorageSpaces'; 17 = 'NVMe'
    }
    $mediaTypeMap = @{
        0 = 'Unspecified'; 3 = 'HDD'; 4 = 'SSD'; 5 = 'SCM'
    }

    try {
        $cimDisks     = @(Get-CimInstance -Namespace 'root/Microsoft/Windows/Storage' -ClassName 'MSFT_Disk' -ErrorAction Stop)
        $cimPhysDisks = @(Get-CimInstance -Namespace 'root/Microsoft/Windows/Storage' -ClassName 'MSFT_PhysicalDisk' -ErrorAction Stop)
        $cimParts     = @(Get-CimInstance -Namespace 'root/Microsoft/Windows/Storage' -ClassName 'MSFT_Partition' -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })
        $logicalDisks = @(Get-CimInstance -ClassName 'Win32_LogicalDisk' -Filter 'DriveType=3' -ErrorAction SilentlyContinue)

        $bootDisk = $cimDisks | Where-Object { $_.IsBoot -eq $true } | Select-Object -First 1
        if (-not $bootDisk -and $cimDisks.Count -gt 0) {
            $bootDisk = $cimDisks | Sort-Object Number | Select-Object -First 1
        }
        if ($bootDisk) {
            $bootDiskNumber = [int]$bootDisk.Number
            $sysDisk = $cimPhysDisks | Where-Object { "$($_.DeviceId)" -eq "$bootDiskNumber" } | Select-Object -First 1
            if (-not $sysDisk -and $cimPhysDisks.Count -gt 0) {
                $sysDisk = $cimPhysDisks[0]
            }
            if ($sysDisk) {
                $rawBus = $sysDisk.BusType
                $rawMed = $sysDisk.MediaType
                $diskBusType   = if ($rawBus -is [int] -or $rawBus -is [uint16] -or "$rawBus" -match '^\d+$') {
                    if ($busTypeMap.ContainsKey([int]$rawBus)) { $busTypeMap[[int]$rawBus] } else { "$rawBus" }
                } else { "$rawBus" }
                $diskMediaType = if ($rawMed -is [int] -or $rawMed -is [uint16] -or "$rawMed" -match '^\d+$') {
                    if ($mediaTypeMap.ContainsKey([int]$rawMed)) { $mediaTypeMap[[int]$rawMed] } else { "$rawMed" }
                } else { "$rawMed" }
                $bootModel     = if ($sysDisk.FriendlyName) { "$($sysDisk.FriendlyName)".Trim() } elseif ($bootDisk.FriendlyName) { "$($bootDisk.FriendlyName)".Trim() } else { 'Desconocido' }

                $isHDD  = ($diskMediaType -eq 'HDD')
                $isNVMe = ($diskBusType   -eq 'NVMe')
                $isSATA = ($diskBusType   -eq 'SATA')
                $isSSD  = ($diskMediaType -eq 'SSD' -or $isNVMe)

                if     ($isNVMe)                  { $diskLabel = 'NVMe SSD' }
                elseif ($isSATA -and -not $isHDD) { $diskLabel = 'SATA SSD' }
                elseif ($isHDD)                   { $diskLabel = 'HDD' }
                else                              { $diskLabel = "$diskBusType / $diskMediaType" }
            }
        }

        # Evaluar discos fisicos globales conectados a la placa base
        $physicalDiskList = [System.Collections.Generic.List[PSCustomObject]]::new()
        $hasPhysicalHdd   = $false
        $mountedDiskNums  = @($cimParts | Where-Object { $_.DriveLetter } | Select-Object -ExpandProperty DiskNumber -Unique)
        foreach ($pd in $cimPhysDisks) {
            $pdBus = if ($busTypeMap.ContainsKey([int]$pd.BusType)) { $busTypeMap[[int]$pd.BusType] } else { "$($pd.BusType)" }
            $pdMed = if ($mediaTypeMap.ContainsKey([int]$pd.MediaType)) { $mediaTypeMap[[int]$pd.MediaType] } else { "$($pd.MediaType)" }
            if ($pdMed -eq 'HDD') { $hasPhysicalHdd = $true }
            if ($pdBus -eq 'NVMe') { $hasAnyNvme = $true; $hasAnySsd = $true }
            if ($pdMed -eq 'SSD') { $hasAnySsd = $true }
            $pdSizeGB = if ($pd.Size -gt 0) { [math]::Round($pd.Size / 1GB, 1) } else { 0.0 }
            $physicalDiskList.Add([PSCustomObject]@{
                DeviceId                = "$($pd.DeviceId)"
                FriendlyName            = if ($pd.FriendlyName) { "$($pd.FriendlyName)".Trim() } else { 'Disco Fisico' }
                BusType                 = $pdBus
                MediaType               = $pdMed
                SizeGB                  = $pdSizeGB
                HasMountedWindowsVolume = ($mountedDiskNums -contains [int]$pd.DeviceId)
            })
        }

        # Mapear volumen por volumen (Regla 14: NVMe vs SATA SSD vs HDD vs ReFS)
        foreach ($ld in $logicalDisks) {
            $dlChar = "$($ld.DeviceID)".TrimEnd(':')
            if (-not $dlChar) { continue }
            $partObj = $cimParts | Where-Object { ([char]$_.DriveLetter) -eq $dlChar } | Select-Object -First 1
            $dNum    = if ($partObj -and $null -ne $partObj.DiskNumber) { [int]$partObj.DiskNumber } else { $bootDiskNumber }
            $pDisk   = $cimPhysDisks | Where-Object { "$($_.DeviceId)" -eq "$dNum" } | Select-Object -First 1

            $vBus = if ($pDisk) {
                if ($busTypeMap.ContainsKey([int]$pDisk.BusType)) { $busTypeMap[[int]$pDisk.BusType] } else { "$($pDisk.BusType)" }
            } else { $diskBusType }
            $vMed = if ($pDisk) {
                if ($mediaTypeMap.ContainsKey([int]$pDisk.MediaType)) { $mediaTypeMap[[int]$pDisk.MediaType] } else { "$($pDisk.MediaType)" }
            } else { $diskMediaType }
            $vModel = if ($pDisk -and $pDisk.FriendlyName) { "$($pDisk.FriendlyName)".Trim() } else { $bootModel }

            $vIsNvme = ($vBus -eq 'NVMe')
            $vIsSata = ($vBus -eq 'SATA')
            $vIsHdd  = ($vMed -eq 'HDD')
            $vIsSsd  = ($vMed -eq 'SSD' -or $vIsNvme)
            $vFs     = if ($ld.FileSystem) { "$($ld.FileSystem)".Trim() } else { 'NTFS' }
            $vIsRefs = ($vFs -eq 'ReFS')

            if ($vIsHdd)  { $hasAnyHdd  = $true }
            if ($vIsSsd)  { $hasAnySsd  = $true }
            if ($vIsNvme) { $hasAnyNvme = $true }
            if ($vIsRefs) { $hasAnyRefs = $true }

            $vSizeGB = if ($ld.Size -gt 0) { [math]::Round($ld.Size / 1GB, 1) } else { 0.0 }
            $vFreeGB = if ($ld.FreeSpace -gt 0) { [math]::Round($ld.FreeSpace / 1GB, 1) } else { 0.0 }
            $vFreePct = if ($ld.Size -gt 0) { [math]::Round(($ld.FreeSpace / $ld.Size) * 100, 1) } else { 100.0 }
            $isSysVol = ($dlChar -eq $sysDriveLetter)

            if ($isSysVol) {
                $sysFreeGB  = $vFreeGB
                $sysFreePct = $vFreePct
            }

            $volumeList.Add([PSCustomObject]@{
                DriveLetter    = "${dlChar}:"
                VolumeName     = if ($ld.VolumeName) { "$($ld.VolumeName)" } else { '' }
                FileSystem     = $vFs
                IsReFS         = $vIsRefs
                DiskNumber     = $dNum
                Model          = $vModel
                BusType        = $vBus
                MediaType      = $vMed
                IsNVMe         = $vIsNvme
                IsSATA         = $vIsSata
                IsSSD          = $vIsSsd
                IsHDD          = $vIsHdd
                IsSystemVolume = $isSysVol
                SizeGB         = $vSizeGB
                FreeSpaceGB    = $vFreeGB
                FreePercent    = $vFreePct
                IsLowDiskSpace = ($vFreeGB -lt 15.0 -or $vFreePct -lt 10.0)
            })
        }
    } catch {
        # Fallback analitico mediante Win32_DiskDrive
        try {
            $wmiDisk = Get-CimInstance Win32_DiskDrive -ErrorAction Stop | Sort-Object Index | Select-Object -First 1
            $bootModel = if ($wmiDisk.Model) { $wmiDisk.Model } else { 'Desconocido' }
            if ($bootModel -match 'HDD|WD[^C]|Seagate|Toshiba|Hitachi|HGST|ST[0-9]') {
                $isHDD = $true; $hasAnyHdd = $true; $diskLabel = 'HDD (heuristica)'
            } elseif ($bootModel -match 'NVMe|PCIe') {
                $isNVMe = $true; $isSSD = $true; $hasAnyNvme = $true; $hasAnySsd = $true; $diskLabel = 'NVMe SSD (heuristica)'
            } else {
                $isSSD = $true; $hasAnySsd = $true; $diskLabel = 'SSD / Desconocido'
            }
        } catch {
            $diskLabel = 'Desconocido'
        }
    }

    # DirectStorage / BypassIO (Solo aplicable y verificable en discos NVMe)
    if ($isNVMe) {
        $targetDrive = if ($env:SystemDrive) { "$($env:SystemDrive)\" } else { "C:\" }
        try {
            $bypassIoOut = & fsutil.exe bypassIO state $targetDrive 2>&1 | Out-String
            if ($bypassIoOut -match 'BypassIo is (?:supported|enabled)|est[aá] (?:admitido|habilitado)') {
                $isBypassIOSupported = $true
                $directStorageStatus = 'DirectStorage / BypassIO: ACTIVO [OK]'
            } else {
                $isBypassIOSupported = $false
                $directStorageStatus = 'DirectStorage: Estandar (sin BypassIO)'
            }
        } catch {
            Write-Warning "[Hardware-Engine] Error interrogando BypassIO con fsutil en ($targetDrive) - $($_.Exception.Message)"
            $directStorageStatus = 'DirectStorage: NVMe detectado (fsutil no accesible)'
        }
    } else {
        $directStorageStatus = 'DirectStorage: N/A (disco no es NVMe)'
    }

    # =========================================================================
    # 5. MOTOR GRAFICO Y GPUS (PCI-SIG Standard Vendor IDs + PNPDeviceID)
    # =========================================================================
    $rawGpuObjs = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)
    $gpuDevices = [System.Collections.Generic.List[PSCustomObject]]::new()

    $hasDedicatedGpu = $false
    $hasIntegratedGpu = $false
    $hasNvidiaGpu    = $false
    $hasAmdGpu       = $false
    $hasIntelArcGpu  = $false
    $hasVirtualGpu   = $false
    $hasRdna3Igpu    = $false  # PLAN-0048: iGPUs RDNA3/3.5 (Radeon 760M/780M/890M/etc.)

    foreach ($g in $rawGpuObjs) {
        $gName    = if ($g.Name) { $g.Name.Trim() } else { 'Controlador de pantalla' }
        $pnpId    = if ($g.PNPDeviceID) { $g.PNPDeviceID.Trim() } else { '' }
        $drvVer   = if ($g.DriverVersion) { $g.DriverVersion.Trim() } else { '' }
        $vram     = if ($g.AdapterRAM) { [long]$g.AdapterRAM } else { 0 }

        # Extraccion de Vendor ID y Device ID del PNPDeviceID (formato PCI\VEN_xxxx&DEV_yyyy...)
        $vendorId = ''
        $deviceId = ''
        if ($pnpId -match 'VEN_([0-9A-Fa-f]{4})') {
            $vendorId = $matches[1].ToUpper()
        }
        if ($pnpId -match 'DEV_([0-9A-Fa-f]{4})') {
            $deviceId = $matches[1].ToUpper()
        }

        # Identificar Fabricante por PCI Vendor ID
        $vendorName = 'Other'
        if ($script:PCI_VENDORS.ContainsKey($vendorId)) {
            $vendorName = $script:PCI_VENDORS[$vendorId]
        } elseif ($gName -match 'NVIDIA') {
            $vendorName = 'NVIDIA'; $vendorId = '10DE'
        } elseif ($gName -match 'Radeon|AMD|ATI') {
            $vendorName = 'AMD'; $vendorId = '1002'
        } elseif ($gName -match 'Intel') {
            $vendorName = 'Intel'; $vendorId = '8086'
        }

        # Clasificacion Dedicada vs Integrada vs Virtual
        $isDedicated  = $false
        $isIntegrated = $false
        $isVirtual    = $false
        $supportsMsi  = $false
        $supportsHags = $false

        # Todo dispositivo sobre bus PCI soporta Message Signaled Interrupts (MSI/MSI-X)
        if ($pnpId -match '^PCI\\') {
            $supportsMsi = $true
        }

        # Clasificacion segun Vendor y Arquitectura
        switch ($vendorId) {
            '10DE' {
                # NVIDIA: Todas las GPUs modernas x86 son dedicadas
                $isDedicated    = $true
                $hasNvidiaGpu   = $true
                $hasDedicatedGpu = $true

                # HAGS en NVIDIA: WDDM 2.7+ (Driver 451.48+ / DriverVersion 27.21.14.5148+) y Pascal (GTX 10xx)+
                if ($drvVer) {
                    if ($drvVer -match '^[2-9][7-9]\.' -or $drvVer -match '^[3-9][0-9]\.') {
                        $supportsHags = $true
                    }
                }
            }

            { $_ -in @('1002', '1022') } {
                # AMD: Diferenciar dGPU (Radeon RX / R9 / Pro) de APU iGPU
                # PLAN-0048: Ampliado para detectar iGPUs RDNA3/RDNA3.5 (760M/780M/890M)
                $hasAmdGpu = $true

                # Detectar iGPUs RDNA3/3.5: patron [6-8][0-9]{2}M (ej: 760M, 780M, 890M, 680M)
                $isRdna3Integrated = ($gName -match 'Radeon.*[6-8][0-9]{2}M') -or
                                     ($gName -match 'Radeon.*[89][0-9]{2}M') -or
                                     ($gName -match 'Radeon.*890M|Radeon.*780M|Radeon.*760M|Radeon.*680M')

                if ($gName -match 'Radeon.*(RX|Pro|Vega 56|Vega 64|VII|R9|R7)|HD [789][0-9]{3}' -or
                    $vram -ge 1500000000 -or
                    ($pnpId -match 'DEV_67DF' -or $pnpId -match 'DEV_7[0-9A-Fa-f]{3}')) {
                    # Excluir iGPUs RDNA3 que tengan VRAM reportada >= 1.5GB (UMA framebuffer)
                    if (-not $isRdna3Integrated) {
                        $isDedicated     = $true
                        $hasDedicatedGpu = $true
                    } else {
                        $isIntegrated     = $true
                        $hasIntegratedGpu = $true
                        $hasRdna3Igpu     = $true
                    }
                } elseif ($isRdna3Integrated) {
                    $isIntegrated     = $true
                    $hasIntegratedGpu = $true
                    $hasRdna3Igpu     = $true
                } else {
                    $isIntegrated     = $true
                    $hasIntegratedGpu = $true
                }

                # HAGS en AMD: WDDM 2.7+ para dGPUs RDNA1+ (RX 5000+)
                # PLAN-0048: Extendido a iGPUs RDNA3 (760M/780M/890M) con driver 24.x+
                if (($gName -match 'RX [5-9][0-9]{3}|RX [1-9][0-9]{4}|Radeon 7[0-9]{3}' -or $isRdna3Integrated) -and
                    ($drvVer -match '^[2-9][7-9]\.' -or $drvVer -match '^[3-9][0-9]\.')) {
                    $supportsHags = $true
                }
            }

            '8086' {
                # Intel: Diferenciar Intel Arc dGPU (DG2/Battlemage: DEV_56xx, DEV_E2xx, DEV_4905) de UHD/Iris iGPU
                if ($gName -match 'Arc|DG1|DG2' -or $deviceId -match '^(56|E2|4905|4906)') {
                    $isDedicated     = $true
                    $hasIntelArcGpu  = $true
                    $hasDedicatedGpu = $true
                    $supportsHags    = $true
                } else {
                    $isIntegrated     = $true
                    $hasIntegratedGpu = $true
                }
            }

            { $_ -in @('1AF4', '15AD', '1414', '80EE') } {
                # Controladores de pantalla virtuales
                $isVirtual      = $true
                $hasVirtualGpu  = $true
                $supportsMsi    = $false
            }

            default {
                if ($vram -gt 1500000000) {
                    $isDedicated     = $true
                    $hasDedicatedGpu = $true
                } else {
                    $isIntegrated     = $true
                    $hasIntegratedGpu = $true
                }
            }
        }

        # Registro y Estado de MSI en el dispositivo
        $devParamsPath = if ($pnpId) { "HKLM:\SYSTEM\CurrentControlSet\Enum\$pnpId\Device Parameters" } else { '' }
        $msiRegPath    = if ($devParamsPath) { "$devParamsPath\Interrupt Management\MessageSignaledInterruptProperties" } else { '' }
        $currentMsiVal = $null

        if ($msiRegPath -and (Test-Path $msiRegPath)) {
            try {
                $currentMsiVal = (Get-ItemProperty -Path $msiRegPath -Name 'MSISupported' -ErrorAction Stop).MSISupported
            } catch {
                Write-Warning "[Hardware-Engine] No se pudo leer MSISupported en ($msiRegPath) - $($_.Exception.Message)"
            }
        }

        $gpuDevices.Add([PSCustomObject]@{
            Name                 = $gName
            PNPDeviceID          = $pnpId
            VendorId             = $vendorId
            VendorName           = $vendorName
            DeviceId             = $deviceId
            DriverVersion        = $drvVer
            AdapterRAM           = $vram
            IsDedicated          = $isDedicated
            IsIntegrated         = $isIntegrated
            IsVirtual            = $isVirtual
            SupportsHAGS         = $supportsHags
            SupportsMSI          = $supportsMsi
            MsiStatus            = $currentMsiVal
            DeviceParametersPath = $devParamsPath
            MsiRegistryPath      = $msiRegPath
        })
    }

    $primaryGpu = if ($gpuDevices.Count -gt 0) {
        # Priorizar GPU dedicada si existe, de lo contrario la primera
        $dg = $gpuDevices | Where-Object { $_.IsDedicated } | Select-Object -First 1
        if ($dg) { $dg } else { $gpuDevices[0] }
    } else {
        $null
    }

    $gpuSummary = if ($gpuDevices.Count -gt 0) {
        ($gpuDevices | Select-Object -ExpandProperty Name) -join ' | '
    } else {
        'No detectada'
    }

    # =========================================================================
    # 5.5 DETECCION UNIFICADA DE PNP, NPU, RED ACTIVA Y PERIFERICOS CONECTADOS
    # =========================================================================
    $hasNpu          = $false
    $npuDeviceName   = ''
    $npuVendor       = 'None'
    $npuDevices      = [System.Collections.Generic.List[PSCustomObject]]::new()

    $hasBluetooth        = $false
    $btDeviceCount       = 0
    $hasPhysicalPrinter  = $false
    $printerNames        = [System.Collections.Generic.List[string]]::new()
    $hasAudioEndpoints   = $false
    $hasUsbAudio         = $false
    $hasWebcam           = $false
    $hasBiometrics       = $false
    $hasGamepad          = $false
    $hasTpm20            = $false

    try {
        $allPnp = @(Get-CimInstance -ClassName 'Win32_PnPEntity' -Filter 'ConfigManagerErrorCode = 0' -Property Name, PNPClass, DeviceID, Service -ErrorAction SilentlyContinue)
        foreach ($dev in $allPnp) {
            $pClass = if ($dev.PNPClass) { "$($dev.PNPClass)" } else { '' }
            $pName  = if ($dev.Name)     { "$($dev.Name)" }     else { '' }
            $pDevId = if ($dev.DeviceID) { "$($dev.DeviceID)" } else { '' }
            $pSvc   = if ($dev.Service)  { "$($dev.Service)" }  else { '' }

            if ($pClass -eq 'ComputeAccelerator') {
                $hasNpu = $true
                $npuMfr = 'Unknown'
                if     ($pName -match 'AMD|XDNA|Ryzen AI' -or $pDevId -match 'AMD|XDNA') { $npuMfr = 'AMD' }
                elseif ($pName -match 'Intel|AI Boost|MTL|ARL' -or $pDevId -match '8086') { $npuMfr = 'Intel' }
                elseif ($pName -match 'Qualcomm|Hexagon|Snapdragon' -or $pDevId -match 'QCOM') { $npuMfr = 'Qualcomm' }
                if ($npuVendor -eq 'None') { $npuVendor = $npuMfr }
                if ($npuDeviceName -eq '') { $npuDeviceName = $pName }
                $npuDevices.Add([PSCustomObject]@{ Name = $pName; Vendor = $npuMfr; HardwareId = $pDevId; Status = 'OK' })
            }
            if ($pClass -eq 'Bluetooth' -or $pSvc -match '^(BTHUSB|BTHPORT|BthEnum|BthLEEnum)$') {
                $hasBluetooth = $true
                $btDeviceCount++
            }
            if ($pClass -in @('AudioEndpoint', 'MEDIA')) {
                $hasAudioEndpoints = $true
                if ($pClass -eq 'MEDIA' -and $pDevId -match '^USB\\') {
                    $hasUsbAudio = $true
                }
            }
            if ($pClass -in @('Camera', 'Image') -or $pName -match 'Webcam|Integrated Camera|USB Video') {
                $hasWebcam = $true
            }
            if ($pClass -eq 'Biometric' -or $pName -match 'Fingerprint|Windows Hello|Biometric') {
                $hasBiometrics = $true
            }
            if ($pClass -match 'XboxComposite|XnaComposite' -or $pDevId -match 'IG_[0-9A-F]{2}|VID_045E&PID_02|VID_054C' -or $pName -match 'Xbox.*Controller|Gamepad|Wireless Controller|DualSense|DualShock') {
                $hasGamepad = $true
            }
            if ($pClass -eq 'SecurityDevices' -and ($pSvc -eq 'TPM' -or $pDevId -match 'MSFT0101' -or $pName -match 'Trusted Platform Module|TPM|plataforma segura')) {
                $hasTpm20 = $true
            }
        }

        if (-not $hasNpu) {
            if ($cpuName -match 'Ryzen.*[78][0-9]{2}[0-9]U|Ryzen.*9[0-9]{2}[0-9][A-Z]|Ryzen.*AI|Ryzen.*[89][0-9]{3}H') {
                $hasNpu = $true; $npuVendor = 'AMD'; $npuDeviceName = 'AMD XDNA NPU (heuristica por CPU)'
            } elseif ($cpuName -match 'Core.*Ultra [1-9][0-9]{2}') {
                $hasNpu = $true; $npuVendor = 'Intel'; $npuDeviceName = 'Intel AI Boost NPU (heuristica por CPU)'
            } elseif ($cpuName -match 'Snapdragon X') {
                $hasNpu = $true; $npuVendor = 'Qualcomm'; $npuDeviceName = 'Qualcomm Hexagon NPU (heuristica por CPU)'
            }
        }

        $wmiPrinters = @(Get-CimInstance -ClassName 'Win32_Printer' -ErrorAction SilentlyContinue)
        foreach ($prn in $wmiPrinters) {
            if ($prn.Name -and $prn.Name -notmatch 'Microsoft Print to PDF|Microsoft XPS Document Writer|OneNote|Fax|Send To OneNote') {
                $hasPhysicalPrinter = $true
                $printerNames.Add("$($prn.Name)")
            }
        }
    } catch {
        Write-Warning "[Hardware-Engine] Error en introspeccion PnP/Perifericos: $($_.Exception.Message)"
    }

    # =========================================================================
    # 5.6 TOPOLOGIA DE RED ACTIVA (NDIS Physical Medium - MSFT_NetAdapter)
    # =========================================================================
    $hasEthernet        = $false
    $hasWiFi            = $false
    $hasConnectedNic    = $false
    $activeNicName      = 'Ninguno'
    $activeNicDesc      = 'Sin conexion'
    $activeConnMedium   = 'None'
    $activeLinkMbps     = 0
    $netAdaptersSummary = [System.Collections.Generic.List[PSCustomObject]]::new()

    try {
        $cimNics = @(Get-CimInstance -Namespace 'root/StandardCimv2' -ClassName 'MSFT_NetAdapter' -Filter 'HardwareInterface = True' -ErrorAction SilentlyContinue)
        foreach ($nic in $cimNics) {
            $nName  = if ($nic.Name) { "$($nic.Name)" } else { 'Adapter' }
            $nDesc  = if ($nic.InterfaceDescription) { "$($nic.InterfaceDescription)" } else { '' }
            $nMed   = if ($null -ne $nic.NdisPhysicalMedium) { [int]$nic.NdisPhysicalMedium } else { 0 }
            $nState = if ($null -ne $nic.MediaConnectState)  { [int]$nic.MediaConnectState }  else { 2 }
            $nSpeed = if ($null -ne $nic.Speed -and $nic.Speed -gt 0) { [int][math]::Round($nic.Speed / 1000000) } else { 0 }
            $isConn = ($nState -eq 1)

            # NdisPhysicalMedium: 14 = 802.3 Ethernet; 1, 9 = Wireless LAN / Native 802.11 Wi-Fi
            $medType = if ($nMed -eq 14 -or $nDesc -match 'Ethernet|GbE|Gigabit|I225|I226|I219|RTL81|Killer E') {
                $hasEthernet = $true
                'Ethernet'
            } elseif ($nMed -in @(1, 9) -or $nDesc -match 'Wi-Fi|Wireless|802\.11|WLAN|RZ6|AX2|BE2') {
                $hasWiFi = $true
                'Wi-Fi'
            } elseif ($nMed -in @(8, 18, 19) -or $nDesc -match 'WWAN|LTE|5G') {
                'Cellular'
            } else {
                'Other'
            }

            if ($isConn) {
                $hasConnectedNic = $true
                # Priorizar Ethernet conectado sobre Wi-Fi si ambos estan activos
                if ($activeConnMedium -ne 'Ethernet' -or $medType -eq 'Ethernet') {
                    $activeNicName    = $nName
                    $activeNicDesc    = $nDesc
                    $activeConnMedium = $medType
                    $activeLinkMbps   = $nSpeed
                }
            }

            $netAdaptersSummary.Add([PSCustomObject]@{
                Name          = $nName
                Description   = $nDesc
                Medium        = $medType
                IsConnected   = $isConn
                LinkSpeedMbps = $nSpeed
                IsUsbAdapter  = ($nic.PnPDeviceID -match '^USB\\')
            })
        }
    } catch {
        Write-Warning "[Hardware-Engine] Error en introspeccion NDIS de red: $($_.Exception.Message)"
    }

    # =========================================================================
    $isIsoOptimized = $false
    try {
        $cloudPol  = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent" -Name "DisableWindowsConsumerFeatures" -ErrorAction SilentlyContinue
        $tpmBypass = Get-ItemProperty -Path "HKLM:\SYSTEM\Setup\LabConfig" -Name "BypassTPMCheck" -ErrorAction SilentlyContinue
        if (($cloudPol -and $cloudPol.DisableWindowsConsumerFeatures -eq 1) -or ($tpmBypass -and $tpmBypass.BypassTPMCheck -eq 1)) {
            $isIsoOptimized = $true
        }
    } catch {
        Write-Warning "[Hardware-Engine] Error comprobando claves de optimización ISO: $($_.Exception.Message)"
    }

    $profileId   = ''
    $profileName = ''

    if ($isLaptop) {
        if     ($isLowRAM -and $isHDD) { $profileId = 'NOTEBOOK_LOWRAM_HDD'; $profileName = 'NOTEBOOK LIMITADA (HDD + <=4GB RAM)' }
        elseif ($isLowRAM)             { $profileId = 'NOTEBOOK_LOWRAM_SSD'; $profileName = 'NOTEBOOK LIMITADA (SSD + <=4GB RAM)' }
        elseif ($isHDD)                { $profileId = 'NOTEBOOK_HDD';        $profileName = 'NOTEBOOK HDD' }
        elseif ($hasDedicatedGpu)      { $profileId = 'NOTEBOOK_GAMING';     $profileName = 'NOTEBOOK GAMING (GPU dedicada)' }
        else                           { $profileId = 'NOTEBOOK';            $profileName = 'NOTEBOOK' }
    } else {
        if     ($isLowRAM -and $isHDD) { $profileId = 'DESKTOP_LOWRAM_HDD'; $profileName = 'PC ESCRITORIO LIMITADA (HDD + <=4GB RAM)' }
        elseif ($isLowRAM)             { $profileId = 'DESKTOP_LOWRAM';     $profileName = 'PC ESCRITORIO CON POCA RAM (<=4GB)' }
        elseif ($isHDD)                { $profileId = 'DESKTOP_HDD';        $profileName = 'PC ESCRITORIO HDD' }
        elseif ($hasDedicatedGpu)      { $profileId = 'DESKTOP_GAMING';     $profileName = 'PC GAMING (GPU dedicada)' }
        else                           { $profileId = 'DESKTOP';            $profileName = 'PC ESCRITORIO' }
    }

    # =========================================================================
    # CLASIFICACION POLIMORFICA DE ARQUITECTURA DE SILICIO (PLAN-0150)
    # =========================================================================
    $archFamily = 'Generic_x86_Fallback'
    $archDisplayName = 'Generica x86/x64 Fallback'

    if ($isHybridCPU) {
        $archFamily = 'Intel_Hybrid_Heterogeneous'
        $archDisplayName = 'Intel Hibrido (P-Cores + E-Cores / Thread Director)'
    } elseif ($isDualCcdX3D) {
        $archFamily = 'AMD_DualCcd_Asymmetric_X3D'
        $archDisplayName = 'AMD Dual-CCD Asimetrico 3D V-Cache (96MB L3)'
    } elseif ($cpuVendor -eq 'AMD' -and -not $hasDedicatedGpu -and ($hasIntegratedGpu -or $hasRdna3Igpu -or $cpuName -match 'Ryzen.*[0-9]{4}G|Athlon.*[0-9]{3}G')) {
        $archFamily = 'AMD_Monolithic_APU_UMA'
        $archDisplayName = 'AMD APU Monolitica (Memoria Compartida UMA)'
    } elseif ($cpuVendor -eq 'AMD' -and ($isRyzen5kPlus -or $cpuName -match 'Ryzen [3579] [3-9][0-9]{3}' -or $cpuName -match 'Ryzen 7 (5800X3D|7800X3D|9800X3D)' -or ($hasDedicatedGpu -and $cpuName -match 'Ryzen.*[0-9]{4}G|Athlon.*[0-9]{3}G'))) {
        $archFamily = 'AMD_Zen_Modern_Symmetric'
        $archDisplayName = if ($hasDedicatedGpu -and ($cpuName -match 'Ryzen.*[0-9]{4}G|Athlon.*[0-9]{3}G')) {
            'AMD Zen Moderno Simetrico (dGPU Activa / CPPC2)'
        } else {
            'AMD Zen 3/4/5 Simetrico Monolitico (CPPC2 Preferred Cores)'
        }
    } elseif ($cpuVendor -eq 'AMD' -and ($cpuName -match 'Ryzen [357] [12][0-9]{3}' -or $cpuName -match 'Threadripper [12][0-9]{3}')) {
        $archFamily = 'AMD_MultiCcx_Early_Legacy'
        $archDisplayName = 'AMD Zen 1 / Zen+ Temprano (Multi-CCX con Latencia Inter-Die)'
    } elseif ($cpuVendor -eq 'Intel' -and ($cpuName -match 'i[3579]-[2-5][0-9]{3}' -or $cpuName -match 'Core 2|Pentium [G|E]|Celeron [G|E]|Core.*[1-5]th Gen')) {
        $archFamily = 'Intel_Legacy_PreHwp'
        $archDisplayName = 'Intel Legacy Pre-HWP (Haswell/Ivy/Sandy Bridge sin Speed Shift)'
    } elseif ($cpuVendor -eq 'Intel' -and ($isLegacyIntel -or ($isIntel12thPlus -and -not $isHybridCPU -and -not $isEcoreOnly))) {
        $archFamily = 'Intel_Modern_Symmetric'
        $archDisplayName = 'Intel Skylake a Raptor Lake P-Core Simetrico (HWP Speed Shift)'
    }

    # =========================================================================
    # CONSTRUCCION DEL OBJETO ESTRUCTURADO FINAL
    # =========================================================================
    $profileObj = [PSCustomObject]@{
        OS = [PSCustomObject]@{
            Caption                      = $osCaption
            EditionID                    = $osEditionId
            DisplayVersion               = $osDispVer
            ReleaseFamily                = $osReleaseFamily
            CurrentBuild                 = $osBuildNum
            UBR                          = $osUbrNum
            FullBuild                    = "$osBuildNum.$osUbrNum"
            IsHomeEdition                = $isHomeEd
            IsProEdition                 = $isProEd
            IsWorkstationEdition         = $isWorkstationEd
            IsEnterpriseOrEducation      = $isEnterpriseOrEd
            Is22H2OrNewer                = $is22H2Plus
            Is23H2OrNewer                = $is23H2Plus
            Is24H2OrNewer                = $is24H2Plus
            Is25H2OrNewer                = $is25H2Plus
            Is26H2OrNewer                = $is26H2Plus
            SupportsGpoEngine            = $supportsGpoEngine
            SupportsTelemetryLevelZero   = $supportsTelZero
            RecommendedMinTelemetryLevel = $minTelemetryLevel
            SupportsUltimatePerformance  = $supportsUltPerf
            SupportsBypassIO             = $is22H2Plus
            SupportsDevDrive             = $is23H2Plus
        }
        Platform = [PSCustomObject]@{
            IsLaptop             = $isLaptop
            IsDesktop            = $isDesktop
            IsServer             = $isServer
            IsVirtualMachine     = $isVM
            VmType               = $vmType
            ChassisTypes         = $chassisTypes
            ChassisDescription   = $chassisDesc
            HasBattery           = $hasBattery
            OnBattery            = $onBattery
            IsPluggedIn          = $isPluggedIn
            BatteryChargePercent = $batChargePct
            BatteryStatusCode    = $batStatusCode
            IsBatteryLow         = $isBatteryLow
            HasModernStandby     = $hasModernStandby
            PlatformSource       = $laptopSrc
            ComputerManufacturer = $compManufacturer
            ComputerModel        = $compModel
            SystemFamily         = $systemFamily
        }
        CPU = [PSCustomObject]@{
            Name                 = $cpuName
            Vendor               = $cpuVendor
            Cores                = $cpuCores
            Threads              = $cpuThreads
            MaxClockMHz          = $cpuMHz
            IsModern             = $isModernCPU
            IsHybrid             = $isHybridCPU
            IsEcoreOnly          = $isEcoreOnly
            IsLegacyIntel        = $isLegacyIntel
            IsIntelXeon          = $isIntelXeon
            IsDualCcdX3D         = $isDualCcdX3D
            IsLowEnd             = $isLowEndCPU
            IsARM64              = ($cpuVendor -eq 'ARM' -or $env:PROCESSOR_ARCHITECTURE -eq 'ARM64')
            ArchitectureFamily   = $archFamily
            ArchitectureDisplay  = $archDisplayName
            IdleTempC            = $cpuTempC
            IdleTempWarn         = $cpuTempWarn
        }
        RAM = [PSCustomObject]@{
            TotalBytes           = $ramBytes
            TotalGiB             = $ramGiB
            TotalGB              = $ramGiB
            IsLowRAM             = $isLowRAM
            ModuleCount          = $moduleCount
            ChannelCount         = $channelCount
            IsSingleChannel      = $isSingleChan
            ChannelMode          = $channelModeStr
            MemoryType           = $memoryTypeStr
            SpeedMHz             = $ramSpeedMHz
        }
        Disk = [PSCustomObject]@{
            BootDiskNumber         = $bootDiskNumber
            BootBusType            = $diskBusType
            BootMediaType          = $diskMediaType
            BootModel              = $bootModel
            IsNVMe                 = $isNVMe
            IsSATA                 = $isSATA
            IsHDD                  = $isHDD
            IsSSD                  = $isSSD
            DiskLabel              = $diskLabel
            IsDirectStorageReady   = $isBypassIOSupported
            DirectStorageStatus    = $directStorageStatus
            PhysicalDisks          = @($physicalDiskList)
            Volumes                = @($volumeList)
            HasAnyHDD              = $hasAnyHdd
            HasPhysicalHDD         = $hasPhysicalHdd
            HasAnySSD              = $hasAnySsd
            HasAnyNVMe             = $hasAnyNvme
            HasReFS                = $hasAnyRefs
            SystemDriveFreeGB      = $sysFreeGB
            SystemDriveFreePercent = $sysFreePct
            IsSystemDriveLowSpace  = ($sysFreeGB -lt 15.0 -or $sysFreePct -lt 10.0)
        }
        GPU = [PSCustomObject]@{
            Devices              = @($gpuDevices)
            PrimaryGpu           = $primaryGpu
            HasDedicatedGpu      = $hasDedicatedGpu
            HasIntegratedGpu     = $hasIntegratedGpu
            HasNvidia            = $hasNvidiaGpu
            HasAmd               = $hasAmdGpu
            HasIntelArc          = $hasIntelArcGpu
            HasVirtualGpu        = $hasVirtualGpu
            HasRdna3Igpu         = $hasRdna3Igpu
            GpuSummary           = $gpuSummary
        }
        NPU = [PSCustomObject]@{
            HasNpu               = $hasNpu
            Vendor               = $npuVendor
            DeviceName           = $npuDeviceName
            Devices              = @($npuDevices)
            IsAiPc               = $hasNpu
        }
        Network = [PSCustomObject]@{
            HasEthernet            = $hasEthernet
            HasWiFi                = $hasWiFi
            HasConnectedAdapter    = $hasConnectedNic
            ActiveAdapterName      = $activeNicName
            ActiveAdapterDesc      = $activeNicDesc
            ActiveConnectionMedium = $activeConnMedium
            ActiveLinkSpeedMbps    = $activeLinkMbps
            IsHighSpeedEthernet    = ($activeConnMedium -eq 'Ethernet' -and $activeLinkMbps -ge 1000)
            IsWirelessActive       = ($activeConnMedium -eq 'Wi-Fi')
            Adapters               = @($netAdaptersSummary)
        }
        Peripherals = [PSCustomObject]@{
            HasBluetooth         = $hasBluetooth
            BluetoothDeviceCount = $btDeviceCount
            HasPhysicalPrinter   = $hasPhysicalPrinter
            PrinterNames         = @($printerNames)
            HasAudioEndpoints    = $hasAudioEndpoints
            HasUsbAudio          = $hasUsbAudio
            HasWebcam            = $hasWebcam
            HasBiometrics        = $hasBiometrics
            HasGamepad           = $hasGamepad
            HasTpm20             = $hasTpm20
        }
        Profile = [PSCustomObject]@{
            Id                   = $profileId
            DisplayName          = $profileName
            IsIsoOptimized       = $isIsoOptimized
        }
    }

    $script:CachedHardwareProfile = $profileObj
    return $profileObj
}

# -----------------------------------------------------------------------------
# FUNCION DE FORMATEO: Format-HardwareSummary
# -----------------------------------------------------------------------------

function Format-HardwareSummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [PSCustomObject]$Profile
    )

    if ($null -eq $Profile) {
        $Profile = Get-SystemHardwareProfile
    }

    $w = 59
    $border = "-" * $w

    Write-Host "  +$border+" -ForegroundColor DarkCyan
    Write-Host "  |           RESUMEN DE HARDWARE DETECTADO                 |" -ForegroundColor Cyan
    Write-Host "  +$border+" -ForegroundColor DarkCyan

    Write-Host ("  | Perfil    : {0,-41} |" -f $Profile.Profile.DisplayName) -ForegroundColor White

    if ($Profile.OS) {
        $osStr = "$($Profile.OS.EditionID) $($Profile.OS.ReleaseFamily) (Build $($Profile.OS.FullBuild))"
        if ($osStr.Length -gt 41) { $osStr = $osStr.Substring(0, 38) + '...' }
        Write-Host ("  | SO Host   : {0,-41} |" -f $osStr) -ForegroundColor Cyan
    }

    # CPU
    $cpuDisplay = $Profile.CPU.Name
    if ($cpuDisplay.Length -gt 41) { $cpuDisplay = $cpuDisplay.Substring(0, 38) + '...' }
    Write-Host ("  | CPU       : {0,-41} |" -f $cpuDisplay) -ForegroundColor Gray
    Write-Host ("  | Nucleos   : {0,-41} |" -f "$($Profile.CPU.Cores)C / $($Profile.CPU.Threads)T @ $($Profile.CPU.MaxClockMHz) MHz") -ForegroundColor Gray

    # RAM
    $ramDesc = "$($Profile.RAM.TotalGiB) GiB $($Profile.RAM.MemoryType)"
    if ($Profile.RAM.SpeedMHz -gt 0) { $ramDesc += " @ $($Profile.RAM.SpeedMHz)MHz" }
    if ($Profile.RAM.IsLowRAM)       { $ramDesc += " [<=4GB]" }
    Write-Host ("  | RAM       : {0,-41} |" -f $ramDesc) -ForegroundColor $(if($Profile.RAM.IsLowRAM){'Yellow'}else{'Gray'})
    Write-Host ("  | RAM Canal : {0,-41} |" -f "$($Profile.RAM.ChannelMode) ($($Profile.RAM.ModuleCount) modulos)") -ForegroundColor $(if($Profile.RAM.IsSingleChannel){'Yellow'}else{'Gray'})

    # Disco
    $diskDisplay = "$($Profile.Disk.DiskLabel) ($($Profile.Disk.BootBusType))"
    if ($Profile.Disk.IsHDD)  { $diskDisplay += " -- I/O lento" }
    if ($Profile.Disk.IsNVMe) { $diskDisplay += " -- Alta velocidad" }
    if ($diskDisplay.Length -gt 41) { $diskDisplay = $diskDisplay.Substring(0, 38) + '...' }
    Write-Host ("  | Disco     : {0,-41} |" -f $diskDisplay) -ForegroundColor $(if($Profile.Disk.IsHDD){'Yellow'}else{'Gray'})

    # GPU
    $gpuDisplay = $Profile.GPU.GpuSummary
    if ($gpuDisplay.Length -gt 41) { $gpuDisplay = $gpuDisplay.Substring(0, 38) + '...' }
    Write-Host ("  | GPU       : {0,-41} |" -f $gpuDisplay) -ForegroundColor Gray

    # CPU Gen
    $cpuGenStr = if ($Profile.CPU.IsModern) {
        'MODERNA (12th+/Ryzen5k+)'
    } elseif ($Profile.CPU.IsLowEnd) {
        'LOW-END / BASICA'
    } else {
        'GENERACION MEDIA'
    }
    Write-Host ("  | CPU Gen   : {0,-41} |" -f $cpuGenStr) -ForegroundColor Gray

    # Temp CPU
    if ($null -ne $Profile.CPU.IdleTempC) {
        $tempLabel = "$($Profile.CPU.IdleTempC) C$(if($Profile.CPU.IdleTempWarn){' -- ALERTA IDLE'})"
        Write-Host ("  | Temp CPU  : {0,-41} |" -f $tempLabel) -ForegroundColor $(if($Profile.CPU.IdleTempWarn){'Red'}else{'Gray'})
    }

    # Tipo / Chasis
    $platSrc = $Profile.Platform.PlatformSource
    if ($platSrc.Length -gt 41) { $platSrc = $platSrc.Substring(0, 38) + '...' }
    Write-Host ("  | Tipo      : {0,-41} |" -f $platSrc) -ForegroundColor Gray

    # Modern Standby
    if ($Profile.Platform.IsLaptop -and $Profile.Platform.HasModernStandby) {
        Write-Host ("  | Power Arch: {0,-41} |" -f "Modern Standby (S0 Low Power Idle)") -ForegroundColor Cyan
    }

    # DirectStorage
    if ($Profile.Disk.IsNVMe) {
        Write-Host ("  | DirectStor: {0,-41} |" -f $Profile.Disk.DirectStorageStatus) -ForegroundColor $(if($Profile.Disk.IsDirectStorageReady){'Green'}else{'Gray'})
    }

    # NPU / AI PC (PLAN-0048)
    if ($Profile.NPU.HasNpu) {
        $npuDisplay = "$($Profile.NPU.Vendor) NPU"
        if ($Profile.NPU.DeviceName -and $Profile.NPU.DeviceName -ne '') {
            $npuShort = if ($Profile.NPU.DeviceName.Length -gt 30) { $Profile.NPU.DeviceName.Substring(0,27) + '...' } else { $Profile.NPU.DeviceName }
            $npuDisplay = "$npuShort"
        }
        Write-Host ("  | NPU (AI)  : {0,-41} |" -f $npuDisplay) -ForegroundColor Cyan
        Write-Host ("  | AI PC     : {0,-41} |" -f "SI - Plataforma AI PC Certificada") -ForegroundColor Green
    }

    # RDNA3 iGPU
    if ($Profile.GPU.HasRdna3Igpu) {
        Write-Host ("  | iGPU Tipo : {0,-41} |" -f "RDNA3/3.5 (HAGS + MSI Mode aplicable)") -ForegroundColor Cyan
    }

    # Red Activa
    if ($Profile.Network) {
        $netStr = "$($Profile.Network.ActiveConnectionMedium) ($($Profile.Network.ActiveAdapterName) @ $($Profile.Network.ActiveLinkSpeedMbps) Mbps)"
        if ($netStr.Length -gt 41) { $netStr = $netStr.Substring(0, 38) + '...' }
        Write-Host ("  | Red Activa: {0,-41} |" -f $netStr) -ForegroundColor Gray
    }

    # Energia (AC / Bateria)
    if ($Profile.Platform -and $Profile.Platform.HasBattery) {
        $pwrStr = if ($Profile.Platform.OnBattery) { "En Bateria DC ($($Profile.Platform.BatteryChargePercent)%)" } else { "Conectado a Red AC ($($Profile.Platform.BatteryChargePercent)%)" }
        Write-Host ("  | Energia   : {0,-41} |" -f $pwrStr) -ForegroundColor $(if($Profile.Platform.OnBattery){'Yellow'}else{'Green'})
    }

    # Base ISO
    if ($Profile.Profile.IsIsoOptimized) {
        Write-Host ("  | Base ISO  : {0,-41} |" -f "Pre-optimizada por OptimizedISO [OK]") -ForegroundColor Green
    }

    Write-Host "  +$border+" -ForegroundColor DarkCyan
    Write-Host ""
}

# -----------------------------------------------------------------------------
# FUNCION DE APLICACION: Enable-GpuMsiMode
# -----------------------------------------------------------------------------

function Enable-GpuMsiMode {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [PSCustomObject]$HardwareProfile
    )

    if ($null -eq $HardwareProfile) {
        $HardwareProfile = Get-SystemHardwareProfile
    }

    $results = [System.Collections.Generic.List[PSCustomObject]]::new()
    $candidateGpus = $HardwareProfile.GPU.Devices | Where-Object { $_.SupportsMSI }

    if (-not $candidateGpus -or $candidateGpus.Count -eq 0) {
        Write-Host "  [12.H] MSI Mode: omitido (no hay GPU PCIe compatible detectada)." -ForegroundColor Gray
        return $results
    }

    Write-Host "  [12.H] Enabling MSI Mode for PCI Express GPU(s)..." -ForegroundColor Gray

    foreach ($g in $candidateGpus) {
        $pnpId = $g.PNPDeviceID
        if (-not $pnpId) {
            Write-Host "    ! PNPDeviceID no disponible para $($g.Name)." -ForegroundColor Yellow
            $results.Add([PSCustomObject]@{ Device = $g.Name; Status = "NO_PNPID"; Changed = $false })
            continue
        }

        $baseRegPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$pnpId\Device Parameters"
        $regPath     = "$baseRegPath\Interrupt Management\MessageSignaledInterruptProperties"

        if (Test-Path $baseRegPath) {
            try {
                $existingMSI = $null
                if (Test-Path $regPath) {
                    $existingMSI = (Get-ItemProperty -Path $regPath -Name 'MSISupported' -ErrorAction SilentlyContinue).MSISupported
                }

                if ($null -ne $existingMSI -and $existingMSI -eq 1) {
                    Write-Host "    - MSI Mode ya estaba habilitado para: $($g.Name) [Vendor: $($g.VendorName)] (sin cambios)." -ForegroundColor Gray
                    $results.Add([PSCustomObject]@{ Device = $g.Name; Status = "ALREADY_ENABLED"; Changed = $false })
                } else {
                    if (-not (Test-Path "$baseRegPath\Interrupt Management")) {
                        New-Item -Path "$baseRegPath\Interrupt Management" -ErrorAction SilentlyContinue | Out-Null
                    }
                    if (-not (Test-Path $regPath)) {
                        New-Item -Path $regPath -Force | Out-Null
                    }
                    New-ItemProperty -Path $regPath -Name 'MSISupported' -Value 1 -PropertyType DWord -Force | Out-Null
                    Write-Host "    - MSI Mode habilitado con exito para: $($g.Name) [Vendor: $($g.VendorName)]" -ForegroundColor Green
                    Write-Host "      PNPDeviceID: $pnpId" -ForegroundColor DarkGray
                    $results.Add([PSCustomObject]@{ Device = $g.Name; Status = "ENABLED"; Changed = $true })
                }
            } catch {
                Write-Host "    ! Error al configurar MSI Mode para $($g.Name): $($_.Exception.Message)" -ForegroundColor Yellow
                $results.Add([PSCustomObject]@{ Device = $g.Name; Status = "ERROR"; Detail = $_.Exception.Message; Changed = $false })
            }
        } else {
            Write-Host "    ! Subclave 'Device Parameters' no encontrada para $($g.Name)." -ForegroundColor Yellow
            $results.Add([PSCustomObject]@{ Device = $g.Name; Status = "NO_DEV_PARAMS"; Changed = $false })
        }
    }

    $appliedCount = @($results | Where-Object { $_.Changed }).Count
    if ($appliedCount -gt 0) {
        Write-Host "    MSI Mode requiere reinicio del sistema para activarse en el driver." -ForegroundColor Green
    }

    return $results
}

# -----------------------------------------------------------------------------
# FUNCION DE VERIFICACION: Test-HagsSupport
# -----------------------------------------------------------------------------

function Test-HagsSupport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [PSCustomObject]$HardwareProfile
    )

    if ($null -eq $HardwareProfile) {
        $HardwareProfile = Get-SystemHardwareProfile
    }

    # 1. Comprobar si el registro ya tiene HwSchMode configurado o expuesto por el driver
    $hwSchKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
    $currentHwSch = (Get-ItemProperty -Path $hwSchKey -Name 'HwSchMode' -ErrorAction SilentlyContinue).HwSchMode
    if ($null -ne $currentHwSch) {
        return $true
    }

    # 2. Comprobar si alguna GPU dedicada soporta HAGS por driver WDDM 2.7+ y arquitectura
    $hagsGpu = $HardwareProfile.GPU.Devices | Where-Object { $_.SupportsHAGS } | Select-Object -First 1
    if ($null -ne $hagsGpu) {
        return $true
    }

    return $false
}

# -----------------------------------------------------------------------------
# FUNCION AUXILIAR CANONICA: Resolve-SystemBinary
# Resuelve binarios nativos del sistema protegiendo contra redireccion WOW64
# (Sysnative vs System32) en entornos de 32 bits ejecutando sobre SO de 64 bits.
# -----------------------------------------------------------------------------

function Resolve-SystemBinary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$BinaryName
    )

    $sysDir = if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
        "$env:SystemRoot\Sysnative"
    } else {
        "$env:SystemRoot\System32"
    }

    $fullPath = Join-Path $sysDir $BinaryName
    if (Test-Path $fullPath) {
        return $fullPath
    }

    $fallbackPath = Join-Path "$env:SystemRoot\System32" $BinaryName
    if (Test-Path $fallbackPath) {
        return $fallbackPath
    }

    return $BinaryName
}

# -----------------------------------------------------------------------------
# FUNCIONES AVANZADAS RUPA 2026: BypassIO, Red NDIS y Memoria Escalonada
# -----------------------------------------------------------------------------

function Test-RomanOSBypassIoState {
    <#
    .SYNOPSIS
        Evalua el estado de BypassIO para DirectStorage 1.2+ en el volumen especificado.
    .PARAMETER VolumePath
        Ruta o letra de unidad a evaluar (ej: "C:\"). Por defecto usa SystemDrive.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [string]$VolumePath,

        [Parameter(Mandatory = $false)]
        [string]$MockOutput = ""
    )

    if (-not $VolumePath) {
        $VolumePath = if ($env:SystemDrive) { "$($env:SystemDrive)\" } else { "C:\" }
    }

    $res = [PSCustomObject]@{
        VolumePath           = $VolumePath
        IsSupported          = $false
        StatusReason         = "No evaluado"
        BlockingMinifilters  = @()
        BitLockerCompatible  = $true
        RawOutput            = ""
    }

    if ($MockOutput) {
        $combined = $MockOutput.Trim()
        $res.RawOutput = $combined
        if ($combined -match 'BypassIo is (?:supported|enabled)|est[aá] (?:admitido|habilitado)') {
            $res.IsSupported = $true
            $res.StatusReason = "BypassIO Soportado y Activo"
        } else {
            if ($combined -match '(?:Reason|Motivo|Causa):\s*(.+)') {
                $res.StatusReason = $matches[1].Trim()
            } else {
                $res.StatusReason = "BypassIO no habilitado en el volumen"
            }

            $lines = $combined -split "`r?`n"
            $filtersFound = [System.Collections.Generic.List[string]]::new()
            foreach ($line in $lines) {
                if ($line -match '(?:Driver|Controlador):\s*([a-zA-Z0-9_\-\.]+)') {
                    $filtersFound.Add($matches[1].Trim())
                }
            }
            $res.BlockingMinifilters = @($filtersFound)
        }
        return $res
    }

    $fsutilPath = Resolve-SystemBinary -BinaryName "fsutil.exe"
    if (Test-Path $fsutilPath) {
        try {
            $pinfo = New-Object System.Diagnostics.ProcessStartInfo
            $pinfo.FileName = $fsutilPath
            $pinfo.Arguments = "bypassIo state /v `"$VolumePath`""
            $pinfo.RedirectStandardOutput = $true
            $pinfo.RedirectStandardError = $true
            $pinfo.UseShellExecute = $false
            $pinfo.CreateNoWindow = $true

            $proc = [System.Diagnostics.Process]::Start($pinfo)
            $stdout = $proc.StandardOutput.ReadToEnd()
            $stderr = $proc.StandardError.ReadToEnd()
            $proc.WaitForExit(5000) | Out-Null

            $combined = ($stdout + "`n" + $stderr).Trim()
            $res.RawOutput = $combined

            if ($combined -match 'BypassIo is (?:supported|enabled)|est[aá] (?:admitido|habilitado)') {
                $res.IsSupported = $true
                $res.StatusReason = "BypassIO Soportado y Activo"
            } elseif ($combined -match 'Acceso denegado' -or $combined -match 'Access is denied' -or $proc.ExitCode -eq 5) {
                $res.StatusReason = "Requiere elevacion de Administrador para consultar fsutil"
            } else {
                if ($combined -match '(?:Reason|Motivo|Causa):\s*(.+)') {
                    $res.StatusReason = $matches[1].Trim()
                } else {
                    $res.StatusReason = "BypassIO no habilitado en el volumen"
                }

                $lines = $combined -split "`r?`n"
                $filtersFound = [System.Collections.Generic.List[string]]::new()
                foreach ($line in $lines) {
                    if ($line -match 'Driver:\s*([a-zA-Z0-9_\-\.]+)') {
                        $filtersFound.Add($matches[1].Trim())
                    }
                }
                $res.BlockingMinifilters = @($filtersFound)
            }
        } catch {
            Write-Warning "[Hardware-Engine] Error ejecutando fsutil bypassIo: $($_.Exception.Message)"
            $res.StatusReason = "Excepcion al invocar fsutil: $($_.Exception.Message)"
        }
    } else {
        $res.StatusReason = "fsutil.exe no encontrado en el sistema"
    }

    return $res
}

function Get-RomanOSBypassIOStatus {
    <#
    .SYNOPSIS
        Audita el estado integral de BypassIO y DirectStorage en todos los volúmenes del sistema
        o en un volumen específico, correlacionando minifiltros cargados mediante fltmc (PLAN-0123).
    .PARAMETER TargetDrive
        Letra o ruta de volumen opcional (ej: "C:\"). Si se omite, audita todos los volúmenes fijos.
    .PARAMETER MockState
        Hashtable o colección de objetos mock para pruebas unitarias sin privilegios de elevación.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [Alias('DriveLetter', 'Drive')]
        [string]$TargetDrive,

        [Parameter(Mandatory = $false)]
        [hashtable]$MockState
    )

    if ($MockState) {
        return [PSCustomObject]@{
            Volumes             = @($MockState.Volumes)
            TotalVolumes        = if ($MockState.Volumes) { @($MockState.Volumes).Count } else { 1 }
            SupportedVolumes    = if ($null -ne $MockState.SupportedVolumes) { $MockState.SupportedVolumes } else { 1 }
            HasVetoedFilters    = if ($null -ne $MockState.HasVetoedFilters) { $MockState.HasVetoedFilters } else { $false }
            VetoedMinifilters   = if ($MockState.VetoedMinifilters) { @($MockState.VetoedMinifilters) } else { @() }
            LoadedMinifilters   = if ($MockState.LoadedMinifilters) { @($MockState.LoadedMinifilters) } else { @() }
            DirectStorageStatus = if ($MockState.DirectStorageStatus) { $MockState.DirectStorageStatus } else { "Activo (Ruta Rapida DirectStorage)" }
        }
    }

    # Enumerar minifiltros cargados en el sistema mediante fltmc
    $loadedFilters = [System.Collections.Generic.List[string]]::new()
    $fltmcPath = Resolve-SystemBinary -BinaryName "fltmc.exe"
    if (Test-Path $fltmcPath) {
        try {
            $pinfo = New-Object System.Diagnostics.ProcessStartInfo
            $pinfo.FileName = $fltmcPath
            $pinfo.Arguments = "filters"
            $pinfo.RedirectStandardOutput = $true
            $pinfo.RedirectStandardError = $true
            $pinfo.UseShellExecute = $false
            $pinfo.CreateNoWindow = $true
            $proc = [System.Diagnostics.Process]::Start($pinfo)
            $fltOut = $proc.StandardOutput.ReadToEnd()
            $proc.WaitForExit(3000) | Out-Null
            $lines = $fltOut -split "`r?`n"
            foreach ($line in $lines) {
                if ($line -match '^\s*([a-zA-Z0-9_\-\.]+)\s+\d+\s+') {
                    $filterName = $matches[1].Trim()
                    if ($filterName -and -not ($loadedFilters.Contains($filterName))) {
                        $loadedFilters.Add($filterName)
                    }
                }
            }
        } catch {
            Write-Warning "[Hardware-Engine] No se pudo enumerar minifiltros fltmc: $($_.Exception.Message)"
        }
    }

    # Determinar volúmenes objetivo
    $volList = [System.Collections.Generic.List[string]]::new()
    if ($TargetDrive) {
        $normalizedDrive = if (-not $TargetDrive.EndsWith("\")) { "$TargetDrive\" } else { $TargetDrive }
        $volList.Add($normalizedDrive)
    } else {
        try {
            $drives = Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DriveType -eq 3 }
            if ($drives) {
                foreach ($d in $drives) {
                    $volList.Add("$($d.DeviceID)\")
                }
            }
        } catch {
            Write-Warning "[Hardware-Engine] Error obteniendo discos lógicos: $($_.Exception.Message)"
        }
        if ($volList.Count -eq 0) {
            $defaultDrive = if ($env:SystemDrive) { "$($env:SystemDrive)\" } else { "C:\" }
            $volList.Add($defaultDrive)
        }
    }

    $volResults = [System.Collections.Generic.List[PSCustomObject]]::new()
    $vetoedFilters = [System.Collections.Generic.List[string]]::new()
    $supportedCount = 0

    foreach ($vol in $volList) {
        $bio = Test-RomanOSBypassIoState -VolumePath $vol
        if ($bio.IsSupported) {
            $supportedCount++
        }
        if ($bio.BlockingMinifilters -and $bio.BlockingMinifilters.Count -gt 0) {
            foreach ($bf in $bio.BlockingMinifilters) {
                if (-not ($vetoedFilters.Contains($bf))) {
                    $vetoedFilters.Add($bf)
                }
            }
        }
        $volResults.Add($bio)
    }

    $dsStatus = if ($supportedCount -gt 0 -and $vetoedFilters.Count -eq 0) {
        "Activo (Ruta Rapida DirectStorage)"
    } elseif ($vetoedFilters.Count -gt 0) {
        "Veto Minifilter ($($vetoedFilters -join ', '))"
    } else {
        "No Habilitado / Reintentar"
    }

    return [PSCustomObject]@{
        Volumes             = @($volResults)
        TotalVolumes        = $volResults.Count
        SupportedVolumes    = $supportedCount
        HasVetoedFilters    = ($vetoedFilters.Count -gt 0)
        VetoedMinifilters   = @($vetoedFilters)
        LoadedMinifilters   = @($loadedFilters)
        DirectStorageStatus = $dsStatus
    }
}

function Get-RomanOSNetworkOffloadCaps {
    <#
    .SYNOPSIS
        Audita las capacidades de descarga por hardware (UDP RSC/URO, RSS, Checksums) de los adaptadores de red.
    #>
    [CmdletBinding()]
    param()

    $results = [System.Collections.Generic.List[PSCustomObject]]::new()

    try {
        $adapters = Get-NetAdapter -ErrorAction Stop | Where-Object { $_.HardwareInterface -eq $true -and $_.Status -ne 'Disabled' }
        foreach ($nic in $adapters) {
            $nicName = $nic.Name
            $desc = $nic.InterfaceDescription
            
            $hasUdpRsc = $false
            $udpRscVal = "N/A"
            $hasRsc = $false
            $hasRss = $false
            $rssQueues = 0
            $intMod = "N/A"
            $flowCtrl = "N/A"

            try {
                $advProps = Get-NetAdapterAdvancedProperty -Name $nicName -ErrorAction SilentlyContinue
                if ($advProps) {
                    foreach ($prop in $advProps) {
                        if ($prop.RegistryKeyword -eq "*UdpRsc") {
                            $hasUdpRsc = $true
                            $udpRscVal = if ($prop.RegistryValue -contains "1") { "Enabled" } else { "Disabled" }
                        }
                        if ($prop.RegistryKeyword -match '\*Rsc') {
                            $hasRsc = $true
                        }
                        if ($prop.RegistryKeyword -eq "*InterruptModeration") {
                            $intMod = if ($prop.RegistryValue -contains "0") { "Disabled" } else { "Enabled" }
                        }
                        if ($prop.RegistryKeyword -eq "*FlowControl") {
                            $flowCtrl = if ($prop.RegistryValue -contains "0") { "Disabled" } else { "Enabled" }
                        }
                    }
                }
            } catch {
                Write-Warning "[Hardware-Engine] No se pudieron leer propiedades avanzadas de '$nicName': $($_.Exception.Message)"
            }

            try {
                $rss = Get-NetAdapterRss -Name $nicName -ErrorAction SilentlyContinue
                if ($rss) {
                    $hasRss = ($rss.Enabled -eq $true)
                    $rssQueues = $rss.NumberOfReceiveQueues
                }
            } catch {
                Write-Warning "[Hardware-Engine] No se pudo leer RSS de '$nicName': $($_.Exception.Message)"
            }

            $results.Add([PSCustomObject]@{
                Name                = $nicName
                InterfaceDesc       = $desc
                Status              = $nic.Status
                LinkSpeed           = $nic.LinkSpeed
                SupportsUdpRsc      = $hasUdpRsc
                UdpRscState         = $udpRscVal
                SupportsRsc         = $hasRsc
                SupportsRss         = $hasRss
                RssQueues           = $rssQueues
                InterruptModeration = $intMod
                FlowControl         = $flowCtrl
            })
        }
    } catch {
        Write-Warning "[Hardware-Engine] Error obteniendo adaptadores de red: $($_.Exception.Message)"
    }

    return ,$results.ToArray()
}

function Get-RomanOSMemoryTier {
    <#
    .SYNOPSIS
        Clasifica la memoria RAM fisica en tiers (Low, Balanced, Enthusiast) y prescribe ajustes optimos.
    #>
    [CmdletBinding()]
    param(
        [double]$RamGiB = 0
    )

    if ($RamGiB -le 0) {
        try {
            $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
            $RamGiB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
        } catch {
            Write-Warning "[Hardware-Engine] Error leyendo Win32_ComputerSystem: $($_.Exception.Message)"
            $RamGiB = 16.0
        }
    }

    $tier = if ($RamGiB -lt 8.0) {
        "Low"
    } elseif ($RamGiB -le 16.0) {
        "Balanced"
    } else {
        "Enthusiast"
    }

    $recommended = [PSCustomObject]@{
        Tier                   = $tier
        TotalGiB               = $RamGiB
        DisablePagingExecutive = if ($tier -eq "Low") { 0 } else { 1 }
        LargeSystemCache       = 0
        MemoryCompression      = if ($tier -eq "Enthusiast") { $false } else { $true }
        PageCombining          = if ($tier -eq "Low") { $true } else { $false }
        Rationale              = if ($tier -eq "Low") {
            "RAM reducida (<8GB): compresion y combinacion activas para prevenir fallos duros de pagina (OOM)"
        } elseif ($tier -eq "Balanced") {
            "RAM equilibrada (8-16GB): kernel bloqueado en RAM fisica sin paginado para eliminar micro-stutters"
        } else {
            "RAM abundante (>16GB): compresion desactivada para reducir DPC jitter; LargeSystemCache=0 para proteger memoria de trabajo y VRAM en APU/UMA"
        }
    }

    return $recommended
}

function Get-RomanOSSchedulerRecommendation {
    <#
    .SYNOPSIS
        Evalua la topologia de la CPU para prescribir la directiva adecuada de Win32PrioritySeparation.
    .DESCRIPTION
        En arquitecturas heterogeneas (Intel Hybrid P/E Cores) y AMD con 3D V-Cache Asimetrico (Dual-CCD),
        alterar Win32PrioritySeparation perturba el balance de Intel Thread Director y AMD PPM Provisioning.
        En CPUs simetricas tradicionales, un valor de 38 (0x26: quantum corto, variable, 3:1 boost)
        mejora la respuesta de la aplicacion en primer plano.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [PSCustomObject]$HardwareInfo = $null
    )

    if ($null -eq $HardwareInfo) {
        $HardwareInfo = Get-SystemHardwareProfile
    }

    $isHybrid = $false
    $isDualCcdX3D = $false

    if ($HardwareInfo.CPU) {
        $isHybrid = [bool]$HardwareInfo.CPU.IsHybrid
        $isDualCcdX3D = [bool]$HardwareInfo.CPU.IsDualCcdX3D
    }

    if ($isHybrid -or $isDualCcdX3D) {
        return [PSCustomObject]@{
            ShouldModifyPrioritySeparation = $false
            RecommendedValue              = 2
            TopologyType                  = if ($isHybrid) { "Intel_Hybrid_PE" } else { "AMD_DualCCD_X3D" }
            Rationale                     = "Arquitectura asimetrica detectada. Mantener Win32PrioritySeparation por defecto de Windows para no interferir con Thread Director / AMD CPPC."
        }
    } else {
        return [PSCustomObject]@{
            ShouldModifyPrioritySeparation = $true
            RecommendedValue              = 38
            TopologyType                  = "Symmetric_CPU"
            Rationale                     = "CPU simetrica detectada. Aplicar Win32PrioritySeparation=38 para maximizar respuesta del proceso en primer plano."
        }
    }
}

# -----------------------------------------------------------------------------
# FUNCION POLIMORFICA: Get-RomanOSCpuArchitecturePolicy (PLAN-0150)
# -----------------------------------------------------------------------------
function Get-RomanOSCpuArchitecturePolicy {
    <#
    .SYNOPSIS
        Retorna la matriz estricta de directivas de optimización de kernel para la
        arquitectura de silicio detectada (PLAN-0150).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [PSCustomObject]$HardwareInfo = $null
    )

    if ($null -eq $HardwareInfo) {
        $HardwareInfo = Get-SystemHardwareProfile
    }

    $arch = if ($HardwareInfo.CPU -and $HardwareInfo.CPU.ArchitectureFamily) {
        $HardwareInfo.CPU.ArchitectureFamily
    } else {
        'Generic_x86_Fallback'
    }

    switch ($arch) {
        'Intel_Hybrid_Heterogeneous' {
            return [PSCustomObject]@{
                ArchitectureFamily          = 'Intel_Hybrid_Heterogeneous'
                DisplayName                 = 'Intel Hibrido (P-Cores + E-Cores / Thread Director)'
                ProcThrottleMinPercent      = 5
                ProcThrottleMaxPercent      = 100
                EnergyPerformancePreference = 33
                CoreParkingPolicy           = 'ThreadDirectorManaged'
                LargeSystemCache            = 0
                Win32PrioritySeparation     = 2
                PowerThrottlingMode         = 'SelectiveBackground'
                AffinityDpcStrategy         = 'SpreadAcrossCPUs'
                Rationale                   = 'Arquitectura hibrida heterogenea. Se preserva el balanceador Intel Thread Director y se evita Win32PrioritySeparation estatico para no degradar la cola de subprocesos P/E.'
            }
        }
        'AMD_DualCcd_Asymmetric_X3D' {
            return [PSCustomObject]@{
                ArchitectureFamily          = 'AMD_DualCcd_Asymmetric_X3D'
                DisplayName                 = 'AMD Dual-CCD Asimetrico 3D V-Cache (96MB L3)'
                ProcThrottleMinPercent      = 5
                ProcThrottleMaxPercent      = 100
                EnergyPerformancePreference = 0
                CoreParkingPolicy           = 'AsymmetricX3D_50Percent'
                LargeSystemCache            = 0
                Win32PrioritySeparation     = 2
                PowerThrottlingMode         = 'DisabledGlobal'
                AffinityDpcStrategy         = 'SpreadAcrossCPUs'
                Rationale                   = 'Procesador con 3D V-Cache en un solo CCD. Se prohibe el Core Unparking al 100% para forzar a los juegos a ejecutarse en la cache 3D del CCD0 mediante el driver AMD PPM.'
            }
        }
        'AMD_Monolithic_APU_UMA' {
            return [PSCustomObject]@{
                ArchitectureFamily          = 'AMD_Monolithic_APU_UMA'
                DisplayName                 = 'AMD APU Monolitica (Memoria Compartida UMA)'
                ProcThrottleMinPercent      = 5
                ProcThrottleMaxPercent      = 100
                EnergyPerformancePreference = 33
                CoreParkingPolicy           = 'UnparkAll'
                LargeSystemCache            = 0
                Win32PrioritySeparation     = 38
                PowerThrottlingMode         = 'DisabledGlobal'
                AffinityDpcStrategy         = 'SpreadAcrossCPUs'
                Rationale                   = 'APU con GPU integrada compartiendo bus DDR4/DDR5 y paquete termico TDP de 65W. EPP = 33 balancea la frecuencia de CPU para liberar margen electrico a la iGPU Radeon sin saturar ventiladores. LargeSystemCache = 0 obligatorio para proteger VRAM UMA.'
            }
        }
        'AMD_Zen_Modern_Symmetric' {
            $isApuWithDgpu = ($HardwareInfo.GPU -and $HardwareInfo.GPU.HasDedicatedGpu -and ($HardwareInfo.CPU.Name -match 'Ryzen.*[0-9]{4}G|Athlon.*[0-9]{3}G'))
            return [PSCustomObject]@{
                ArchitectureFamily          = 'AMD_Zen_Modern_Symmetric'
                DisplayName                 = if ($isApuWithDgpu) {
                    'AMD Zen Moderno Simetrico (dGPU Activa / CPPC2)'
                } else {
                    'AMD Zen 3/4/5 Simetrico Monolitico (CPPC2 Preferred Cores)'
                }
                ProcThrottleMinPercent      = 5
                ProcThrottleMaxPercent      = 100
                EnergyPerformancePreference = 0
                CoreParkingPolicy           = 'UnparkAll'
                LargeSystemCache            = 0
                Win32PrioritySeparation     = 38
                PowerThrottlingMode         = 'DisabledGlobal'
                AffinityDpcStrategy         = 'SpreadAcrossCPUs'
                Rationale                   = if ($isApuWithDgpu) {
                    'APU con GPU dedicada PCIe activa (iGPU en reposo). Presupuesto electrico TDP liberado al 100% para computo Zen. EPP = 0 para maxima respuesta Precision Boost 2 y Win32PrioritySeparation = 38.'
                } else {
                    'Nucleos simetricos en un unico CCX. PROCTHROTTLEMIN al 5% para permitir sueno profundo C6 y liberar margen termico para el boost mononucleo Precision Boost 2.'
                }
            }
        }
        'AMD_MultiCcx_Early_Legacy' {
            return [PSCustomObject]@{
                ArchitectureFamily          = 'AMD_MultiCcx_Early_Legacy'
                DisplayName                 = 'AMD Zen 1 / Zen+ Temprano (Multi-CCX con Latencia Inter-Die)'
                ProcThrottleMinPercent      = 5
                ProcThrottleMaxPercent      = 100
                EnergyPerformancePreference = 0
                CoreParkingPolicy           = 'UnparkAll'
                LargeSystemCache            = 0
                Win32PrioritySeparation     = 38
                PowerThrottlingMode         = 'DisabledGlobal'
                AffinityDpcStrategy         = 'SingleCcxContainment'
                Rationale                   = 'Silicio dividido en multiples complejos CCX con latencia de 140ns en Infinity Fabric. Se prioriza contencion de afinidad a un solo CCX para procesos criticos.'
            }
        }
        'Intel_Modern_Symmetric' {
            return [PSCustomObject]@{
                ArchitectureFamily          = 'Intel_Modern_Symmetric'
                DisplayName                 = 'Intel Skylake a Raptor Lake P-Core Simetrico (HWP Speed Shift)'
                ProcThrottleMinPercent      = 5
                ProcThrottleMaxPercent      = 100
                EnergyPerformancePreference = 0
                CoreParkingPolicy           = 'UnparkAll'
                LargeSystemCache            = 0
                Win32PrioritySeparation     = 38
                PowerThrottlingMode         = 'DisabledGlobal'
                AffinityDpcStrategy         = 'SpreadAcrossCPUs'
                Rationale                   = 'Silicio Intel simetrico con Hardware P-States (Speed Shift HWP) sin nucleos E asimetricos. EPP = 0, PROCTHROTTLEMIN = 5% y Win32PrioritySeparation = 38 para maxima respuesta en primer plano.'
            }
        }
        'Intel_Legacy_PreHwp' {
            return [PSCustomObject]@{
                ArchitectureFamily          = 'Intel_Legacy_PreHwp'
                DisplayName                 = 'Intel Legacy Pre-HWP (Haswell/Ivy/Sandy Bridge sin Speed Shift)'
                ProcThrottleMinPercent      = 100
                ProcThrottleMaxPercent      = 100
                EnergyPerformancePreference = 0
                CoreParkingPolicy           = 'UnparkAll'
                LargeSystemCache            = 0
                Win32PrioritySeparation     = 38
                PowerThrottlingMode         = 'DisabledGlobal'
                AffinityDpcStrategy         = 'SpreadAcrossCPUs'
                Rationale                   = 'Arquitectura Ring Bus monolitica sin Speed Shift por hardware. PROCTHROTTLEMIN al 100% para evitar la latencia de 30ms en saltos de frecuencia gobernados por software ACPI.'
            }
        }
        default {
            return [PSCustomObject]@{
                ArchitectureFamily          = 'Generic_x86_Fallback'
                DisplayName                 = 'Generica x86/x64 Fallback'
                ProcThrottleMinPercent      = 5
                ProcThrottleMaxPercent      = 100
                EnergyPerformancePreference = 33
                CoreParkingPolicy           = 'UnparkAll'
                LargeSystemCache            = 0
                Win32PrioritySeparation     = 2
                PowerThrottlingMode         = 'SelectiveBackground'
                AffinityDpcStrategy         = 'Default'
                Rationale                   = 'Perfil de reserva seguro de Microsoft. Se aplican invariantes universales sin alterar directivas agresivas de afinidad o cuanta.'
            }
        }
    }
}


# =============================================================================
# ALIAS CANONICOS DE COMPATIBILIDAD (SSOT)
# =============================================================================
Set-Alias -Name Get-RomanOSHardwareProfile -Value Get-SystemHardwareProfile -ErrorAction SilentlyContinue
Set-Alias -Name Get-RomanOSHardwareInfo    -Value Get-SystemHardwareProfile -ErrorAction SilentlyContinue

# -----------------------------------------------------------------------------
# CANONICAL HOST TELEMETRY SSOT (Rule 21 - Merged from Get-HostTelemetry.ps1)
# -----------------------------------------------------------------------------
function Get-RomanOSHostTelemetry {
    [CmdletBinding()]
    param(
        [switch]$AsJson,
        [switch]$Quiet
    )

    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop

    $cvPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $cv = Get-ItemProperty -Path $cvPath -ErrorAction Stop

    $bootTime = $os.LastBootUpTime
    $uptime = (Get-Date) - $bootTime
    $totalRAM_GB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
    $freeRAM_GB  = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    $usedRAM_GB  = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 2)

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

    $isHomeEdition           = ($edId -match '^Core')
    $isProEdition            = ($edId -match '^Professional$' -or $edId -match '^ProfessionalN$')
    $isWorkstationEdition    = ($edId -match 'Workstation')
    $isEnterpriseOrEducation = ($edId -match 'Enterprise|Education|IoT|Server')

    $is22H2OrNewer = ($buildNum -ge 22621)
    $is23H2OrNewer = ($buildNum -ge 22631)
    $is24H2OrNewer = ($buildNum -ge 26100)
    $is25H2OrNewer = ($buildNum -ge 26200)
    $is26H2OrNewer = ($buildNum -ge 26300)

    $supportsGpoEngine            = (-not $isHomeEdition)
    $supportsTelemetryLevelZero   = $isEnterpriseOrEducation
    $recommendedMinTelemetryLevel = if ($isEnterpriseOrEducation) { 0 } else { 1 }
    $supportsUltimatePerformance  = ($isWorkstationEdition -or $isEnterpriseOrEducation)
    $supportsBypassIO             = $is22H2OrNewer
    $supportsDevDrive             = $is23H2OrNewer

    $telemetry = [PSCustomObject]@{
        Caption                        = $os.Caption
        EditionID                      = $edId
        DisplayVersion                 = $dispVer
        ReleaseFamily                  = $releaseFamily
        CurrentBuild                   = $buildNum
        UBR                            = $ubrNum
        FullBuild                      = "$buildNum.$ubrNum"
        Architecture                   = $os.OSArchitecture
        IsHomeEdition                  = $isHomeEdition
        IsProEdition                   = $isProEdition
        IsWorkstationEdition           = $isWorkstationEdition
        IsEnterpriseOrEducation        = $isEnterpriseOrEducation
        Is22H2OrNewer                  = $is22H2OrNewer
        Is23H2OrNewer                  = $is23H2OrNewer
        Is24H2OrNewer                  = $is24H2OrNewer
        Is25H2OrNewer                  = $is25H2OrNewer
        Is26H2OrNewer                  = $is26H2OrNewer
        SupportsGpoEngine              = $supportsGpoEngine
        SupportsTelemetryLevelZero     = $supportsTelemetryLevelZero
        RecommendedMinTelemetryLevel   = $recommendedMinTelemetryLevel
        SupportsUltimatePerformance    = $supportsUltimatePerformance
        SupportsBypassIO               = $supportsBypassIO
        SupportsDevDrive               = $supportsDevDrive
        RegisteredOwner                = $cv.RegisteredOwner
        InstallDate                    = $os.InstallDate
        LastBootUpTime                 = $bootTime
        UptimeMinutes                  = [math]::Round($uptime.TotalMinutes, 1)
        TotalVisibleRAM                = $totalRAM_GB
        FreePhysicalRAM                = $freeRAM_GB
        UsedPhysicalRAM                = $usedRAM_GB
        Manufacturer                   = $cs.Manufacturer
        Model                          = $cs.Model
        VerifiedSource                 = "CIM (Win32_OperatingSystem) + Registry ($cvPath)"
        Timestamp                      = Get-Date
    }

    if ($AsJson) {
        return ($telemetry | ConvertTo-Json -Depth 2)
    }

    return $telemetry
}
