# build.ps1 - CI/CD Build Orchestration and Quality Gates for ERME

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$buildFailed = $false
$failureReason = ""

Write-Host "=============================================" -ForegroundColor Cyan
Write-Host "ERME RUNTIME BUILD & QUALITY ORCHESTRATION" -ForegroundColor Cyan
Write-Host "=============================================" -ForegroundColor Cyan

# 1. Clean output directories
$outputDir = Join-Path $PSScriptRoot "output"
if (Test-Path $outputDir) {
    Remove-Item -Path $outputDir -Recurse -Force -ErrorAction SilentlyContinue
}
$null = New-Item -ItemType Directory -Path $outputDir -Force

# 2. Syntax validation sweeps
Write-Host "`n[Step 1] Executing Syntax Verification..." -ForegroundColor Yellow
$scriptsToVerify = Get-ChildItem -Path $PSScriptRoot -Include @("*.ps1", "*.psm1", "*.psd1") -Recurse | Where-Object { $_.FullName -notlike "*\output\*" -and $_.FullName -notlike "*\.git\*" }

foreach ($script in $scriptsToVerify) {
    try {
        $errors = $null
        $tokens = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script.FullName, [ref]$tokens, [ref]$errors)
        if ($errors.Count -gt 0) {
            Write-Host "Syntax Error in file $($script.FullName):" -ForegroundColor Red
            $errors | ForEach-Object { Write-Host "  L$($_.Extent.StartLineNumber): $($_.Message)" -ForegroundColor Red }
            $buildFailed = $true
            $failureReason = "Syntax errors detected in script files"
        }
    }
    catch {
        Write-Host "Syntax checking failed for $($script.FullName): $_" -ForegroundColor Red
        $buildFailed = $true
        $failureReason = "AST syntax check crashed"
    }
}
if (-not $buildFailed) {
    Write-Host "Syntax verification passed successfully." -ForegroundColor Green
}

# 3. Static Code Analysis (PSScriptAnalyzer checks)
if (-not $buildFailed) {
    Write-Host "`n[Step 2] Executing PSScriptAnalyzer Scans..." -ForegroundColor Yellow
    if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
        Write-Warning "PSScriptAnalyzer module is not installed on this system. Skipping static analysis check."
    } else {
        $rulesPath = Join-Path $PSScriptRoot "build\PSScriptAnalyzerRules.psd1"
        $scanResults = Invoke-ScriptAnalyzer -Path $PSScriptRoot -Settings $rulesPath -Recurse -ExcludeRule @() -ErrorAction SilentlyContinue | Where-Object { $_.Path -notlike "*\output\*" -and $_.Path -notlike "*\.git\*" }

        if ($scanResults.Count -gt 0) {
            Write-Host "PSScriptAnalyzer warnings/errors detected:" -ForegroundColor Red
            $scanResults | ForEach-Object {
                $color = if ($_.Severity -eq 'Error') { "Red" } else { "Yellow" }
                Write-Host "  [$($_.Severity)] $($_.RuleName) in $($_.ScriptName) (L$($_.Line)): $($_.Message)" -ForegroundColor $color
            }
            # Fail build only on PSScriptAnalyzer Errors
            $errorsCount = ($scanResults | Where-Object { $_.Severity -eq 'Error' }).Count
            if ($errorsCount -gt 0) {
                $buildFailed = $true
                $failureReason = "PSScriptAnalyzer detected blocking Error-level static analysis issues."
            } else {
                Write-Host "Static analysis passed with Warning-level warnings (non-blocking)." -ForegroundColor Green
            }
        } else {
            Write-Host "Static code analysis completed successfully with zero issues." -ForegroundColor Green
        }
    }
}

