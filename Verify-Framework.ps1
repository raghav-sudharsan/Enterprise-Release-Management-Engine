# Verify-Framework.ps1 - Integration and verification tests for the Engine Foundation

$EngineRoot = $PSScriptRoot
if ($null -eq $EngineRoot -or $EngineRoot -eq '') {
    $EngineRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
}

$bootstrapPath = Join-Path $EngineRoot "Bootstrap.ps1"
if (-not (Test-Path $bootstrapPath)) {
    Write-Error "Bootstrap.ps1 not found."
    exit 1
}

Write-Host "=============================================" -ForegroundColor Cyan
Write-Host "RUNNING ENTERPRISE ENGINE VERIFICATION TESTS" -ForegroundColor Cyan
Write-Host "=============================================" -ForegroundColor Cyan

# Test Case 1: Standard Execution (Success Flow)
Write-Host "`n[Test 1] Executing Standard Bootstrap (Development)..." -ForegroundColor Yellow
$result1 = & $bootstrapPath -Environment "Development"

$color1 = if ($result1.Success) { "Green" } else { "Red" }
Write-Host "`nTest 1 Result Verification:" -ForegroundColor Gray
Write-Host " - Success Status: $($result1.Success) (Expected: True)" -ForegroundColor $color1
Write-Host " - Execution Time: $($result1.ExecutionTimeMs)ms" -ForegroundColor Gray
Write-Host " - Loaded Modules: $(($result1.Data.LoadedModules) -join ', ')" -ForegroundColor Gray
Write-Host " - Warning Count: $($result1.Warnings.Count)" -ForegroundColor Gray
Write-Host " - Error Count: $($result1.Errors.Count)" -ForegroundColor Gray

if (-not $result1.Success) {
    Write-Error "Test 1 failed! Result Success was False."
    exit 1
}

# Test Case 2: Log File Verification
Write-Host "`n[Test 2] Verifying Log File Output..." -ForegroundColor Yellow
$logDir = Join-Path $EngineRoot "logs"
$logPath = Join-Path $logDir "engine.log"

if (Test-Path $logPath) {
    $logLines = Get-Content -Path $logPath -Tail 5
    Write-Host " - Log file exists at: $logPath" -ForegroundColor Green
    Write-Host " - Last 5 log lines:" -ForegroundColor Gray
    $logLines | ForEach-Object { Write-Host "   $_" -ForegroundColor DarkGray }
} else {
    Write-Error "Test 2 failed! Log file not found at $logPath."
    exit 1
}

# Test Case 3: Error Handling & Resilience (Failure Flow)
Write-Host "`n[Test 3] Executing with Missing Config Path (Expect Failure Result)..." -ForegroundColor Yellow
$result3 = & $bootstrapPath -ConfigPath "non_existent_config_file.json"

Write-Host "`nTest 3 Result Verification:" -ForegroundColor Gray
$color3 = if (-not $result3.Success) { "Green" } else { "Red" }
$color4 = if ($result3.Errors.Count -gt 0) { "Green" } else { "Red" }
Write-Host " - Success Status: $($result3.Success) (Expected: False)" -ForegroundColor $color3
Write-Host " - Error Count: $($result3.Errors.Count) (Expected: > 0)" -ForegroundColor $color4
if ($result3.Errors.Count -gt 0) {
    Write-Host " - Error Message: $($result3.Errors[0].Message)" -ForegroundColor Gray
    Write-Host " - Error Category: $($result3.Errors[0].Category)" -ForegroundColor Gray
}

if ($result3.Success) {
    Write-Error "Test 3 failed! Result Success was True but should have been False."
    exit 1
}

Write-Host "`n=============================================" -ForegroundColor Cyan
Write-Host "ALL FOUNDATION VERIFICATION TESTS PASSED" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Cyan
