# WinRM Module Guide - ERME

The WinRM module (`WinRM` module) is responsible for remote administration, shell orchestration, and command execution across Windows target endpoints. It provides cached session pooling to minimize handshake overhead, automated reconnect/retry loops, file audits, and connection diagnostics.

---

## 1. Session Pooling Architecture

* **Design**: Recreating WSMan sessions (`PSSession`) takes 2–3 seconds per connection due to Kerberos negotiation and security handshakes.
* **Mechanism**: To resolve this latency, the module stores active connections in a private script-scoped hashtable (`$script:SessionPool`).
* **Culling and Reconnects**: If a command execution fails or the connection drops (discovered via `$session.State -ne 'Opened'`), the broken session is automatically closed, removed from the pool cache, and a fresh session is established on the next retry.

---

## 2. API Reference

### `Get-WinRMSession`
Retrieves an active session from the pool or opens a new one.
* **Syntax**: `Get-WinRMSession -ComputerName <string> [-Credential <PSCredential>] [-TimeoutSec <int>]`
* **Returns**: Standardized result containing the PSSession object.

### `Close-WinRMSession`
Closes a target session and culls it from the pool cache.
* **Syntax**: `Close-WinRMSession -ComputerName <string>`

### `Clear-WinRMSessionPool`
Closes and clears all active sessions in the pool. Used during orchestrator teardown.
* **Syntax**: `Clear-WinRMSessionPool`

### `Invoke-WinRMCommand`
Runs a script block remotely with automatic retry loops and timeout configurations.
* **Syntax**: `Invoke-WinRMCommand -ComputerName <string> -ScriptBlock <scriptblock> [-Credential <PSCredential>] [-RetryCount <int>] [-RetryIntervalSec <int>] [-TimeoutSec <int>]`
* **Features**:
  * **Retry Loop**: If a connection is interrupted, the module purges the broken cache session, sleeps for `RetryIntervalSec`, and attempts a reconnect.
  * **Timeout**: Passes `-OperationTimeout` limits to the WSMan handler.

### `Test-WinRMFileExists`
Checks if a file or directory path exists on the target machine.
* **Syntax**: `Test-WinRMFileExists -ComputerName <string> -Path <string> [-Credential <PSCredential>]`
* **Returns**: Boolean (`$true`/`$false`).

### `Test-WinRMDiagnostics`
Audits WinRM reachability of the local runner and target host.
* **Syntax**: `Test-WinRMDiagnostics -ComputerName <string>`
* **Returns**: Diagnostic report summarizing local WSMan settings, target ports 5985/5986 states, and WSMan responder active status.

---

## 3. Production & Site Reliability (SRE) Considerations

When running remote orchestration in production environments, SREs must configure targets according to the following guidelines:

### 3.1 Session Pool Cleanup
Unclosed PSSessions maintain active processes (`wsmprovhost.exe`) on target hosts, consuming memory and file handles.
* **SRE Guideline**: Always execute `Clear-WinRMSessionPool` inside the `finally` block of the orchestrator or release pipeline script to prevent process leaks.

### 3.2 Double-Hop Credential Delegation
If a script executing on target server A needs to access a network share on server B (a "double-hop"), standard Kerberos delegation will fail.
* **Action**: Configure **CredSSP** (Credential Security Support Provider) or **Kerberos Constrained Delegation** if double-hops are required for file transfers:
  ```powershell
  Enable-WSManCredSSP -Role Server
  ```

### 3.3 MaxShellsPerUser Limits
By default, WinRM limits the number of concurrent remote shells per user (usually 10). If the release engine executes concurrent releases, it might hit this threshold.
* **Action**: Increase limits on the target servers:
  ```powershell
  Set-Item WSMan:\localhost\Shell\MaxShellsPerUser -Value 50
  ```

### 3.4 MaxEnvelopeSizeKb Settings
If executing scripts that return large outputs (e.g. detailed files directories), WinRM may throw a `MaxEnvelopeSizeKb` violation.
* **Action**: Increase the packet envelope size on both runner and targets:
  ```powershell
  Set-Item WSMan:\localhost\MaxEnvelopeSizekb -Value 8192
  ```
