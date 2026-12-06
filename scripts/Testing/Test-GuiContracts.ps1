<#
.SYNOPSIS
    romanOS v4.0 - Consolidated Bilingual WPF GUI & Launcher Contracts (Test-GuiContracts.ps1)

.DESCRIPTION
    Validates scripts\App\ControlCenter.ps1, scripts\App\Studio.ps1, Start-romanOS-*.cmd,
    and live EN/ES localization switching backed by scripts\Core\RomanOS.Locale.ps1.
    Requires -STA apartment state for real WPF XamlReader::Load instantiation.

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

$script:Passed = 0
$script:Failed = 0

function Assert-GuiContract {
    param([string]$Name, [scriptblock]$Check)
    try {
        $ok = & $Check
        if ($ok) {
            $script:Passed++
            Write-Host "  [PASS] $Name" -ForegroundColor Green
        } else {
            $script:Failed++
            Write-Host "  [FAIL] $Name" -ForegroundColor Red
        }
    } catch {
        $script:Failed++
        Write-Host "  [FAIL] $Name - $($_.Exception.Message)" -ForegroundColor Red
    }
}

Write-Host "`n==========================================================================" -ForegroundColor Cyan
Write-Host "  romanOS v4.0 - BILINGUAL WPF GUI & LAUNCHER CONTRACTS" -ForegroundColor White
Write-Host "==========================================================================" -ForegroundColor Cyan

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
. (Join-Path $repoRoot 'scripts\Core\RomanOS.Locale.ps1')

$ccPath = Join-Path $repoRoot 'scripts\App\ControlCenter.ps1'
$stPath = Join-Path $repoRoot 'scripts\App\Studio.ps1'

foreach ($app in @(@{ Name = 'ControlCenter.ps1'; Path = $ccPath }, @{ Name = 'Studio.ps1'; Path = $stPath })) {
    Assert-GuiContract "$($app.Name) : exists, UTF-8 BOM, 0 AST errors" {
        if (-not (Test-Path -LiteralPath $app.Path)) { return $false }
        $bytes = [System.IO.File]::ReadAllBytes($app.Path)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        $tok = $null; $err = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($app.Path, [ref]$tok, [ref]$err)
        return ($hasBom -and $err.Count -eq 0)
    }

    Assert-GuiContract "$($app.Name) : real WPF XAML instantiation & cmbLanguageSelector (EN/ES)" {
        $raw = [System.IO.File]::ReadAllText($app.Path, [System.Text.Encoding]::UTF8)
        $m = [regex]::Match($raw, '(?s)<Window\s+xmlns="http://schemas\.microsoft\.com/winfx/2006/xaml/presentation".*?</Window>')
        if (-not $m.Success) { return $false }
        $reader = New-Object System.Xml.XmlNodeReader ([xml]$m.Value)
        $win = [Windows.Markup.XamlReader]::Load($reader)
        $cmbLang  = $win.FindName('cmbLanguageSelector')
        $cmbTheme = $win.FindName('cmbThemeSelector')
        return ($null -ne $cmbLang -and $cmbLang.Items.Count -eq 2 -and $null -ne $cmbTheme)
    }

    Assert-GuiContract "$($app.Name) : zero hardcoded C:\OptimizedISO paths & zero legacy script refs" {
        $raw = [System.IO.File]::ReadAllText($app.Path, [System.Text.Encoding]::UTF8)
        $hasHardcoded = ($raw -match 'C:\\OptimizedISO|D:\\OptimizedISO')
        $hasLegacy    = ($raw -match 'romanOS-Toolkit\.ps1|Switch-GameDevMode\.ps1|Win11-Debloat-v3-Adaptive\.ps1|New-OptimizedWindowsISO-v2\.ps1')
        return (-not $hasHardcoded -and -not $hasLegacy)
    }
}

Assert-GuiContract "Studio.ps1 (-SkipElevation -WhatIf) passes pre-flight simulation" {
    & $stPath -SkipElevation -WhatIf | Out-Null
    return $true
}

