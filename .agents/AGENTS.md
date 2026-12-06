# Reglas Estrictas del Agente (.agents/AGENTS.md)

> **MARCO DE GOBERNANZA OPERATIVA VINCULANTE (Agentic OS):**  
> Todo flujo de trabajo en este repositorio está subordinado a [`.agents/GOVERNANCE-MATRIX.md`](GOVERNANCE-MATRIX.md) y [`CONSTRAINTS.md`](../CONSTRAINTS.md).  
> El agente debe clasificar cada tarea en su fase (`DEFINE` → `PLAN` → `BUILD` → `VERIFY` → `REVIEW` → `SHIP`) y activar los Servidores MCP, Skills y Binarios de `tools/` asignados obligatoriamente.

---

## 0. Git como Fuente de Verdad y Trazabilidad Obligatoria
- **Paso Cero Obligatorio:** Antes de proponer o modificar cualquier archivo, ejecutar e inspeccionar:
  1. `git status`
  2. `git log -n 5 --oneline`
  3. `git diff`
- **Trazabilidad y Detección de Regresiones:** Cuando una prueba falle, usar `git diff` contra el último commit estable para aislar la causa raíz con exactitud matemática.
- **Commits Atómicos y Rollback Seguro:** Registrar un commit descriptivo tras verificar cada hito. Ante regresión crítica, usar `git restore` / `git checkout` / `git revert`.
- **Protección Anti-Bucle en Git:** Ejecutar comandos Git largos (`git commit`, `git fetch`, `git push`) con aviso previo, modo no interactivo (`GIT_TERMINAL_PROMPT=0`, `--no-pager`) y supervisión por Watchdog Timer (`schedule`).

## 1. Conciencia Estricta del Entorno (Windows vs. Linux Host)
- **Host Windows (`$IsWindows = $true`):** Utilizar PowerShell nativo (5.1 / 7+), DISM (`dism.exe`), Windows ADK (`oscdimg.exe`), y Hyper-V para compilación y validación.
- **Host Linux:** Recordar que el entorno de destino es Windows 11. No ejecutar comandos nativos de Windows sin aclarar su requerimiento.

## 2. Verificación e Investigación Rigurosa (Cero Suposiciones)
- **Prohibido afirmar certeza sin prueba:** Nunca declarar un script, XML o configuración "100% verificado" solo por lectura visual.
- **Investigación activa en fuentes oficiales:** Antes de asegurar que una clave de registro, flag CLI (`oscdimg`, `dism`, `wimlib`) o directiva XML funciona en Windows 11 (24H2/25H2/26H2), verificar en documentación oficial de Microsoft Learn, Intel, AMD o estándares RFC/WDDM.
- **Transparencia:** Distinguir explícitamente qué partes han sido comprobadas empíricamente en vivo y cuáles mediante simulación en memoria (`-WhatIf` / Mocks).

## 3. Protocolo de Auditoría y Corrección de Código
- **Un intento informado:** Entender el contexto completo y las fuentes antes de editar.
- **Explicidad:** Detallar qué problema técnico resuelve cada modificación y su fuente oficial.

## 4. Estandarización de Codificación y Validación en Windows PowerShell 5.1
- **Scripts PowerShell (`.ps1`, `.psm1`, `.psd1`):** DEBEN guardarse estrictamente en **UTF-8 con BOM (`0xEF, 0xBB, 0xBF`)**. Prohibido UTF-8 sin BOM porque Windows PowerShell 5.1 cae en ANSI (Windows-1252), corrompiendo acentos, símbolos y comillas.
  - *Excepción Arquitectónica para Bootstrappers Web 1-Liner (`irm ... | iex`):* `Lanzar-romanOS.ps1` DEBE guardarse en **UTF-8 sin BOM (puro ASCII, bytes `<= 127`)**, ya que en PS 5.1 `Invoke-RestMethod` entrega el BOM HTTP como `\uFEFF`, provocando fallo sintáctico en `Invoke-Expression` (`iex`).
