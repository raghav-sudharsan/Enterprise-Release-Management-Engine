# Bootstrap.ps1 - Environment check and bootstrapper for the Enterprise Release Management Engine
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]
    $Environment = $null,

    [Parameter(Mandatory = $false)]
    [string]
    $ConfigPath = $null
)

# 1. Verify PowerShell Version
$psVersion = $PSVersionTable.PSVersion
if ($psVersion.Major -lt 5 -or ($psVersion.Major -eq 5 -and $psVersion.Minor -lt 1)) {
    Write-Error "Unsupported PowerShell version: $($psVersion.ToString()). The Release Management Engine requires PowerShell 5.1 or later."
    exit 1
}

# 2. Check Execution Policy
$policy = Get-ExecutionPolicy -Scope Process
if ($policy -eq 'Restricted') {
    $currentPolicy = Get-ExecutionPolicy
    if ($currentPolicy -eq 'Restricted') {
        Write-Warning "Current ExecutionPolicy is 'Restricted'. Running scripts may fail."
        Write-Warning "To execute this script, consider running: Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process"
    }
}

# 3. Determine Root Path
$EngineRoot = $PSScriptRoot
if ($null -eq $EngineRoot -or $EngineRoot -eq '') {
    $EngineRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
}

# 4. Resolve and Validate Main.ps1 exists
$mainPath = Join-Path $EngineRoot "Main.ps1"
if (-not (Test-Path $mainPath)) {
    Write-Error "Main orchestrator not found at '$mainPath'."
    exit 1
}

Write-Host "Bootstrapping Enterprise Release Management Engine..." -ForegroundColor Green
Write-Host "OS: $([System.Environment]::OSVersion.VersionString)" -ForegroundColor Gray
Write-Host "PowerShell: $($psVersion.ToString())" -ForegroundColor Gray

# 5. Build dynamic arguments for Main.ps1
$mainParams = @{}
if (-not [string]::IsNullOrEmpty($Environment)) {
    $mainParams["Environment"] = $Environment
}
if (-not [string]::IsNullOrEmpty($ConfigPath)) {
    $mainParams["ConfigPath"] = $ConfigPath
}

# 6. Execute Main.ps1 and return standard result
$result = & $mainPath @mainParams
return $result
