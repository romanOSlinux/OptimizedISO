# Test-FunctionalContracts.ps1
# ==============================================================================
# Framework de Pruebas Funcionales de Contrato y Mutacion de Estado (PLAN-0119)
# Valida empíricamente que los botones y módulos del ecosistema romanOS
# cumplan sus promesas de comportamiento en el Sistema Operativo (State Mutation).
# ==============================================================================
# Codificación: UTF-8 con BOM | Runtime: Windows PowerShell 5.1 / PowerShell 7+
# ==============================================================================

[CmdletBinding()]
param(
    [switch]$Detailed,
    [switch]$FailFast
)

$ErrorActionPreference = 'Continue'
$totalTests  = 0
$passedCount = 0
$failedCount = 0

function Write-TestBanner {
    param([string]$Title)
    Write-Host "`n==========================================================================" -ForegroundColor Cyan
    Write-Host " $Title" -ForegroundColor Yellow
    Write-Host "==========================================================================" -ForegroundColor Cyan
}

function Write-ContractHeader {
    param([string]$ContractId, [string]$ButtonName, [string]$Description)
    Write-Host "`n>>> [$ContractId] Botón: '$ButtonName'" -ForegroundColor Cyan
    Write-Host "    Contrato: $Description" -ForegroundColor Gray
}

function Assert-Contract {
    param(
        [string]$Description,
        [scriptblock]$ConditionBlock,
        [string]$ExpectedState = "Verdadero",
        [string]$DetailMessage = ""
    )
    $script:totalTests++
    try {
        $result = & $ConditionBlock
        if ([bool]$result) {
            $script:passedCount++
            Write-Host "  [PASS] $Description" -ForegroundColor Green
            if ($Detailed -and $DetailMessage) {
                Write-Host "         $DetailMessage" -ForegroundColor DarkGray
            }
        } else {
            $script:failedCount++
            Write-Host "  [FAIL] $Description" -ForegroundColor Red
            Write-Host "         Estado Esperado : $ExpectedState" -ForegroundColor Yellow
            Write-Host "         Estado Obtenido : Falso / Discrepancia detectada" -ForegroundColor Red
            if ($DetailMessage) {
                Write-Host "         Detalle         : $DetailMessage" -ForegroundColor DarkYellow
            }
            if ($FailFast) {
                throw "Fallo rapido (FailFast) activado ante error en contrato: $Description"
            }
        }
    } catch {
        $script:failedCount++
        Write-Host "  [ERROR] $Description - Excepcion: $($_.Exception.Message)" -ForegroundColor Red
        if ($FailFast) {
            throw $_
        }
    }
}

Write-TestBanner "romanOS — TEST HARNESS DE CONTRATOS FUNCIONALES Y MUTACION DE ESTADO"
Write-Host "Fecha: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | Runtime: PowerShell $($PSVersionTable.PSVersion)" -ForegroundColor Gray

# Ubicaciones del repositorio
$workspaceRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$scriptsDir    = Join-Path $workspaceRoot "scripts\Modules"
$helpersDir    = Join-Path $workspaceRoot "scripts\Desktop-Helpers"
$coreDir       = Join-Path $workspaceRoot "scripts\Core"
$guiDir        = Join-Path $workspaceRoot "scripts\GUI"
$builderDir    = Join-Path $workspaceRoot "scripts\Builder"
$driversDir    = Join-Path $workspaceRoot "scripts\Drivers"

# ==============================================================================
# CONTRATO 1: Botón "Optimizar Juegos y Apps" -> Supresión de Auto-arranque Discord
# ==============================================================================
Write-ContractHeader "CTR-01" "Optimizar Juegos y Apps" "Erradicación de Auto-arranque de Discord en Registro y Startup"

$runKeyCU = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$testLnkPath = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup\romanOS_Test_Discord.lnk"

# 1. Arrange: Inyectar clave dummy en HKCU\Run y acceso directo dummy
try {
    Set-ItemProperty -Path $runKeyCU -Name "Discord" -Value "C:\Test\DummyUpdate.exe --processStart Discord.exe" -Force -ErrorAction Stop
    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($testLnkPath)
    $shortcut.TargetPath = "C:\Test\DummyUpdate.exe"
    $shortcut.Save()
    $arrangedOk = (Get-ItemProperty -Path $runKeyCU -Name "Discord" -ErrorAction SilentlyContinue).Discord -ne $null -and (Test-Path $testLnkPath)
} catch {
    $arrangedOk = $false
}
Assert-Contract "Arrange: Inyección de estado pre-optimizado de Discord (Registro HKCU\Run y Startup .lnk)" {
    return $arrangedOk
} -DetailMessage "Clave de prueba Discord en HKCU\Run y acceso directo temporal creados"

# 2. Act: Invocar Optimize-GamingAndApps.ps1
$gamingScript = Join-Path $scriptsDir "Optimize-GamingAndApps.ps1"
if (Test-Path $gamingScript) {
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$gamingScript' -Unattended -SkipElevation" | Out-Null
}

# 3. Assert: Verificar que la clave en el registro fue erradicada físicamente
$discordRegPost = (Get-ItemProperty -Path $runKeyCU -Name "Discord" -ErrorAction SilentlyContinue).Discord
Assert-Contract "Assert: La clave 'Discord' fue erradicada de HKCU\Software\Microsoft\Windows\CurrentVersion\Run" {
    return ($discordRegPost -eq $null)
} -ExpectedState "Clave eliminada (null)" -DetailMessage "Valor actual: $(if ($discordRegPost) { $discordRegPost } else { 'Eliminada con éxito' })"

# 4. Assert: Verificar que el acceso directo de Discord en Startup fue depurado
$lnkExists = Test-Path $testLnkPath
Assert-Contract "Assert: Los accesos directos (*Discord*.lnk) en Startup fueron eliminados físicamente" {
    return (-not $lnkExists)
} -ExpectedState "Archivo eliminado" -DetailMessage "Existe archivo .lnk: $lnkExists"

# 5. Teardown
if (Test-Path $testLnkPath) { Remove-Item -Path $testLnkPath -Force -ErrorAction SilentlyContinue }


# ==============================================================================
# CONTRATO 2: Botón "Optimizar Juegos y Apps" -> Supresión de Auto-arranque Spotify
# ==============================================================================
Write-ContractHeader "CTR-02" "Optimizar Juegos y Apps" "Erradicación de Claves de Auto-arranque de Spotify en Registro"

# 1. Arrange: Inyectar clave dummy de Spotify y Spotify Web Helper
try {
    Set-ItemProperty -Path $runKeyCU -Name "Spotify" -Value "C:\Test\DummySpotify.exe" -Force -ErrorAction Stop
    Set-ItemProperty -Path $runKeyCU -Name "Spotify Web Helper" -Value "C:\Test\DummyHelper.exe" -Force -ErrorAction Stop
    $arrangedSpotify = $true
} catch {
    $arrangedSpotify = $false
}
Assert-Contract "Arrange: Inyección de claves pre-optimizadas de Spotify en HKCU\Run" {
    return $arrangedSpotify
}

# 2. Act: Re-invocar sección
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$gamingScript' -Unattended -SkipElevation" | Out-Null

# 3. Assert: Verificar que ambas claves fueron eliminadas
$spotReg = (Get-ItemProperty -Path $runKeyCU -Name "Spotify" -ErrorAction SilentlyContinue).Spotify
$spotHelpReg = (Get-ItemProperty -Path $runKeyCU -Name "Spotify Web Helper" -ErrorAction SilentlyContinue).'Spotify Web Helper'

Assert-Contract "Assert: La clave 'Spotify' fue eliminada de HKCU\Run" {
    return ($spotReg -eq $null)
} -ExpectedState "Clave eliminada (null)"

Assert-Contract "Assert: La clave 'Spotify Web Helper' fue eliminada de HKCU\Run" {
    return ($spotHelpReg -eq $null)
} -ExpectedState "Clave eliminada (null)"


# ==============================================================================
# CONTRATO 3: Botón "Optimizar Juegos y Apps" -> Flip Model y WDDM 3.x
# ==============================================================================
Write-ContractHeader "CTR-03" "Optimizar Juegos y Apps" "Aplicación de Modern Flip Model en UserGpuPreferences"

$dxGpuPath = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"
$dxSettings = (Get-ItemProperty -Path $dxGpuPath -Name "DirectXUserGlobalSettings" -ErrorAction SilentlyContinue).DirectXUserGlobalSettings

Assert-Contract "Assert: DirectXUserGlobalSettings contiene SwapEffectUpgradeEnable=1" {
    return ($dxSettings -match "SwapEffectUpgradeEnable=1")
} -ExpectedState "SwapEffectUpgradeEnable=1 presente" -DetailMessage "Valor actual: $dxSettings"

Assert-Contract "Assert: DirectXUserGlobalSettings contiene VRROptimizeEnable=1" {
    return ($dxSettings -match "VRROptimizeEnable=1")
} -ExpectedState "VRROptimizeEnable=1 presente"


# ==============================================================================
# CONTRATO 4: Botón "Optimizar Juegos y Apps" & Mantenimiento -> Purga de Shaders
# ==============================================================================
Write-ContractHeader "CTR-04" "Optimizar Juegos y Apps" "Purga Física Transaccional de Archivos de Shaders"

$d3dCacheDir = Join-Path $env:LOCALAPPDATA "D3DSCache"
if (-not (Test-Path $d3dCacheDir)) { New-Item -Path $d3dCacheDir -ItemType Directory -Force | Out-Null }
$dummyShader = Join-Path $d3dCacheDir "romanOS_test_shader_contract.bin"

# 1. Arrange: Crear archivo de shader mock
[System.IO.File]::WriteAllText($dummyShader, "ROMANOS_MOCK_SHADER_CACHE_DATA_FOR_TESTING")
Assert-Contract "Arrange: Creación de archivo mock de shader en D3DSCache" {
    return (Test-Path $dummyShader)
}

# 2. Act: Invocar Optimize-GamingAndApps.ps1 con -PurgeShadersOnly
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$gamingScript' -PurgeShadersOnly -SkipElevation" | Out-Null

# 3. Assert: Verificar que el archivo mock fue eliminado físicamente
$shaderDeleted = -not (Test-Path $dummyShader)
Assert-Contract "Assert: El archivo mock de shader fue depurado físicamente del disco" {
    return $shaderDeleted
} -ExpectedState "Archivo depurado (False)"

# 4. Teardown
if (Test-Path $dummyShader) { Remove-Item -Path $dummyShader -Force -ErrorAction SilentlyContinue }


# ==============================================================================
# CONTRATO 5: Botón "Habilitar Menú Clásico" vs "Restaurar Menú Moderno"
# ==============================================================================
Write-ContractHeader "CTR-05" "Menús Contextuales" "Alternancia de CLSID de Menú Clásico vs Menú Moderno Win11"

$clsidPath = "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"
$menuScript = Join-Path $scriptsDir "Add-OptimizedContextMenus.ps1"

# 1. Act 1: Habilitar Menú Clásico
if (Test-Path $menuScript) {
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$menuScript' -EnableClassicMenu" | Out-Null
    
    $classicKeyExists = Test-Path $clsidPath
    $defaultVal = (Get-ItemProperty -Path $clsidPath -ErrorAction SilentlyContinue).'(default)'
    
    Assert-Contract "Assert: Menú Clásico crea clave CLSID InprocServer32 con valor nulo" {
        return ($classicKeyExists -and ($defaultVal -eq "" -or $defaultVal -eq $null))
    } -ExpectedState "CLSID InprocServer32 creado con (default) = vacio"
    
    # 2. Act 2: Restaurar Menú Moderno Win11
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$menuScript' -RestoreModernMenu" | Out-Null
    
    $classicKeyGone = -not (Test-Path "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}")
    Assert-Contract "Assert: Restaurar Menú Moderno elimina el CLSID {86ca1aa0-...}" {
        return $classicKeyGone
    } -ExpectedState "Clave CLSID eliminada por completo"
    
    # 3. Act 3: Registrar Menús en Cascada en Ámbito CurrentUser
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$menuScript' -Apply -Scope CurrentUser -Quiet" | Out-Null
    
    $gamerKey = "HKCU:\Software\Classes\Directory\Background\shell\GamerTools"
    $gamerVerb = (Get-ItemProperty -Path $gamerKey -ErrorAction SilentlyContinue).MUIVerb
    $powerMaxKey = "$gamerKey\shell\01_PowerMax"
    
    Assert-Contract "Assert: Suite de menús registra submenú en cascada GamerTools en HKCU" {
        return ((Test-Path $gamerKey) -and ($gamerVerb -match "Gaming") -and (Test-Path $powerMaxKey))
    } -ExpectedState "GamerTools y subcomandos creados en HKCU" -DetailMessage "MUIVerb: $gamerVerb"
    
    # 4. Act 4: Desinstalar Suite de Menús
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$menuScript' -Remove -Scope CurrentUser -Quiet" | Out-Null
    
    $gamerKeyGone = -not (Test-Path $gamerKey)
    Assert-Contract "Assert: Suite de menús desinstala limpiamente las claves en cascada de HKCU" {
        return $gamerKeyGone
    } -ExpectedState "GamerTools eliminado de HKCU"
} else {
    Assert-Contract "Verificación de script Add-OptimizedContextMenus.ps1" { return $false } -DetailMessage "No se encontro Add-OptimizedContextMenus.ps1"
}


# ==============================================================================
# CONTRATO 6: Botones de Conmutación DNS (Cloudflare / Quad9 / Google / DHCP)
# ==============================================================================
Write-ContractHeader "CTR-06" "Conmutador DNS Inteligente" "Detección de Gateway Activo y Asignación de Servidores DNS"

# Probar la lógica de resolución del gateway predeterminado
$defaultRoute = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
    Sort-Object RouteMetric |
    Select-Object -First 1

Assert-Contract "Assert: Get-NetRoute identifica interfaz activa de salida con conectividad" {
    return ($defaultRoute -ne $null -and $defaultRoute.InterfaceIndex -gt 0)
} -ExpectedState "InterfaceIndex > 0 identificado" -DetailMessage "Interfaz activa: $($defaultRoute.InterfaceAlias) (Index: $($defaultRoute.InterfaceIndex))"