- **Scripts Batch (`.cmd`, `.bat`):** ESTRICTAMENTE PROHIBIDO el BOM (`UTF-8 No-BOM` o `ANSI`), pues `cmd.exe` interpreta `0xEF 0xBB 0xBF` como comando inválido (`ï»¿@echo`).
- **Validación en Runtime de Destino (Windows PowerShell 5.1):**
  1. Prohibido asumir compatibilidad solo por PowerShell 7 (`pwsh`).
  2. Probar en frío contra `& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass`.
  3. Verificar 0 errores `ParserError` / `ParseException`.
- **Soporte Gráfico STA Obligatorio:** Todo lanzador `.cmd`, tarea programada o acceso directo que invoque GUI WPF/Forms u `Out-GridView` DEBE incluir `-STA`.

## 5. Trazabilidad de Planes de Implementación
- **Almacenamiento en Git:** Todo plan DEBE guardarse en `docs/plans/PLAN-<NNNN>-<YYYYMMDD>-<slug>.md` y registrarse en `docs/plans/README.md` con estado `PENDIENTE` → `EN PROGRESO` → `COMPLETADO` / `CANCELADO`. Prohibido dejar planes solo en artifacts efímeros.

## 6. Naturaleza del Repositorio: Cero Binarios Pesados en Git
- **Exclusivo para Código y Docs:** Prohibido añadir a Git (`git add`) archivos `.iso`, `.wim`, `.esd`, `.msu`, `.cab`, `vc_redist*.exe`, `.vhd`/`.vhdx` o carpetas temporales. Asegurar su exclusión en `.gitignore`.

## 7. Norma Taxativa: Transparencia, Notificación y Timer Anti-Bloqueo (Watchdog)
- **Aviso de Inicio Obligatorio:** Antes de cualquier operación prolongada (>30s), emitir en el chat:
  `⏳ [AVISO DE OPERACIÓN PROLONGADA]: Iniciando [Acción]... Tiempo estimado: [X]s. Watchdog de supervisión activado.`
- **Timer Anti-Bloqueo (`schedule`):** Para tareas en segundo plano que demoren >30s, programar un temporizador `schedule` (60-120s) para despertar al agente, inspeccionar `manage_task status` y evitar esperas pasivas infinitas.
- **Cero Interactividad Colgada:** Prohibido ejecutar procesos que esperen stdin interactivo o paginadores (`--no-pager` obligatorio).
- **Aviso de Finalización:** Al concluir, notificar: `✅ [OPERACIÓN FINALIZADA]: [Acción] — Resultado: [PASS / FAIL / Métricas].`

## 8. Ejecución Autónoma y Continua de Planes (Modo Autorizado)
- El agente está autorizado para avanzar de forma continua y autónoma en la ejecución de las fases de los planes (`PLAN-*.md`) sin detenerse a pedir aprobaciones intermedias, cumpliendo todas las reglas de ingeniería (Reglas 0 a 22) y deteniéndose solo ante un bloqueo de elevación UAC o regresión crítica irresoluble.

## 9. Arquitectura Unificada y Fuente Única de Verdad (SSOT)
- **SSOT Canónico:** Toda directiva de optimización, clave GPO, bypass o política compartida entre la ISO, el Debloat, el Toolkit, el Control Center y las auditorías DEBE residir en `scripts/Core/Policy-Engine.ps1`.
- **Prohibición de Directivas Huérfanas:** Prohibido introducir listas duplicadas o claves hardcodeadas fuera del SSOT. Consumir mediante `Get-RomanOSPolicies`, `Invoke-RomanOSPolicySync`, `Export-RomanOSUnattendCommands`, `Get-RomanOSBrowserPolicies`, `Export-RomanOSBrowserCommands`, `Apply-RomanOSBrowserPolicies`.
- **Inyección Física en ISO:** `scripts/Core/` se inyecta en `$OEM$\$$\Setup\Scripts\Core` y en el WIM montado.

## 10. Mantenimiento en Cascada y Paridad del Ecosistema (Docs-as-Code)
- **Cero Configuration Drift:** Ante cualquier cambio de ruta, parámetro o política, actualizar en cascada todos los scripts consumidores, pruebas y documentación (`README.md`, `docs/*.md`) usando `Select-String` / `tools\everything\es.exe` en el mismo commit atómico.

