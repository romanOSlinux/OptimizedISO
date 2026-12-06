<#
.SYNOPSIS
    romanOS Core - Sysinternals Observability & Driver Verification Engine (RomanOS.Sysinternals.ps1)

.DESCRIPTION
    High-level wrappers for official Microsoft Sysinternals binaries stored in tools\sysinternals\:
    - sigcheck64.exe: Authenticode / WHQL signature verification for drivers and binaries.
    - autorunsc64.exe: Forensic audit of autostart entries, services, and persistence hooks.
    - Coreinfo64.exe: CPU topology, cache hierarchy, and microarchitecture ISA inspection.
    100% English ASCII source code. Compatible with Windows PowerShell 5.1 and 7+.
#>

$global:RomanOS_Sysinternals_Engine_Loaded = $true

function Get-SysinternalsToolPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ToolName
    )

    if (-not $ToolName.EndsWith('.exe', [System.StringComparison]::OrdinalIgnoreCase)) {
        $ToolName = "$ToolName.exe"
    }

    # 1. Canonical project tools directory
    $projectToolsPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "tools\sysinternals\$ToolName"
    if (Test-Path -LiteralPath $projectToolsPath) {
        return (Resolve-Path -LiteralPath $projectToolsPath).Path
    }

    # 2. Deployed ISO setup tools path
    $fixedPath = Join-Path $env:SystemRoot "Setup\tools\sysinternals\$ToolName"
    if (Test-Path -LiteralPath $fixedPath) {
        return $fixedPath
    }

    # 3. System PATH fallback
    $cmd = Get-Command $ToolName -ErrorAction SilentlyContinue
    if ($cmd) {
        return $cmd.Source
    }

    return $null
}

function Convert-SysinternalsBytesToString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [byte[]]$RawBytes
    )

    if ($null -eq $RawBytes -or $RawBytes.Length -eq 0) {
        return ""
    }

    # Detect UTF-16LE BOM (0xFF 0xFE) or UTF-16LE null-byte pattern
    if (($RawBytes.Length -ge 2 -and $RawBytes[0] -eq 0xFF -and $RawBytes[1] -eq 0xFE) -or
        ($RawBytes.Length -ge 4 -and $RawBytes[1] -eq 0x00 -and $RawBytes[3] -eq 0x00)) {
        $offset = if ($RawBytes[0] -eq 0xFF -and $RawBytes[1] -eq 0xFE) { 2 } else { 0 }
        return [System.Text.Encoding]::Unicode.GetString($RawBytes, $offset, $RawBytes.Length - $offset)
    }

    # Detect UTF-8 BOM (0xEF 0xBB 0xBF)
    if ($RawBytes.Length -ge 3 -and $RawBytes[0] -eq 0xEF -and $RawBytes[1] -eq 0xBB -and $RawBytes[2] -eq 0xBF) {
        return [System.Text.Encoding]::UTF8.GetString($RawBytes, 3, $RawBytes.Length - 3)
    }

    return [System.Text.Encoding]::UTF8.GetString($RawBytes)
}

