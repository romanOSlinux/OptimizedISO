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

Assert-GuiContract "Start-romanOS-ControlCenter.cmd & Start-romanOS-Studio.cmd (No-BOM, -STA, resolves App/*)" {
    $env:ROMANOS_DEV_TEST = '1'
    try {
        foreach ($c in @('Start-romanOS-ControlCenter.cmd', 'Start-romanOS-Studio.cmd')) {
            $fp = Join-Path $repoRoot $c
            $b  = [System.IO.File]::ReadAllBytes($fp)
            if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return $false }
            $txt = [System.IO.File]::ReadAllText($fp)
            if ($txt -notmatch '-STA') { return $false }
            $out = (& cmd.exe /c "`"$fp`"" 2>&1) -join ' '
            if ($LASTEXITCODE -ne 0 -or $out -notmatch '\\scripts\\App\\') { return $false }
        }
        return $true
    } finally {
        Remove-Item Env:ROMANOS_DEV_TEST -ErrorAction SilentlyContinue
    }
}

Write-Host "`nResult: $($script:Passed) PASS | $($script:Failed) FAIL" -ForegroundColor $(if ($script:Failed -eq 0) { 'Green' } else { 'Red' })
exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