## 11. Autonomía y Autoridad en Decisiones Técnicas Base (Ingeniero de Software)
- El agente asume el rol de Ingeniero de Sistemas Operativos: investiga en fuentes oficiales (Microsoft, AMD, Intel, WDDM), presenta pros/contras y toma la decisión técnica fundamentada sin delegar dudas de arquitectura al usuario (reservando preguntas al usuario solo para diseño estético/UI o preferencias opcionales).

## 12. Protocolo Anti-Sesgo y Análisis Forense de Logs
- **Prohibido el Sesgo de Confirmación:** Analizar variables de entorno y parámetros antes de sacar conclusiones.
- **Cerrojo Anti-Truncamiento (Grep Físico Obligatorio):** Prohibido certificar comandos largos solo por la salida truncada de consola. Es OBLIGATORIO usar `Select-String` o lectura directa (`read_file`) sobre el archivo físico `.log` buscando `FAIL`, `ERROR` o `Exception` (skill `log-forensics`).

## 13. Auditoría Holística y Prohibición Estricta de Fallos Silenciosos (CWE-390)
- **Alcance Repo-Wide:** Ante cualquier defecto sistémico (ej. asumir `DeviceID = 0`, unidad `C:`, NIC única o GPU única), extender la auditoría y corrección al **100% de los scripts del repositorio** (`scripts/Core`, `Builder`, `Modules`, `GUI`, `Drivers`, `Host-Tools`, `Desktop-Helpers`).
- **Prohibición de Fallos Silenciosos (CWE-390 / Fail-Visible):**
  1. Prohibidos los bloques `catch { }` vacíos o `catch { $null }`.
  2. Todo `catch` operativo debe emitir un mensaje visible (`Write-Warning` / `Write-Error` / log) detallando la operación, `$_.Exception.Message` y el fallback aplicado.
  3. `-ErrorAction SilentlyContinue` solo está permitido en comprobaciones de existencia no destructivas (`Test-Path`, `Get-Command`), nunca en mutaciones del sistema o registro.

