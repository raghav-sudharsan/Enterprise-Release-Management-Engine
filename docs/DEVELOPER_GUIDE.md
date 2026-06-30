# Enterprise Release Management Engine - Developer & SRE Guide

Welcome to the restructured ERME codebase! This document outlines the system architecture, code design patterns, and quality assurance framework for SREs and developers.

---

## 1. System Architecture

ERME utilizes a clean, decoupled modular layout to isolate environment initialization, runtime logging, and settings management:

```
├── src/                    # Core script entry points and initialization lifecycle
├── Modules/                # Independent, isolated functional packages
│   ├── Common/             # Exception handlers and standard result wrappers
│   ├── Logging/            # Thread-safe Mutex plaintext/JSON daily logging engine
│   └── Configuration/      # JSON configuration validator, cache, and backup manager
├── Config/                 # Default settings datasets (Settings, Clients, Servers, Environments)
├── tests/                  # Unified Pester test suites (Unit, Integration, Acceptance)
└── build/                  # Static analysis guidelines and quality enforcement assets
```

---

## 2. Standard Result Object

All public functions inside ERME return the uniform result structure:

```powershell
[PSCustomObject]@{
    Success     = [bool]        # Operation success flag
    Module      = [string]      # Module name originating result
    Function    = [string]      # Function name originating result
    Message     = [string]      # User-friendly description message
    ErrorCode   = [string]      # Unique error identification code (null on success)
    Exception   = [Exception]   # Captured Exception reference (null on success)
    Timestamp   = [DateTime]    # UTC generation timestamp
    Duration    = [long]        # Operation duration in milliseconds
    Data        = [object]      # Returned operational payload
}
```

---

## 3. Subsystem Operations

### A. Logging Module
* **Concurrent Safeties**: Access control is synchronized using a localized OS `System.Threading.Mutex` to prevent concurrent write collisions.
* **Dual Formats**: Automatically updates plain text logs (`.log`) and structured JSON logs (`.json`) inside dynamic daily folders (`yyyy-MM-dd`).
* **Log Rotation**: Automatically archives logs by file size thresholds (`MaxLogFileSizeMb`) up to designated retention counts.

### B. Configuration Module
* **Versioning & Backups**: Saving configurations increments metadata version properties and generates copy backups (e.g. `settings.json.v1.bak`).
* **Caching**: Reduces disk access bottlenecks by caching configurations inside a script-scoped hashtable.

---

## 4. Local Build & Quality Gates

Run the local build orchestrator to execute syntax validation, script analyzer checking, and Pester tests:

```powershell
.\build.ps1
```

* **Code Coverage Requirement**: Minimum **85%** code coverage (currently at **100%**).
* **Reports**: Results are exported as XML and HTML reports inside the `output/` directory.
