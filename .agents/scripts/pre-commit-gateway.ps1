$ErrorActionPreference = "Stop"

# Leer JSON desde stdin
$inputJson = $input | Out-String | ConvertFrom-Json

# Verificar si es run_command y contiene git commit
if ($inputJson.toolCall.name -eq "run_command") {
    $cmd = $inputJson.toolCall.args.CommandLine
    
    if ($cmd -match "git\s+commit") {
        Write-Error "Validando pre-commit (TestSuite y UTF-8-BOM)..." -ErrorAction SilentlyContinue
        
        # Ejecutar suite de pruebas
        $testScript = "$($inputJson.workspacePaths[0])\scripts\Testing\Test-OptimizedISO-v2.ps1"
        if (Test-Path $testScript) {
            & "powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $testScript
            $exitCode = $LASTEXITCODE
            
            if ($exitCode -ne 0) {
                $response = @{
                    decision = "deny"
                    reason = "Pruebas de Test-OptimizedISO-v2.ps1 fallaron. No se permite el commit."
                }
                $response | ConvertTo-Json -Depth 10 | Write-Output
                exit 0
            }
        }
        
        # Verificar codificación en scripts .ps1 modificados (respetando excepción Regla 4 para Lanzar-romanOS.ps1)
        $gitDiff = git diff --cached --name-only --diff-filter=ACM | Select-String "\.ps1$"
        foreach ($file in $gitDiff) {
            $filePath = "$($inputJson.workspacePaths[0])\$file"
            if (Test-Path $filePath) {
                $bytes = [System.IO.File]::ReadAllBytes($filePath)
                $leafName = Split-Path $filePath -Leaf
                $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
                if ($leafName -ieq "Lanzar-romanOS.ps1") {
                    $nonAscii = $false
                    foreach ($b in $bytes) { if ($b -gt 127) { $nonAscii = $true; break } }
                    if ($hasBom -or $nonAscii) {
                        $response = @{
                            decision = "deny"
                            reason = "El archivo $file debe ser ASCII puro sin BOM para compatibilidad irm|iex (Regla 4)."
                        }
                        $response | ConvertTo-Json -Depth 10 | Write-Output
                        exit 0
                    }
                } elseif (-not $hasBom) {
                    $response = @{
                        decision = "deny"
                        reason = "El archivo $file no tiene codificación UTF-8-BOM. Corrígelo antes de hacer commit."
                    }
                    $response | ConvertTo-Json -Depth 10 | Write-Output
                    exit 0
                }
            }
        }
    }
}

# Si todo está bien o no es git commit, permitimos
$response = @{
    decision = "allow"
}
$response | ConvertTo-Json -Depth 10 | Write-Output
exit 0
