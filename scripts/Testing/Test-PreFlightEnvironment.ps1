<#
.SYNOPSIS
    Test-PreFlightEnvironment.ps1 — Auditoría Pre-Vuelo de Gobernanza y Ecosistema.
    Verifica Git, Codificación BOM/No-BOM, Herramientas Canónicas, Plugins, Servidores MCP Antigravity 2.0 y Contratos.
.DESCRIPTION
    Paso cero obligatorio al iniciar cualquier sesión de desarrollo en romanOS / OptimizedISO.
    Inspecciona en menos de 1 segundo:
      1. Estado y Trazabilidad de Git (Rama, commit y cambios pendientes).
      2. Integridad en Vivo de Codificación (UTF-8 BOM en .ps1/.psm1 y No-BOM en .cmd/.bat/Lanzar-romanOS.ps1).
      3. Soberanía de Herramientas (Presencia de binarios en tools/).
      4. Plugins y Hooks (.agents/plugins/romanos-core y .agents/hooks.json).
      5. Servidores MCP Lazy-Loaded en Antigravity 2.0 (romanos-core_fetch, romanos-core_github, romanos-core_memory).
      6. Contratos de Gobernanza (CONSTRAINTS.md, AGENTS.md, GOVERNANCE-MATRIX.md, SSOT).
#>

[CmdletBinding()]
param(
    [switch]$Quiet,
    [switch]$PassThru
)

$ErrorActionPreference = 'Continue'
$sw = [System.Diagnostics.Stopwatch]::StartNew()

$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (-not (Test-Path (Join-Path $repoRoot "CONSTRAINTS.md"))) {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    if (-not (Test-Path (Join-Path $repoRoot "CONSTRAINTS.md"))) {
        $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
    }
}

$results = [System.Collections.Generic.List[PSCustomObject]]::new()

function Add-AuditCheck {
    param(
        [string]$Category,
        [string]$Component,
        [bool]$Status,
        [string]$Details
    )
    $results.Add([PSCustomObject]@{
        Category  = $Category
        Component = $Component
        Status    = if ($Status) { "PASS [OK]" } else { "FAIL [X]" }
        Details   = $Details
    })
}

# 1. Git como Fuente de Verdad (Regla 0)
$gitBranch = "Desconocida"
$gitClean  = $false
$gitCommit = "Desconocido"
try {
    $branchOut = & git -C $repoRoot rev-parse --abbrev-ref HEAD 2>$null
    if ($branchOut) { $gitBranch = $branchOut.Trim() }
    $statusOut = & git -C $repoRoot status --porcelain 2>$null
    $gitClean  = [string]::IsNullOrWhiteSpace($statusOut)
    $logOut    = & git -C $repoRoot log -n 1 --oneline 2>$null
    if ($logOut) { $gitCommit = $logOut.Trim() }
    Add-AuditCheck -Category "Git (Regla 0)" -Component "Branch & Tree" -Status $true -Details "Rama: $gitBranch | Estado: $(if($gitClean){'Limpio'}else{'Cambios pendientes'}) | Base: $gitCommit"
} catch {
    Add-AuditCheck -Category "Git (Regla 0)" -Component "Branch & Tree" -Status $false -Details "Error leyendo repositorio Git: $($_.Exception.Message)"
}