Assert-GuiContract "locales/en-US.json & locales/es-ES.json 100% key parity & live EN <-> ES toggle" {
    $parity = Test-RomanOSLocaleParity
    $null = Set-RomanOSLocale -Language 'en-US'
    $enCC = Get-RomanOSText 'controlCenter.cards.gameModeActivate'
    $enSt = Get-RomanOSText 'studio.actions.buildIso'
    $null = Set-RomanOSLocale -Language 'es-ES'
    $esCC = Get-RomanOSText 'controlCenter.cards.gameModeActivate'
    $esSt = Get-RomanOSText 'studio.actions.buildIso'
    return ($parity.IsValid -and $enCC -ne $esCC -and $enSt -ne $esSt)
}

Assert-GuiContract "Start-romanOS-ControlCenter.cmd & Start-romanOS-Studio.cmd (No-BOM, strict CRLF, -STA -WindowStyle Hidden, zero .cmd RunAs)" {
    $env:ROMANOS_DEV_TEST = '1'
    try {
        foreach ($c in @('Start-romanOS-ControlCenter.cmd', 'Start-romanOS-Studio.cmd')) {
            $fp = Join-Path $repoRoot $c
            $b  = [System.IO.File]::ReadAllBytes($fp)
            if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return $false }
            $txt = [System.IO.File]::ReadAllText($fp)
            $bareLf = ([regex]::Matches($txt, "(?<!`r)`n")).Count
            if ($bareLf -gt 0) { return $false }
            if ($txt -notmatch '-STA' -or $txt -notmatch '-WindowStyle\s+Hidden') { return $false }
            if ($txt -match "Start-Process\s+'%~f0'\s+-Verb\s+RunAs") { return $false }
            $out = (& cmd.exe /c "`"$fp`"" 2>&1) -join ' '
            if ($LASTEXITCODE -ne 0 -or $out -notmatch '\\scripts\\App\\') { return $false }
        }
        return $true
    } finally {
        Remove-Item Env:ROMANOS_DEV_TEST -ErrorAction SilentlyContinue
    }
}

# ==============================================================================
# PERMANENT AST PARAMETER-BINDING & VALIDATESET AUDITOR (Anti-Drift Guard)
# ==============================================================================
function Get-RomanOSScriptParamCatalog {
    param([string]$RootPath)
    $catalog = @{}
    $commonParams = @('Verbose','Debug','ErrorAction','WarningAction','InformationAction','ErrorVariable','WarningVariable','InformationVariable','OutVariable','OutBuffer','PipelineVariable')
    $dirs = @(
        (Join-Path $RootPath 'scripts\Modules'),
        (Join-Path $RootPath 'scripts\Builder'),
        (Join-Path $RootPath 'scripts\Testing'),
        (Join-Path $RootPath 'scripts\Testing\HyperV')
    )
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in (Get-ChildItem -LiteralPath $d -Filter '*.ps1' -File)) {
            $tok = $null; $err = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
            $paramNames = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
            $validateSets = @{}
            foreach ($cp in $commonParams) { [void]$paramNames.Add($cp) }
            if ($ast.ParamBlock) {
                foreach ($attr in $ast.ParamBlock.Attributes) {
                    if ($attr.TypeName.Name -eq 'CmdletBinding') {
                        foreach ($na in $attr.NamedArguments) {
                            if ($na.ArgumentName -eq 'SupportsShouldProcess') {
                                [void]$paramNames.Add('WhatIf')
                                [void]$paramNames.Add('Confirm')
                            }
                        }
                    }
                }
                foreach ($p in $ast.ParamBlock.Parameters) {
                    $pName = $p.Name.VariablePath.UserPath
                    [void]$paramNames.Add($pName)
                    $vset = @()
                    $aliases = @()
                    foreach ($pa in $p.Attributes) {
                        if ($pa.TypeName.Name -eq 'Alias') {
                            foreach ($arg in $pa.PositionalArguments) {
                                $al = $arg.Extent.Text.Trim("'`"")
                                [void]$paramNames.Add($al)
                                $aliases += $al
                            }
                        } elseif ($pa.TypeName.Name -eq 'ValidateSet') {
                            foreach ($arg in $pa.PositionalArguments) {
                                $vset += $arg.Extent.Text.Trim("'`"")
                            }
                        }
                    }
                    if ($vset.Count -gt 0) {
                        $validateSets[$pName.ToLowerInvariant()] = $vset
                        foreach ($al in $aliases) { $validateSets[$al.ToLowerInvariant()] = $vset }
                    }
                }
            }
            $catalog[$f.Name] = [PSCustomObject]@{
                FullName     = $f.FullName
                Params       = $paramNames
                ValidateSets = $validateSets
            }
        }
    }
    return $catalog
}

