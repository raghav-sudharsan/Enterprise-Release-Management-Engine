# Main.ps1 - Core execution orchestration for Enterprise Release Management Engine
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]
    $Environment = $null,

    [Parameter(Mandatory = $false)]
    [string]
    $ConfigPath = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Start execution timer
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

# Initialize collections for warnings and errors
$errorsList = [System.Collections.Generic.List[object]]::new()
$warningsList = [System.Collections.Generic.List[string]]::new()

$context = $null

try {
    # 1. Determine local engine root path
    $EngineRoot = $PSScriptRoot
    if ($null -eq $EngineRoot -or $EngineRoot -eq '') {
        $EngineRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
    }

    # 2. Invoke Initialize.ps1 to build Context and load modules
    $initPath = Join-Path $EngineRoot "Initialize.ps1"
    if (-not (Test-Path $initPath)) {
        throw [System.IO.FileNotFoundException]::new("Initialization script Initialize.ps1 not found at '$initPath'.")
    }

    Write-Host "Initializing release engine..." -ForegroundColor Cyan

    $initParams = @{}
    if (-not [string]::IsNullOrEmpty($Environment)) {
        $initParams["Environment"] = $Environment
    }
    if (-not [string]::IsNullOrEmpty($ConfigPath)) {
        $initParams["ConfigOverridePath"] = $ConfigPath
    }

    # Execute initialization
    $context = & $initPath @initParams

    Write-EngineLog -Level "INFO" -Message "Engine context established successfully."
    Write-EngineLog -Level "DEBUG" -Message "Modules loaded: $(($context.Modules.Keys) -join ', ')"

    # --- Phase 1 Run Execution Foundation Placeholders ---
    # Under subsequent phases, this is where the pipeline execution engine would process release components.
    # For Phase 1, we validate engine loading and report status.
    Write-EngineLog -Level "INFO" -Message "Executing Engine Foundation self-check..."

    # Perform basic sanity verification of loaded environment
    $runData = [ordered]@{
        Status          = "Operational"
        EngineName      = $context.Config.Engine.Name
        EngineVersion   = $context.Config.Engine.Version
        Environment     = $context.Environment
        LoadedModules   = $context.Modules.Keys
        Timestamp       = [DateTime]::UtcNow
    }

    Write-EngineLog -Level "INFO" -Message "Foundation self-check complete. Engine status: Operational."

    # Stop timing and build success result
    $stopwatch.Stop()
    
    $result = New-EngineResult `
        -Success $true `
        -Data ([PSCustomObject]$runData) `
        -Errors @($errorsList.ToArray()) `
        -Warnings @($warningsList.ToArray()) `
        -ExecutionTimeMs $stopwatch.ElapsedMilliseconds

    return $result
}
catch {
    $stopwatch.Stop()

    # Fallback to write error to console if Core module is not yet loaded
    $errorMessage = $_.Exception.Message
    $formattedEx = $_
    
    # Try formatting exception using Core helper if available
    try {
        if (Get-Command -Name Format-EngineException -ErrorAction SilentlyContinue) {
            $formattedEx = Format-EngineException -Exception $_.Exception
        }
    }
    catch {
        # Fallback
    }

    # Log to host/console
    Write-Host "CRITICAL ENGINE ERROR: $errorMessage" -ForegroundColor Red
    if ($null -ne $_.Exception.StackTrace) {
        Write-Host "Stack Trace: $($_.Exception.StackTrace)" -ForegroundColor Red
    }

    # Generate standard error object
    $errObj = $null
    try {
        if (Get-Command -Name New-EngineError -ErrorAction SilentlyContinue) {
            $errObj = New-EngineError `
                -Message $errorMessage `
                -Category "EngineInitialization" `
                -Exception $_.Exception
        }
    }
    catch {
        # Fallback to raw error hashtable if functions not loaded
        $errObj = [PSCustomObject]@{
            Message   = $errorMessage
            Category  = "EngineInitialization"
            Timestamp = [DateTime]::UtcNow
            Exception = $_.Exception
        }
    }

    $errorsList.Add($errObj)

    # Build and return standard failure result
    # We try to use the constructor, otherwise fallback to manual custom object instantiation
    try {
        $result = New-EngineResult `
            -Success $false `
            -Errors @($errorsList.ToArray()) `
            -Warnings @($warningsList.ToArray()) `
            -ExecutionTimeMs $stopwatch.ElapsedMilliseconds
    }
    catch {
        $result = [PSCustomObject]@{
            Success         = $false
            Data            = $null
            Errors          = @($errorsList.ToArray())
            Warnings        = @($warningsList.ToArray())
            ExecutionTimeMs = $stopwatch.ElapsedMilliseconds
        }
    }

    return $result
}
