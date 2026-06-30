# Configuration.psm1 - Configuration module for ERME

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Private script-scoped state
$script:ConfigCache = @{}

function Get-LocalResult {
    param(
        [bool]$Success,
        [string]$Function,
        [string]$Message,
        [string]$ErrorCode = $null,
        [System.Exception]$Exception = $null,
        $Data = $null,
        [long]$Duration = 0
    )
    if (Get-Command -Name New-EngineResult -ErrorAction SilentlyContinue) {
        return New-EngineResult -Success $Success -Module "Configuration" -Function $Function -Message $Message -ErrorCode $ErrorCode -Exception $Exception -Data $Data -Duration $Duration
    }
    return [PSCustomObject][ordered]@{
        Success    = $Success
        Module     = "Configuration"
        Function   = $Function
        Message    = $Message
        ErrorCode  = $ErrorCode
        Exception  = $Exception
        Timestamp  = [DateTime]::UtcNow
        Duration   = $Duration
        Data       = $Data
    }
}

function Test-ReleaseConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Config
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            # 1. Enforce required sections
            $required = @('Metadata', 'Engine', 'Paths', 'Logging')
            foreach ($section in $required) {
                if ($null -eq $Config.$section) {
                    throw "Missing mandatory configuration section: '$section'"
                }
            }

            # 2. Metadata audits
            if ($null -eq $Config.Metadata.Version -or $null -eq $Config.Metadata.SchemaVersion) {
                throw "Metadata section must contain 'Version' and 'SchemaVersion' properties."
            }

            # 3. Paths validation
            if ($null -eq $Config.Paths.ModulesDirectory -or $null -eq $Config.Paths.LogsDirectory) {
                throw "Paths section must define 'ModulesDirectory' and 'LogsDirectory'."
            }

            $stopwatch.Stop()
            return (Get-LocalResult -Success $true -Function "Test-ReleaseConfig" -Message "Schema validation passed" -Data $true -Duration $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            return (Get-LocalResult -Success $false -Function "Test-ReleaseConfig" -Message "Schema validation failed: $_" -ErrorCode "SchemaValidationError" -Exception $_.Exception -Duration $stopwatch.ElapsedMilliseconds)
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
        try {
            # Return cached if valid and Force is not specified
            if (-not $Force -and $script:ConfigCache.ContainsKey($Path)) {
                $stopwatch.Stop()
                return (Get-LocalResult -Success $true -Function "Get-ReleaseConfig" -Message "Configuration loaded from memory cache" -Data $script:ConfigCache[$Path] -Duration $stopwatch.ElapsedMilliseconds)
            }

            if (-not (Test-Path $Path)) {
                throw [System.IO.FileNotFoundException]::new("Configuration file not found at path: '$Path'")
            }

            $content = Get-Content -Raw -Path $Path -ErrorAction Stop
            
            # Catch parsing errors for JSON
            $configObj = $null
            try {
                $configObj = ConvertFrom-Json -InputObject $content -ErrorAction Stop
            }
            catch {
                throw "Invalid JSON structure: $_"
            }

            # Schema validation
            $schemaCheck = Test-ReleaseConfig -Config $configObj
            if (-not $schemaCheck.Success) {
                $stopwatch.Stop()
                return (Get-LocalResult -Success $false -Function "Get-ReleaseConfig" -Message "Configuration schema validation failed" -ErrorCode "InvalidConfigSchema" -Exception $schemaCheck.Exception -Duration $stopwatch.ElapsedMilliseconds)
            }

            # Update cache
            $script:ConfigCache[$Path] = $configObj

            $stopwatch.Stop()
            return (Get-LocalResult -Success $true -Function "Get-ReleaseConfig" -Message "Configuration loaded successfully" -Data $configObj -Duration $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            return (Get-LocalResult -Success $false -Function "Get-ReleaseConfig" -Message "Failed to load configuration: $_" -ErrorCode "ConfigLoadError" -Exception $_.Exception -Duration $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Save-ReleaseConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Config,

        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            # Validate schema first
            $schemaCheck = Test-ReleaseConfig -Config $Config
            if (-not $schemaCheck.Success) {
                $stopwatch.Stop()
                return (Get-LocalResult -Success $false -Function "Save-ReleaseConfig" -Message "Cannot save invalid configuration payload" -ErrorCode "InvalidConfigSchema" -Exception $schemaCheck.Exception -Duration $stopwatch.ElapsedMilliseconds)
            }

            # Backup current config file if it exists
            if (Test-Path $Path) {
                $currentVer = "unknown"
                try {
                    $existingContent = Get-Content -Raw -Path $Path -ErrorAction SilentlyContinue
                    $existingObj = ConvertFrom-Json -InputObject $existingContent -ErrorAction SilentlyContinue
                    if ($null -ne $existingObj.Metadata.Version) {
                        $currentVer = $existingObj.Metadata.Version
                    }
                }
                catch {}

                $backupPath = "$Path.v$($currentVer).bak"
                Copy-Item -Path $Path -Destination $backupPath -Force -ErrorAction Stop
            }

            # Increment version metadata
            $Config.Metadata.Version = [int]$Config.Metadata.Version + 1
            $Config.Metadata.LastUpdated = [DateTime]::UtcNow.ToString("o")

            # Serialize and save to file path
            $jsonContent = ConvertTo-Json -InputObject $Config -Depth 10
            $jsonContent | Out-File -FilePath $Path -Encoding utf8 -Force -ErrorAction Stop

            # Update cached memory
            $script:ConfigCache[$Path] = $Config

            $stopwatch.Stop()
            return (Get-LocalResult -Success $true -Function "Save-ReleaseConfig" -Message "Configuration saved and version incremented" -Data $Config -Duration $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            return (Get-LocalResult -Success $false -Function "Save-ReleaseConfig" -Message "Failed to save configuration: $_" -ErrorCode "ConfigSaveError" -Exception $_.Exception -Duration $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Initialize-DefaultConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            if (Test-Path $Path) {
                $stopwatch.Stop()
                return (Get-LocalResult -Success $true -Function "Initialize-DefaultConfig" -Message "Configuration already exists" -Data $true -Duration $stopwatch.ElapsedMilliseconds)
            }

            $defaultConfig = [PSCustomObject]@{
                Metadata = [PSCustomObject]@{
                    Version = 1
                    SchemaVersion = "1.0.0"
                    LastUpdated = [DateTime]::UtcNow.ToString("o")
                }
                Engine = [PSCustomObject]@{
                    Name = "Enterprise Release Management Engine"
                    Environment = "Development"
                }
                Paths = [PSCustomObject]@{
                    ModulesDirectory = "Modules"
                    LogsDirectory = "logs"
                    OutputDirectory = "output"
                    TempDirectory = "temp"
                }
                Logging = [PSCustomObject]@{
                    MinLogLevel = "INFO"
                    LogToConsole = $true
                    LogToFile = $true
                    JsonLogging = $true
                    MaxLogFileSizeMb = 10
                    MaxLogFilesRetention = 5
                    ConsoleColors = [PSCustomObject]@{
                        TRACE = "DarkGray"
                        DEBUG = "Gray"
                        INFO  = "White"
                        WARN  = "Yellow"
                        ERROR = "Red"
                        AUDIT = "Cyan"
                    }
                }
            }

            # Create parent folder if missing
            $parentDir = Split-Path -Parent $Path
            if (-not [string]::IsNullOrEmpty($parentDir) -and -not (Test-Path $parentDir)) {
                $null = New-Item -ItemType Directory -Path $parentDir -Force -ErrorAction Stop
            }

            $jsonContent = ConvertTo-Json -InputObject $defaultConfig -Depth 10
            $jsonContent | Out-File -FilePath $Path -Encoding utf8 -Force -ErrorAction Stop

            $stopwatch.Stop()
            return (Get-LocalResult -Success $true -Function "Initialize-DefaultConfig" -Message "Default configuration created successfully" -Data $defaultConfig -Duration $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            return (Get-LocalResult -Success $false -Function "Initialize-DefaultConfig" -Message "Failed to initialize default config: $_" -ErrorCode "ConfigInitError" -Exception $_.Exception -Duration $stopwatch.ElapsedMilliseconds)
        }
    }
}

Export-ModuleMember -Function @(
    'Get-ReleaseConfig',
    'Save-ReleaseConfig',
    'Test-ReleaseConfig',
    'Initialize-DefaultConfig'
)
