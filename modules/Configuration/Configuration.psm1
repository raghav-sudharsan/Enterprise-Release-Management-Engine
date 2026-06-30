# Configuration.psm1 - Configuration module for Enterprise Release Management Engine

# Script-scoped configuration cache
$script:ConfigCache = $null
$script:ConfigFilePath = $null

# Standalone helper methods
function Get-ResultObject {
    param(
        [bool]$Success,
        $Data = $null,
        $Errors = @(),
        $Warnings = @(),
        [long]$ExecutionTimeMs = 0
    )
    if (Get-Command -Name New-EngineResult -ErrorAction SilentlyContinue) {
        return New-EngineResult -Success $Success -Data $Data -Errors $Errors -Warnings $Warnings -ExecutionTimeMs $ExecutionTimeMs
    }
    return [PSCustomObject]@{
        Success         = $Success
        Data            = $Data
        Errors          = $Errors
        Warnings        = $Warnings
        ExecutionTimeMs = $ExecutionTimeMs
    }
}

function Get-ErrorObject {
    param(
        [string]$Message,
        [string]$Category = 'Configuration',
        $Exception = $null
    )
    if (Get-Command -Name New-EngineError -ErrorAction SilentlyContinue) {
        return New-EngineError -Message $Message -Category $Category -Exception $Exception
    }
    return [PSCustomObject]@{
        Message      = $Message
        Category     = $Category
        Timestamp    = [DateTime]::UtcNow
        Exception    = $Exception
        TargetObject = $null
    }
}

function Calculate-ConfigHash {
    param([PSCustomObject]$Config)
    
    $oldHash = $Config.Metadata.IntegrityHash
    $Config.Metadata.IntegrityHash = $null
    
    # Standardize serialization settings
    $json = ConvertTo-Json -InputObject $Config -Depth 10 -Compress
    
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $hashBytes = $sha.ComputeHash($bytes)
    $computedHash = [System.BitConverter]::ToString($hashBytes) -replace '-'
    
    $Config.Metadata.IntegrityHash = $oldHash
    return $computedHash
}

function Test-ReleaseConfigSchema {
    param([PSCustomObject]$Config)
    
    $requiredSections = @('Metadata', 'Clients', 'Servers', 'Applications', 'Environments', 'Settings', 'Credentials')
    foreach ($section in $requiredSections) {
        if ($null -eq $Config.$section) {
            throw "Missing mandatory configuration section: '$section'"
        }
    }
    
    # Validate Metadata
    if ($null -eq $Config.Metadata.Version -or $null -eq $Config.Metadata.SchemaVersion) {
        throw "Metadata section must contain 'Version' and 'SchemaVersion'"
    }
    
    # Validate Clients
    if ($Config.Clients -isnot [System.Array] -and $Config.Clients -isnot [System.Collections.IList]) {
        throw "Clients section must be an array"
    }
    foreach ($client in $Config.Clients) {
        if ([string]::IsNullOrEmpty($client.ClientId) -or [string]::IsNullOrEmpty($client.Name)) {
            throw "Every client object must contain 'ClientId' and 'Name'"
        }
    }
    
    # Validate Servers
    if ($Config.Servers -isnot [System.Array] -and $Config.Servers -isnot [System.Collections.IList]) {
        throw "Servers section must be an array"
    }
    foreach ($server in $Config.Servers) {
        if ([string]::IsNullOrEmpty($server.ServerId) -or [string]::IsNullOrEmpty($server.Hostname) -or [string]::IsNullOrEmpty($server.Role) -or [string]::IsNullOrEmpty($server.Environment)) {
            throw "Every server object must contain 'ServerId', 'Hostname', 'Role', and 'Environment'"
        }
    }
    
    # Validate Applications
    if ($Config.Applications -isnot [System.Array] -and $Config.Applications -isnot [System.Collections.IList]) {
        throw "Applications section must be an array"
    }
    foreach ($app in $Config.Applications) {
        if ([string]::IsNullOrEmpty($app.AppId) -or [string]::IsNullOrEmpty($app.Name) -or [string]::IsNullOrEmpty($app.DeploymentPath)) {
            throw "Every application object must contain 'AppId', 'Name', and 'DeploymentPath'"
        }
    }
    
    # Validate Environments
    if ($Config.Environments -isnot [System.Array] -and $Config.Environments -isnot [System.Collections.IList]) {
        throw "Environments section must be an array"
    }
    
    # Validate Credentials (secure design - detect plaintext)
    if ($Config.Credentials -isnot [System.Array] -and $Config.Credentials -isnot [System.Collections.IList]) {
        throw "Credentials section must be an array"
    }
    foreach ($cred in $Config.Credentials) {
        if ([string]::IsNullOrEmpty($cred.CredentialName) -or [string]::IsNullOrEmpty($cred.SecretStoreProvider) -or [string]::IsNullOrEmpty($cred.SecretPath)) {
            throw "Every credential object must contain 'CredentialName', 'SecretStoreProvider', and 'SecretPath'"
        }
        
        # Prohibit plaintext variables
        foreach ($prop in $cred.PSObject.Properties) {
            $nameLower = $prop.Name.ToLower()
            if ($nameLower -like "*password*" -or $nameLower -like "*secretvalue*" -or $nameLower -like "*plaintext*" -or $nameLower -eq "value") {
                throw "Security Violation: Plaintext secrets are prohibited in credential references! Key '$($prop.Name)' found."
            }
        }
    }
    
    return $true
}

