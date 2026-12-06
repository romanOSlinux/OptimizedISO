<#
.SYNOPSIS
    romanOS Core - Bilingual Localization Engine (RomanOS.Locale.ps1)

.DESCRIPTION
    Provides decoupled internationalization (i18n) for romanOS GUIs and CLI tools
    using UTF-8 JSON dictionaries stored in locales\en-US.json and locales\es-ES.json.
    Supports automatic OS UI culture detection ($PSUICulture), persistent user
    preference (%LOCALAPPDATA%\romanOS\settings.json), live runtime language
    switching, dot-path lookups, format arguments, and strict key parity auditing.

    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

$global:RomanOS_Locale_Engine_Loaded = $true

if (-not $script:RomanOS_LocaleState) {
    $script:RomanOS_LocaleState = @{
        CurrentLocale = 'en-US'
        LocaleDir     = $null
        Catalog       = $null
        Fallback      = $null
        Initialized   = $false
    }
}

function Get-RomanOSLocaleDirectory {
    [CmdletBinding()]
    param(
        [string]$OverridePath = ''
    )

    if ($OverridePath -and (Test-Path -LiteralPath $OverridePath)) {
        return (Resolve-Path -LiteralPath $OverridePath).Path
    }

    $candidates = @()
    if ($PSScriptRoot) {
        $repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
        $candidates += (Join-Path $repoRoot 'locales')
        $candidates += (Join-Path (Split-Path -Parent $PSScriptRoot) 'locales')
        $candidates += (Join-Path $PSScriptRoot 'locales')
    }
    if ($env:SystemRoot) {
        $candidates += (Join-Path $env:SystemRoot 'Setup\Scripts\locales')
    }

    foreach ($dir in $candidates) {
        if ($dir -and (Test-Path -LiteralPath $dir)) {
            return (Resolve-Path -LiteralPath $dir).Path
        }
    }

    return $null
}

function Get-RomanOSSettingsFilePath {
    [CmdletBinding()]
    param()

    $baseDir = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { $env:TEMP }
    return (Join-Path (Join-Path $baseDir 'romanOS') 'settings.json')
}

function Read-RomanOSJsonFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Locale JSON file not found: $Path"
    }

    $rawText = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    return ($rawText | ConvertFrom-Json)
}

function Resolve-RomanOSPreferredLocale {
    [CmdletBinding()]
    param(
        [string]$Requested = 'auto'
    )

    if ($Requested -and $Requested -ne 'auto') {
        if ($Requested -match '^es') { return 'es-ES' }
        return 'en-US'
    }

    # 1. Check persisted user preference if available
    $settingsPath = Get-RomanOSSettingsFilePath
    if (Test-Path -LiteralPath $settingsPath) {
        try {
            $settings = Read-RomanOSJsonFile -Path $settingsPath
            if ($settings -and $settings.language) {
                if ("$($settings.language)" -match '^es') { return 'es-ES' }
                if ("$($settings.language)" -match '^en') { return 'en-US' }
            }
        } catch {
            Write-Warning "[RomanOS.Locale] Failed to read user settings '$settingsPath': $($_.Exception.Message). Falling back to OS UI culture."
        }
    }

    # 2. Detect OS UI culture
    $cultureName = ''
    try {
        if ($PSUICulture) {
            $cultureName = "$PSUICulture"
        } else {
            $cultureName = [System.Globalization.CultureInfo]::CurrentUICulture.Name
        }
    } catch {
        Write-Warning "[RomanOS.Locale] Failed to query OS UI culture: $($_.Exception.Message). Falling back to en-US."
        $cultureName = 'en-US'
    }

    if ($cultureName -match '^es') {
        return 'es-ES'
    }

    return 'en-US'
}