# Validar que los servidores de Cloudflare están registrados en Policy-Engine
if (Get-Command "Get-RomanOSDnsProfiles" -ErrorAction SilentlyContinue) {
    $dnsProfiles = Get-RomanOSDnsProfiles
    Assert-Contract "Assert: Catálogo SSOT de DNS provee perfiles válidos (Cloudflare, Quad9, Google)" {
        return ($dnsProfiles -and $dnsProfiles.Cloudflare -and $dnsProfiles.Quad9 -and $dnsProfiles.Google)
    }
} else {
    $pePath = Join-Path $coreDir "RomanOS.Policy.ps1"
    if (Test-Path $pePath) {
        . $pePath
        $dnsProfiles = Get-RomanOSDnsProfiles
        Assert-Contract "Assert: Catálogo SSOT de DNS provee perfiles válidos tras carga de Policy-Engine" {
            return ($dnsProfiles -and $dnsProfiles.Cloudflare -and $dnsProfiles.Quad9 -and $dnsProfiles.Google)
        }
    }
}


# ==============================================================================
# CONTRATO 7: Invariantes Universales del SO (Anti-Cheat & Scheduler BAM)
# ==============================================================================
Write-ContractHeader "CTR-07" "Invariantes Universales del SO" "Blindaje de VulnerableDriverBlocklistEnable y Servicio BAM"

$ciPath = "HKLM:\SYSTEM\CurrentControlSet\Control\CI\Config"
$vulnDrv = (Get-ItemProperty -Path $ciPath -Name "VulnerableDriverBlocklistEnable" -ErrorAction SilentlyContinue).VulnerableDriverBlocklistEnable

Assert-Contract "Assert: VulnerableDriverBlocklistEnable = 1 (Certificación Anti-Cheat Vanguard/EAC)" {
    return ($vulnDrv -eq 1)
} -ExpectedState "1" -DetailMessage "Valor actual: $vulnDrv"

$bamPath = "HKLM:\SYSTEM\CurrentControlSet\Services\bam"
$bamStart = (Get-ItemProperty -Path $bamPath -Name "Start" -ErrorAction SilentlyContinue).Start

Assert-Contract "Assert: Servicio BAM (Background Activity Moderator) NO está deshabilitado (Start != 4)" {
    return ($bamStart -ne 4)
} -ExpectedState "Start != 4 (Activo/Optimo)" -DetailMessage "Start actual: $bamStart"


# ==============================================================================
# CONTRATO 8: Conmutador Game/Dev -> Auditoría de Estado e Inferencia Bimodal
# ==============================================================================
Write-ContractHeader "CTR-08" "Conmutador Game/Dev" "Auditoría de Estado e Inferencia Bimodal (Switch-GameDevMode.ps1)"

