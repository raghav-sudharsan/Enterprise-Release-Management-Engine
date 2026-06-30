# Connectivity Module Guide - ERME

The Connectivity Module (`Connectivity` module) is responsible for verifying remote target reachability before executing release workflows. It runs audits on network pathways, DNS tables, ping latencies, TCP ports, WinRM availability, user credential authentication, and UNC file share access.

To ensure scalability across large datacenters, validation checks are performed concurrently.

---

## 1. Connection Audit Operations

| Check Type | Validation Mechanism | Ports/Details |
|---|---|---|
| **DNS Resolution** | Natively runs `[System.Net.Dns]::GetHostAddresses` | Compiles list of mapped IP addresses. |
| **ICMP Ping & Latency** | Instantiates a .NET `[System.Net.NetworkInformation.Ping]` wrapper | Collects precise roundtrip latency times (ms). |
| **TCP Port Check** | Establishes a .NET `[System.Net.Sockets.TcpClient]` connection | Default checks: HTTP (80), HTTPS (443), WinRM (5985/5986). |
| **WinRM Availability** | Runs `Test-WSMan` | Confirms WSMan listener is listening. |
| **Credential Validation** | Establishes a transient `New-PSSession` | Verifies remote login permissions. |
| **Disk Accessibility** | Audits target administrative UNC pathways (e.g. `\\host\C$`) | Tests read/write path permission states. |

---

## 2. Concurrency Control (Parallel Jobs)

* **Design**: Concurrency is implemented using PowerShell Background Jobs (`Start-Job`).
* **Workflow**: A background job is created for each target host, which dynamically loads the `Connectivity` module context inside its isolated child process. The orchestrator polls the job status queue sleep-sleeping in intervals, stopping when the `TimeoutSec` threshold is hit.
* **Justification**: This allows validation of hundreds of servers in parallel without halting the main deployment script thread, and guarantees native PowerShell 5.1 and 7+ portability.

---

## 3. Production & Site Reliability (SRE) Considerations

When deploying this module to enterprise environments, SRE and DevOps architects must consider:

### 3.1 Network Port Configuration
Ensure the following ports are permitted through client and target firewalls:
* **ICMP (Echo Request/Reply)**: Required for ping and latency verification.
* **WSMan/WinRM**: TCP 5985 (HTTP) and TCP 5986 (HTTPS).
* **SMB (File Shares)**: TCP 139 and TCP 445 (required for administrative share auditing).

### 3.2 TrustedHosts Management
WinRM connections will fail if the target server is not part of the active WSMan TrustedHosts list of the runner host.
* **Action**: Configure TrustedHosts locally using:
  ```powershell
  Set-Item WSMan:\localhost\Client\TrustedHosts -Value "192.168.1.*,*.enterprise.local" -Force
  ```

### 3.3 Concurrency Scaling and Memory footprint
PowerShell background jobs spawn a complete child `powershell.exe` process for each job.
* **SRE Guideline**: If executing connectivity sweeps against hundreds of targets simultaneously (e.g., node clusters), restrict target sizes into chunks of 10–20 concurrent servers at a time to prevent CPU context-switch overhead and memory exhaust errors on the runner host.