# 4. Execute Unit, Integration, and Acceptance Tests via Pester
if (-not $buildFailed) {
    Write-Host "`n[Step 3] Executing Pester Test Suites & Generating Coverage..." -ForegroundColor Yellow
    if (-not (Get-Module -ListAvailable -Name Pester)) {
        $buildFailed = $true
        $failureReason = "Pester testing framework is not installed on this machine."
    } else {
        # Determine source files to measure coverage
        $sourceFiles = Get-ChildItem -Path (Join-Path $PSScriptRoot "src"), (Join-Path $PSScriptRoot "Modules") -Include @("*.ps1", "*.psm1") -Recurse | Select-Object -ExpandProperty FullName
        
        $xmlReportPath = Join-Path $outputDir "test_results.xml"
        $testsPath = Join-Path $PSScriptRoot "tests"

        try {
            # Execute Pester 3.4.0 compatible test run with coverage
            $pesterRes = Invoke-Pester -Script $testsPath -CodeCoverage $sourceFiles -OutputFile $xmlReportPath -OutputFormat NUnitXml -PassThru

            # Check for Pester test failures
            if ($pesterRes.FailedCount -gt 0) {
                $buildFailed = $true
                $failureReason = "$($pesterRes.FailedCount) test cases failed execution."
            }

            # 5. Code Coverage Analysis & HTML report exports
            $analyzed = 0
            $missed = 0
            if ($null -ne $pesterRes.CodeCoverage) {
                # Safe inspection in case of different Pester version models
                if ($pesterRes.CodeCoverage.GetType().GetProperty('AnalyzedCommands')) {
                    $analyzed = $pesterRes.CodeCoverage.AnalyzedCommands.Count
                    $missed = $pesterRes.CodeCoverage.MissedCommands.Count
                }
            }

            $coveragePercent = 100
            if ($analyzed -gt 0) {
                $coveragePercent = [math]::Round((($analyzed - $missed) / $analyzed) * 100, 2)
            }

            $failedColor = if ($pesterRes.FailedCount -gt 0) { "Red" } else { "Gray" }
            $coverageColor = if ($coveragePercent -lt 85) { "Red" } else { "Green" }

            Write-Host "`nTest Execution Summary:" -ForegroundColor Gray
            Write-Host "  Passed Count : $($pesterRes.PassedCount)" -ForegroundColor Green
            Write-Host "  Failed Count : $($pesterRes.FailedCount)" -ForegroundColor $failedColor
            Write-Host "  Coverage %   : $coveragePercent%" -ForegroundColor $coverageColor

            # Coverage Gate validation (Target Minimum 85%)
            if ($coveragePercent -lt 85) {
                $buildFailed = $true
                $failureReason = "Code coverage is at $coveragePercent%, falling below required minimum threshold of 85%."
            }

            # Export simple HTML summary report and XML reports
            $pesterResGate = if ($coveragePercent -ge 85) { "success" } else { "danger" }
            $htmlReportPath = Join-Path $outputDir "coverage_report.html"
            $htmlTemplate = @"
<!DOCTYPE html>
<html>
<head>
    <title>ERME Code Coverage Summary</title>
    <style>
        body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; background-color: #1e1e1e; color: #d4d4d4; padding: 20px; }
        h1 { color: #569cd6; }
        table { border-collapse: collapse; width: 100%; margin-top: 20px; }
        th, td { border: 1px solid #3c3c3c; padding: 12px; text-align: left; }
        th { background-color: #252526; color: #569cd6; }
        tr:nth-child(even) { background-color: #2d2d2d; }
        .success { color: #4ec9b0; font-weight: bold; }
        .danger { color: #f44747; font-weight: bold; }
    </style>
</head>
<body>
    <h1>ERME Code Coverage Report</h1>
    <p>Generated at: $((Get-Date).ToString("yyyy-MM-dd HH:mm:ss"))</p>
    <table>
        <tr><th>Metric</th><th>Value</th></tr>
        <tr><td>Total Statements Analyzed</td><td>$analyzed</td></tr>
        <tr><td>Statements Missed</td><td>$missed</td></tr>
        <tr><td>Coverage Percentage</td><td class="$pesterResGate">$coveragePercent%</td></tr>
    </table>
</body>
</html>
"@
            $htmlTemplate | Out-File -FilePath $htmlReportPath -Encoding utf8 -Force

            # Write basic XML Coverage report
            $xmlCoveragePath = Join-Path $outputDir "coverage_results.xml"
            $xmlTemplate = @"
<CoverageReport>
  <Summary>
    <AnalyzedCommands>$analyzed</AnalyzedCommands>
    <MissedCommands>$missed</MissedCommands>
    <CoveragePercent>$coveragePercent</CoveragePercent>
  </Summary>
</CoverageReport>
"@
            $xmlTemplate | Out-File -FilePath $xmlCoveragePath -Encoding utf8 -Force
        }
        catch {
            $buildFailed = $true
            $failureReason = "Test execution process encountered unhandled crash: $_"
        }
    }
}

# 6. Finish execution and return appropriate codes
$stopwatch.Stop()
Write-Host "`n=============================================" -ForegroundColor Cyan
if ($buildFailed) {
    Write-Host "BUILD FAILED" -ForegroundColor Red
    Write-Host "Reason: $failureReason" -ForegroundColor Red
    Write-Host "Duration: $($stopwatch.ElapsedMilliseconds)ms" -ForegroundColor Red
    exit 1
} else {
    Write-Host "BUILD SUCCESSFUL" -ForegroundColor Green
    Write-Host "Duration: $($stopwatch.ElapsedMilliseconds)ms" -ForegroundColor Green
    exit 0
}