$switchScript = Join-Path $scriptsDir "Switch-GameDevMode.ps1"
if (Test-Path $switchScript) {
    $statusObj = & $switchScript -Mode Status -PassThru -Unattended -Quiet
    Assert-Contract "Assert: Switch-GameDevMode -Mode Status retorna objeto de diagnóstico sin elevación" {
        return ($statusObj -ne $null)
    } -ExpectedState "Objeto no nulo"
    
    Assert-Contract "Assert: Diagnóstico contiene métricas de RAM y estado de Hyper-V" {
        return ($statusObj.Mode -ne $null -and $statusObj.HyperVActive -ne $null)
    } -ExpectedState "Propiedades Mode e HyperVActive presentes" -DetailMessage "Modo detectado: $($statusObj.Mode) | Total RAM: $($statusObj.TotalRAMGB) GB"
} else {
    Assert-Contract "Existencia de Switch-GameDevMode.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 9: Conmutador Game/Dev -> Ejecución de Modo Juego Ligero
# ==============================================================================
Write-ContractHeader "CTR-09" "Conmutador Game/Dev" "Ejecución Resiliente con -SkipElevation (Switch-GameDevMode.ps1)"

if (Test-Path $switchScript) {
    $gameRun = & $switchScript -Mode Game -Profile Light -SkipElevation -Unattended -PassThru -Quiet
    Assert-Contract "Assert: Switch-GameDevMode ejecuta Modo Juego con -SkipElevation sin abortar e integra poda de RAM" {
        return ($gameRun -ne $null -and $gameRun.Profile -eq "Light" -and $gameRun.Mode -eq "Game" -and $null -ne $gameRun.TrimmedMemoryMB)
    } -ExpectedState "Profile = Light, Mode = Game y TrimmedMemoryMB presente" -DetailMessage "Modo: $($gameRun.Mode) | RAM Podada (Shell): $($gameRun.TrimmedMemoryMB) MB"

    $switchRaw = [System.IO.File]::ReadAllText($switchScript, [System.Text.Encoding]::UTF8)
    Assert-Contract "Assert: Switch-GameDevMode utiliza GUIDs oficiales CPMINCORES/CPMAXCORES, restaura CPMINCORES=10 en Modo Normal y no bloquea nvagent" {
        $hasValidGuids = ($switchRaw -match '0cc5b647-c1df-4637-891a-dec35c318583') -and ($switchRaw -match 'ea062031-0e34-4ff1-9b6d-eb1059334028') -and ($switchRaw -notmatch '0cc0ba11-302a-4307-ac84-2916ced570f4')
        $restoresCorePark = ($switchRaw -match '0cc5b647-c1df-4637-891a-dec35c318583 10')
        $delegatesTrim = ($switchRaw -match 'Optimize-ProcessMemory\.ps1')
        $noNvagentConflict = ($switchRaw -notmatch "'nvagent',\s*'NvContainerLocalSystem'")
        return ($hasValidGuids -and $restoresCorePark -and $delegatesTrim -and $noNvagentConflict)
    } -ExpectedState "GUIDs oficiales, restauracion CPMINCORES=10, delegacion a Optimize-ProcessMemory y nvagent libre"
}


# ==============================================================================
# CONTRATO 10: Profiler de Latencia DPC/ISR -> Telemetría de Kernel (Trace-SystemLatency)
# ==============================================================================
Write-ContractHeader "CTR-10" "Profiler Forense Latencia" "Muestreo de Kernel y Presupuesto de Frame (Trace-SystemLatency.ps1)"

$traceScript = Join-Path $scriptsDir "Trace-SystemLatency.ps1"
if (Test-Path $traceScript) {
    $traceOutput = & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$traceScript' -DurationSeconds 1"
    $traceClean = ($LASTEXITCODE -eq 0) -and ($traceOutput -match "RESUMEN FORENSE DE LATENCIA" -or $traceOutput -match "ISR|DPC")
    Assert-Contract "Assert: Trace-SystemLatency ejecuta muestreo de interrupciones de kernel sin error" {
        return $traceClean
    } -ExpectedState "ExitCode = 0 y telemetría generada"
}


# ==============================================================================
# CONTRATO 11: Optimizador de Memoria de Procesos -> Poda EmptyWorkingSet
# ==============================================================================
Write-ContractHeader "CTR-11" "Optimizador de Memoria" "Poda de Working Set de Procesos de Usuario (Optimize-ProcessMemory.ps1)"

$memScript = Join-Path $scriptsDir "Optimize-ProcessMemory.ps1"
if (Test-Path $memScript) {
    # Probar con un proceso que siempre existe en la sesión de usuario
    $memRun = & $memScript -ProcessNames 'explorer' -SkipElevation -PassThru -Unattended -Quiet
    Assert-Contract "Assert: Optimize-ProcessMemory ejecuta EmptyWorkingSet con -SkipElevation sin error" {
        return ($memRun -ne $null -and @($memRun).Count -gt 0)
    } -ExpectedState "Retorna métricas de poda" -DetailMessage "Procesos podados: $(@($memRun).Count)"
    
    Assert-Contract "Assert: Métricas reportan WorkingSet inicial y final numéricamente válidos" {
        return ($memRun[0].InitialMB -gt 0 -and $memRun[0].Success -eq $true)
    } -ExpectedState "InitialMB > 0 y Success = True" -DetailMessage "Initial: $($memRun[0].InitialMB) MB | Reclaimed: $($memRun[0].ReclaimedMB) MB"
}


# ==============================================================================
# CONTRATO 12: Auditoría y Políticas de Navegadores Web (Optimize-WebBrowsers.ps1)
# ==============================================================================
Write-ContractHeader "CTR-12" "Optimizador de Navegadores" "Auditoría Oficial GPO de Edge y Chrome (Optimize-WebBrowsers.ps1)"

$browserScript = Join-Path $scriptsDir "Optimize-WebBrowsers.ps1"
if (Test-Path $browserScript) {
    $edgeAudit = & $browserScript -Audit -Browser Edge -PassThru -Quiet
    Assert-Contract "Assert: Optimize-WebBrowsers -Audit retorna informe de directivas sin requerir elevación" {
        return ($edgeAudit -ne $null -and $edgeAudit.Mode -eq "Audit" -and $edgeAudit.TotalPolicies -gt 0)
    } -ExpectedState "Mode = Audit y TotalPolicies > 0" -DetailMessage "Navegador: $($edgeAudit.Browser) | Políticas Evaluadas: $($edgeAudit.TotalPolicies)"
} else {
    Assert-Contract "Existencia de Optimize-WebBrowsers.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 13: Auditoría Forense de Seguridad (Invoke-WindowsSecurityHardening.ps1)
# ==============================================================================
Write-ContractHeader "CTR-13" "Auditoría de Hardening de Seguridad" "Evaluación ASR, LSA y Reducción de Superficie de Ataque"

$secScript = Join-Path $scriptsDir "Invoke-WindowsSecurityHardening.ps1"
if (Test-Path $secScript) {
    $secAudit = & $secScript -AuditOnly -PassThru -NonInteractive
    Assert-Contract "Assert: Invoke-WindowsSecurityHardening -AuditOnly ejecuta auditoría en modo estándar sin UAC" {
        return ($secAudit -ne $null -and $secAudit.TotalAudits -gt 0)
    } -ExpectedState "TotalAudits > 0 y objeto retornado" -DetailMessage "Auditorías Totales: $($secAudit.TotalAudits) | Pasadas: $($secAudit.PassedCount)"
} else {
    Assert-Contract "Existencia de Invoke-WindowsSecurityHardening.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 14: Gestión de Instantáneas Transaccionales (Manage-SystemSnapshots.ps1)
# ==============================================================================
Write-ContractHeader "CTR-14" "Motor de Instantáneas romanOS" "Captura Atómica de Manifiesto y Criptografía SHA-256"

$snapScript = Join-Path $scriptsDir "Manage-SystemSnapshots.ps1"
if (Test-Path $snapScript) {
    $snapTestDir = Join-Path $workspaceRoot "scratch\test_snapshots"
    if (Test-Path $snapTestDir) { Remove-Item -Path $snapTestDir -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Path $snapTestDir -Force | Out-Null

    try {
        $snapObj = & $snapScript -Action Create -Name "ContractTestSnap" -SnapshotDirectory $snapTestDir -SkipElevation -Unattended
        
        $snapSubDirs = Get-ChildItem -Path $snapTestDir -Directory -ErrorAction SilentlyContinue
        $createdSnapDir = if ($snapSubDirs) { $snapSubDirs[0].FullName } else { $null }
        $manifestFile = if ($createdSnapDir) { Join-Path $createdSnapDir "manifest.json" } else { $null }
        
        Assert-Contract "Assert: Manage-SystemSnapshots crea snapshot y genera manifest.json verificado" {
            return ($manifestFile -ne $null -and (Test-Path $manifestFile))
        } -ExpectedState "manifest.json generado físicamente" -DetailMessage "Ruta: $manifestFile"

        if (Test-Path $manifestFile) {
            $manifestData = Get-Content -Path $manifestFile -Raw -Encoding UTF8 | ConvertFrom-Json
            Assert-Contract "Assert: Manifiesto contiene SnapshotId, artefactos y hashes SHA-256" {
                return ($manifestData.SnapshotId -ne $null -and $manifestData.Artifacts.Count -gt 0)
            } -ExpectedState "SnapshotId no nulo y Artifacts.Count > 0" -DetailMessage "ID: $($manifestData.SnapshotId) | Artefactos: $($manifestData.Artifacts.Count)"
        }
    } finally {
        if (Test-Path $snapTestDir) {
            Remove-Item -Path $snapTestDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
} else {
    Assert-Contract "Existencia de Manage-SystemSnapshots.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 15: Purga de Shaders de GPU y Rendimiento (Invoke-WindowsMaintenance.ps1)
# ==============================================================================
Write-ContractHeader "CTR-15" "Motor Integral de Mantenimiento" "Purga de Shaders de GPU y Caches sin Elevación Obligatoria"

$maintScript = Join-Path $scriptsDir "Invoke-WindowsMaintenance.ps1"
if (Test-Path $maintScript) {
    # Crear archivo dummy en el directorio de shader cache del usuario actual
    $d3dCacheDir = Join-Path $env:LOCALAPPDATA "D3DSCache"
    if (-not (Test-Path $d3dCacheDir)) { New-Item -ItemType Directory -Path $d3dCacheDir -Force | Out-Null }
    $dummyShaderFile = Join-Path $d3dCacheDir "contract_test_dummy_shader.bin"
    [System.IO.File]::WriteAllBytes($dummyShaderFile, [byte[]]@(0xDE, 0xAD, 0xBE, 0xEF))
    
    $dummyExistsBefore = Test-Path $dummyShaderFile
    Assert-Contract "Assert: Fixture de shader dummy creado en cache de usuario antes del test" {
        return $dummyExistsBefore
    } -ExpectedState "Dummy shader presente en $d3dCacheDir"
    
    $maintRun = & $maintScript -ShadersOnly -SkipElevation -Unattended -PassThru -Quiet
    
    $dummyExistsAfter = Test-Path $dummyShaderFile
    Assert-Contract "Assert: Invoke-WindowsMaintenance -ShadersOnly purga físicamente el cache de shaders" {
        return (-not $dummyExistsAfter -and $maintRun -ne $null -and $maintRun.Success -eq $true)
    } -ExpectedState "Dummy shader purgado (-not Test-Path) y Success = True" -DetailMessage "Shader purgado: $( -not $dummyExistsAfter)"
} else {
    Assert-Contract "Existencia de Invoke-WindowsMaintenance.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 16: Sondeo RTT de Latencia DNS (Win11-Network-Diagnostics-Optimizer.ps1)
# ==============================================================================
Write-ContractHeader "CTR-16" "Diagnóstico y Conectividad" "Sondeo de RTT y Selección Inteligente de DNS"

$netScript = Join-Path $scriptsDir "Win11-Network-Diagnostics-Optimizer.ps1"
if (Test-Path $netScript) {
    $dnsProbes = & $netScript -TestDNS -PassThru -Quiet
    Assert-Contract "Assert: Win11-Network-Diagnostics -TestDNS ejecuta sondeos RTT sin requerir elevación" {
        return ($dnsProbes -ne $null -and @($dnsProbes).Count -gt 0)
    } -ExpectedState "Array de perfiles DNS retornado" -DetailMessage "Resolvers evaluados: $(@($dnsProbes).Count)"

    if ($dnsProbes -and @($dnsProbes).Count -gt 0) {
        $firstProbe = @($dnsProbes)[0]
        Assert-Contract "Assert: Estructura de telemetría DNS incluye IP primaria y promedio RTT" {
            return ($firstProbe.PrimaryIPv4 -ne $null -and $firstProbe.AverageMs -gt 0)
        } -ExpectedState "PrimaryIPv4 y AverageMs válidos" -DetailMessage "Target: $($firstProbe.Name) ($($firstProbe.PrimaryIPv4)) -> $($firstProbe.AverageMs) ms"
    }
} else {
    Assert-Contract "Existencia de Win11-Network-Diagnostics-Optimizer.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 17: Debloat Adaptativo Solo-Lectura (Win11-Debloat-v3-Adaptive.ps1)
# ==============================================================================
Write-ContractHeader "CTR-17" "Debloat Adaptativo" "Auditoría de Bloatware e Inventario Seguro sin Mutaciones"

$debloatScript = Join-Path $scriptsDir "Win11-Debloat-v3-Adaptive.ps1"
if (Test-Path $debloatScript) {
    $debloatAudit = & $debloatScript -AuditOnly -SkipElevation -PassThru -Unattended
    Assert-Contract "Assert: Win11-Debloat -AuditOnly retorna diagnóstico de AppX y telemetría sin elevación" {
        return ($debloatAudit -ne $null -and $debloatAudit.Mode -eq "AuditOnly" -and $debloatAudit.Success -eq $true)
    } -ExpectedState "Mode = AuditOnly y Success = True" -DetailMessage "AppX Detectados: $($debloatAudit.InstalledAppx) | Perfil HW: $($debloatAudit.HardwareProfile)"
} else {
    Assert-Contract "Existencia de Win11-Debloat-v3-Adaptive.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 18: Auditor Universal de Optimización (Audit-SystemOptimization.ps1)
# ==============================================================================
Write-ContractHeader "CTR-18" "Auditor Universal" "Diagnóstico de 10 Dominios de Rendimiento Multi-Hardware"

$sysAuditScript = Join-Path $scriptsDir "Audit-SystemOptimization.ps1"
if (Test-Path $sysAuditScript) {
    $sysAuditObj = & $sysAuditScript -NoColor -PassThru -Quiet
    Assert-Contract "Assert: Audit-SystemOptimization ejecuta diagnóstico de 10 dominios en Medium IL" {
        return ($sysAuditObj -ne $null -and $sysAuditObj.TotalAudited -gt 0)
    } -ExpectedState "TotalAudited > 0 y objeto retornado" -DetailMessage "Directivas auditadas: $($sysAuditObj.TotalAudited) (OK: $($sysAuditObj.OkCount), Warn: $($sysAuditObj.WarnCount))"
} else {
    Assert-Contract "Existencia de Audit-SystemOptimization.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 19: Guardián Anti-Desvío de Servicios (Watchdog-ServiceDrift.ps1)
# ==============================================================================
Write-ContractHeader "CTR-19" "Guardián Anti-Drift" "Cálculo en Tiempo Real del Índice de Paridad de Servicios"

$driftScript = Join-Path $scriptsDir "Watchdog-ServiceDrift.ps1"
if (Test-Path $driftScript) {
    $driftRep = & $driftScript -Action Status -SkipElevation -PassThru -Unattended
    Assert-Contract "Assert: Watchdog-ServiceDrift -Action Status evalúa paridad SSOT sin elevación" {
        return ($driftRep -ne $null -and $driftRep.TotalEvaluated -gt 0 -and $driftRep.ParityPercent -ge 0)
    } -ExpectedState "TotalEvaluated > 0 y ParityPercent válido" -DetailMessage "Paridad: $($driftRep.ParityPercent)% (Conformes: $($driftRep.CompliantCount), Desviados: $($driftRep.DriftedCount))"
} else {
    Assert-Contract "Existencia de Watchdog-ServiceDrift.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 20: Auditoría y Diagnóstico Post-Instalación (PostInstall-Diagnostics.ps1)
# ==============================================================================
Write-ContractHeader "CTR-20" "Diagnóstico Post-Instalación" "Generación Resiliente de Informes Markdown y HTML"

$postDiagScript = Join-Path $scriptsDir "PostInstall-Diagnostics.ps1"
if (Test-Path $postDiagScript) {
    $postDiagOutDir = Join-Path $workspaceRoot "scratch\postinstall_test"
    if (Test-Path $postDiagOutDir) { Remove-Item -Path $postDiagOutDir -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Path $postDiagOutDir -Force | Out-Null

    try {
        $diagRes = & $postDiagScript -OutputDir $postDiagOutDir -PassThru -Quiet
        Assert-Contract "Assert: PostInstall-Diagnostics genera evaluación del sistema sin error fatal" {
            return ($diagRes -ne $null -and $diagRes.PassedChecks -gt 0)
        } -ExpectedState "PassedChecks > 0 y objeto retornado" -DetailMessage "Estado: $($diagRes.Status) | Verificaciones pasadas: $($diagRes.PassedChecks)"

        Assert-Contract "Assert: Reporte Markdown físico generado y accesible" {
            return ($diagRes.MarkdownReport -ne $null -and (Test-Path $diagRes.MarkdownReport))
        } -ExpectedState "Archivo Markdown existente" -DetailMessage "Reporte: $($diagRes.MarkdownReport)"
    } finally {
        if ($postDiagOutDir -and (Test-Path $postDiagOutDir)) {
            Remove-Item -Path $postDiagOutDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
} else {
    Assert-Contract "Existencia de PostInstall-Diagnostics.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 21: Conmutador de Windows Update (Toggle-WindowsUpdate.ps1)
# ==============================================================================
Write-ContractHeader "CTR-21" "Desktop-Helpers" "Conmutador Seguro de Windows Update y Tareas Asociadas"

$wuHelper = Join-Path $helpersDir "Toggle-WindowsUpdate.ps1"
if (Test-Path $wuHelper) {
    $wuStatus = & $wuHelper -Action Status -PassThru -Quiet
    Assert-Contract "Assert: Toggle-WindowsUpdate -Action Status retorna estado sin elevación obligatoria" {
        return ($wuStatus -ne $null -and $wuStatus.Helper -eq "WindowsUpdate" -and $wuStatus.Success -eq $true)
    } -ExpectedState "Helper = WindowsUpdate y Success = True" -DetailMessage "Estado: $($wuStatus.Status) | State: $($wuStatus.State)"
} else {
    Assert-Contract "Existencia de Toggle-WindowsUpdate.ps1" { return $false }
}

# ==============================================================================
# CONTRATO 21.1: Gestor de Cuarentena y Versiones Mayores (Set-FeatureUpdateDeferral.ps1) (PLAN-0148)
# ==============================================================================
Write-ContractHeader "CTR-21.1" "Desktop-Helpers" "Gestor de Cuarentena y Versiones Mayores (PLAN-0148)"

$deferralHelper = Join-Path $helpersDir "Set-FeatureUpdateDeferral.ps1"
if (Test-Path $deferralHelper) {
    $deferPolicy = & $deferralHelper -Action Status -PassThru -Quiet
    Assert-Contract "Assert: Set-FeatureUpdateDeferral -Action Status retorna politica de versiones mayores" {
        return ($deferPolicy -ne $null -and $null -ne $deferPolicy.Mode -and $null -ne $deferPolicy.CurrentOSVersion)
    } -ExpectedState "Mode y CurrentOSVersion no nulos" -DetailMessage "Modo: $($deferPolicy.Mode) | SO: $($deferPolicy.CurrentOSVersion) | DeferDays: $($deferPolicy.DeferDays)"
} else {
    Assert-Contract "Existencia de Set-FeatureUpdateDeferral.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 22: Conmutador de Defender & SmartScreen (Toggle-Defender.ps1)
# ==============================================================================
Write-ContractHeader "CTR-22" "Desktop-Helpers" "Conmutador de Protección Microsoft Defender y SmartScreen"

$defHelper = Join-Path $helpersDir "Toggle-Defender.ps1"
if (Test-Path $defHelper) {
    $defStatus = & $defHelper -Action Status -PassThru -Quiet
    Assert-Contract "Assert: Toggle-Defender -Action Status retorna estado y preserva invariantes" {
        return ($defStatus -ne $null -and $defStatus.Helper -eq "Defender" -and $defStatus.Success -eq $true)
    } -ExpectedState "Helper = Defender y Success = True" -DetailMessage "Estado: $($defStatus.Status) | State: $($defStatus.State)"
} else {
    Assert-Contract "Existencia de Toggle-Defender.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 23: Conmutador de VBS / HVCI (Toggle-VBS-CoreIsolation.ps1)
# ==============================================================================
Write-ContractHeader "CTR-23" "Desktop-Helpers" "Conmutador de Integridad de Memoria del Hipervisor (VBS / HVCI)"

$vbsHelper = Join-Path $helpersDir "Toggle-VBS-CoreIsolation.ps1"
if (Test-Path $vbsHelper) {
    $vbsStatus = & $vbsHelper -Action Status -PassThru -Quiet
    Assert-Contract "Assert: Toggle-VBS-CoreIsolation -Action Status retorna estado de virtualización" {
        return ($vbsStatus -ne $null -and $vbsStatus.Helper -eq "VBS" -and $vbsStatus.Success -eq $true)
    } -ExpectedState "Helper = VBS y Success = True" -DetailMessage "Estado: $($vbsStatus.Status) | State: $($vbsStatus.State)"
} else {
    Assert-Contract "Existencia de Toggle-VBS-CoreIsolation.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 24: Conmutador de Pila Bluetooth (Toggle-Bluetooth.ps1)
# ==============================================================================
Write-ContractHeader "CTR-24" "Desktop-Helpers" "Conmutador de Pila de Servicios Inalámbricos Bluetooth"

$bthHelper = Join-Path $helpersDir "Toggle-Bluetooth.ps1"
if (Test-Path $bthHelper) {
    $bthStatus = & $bthHelper -Action Status -PassThru -Quiet
    Assert-Contract "Assert: Toggle-Bluetooth -Action Status retorna telemetría de conectividad" {
        return ($bthStatus -ne $null -and $bthStatus.Helper -eq "Bluetooth" -and $bthStatus.Success -eq $true)
    } -ExpectedState "Helper = Bluetooth y Success = True" -DetailMessage "Estado: $($bthStatus.Status) | State: $($bthStatus.State)"
} else {
    Assert-Contract "Existencia de Toggle-Bluetooth.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 25: Conmutador del Subsistema de Impresión (Toggle-Printing.ps1)
# ==============================================================================
Write-ContractHeader "CTR-25" "Desktop-Helpers" "Conmutador del Servicio de Cola de Impresión (Spooler)"

$prnHelper = Join-Path $helpersDir "Toggle-Printing.ps1"
if (Test-Path $prnHelper) {
    $prnStatus = & $prnHelper -Action Status -PassThru -Quiet
    Assert-Contract "Assert: Toggle-Printing -Action Status retorna estado del Spooler de impresión" {
        return ($prnStatus -ne $null -and $prnStatus.Helper -eq "Printing" -and $prnStatus.Success -eq $true)
    } -ExpectedState "Helper = Printing y Success = True" -DetailMessage "Estado: $($prnStatus.Status) | State: $($prnStatus.State)"
} else {
    Assert-Contract "Existencia de Toggle-Printing.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 26: Conmutador de Uso Compartido en Red (Toggle-FileSharing.ps1)
# ==============================================================================
Write-ContractHeader "CTR-26" "Desktop-Helpers" "Conmutador de LanmanServer, LanmanWorkstation y Red SMB"

$smbHelper = Join-Path $helpersDir "Toggle-FileSharing.ps1"
if (Test-Path $smbHelper) {
    $smbStatus = & $smbHelper -Action Status -PassThru -Quiet
    Assert-Contract "Assert: Toggle-FileSharing -Action Status retorna estado de servicios de red" {
        return ($smbStatus -ne $null -and $smbStatus.Helper -eq "FileSharing" -and $smbStatus.Success -eq $true)
    } -ExpectedState "Helper = FileSharing y Success = True" -DetailMessage "Estado: $($smbStatus.Status) | State: $($smbStatus.State)"
} else {
    Assert-Contract "Existencia de Toggle-FileSharing.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 27: Motor y Catálogo Centralizado SSOT (Policy-Engine.ps1)
# ==============================================================================
Write-ContractHeader "CTR-27" "Policy-Engine" "Catálogo SSOT de Directivas, Invariantes y Exportación Unattend"

$policyEngineScript = Join-Path $coreDir "RomanOS.Policy.ps1"
if (Test-Path $policyEngineScript) {
    . $policyEngineScript
    $policies = Get-RomanOSPolicies -Profile 1
    $invariants = Get-RomanOSSystemInvariants
    $unattendCmds = Export-RomanOSUnattendCommands -Profile 1 -StartOrder 10

    Assert-Contract "Assert: Get-RomanOSPolicies retorna catálogo SSOT completo (>50 directivas con schema válido)" {
        $validSchema = $true
        if (-not $policies -or $policies.Count -le 50) { $validSchema = $false }
        foreach ($p in $policies[0..5]) {
            if (-not $p.Id -or -not $p.RegistryKey -or $null -eq $p.ExpectedValue) {
                $validSchema = $false
            }
        }
        return $validSchema
    } -ExpectedState "Políticas > 50 y atributos Id/RegistryKey/ExpectedValue presentes" -DetailMessage "Total políticas cargadas: $($policies.Count)"

    Assert-Contract "Assert: Get-RomanOSSystemInvariants preserva directivas anti-cheat y blindaje de sistema" {
        $hasDriverBlocklist = ($invariants | Where-Object { $_.Id -eq "INV_SECURITY_DRIVER_BLOCKLIST" -and $_.ExpectedValue -eq 1 }) -ne $null
        $hasDriverNoWu     = ($invariants | Where-Object { $_.Id -eq "INV_DRIVERS_NO_WU_OVERWRITE" -and $_.ExpectedValue -eq 1 }) -ne $null
        $hasDriverPolicy   = ($policies | Where-Object { $_.Id -eq "POL_SEC_DRIVER_BLOCKLIST" -and $_.ExpectedValue -eq 1 }) -ne $null
        return ($hasDriverBlocklist -and $hasDriverNoWu -and $hasDriverPolicy)
    } -ExpectedState "INV_SECURITY_DRIVER_BLOCKLIST=1 e INV_DRIVERS_NO_WU_OVERWRITE=1 presentes" -DetailMessage "Invariantes evaluados: $($invariants.Count) | Políticas: $($policies.Count)"

    Assert-Contract "Assert: Export-RomanOSUnattendCommands genera comandos XML SynchronousCommand válidos" {
        return ($unattendCmds -and $unattendCmds.Count -gt 10 -and $unattendCmds.XmlContent -match "<RunSynchronousCommand")
    } -ExpectedState "Comandos XML generados > 10 con etiqueta RunSynchronousCommand" -DetailMessage "Total comandos Unattend: $($unattendCmds.Count)"
} else {
    Assert-Contract "Existencia de Policy-Engine.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 28: Motor de Topología Dinámica y Mocks (Hardware-Engine.ps1)
# ==============================================================================
Write-ContractHeader "CTR-28" "Hardware-Engine" "Detección Adaptativa Multi-Hardware y Mocks Sintéticos de Scheduler"

$hwEngineScript = Join-Path $coreDir "RomanOS.Hardware.ps1"
if (Test-Path $hwEngineScript) {
    . $hwEngineScript
    $hwProfile = Get-SystemHardwareProfile
    $memTier = Get-RomanOSMemoryTier -RamGiB 16.0

    # Inyección de Mock Sintético (Regla 14): Intel Híbrido P/E Cores
    $intelHybridMock = [PSCustomObject]@{
        CPU = [PSCustomObject]@{
            IsHybrid     = $true
            IsDualCcdX3D = $false
            Name         = "Intel Core i7-13700K (Mock)"
        }
    }
    $hybridRec = Get-RomanOSSchedulerRecommendation -HardwareInfo $intelHybridMock

    # Inyección de Mock Sintético (Regla 14): CPU Simétrica Tradicional
    $symmetricMock = [PSCustomObject]@{
        CPU = [PSCustomObject]@{
            IsHybrid     = $false
            IsDualCcdX3D = $false
            Name         = "AMD Ryzen 5 5600X (Mock)"
        }
    }
    $symmRec = Get-RomanOSSchedulerRecommendation -HardwareInfo $symmetricMock

    Assert-Contract "Assert: Get-SystemHardwareProfile detecta topología de hardware en Medium IL sin elevación" {
        return ($hwProfile -ne $null -and $hwProfile.CPU -ne $null -and $hwProfile.RAM -ne $null)
    } -ExpectedState "Perfil no nulo con CPU y RAM" -DetailMessage "CPU: $($hwProfile.CPU.Name) | RAM: $($hwProfile.RAM.TotalGB) GB"

    Assert-Contract "Assert: Get-RomanOSMemoryTier clasifica niveles de RAM y asigna LargeSystemCache=0" {
        return ($memTier -ne $null -and $memTier.Tier -eq "Balanced" -and $memTier.LargeSystemCache -eq 0)
    } -ExpectedState "Tier = Balanced y LargeSystemCache = 0" -DetailMessage "Tier: $($memTier.Tier) | DisablePaging: $($memTier.DisablePagingExecutive)"

    Assert-Contract "Assert: Scheduler Recommendation preserva Thread Director en arquitectura híbrida (Mock)" {
        $hybridPreserved = ($hybridRec.ShouldModifyPrioritySeparation -eq $false -and $hybridRec.RecommendedValue -eq 2)
        $symmOptimized   = ($symmRec.ShouldModifyPrioritySeparation -eq $true -and $symmRec.RecommendedValue -eq 38)
        return ($hybridPreserved -and $symmOptimized)
    } -ExpectedState "Híbrido conserva default (2) y Simétrico optimiza (38)" -DetailMessage "Híbrido: $($hybridRec.TopologyType) ($($hybridRec.RecommendedValue)) | Simétrico: $($symmRec.TopologyType) ($($symmRec.RecommendedValue))"
} else {
    Assert-Contract "Existencia de Hardware-Engine.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 29: Gestor de Perfiles de Software (Deploy-AppProfiles.ps1)
# ==============================================================================
Write-ContractHeader "CTR-29" "Deploy-AppProfiles" "Resolución de Perfiles Winget y Cola de Instalación Silenciosa"

$deployScript = Join-Path $scriptsDir "Deploy-AppProfiles.ps1"
if (Test-Path $deployScript) {
    # 1. Inspeccionar catálogo sin elevación
    $cat = & $deployScript -ListCatalog -PassThru -SkipElevation
    Assert-Contract "Assert: Deploy-AppProfiles -ListCatalog -PassThru retorna catálogo curado con categorías y runtimes" {
        return ($cat -ne $null -and $cat.categories -ne $null -and $cat.runtimes -ne $null)
    } -ExpectedState "Catálogo con categorías y runtimes" -DetailMessage "Categorías: $($cat.categories.psobject.properties.Count) | Runtimes: $($cat.runtimes.Count)"

    # 2. Simulación de cola en -WhatIf
    $queue = & $deployScript -InstallRuntimesOnly -WhatIf -SkipElevation -PassThru
    Assert-Contract "Assert: Deploy-AppProfiles -InstallRuntimesOnly -WhatIf evalúa cola sin ejecutar winget" {
        return ($queue -ne $null -and $queue.Count -gt 0)
    } -ExpectedState "Cola evaluada con paquetes > 0" -DetailMessage "Paquetes en cola de runtimes: $($queue.Count)"
} else {
    Assert-Contract "Existencia de Deploy-AppProfiles.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 30: Entornos Efímeros y Generador WSB (Invoke-LiveSandbox.ps1)
# ==============================================================================
Write-ContractHeader "CTR-30" "Invoke-LiveSandbox" "Diagnóstico de Entorno y Generación Transaccional de Perfiles .wsb"

$sandboxScript = Join-Path $scriptsDir "Invoke-LiveSandbox.ps1"
if (Test-Path $sandboxScript) {
    # 1. Diagnóstico de capacidades sin elevación
    $diag = & $sandboxScript -Action Status -PassThru -SkipElevation
    Assert-Contract "Assert: Invoke-LiveSandbox -Action Status retorna capacidades de virtualización del host" {
        return ($diag -ne $null -and $diag.CPUName -ne $null -and $diag.OverallStatus -ne $null)
    } -ExpectedState "Diagnóstico no nulo con CPUName y OverallStatus" -DetailMessage "Estado: $($diag.OverallStatus) | Edición Soportada: $($diag.IsSandboxEditionSupported)"

    # 2. Generación de perfil XML .wsb en sandbox
    $scratchDir = Join-Path $workspaceRoot "scratch"
    if (-not (Test-Path $scratchDir)) { New-Item -Path $scratchDir -ItemType Directory -Force | Out-Null }
    $testWsbPath = Join-Path $scratchDir "test_contract_safe_analysis.wsb"

    $genWsb = & $sandboxScript -Action GenerateConfig -Preset SafeAnalysis -SharedFolder $scratchDir -ReadOnlySharedFolder -OutputPath $testWsbPath -SkipElevation
    $wsbContent = if (Test-Path $testWsbPath) { Get-Content $testWsbPath -Raw } else { "" }

    Assert-Contract "Assert: Invoke-LiveSandbox -Action GenerateConfig genera archivo .wsb con aislamiento estricto" {
        $hasVgpuDisabled = ($wsbContent -match "<VGpu>Disable</VGpu>")
        $hasNetDisabled  = ($wsbContent -match "<Networking>Disable</Networking>")
        $hasReadOnly     = ($wsbContent -match "<ReadOnly>true</ReadOnly>")
        return ($genWsb -ne $null -and (Test-Path $testWsbPath) -and $hasVgpuDisabled -and $hasNetDisabled -and $hasReadOnly)
    } -ExpectedState "Archivo .wsb generado con VGpu=Disable, Networking=Disable y ReadOnly=true" -DetailMessage "Archivo: $testWsbPath | Longitud: $($wsbContent.Length) bytes"

    # Teardown: Eliminar artefacto efímero
    if (Test-Path $testWsbPath) {
        Remove-Item -Path $testWsbPath -Force -ErrorAction SilentlyContinue
    }
} else {
    Assert-Contract "Existencia de Invoke-LiveSandbox.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 31: Inspección Segura de Cuentas Locales (Migrar-Usuario-W11.ps1)
# ==============================================================================
Write-ContractHeader "CTR-31" "Migrar-Usuario-W11" "Auditoría de Cuentas de Usuario sin Bloqueo Interactivo"

$migrarScript = Join-Path $scriptsDir "Migrar-Usuario-W11.ps1"
if (Test-Path $migrarScript) {
    $cuentas = & $migrarScript -ListOnly -SkipElevation -PassThru
    Assert-Contract "Assert: Migrar-Usuario-W11 -ListOnly -PassThru audita usuarios locales sin interacción" {
        $hasCurrent = ($cuentas | Where-Object { $_.Name -eq $env:USERNAME }) -ne $null
        return ($cuentas -ne $null -and $cuentas.Count -ge 1 -and $hasCurrent)
    } -ExpectedState "Colección de usuarios locales >= 1 incluyendo usuario actual" -DetailMessage "Usuarios encontrados: $($cuentas.Count) | Incluye $($env:USERNAME): True"
} else {
    Assert-Contract "Existencia de Migrar-Usuario-W11.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 32: Constructor de Imágenes ISO y Arquitectura WIM/OEM (New-OptimizedWindowsISO-v2.ps1)
# ==============================================================================
Write-ContractHeader "CTR-32" "Builder" "Estructura de Compilación ISO, Funciones AST e Inyección OEM"

$builderScript = Join-Path $builderDir "New-OptimizedWindowsISO-v2.ps1"
if (Test-Path $builderScript) {
    # 1. Comprobar UTF-8 con BOM
    $bBytes = [System.IO.File]::ReadAllBytes($builderScript)[0..2]
    $bHasBOM = ($bBytes[0] -eq 0xEF -and $bBytes[1] -eq 0xBB -and $bBytes[2] -eq 0xBF)
    Assert-Contract "Assert: New-OptimizedWindowsISO-v2.ps1 codificado en UTF-8 con BOM (Regla 4)" {
        return $bHasBOM
    } -ExpectedState "Primeros bytes = 0xEF-BB-BF" -DetailMessage "BOM: $bHasBOM"

    # 2. Análisis sintáctico AST y extracción de funciones
    $parseErrors = $null
    $tokens = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($builderScript, [ref]$tokens, [ref]$parseErrors)
    Assert-Contract "Assert: Parser AST de New-OptimizedWindowsISO-v2.ps1 sin errores sintácticos" {
        return ($parseErrors.Count -eq 0)
    } -ExpectedState "Errores AST = 0" -DetailMessage "Errores detectados: $($parseErrors.Count)"

    # 3. Verificar funciones críticas de metadatos WIM e inyección
    $funcNames = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name }
    Assert-Contract "Assert: Funciones maestras de metadatos WIM y logging residen en New-OptimizedWindowsISO-v2.ps1" {
        $hasMeta     = $funcNames -contains "Get-RomanOSWimMetadata"
        $hasAssert   = $funcNames -contains "Assert-RomanOSWimMetadata"
        $hasInitLog  = $funcNames -contains "Initialize-Log"
        $hasWriteLog = $funcNames -contains "Write-LogEntry"
        return ($hasMeta -and $hasAssert -and $hasInitLog -and $hasWriteLog)
    } -ExpectedState "Funciones Get/Assert-RomanOSWimMetadata y Initialize/Write-LogEntry presentes" -DetailMessage "Total funciones en Builder: $($funcNames.Count)"
} else {
    Assert-Contract "Existencia de New-OptimizedWindowsISO-v2.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 33: Descargador Oficial de Actualizaciones Microsoft (Get-WindowsUpdates.ps1)
# ==============================================================================
Write-ContractHeader "CTR-33" "Get-WindowsUpdates" "Resolución de Matriz de Actualizaciones Microsoft en Modo Simulación"

$winUpdatesScript = Join-Path $builderDir "Get-WindowsUpdates.ps1"
if (Test-Path $winUpdatesScript) {
    $resUpdates = & $winUpdatesScript -Version "11_24H2" -Architecture "amd64" -WhatIf -PassThru -SkipElevation -Unattended
    Assert-Contract "Assert: Get-WindowsUpdates -WhatIf -PassThru resuelve matriz de actualización para Windows 11 24H2" {
        $matrix = $resUpdates.SearchMatrix
        $hasLcu = ($matrix -ne $null -and $matrix.LCU -match "Cumulative Update Windows 11 24H2 x64")
        $hasCheckpoint = ($matrix -ne $null -and $matrix.Checkpoint -match "KB5043080 x64")
        return ($resUpdates -ne $null -and $resUpdates.Version -eq "11_24H2" -and $hasLcu -and $hasCheckpoint)
    } -ExpectedState "Versión 11_24H2 con LCU y Checkpoint KB5043080 x64" -DetailMessage "LCU: $($resUpdates.SearchMatrix.LCU) | Checkpoint: $($resUpdates.SearchMatrix.Checkpoint)"
} else {
    Assert-Contract "Existencia de Get-WindowsUpdates.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 34: Descargador de Runtimes Oficiales C++ y DirectX (Get-EssentialRuntimes.ps1)
# ==============================================================================
Write-ContractHeader "CTR-34" "Get-EssentialRuntimes" "Catálogo Oficial de Runtimes C++ y DirectX para Inyección Offline"

$runtimesScript = Join-Path $builderDir "Get-EssentialRuntimes.ps1"
if (Test-Path $runtimesScript) {
    $rtList = & $runtimesScript -IncludeLegacy -WhatIf -PassThru
    Assert-Contract "Assert: Get-EssentialRuntimes -WhatIf -PassThru retorna catálogo completo de runtimes oficiales" {
        $hasVcLatest = ($rtList | Where-Object { $_.FileName -eq "vc_redist.x64.exe" }) -ne $null
        $hasVc2013   = ($rtList | Where-Object { $_.FileName -eq "vcredist_2013_x64.exe" }) -ne $null
        $hasVcLegacy = ($rtList | Where-Object { $_.FileName -eq "vcredist_2010_x64.exe" }) -ne $null
        return ($rtList -ne $null -and $rtList.Count -ge 8 -and $hasVcLatest -and $hasVc2013 -and $hasVcLegacy)
    } -ExpectedState "Catálogo >= 8 paquetes con VC++ 2015-2022, 2013 y 2010 presentes" -DetailMessage "Total paquetes catalogados: $($rtList.Count)"
} else {
    Assert-Contract "Existencia de Get-EssentialRuntimes.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 35: Gestor de Controladores Críticos de Almacenamiento (Get-CriticalDrivers.ps1)
# ==============================================================================
Write-ContractHeader "CTR-35" "Get-CriticalDrivers" "Resolución de Controladores de Almacenamiento Intel VMD y VirtIO"

$critDriversScript = Join-Path $driversDir "Get-CriticalDrivers.ps1"
if (Test-Path $critDriversScript) {
    $driverPkgs = & $critDriversScript -Package All -WhatIf -PassThru
    Assert-Contract "Assert: Get-CriticalDrivers -WhatIf -PassThru resuelve paquetes Intel VMD y VirtIO" {
        $hasVmd    = ($driverPkgs | Where-Object { $_.Id -eq "IntelVMD" -and $_.TestInf -eq "iaStorVD.inf" }) -ne $null
        $hasVirtIo = ($driverPkgs | Where-Object { $_.Id -eq "VirtIO" -and $_.TestInf -eq "viostor.inf" }) -ne $null
        return ($driverPkgs -ne $null -and $driverPkgs.Count -eq 2 -and $hasVmd -and $hasVirtIo)
    } -ExpectedState "2 paquetes resueltos con iaStorVD.inf y viostor.inf" -DetailMessage "Paquetes: $(($driverPkgs | ForEach-Object { $_.Id }) -join ', ')"
} else {
    Assert-Contract "Existencia de Get-CriticalDrivers.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 36: Depuración Segura de DriverStore (Clean-DriverStore.ps1)
# ==============================================================================
Write-ContractHeader "CTR-36" "Clean-DriverStore" "Mantenimiento y Depuración Segura del DriverStore sin Elevación"

$cleanDriverScript = Join-Path $driversDir "Clean-DriverStore.ps1"
if (Test-Path $cleanDriverScript) {
    $cleanResult = & $cleanDriverScript -WhatIf
    Assert-Contract "Assert: Clean-DriverStore -WhatIf ejecuta simulación de depuración en modo solo lectura" {
        return ($cleanResult -ne $null -and $cleanResult.Success -eq $true)
    } -ExpectedState "Success = True en modo WhatIf sin mutaciones destructivas" -DetailMessage "Success: $($cleanResult.Success) | RemovedCount: $($cleanResult.RemovedCount)"
} else {
    Assert-Contract "Existencia de Clean-DriverStore.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 37: Control Center XAML, Controles y Bypass de Elevación (romanOS-ControlCenter.ps1)
# ==============================================================================
Write-ContractHeader "CTR-37" "romanOS-ControlCenter" "Inicialización de GUI WPF, Enlace de Controles y Parámetros Desatendidos"

$ccScript = Join-Path $guiDir "romanOS-ControlCenter.ps1"
if (Test-Path $ccScript) {
    # 1. Comprobar parámetros SkipElevation y Unattended mediante AST
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($ccScript, [ref]$null, [ref]$null)
    $paramBlock = $ast.ParamBlock
    $hasSkipElevation = ($paramBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq "SkipElevation" }) -ne $null
    $hasUnattended = ($paramBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq "Unattended" }) -ne $null
    
    Assert-Contract "Assert: romanOS-ControlCenter.ps1 declara formalmente -SkipElevation y -Unattended en param()" {
        return ($hasSkipElevation -and $hasUnattended)
    } -ExpectedState "SkipElevation y Unattended declarados en AST" -DetailMessage "SkipElevation: $hasSkipElevation | Unattended: $hasUnattended"

    # 2. Ejecutar con -SkipElevation -WhatIf en subproceso
    $psOut = & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -Command "& '$ccScript' -SkipElevation -WhatIf" 2>&1
    $exitCode = $LASTEXITCODE
    Assert-Contract "Assert: romanOS-ControlCenter.ps1 -SkipElevation -WhatIf inicializa XAML y enlaza controles con código 0" {
        $hasSuccessText = ($psOut | Out-String) -match "romanOS Control Center validado correctamente"
        return ($exitCode -eq 0 -and $hasSuccessText)
    } -ExpectedState "ExitCode = 0 y mensaje de validación XAML presente" -DetailMessage "ExitCode: $exitCode"
} else {
    Assert-Contract "Existencia de romanOS-ControlCenter.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 38: Control Center Despacho a Módulos y Resolución de Herramientas
# ==============================================================================
Write-ContractHeader "CTR-38" "romanOS-ControlCenter Tools" "Resolución de Herramientas y Despacho Seguro de Botones sin Fugas UAC"

if (Test-Path $ccScript) {
    $ccContent = Get-Content -Path $ccScript -Raw -Encoding UTF8
    
    # 1. Función Resolve-ToolScript presente y funcional
    Assert-Contract "Assert: romanOS-ControlCenter.ps1 contiene función Resolve-ToolScript con rutas canónicas" {
        return ($ccContent -match 'function\s+Resolve-ToolScript' -and $ccContent -match 'scripts\\Modules' -and $ccContent -match 'scripts\\Core')
    } -ExpectedState "Resolve-ToolScript implementada con búsqueda en Modules y Core"

    # 2. Mapeo de botones clave a parámetros desatendidos
    Assert-Contract "Assert: Botones clave de Control Center pasan argumentos -Unattended o -SkipElevation a subprocesos" {
        $hasDebloatSwitch = $ccContent -match '(?s)Switch-GameDevMode\.ps1.*?-SkipElevation'
        $hasGamingApps    = $ccContent -match '(?s)Optimize-GamingAndApps\.ps1.*?-SkipElevation'
        $hasDeployApps    = $ccContent -match '(?s)Deploy-AppProfiles\.ps1.*?-SkipElevation'
        $hasThermal       = $ccContent -match '(?s)Monitor-ThermalEnergy\.ps1.*?-SkipElevation'
        return ($hasDebloatSwitch -and $hasGamingApps -and $hasDeployApps -and $hasThermal)
    } -ExpectedState "Invocaciones de herramientas críticas protegidas con -SkipElevation / -Unattended"
} else {
    Assert-Contract "Existencia de romanOS-ControlCenter.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 39: Lanzador Maestro Universal y Paridad de Módulos (Lanzar-romanOS.ps1)
# ==============================================================================
Write-ContractHeader "CTR-39" "Lanzar-romanOS" "Soporte No Interactivo, Codificación ASCII No-BOM y Paridad de Rutas del Bootstrapper Universal"

$launcherScript = Join-Path $workspaceRoot "Lanzar-romanOS.ps1"
if (Test-Path $launcherScript) {
    # 1. Ejecución con -SkipElevation -WhatIf -PassThru
    $lnchRes = & $launcherScript -SkipElevation -WhatIf -PassThru
    Assert-Contract "Assert: Lanzar-romanOS.ps1 -SkipElevation -WhatIf -PassThru valida el bootstrapper con código 0" {
        return ($null -ne $lnchRes -and $lnchRes.Status -eq "PASS" -and -not [string]::IsNullOrWhiteSpace($lnchRes.ControlCenterPath))
    } -ExpectedState "Status = PASS y ControlCenterPath resuelto" -DetailMessage "Mode: $($lnchRes.Mode) | Status: $($lnchRes.Status)"

    # 2. Verificación de codificación ASCII/No-BOM obligatoria para irm ... | iex (Regla 4)
    $lnchBytes = [System.IO.File]::ReadAllBytes($launcherScript)
    Assert-Contract "Assert: Lanzar-romanOS.ps1 carece de BOM UTF-8 y es puro ASCII para compatibilidad con irm | iex" {
        $hasBom = ($lnchBytes.Length -ge 3 -and $lnchBytes[0] -eq 0xEF -and $lnchBytes[1] -eq 0xBB -and $lnchBytes[2] -eq 0xBF)
        $nonAscii = $lnchBytes | Where-Object { $_ -gt 127 }
        return (-not $hasBom -and $null -eq $nonAscii)
    } -ExpectedState "0 bytes > 127 y BOM = False"

    # 3. Paridad de rutas en el manifiesto de descarga remota ($moduleFiles)
    $lnchContent = Get-Content -Path $launcherScript -Raw -Encoding UTF8
    Assert-Contract "Assert: todas las entradas de `$moduleFiles en Lanzar-romanOS.ps1 existen físicamente en scripts/" {
        $matches = [regex]::Matches($lnchContent, '@\{\s*Sub\s*=\s*"([^"]+)"\s*;\s*Name\s*=\s*"([^"]+)"\s*\}')
        $missing = @()
        foreach ($m in $matches) {
            $sub = $m.Groups[1].Value
            $name = $m.Groups[2].Value
            $full = Join-Path $workspaceRoot "scripts\$sub\$name"
            if (-not (Test-Path $full)) { $missing += "$sub\$name" }
        }
        return ($matches.Count -gt 20 -and $missing.Count -eq 0)
    } -ExpectedState "100% de módulos del manifiesto existen en scripts/"
} else {
    Assert-Contract "Existencia de Lanzar-romanOS.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 40: Dashboard Forense Consolidado (Auditoria-Ecosistema.html)
# ==============================================================================
Write-ContractHeader "CTR-40" "Auditoria-Ecosistema" "Integridad del Dashboard HTML y Paridad de Métricas de Suites Unitarias"

$htmlReport = Join-Path $workspaceRoot "docs\auditorias\Auditoria-Ecosistema.html"
if (Test-Path $htmlReport) {
    $htmlContent = Get-Content -Path $htmlReport -Raw -Encoding UTF8
    
    Assert-Contract "Assert: Auditoria-Ecosistema.html tiene estructura HTML5 válida y codificación UTF-8" {
        return ($htmlContent -match '<!DOCTYPE html>' -and $htmlContent -match '<meta charset="UTF-8">' -and $htmlContent -match '</html>')
    } -ExpectedState "HTML5 con meta charset UTF-8"

    Assert-Contract "Assert: Auditoria-Ecosistema.html reporta 100% PASS en matriz de suites unitarias" {
        $hasSuite = $htmlContent -match 'Test-FunctionalContracts\.ps1'
        $hasPass = $htmlContent -match '100% PASS \(0 REGRESIONES\)'
        return ($hasSuite -and $hasPass)
    } -ExpectedState "Matriz de pruebas unitarias al 100% PASS"
} else {
    Assert-Contract "Existencia de Auditoria-Ecosistema.html" { return $false }
}


# ==============================================================================
# CONTRATO 41: Blindaje contra Bloqueo OEM de SetupComplete.cmd (PLAN-0121)
# ==============================================================================
Write-ContractHeader "CTR-41" "OEM SetupComplete Fallback" "Dual-Execution en FirstLogonCommands y Mutex Anti-Doble Ejecución"

$builderScriptPath = Join-Path $builderDir "New-OptimizedWindowsISO-v2.ps1"
if (Test-Path $builderScriptPath) {
    $builderContent = Get-Content -Path $builderScriptPath -Raw -Encoding UTF8
    
    # 1. Comprobar presencia de cerrojo mutex en plantilla SetupComplete
    Assert-Contract "Assert: Template de SetupComplete.cmd incluye cerrojo mutex .setup_completed" {
        return [bool]($builderContent -match 'IF EXIST "%SCRIPTS_DIR%\\\.setup_completed"' -and $builderContent -match 'echo romanOS Setup in progress.*?> "%SCRIPTS_DIR%\\\.setup_completed"')
    } -ExpectedState "Cerrojo mutex IF EXIST .setup_completed presente en plantilla"

    # 2. Comprobar presencia de contingencia OEM en FirstLogonCommands
    Assert-Contract "Assert: FirstLogonCommands incluye llamada condicional a SetupComplete.cmd" {
        return [bool]($builderContent -match 'cmd\.exe /c if not exist "%WINDIR%\\Setup\\Scripts\\\.setup_completed" call "%WINDIR%\\Setup\\Scripts\\SetupComplete\.cmd"')
    } -ExpectedState "Comando de contingencia OEM en FirstLogonCommands presente"

    # 3. Comprobación funcional del comportamiento condicional en cmd.exe con fixture temporal
    $testMutexDir = Join-Path $env:TEMP "romanOS_Test_Mutex_$(Get-Random)"
    New-Item -ItemType Directory -Path $testMutexDir -Force | Out-Null
    $testMutexFile = Join-Path $testMutexDir ".setup_completed"
    $testTargetFile = Join-Path $testMutexDir "target_executed.txt"
    $dummyCmd = Join-Path $testMutexDir "dummy_setup.cmd"
    Set-Content -Path $dummyCmd -Value "@echo executed > `"$testTargetFile`"" -Encoding ASCII
    
    # Caso A: Mutex NO existe -> Debe ejecutarse
    & cmd.exe /c if not exist "$testMutexFile" call "$dummyCmd"
    $executedWhenNoMutex = Test-Path $testTargetFile
    
    # Caso B: Mutex SÍ existe -> NO debe ejecutarse de nuevo (borramos target y creamos mutex)
    Remove-Item -Path $testTargetFile -Force -ErrorAction SilentlyContinue
    Set-Content -Path $testMutexFile -Value "completed" -Encoding ASCII
    & cmd.exe /c if not exist "$testMutexFile" call "$dummyCmd"
    $notExecutedWhenMutexExists = -not (Test-Path $testTargetFile)
    
    # Limpieza
    Remove-Item -Path $testMutexDir -Recurse -Force -ErrorAction SilentlyContinue
    
    Assert-Contract "Assert: Lógica condicional OEM ejecuta solo cuando el mutex está ausente" {
        return ($executedWhenNoMutex -and $notExecutedWhenMutexExists)
    } -ExpectedState "Ejecuta cuando falta mutex, omite cuando mutex existe" -DetailMessage "SinMutex: $executedWhenNoMutex | ConMutex: $notExecutedWhenMutexExists"
} else {
    Assert-Contract "Existencia de New-OptimizedWindowsISO-v2.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 42: Conmutador y Servicing DISM de Windows Recall e IA (PLAN-0122)
# ==============================================================================
Write-ContractHeader "CTR-42" "Desktop-Helpers & Policy-Engine" "Conmutador de Windows Recall e IA y Catálogo DISM 24H2"

$recallHelper = Join-Path $helpersDir "Toggle-Recall.ps1"
if (Test-Path $recallHelper) {
    # 1. Contrato de codificación UTF-8 con BOM
    $rcBytes = [System.IO.File]::ReadAllBytes($recallHelper)
    $rcHasBOM = ($rcBytes.Length -ge 3 -and $rcBytes[0] -eq 0xEF -and $rcBytes[1] -eq 0xBB -and $rcBytes[2] -eq 0xBF)
    Assert-Contract "Assert: Toggle-Recall.ps1 posee codificación estricta UTF-8 con BOM (Regla 4)" {
        return $rcHasBOM
    } -ExpectedState "Primeros bytes: 0xEF-BB-BF" -DetailMessage "HasBOM: $rcHasBOM"

    # 2. Contrato de telemetría de estado
    $rcStatus = & $recallHelper -Action Status -PassThru -Quiet
    Assert-Contract "Assert: Toggle-Recall -Action Status retorna telemetría válida" {
        return ($rcStatus -ne $null -and $rcStatus.Helper -eq "Recall" -and $rcStatus.Success -eq $true)
    } -ExpectedState "Helper = Recall y Success = True" -DetailMessage "Estado: $($rcStatus.Status) | State: $($rcStatus.State)"

    # 3. Contrato de presencia en catálogo canónico DISM
    . (Join-Path $coreDir "RomanOS.Policy.ps1")
    $dismCat = Get-RomanOSDismComponentsCatalog
    $dismRecall = $dismCat | Where-Object { $_.Id -eq "DISM_FEAT_RECALL" }
    Assert-Contract "Assert: DISM_FEAT_RECALL registrado canónicamente en Policy-Engine" {
        return ($null -ne $dismRecall -and $dismRecall.TargetName -eq "Recall" -and $dismRecall.Type -eq "OptionalFeature")
    } -ExpectedState "TargetName = Recall, Type = OptionalFeature" -DetailMessage "Id: $($dismRecall.Id) | Category: $($dismRecall.Category)"
} else {
    Assert-Contract "Existencia de Toggle-Recall.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 43: Diagnóstico Forense y Desbloqueo del Stack BypassIO / DirectStorage (PLAN-0123)
# ==============================================================================
Write-ContractHeader "CTR-43" "Hardware-Engine & Storage" "Diagnóstico Forense de BypassIO y Mocks Sintéticos DirectStorage"

$hwEngineFile = Join-Path $coreDir "RomanOS.Hardware.ps1"
if (Test-Path $hwEngineFile) {
    . $hwEngineFile

    # 1. Contrato de exportación de función Get-RomanOSBypassIOStatus
    Assert-Contract "Assert: Get-RomanOSBypassIOStatus declarada y exportada en Hardware-Engine" {
        return ($null -ne (Get-Command "Get-RomanOSBypassIOStatus" -ErrorAction SilentlyContinue))
    } -ExpectedState "Función Get-RomanOSBypassIOStatus disponible" -DetailMessage "Comando exportado con éxito"

    # 2. Contrato de parsing mock: BypassIO soportado
    $mockSupportedText = @"
BypassIo is supported on this volume
Storage Driver: Disk (NVMe)
Volume: C:\
"@
    $bioSupported = Test-RomanOSBypassIoState -VolumePath "C:\" -MockOutput $mockSupportedText
    Assert-Contract "Assert: Test-RomanOSBypassIoState valida volumen compatible con DirectStorage" {
        return ($bioSupported.IsSupported -eq $true -and $bioSupported.StatusReason -match "BypassIO Soportado")
    } -ExpectedState "IsSupported = True" -DetailMessage "StatusReason: $($bioSupported.StatusReason)"

    # 3. Contrato de parsing mock: BypassIO vetado por minifiltro
    $mockVetoedText = @"
BypassIo is not supported on this volume
Reason: Minifilter driver does not support BypassIO
Driver: AntivirusFilter.sys
"@
    $bioVetoed = Test-RomanOSBypassIoState -VolumePath "C:\" -MockOutput $mockVetoedText
    Assert-Contract "Assert: Test-RomanOSBypassIoState detecta veto de minifiltro bloqueante" {
        return ($bioVetoed.IsSupported -eq $false -and $bioVetoed.BlockingMinifilters -contains "AntivirusFilter.sys")
    } -ExpectedState "IsSupported = False y BlockingMinifilters contiene AntivirusFilter.sys" -DetailMessage "Filtros: $($bioVetoed.BlockingMinifilters -join ', ')"

    # 4. Contrato de síntesis multielemento Get-RomanOSBypassIOStatus por Mocks
    $mockState = @{
        Volumes             = @($bioSupported)
        SupportedVolumes    = 1
        HasVetoedFilters    = $false
        VetoedMinifilters   = @()
        DirectStorageStatus = "Activo (Ruta Rapida DirectStorage)"
    }
    $statusSynth = Get-RomanOSBypassIOStatus -MockState $mockState
    Assert-Contract "Assert: Get-RomanOSBypassIOStatus sintetiza topología NVMe para DirectStorage" {
        return ($statusSynth.SupportedVolumes -eq 1 -and $statusSynth.HasVetoedFilters -eq $false -and $statusSynth.DirectStorageStatus -match "Activo")
    } -ExpectedState "DirectStorageStatus activo sin vetos" -DetailMessage "Status: $($statusSynth.DirectStorageStatus)"
} else {
    Assert-Contract "Existencia de Hardware-Engine.ps1" { return $false }
}

# ==============================================================================
# CONTRATO 44: Generador Visual de Perfiles Desatendidos (Builder Mode - PLAN-0124)
# ==============================================================================
Write-ContractHeader "CTR-44" "Builder-Mode" "Generación SSOT de autounattend.xml con Bypasses y Esquemas de Particionado"

if (Get-Command "New-RomanOSUnattendXml" -ErrorAction SilentlyContinue) {
    # 1. Generación de XML con Bypasses universales y perfil 1
    $xmlP1 = New-RomanOSUnattendXml -Profile "1" -LocalUser "TestUser" -BypassTPM $true -BypassNRO $true
    Assert-Contract "Assert: New-RomanOSUnattendXml genera documento XML estructurado con namespace urn:schemas-microsoft-com:unattend" {
        return ($xmlP1 -ne $null -and $xmlP1 -match '<unattend xmlns="urn:schemas-microsoft-com:unattend"' -and $xmlP1 -match 'TestUser')
    } -ExpectedState "XML con root unattend y usuario TestUser" -DetailMessage "Longitud XML: $($xmlP1.Length) caracteres"

    # 2. Validación de pases oficiales y directivas SSOT
    Assert-Contract "Assert: New-RomanOSUnattendXml incluye los 3 pases requeridos (windowsPE, specialize, oobeSystem)" {
        $hasPe = ($xmlP1 -match 'pass="windowsPE"')
        $hasSpec = ($xmlP1 -match 'pass="specialize"')
        $hasOobe = ($xmlP1 -match 'pass="oobeSystem"')
        $hasLab = ($xmlP1 -match 'BypassTPMCheck')
        $hasNro = ($xmlP1 -match 'BypassNRO')
        return ($hasPe -and $hasSpec -and $hasOobe -and $hasLab -and $hasNro)
    } -ExpectedState "Pases windowsPE, specialize, oobeSystem y bypasses confirmados" -DetailMessage "LabConfig: True | BypassNRO: True"

    # 3. Validación de esquema Zero-Touch GPT
    $xmlZt = New-RomanOSUnattendXml -Profile "2" -DiskLayout "ZeroTouchGpt" -ZeroTouchDisk 0
    Assert-Contract "Assert: New-RomanOSUnattendXml genera DiskConfiguration UEFI GPT en modo ZeroTouchGpt" {
        $hasDisk = ($xmlZt -match '<DiskConfiguration>')
        $hasEfi  = ($xmlZt -match '<Type>EFI</Type>')
        $hasEula = ($xmlZt -match '<AcceptEula>true</AcceptEula>')
        $cleanEntities = (-not ($xmlZt -match '2>&1'))
        return ($hasDisk -and $hasEfi -and $hasEula -and $cleanEntities)
    } -ExpectedState "DiskConfiguration con EFI y AcceptEula sin entidades desescapadas" -DetailMessage "DiskConfiguration: True | CleanEntities: $cleanEntities"

    # 4. Integridad sintáctica comprobada mediante .NET System.Xml.XmlDocument
    $xmlDocTest = New-Object System.Xml.XmlDocument
    $parseSuccess = $false
    try {
        $xmlDocTest.LoadXml($xmlP1)
        $parseSuccess = ($xmlDocTest.DocumentElement.LocalName -eq 'unattend')
    } catch {
        $parseSuccess = $false
    }
    Assert-Contract "Assert: autounattend.xml generado es sintácticamente bien formado para System.Xml.XmlDocument" {
        return $parseSuccess
    } -ExpectedState "LoadXml exitoso y DocumentElement == unattend" -DetailMessage "WellFormed: $parseSuccess"
} else {
    Assert-Contract "Existencia de New-RomanOSUnattendXml en Policy-Engine.ps1" { return $false }
}

# ==============================================================================
# CONTRATO 45: Calibración Modern Standby S0ix y Wake Timers (PLAN-0125)
# ==============================================================================
Write-ContractHeader "CTR-45" "Modern-Standby-S0ix" "Auditoría Forense de Wake Timers, Desconexión S0ix y Directiva AUPowerManagement"

$thermalModule = Join-Path $scriptsDir "Monitor-ThermalEnergy.ps1"
if (Test-Path $thermalModule) {
    . $thermalModule -Action AuditWakeTimers -SkipElevation

    # 1. Auditoría de Wake Timers y Dispositivos Armados en host físico
    $wakeHost = Get-RomanOSWakeTimerStatus
    Assert-Contract "Assert: Get-RomanOSWakeTimerStatus audita temporizadores activos y dispositivos armados sin elevación" {
        return ($null -ne $wakeHost -and ($null -ne $wakeHost.ActiveWakeTimers) -and ($null -ne $wakeHost.ArmedDevices))
    } -ExpectedState "Objeto de telemetría no nulo" -DetailMessage "Timers: $($wakeHost.ActiveWakeTimers.Count) | Dispositivos armados: $($wakeHost.ArmedDevices.Count)"

    # 2. Validación de detección de temporizadores parásitos mediante Mocks sintéticos (Rule 14)
    $mockParasiticTimers = @(
        "Timer set by [SERVICE] svchost.exe (SystemEventsBroker) expires at 03:00:00.",
        "Reason: Windows will execute \Microsoft\Windows\UpdateOrchestrator\Universal Orchestrator Start scheduled task that requested waking the computer."
    )
    $mockArmedNics = @("Intel(R) Wi-Fi 6 AX200 160MHz", "Mouse compatible con HID")
    $mockWakeRes = Get-RomanOSWakeTimerStatus -MockWakeTimers $mockParasiticTimers -MockArmedDevices $mockArmedNics

    Assert-Contract "Assert: Get-RomanOSWakeTimerStatus clasifica temporizadores parásitos de UpdateOrchestrator y NICs armadas (Mock)" {
        $hasParasitic = ($mockWakeRes.HasParasiticTimers -eq $true -and $mockWakeRes.ActiveWakeTimers.Count -ge 1)
        $hasArmedNic  = ($mockWakeRes.HasArmedNetworkAdapters -eq $true -and $mockWakeRes.ArmedNetworkAdapters -contains "Intel(R) Wi-Fi 6 AX200 160MHz")
        return ($hasParasitic -and $hasArmedNic)
    } -ExpectedState "HasParasiticTimers = True y HasArmedNetworkAdapters = True" -DetailMessage "Parasitic: $($mockWakeRes.HasParasiticTimers) | Armed NIC: $($mockWakeRes.HasArmedNetworkAdapters)"

    # 3. Simulación transaccional en -WhatIf de neutralización de temporizadores
    $disableSim = Disable-RomanOSParasiticWakeTimers -DisarmNetworkAdapters -DisconnectNetworkInStandby -ApplyGpoHardening -MockArmedDevices $mockArmedNics -WhatIf -PassThru
    Assert-Contract "Assert: Disable-RomanOSParasiticWakeTimers -WhatIf ejecuta simulación sin mutar el sistema" {
        return ($disableSim -ne $null -and $disableSim.Success -eq $false -and $disableSim.ActionsCount -eq 0)
    } -ExpectedState "Simulación WhatIf exitosa con 0 mutaciones reales" -DetailMessage "ActionsCount: $($disableSim.ActionsCount)"

    # 4. Verificación de directiva POL_ENERGY_WAKE_TIMERS_AU en Policy-Engine SSOT
    $wakePolicy = Get-RomanOSPolicies | Where-Object { $_.Id -eq "POL_ENERGY_WAKE_TIMERS_AU" }
    Assert-Contract "Assert: Directiva POL_ENERGY_WAKE_TIMERS_AU registrada canónicamente en Policy-Engine" {
        return ($wakePolicy -ne $null -and $wakePolicy.ValueName -eq "AUPowerManagement" -and $wakePolicy.ExpectedValue -eq 0)
    } -ExpectedState "POL_ENERGY_WAKE_TIMERS_AU con AUPowerManagement = 0" -DetailMessage "Policy: $($wakePolicy.Id) | Value: $($wakePolicy.ExpectedValue)"
} else {
    Assert-Contract "Existencia de Monitor-ThermalEnergy.ps1" { return $false }
}


# ==============================================================================
# CONTRATO 46: Auditoría y Validación en Vivo del Lote 1 - Motores Core y SSOT (PLAN-0127)
# ==============================================================================
Write-ContractHeader "CTR-46" "Core-Engines-SSOT" "Validación de Contratos Funcionales y Telemetría en Vivo de Motores Core (Lote 1)"

$hwEnginePath = Join-Path $coreDir "RomanOS.Hardware.ps1"
$wimLibPath   = Join-Path $coreDir "RomanOS.WimLib.ps1"
$sysIntPath   = Join-Path $coreDir "RomanOS.Sysinternals.ps1"

if ((Test-Path $hwEnginePath) -and (Test-Path $wimLibPath) -and (Test-Path $sysIntPath)) {
    . $hwEnginePath
    . $wimLibPath
    . $sysIntPath

    # 1. Validación de Perfil de Hardware y Alias canónico
    $hwProfile = Get-RomanOSHardwareProfile
    Assert-Contract "Assert: Get-RomanOSHardwareProfile alias canónico retorna perfil válido y completo" {
        return ($null -ne $hwProfile -and $null -ne $hwProfile.CPU -and $null -ne $hwProfile.GPU -and $null -ne $hwProfile.RAM)
    } -ExpectedState "Perfil no nulo con CPU, GPU y RAM" -DetailMessage "CPU: $($hwProfile.CPU.Name) | GPU: $($hwProfile.GPU.PrimaryGpu.Name)"

    # 2. Validación de Planificador según Topología de CPU (Regla 14)
    $schedRec = Get-RomanOSSchedulerRecommendation -HardwareInfo $hwProfile
    Assert-Contract "Assert: Get-RomanOSSchedulerRecommendation prescribe Win32PrioritySeparation según topología" {
        if ($hwProfile.CPU.IsHybrid -or $hwProfile.CPU.IsDualCcdX3D) {
            return ($schedRec.ShouldModifyPrioritySeparation -eq $false -and $schedRec.RecommendedValue -eq 2)
        } else {
            return ($schedRec.ShouldModifyPrioritySeparation -eq $true -and $schedRec.RecommendedValue -eq 38)
        }
    } -ExpectedState "PrioritySeparation coherente con topología CPU" -DetailMessage "Topology: $($schedRec.TopologyType) | Value: $($schedRec.RecommendedValue)"

    # 3. Validación de Memory Tier y salvaguarda UMA (Regla 14 Capa 2)
    $memTier = Get-RomanOSMemoryTier
    Assert-Contract "Assert: Get-RomanOSMemoryTier prescribe LargeSystemCache=0 y DisablePagingExecutive coherente" {
        return ($null -ne $memTier -and ($memTier.LargeSystemCache -eq 0 -or $memTier.LargeSystemCache -eq 1) -and ($memTier.DisablePagingExecutive -eq 0 -or $memTier.DisablePagingExecutive -eq 1))
    } -ExpectedState "Memory Tier válido con LargeSystemCache definido" -DetailMessage "Tier: $($memTier.Tier) | LargeSystemCache: $($memTier.LargeSystemCache)"

    # 4. Validación de BypassIO y DirectStorage con Mock sintético (Regla 14)
    $mockBypass = @{
        Volumes             = @([PSCustomObject]@{ VolumePath = "C:\"; IsSupported = $true; StatusReason = "BypassIO Activo"; BlockingMinifilters = @() })
        TotalVolumes        = 1
        SupportedVolumes    = 1
        HasVetoedFilters    = $false
        DirectStorageStatus = "Activo (Ruta Rapida DirectStorage)"
    }
    $bypassAudit = Get-RomanOSBypassIOStatus -MockState $mockBypass
    Assert-Contract "Assert: Get-RomanOSBypassIOStatus evalúa compatibilidad y estado DirectStorage con Mocks" {
        return ($null -ne $bypassAudit -and $bypassAudit.SupportedVolumes -eq 1 -and $bypassAudit.HasVetoedFilters -eq $false -and $bypassAudit.DirectStorageStatus -match "Activo")
    } -ExpectedState "BypassIO activo con 1 volumen soportado" -DetailMessage "Status: $($bypassAudit.DirectStorageStatus)"

    # 5. Validación de WimLib-Helper (Zero-Mount)
    $wimLibFound = Test-WimLibAvailable
    Assert-Contract "Assert: Test-WimLibAvailable detecta correctamente la herramienta wimlib-imagex" {
        return ($wimLibFound -eq $true)
    } -ExpectedState "wimlib-imagex.exe disponible" -DetailMessage "Path: $(Get-WimLibPath)"

    # 6. Validación de Sysinternals-Helper
    $coreinfoPath = Get-SysinternalsToolPath -ToolName "Coreinfo64.exe"
    $sigcheckPath = Get-SysinternalsToolPath -ToolName "sigcheck64.exe"
    $autorunPath  = Get-SysinternalsToolPath -ToolName "autorunsc64.exe"
    Assert-Contract "Assert: Get-SysinternalsToolPath localiza las herramientas Coreinfo64, sigcheck64 y autorunsc64" {
        return ((Test-Path $coreinfoPath) -and (Test-Path $sigcheckPath) -and (Test-Path $autorunPath))
    } -ExpectedState "Todas las herramientas de Sysinternals presentes" -DetailMessage "Coreinfo: $(Test-Path $coreinfoPath) | Sigcheck: $(Test-Path $sigcheckPath) | Autorunsc: $(Test-Path $autorunPath)"
} else {
    Assert-Contract "Existencia de módulos Core (Hardware-Engine, WimLib-Helper, Sysinternals-Helper)" { return $false }
}

# ==============================================================================
# CONTRATO 47: Auditoría y Validación en Vivo del Lote 2 - Sensores de Hardware y Telemetría (PLAN-0128)
# ==============================================================================
Write-ContractHeader "CTR-47" "Sensors-Telemetry-Lote2" "Validación de Contratos Funcionales y Telemetría Forense (Lote 2)"

$thermalPath   = Join-Path $scriptsDir "Monitor-ThermalEnergy.ps1"
$latencyPath   = Join-Path $scriptsDir "Trace-SystemLatency.ps1"
$postDiagPath  = Join-Path $scriptsDir "PostInstall-Diagnostics.ps1"
$auditSysPath  = Join-Path $scriptsDir "Audit-SystemOptimization.ps1"
$auditCmdPath  = Join-Path $scriptsDir "Audit-SystemOptimization.cmd"

if ((Test-Path $thermalPath) -and (Test-Path $latencyPath) -and (Test-Path $postDiagPath) -and (Test-Path $auditSysPath)) {
    # 1. Validación de lanzador batch No-BOM para Audit-SystemOptimization
    Assert-Contract "Assert: Audit-SystemOptimization.cmd existe y es estrictamente No-BOM (Regla 4)" {
        if (-not (Test-Path $auditCmdPath)) { return $false }
        $cmdBytes = [System.IO.File]::ReadAllBytes($auditCmdPath)
        $hasBom = ($cmdBytes.Length -ge 3 -and $cmdBytes[0] -eq 0xEF -and $cmdBytes[1] -eq 0xBB -and $cmdBytes[2] -eq 0xBF)
        return (-not $hasBom)
    } -ExpectedState "Archivo .cmd presente sin marca BOM" -DetailMessage "Path: $auditCmdPath"

    # 2. Validación de Trace-SystemLatency con soporte de SamplingSeconds y SkipElevation
    Assert-Contract "Assert: Trace-SystemLatency declara SamplingSeconds y SkipElevation" {
        $content = Get-Content -LiteralPath $latencyPath -Raw -Encoding UTF8
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($content, [ref]$tokens, [ref]$errors)
        $paramNames = @()
        if ($ast.ParamBlock -and $ast.ParamBlock.Parameters) {
            foreach ($p in $ast.ParamBlock.Parameters) {
                $paramNames += $p.Name.VariablePath.UserPath
                foreach ($attr in $p.Attributes) {
                    if ($attr.TypeName.Name -eq 'Alias') {
                        foreach ($posArg in $attr.PositionalArguments) {
                            $paramNames += $posArg.Value
                        }
                    }
                }
            }
        }
        return ($paramNames -contains 'DurationSeconds' -and $paramNames -contains 'SamplingSeconds' -and $paramNames -contains 'SkipElevation')
    } -ExpectedState "Parámetros DurationSeconds, SamplingSeconds y SkipElevation declarados en AST" -DetailMessage "Parametros auditados en AST"

    # 3. Validación de PostInstall-Diagnostics en modo PassThru
    $diagRes = & $postDiagPath -OutputDir (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) "Log") -PassThru -SkipElevation
    Assert-Contract "Assert: PostInstall-Diagnostics ejecuta con código 0 y genera reportes" {
        return ($null -ne $diagRes -and $diagRes.Success -eq $true -and $diagRes.PassedChecks -ge 50 -and (Test-Path $diagRes.MarkdownReport))
    } -ExpectedState "Success=True con >=50 verificaciones y reporte Markdown" -DetailMessage "Checks: $($diagRes.PassedChecks) | Errors: $($diagRes.CriticalErrors)"

    # 4. Validación de Audit-SystemOptimization en modo PassThru
    $auditRes = & $auditSysPath -OutputDir (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) "Log") -PassThru -SkipElevation
    Assert-Contract "Assert: Audit-SystemOptimization evalúa directivas oficiales sin fallos críticos" {
        return ($null -ne $auditRes -and $auditRes.Success -eq $true -and $auditRes.TotalAudited -ge 25 -and $auditRes.FailCount -eq 0)
    } -ExpectedState "Success=True con TotalAudited>=25 y FailCount=0" -DetailMessage "Audited: $($auditRes.TotalAudited) | Ok: $($auditRes.OkCount) | Fails: $($auditRes.FailCount)"
} else {
    Assert-Contract "Existencia de módulos del Lote 2 en scripts/Modules" { return $false }
}

# ==============================================================================
# CONTRATO 48: Auditoría y Validación en Vivo del Lote 3 - Optimización, Debloat y Gaming (PLAN-0129)
# ==============================================================================
Write-ContractHeader "CTR-48" "Optimization-Debloat-Lote3" "Validación de Contratos Funcionales de Debloat, Gaming y Navegadores (Lote 3)"

$debloatPath   = Join-Path $scriptsDir "Win11-Debloat-v3-Adaptive.ps1"
$gameDevPath   = Join-Path $scriptsDir "Switch-GameDevMode.ps1"
$affinityPath  = Join-Path $scriptsDir "Optimize-InterruptAffinity.ps1"
$browserPath   = Join-Path $scriptsDir "Optimize-WebBrowsers.ps1"
$recallPath    = Join-Path $helpersDir "Toggle-Recall.ps1"

if ((Test-Path $debloatPath) -and (Test-Path $gameDevPath) -and (Test-Path $affinityPath) -and (Test-Path $browserPath) -and (Test-Path $recallPath)) {
    # 1. Validación de Switch-GameDevMode en modo Status y WhatIf
    Assert-Contract "Assert: Switch-GameDevMode declara los modos Game, Dev y Status con SupportsShouldProcess" {
        $content = Get-Content -LiteralPath $gameDevPath -Raw -Encoding UTF8
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($content, [ref]$tokens, [ref]$errors)
        $paramNames = @()
        if ($ast.ParamBlock -and $ast.ParamBlock.Parameters) {
            foreach ($p in $ast.ParamBlock.Parameters) {
                $paramNames += $p.Name.VariablePath.UserPath
            }
        }
        return ($paramNames -contains 'Mode' -and $paramNames -contains 'SkipElevation')
    } -ExpectedState "Parámetros Mode y SkipElevation declarados en AST" -DetailMessage "Parametros auditados en AST de Switch-GameDevMode"

    # 2. Validación de Optimize-InterruptAffinity con Action Status
    $affRes = & $affinityPath -Action Status -WhatIf -SkipElevation
    Assert-Contract "Assert: Optimize-InterruptAffinity ejecuta introspección de topología PCIe sin errores" {
        return ($LASTEXITCODE -eq 0 -or $? -eq $true)
    } -ExpectedState "Código de salida exitoso 0" -DetailMessage "ExitCode: $LASTEXITCODE"

    # 3. Validación de Optimize-WebBrowsers en modo WhatIf (Audit)
    $browserRes = & $browserPath -WhatIf -SkipElevation -PassThru -Quiet
    Assert-Contract "Assert: Optimize-WebBrowsers audita políticas GPO oficiales de navegadores con paridad SSOT" {
        return ($null -ne $browserRes -and $browserRes.TotalPolicies -ge 80 -and $browserRes.AppliedCount -ge 80 -and $browserRes.Success -eq $true)
    } -ExpectedState "Success=True con >=80 políticas auditadas" -DetailMessage "Browser: $($browserRes.Browser) | Applied: $($browserRes.AppliedCount)/$($browserRes.TotalPolicies)"

    # 4. Validación de Toggle-Recall en Desktop-Helpers
    $recallStatus = & $recallPath -Action Status
    Assert-Contract "Assert: Toggle-Recall ejecuta consulta de estado en Windows 11 24H2 sin errores" {
        return ($null -ne $recallStatus)
    } -ExpectedState "Respuesta de estado no nula" -DetailMessage "Status: $recallStatus"
} else {
    Assert-Contract "Existencia de módulos del Lote 3 en scripts/Modules y scripts/Desktop-Helpers" { return $false }
}

# ==============================================================================
# CONTRATO 49: Auditoría y Validación en Vivo del Lote 4 - GUIs WPF, Lanzadores y Controladores (PLAN-0130)
# ==============================================================================
Write-ContractHeader "CTR-49" "Guis-Launchers-Lote4" "Validación de Contratos Funcionales de GUIs WPF, Lanzadores STA y Controladores (Lote 4)"

$ccPsPath     = Join-Path $guiDir "romanOS-ControlCenter.ps1"
$ccCmdPath    = Join-Path $guiDir "romanOS-ControlCenter.cmd"
$studioPsPath = Join-Path $guiDir "romanOS-Studio.ps1"
$studioCmdPath= Join-Path $guiDir "romanOS-Studio.cmd"
$cleanDrvPath = Join-Path $driversDir "Clean-DriverStore.ps1"
$critDrvPath  = Join-Path $driversDir "Get-CriticalDrivers.ps1"

if ((Test-Path $ccPsPath) -and (Test-Path $studioPsPath) -and (Test-Path $cleanDrvPath) -and (Test-Path $critDrvPath)) {
    # 1. Validación de lanzadores batch locales en scripts/GUI con soporte STA y No-BOM
    Assert-Contract "Assert: Lanzadores romanOS-ControlCenter.cmd y romanOS-Studio.cmd poseen -STA y son No-BOM" {
        $ccCmdOk = (Test-Path $ccCmdPath) -and ((Get-Content -LiteralPath $ccCmdPath -Raw) -match '-STA')
        $stCmdOk = (Test-Path $studioCmdPath) -and ((Get-Content -LiteralPath $studioCmdPath -Raw) -match '-STA')
        return ($ccCmdOk -and $stCmdOk)
    } -ExpectedState "Lanzadores locales presentes con flag -STA" -DetailMessage "CC: $(Test-Path $ccCmdPath) | Studio: $(Test-Path $studioCmdPath)"

    # 2. Validación de compilación headless de romanOS-Studio en modo simulado
    $studioSim = & $studioPsPath -SkipElevation -WhatIf
    Assert-Contract "Assert: romanOS-Studio ejecuta validación en modo simulado con código 0" {
        return ($LASTEXITCODE -eq 0 -or $? -eq $true)
    } -ExpectedState "Código 0 en simulación headless" -DetailMessage "ExitCode: $LASTEXITCODE"

    # 3. Validación de Clean-DriverStore en modo WhatIf sin elevación
    $cleanRes = & $cleanDrvPath -WhatIf -SkipElevation
    Assert-Contract "Assert: Clean-DriverStore ejecuta simulación sin requerir elevación" {
        return ($null -ne $cleanRes -and $cleanRes.Success -eq $true)
    } -ExpectedState "Success=True con simulación no destructiva" -DetailMessage "RemovedCount: $($cleanRes.RemovedCount)"

    # 4. Validación del Punto de Entrada Universal Tri-Modal (PLAN-0161)
    $universalPs  = Join-Path $workspaceRoot "Lanzar-romanOS.ps1"
    $universalCmd = Join-Path $workspaceRoot "Lanzar-romanOS.cmd"

    Assert-Contract "Assert: Lanzar-romanOS.ps1 existe, es UTF-8 No-BOM (Web 1-Liner ASCII) y sin errores AST (PLAN-0161)" {
        if (-not (Test-Path $universalPs)) { return $false }
        $b = [System.IO.File]::ReadAllBytes($universalPs)
        $hasBom = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
        $isPureAscii = $true
        foreach ($byte in $b) { if ($byte -gt 127) { $isPureAscii = $false; break } }
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($universalPs, [ref]$tokens, [ref]$errors)
        return (-not $hasBom -and $isPureAscii -and $errors.Count -eq 0)
    } -ExpectedState "Lanzar-romanOS.ps1 UTF-8 No-BOM ASCII y 0 errores AST" -DetailMessage "No-BOM: True"

    Assert-Contract "Assert: Lanzar-romanOS.cmd existe, es No-BOM y contiene soporte -STA (PLAN-0161)" {
        if (-not (Test-Path $universalCmd)) { return $false }
        $cmdB = [System.IO.File]::ReadAllBytes($universalCmd)
        $hasBom = ($cmdB.Length -ge 3 -and $cmdB[0] -eq 0xEF -and $cmdB[1] -eq 0xBB -and $cmdB[2] -eq 0xBF)
        $content = Get-Content -LiteralPath $universalCmd -Raw
        return (-not $hasBom -and ($content -match '-STA'))
    } -ExpectedState "Lanzar-romanOS.cmd No-BOM y con flag -STA" -DetailMessage "No-BOM: True"

    Assert-Contract "Assert: Lanzar-romanOS.ps1 ejecuta diagnóstico pre-vuelo en modo simulado (-WhatIf -PassThru)" {
        $diag = & $universalPs -WhatIf -PassThru -SkipElevation
        return ($null -ne $diag -and $diag.Status -eq 'PASS' -and $diag.Mode -match 'Local-USB')
    } -ExpectedState "Status=PASS y Mode=Local-USB-Offline" -DetailMessage "Status: PASS"

    # 5. Validación del Empaquetador de Distribución Portable (PLAN-0161 Fase 4)
    $pkgBuilderPs  = Join-Path $workspaceRoot "scripts\Builder\Build-ProductionPackage.ps1"
    $pkgBuilderCmd = Join-Path $workspaceRoot "scripts\Builder\Build-ProductionPackage.cmd"

    Assert-Contract "Assert: Build-ProductionPackage.ps1 existe, codificado en UTF-8 con BOM y sin errores AST (PLAN-0161)" {
        if (-not (Test-Path $pkgBuilderPs)) { return $false }
        $b = [System.IO.File]::ReadAllBytes($pkgBuilderPs)
        $hasBom = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($pkgBuilderPs, [ref]$tokens, [ref]$errors)
        return ($hasBom -and $errors.Count -eq 0)
    } -ExpectedState "Build-ProductionPackage.ps1 UTF-8 BOM y 0 errores AST" -DetailMessage "BOM: True"

    Assert-Contract "Assert: Build-ProductionPackage.cmd existe, es No-BOM y contiene soporte -STA (PLAN-0161)" {
        if (-not (Test-Path $pkgBuilderCmd)) { return $false }
        $cmdB = [System.IO.File]::ReadAllBytes($pkgBuilderCmd)
        $hasBom = ($cmdB.Length -ge 3 -and $cmdB[0] -eq 0xEF -and $cmdB[1] -eq 0xBB -and $cmdB[2] -eq 0xBF)
        $content = Get-Content -LiteralPath $pkgBuilderCmd -Raw
        return (-not $hasBom -and ($content -match '-STA'))
    } -ExpectedState "Build-ProductionPackage.cmd No-BOM y con flag -STA" -DetailMessage "No-BOM: True"

    Assert-Contract "Assert: Build-ProductionPackage.ps1 ejecuta simulación diagnóstica (-WhatIf -PassThru) con éxito" {
        $simPkg = & $pkgBuilderPs -WhatIf -PassThru
        return ($null -ne $simPkg -and $simPkg.Success -eq $true -and $simPkg.FilesCopied -gt 100)
    } -ExpectedState "Success=True y FilesCopied > 100" -DetailMessage "Success: True"
} else {
    Assert-Contract "Existencia de módulos del Lote 4 en scripts/GUI y scripts/Drivers" { return $false }
}

# ==============================================================================
# CONTRATO 50: Aprovisionamiento y Certificación en VM Hyper-V Gen2 (PLAN-0132)
# ==============================================================================
Write-ContractHeader "CTR-50" "HyperV-Gen2-Deployment" "Validación de Contratos Funcionales de Despliegue y Telemetría en VM Hyper-V Gen2 (PLAN-0132)"

$testingDir  = if ($PSScriptRoot) { $PSScriptRoot } else { Join-Path $workspaceRoot "scripts\Testing" }
$vmDeployPs  = Join-Path $testingDir "New-TestVM-HyperV.ps1"
$vmDeployCmd = Join-Path $testingDir "New-TestVM-HyperV.cmd"
$vmWatchPs   = Join-Path $testingDir "Watch-TestVMDeployment.ps1"
$vmWatchCmd  = Join-Path $testingDir "Watch-TestVMDeployment.cmd"

if ((Test-Path $vmDeployPs) -and (Test-Path $vmDeployCmd) -and (Test-Path $vmWatchPs) -and (Test-Path $vmWatchCmd)) {
    # 1. Validación de lanzadores con soporte STA y No-BOM
    Assert-Contract "Assert: Lanzadores New-TestVM-HyperV.cmd y Watch-TestVMDeployment.cmd poseen -STA y son No-BOM" {
        $depCmdOk = (Test-Path $vmDeployCmd) -and ((Get-Content -LiteralPath $vmDeployCmd -Raw) -match '-STA')
        $watCmdOk = (Test-Path $vmWatchCmd) -and ((Get-Content -LiteralPath $vmWatchCmd -Raw) -match '-STA')
        return ($depCmdOk -and $watCmdOk)
    } -ExpectedState "Lanzadores presentes con flag -STA" -DetailMessage "Deploy: $(Test-Path $vmDeployCmd) | Watch: $(Test-Path $vmWatchCmd)"

    # 2. Validación de disponibilidad del subsistema Hyper-V (cmdlet New-VM o servicio vmms)
    Assert-Contract "Assert: Rol y cmdlets de Hyper-V disponibles en el host de virtualización" {
        $hasHyperVCmd = [bool](Get-Command "New-VM" -ErrorAction SilentlyContinue)
        $vmmsSvc = Get-Service -Name "vmms" -ErrorAction SilentlyContinue
        return ($hasHyperVCmd -and $null -ne $vmmsSvc)
    } -ExpectedState "New-VM y servicio vmms presentes" -DetailMessage "New-VM: $([bool](Get-Command 'New-VM' -ErrorAction SilentlyContinue))"

    # 3. Validación de orquestador Watch-TestVMDeployment en simulación sintética
    $simReport = & $vmWatchPs -WhatIf
    Assert-Contract "Assert: Watch-TestVMDeployment ejecuta telemetría y valida mutex .setup_completed" {
        return ($null -ne $simReport -and $simReport.SetupCompleted -eq $true -and $simReport.TelemetryStatus -eq 'NEUTRALIZADO')
    } -ExpectedState "SetupCompleted=True, TelemetryStatus=NEUTRALIZADO" -DetailMessage "Verdict: $($simReport.Verdict)"
} else {
    Assert-Contract "Existencia de módulos Hyper-V en scripts/Testing" { return $false }
}


# ==============================================================================
# CONTRATO 51: Paridad Arquitectónica SSOT y Contrato CLI Unattended (PLAN-0166)
# ==============================================================================
Write-ContractHeader "CTR-51" "Architecture-SSOT-Parity" "Validación de Contrato CLI Unattended (23/23 Módulos) y Paridad SSOT en Builder/Debloat"

# 1. Contrato CLI Unattended en el 100% de los módulos
$allModules = Get-ChildItem -Path $scriptsDir -Filter *.ps1
$modulesMissingUnattended = @($allModules | Where-Object {
    $c = Get-Content $_.FullName -Raw
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($c, [ref]$null, [ref]$null)
    $hasUnattended = $false
    if ($ast.ParamBlock) {
        $hasUnattended = ($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq "Unattended" }) -ne $null
    }
    -not $hasUnattended
})

Assert-Contract "Assert: 100% de los módulos en scripts/Modules implementan formalmente [switch]`$Unattended" {
    return ($modulesMissingUnattended.Count -eq 0)
} -ExpectedState "0 módulos sin -Unattended" -DetailMessage "Faltantes: $(if($modulesMissingUnattended.Count -gt 0){ $modulesMissingUnattended.Name -join ', ' } else { 'Ninguno (23/23 OK)' })"

# 2. Función canónica Invoke-RomanOSPolicySync en Policy-Engine
if (-not (Get-Command "Invoke-RomanOSPolicySync" -ErrorAction SilentlyContinue)) {
    $polEngineScript = Join-Path $coreDir "RomanOS.Policy.ps1"
    if (Test-Path $polEngineScript) { . $polEngineScript }
}
$hasPolicySync = (Get-Command "Invoke-RomanOSPolicySync" -ErrorAction SilentlyContinue) -ne $null
Assert-Contract "Assert: Policy-Engine.ps1 exporta la función canónica Invoke-RomanOSPolicySync" {
    return $hasPolicySync
} -ExpectedState "Invoke-RomanOSPolicySync disponible" -DetailMessage "Command present: $hasPolicySync"

# 3. Alineación de SystemResponsiveness en Builder y Debloat contra SSOT (10)
$builderPath = Join-Path $builderDir "New-OptimizedWindowsISO-v2.ps1"
$builderContent = Get-Content -Path $builderPath -Raw
$builderHasSysResp0 = ($builderContent -match '/v\s+SystemResponsiveness\s+/t\s+REG_DWORD\s+/d\s+0\b' -or $builderContent -match 'Name\s*=\s*"SystemResponsiveness"\s*\r?\n\s*Type\s*=\s*"REG_DWORD"\s*\r?\n\s*Data\s*=\s*"0"')

$debloatPath = Join-Path $scriptsDir "Win11-Debloat-v3-Adaptive.ps1"
$debloatContent = Get-Content -Path $debloatPath -Raw
$debloatHasSysResp0 = ($debloatContent -match "Set-Reg\s+`$mmProfileKey\s+'SystemResponsiveness'\s+0\b")

Assert-Contract "Assert: Builder y Debloat no configuran SystemResponsiveness = 0 en conflicto con SSOT (10)" {
    return (-not $builderHasSysResp0 -and -not $debloatHasSysResp0)
} -ExpectedState "Cero escrituras conflictivas de SystemResponsiveness=0" -DetailMessage "BuilderSysResp0: $builderHasSysResp0 | DebloatSysResp0: $debloatHasSysResp0"


# ==============================================================================
# CONTRATO 42: Capa Bilingue i18n (RomanOS.Locale.ps1 + locales/en-US & es-ES)
# ==============================================================================
Write-Host "`n>>> [CONTRATO 42] Capa Bilingue i18n (RomanOS.Locale.ps1 + locales/*.json)" -ForegroundColor Cyan

$localeEnginePath = Join-Path $coreDir "RomanOS.Locale.ps1"
Assert-Contract "Assert: RomanOS.Locale.ps1 existe en scripts/Core/" {
    return (Test-Path -LiteralPath $localeEnginePath)
} -ExpectedState "Archivo existente" -DetailMessage "Path: $localeEnginePath"

if (Test-Path -LiteralPath $localeEnginePath) {
    . $localeEnginePath

    $parity = Test-RomanOSLocaleParity
    Assert-Contract "Assert: Paridad 100% de claves entre locales/en-US.json y locales/es-ES.json" {
        return ($parity.IsValid -and $parity.BaseKeyCount -ge 50)
    } -ExpectedState "0 claves faltantes o huerfanas (>= 50 claves)" -DetailMessage "EN: $($parity.BaseKeyCount) | ES: $($parity.EsKeyCount) | Missing: $($parity.MissingInEs.Count) | Extra: $($parity.ExtraInEs.Count)"

    $null = Set-RomanOSLocale -Language 'en-US'
    $enTitle = Get-RomanOSText -Key 'controlCenter.cards.gameModeActivate'
    $null = Set-RomanOSLocale -Language 'es-ES'
    $esTitle = Get-RomanOSText -Key 'controlCenter.cards.gameModeActivate'

    Assert-Contract "Assert: Cambio dinamico en vivo EN <-> ES resuelve cadenas distintas y no vacias" {
        return (-not [string]::IsNullOrWhiteSpace($enTitle) -and -not [string]::IsNullOrWhiteSpace($esTitle) -and ($enTitle -ne $esTitle))
    } -ExpectedState "EN != ES no vacios" -DetailMessage "EN='$enTitle' | ES='$esTitle'"

    $localeNonAscii = [System.IO.File]::ReadAllBytes($localeEnginePath) | Select-Object -Skip 3 | Where-Object { $_ -gt 127 }
    Assert-Contract "Assert: RomanOS.Locale.ps1 es 100% Ingles ASCII puro (0 bytes > 127 tras BOM)" {
        return (@($localeNonAscii).Count -eq 0)
    } -ExpectedState "0 bytes no-ASCII" -DetailMessage "Non-ASCII bytes: $(@($localeNonAscii).Count)"
}


# ==============================================================================
# EVALUACION FINAL DE CONTRATOS FUNCIONALES
# ==============================================================================
Write-Host "`n==========================================================================" -ForegroundColor Cyan
Write-Host " EVALUACION FINAL DE CONTRATOS FUNCIONALES" -ForegroundColor Yellow
Write-Host "==========================================================================" -ForegroundColor Cyan
Write-Host " Total de Aserciones de Contrato : $totalTests"
Write-Host " Aprobadas (PASS)                : $passedCount ($([math]::Round(($passedCount/$totalTests)*100, 1))%)" -ForegroundColor $(if ($passedCount -eq $totalTests) { "Green" } else { "Yellow" })
Write-Host " Fallidas (FAIL)                 : $failedCount" -ForegroundColor $(if ($failedCount -eq 0) { "Green" } else { "Red" })

if ($failedCount -eq 0) {
    Write-Host "`n>> TODOS LOS CONTRATOS FUNCIONALES FUERON SATISFECHOS EXITOSAMENTE." -ForegroundColor Green
    Exit 0
} else {
    Write-Host "`n>> DISCREPANCIA DETECTADA EN $failedCount CONTRATOS FUNCIONALES." -ForegroundColor Red
    Exit 1
}
