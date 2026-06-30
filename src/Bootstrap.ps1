# Bootstrap.ps1 - Environment verify and bootstrap launcher for ERME

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$ConfigPath = $null,

    [Parameter(Mandatory = $false)]
    [string]$Environment = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$psVersion = $PSVersionTable.PSVersion

# 1. Verify PowerShell Version Compatibility (PS 5.1+)
if ($psVersion.Major -lt 5 -or ($psVersion.Major -eq 5 -and $psVersion.Minor -lt 1)) {
    $stopwatch.Stop()
    $err = [System.NotSupportedException]::new("PowerShell version $($psVersion.ToString()) is unsupported. ERME requires PowerShell 5.1 or later.")
    return [PSCustomObject]@{
        Success    = $false
        Module     = "Bootstrap"
        Function   = "Bootstrap"
        Message    = $err.Message
        ErrorCode  = "UnsupportedPowerShellVersion"
        Exception  = $err
        Timestamp  = [DateTime]::UtcNow
        Duration   = $stopwatch.ElapsedMilliseconds
        Data       = $null
    }
}

# 2. Check Process level ExecutionPolicy and Warn SREs
$policy = Get-ExecutionPolicy -Scope Process
if ($policy -eq 'Restricted') {
    $currentPolicy = Get-ExecutionPolicy
    if ($currentPolicy -eq 'Restricted') {
        Write-Warning "Current ExecutionPolicy is 'Restricted'. Run scripts may fail."
        Write-Warning "To allow script executions run: Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process"
    }
}

# 3. Resolve and Validate Main.ps1 existence
$bootstrapRoot = $PSScriptRoot
if ($null -eq $bootstrapRoot -or $bootstrapRoot -eq '') {
    $bootstrapRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
}

$mainPath = Join-Path $bootstrapRoot "Main.ps1"
if (-not (Test-Path $mainPath)) {
    $stopwatch.Stop()
    $err = [System.IO.FileNotFoundException]::new("Orchestration Main not found at '$mainPath'")
    return [PSCustomObject]@{
        Success    = $false
        Module     = "Bootstrap"
        Function   = "Bootstrap"
        Message    = $err.Message
        ErrorCode  = "MainFileNotFound"
        Exception  = $err
        Timestamp  = [DateTime]::UtcNow
        Duration   = $stopwatch.ElapsedMilliseconds
        Data       = $null
    }
}

# 4. Trigger main orchestrator
try {
    $mainParams = @{}
    if (-not [string]::IsNullOrEmpty($ConfigPath)) {
        $mainParams["ConfigPath"] = $ConfigPath
    }
    if (-not [string]::IsNullOrEmpty($Environment)) {
        $mainParams["Environment"] = $Environment
    }

    Write-Host "Bootstrapping Enterprise Release Management Engine..." -ForegroundColor Green
    Write-Host "OS: $([System.Environment]::OSVersion.VersionString)" -ForegroundColor Gray
    Write-Host "PowerShell Version: $($psVersion.ToString())" -ForegroundColor Gray

    $result = & $mainPath @mainParams
    $stopwatch.Stop()
    return $result
}
catch {
    $stopwatch.Stop()
    return [PSCustomObject]@{
        Success    = $false
        Module     = "Bootstrap"
        Function   = "Bootstrap"
        Message    = "Bootstrapping failed with unhandled exception: $_"
        ErrorCode  = "BootstrapFailure"
        Exception  = $_.Exception
        Timestamp  = [DateTime]::UtcNow
        Duration   = $stopwatch.ElapsedMilliseconds
        Data       = $null
    }
}
