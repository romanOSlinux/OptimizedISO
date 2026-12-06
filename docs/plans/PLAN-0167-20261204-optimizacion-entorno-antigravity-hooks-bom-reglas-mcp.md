# PLAN-0167 — Optimización Integral del Entorno Antigravity 2.0: Blindaje Automático UTF-8 BOM, Hooks Node.js de Baja Latencia, Saneamiento de Reglas y Alineación MCP

- **ID:** `PLAN-0167`
- **Fecha:** `2026-12-04`
- **Estado:** `COMPLETADO`
- **Rama:** `main`

---

## 1. Diagnóstico y Causa Raíz Medida Empíricamente

1. **Corrupción Silenciosa Post-Edición / Post-Commit del UTF-8 BOM:**
   - Las herramientas nativas `edit_file` y `write_file` escriben en UTF-8 sin BOM, y el IDE volcaba buffers en disco sin BOM (verificado en los 11 archivos `.ps1` que perdieron `0xEF 0xBB 0xBF` 26s después del commit `eb423a2`, provocando `150` errores AST en Windows PowerShell 5.1).
   - `Test-PreFlightEnvironment.ps1` carecía de compuerta BOM, reportando un falso verde (`100% PASS`) mientras `Invoke-RomanOSHarness.ps1 -Fast` fallaba (`60%`).
2. **Hook `PostToolUse` Fuera de Especificación y de Alta Latencia (`.agents/hooks.json`):**
   - Ejecutaba `powershell.exe ... Test-GitWorkspaceHygiene.ps1` tras cada `run_command` (~400–600 ms de arranque frío) e imprimía texto plano en `stdout` en vez del objeto JSON vacío `{}` exigido por la especificación oficial de Antigravity 2.0 (`docs/hooks.md`), sin cubrir `edit_file|write_file`.
3. **Desalineación de Servidores MCP y Plugin `romanos-core`:**
   - `Test-PreFlightEnvironment.ps1` verificaba la ruta heredada `~/.gemini/antigravity-ide/mcp` en lugar del directorio activo de esquemas lazy-loaded `~/.gemini/antigravity/mcp/romanos-core_*`.
   - `~/.gemini/config/mcp_config.json` tenía `0 bytes` (JSON inválido) y `config.json` carecía de permisos pre-aprobados para el prefijo `romanos-core_*`.
   - `.agents/plugins/romanos-core/plugin.json` incluía una propiedad `"skills"` ajena al esquema oficial de plugins de Antigravity.
4. **Duplicación de Reglas y Nombres de Herramientas Heredados:**
   - `.agents/rules/user_global.md` y `~/.gemini/config/rules/user_global.md` tenían el mismo hash SHA-256 (`E05BA559...`), inyectándose por duplicado en cada turno.
   - `AGENTS.md` y `GOVERNANCE-MATRIX.md` referenciaban herramientas de otro entorno (`grep_search`, `read_url_content`) en vez de las herramientas reales de Antigravity 2.0.

---

## 2. Bloques de Implementación

1. **Bloque 1 (Blindaje Automático UTF-8 BOM en 3 Capas):**
   - Creación de `.editorconfig`, `.gitattributes` y `.vscode/settings.json` local.
   - Creación de `.agents/scripts/post-tool-guard.js` y actualización de `.agents/hooks.json` para auto-reparar BOM/No-BOM en `< 5 ms` tras cualquier `edit_file` o `write_file` (respetando la excepción ASCII sin BOM de `Lanzar-romanOS.ps1` y `.cmd`/`.bat`), y auditar binarios pesados solo en `git add`/`git commit` devolviendo `{}` estricto por `stdout`.
2. **Bloque 2 (Alineación MCP Antigravity 2.0 y Compuerta Real en `Test-PreFlightEnvironment.ps1`):**
   - Saneamiento de `.agents/plugins/romanos-core/plugin.json`, `~/.gemini/config/mcp_config.json` y permisos MCP en `~/.gemini/config/config.json`.
   - Incorporación en `Test-PreFlightEnvironment.ps1` de la auditoría en vivo de codificación BOM/No-BOM y detección de herramientas MCP lazy-loaded (`romanos-core_fetch`, `romanos-core_github`, `romanos-core_memory`).
3. **Bloque 3 (Desduplicación Normativa y Sincronización de Herramientas Reales):**
   - Eliminación de `.agents/rules/user_global.md` (conservando la regla global única en `~/.gemini/config/rules/user_global.md`).
   - Actualización de `.agents/AGENTS.md`, `.agents/GOVERNANCE-MATRIX.md` y `~/.gemini/config/rules/transparency-contract.md` con los nombres reales de herramientas y servidores MCP de Antigravity 2.0.
4. **Bloque 4 (Pruebas Visibles y Certificación Integral):**
   - Prueba empírica en vivo de auto-curación BOM sobre `.ps1` y `.cmd` sin intervención manual, benchmark de latencia del hook, registro en `romanos-core_memory` y ejecución completa de `Invoke-RomanOSHarness.ps1`, `Test-FunctionalContracts.ps1` y `Test-OptimizedISO-v2.ps1`.
