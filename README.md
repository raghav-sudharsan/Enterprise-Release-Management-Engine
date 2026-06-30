# Enterprise Release Management Engine (ERME)

An enterprise-grade, highly modular, thread-safe, and cached PowerShell release orchestration engine designed for high-throughput, low-latency, and zero-trust remote deployment pipelines.

ERME is built to support PowerShell Core 7+ and Windows PowerShell 5.1, providing structured object returns, strict security schema enforcement, connection diagnostics, package audits, and session-pooled WinRM command execution.

---

## 1. High-Level System Architecture

```mermaid
graph TD
    A[Bootstrap.ps1] -->|Pre-flight checks| B[Main.ps1]
    B -->|Initialize| C[Initialize.ps1]
    C -->|Instantiate Context| D[Core Module]
    D -->|Register| E[Logging Module]
    D -->|Register| F[Configuration Module]
    D -->|Register| G[Connectivity Module]
    D -->|Register| H[PackageAnalyzer Module]
    D -->|Register| I[WinRM Module]

    E -->|Write-ReleaseLog| J[(Daily log dirs / logs/)]
    F -->|Load / Save Config| K[(Config Cache / JSON)]
    G -->|Parallel Diagnostic Sweeps| L[Target Endpoints]
    H -->|SHA256 audits / classifications| M[Release Packages]
    I -->|Invoke-WinRMCommand / Pools| L
```

---

## 2. Core Execution Sequence Flow

The following sequence diagram details the orchestration workflow during a standard engine execution run:

```mermaid
sequenceDiagram
    autonumber
    actor SRE as DevOps Orchestrator / SRE
    participant Boot as Bootstrap.ps1
    participant Main as Main.ps1
    participant Config as Configuration Module
    participant Net as Connectivity Module
    participant Scan as PackageAnalyzer Module
    participant WinRM as WinRM Module

    SRE->>Boot: Run Bootstrap.ps1 -Environment "Staging"
    Boot->>Boot: Validate PS Version & Process Policy
    Boot->>Main: Call Main.ps1 with parameters
    Main->>Config: Get-ReleaseConfig -Path "./settings.json"
    Config-->>Main: Return Config (Schema validated, cache populated)
    
    Main->>Net: Test-TargetConnectivity (Parallel checks)
    Net-->>Main: Return Connectivity Report (DNS, Ping, Ports)
    
    Main->>Scan: New-ReleaseManifest (Walk directory, hash items)
    Scan-->>Main: Return Package Manifest & duplicate alerts
    
    Main->>WinRM: Invoke-WinRMCommand (Execute remote validation)
    WinRM->>WinRM: Check SessionPool (Get/Recreate target PSSession)
    WinRM-->>Main: Return execution result payload
    
    Main-->>Boot: Return standardized Result Object
    Boot-->>SRE: Output structured Result to Pipeline / Console
```

---

## 3. Module Overview

| Module Name | Path | Primary Responsibility |
| :--- | :--- | :--- |
| **[Core](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/modules/Core)** | `modules/Core` | Bootstrapping core state, initializing results schemas, environment tracking, exception trace formatting. |
| **[Logging](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/modules/Logging)** | `modules/Logging` | Thread-safe mutex-locked logger. Generates text (`.log`) and structured JSON (`.json`) files concurrently with automatic rotation. |
| **[Configuration](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/modules/Configuration)** | `modules/Configuration` | Schema check, version incrementer, autohash validation, credential Vault provider resolution. |
| **[PackageAnalyzer](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/modules/PackageAnalyzer)** | `modules/PackageAnalyzer` | Directories crawler, SHA-256 calculators, duplicate grouping logic, layout warn check, HTML dashboard exporter. |
| **[Connectivity](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/modules/Connectivity)** | `modules/Connectivity` | Concurrency DNS lookups, ICMP ping checks, TCP Port scans, administrative share checks, HTML reporting. |
| **[WinRM](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/modules/WinRM)** | `modules/WinRM` | Cached session pools, linear back-off retry loops, file audits, local/remote diagnostics checks. |

---

## 4. Quickstart Guide

### 4.1 Prerequisites
Ensure execution policy allows execution in your local process scope:
```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process
```

### 4.2 Start the Engine (Dry-Run / Self-Check)
Boot the engine under `Development` settings:
```powershell
.\Bootstrap.ps1 -Environment "Development"
```

### 4.3 Verify the Entire Foundation
Execute the system verification scripts:
```powershell
.\Verify-Framework.ps1
```

### 4.4 Run Pester Tests
To execute all Pester modules unit tests and engine integration checks:
```powershell
# Run all tests in the workspace tests/ folder
Invoke-Pester -Script .\tests\
```

---

## 5. Guides and Handbooks

Detailed guides for SREs and developers are available in the **[docs/](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/docs)** directory:

1. **[Coding Standards Manual](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/docs/CODING_STANDARDS.md)**: Rules for strict mode, scope design, casing conventions, and result objects.
2. **[Configuration Guide](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/docs/CONFIGURATION_GUIDE.md)**: Target config schema tables, version history rules, and secret store vault provider setup.
3. **[Package Analyzer Guide](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/docs/PACKAGE_ANALYZER.md)**: Details scanning logic, SHA-256 generation, duplicate filtering, and dashboard layout properties.
4. **[Connectivity Guide](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/docs/CONNECTIVITY_GUIDE.md)**: Network DNS lookups, Ping sweeps, parallel jobs settings, and port audits.
5. **[WinRM Operations Guide](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/docs/WINRM_GUIDE.md)**: Caching pools, SRE scale limits (shells limit, max envelopes), and remote file checks.
6. **[Troubleshooting Guide](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/docs/TROUBLESHOOTING.md)**: Incident response playbooks for WinRM timeout, schema blocks, and mutex lockout warnings.
7. **[Contribution Handbook](file:///c:/Users/ragha/OneDrive/Desktop/dotnet-project/power-shell/docs/CONTRIBUTING.md)**: Branch flows, PR guidelines, manifest setups, and Pester mock conventions.