function Initialize-RomanOSLocale {
    [CmdletBinding()]
    param(
        [ValidateSet('auto', 'en-US', 'es-ES', 'en', 'es')]
        [string]$Language = 'auto',
        [string]$LocaleDir = ''
    )

    $resolvedDir = Get-RomanOSLocaleDirectory -OverridePath $LocaleDir
    if (-not $resolvedDir) {
        throw "Unable to locate romanOS locales directory."
    }

    $targetLocale = Resolve-RomanOSPreferredLocale -Requested $Language
    $fallbackPath = Join-Path $resolvedDir 'en-US.json'
    $targetPath   = Join-Path $resolvedDir "$targetLocale.json"

    if (-not (Test-Path -LiteralPath $fallbackPath)) {
        throw "Required base locale dictionary missing: $fallbackPath"
    }

    $fallbackCatalog = Read-RomanOSJsonFile -Path $fallbackPath
    $activeCatalog   = if (Test-Path -LiteralPath $targetPath) {
        if ($targetLocale -eq 'en-US') { $fallbackCatalog } else { Read-RomanOSJsonFile -Path $targetPath }
    } else {
        Write-Warning "[RomanOS.Locale] Locale '$targetLocale' not found at '$targetPath'. Falling back to en-US."
        $targetLocale = 'en-US'
        $fallbackCatalog
    }

    $script:RomanOS_LocaleState.CurrentLocale = $targetLocale
    $script:RomanOS_LocaleState.LocaleDir     = $resolvedDir
    $script:RomanOS_LocaleState.Fallback      = $fallbackCatalog
    $script:RomanOS_LocaleState.Catalog       = $activeCatalog
    $script:RomanOS_LocaleState.Initialized   = $true

    return $targetLocale
}

function Set-RomanOSLocale {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('en-US', 'es-ES', 'en', 'es')]
        [string]$Language,
        [switch]$Persist,
        [string]$LocaleDir = ''
    )

    $dirToUse = if ($LocaleDir) { $LocaleDir } elseif ($script:RomanOS_LocaleState.LocaleDir) { $script:RomanOS_LocaleState.LocaleDir } else { '' }
    $activeLocale = Initialize-RomanOSLocale -Language $Language -LocaleDir $dirToUse

    if ($Persist) {
        $settingsPath = Get-RomanOSSettingsFilePath
        try {
            $parentDir = Split-Path -Parent $settingsPath
            if (-not (Test-Path -LiteralPath $parentDir)) {
                New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
            }

            $existing = @{}
            if (Test-Path -LiteralPath $settingsPath) {
                $parsed = Read-RomanOSJsonFile -Path $settingsPath
                foreach ($prop in $parsed.PSObject.Properties) {
                    $existing[$prop.Name] = $prop.Value
                }
            }
            $existing['language'] = $activeLocale
            $existing['updatedAt'] = (Get-Date).ToString('o')

            $jsonOut = $existing | ConvertTo-Json -Depth 4
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($settingsPath, $jsonOut, $utf8NoBom)
        } catch {
            Write-Warning "[RomanOS.Locale] Failed to persist language preference to '$settingsPath': $($_.Exception.Message). Runtime switch remains active."
        }
    }

    return $activeLocale
}

function Get-RomanOSCurrentLocale {
    [CmdletBinding()]
    param()

    if (-not $script:RomanOS_LocaleState.Initialized) {
        $null = Initialize-RomanOSLocale -Language 'auto'
    }
    return $script:RomanOS_LocaleState.CurrentLocale
}

function Get-RomanOSAvailableLocales {
    [CmdletBinding()]
    param(
        [string]$LocaleDir = ''
    )

    $dir = Get-RomanOSLocaleDirectory -OverridePath $LocaleDir
    if (-not $dir) { return @() }

    $results = @()
    foreach ($file in (Get-ChildItem -LiteralPath $dir -Filter '*.json' -File | Sort-Object Name)) {
        try {
            $doc = Read-RomanOSJsonFile -Path $file.FullName
            if ($doc.meta -and $doc.meta.code) {
                $results += [PSCustomObject]@{
                    Code       = $doc.meta.code
                    ShortCode  = $doc.meta.shortCode
                    Name       = $doc.meta.name
                    NativeName = $doc.meta.nativeName
                    FilePath   = $file.FullName
                }
            }
        } catch {
            Write-Warning "[RomanOS.Locale] Skipping invalid locale file '$($file.FullName)': $($_.Exception.Message)"
        }
    }

    return $results
}

