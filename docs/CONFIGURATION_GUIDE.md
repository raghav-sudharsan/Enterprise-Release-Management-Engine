# Configuration Module Guide - Enterprise Release Management Engine (ERME)

The Configuration Module (`Configuration` module) is responsible for loading, validating, caching, updating, and saving JSON-based configuration layouts for the engine. It enforces strict schemas, protects against plaintext credential leaks, generates automated file backups, and runs SHA-256 integrity audits on load.

---

## 1. Schema Layout

Every configuration file must follow this standardized schema:

```json
{
  "Metadata": {
    "Version": 1,
    "SchemaVersion": "1.0.0",
    "LastUpdated": "2026-07-01T01:17:02Z",
    "IntegrityHash": "B7E760..."
  },
  "Clients": [
    {
      "ClientId": "CLI-01",
      "Name": "Enterprise Bank"
    }
  ],
  "Servers": [
    {
      "ServerId": "SRV-WEB-01",
      "Hostname": "web01.enterprise.local",
      "Role": "Web",
      "Environment": "Dev"
    }
  ],
  "Applications": [
    {
      "AppId": "APP-IIS-01",
      "Name": "Payments Portal",
      "DeploymentPath": "C:\\inetpub\\wwwroot\\payments"
    }
  ],
  "Environments": [
    {
      "EnvId": "Dev"
    }
  ],
  "Settings": {
    "ExecutionTimeoutSeconds": 300
  },
  "Credentials": [
    {
      "CredentialName": "IISPoolUser",
      "SecretStoreProvider": "HashiCorpVault",
      "SecretPath": "secret/data/deployments/iis_user"
    }
  ]
}
```

---

## 2. Integrity and Security Controls

### 2.1 SHA-256 Integrity Verification
To prevent external script injection or manual unauthorized changes, the engine calculates a SHA-256 hash of the JSON content (excluding the `Metadata.IntegrityHash` key). On load, the hash is re-computed and verified. If the values mismatch, the load operation fails, preventing contaminated runs.

### 2.2 Plaintext Credential Ban (Secure by Design)
The Configuration Module contains strict scanners in `Test-ReleaseConfigSchema`. It inspects all keys inside the `Credentials` list. If any entry contains keys associated with plaintext values (e.g. `Password`, `SecretValue`, `Plaintext`, `Value`), validation fails immediately.

Instead, credentials must be mapped as references to a secret store (e.g. HashiCorp Vault, CyberArk, or Windows Credential Manager).

---

## 3. Operations API Reference

### `Get-ReleaseConfig`
Loads a configuration file from the filesystem.
* **Syntax**: `Get-ReleaseConfig -Path <string> [-Force]`
* **Caching**: On first read, the config is stored in an in-memory script variable (`$script:ConfigCache`). Subsequent calls return the cached object instantly, bypassing disk IO. Use `-Force` to bypass the cache.

### `Save-ReleaseConfig`
Saves an in-memory configuration object back to disk.
* **Syntax**: `Save-ReleaseConfig -Path <string> -Config <PSCustomObject>`
* **Versioning**: Automatically increments `Metadata.Version` by 1 and updates the timestamp.
* **Auto-Backup**: Prior to writing, the current file is copied to `<Path>.v<version>.bak` (e.g., `release_config.json.v2.bak`) to guarantee rollback recovery.
* **Hash generation**: Auto-generates and embeds the new SHA-256 integrity hash.

### `Update-ReleaseConfig`
Modifies a section in the in-memory cache.
* **Syntax**: `Update-ReleaseConfig -Section <string> -Value <object>`
* **Sections**: `Clients`, `Servers`, `Applications`, `Environments`, `Settings`, `Credentials`.

### `Resolve-ReleaseSecret`
Communicates with the secure vault provider to fetch the raw credential token mapped to a credential reference name.
* **Syntax**: `Resolve-ReleaseSecret -CredentialName <string>`