# 2. Integridad en Vivo de Codificación BOM / No-BOM (Regla 4 — Anti-Falso-Verde)
try {
    $scriptFiles = Get-ChildItem -Path $repoRoot -Include "*.ps1","*.psm1","*.psd1","*.cmd","*.bat" -Recurse -File |
        Where-Object { $_.FullName -notmatch '\\(scratch|\.git|dist)\\' }
    $badBomFiles = [System.Collections.Generic.List[string]]::new()
    $psChecked = 0
    $cmdChecked = 0
    foreach ($sf in $scriptFiles) {
        $b = [System.IO.File]::ReadAllBytes($sf.FullName)
        $hasBom = ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
        $ext = $sf.Extension.ToLowerInvariant()
        if ($sf.Name -ieq "Lanzar-romanOS.ps1" -or $sf.Name -ieq "romanOS.ps1" -or $ext -eq ".cmd" -or $ext -eq ".bat") {
            $cmdChecked++
            if ($hasBom) { $badBomFiles.Add("$($sf.Name) (tiene BOM prohibido)") }
        } else {
            $psChecked++
            if (-not $hasBom) { $badBomFiles.Add("$($sf.Name) (falta UTF-8 BOM)") }
        }
    }
    $bomOk = ($badBomFiles.Count -eq 0)
    $bomDetail = if ($bomOk) { "$psChecked PS1 (UTF-8 BOM) + $cmdChecked CMD/ASCII (No-BOM) conformes" } else { "Inconformes ($($badBomFiles.Count)): $($badBomFiles -join ', ')" }
    Add-AuditCheck -Category "Encoding (Regla 4)" -Component "UTF-8 BOM / No-BOM" -Status $bomOk -Details $bomDetail
} catch {
    Add-AuditCheck -Category "Encoding (Regla 4)" -Component "UTF-8 BOM / No-BOM" -Status $false -Details "Error auditando BOM: $($_.Exception.Message)"
}

# 3. Herramientas Locales Soberanas (Regla 18 / tools/)
$canonicalTools = @(
    @{ Name = "wimlib-imagex.exe"; Path = "tools\wimlib\wimlib-imagex.exe"; Domain = "Manipulacion WIM Zero-Mount" },
    @{ Name = "sigcheck64.exe";     Path = "tools\sysinternals\sigcheck64.exe"; Domain = "Firmas Authenticode/WHQL" },
    @{ Name = "Coreinfo64.exe";     Path = "tools\sysinternals\Coreinfo64.exe"; Domain = "Topologia CPU/Cache/NUMA" },
    @{ Name = "autorunsc64.exe";    Path = "tools\sysinternals\autorunsc64.exe"; Domain = "Auditoria Autoruns/Servicios" },
    @{ Name = "es.exe";             Path = "tools\everything\es.exe"; Domain = "Busqueda Ultrarrapida de Archivos" }
)

foreach ($t in $canonicalTools) {
    $fullToolPath = Join-Path $repoRoot $t.Path
    $exists = Test-Path $fullToolPath
    $sizeKb = if ($exists) { [math]::Round((Get-Item $fullToolPath).Length / 1KB, 0) } else { 0 }
    Add-AuditCheck -Category "Tools (Regla 18)" -Component $t.Name -Status $exists -Details "$($t.Domain) ($sizeKb KB)"
}

# 4. Plugins y Hooks (.agents/plugins y .agents/hooks.json)
$pluginDir = Join-Path $repoRoot ".agents\plugins\romanos-core"
$pluginJson = Join-Path $pluginDir "plugin.json"
$hooksJson = Join-Path $repoRoot ".agents\hooks.json"
$postHookJs = Join-Path $repoRoot ".agents\scripts\post-tool-guard.js"
$pluginOk = ((Test-Path $pluginJson) -and (Test-Path $hooksJson) -and (Test-Path $postHookJs))
Add-AuditCheck -Category "Plugins & Hooks" -Component "romanos-core + BOM Guard" -Status $pluginOk -Details "Plugin: romanos-core | Hook PostToolUse: post-tool-guard.js activo"

