# Troubleshooting and Incident Response Guide - ERME

This guide provides actionable SRE playbooks and runbooks to diagnose and resolve errors encountered during the operation or development of the **Enterprise Release Management Engine** (ERME).

---

## 1. WinRM & Remote Execution Failures

### 1.1 Command Timeouts or Connection Failures (Ports 5985/5986)
* **Symptom**: `Invoke-WinRMCommand` fails after maximum retries with `Transient WSMan Connection Outage` or `WSMan service is unreachable`.
* **Diagnostic Actions**:
  1. Run `Test-WinRMDiagnostics -ComputerName <Target>` to audit port availability and verify WSMan responder status.
  2. Test physical TCP path reachability using:
     ```powershell
     Test-NetConnection -ComputerName <Target> -Port 5985
     Test-NetConnection -ComputerName <Target> -Port 5986
     ```
  3. Verify local WinRM service status:
     ```powershell
     Get-Service -Name winrm
     ```
* **Resolution**:
  * If port 5985/5986 is closed, verify that a firewall rule allows WSMan traffic on the target machine:
    ```powershell
    Enable-PSRemoting -Force
    ```
  * If connection fails with untrusted host warnings, add the target to your client's **TrustedHosts** config list:
    ```powershell
    Set-Item WSMan:\localhost\Client\TrustedHosts -Value <TargetIPOrName> -Force
    ```

### 1.2 MaxShellsPerUser or MaxProcessesPerShell Limits Exceeded
* **Symptom**: Connection is established, but immediately fails with `WSMAN error: The WS-Management service cannot process the request. The maximum number of concurrent shells for this user has been exceeded`.
* **Resolution**:
  Increase limits on the target servers to allow for parallel release streams:
  ```powershell
  # Increase shells limit
  Set-Item WSMan:\localhost\Shell\MaxShellsPerUser -Value 50
  
  # Increase processes limit
  Set-Item WSMan:\localhost\Shell\MaxProcessesPerShell -Value 25
  ```

### 1.3 Double-Hop Credential Delegation Failures
* **Symptom**: Commands run successfully on target server A, but fail with `Access Denied` when server A attempts to read from a remote UNC share (e.g. `\\serverB\share`).
* **Resolution**:
  Enable **CredSSP** delegation on both the client (orchestrator runner) and the target server:
  ```powershell
  # On Orchestrator Runner (Client)
  Enable-WSManCredSSP -Role Client -DelegateComputer *.domain.local -Force
  
  # On Target Server (Server)
  Enable-WSManCredSSP -Role Server -Force
  ```

---

## 2. Configuration & Integrity Mismatch Errors

### 2.1 "Integrity Validation Failed: Calculated hash does not match stored hash"
* **Symptom**: Calling `Get-ReleaseConfig` returns `Success = False` with a hash integrity error.
* **Explanation**: The configuration file was edited manually outside the engine API, corrupting the payload signature.
* **Resolution**:
  Re-save the configuration object using the engine API, which automatically updates the integrity hash:
  ```powershell
  # Load bypassing validation (Force reload)
  $raw = Get-Content -Raw -Path .\config\release_settings.json | ConvertFrom-Json
  
  # Save using Save-ReleaseConfig, which recalculates integrity hash and increments version
  Save-ReleaseConfig -Config $raw -Path .\config\release_settings.json
  ```

### 2.2 Plaintext Credential Violations
* **Symptom**: `Test-ReleaseConfigSchema` throws `Security Violation: Plaintext secrets are prohibited in credential references!`.
* **Explanation**: The credentials array maps properties (e.g. `Password`, `Plaintext`, `Value`) containing plaintext values instead of using Vault abstract references.
* **Resolution**:
  Replace plaintext credential mappings in configuration JSON with secure vault tags:
  ```json
  // INCORRECT
  "Credentials": [
    { "CredentialName": "Admin", "Password": "PlaintextPassword123" }
  ]

  // CORRECT
  "Credentials": [
    { 
      "CredentialName": "Admin", 
      "SecretStoreProvider": "AzureKeyVault", 
      "SecretPath": "kv-admin-pass" 
    }
  ]
  ```

---

## 3. Logging Lockouts & Mutex Timeouts

### 3.1 "Mutex acquisition timed out for path"
* **Symptom**: Warning logs contain `Mutex acquisition timed out for path: C:\path\logs\deployment.log`.
* **Explanation**: A parallel thread or runspace acquired the log writing lock but crashed without releasing the mutex, or log operations are blocked by disk-IO latency.
* **Resolution**:
  * Verify that target disks are not experiencing extreme IO saturation.
  * Adjust wait-timeout limits inside `Out-LogFile` (defaults to 5000ms) or split high-volume debug logs to separate files.
  * Mutex locks are automatically culled and disposed when the PowerShell process exits.

---

## 4. Test Mocking & Scope Diagnostics (Pester 3.4.0)

### 4.1 "Expected: {N} But was: {0}" Mock Call Counter Failures
* **Symptom**: Pester unit tests fail because mock assertions report `0` calls made, despite commands executing successfully.
* **Explanation**: 
  1. **Scoping**: The mock was defined inside a script module scope (`-ModuleName <modName>`), but the count variable was scoped locally inside the test script.
  2. **Shadowing**: A previous test mock of the same command remains active inside the same Context/Describe block.
* **Resolution**:
  * Put tests that redefine module mocks in isolated `Context` blocks to force Pester to tear down previous scopes.
  * Use the global scope (`$global:CallCount`) inside your tests and mock blocks to synchronize counters across module script boundaries:
    ```powershell
    $global:CallCount = 0
    Mock New-PSSession {
        $global:CallCount++
        ...
    } -ModuleName WinRM
    ```