function Test-DriverSignature {
    [CmdletBinding()]
    [Alias('Test-BinarySignatureWHQL')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [Alias('Path', 'TargetPath')]
        [string]$FilePath
    )

    if (-not (Test-Path -LiteralPath $FilePath)) {
        Write-Error "Specified file does not exist: $FilePath"
        return $null
    }

    $sigcheck = Get-SysinternalsToolPath -ToolName 'sigcheck64.exe'
    if (-not $sigcheck) {
        Write-Warning "sigcheck64.exe is not available in tools/sysinternals/."
        return $null
    }

    $tempOut = Join-Path $env:TEMP "sigcheck_out_$([guid]::NewGuid().ToString('N')).bin"
    try {
        $argsList = "-accepteula -nobanner -a -c `"$FilePath`""
        $null = Start-Process -FilePath $sigcheck -ArgumentList $argsList -NoNewWindow -Wait -PassThru -RedirectStandardOutput $tempOut

        if (Test-Path -LiteralPath $tempOut) {
            $rawBytes = [System.IO.File]::ReadAllBytes($tempOut)
            if ($rawBytes.Length -gt 2) {
                $text = Convert-SysinternalsBytesToString -RawBytes $rawBytes
                $csvData = $text | ConvertFrom-Csv -ErrorAction SilentlyContinue
                if ($csvData) {
                    $item = @($csvData)[0]
                    $isSigned = ($item.Verified -eq 'Signed')
                    return [PSCustomObject]@{
                        FilePath    = $FilePath
                        Verified    = $item.Verified
                        IsSigned    = $isSigned
                        Publisher   = $item.Publisher
                        Description = $item.Description
                        Product     = $item.Product
                        Version     = $item.'Product Version'
                        MachineType = $item.'Machine Type'
                        CatalogFile = $item.'Catalog file'
                        Signers     = $item.Signers
                    }
                }
            }
        }
    } finally {
        Remove-Item -LiteralPath $tempOut -Force -ErrorAction SilentlyContinue
    }

    return $null
}

function Get-SysinternalsAutoruns {
    [CmdletBinding()]
    param(
        [Parameter()]
        [ValidateSet('*', 's', 't', 'l', 'd', 'b')]
        [string]$Category = '*',

        [Parameter()]
        [switch]$HideMicrosoft
    )

    $autorunsc = Get-SysinternalsToolPath -ToolName 'autorunsc64.exe'
    if (-not $autorunsc) {
        Write-Warning "autorunsc64.exe is not available in tools/sysinternals/."
        return @()
    }

    $tempOut = Join-Path $env:TEMP "autoruns_out_$([guid]::NewGuid().ToString('N')).bin"
    try {
        $argList = @('-accepteula', '-nobanner', '-c', "-a $Category")
        if ($HideMicrosoft) {
            $argList += '-m'
        }

        $null = Start-Process -FilePath $autorunsc -ArgumentList ($argList -join ' ') -NoNewWindow -Wait -PassThru -RedirectStandardOutput $tempOut
        if (Test-Path -LiteralPath $tempOut) {
            $rawBytes = [System.IO.File]::ReadAllBytes($tempOut)
            if ($rawBytes.Length -gt 2) {
                $text = Convert-SysinternalsBytesToString -RawBytes $rawBytes
                $csv = $text | ConvertFrom-Csv -ErrorAction SilentlyContinue
                return @($csv)
            }
        }
    } finally {
        Remove-Item -LiteralPath $tempOut -Force -ErrorAction SilentlyContinue
    }

    return @()
}

function Get-CpuCoreTopology {
    [CmdletBinding()]
    [Alias('Get-CpuSiliconTopology')]
    param()

    $coreinfo = Get-SysinternalsToolPath -ToolName 'Coreinfo64.exe'
    if (-not $coreinfo) {
        Write-Warning "Coreinfo64.exe is not available in tools/sysinternals/."
        return $null
    }

    $tempOut = Join-Path $env:TEMP "coreinfo_out_$([guid]::NewGuid().ToString('N')).bin"
    try {
        $null = Start-Process -FilePath $coreinfo -ArgumentList '-accepteula -nobanner -f' -NoNewWindow -Wait -PassThru -RedirectStandardOutput $tempOut
        if (Test-Path -LiteralPath $tempOut) {
            $rawBytes = [System.IO.File]::ReadAllBytes($tempOut)
            if ($rawBytes.Length -gt 2) {
                $text = Convert-SysinternalsBytesToString -RawBytes $rawBytes
                $lines = $text -split "`r?`n"
                $flags = @{}
                foreach ($line in $lines) {
                    if ($line -match '^\s*([A-Za-z0-9_-]+)\s+(\*|-)\s+(.*)$') {
                        $feature = $matches[1].Trim()
                        $supported = ($matches[2] -eq '*')
                        $desc = $matches[3].Trim()
                        $flags[$feature] = [PSCustomObject]@{
                            Feature     = $feature
                            Supported   = $supported
                            Description = $desc
                        }
                    }
                }
                return $flags
            }
        }
    } finally {
        Remove-Item -LiteralPath $tempOut -Force -ErrorAction SilentlyContinue
    }

    return $null
}

Set-Alias -Name Test-BinarySignatureWHQL -Value Test-DriverSignature -ErrorAction SilentlyContinue
Set-Alias -Name Get-CpuSiliconTopology   -Value Get-CpuCoreTopology -ErrorAction SilentlyContinue

if ($ExecutionContext.SessionState.Module) {
    Export-ModuleMember -Function Get-SysinternalsToolPath, Test-DriverSignature, Get-SysinternalsAutoruns, Get-CpuCoreTopology -Alias Test-BinarySignatureWHQL, Get-CpuSiliconTopology -ErrorAction SilentlyContinue
}
