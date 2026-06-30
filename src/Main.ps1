# Main.ps1 - Core execution orchestration for ERME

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
$initPath = Join-Path $PSScriptRoot "Initialize.ps1"

if (-not (Test-Path $initPath)) {
    $stopwatch.Stop()
    return [PSCustomObject]@{
        Success    = $false
        Module     = "Orchestration"
        Function   = "Main"
        Message    = "Initialization script not found at '$initPath'"
        ErrorCode  = "OrchestrationError"
        Exception  = $null
        Timestamp  = [DateTime]::UtcNow
        Duration   = $stopwatch.ElapsedMilliseconds
        Data       = $null
    }
}

try {
    # Dot source initialization logic
    . $initPath

    $initRes = Initialize-ReleaseEngine -ConfigPath $ConfigPath -Environment $Environment
    if (-not $initRes.Success) {
        $stopwatch.Stop()
        return $initRes
    }

    # Logging confirmation check
    $null = Write-ReleaseLog -Message "Engine orchestrator completed core foundation self-check." -Level "INFO" -Category "Application"

    $stopwatch.Stop()
    # Return the initialization config data as successful orchestration result
    return New-EngineResult -Success $true -Module "Orchestration" -Function "Main" -Message "Orchestration run completed successfully" -Data $initRes.Data -Duration $stopwatch.ElapsedMilliseconds
}
catch {
    $stopwatch.Stop()
    
    # Try calling trace exception formatter if Common module was loaded
    $errMsg = $_.ToString()
    if (Get-Command -Name Format-EngineException -ErrorAction SilentlyContinue) {
        $errMsg = Format-EngineException -Exception $_.Exception
    }

    # Attempt to write error to release log
    if (Get-Command -Name Write-ReleaseLog -ErrorAction SilentlyContinue) {
        $null = Write-ReleaseLog -Message "CRITICAL ENGINE UNHANDLED EXCEPTION: $errMsg" -Level "ERROR" -Category "Application" -Exception $_.Exception
    }

    return [PSCustomObject]@{
        Success    = $false
        Module     = "Orchestration"
        Function   = "Main"
        Message    = "Unhandled orchestrator exception: $errMsg"
        ErrorCode  = "CriticalEngineError"
        Exception  = $_.Exception
        Timestamp  = [DateTime]::UtcNow
        Duration   = $stopwatch.ElapsedMilliseconds
        Data       = $null
    }
}