function Test-RomanOSCliArgString {
    param(
        [string]$ScriptName,
        [string]$ArgString,
        [hashtable]$Catalog,
        [string]$ContextLabel
    )
    $issues = New-Object 'System.Collections.Generic.List[string]'
    if (-not $Catalog.ContainsKey($ScriptName)) {
        $issues.Add("$ContextLabel -> target script '$ScriptName' does not exist in canonical catalog")
        return $issues
    }
    if ([string]::IsNullOrWhiteSpace($ArgString)) { return $issues }
    $meta = $Catalog[$ScriptName]
    $matches = [regex]::Matches($ArgString, '(?:^|\s)-([A-Za-z][A-Za-z0-9_]*)(?::[^\s]+)?(?:\s+([^\s-]+))?')
    foreach ($m in $matches) {
        $pName = $m.Groups[1].Value
        if (-not $meta.Params.Contains($pName)) {
            $issues.Add("$ContextLabel -> $ScriptName does NOT define parameter -$pName (args: $ArgString)")
            continue
        }
        $valToken = $m.Groups[2].Value
        $key = $pName.ToLowerInvariant()
        if ($meta.ValidateSets.ContainsKey($key) -and -not [string]::IsNullOrWhiteSpace($valToken)) {
            $cleanVal = $valToken.Trim("'`",;")
            if ($cleanVal -notmatch '[\$`\{\}\(\)\[\]]') {
                $allowed = $meta.ValidateSets[$key]
                $matched = $false
                foreach ($av in $allowed) {
                    if ($av -ieq $cleanVal) { $matched = $true; break }
                }
                if (-not $matched) {
                    $issues.Add("$ContextLabel -> $ScriptName -$pName '$cleanVal' is NOT in ValidateSet($($allowed -join ', '))")
                }
            }
        }
    }
    return $issues
}

$script:ParamCatalog = Get-RomanOSScriptParamCatalog -RootPath $repoRoot

Assert-GuiContract "ControlCenter.ps1 : 100% of button handlers bind valid AST parameters & ValidateSet values" {
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($ccPath, [ref]$tok, [ref]$err)
    $allIssues = New-Object 'System.Collections.Generic.List[string]'
    $checkedInvocations = 0

    $cmds = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)
    foreach ($cmd in $cmds) {
        $cmdName = $cmd.GetCommandName()
        $lineNum = $cmd.Extent.StartLineNumber

        if ($cmdName -eq 'Invoke-ControlCenterTool') {
            $scriptName = $null
            $argExpr = $null
            $elems = $cmd.CommandElements
            for ($i = 1; $i -lt $elems.Count; $i++) {
                if ($elems[$i] -is [System.Management.Automation.Language.CommandParameterAst]) {
                    $pn = $elems[$i].ParameterName
                    if ($pn -eq 'ScriptName' -and ($i + 1) -lt $elems.Count) {
                        $scriptName = $elems[$i + 1].Extent.Text.Trim("'`"")
                    } elseif ($pn -eq 'Arguments' -and ($i + 1) -lt $elems.Count) {
                        $argExpr = $elems[$i + 1]
                    }
                }
            }
            if ($scriptName -and $scriptName -notmatch '^\$') {
                $checkedInvocations++
                $argText = ''
                if ($argExpr -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                    $argText = $argExpr.Value
                } elseif ($argExpr -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
                    $argText = $argExpr.Value
                } elseif ($argExpr -is [System.Management.Automation.Language.VariableExpressionAst]) {
                    # Collect all string fragments assigned/appended to this variable inside enclosing ScriptBlock
                    $varName = $argExpr.VariablePath.UserPath
                    $parentSb = $cmd.Parent
                    while ($parentSb -and $parentSb -isnot [System.Management.Automation.Language.ScriptBlockAst]) {
                        $parentSb = $parentSb.Parent
                    }
                    if ($parentSb) {
                        $sbTxt = $parentSb.Extent.Text
                        $frags = [regex]::Matches($sbTxt, '(?m)\$' + [regex]::Escape($varName) + '\s*\+?=\s*["'']([^"'']+)["'']')
                        $parts = @()
                        foreach ($fr in $frags) { $parts += $fr.Groups[1].Value }
                        $argText = ($parts -join ' ')
                    }
                }
                foreach ($iss in (Test-RomanOSCliArgString -ScriptName $scriptName -ArgString $argText -Catalog $script:ParamCatalog -ContextLabel "ControlCenter.ps1:L$lineNum")) {
                    $allIssues.Add($iss)
                }
            }
        } elseif ($cmdName -in @('Start-ControlCenterTask', 'Start-Process')) {
            $extent = $cmd.Extent.Text
            if ($extent -match '-File\s+`?"?\$tool`?"?\s*(.*)') {
                $tail = $Matches[1] -replace '["`'']\s*$', ''
                $parentSb = $cmd.Parent
                while ($parentSb -and $parentSb -isnot [System.Management.Automation.Language.ScriptBlockAst]) {
                    $parentSb = $parentSb.Parent
                }
                if ($parentSb -and $parentSb.Extent.Text -match 'Resolve-ToolScript\s+["'']([^"'']+\.ps1)["'']') {
                    $resolvedScript = $Matches[1]
                    $checkedInvocations++
                    # Strip PowerShell host flags before -File and keep arguments after $tool
                    $cleanTail = ($tail -replace '\s*-TaskTitle\s+.*$', '') -replace '\s*-UseSTA.*$', ''
                    $cleanTail = $cleanTail.TrimEnd('"', "'", '`', ' ')
                    foreach ($iss in (Test-RomanOSCliArgString -ScriptName $resolvedScript -ArgString $cleanTail -Catalog $script:ParamCatalog -ContextLabel "ControlCenter.ps1:L$lineNum")) {
                        $allIssues.Add($iss)
                    }
                }
            }
        }
    }

    if ($allIssues.Count -gt 0) {
        throw ("Parameter binding mismatches ($($allIssues.Count)): " + ($allIssues -join ' | '))
    }
    return ($checkedInvocations -ge 45)
}

Assert-GuiContract "Studio.ps1 : 100% of subprocess handlers bind valid AST parameters & ValidateSet values" {
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($stPath, [ref]$tok, [ref]$err)
    $allIssues = New-Object 'System.Collections.Generic.List[string]'
    $checkedInvocations = 0

    $sbs = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.ScriptBlockAst] -and $null -ne $n.Parent }, $true)
    foreach ($sb in $sbs) {
        $txt = $sb.Extent.Text
        if ($txt -match '\$(?:builderPath|scriptEngine|optEngine)\s*=\s*Join-Path\s+\$PSScriptRoot\s+["'']\.\.\\([^"'']+\.ps1)["'']') {
            $relScript = $Matches[1]
            $fullScript = Join-Path (Join-Path $repoRoot 'scripts') $relScript
            $scriptLeaf = Split-Path -Leaf $fullScript
            $lineNum = $sb.Extent.StartLineNumber
            if (-not (Test-Path -LiteralPath $fullScript)) {
                $allIssues.Add("Studio.ps1:L$lineNum -> missing target script '$relScript'")
                continue
            }
            $invMatches = [regex]::Matches($txt, '&\s+''\$escaped(?:Builder|Engine)''([^*}"]+)')
            foreach ($im in $invMatches) {
                $checkedInvocations++
                $argPart = $im.Groups[1].Value.Trim()
                foreach ($iss in (Test-RomanOSCliArgString -ScriptName $scriptLeaf -ArgString $argPart -Catalog $script:ParamCatalog -ContextLabel "Studio.ps1:L$lineNum")) {
                    $allIssues.Add($iss)
                }
            }
            $directMatches = [regex]::Matches($txt, '&\s+\$optEngine([^\r\n]+)')
            foreach ($dm in $directMatches) {
                $checkedInvocations++
                $argPart = $dm.Groups[1].Value.Trim()
                foreach ($iss in (Test-RomanOSCliArgString -ScriptName $scriptLeaf -ArgString $argPart -Catalog $script:ParamCatalog -ContextLabel "Studio.ps1:L$lineNum")) {
                    $allIssues.Add($iss)
                }
            }
        }
    }

    if ($allIssues.Count -gt 0) {
        throw ("Studio parameter binding mismatches ($($allIssues.Count)): " + ($allIssues -join ' | '))
    }
    return ($checkedInvocations -ge 8)
}

