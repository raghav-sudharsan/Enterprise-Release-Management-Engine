# Developer Contribution Handbook - ERME

Welcome to the **Enterprise Release Management Engine** (ERME) development team. This document establishes guidelines for writing modules, structuring cmdlets, and testing code under Pester 3.4.0.

---

## 1. Module Development Architecture

Every engine module must reside in a dedicated folder under `modules/` and include:
1. **Module Manifest (`.psd1`)**: Explicitly declares module metadata, authors, dependencies, and exported members.
2. **Module Logic (`.psm1`)**: Houses function structures and private execution helpers.

### 1.1 Folder Layout
```
modules/
└── MyModule/
    ├── MyModule.psd1
    └── MyModule.psm1
```

### 1.2 Manifest Integrity Guidelines
To prevent pollution of the parent PowerShell runspace session, follow these export guidelines:
* **`FunctionsToExport`**: Specify only the public, documented API cmdlets (e.g. `Invoke-MyModuleAction`).
* **`CmdletsToExport`, `VariablesToExport`, `AliasesToExport`**: Set to empty arrays (`@()`) to block accidental leaking.

---

## 2. Coding and Implementation Rules

### 2.1 Strict Mode & Error Action
Every file must start with:
```powershell
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
```

### 2.2 Global State Prohibition (Anti-Pattern)
Do **NOT** use the global scope (`$global:`) inside your module logic files. Global states are not thread-safe.
* If a module needs to cache data (e.g., connection pools or configuration instances), use the script scope (`$script:`):
  ```powershell
  $script:MyCache = @{}
  ```
* Provide standard public getter/setter helpers (like `Set-MyCache`) if orchestrators need to configure these pools.

### 2.3 Uniform Result Model
Every public function must return a standardized result object, instantiated using `New-EngineResult`:
```powershell
return [PSCustomObject]@{
    Success         = $Success
    Data            = $Data
    Errors          = $Errors      # Array of structured error objects
    Warnings        = $Warnings    # Array of warning strings
    ExecutionTimeMs = $ElapsedMs
}
```

---

## 3. Pester 3.4.0 Testing Standards

We target Pester version **3.4.0** for validation. Tests must follow these rules:

### 3.1 Setup Isolation (No Setup Hooks)
Pester 3.4.0 has scoping quirks with `BeforeAll`, `AfterAll`, and `Teardown` hooks inside script module boundaries. 
* Avoid using setup hooks.
* Handle environment setups and cleanups inline inside test scopes or using `try/finally` blocks.

### 3.2 Mocking Scope Resolutions
When mocking cmdlets called *inside* a script module (e.g. `New-PSSession` or `Invoke-Command` inside the `WinRM` module), you must specify `-ModuleName <ModuleName>` on your mock definitions:
```powershell
Mock New-PSSession { ... } -ModuleName WinRM
```

### 3.3 Dynamic Mock Control (Anti-Bleeding)
To test multiple scenarios (such as success pathways vs. failure retries) without redefining conflicting mocks in Pester:
* Define your mock once at the `Describe` scope.
* Control mock behaviors dynamically inside the test script using `$global:` variables:
  ```powershell
  $global:ThrowError = $true
  
  Mock New-PSSession {
      if ($global:ThrowError) { throw "Outage" }
      return $mockObject
  } -ModuleName WinRM
  ```
* Always clean up global variables inside the `finally` block of your tests.

### 3.4 Safe Parameter Binding (Coercion Safeguards)
PowerShell cmdlets with strongly typed parameter arguments (e.g. `Remove-PSSession -Session [PSSession]`) will perform type verification *before* executing a mock object.
* Safeguard your module logic to support mock objects by performing type checks (e.g., `-is [System.Management.Automation.Runspaces.PSSession]`) before calling typed cmdlet parameters.

---

## 4. Pull Request Checklist

Before submitting a Pull Request, verify:
* [ ] Strict mode is enabled.
* [ ] No `$global:` variables are defined in the module code.
* [ ] Parameter validation constraints (`[ValidateSet()]`, `[Parameter(Mandatory=$true)]`) are declared.
* [ ] Public functions are exported in the `.psd1` manifest.
* [ ] Unit tests are written under `tests/` and pass with 100% success.
* [ ] Integration sweeps pass successfully via `Verify-Framework.ps1`.
* [ ] Documentation guides under `docs/` are updated.