function Resolve-RomanOSDotKey {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $RootObject,
        [Parameter(Mandatory = $true)]
        [string]$Key
    )

    $current = $RootObject
    foreach ($segment in ($Key -split '\.')) {
        if ($null -eq $current) { return $null }
        $prop = $current.PSObject.Properties[$segment]
        if ($null -eq $prop) { return $null }
        $current = $prop.Value
    }

    return $current
}

function Get-RomanOSText {
    [CmdletBinding()]
    [Alias('Get-LocaleText')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Key,
        [Parameter(Position = 1)]
        [object[]]$Args = @(),
        [string]$Default = ''
    )

    if (-not $script:RomanOS_LocaleState.Initialized) {
        try {
            $null = Initialize-RomanOSLocale -Language 'auto'
        } catch {
            Write-Warning "[RomanOS.Locale] Initialization failed on lookup '$Key': $($_.Exception.Message). Returning fallback value."
            if ($Default) { return $Default }
            return $Key
        }
    }

    $value = Resolve-RomanOSDotKey -RootObject $script:RomanOS_LocaleState.Catalog -Key $Key
    if ($null -eq $value -and $script:RomanOS_LocaleState.Fallback) {
        $value = Resolve-RomanOSDotKey -RootObject $script:RomanOS_LocaleState.Fallback -Key $Key
    }

    if ($null -eq $value) {
        if ($Default) { return $Default }
        return $Key
    }

    $text = "$value"
    if ($Args -and $Args.Count -gt 0) {
        try {
            $text = [string]::Format($text, $Args)
        } catch {
            Write-Warning "[RomanOS.Locale] Format argument mismatch for key '$Key': $($_.Exception.Message). Returning unformatted string."
        }
    }

    return $text
}

function Get-RomanOSLocaleFlatKeys {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Node,
        [string]$Prefix = ''
    )

    $keys = New-Object System.Collections.ArrayList
    foreach ($prop in $Node.PSObject.Properties) {
        $fullKey = if ($Prefix) { "$Prefix.$($prop.Name)" } else { $prop.Name }
        if ($prop.Value -is [PSCustomObject]) {
            foreach ($child in (Get-RomanOSLocaleFlatKeys -Node $prop.Value -Prefix $fullKey)) {
                $null = $keys.Add($child)
            }
        } else {
            $null = $keys.Add($fullKey)
        }
    }
    return @($keys)
}

function Test-RomanOSLocaleParity {
    [CmdletBinding()]
    param(
        [string]$LocaleDir = ''
    )

    $dir = Get-RomanOSLocaleDirectory -OverridePath $LocaleDir
    if (-not $dir) {
        throw "Locale directory not found."
    }

    $basePath = Join-Path $dir 'en-US.json'
    $esPath   = Join-Path $dir 'es-ES.json'
    $enObj    = Read-RomanOSJsonFile -Path $basePath
    $esObj    = Read-RomanOSJsonFile -Path $esPath

    $enKeys = @(Get-RomanOSLocaleFlatKeys -Node $enObj | Sort-Object)
    $esKeys = @(Get-RomanOSLocaleFlatKeys -Node $esObj | Sort-Object)

    $missingInEs = @($enKeys | Where-Object { $esKeys -notcontains $_ })
    $extraInEs   = @($esKeys | Where-Object { $enKeys -notcontains $_ })

    return [PSCustomObject]@{
        IsValid     = ($missingInEs.Count -eq 0 -and $extraInEs.Count -eq 0 -and $enKeys.Count -gt 0)
        BaseKeyCount = $enKeys.Count
        EsKeyCount   = $esKeys.Count
        MissingInEs  = $missingInEs
        ExtraInEs    = $extraInEs
    }
}

Set-Alias -Name Get-LocaleText -Value Get-RomanOSText -ErrorAction SilentlyContinue

if ($ExecutionContext.SessionState.Module) {
    Export-ModuleMember -Function Get-RomanOSLocaleDirectory, Initialize-RomanOSLocale, Set-RomanOSLocale, Get-RomanOSCurrentLocale, Get-RomanOSAvailableLocales, Get-RomanOSText, Test-RomanOSLocaleParity -Alias Get-LocaleText -ErrorAction SilentlyContinue
}