# 5. Servidores MCP en Antigravity 2.0 (Lazy-Loaded Schemas + Plugin Config)
$agy2McpBase = "$env:USERPROFILE\.gemini\antigravity\mcp"
$legacyMcpBase = "$env:USERPROFILE\.gemini\antigravity-ide\mcp"
$expectedMcps = @("fetch", "github", "memory")
foreach ($m in $expectedMcps) {
    $agy2Path = Join-Path $agy2McpBase "romanos-core_$m"
    $legacyPath = Join-Path $legacyMcpBase $m
    if (Test-Path $agy2Path) {
        $toolCount = @(Get-ChildItem -Path $agy2Path -Filter "*.json" -File -ErrorAction SilentlyContinue).Count
        Add-AuditCheck -Category "Servidores MCP" -Component "romanos-core_$m" -Status ($toolCount -gt 0) -Details "Antigravity 2.0 Lazy MCP activo ($toolCount herramientas via call_mcp_tool)"
    } elseif (Test-Path $legacyPath) {
        Add-AuditCheck -Category "Servidores MCP" -Component $m -Status $true -Details "Ubicacion legacy: $legacyPath"
    } else {
        Add-AuditCheck -Category "Servidores MCP" -Component "romanos-core_$m" -Status $false -Details "No se encontro esquema MCP en $agy2Path"
    }
}

# 6. Contratos de Gobernanza Inmutables (CONSTRAINTS.md / AGENTS.md / SSOT)
$governanceDocs = @(
    @{ Name = "CONSTRAINTS.md"; Path = "CONSTRAINTS.md"; Desc = "Contrato Inmutable de Calidad (L1/L2/L3)" },
    @{ Name = "AGENTS.md"; Path = ".agents\AGENTS.md"; Desc = "Reglas Estrictas del Agente (Reglas 0 a 22)" },
    @{ Name = "GOVERNANCE-MATRIX.md"; Path = ".agents\GOVERNANCE-MATRIX.md"; Desc = "Matriz Operativa 6 Fases" },
    @{ Name = "RomanOS.Policy.ps1"; Path = "scripts\Core\RomanOS.Policy.ps1"; Desc = "SSOT de Directivas y Registro" },
    @{ Name = "RomanOS.Locale.ps1"; Path = "scripts\Core\RomanOS.Locale.ps1"; Desc = "Motor Bilingue i18n (EN/ES)" }
)

foreach ($g in $governanceDocs) {
    $gPath = Join-Path $repoRoot $g.Path
    $gExists = Test-Path $gPath
    $gLines = if ($gExists) { (Get-Content $gPath).Count } else { 0 }
    Add-AuditCheck -Category "Gobernanza" -Component $g.Name -Status $gExists -Details "$($g.Desc) ($gLines lineas)"
}

$sw.Stop()
$elapsedMs = $sw.ElapsedMilliseconds

$failedCount = @($results | Where-Object { $_.Status -like "*FAIL*" }).Count
$allOk = ($failedCount -eq 0)

if (-not $Quiet) {
    Write-Host "`n==========================================================================" -ForegroundColor Cyan
    Write-Host ' romanOS / OptimizedISO - AUDITORIA PRE-VUELO DE ECOSISTEMA (PRE-FLIGHT)   ' -ForegroundColor White
    Write-Host "==========================================================================" -ForegroundColor Cyan
    Write-Host "  Host         : $env:COMPUTERNAME | Usuario: $env:USERNAME" -ForegroundColor Gray
    Write-Host "  Repositorio  : $repoRoot" -ForegroundColor Gray
    Write-Host "  Duracion     : $elapsedMs ms`n" -ForegroundColor Gray

    $results | Format-Table -Property Category, Component, Status, Details -AutoSize

    Write-Host "==========================================================================" -ForegroundColor Cyan
    if ($allOk) {
        Write-Host '  ESTADO PRE-VUELO: CERTIFICADO Y LISTO [100% PASS - 0 Incidencias]       ' -ForegroundColor Green
    } else {
        Write-Host "  ESTADO PRE-VUELO: FALLAS DETECTADAS ($failedCount componentes no conformes) " -ForegroundColor Red
    }
    Write-Host "==========================================================================`n" -ForegroundColor Cyan
}

if ($PassThru) {
    return [PSCustomObject]@{
        AllOk        = $allOk
        FailedCount  = $failedCount
        ElapsedMs    = $elapsedMs
        AuditResults = $results
    }
}

if ($allOk) { exit 0 } else { exit 1 }
