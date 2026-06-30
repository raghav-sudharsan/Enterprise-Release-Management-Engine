# PowerShell coding standards & guidelines for Enterprise Release Management Engine (ERME)

This document establishes the architecture standards, styling guide, and programming paradigms for developing engine core modules and expansion packages for the Enterprise Release Management Engine.

---

## 1. Environment & Compatibility
* **Target Platforms**: The engine must support PowerShell Core 7+ and Windows PowerShell 5.1 where practical.
* **OS Portability**: Avoid hardcoding directory separators. Use `Join-Path` or `[System.IO.Path]::DirectorySeparatorChar`.
* **Standard Environment Loading**: Use `Get-EngineEnvironment` to resolve environmental variables with appropriate fallback defaults.

---

## 2. Command & Execution Safeguards
* **Strict Mode**: Enable strict checks at script boundaries:
  ```powershell
  Set-StrictMode -Version Latest
  ```
* **Terminating Errors**: Force non-terminating cmdlet errors to become terminating exceptions to guarantee they trigger Catch blocks:
  ```powershell
  $ErrorActionPreference = 'Stop'
  ```
* **Pipelines**: Avoid using `Write-Output` for debug info or messages. Output streams must be reserved for structural return objects to prevent pipeline contamination. Use `Write-EngineLog` for logs and telemetry.

---

## 3. Naming Conventions

### 3.1 Verbs
All module cmdlets and helper functions must utilize approved verbs from standard PowerShell lists.
* **Approved Verbs**: `Get`, `Set`, `New`, `Initialize`, `Start`, `Stop`, `Remove`, `Format`, `Write`, `Merge`.
* **Prohibited**: Avoid custom verbs like `Deploy-`, `Check-`, `Load-`. Instead use `Start-Deployment`, `Test-Connection`, `Import-Module`.

### 3.2 Casing
* **PascalCase**: Apply PascalCase to all public and private functions, parameters, property names, and class definitions.
  * *Correct*: `Get-EngineEnvironment`, `-ConfigOverridePath`, `$EngineRoot`
  * *Incorrect*: `get_engine_environment`, `-configoverridepath`, `$engine_root`
* **Uppercase**: Standard keywords (`IF`, `ELSE`, `TRY`, `CATCH`, `FOREACH`) can be written in lowercase or PascalCase for readability, but consistency is key. We prefer lowercase keyword standard (e.g. `try`, `catch`, `foreach`, `if`).

---

## 4. State Management (Anti-Global State)
* **Isolated Scope**: Never use `$global:` scoped variables. Global variables pollute standard runspaces and conflict with automated parallel workers in multi-tenant environments.
* **Engine Context Pattern**: All operational configurations and module state must be initialized via `Initialize.ps1` and encapsulated within the `$Context` object.
* **Module-Scoped State**: Private module states (like logging configs) can be safely encapsulated within the script scope of the module (`$script:`) and configured via setter routines (e.g., `Set-EngineConfig`).

---

## 5. Standard Return Object Model
All module workflows must return a uniform structure to ensure orchestrators can parsing actions in a unified format.

Every execution should return the PSCustomObject instantiated via `New-EngineResult`:

| Field | Type | Description |
|---|---|---|
| **Success** | `[bool]` | `True` if execution finished without errors. |
| **Data** | `[object]` | Structured payload returned on success. |
| **Errors** | `[array]` | Collection of structured engine error objects. |
| **Warnings** | `[array]` | Collection of warning strings collected during execution. |
| **ExecutionTimeMs** | `[long]` | Total processing duration in milliseconds. |

---

## 6. Exception Handling & Logging
* **Always Catch Broadly**: Never let exceptions bubble out to user hosts directly. Wrap orchestrations in a Try/Catch block.
* **Inner Exceptions**: Standard exceptions can be deeply nested. Always use `Format-EngineException` to log the entire inner exception chain and stack trace.
* **Centralized Logging**: Utilize `Write-EngineLog` with one of the standard severities:
  * `DEBUG`: Deep diagnostics helpful for core development.
  * `INFO`: General workflow events (e.g., step starting/completing).
  * `WARN`: Non-blocking problems that require SRE attention.
  * `ERROR`: Process-halting failures.