Assert-GuiContract "Live Smoke: Invoke-RomanOSNetwork.ps1 (TestDNS, Get-RomanOSCurrentDns) & Get-RomanOSNetworkOffloadCaps flat objects" {
    . (Join-Path $repoRoot 'scripts\Core\RomanOS.Hardware.ps1')
    $nics = @(Get-RomanOSNetworkOffloadCaps)
    if ($nics.Count -gt 0 -and ($nics[0] -is [System.Array])) { return $false }

    $netMod = Join-Path $repoRoot 'scripts\Modules\Invoke-RomanOSNetwork.ps1'
    $cliOut = (& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $netMod -Action TestDNS -Unattended 2>&1) -join "`n"
    if ($LASTEXITCODE -ne 0 -or $cliOut -notmatch 'DNS LATENCY BENCHMARK' -or $cliOut -notmatch 'ms') { return $false }
    $rows = @(& $netMod -Action TestDNS -Unattended -Quiet -PassThru)
    if ($rows.Count -lt 1) { return $false }
    . $netMod -Action Audit -Unattended -Quiet | Out-Null
    $fnOk = ($null -ne (Get-Command 'Get-RomanOSCurrentDns' -ErrorAction SilentlyContinue)) -and
            ($null -ne (Get-Command 'Test-RomanOSDnsLatency' -ErrorAction SilentlyContinue)) -and
            ($null -ne (Get-Command 'Set-RomanOSDnsServer' -ErrorAction SilentlyContinue))
    $currDns = @(Get-RomanOSCurrentDns)
    return ($fnOk -and ($currDns.Count -eq 0 -or $null -ne $currDns[0].InterfaceAlias))
}

