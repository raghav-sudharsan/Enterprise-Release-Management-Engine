# Initialize.ps1 - Runtime and environment initialization for ERME

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Initialize-ReleaseEngine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [string]$ConfigPath = $null,

        [Parameter(Mandatory = $false)]
        [string]$Environment = $null
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        
        # 1. Determine Engine Root directory path
        $engineRoot = Split-Path $PSScriptRoot -Parent

        # 2. Dynamic Module Import Paths
        $commonPath = Join-Path $engineRoot "Modules\Common\Common.psd1"
        $loggingPath = Join-Path $engineRoot "Modules\Logging\Logging.psd1"
        $configPathMod = Join-Path $engineRoot "Modules\Configuration\Configuration.psd1"

        try {
            # Force Import Common first
            Import-Module -Name $commonPath -Force -ErrorAction Stop
            Import-Module -Name $loggingPath -Force -ErrorAction Stop
            Import-Module -Name $configPathMod -Force -ErrorAction Stop
        }
        catch {
            $stopwatch.Stop()
            return [PSCustomObject]@{
                Success    = $false
                Module     = "Initialization"
                Function   = "Initialize-ReleaseEngine"
                Message    = "Failed to import core modules: $_"
                ErrorCode  = "ModuleImportError"
                Exception  = $_.Exception
                Timestamp  = [DateTime]::UtcNow
                Duration   = $stopwatch.ElapsedMilliseconds
                Data       = $null
            }
        }

        try {
            # 3. Load Engine Configuration Settings
            $resolvedConfigPath = $ConfigPath
            if ([string]::IsNullOrEmpty($resolvedConfigPath)) {
                $resolvedConfigPath = Join-Path $engineRoot "Config\Settings.json"
            }

            # Initialize Default Config if Settings.json is missing
            if (-not (Test-Path $resolvedConfigPath)) {
                $initDefault = Initialize-DefaultConfig -Path $resolvedConfigPath
                if (-not $initDefault.Success) {
                    throw "Failed to initialize default configuration file: $($initDefault.Message)"
                }
            }

            $loadRes = Get-ReleaseConfig -Path $resolvedConfigPath -Force
            if (-not $loadRes.Success) {
                throw $loadRes.Message
            }

            $config = $loadRes.Data

            # Override Environment value if passed explicitly
            if (-not [string]::IsNullOrEmpty($Environment)) {
                $config.Engine.Environment = $Environment
            }

            # Cache the Engine config dynamically
            Set-EngineConfig -Config $config

            # 4. Folder validation & creation of workspace targets
            $pathsToValidate = @('LogsDirectory', 'OutputDirectory', 'TempDirectory')
            foreach ($pathName in $pathsToValidate) {
                if ($null -ne $config.Paths.$pathName) {
                    $targetPath = $config.Paths.$pathName
                    if (-not [System.IO.Path]::IsPathRooted($targetPath)) {
                        $targetPath = Join-Path $engineRoot $targetPath
                    }
                    if (-not (Test-Path $targetPath)) {
                        $null = New-Item -ItemType Directory -Path $targetPath -Force -ErrorAction Stop
                    }
                }
            }

            # 5. Bootstrap Logging Initialization self-check
            $logCheck = Write-ReleaseLog -Message "Engine runtime initialized successfully. Environment: $($config.Engine.Environment)" -Level "INFO" -Category "Application"
            if (-not $logCheck.Success) {
                throw "Logging system self-check failed: $($logCheck.Message)"
            }

            $stopwatch.Stop()
            return New-EngineResult -Success $true -Module "Initialization" -Function "Initialize-ReleaseEngine" -Message "Engine initialization completed successfully" -Data $config -Duration $stopwatch.ElapsedMilliseconds
        }
        catch {
            $stopwatch.Stop()
            return New-EngineResult -Success $false -Module "Initialization" -Function "Initialize-ReleaseEngine" -Message "Engine initialization failed: $_" -ErrorCode "InitializationError" -Exception $_.Exception -Duration $stopwatch.ElapsedMilliseconds
        }
    }
}