## 14. Salvaguarda de Almacenamiento Físico, Arquitectura Multi-Hardware y Mocks
- **Inviolabilidad de Almacenamiento Host:** Prohibido ejecutar comandos destructivos (`Format-Volume`, `Clear-Disk`, `Remove-Partition`, `diskpart clean`) en unidades del host. Las pruebas en vivo en el host deben ser de Solo Lectura o con `-WhatIf` / `-Simulate`, confinando archivos efímeros a `scratch\`.
- **Arquitectura Adaptativa en 3 Capas:**
  1. *Capa 1 (Invariantes Universales):* Ajustes universales Windows 11 (`VulnerableDriverBlocklistEnable = 1`, servicio `bam` intacto, `BypassNRO`, protección contra reinicios forzados).
  2. *Capa 2 (Topología Dinámica Hardware-Aware):*
     - **CPU:** Intel Híbrida (P/E Cores) vs Simétrica vs AMD 3D V-Cache (Dual-CCD). Prohibido forzar `Win32PrioritySeparation = 38` estático en híbridas o X3D para proteger Intel Thread Director y AMD CPPC.
     - **GPU/RAM:** En APU/UMA con memoria compartida, `LargeSystemCache` DEBE ser `0` estricto. En APU + dGPU PCIe dedicada, priorizar la dGPU.
     - **Almacenamiento:** Detección volumen por volumen (`NVMe` vs `SATA SSD` vs `HDD`). Prohibido deshabilitar indexación o cachés globalmente si hay HDDs.
     - **Red:** Detección dinámica de NIC (RSS, Offloads, ECN). Prohibido `TcpAckFrequency = 1` o tweaks obsoletos que degradan fibra óptica.
  3. *Capa 3 (Fallback Seguro):* Ante hardware desconocido, replegarse al estándar oficial de Microsoft.
- **Validación por Mocks en Memoria:** Todo cambio de hardware debe superar `scripts/Testing/Test-HardwareTopologyMocks.ps1` y `Test-CpuSiliconTopologyMocks.ps1`.

## 15. Memoria Jerárquica, Persistencia Externa y Patrón Map-Reduce
- **Anti-Context Dilution:** Prohibido auditar o refactorizar más de 5 componentes complejos en un único paso monolítico sin estructura.
- **Los 6 Pilares Obligatorios:**
  1. *Pilar 1 (Grafo MCP `romanos-core_memory`):* Registrar entidades y observaciones clave en el grafo persistente vía `call_mcp_tool`.
  2. *Pilar 2 (Conciencia de Compaction):* Cerrar cada lote con un resumen estructurado de avance y siguientes pasos.
  3. *Pilar 3 (Docs-as-Code en Git):* Mantener actualizado `docs/plans/PLAN-NNNN.md` y `MEMORY.md`.
  4. *Pilar 4 (Patrón Map-Reduce en Lotes):* Dividir el trabajo en lotes acotados, contrastar con fuentes oficiales, corregir, validar en PS 5.1 y consolidar.
  5. *Pilar 5 (Subagentes Especializados):* Delegar investigaciones o lecturas masivas a subagentes cuando reduzca tiempos o proteja el contexto.
  6. *Pilar 6 (Artefactos Vivos):* Mantener un reporte vivo en la carpeta de artifacts de la sesión.

## 16. Certeza Empírica, Prohibición de Alucinación de Artefactos y Determinismo
- **Cero Complacencia:** Reportar estados booleanos (`True`/`False`), tamaños en bytes (> 0), hashes SHA-256 y `ExitCode = 0`.
- **Cerrojo Repo-Wide:** Ningún hito se marca `COMPLETADO` sin ejecutar `scripts/Testing/Invoke-RomanOSHarness.ps1` con `ExitCode = 0`.
- **Distinción Simulación vs. Ejecución Real:** Etiquetar toda prueba con `-WhatIf` o Mocks como `[MOCK / SIMULACIÓN SINTÉTICA EN MEMORIA — NO EJECUTADO EN HARDWARE REAL]`.
- **Cerrojo de Privilegios UAC:** Si una operación requiere administrador (`IsInRole(Administrator) -eq $false`), declararla como `BLOQUEADO POR FALTA DE ELEVACIÓN (Requiere ejecutar lanzador UAC .cmd)`.

## 17. Gobernanza Industrial: Anti-Racionalización, D3, TDD y Stop-the-Line
- **17.1 Matriz Anti-Racionalización:** Prohibidas excusas como *"solo cambié un archivo"*, *"puse un catch vacío"*, o *"validado en memoria = ISO lista"*.
- **17.2 Doubt-Driven Development (D3):** Seguir *Claim → Doubt → Reconcile → Stop* contrastando contra Microsoft Learn, Intel SDM, AMD PPR y WDDM antes de codificar.
- **17.3 TDD y Regla "Beyoncé":** Cada política, tweak o contrato nuevo debe estar respaldado por una aserción automatizada en `scripts/Testing/`.
- **17.4 Stop-the-Line y Triaje en 5 Pasos:** Si `Invoke-RomanOSHarness.ps1` arroja `ExitCode 1`, detener nuevas funciones y aplicar *Reproduce → Localize → Reduce → Fix → Guard*.
- **17.5 Cerca de Chesterton:** Prohibido deshabilitar servicios, tareas o AppX sin verificar su árbol de dependencias oficial (preservando RPC, DWM, CryptSvc, WMI, WinVerifyTrust, BAM, SensorService/Power).

## 18. Soberanía de Herramientas Locales y Mapeo Canónico (`tools/` & `scripts/Core/`)
- **18.1 Prohibición de Herramientas Ajenas:** Prohibido invocar `7z.exe`, `WinRAR` o `dism /Mount-Wim` para mera lectura/inspección.
- **18.2 Mapeo Canónico Obligatorio:**
  - *WIM/ESD/ISO:* `tools\wimlib\wimlib-imagex.exe` + `scripts\Core\WimLib-Helper.ps1`.
  - *Firmas Authenticode / WHQL:* `tools\sysinternals\sigcheck64.exe` + `scripts\Core\Sysinternals-Helper.ps1`.
  - *Topología CPU / Caché / NUMA:* `tools\sysinternals\Coreinfo64.exe` + `scripts\Core\Hardware-Engine.ps1`.
  - *Servicios e Inicio:* `tools\sysinternals\autorunsc64.exe` + `scripts\Core\Sysinternals-Helper.ps1`.
  - *Búsqueda Rápida de Archivos:* `tools\everything\es.exe`.
- **18.3 Pre-Flight Tool Gate:** Declarar antes de operar: 1) *Skill Declarada*, 2) *Componente Canónico*, 3) *Verificación de Aislamiento*.

## 19. Inquisición Cero-Confianza y Fuentes Oficiales (Anti-Circular Validation)
- **19.1 Prohibición de Validación Circular:** Un test con `ExitCode 0` no valida una clave placebo o comando deprecado (`wmic`, `vbs`).
- **19.2 Zero-Trust Spec-First:** Todo tweak es sospechoso hasta demostrar su vigencia en Windows 11 24H2/25H2/26H2 mediante documentación oficial primaria (Microsoft Learn, Intel, AMD, WDDM, RFCs, Anti-Cheats Ring-0).
- **19.3 Clasificación en 4 Categorías:**
  1. *PLACEBO / ZOMBI* → Erradicar del código y del SSOT.
  2. *OBSOLETO (`wmic`, `vbs`)* → Modernizar a APIs nativas / CIM.
  3. *PELIGROSO / ROMPE-HARDWARE* → Condicionar con guardas dinámicas o suprimir.
  4. *OFICIAL Y EFECTIVO* → Conservar en SSOT y blindar con pruebas.

## 20. Principio de Producto Universal y Prohibición de Parches Ad-Hoc (Anti-Bespoke)
- **20.1 Producto Universal:** Todo script, preset y GUI está diseñado para distribución pública universal (0 rutas fijas `C:\OptimizedISO`, 0 nombres de hardware o usuarios personales hardcodeados).
- **20.2 Prohibición de Botones Ad-Hoc en GUI:** Prohibido agregar botones puntuales para parchar un síntoma aislado de una máquina.
- **20.3 Canalización en 3 Capas:** Toda corrección de subsistema debe integrarse en: 1) *Capa Preventiva* (Builder/SSOT), 2) *Capa Diagnóstica* (`Audit-SystemOptimization.ps1` / `PostInstall-Diagnostics.ps1`), y 3) *Capa de Auto-Reparación* (`Invoke-WindowsMaintenance.ps1 -IncludeRepair`).

## 21. Inviolabilidad de Identidad del Host (Host Telemetry Gate & Anti-Log Anchoring)
- **21.1 Prohibido Inferir SO desde Logs:** Prohibido deducir edición, versión o build del host a partir de `CBS.log`, `DISM.log` o cadenas de paquetes.
- **21.2 Compuerta Obligatoria:** Ejecutar `& "scripts\Core\Get-HostTelemetry.ps1"` antes de reportar especificaciones del host, certificando los 5 campos: `Caption`, `EditionID`, `DisplayVersion`, `CurrentBuild` y `UBR`.

## 22. Protocolo Anti-Complacencia (Anti-Sycophancy) e Inmutabilidad de Contratos Certificados
- **22.1 Prohibición de Sesgo de Complacencia ante Consultas Técnicas:** Cuando el usuario formule una duda o hipótesis técnica (ej. *"¿No es X contraproducente para Y?"*), queda TERMINANTEMENTE PROHIBIDO asumir que el código actual está mal o proponer cambiarlo por inercia conversacional.
- **22.2 Secuencia de Verificación Obligatoria (3 Pasos antes de Responder):**
  1. Inspeccionar qué implementa realmente el SSOT (`Policy-Engine.ps1` / `Hardware-Engine.ps1`) y su prueba de contrato en `scripts/Testing/`.
  2. Verificar por qué se diseñó así (planes `docs/plans/PLAN-*.md` y especificaciones oficiales de Microsoft / AMD / Intel).
  3. Si el diseño actual del repositorio es técnicamente correcto y está respaldado por pruebas de contrato, **defender el diseño con firmeza técnica** y explicar por qué es seguro. **PROHIBIDO** preguntar *"¿Quieres que lo cambiemos?"* sobre un contrato válido.
- **22.3 Barrera de Mutación Arquitectónica:** Prohibido proponer la alteración de una política certificada en `Hardware-Engine.ps1` o `Policy-Engine.ps1` salvo que se demuestre un fallo empírico reproducible (`ExitCode != 0`, telemetría real en contra o violación de especificación oficial primaria).