function Test-ReleaseConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Config
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()
        
        $validSchema = $false
        $validIntegrity = $false
        
        try {
            # 1. Schema Validation
            $null = Test-ReleaseConfigSchema -Config $Config
            $validSchema = $true
            
            # 2. Integrity Verification
            if ([string]::IsNullOrEmpty($Config.Metadata.IntegrityHash)) {
                throw "Configuration is missing integrity hash"
            }
            
            $computedHash = Calculate-ConfigHash -Config $Config
            if ($computedHash -ne $Config.Metadata.IntegrityHash) {
                throw "Integrity Validation Failed: Calculated hash does not match stored hash. The file may have been modified externally."
            }
            $validIntegrity = $true
            
            $stopwatch.Stop()
            $statusObj = [PSCustomObject]@{
                ValidSchema    = $validSchema
                ValidIntegrity = $validIntegrity
            }
            return (Get-ResultObject -Success $true -Data $statusObj -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message $_.Exception.Message -Category "SchemaVerification" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Get-ReleaseConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $false)]
        [switch]$Force = $false
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            # Check Memory Cache
            if (-not $Force -and $null -ne $script:ConfigCache -and $script:ConfigFilePath -eq $Path) {
                $stopwatch.Stop()
                return (Get-ResultObject -Success $true -Data $script:ConfigCache -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
            }

            if (-not (Test-Path $Path)) {
                throw [System.IO.FileNotFoundException]::new("Configuration file not found at path: '$Path'")
            }

            # Load file content
            $content = Get-Content -Raw -Path $Path -ErrorAction Stop
            $configObj = ConvertFrom-Json -InputObject $content -ErrorAction Stop

            # Run integrity checks
            $validation = Test-ReleaseConfig -Config $configObj
            if (-not $validation.Success) {
                return $validation
            }

            # Populate Memory Cache
            $script:ConfigCache = $configObj
            $script:ConfigFilePath = $Path

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data $configObj -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Failed to load release configuration: $_" -Category "ConfigurationLoad" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Save-ReleaseConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Config
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            # 1. Run Schema validation first before backing up or writing
            $null = Test-ReleaseConfigSchema -Config $Config

            # 2. Automated backup of existing file
            if (Test-Path $Path) {
                # Load current file in path to extract version for backup name
                try {
                    $existingContent = Get-Content -Raw -Path $Path -ErrorAction Stop
                    $existingObj = ConvertFrom-Json -InputObject $existingContent -ErrorAction Stop
                    $currentVer = $existingObj.Metadata.Version
                }
                catch {
                    $currentVer = "unknown"
                }

                $backupPath = "$Path.v$($currentVer).bak"
                Copy-Item -Path $Path -Destination $backupPath -Force -ErrorAction Stop
            }

            # 3. Increment configuration version metadata
            $Config.Metadata.Version = [int]$Config.Metadata.Version + 1
            $Config.Metadata.LastUpdated = [DateTime]::UtcNow.ToString("o")

            # 4. Generate integrity hash
            $Config.Metadata.IntegrityHash = $null
            $computedHash = Calculate-ConfigHash -Config $Config
            $Config.Metadata.IntegrityHash = $computedHash

            # 5. Serialize and save to file path
            $jsonContent = ConvertTo-Json -InputObject $Config -Depth 10
            $jsonContent | Out-File -FilePath $Path -Encoding utf8 -Force -ErrorAction Stop

            # 6. Update cached records
            $script:ConfigCache = $Config
            $script:ConfigFilePath = $Path

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data $Config -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Failed to save release configuration: $_" -Category "ConfigurationSave" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Update-ReleaseConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Clients', 'Servers', 'Applications', 'Environments', 'Settings', 'Credentials')]
        [string]$Section,

        [Parameter(Mandatory = $true)]
        [object]$Value
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            if ($null -eq $script:ConfigCache) {
                throw "No configuration has been loaded into memory. Call Get-ReleaseConfig first."
            }

            # Update cache target section
            $script:ConfigCache.$Section = $Value

            # Validate memory configuration integrity
            $null = Test-ReleaseConfigSchema -Config $script:ConfigCache

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data $script:ConfigCache -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Configuration update failed: $_" -Category "ConfigurationUpdate" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Resolve-ReleaseSecret {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CredentialName
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            if ($null -eq $script:ConfigCache) {
                throw "No configuration cache loaded. Load a config file containing credential mappings first."
            }

            $credItem = $null
            foreach ($c in $script:ConfigCache.Credentials) {
                if ($c.CredentialName -eq $CredentialName) {
                    $credItem = $c
                    break
                }
            }

            if ($null -eq $credItem) {
                throw "Credential named '$CredentialName' was not found in the configuration credentials."
            }

            # In production, integrate with Vault API, KeePass, or Credential Manager.
            # E.g. call standard Windows Cmdlet Get-Secret / Get-Credentials.
            # We return a resolved descriptor demonstrating secure credential store lookup abstraction.
            $resolvedValue = "[SECURE_RESOLVED] Provider: $($credItem.SecretStoreProvider) | Path: $($credItem.SecretPath)"

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data $resolvedValue -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Failed resolving secret '$CredentialName': $_" -Category "SecretResolution" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

Export-ModuleMember -Function @(
    'Get-ReleaseConfig',
    'Save-ReleaseConfig',
    'Update-ReleaseConfig',
    'Test-ReleaseConfig',
    'Resolve-ReleaseSecret'
)
