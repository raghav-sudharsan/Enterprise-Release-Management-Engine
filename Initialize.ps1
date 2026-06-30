# Initialize.ps1 - Initialization script for the Enterprise Release Management Engine
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]
    $Environment = $null,

    [Parameter(Mandatory = $false)]
    [string]
    $ConfigOverridePath = $null
)

# 1. Determine local engine root path
$EngineRoot = $PSScriptRoot
if ($null -eq $EngineRoot -or $EngineRoot -eq '') {
    $EngineRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
}

# 2. Locate and import Core module immediately for logging and models
$coreManifest = Join-Path $EngineRoot "modules\Core\Core.psd1"
$coreScriptModule = Join-Path $EngineRoot "modules\Core\Core.psm1"

$coreModulePath = $null
if (Test-Path $coreManifest) {
    $coreModulePath = $coreManifest
} elseif (Test-Path $coreScriptModule) {
    $coreModulePath = $coreScriptModule
} else {
    throw [System.IO.FileNotFoundException]::new("Core module not found at '$coreManifest' or '$coreScriptModule'. Engine cannot start.")
}

try {
    $coreModule = Import-Module -Name $coreModulePath -PassThru -Force -ErrorAction Stop
}
catch {
    throw [System.Management.Automation.CmdletInvocationException]::new("Fatal: Failed to import Core module: $_", $_.Exception)
}

# Now Core functions (Write-EngineLog, Merge-EngineObject, etc.) are available

# 3. Load configurations
$defaultConfigPath = Join-Path $EngineRoot "config\settings.json"
if (-not (Test-Path $defaultConfigPath)) {
    throw [System.IO.FileNotFoundException]::new("Default configuration file settings.json not found at '$defaultConfigPath'.")
}

Write-EngineLog -Level "DEBUG" -Message "Loading default configuration from '$defaultConfigPath'."

try {
    $configContent = Get-Content -Raw -Path $defaultConfigPath -ErrorAction Stop
    $config = ConvertFrom-Json -InputObject $configContent -ErrorAction Stop
}
catch {
    throw [System.FormatException]::new("Failed to parse settings.json: $_", $_.Exception)
}

# Determine final environment
$resolvedEnv = $config.Engine.Environment
if (-not [string]::IsNullOrEmpty($Environment)) {
    $resolvedEnv = $Environment
}
$config.Engine.Environment = $resolvedEnv

# Check for environment-specific config file (e.g. settings.Production.json)
$envConfigPath = Join-Path $EngineRoot "config\settings.$resolvedEnv.json"
if (Test-Path $envConfigPath) {
    Write-EngineLog -Level "DEBUG" -Message "Loading environment-specific configuration from '$envConfigPath'."
    try {
        $envConfigContent = Get-Content -Raw -Path $envConfigPath -ErrorAction Stop
        $envConfig = ConvertFrom-Json -InputObject $envConfigContent -ErrorAction Stop
        $config = Merge-EngineObject -Primary $config -Secondary $envConfig
    }
    catch {
        Write-EngineLog -Level "WARN" -Message "Failed to load/parse environment config from '$envConfigPath': $_"
    }
}

# Check for settings.user.json for developer local overrides
$userConfigPath = Join-Path $EngineRoot "config\settings.user.json"
if (Test-Path $userConfigPath) {
    Write-EngineLog -Level "DEBUG" -Message "Loading developer override configuration from '$userConfigPath'."
    try {
        $userConfigContent = Get-Content -Raw -Path $userConfigPath -ErrorAction Stop
        $userConfig = ConvertFrom-Json -InputObject $userConfigContent -ErrorAction Stop
        $config = Merge-EngineObject -Primary $config -Secondary $userConfig
    }
    catch {
        Write-EngineLog -Level "WARN" -Message "Failed to load/parse user config from '$userConfigPath': $_"
    }
}

# Check for Config Override Path parameter
if (-not [string]::IsNullOrEmpty($ConfigOverridePath)) {
    if (Test-Path $ConfigOverridePath) {
        Write-EngineLog -Level "DEBUG" -Message "Loading override configuration parameter from '$ConfigOverridePath'."
        try {
            $overrideContent = Get-Content -Raw -Path $ConfigOverridePath -ErrorAction Stop
            $overrideConfig = ConvertFrom-Json -InputObject $overrideContent -ErrorAction Stop
            $config = Merge-EngineObject -Primary $config -Secondary $overrideConfig
        }
        catch {
            throw [System.FormatException]::new("Failed to parse config override file from '$ConfigOverridePath': $_", $_.Exception)
        }
    } else {
        throw [System.IO.FileNotFoundException]::new("Config override file not found at '$ConfigOverridePath'.")
    }
}

# 4. Resolve relative paths to absolute paths
$pathProps = @('ModulesDirectory', 'LogsDirectory', 'TempDirectory')
foreach ($prop in $pathProps) {
    if ($null -ne $config.Paths -and $null -ne $config.Paths.$prop) {
        $rawPath = $config.Paths.$prop
        if (-not [System.IO.Path]::IsPathRooted($rawPath)) {
            $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path $EngineRoot $rawPath))
            $config.Paths.$prop = $resolvedPath
        }
    }
}

# Ensure Logs and Temp directories exist
if ($config.Logging.LogToFile -and $null -ne $config.Paths.LogsDirectory) {
    if (-not (Test-Path $config.Paths.LogsDirectory)) {
        $null = New-Item -ItemType Directory -Path $config.Paths.LogsDirectory -Force
    }
}
if ($null -ne $config.Paths.TempDirectory) {
    if (-not (Test-Path $config.Paths.TempDirectory)) {
        $null = New-Item -ItemType Directory -Path $config.Paths.TempDirectory -Force
    }
}

# Update module-level configuration state for Core logger
Set-EngineConfig -Config $config

Write-EngineLog -Level "INFO" -Message "Initializing $($config.Engine.Name) v$($config.Engine.Version) (Env: $resolvedEnv)"

# 5. Discover and load modules (excluding Core which is already loaded)
$loadedModules = [ordered]@{
    'Core' = $coreModule
}

$modulesDir = $config.Paths.ModulesDirectory
if (Test-Path $modulesDir) {
    $moduleFolders = Get-ChildItem -Path $modulesDir -Directory
    foreach ($folder in $moduleFolders) {
        if ($folder.Name -eq 'Core') { continue }
        
        $manifestPath = Join-Path $folder.FullName "$($folder.Name).psd1"
        $scriptModulePath = Join-Path $folder.FullName "$($folder.Name).psm1"
        
        $moduleToImport = $null
        if (Test-Path $manifestPath) {
            $moduleToImport = $manifestPath
        } elseif (Test-Path $scriptModulePath) {
            $moduleToImport = $scriptModulePath
        }
        
        if ($null -ne $moduleToImport) {
            Write-EngineLog -Level "DEBUG" -Message "Importing module '$($folder.Name)' from '$moduleToImport'."
            try {
                $imported = Import-Module -Name $moduleToImport -PassThru -Force -ErrorAction Stop
                $loadedModules[$folder.Name] = $imported
            }
            catch {
                Write-EngineLog -Level "ERROR" -Message "Failed to import module '$($folder.Name)'." -Exception $_.Exception
                throw
            }
        }
    }
}

# 6. Construct and return the Engine Context object
$engineContext = [ordered]@{
    Config        = $config
    Environment   = $resolvedEnv
    Modules       = $loadedModules
    EngineRoot    = $EngineRoot
    InitializedAt = [DateTime]::UtcNow
}

return [PSCustomObject]$engineContext