Assert-GuiContract "ControlCenter.ps1 : Full cold PS 5.1 -STA runtime boot to ShowDialog() populates live UI controls cleanly" {
    $raw = [System.IO.File]::ReadAllText($ccPath, [System.Text.Encoding]::UTF8)
    $probeSnippet = @'
$netLbl = $window.FindName('lblNetOffloadInfo').Text
$dnsLbl = $window.FindName('lblCurrentDns').Text
$wuLbl  = $window.FindName('btnHelperWU').Content
Write-Output "BOOT_PROBE|NET=$netLbl|DNS=$dnsLbl|WU=$wuLbl"
$window.Close()
'@
    $bootScript = $raw -replace '\[void\]\$window\.ShowDialog\(\)', $probeSnippet
    $tmpBoot = Join-Path (Split-Path -Parent $ccPath) '_contract_boot_probe.ps1'
    try {
        [System.IO.File]::WriteAllText($tmpBoot, $bootScript, (New-Object System.Text.UTF8Encoding($true)))
        $out = (& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -File $tmpBoot -SkipElevation 2>&1) -join "`n"
        if ($LASTEXITCODE -ne 0) { return $false }
        if ($out -notmatch 'BOOT_PROBE\|NET=([^|]+)\|DNS=([^|]+)\|WU=([^\r\n]+)') { return $false }
        $netVal = $Matches[1]; $dnsVal = $Matches[2]; $wuVal = $Matches[3]
        return ($netVal -notmatch 'System\.Object\[\]' -and $dnsVal -notmatch 'Cargando|Consultando' -and $wuVal -match 'Activo|Pausado')
    } finally {
        Remove-Item -LiteralPath $tmpBoot -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "`nResult: $($script:Passed) PASS | $($script:Failed) FAIL" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
