# Compatibility shim (romanOS v4.0 - PLAN-0168). Delegates cleanly to romanOS.ps1 (0 HTTP 404).
$localTarget = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'romanOS.ps1' } else { '' }
if ($localTarget -and (Test-Path -LiteralPath $localTarget)) { & $localTarget @args; return }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
$code = Invoke-RestMethod 'https://raw.githubusercontent.com/romanOSlinux/OptimizedISO/main/romanOS.ps1'; Invoke-Expression ($code.TrimStart([char]0xFEFF))
