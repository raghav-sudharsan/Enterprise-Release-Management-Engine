# Engine.Integration.Tests.ps1 - Core integration tests for Enterprise Release Management Engine

$parentPath = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineRoot = Split-Path $parentPath -Parent

# Import all engine modules dynamically
$modules = @("Core", "Logging", "Configuration", "PackageAnalyzer", "Connectivity", "WinRM")
foreach ($mod in $modules) {
    $path = Join-Path $engineRoot "modules\$mod\$mod.psd1"
    Import-Module -Name $path -Force
}

Describe "Enterprise Release Engine Integration Suite" {
    
    # 1. Folder Structure Validation
    Context "1. Directory Structure Auditing" {
        It "Contains all required workspace directories and configuration configurations" {
            $requiredDirs = @(
                "config",
                "docs",
                "logs",
                "modules\Core",
                "modules\Logging",
                "modules\Configuration",
                "modules\PackageAnalyzer",
                "modules\Connectivity",
                "modules\WinRM",
                "tests"
            )
            foreach ($dir in $requiredDirs) {
                $dirPath = Join-Path $engineRoot $dir
                (Test-Path $dirPath -PathType Container) | Should Be $true
            }

            # Check core files exist
            (Test-Path (Join-Path $engineRoot "Bootstrap.ps1")) | Should Be $true
            (Test-Path (Join-Path $engineRoot "Main.ps1")) | Should Be $true
            (Test-Path (Join-Path $engineRoot "Initialize.ps1")) | Should Be $true
            (Test-Path (Join-Path $engineRoot "config\settings.json")) | Should Be $true
        }
    }

    # 2. Configuration Integration
    Context "2. Configuration System Check" {
        It "Correctly saves configurations, creates versions, and enforces caching" {
            $testConfigPath = Join-Path $PSScriptRoot "test_integration_settings.json"
            $backupRegex = "test_integration_settings\.v\d+\.bak"

            try {
                # Initialize base config object matching schema validator sections
                $baseConfig = [PSCustomObject]@{
                    Metadata = [PSCustomObject]@{
                        Version = 1
                        SchemaVersion = "1.0.0"
                        LastUpdated = $null
                        IntegrityHash = $null
                    }
                    Clients = @(
                        [PSCustomObject]@{ ClientId = "CLI-01"; Name = "Client One" }
                    )
                    Servers = @(
                        [PSCustomObject]@{ ServerId = "SRV-01"; Hostname = "srv1.local"; Role = "Web"; Environment = "Dev" }
                    )
                    Applications = @(
                        [PSCustomObject]@{ AppId = "APP-01"; Name = "App One"; DeploymentPath = "C:\deploy\app1" }
                    )
                    Environments = @(
                        [PSCustomObject]@{ EnvId = "Dev" }
                    )
                    Settings = [PSCustomObject]@{
                        ExecutionTimeoutSeconds = 300
                    }
                    Credentials = @(
                        [PSCustomObject]@{
                            CredentialName = "Deployer"
                            SecretStoreProvider = "AzureKeyVault"
                            SecretPath = "kv-deployer-secret"
                        }
                    )
                }

                # Save base config (version increments to 2)
                $saveRes = Save-ReleaseConfig -Config $baseConfig -Path $testConfigPath
                if (-not $saveRes.Success) {
                    Write-Host "INTEGRATION TEST ERROR 1: $($saveRes.Errors | Out-String)" -ForegroundColor Red
                }
                $saveRes.Success | Should Be $true
                (Test-Path $testConfigPath) | Should Be $true

                # Load config, verify cache and version loading
                $loadRes1 = Get-ReleaseConfig -Path $testConfigPath
                $loadRes1.Success | Should Be $true
                $loadRes1.Data.Metadata.Version | Should Be 2

                # Modify config and save again (triggers version increment to 3 and backup version 2)
                $loadRes1.Data.Settings.ExecutionTimeoutSeconds = 400
                $saveRes2 = Save-ReleaseConfig -Config $loadRes1.Data -Path $testConfigPath
                if (-not $saveRes2.Success) {
                    Write-Host "INTEGRATION TEST ERROR 2: $($saveRes2.Errors | Out-String)" -ForegroundColor Red
                }
                $saveRes2.Success | Should Be $true

                # Verify version incremented to 3
                $loadRes2 = Get-ReleaseConfig -Path $testConfigPath
                $loadRes2.Data.Metadata.Version | Should Be 3

                # Check if backup .bak file was created (for version 2)
                $backupFile = "$testConfigPath.v2.bak"
                (Test-Path $backupFile) | Should Be $true
            }
            finally {
                if (Test-Path $testConfigPath) {
                    Remove-Item -Path $testConfigPath -Force -ErrorAction SilentlyContinue
                }
                # Clean backups
                Get-ChildItem -Path $PSScriptRoot -Filter "*.bak" | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # 3. Logging Integration
    Context "3. Multi-Format Logging Check" {
        It "Writes log files concurrently in plain text and compressed JSON format" {
            $testLogDir = Join-Path $PSScriptRoot "test_integration_logs"

            try {
                # Setup custom log path configs dynamically in Engine Config context
                $customConfig = [PSCustomObject]@{
                    Paths = [PSCustomObject]@{
                        LogsDirectory = $testLogDir
                    }
                    Logging = [PSCustomObject]@{
                        MinLogLevel = 'INFO'
                        LogToFile = $true
                        LogToConsole = $false
                        JsonLogging = $true
                        MaxLogFileSizeMb = 10
                        MaxLogFilesRetention = 5
                    }
                }
                Set-EngineConfig -Config $customConfig

                # Write log entries
                $logRes = Write-ReleaseLog -Message "INTEGRATION TEST MSG" -Level "AUDIT" -Category "Deployment"
                $logRes.Success | Should Be $true

                # Retrieve daily dynamic subfolder
                $todayStr = [DateTime]::Now.ToString("yyyy-MM-dd")
                $dailyPath = Join-Path $testLogDir $todayStr
                (Test-Path $dailyPath -PathType Container) | Should Be $true

                $textFile = Join-Path $dailyPath "deployment.log"
                $jsonFile = Join-Path $dailyPath "deployment.json"

                (Test-Path $textFile) | Should Be $true
                (Test-Path $jsonFile) | Should Be $true

                # Read logs and verify content
                $txtContent = Get-Content -Path $textFile -Raw
                $txtContent | Should Match "INTEGRATION TEST MSG"

                $jsonContent = Get-Content -Path $jsonFile -Raw
                $jsonContent | Should Match "INTEGRATION TEST MSG"
            }
            finally {
                if (Test-Path $testLogDir) {
                    Remove-Item -Path $testLogDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    # 4. Package Analyzer Integration
    Context "4. Package Classifications and Manifests" {
        It "Walks package paths, classifies artifact groups, and exports manifests" {
            $testPkgDir = Join-Path $PSScriptRoot "test_integration_package"
            $testReportDir = Join-Path $PSScriptRoot "test_integration_reports"

            try {
                if (-not (Test-Path $testPkgDir)) { $null = New-Item -ItemType Directory -Path $testPkgDir -Force }
                
                # Setup files representing different categories
                "SELECT 1;" | Out-File -FilePath (Join-Path $testPkgDir "init.sql") -Encoding utf8
                "body {}" | Out-File -FilePath (Join-Path $testPkgDir "site.css") -Encoding utf8
                "console.log(1);" | Out-File -FilePath (Join-Path $testPkgDir "main.js") -Encoding utf8
                "{}" | Out-File -FilePath (Join-Path $testPkgDir "web.config") -Encoding utf8
                "binary" | Out-File -FilePath (Join-Path $testPkgDir "app.dll") -Encoding utf8

                # Create manifest
                $manifestRes = New-ReleaseManifest -FolderPath $testPkgDir -Name "IntegrationPackage" -Version "2.0.0"
                $manifestRes.Success | Should Be $true
                
                $manifest = $manifestRes.Data
                $manifest.Summary.TotalFiles | Should Be 5
                $manifest.Summary.CategoryCounts.SQL | Should Be 1
                $manifest.Summary.CategoryCounts.CSS | Should Be 1
                $manifest.Summary.CategoryCounts.JS | Should Be 1
                $manifest.Summary.CategoryCounts.Config | Should Be 1
                $manifest.Summary.CategoryCounts.BIN | Should Be 1

                # Export html report
                $exportRes = Export-ReleaseReport -Manifest $manifest -OutputPathDir $testReportDir -ReportName "integration_report"
                $exportRes.Success | Should Be $true

                $htmlReport = Join-Path $testReportDir "integration_report.html"
                $jsonReport = Join-Path $testReportDir "integration_report.json"

                (Test-Path $htmlReport) | Should Be $true
                (Test-Path $jsonReport) | Should Be $true
            }
            finally {
                if (Test-Path $testPkgDir) { Remove-Item -Path $testPkgDir -Recurse -Force -ErrorAction SilentlyContinue }
                if (Test-Path $testReportDir) { Remove-Item -Path $testReportDir -Recurse -Force -ErrorAction SilentlyContinue }
            }
        }
    }

    # 5. Connectivity Integration
    Context "5. Network Connection Audits" {
        It "Successfully maps reachability status for local loopbacks and detects failures" {
            # 127.0.0.1 is always reachable and resolves DNS natively
            $resReachable = Test-TargetConnectivity -Hostname "127.0.0.1" -TestPorts @(80) -DiskShare ""
            $resReachable.Success | Should Be $true
            $resReachable.Data.DnsResolved | Should Be $true
            $resReachable.Data.PingSuccess | Should Be $true
            ($resReachable.Data.LatencyMs -ge 0) | Should Be $true

            # Non-existent hostname checks
            $resUnreachable = Test-TargetConnectivity -Hostname "non-existent-link-999-erme.local" -TestPorts @(80) -DiskShare ""
            $resUnreachable.Success | Should Be $true
            $resUnreachable.Data.DnsResolved | Should Be $false
            $resUnreachable.Data.PingSuccess | Should Be $false
        }
    }

    # 6. WinRM Connection Pooling
    Context "6. WinRM Cached Pools & Retry Mechanics" {
        # Initialize mock state global controls
        $global:IntMockSessionId = 501
        $global:IntMockSessionState = "Opened"
        $global:IntNewSessionCalls = 0
        $global:IntThrowOnNewSession = $false

        Mock New-PSSession {
            $global:IntNewSessionCalls++
            if ($global:IntThrowOnNewSession) {
                throw "Transient WSMan Connection Outage"
            }
            return [PSCustomObject]@{
                ComputerName = $ComputerName
                State        = $global:IntMockSessionState
                Id           = $global:IntMockSessionId
            }
        } -ModuleName WinRM

        Mock Remove-PSSession {
            # Mock remove session
        } -ModuleName WinRM

        Mock Invoke-Command {
            return "recovered-data"
        } -ModuleName WinRM

        It "Manages session cache pool and culls closed sessions cleanly" {
            $global:IntMockSessionId = 501
            $global:IntMockSessionState = "Opened"
            $global:IntNewSessionCalls = 0
            $global:IntThrowOnNewSession = $false

            try {
                Clear-WinRMSessionPool
                
                # First retrieve: calls New-PSSession
                $res1 = Get-WinRMSession -ComputerName "localhost"
                $res1.Success | Should Be $true
                $res1.Data.Id | Should Be 501
                
                # Second retrieve: should pull from pool cache
                $res2 = Get-WinRMSession -ComputerName "localhost"
                $res2.Success | Should Be $true
                $res2.Data.Id | Should Be 501
                
                $global:IntNewSessionCalls | Should Be 1
            }
            finally {
                Clear-WinRMSessionPool
                $global:IntNewSessionCalls = 0
            }
        }

        It "Retries remote commands and recreates session if connection is broken" {
            $global:IntNewSessionCalls = 0
            $global:IntThrowOnNewSession = $true # Force throw on attempt 1
            $global:IntMockSessionId = 601
            $global:IntMockSessionState = "Opened"

            # Setup dynamic mock wrapper to toggle throw flag inside WinRM scope
            Mock New-PSSession {
                $global:IntNewSessionCalls++
                if ($global:IntThrowOnNewSession) {
                    $global:IntThrowOnNewSession = $false
                    throw "Transient WSMan Outage"
                }
                return [PSCustomObject]@{
                    ComputerName = $ComputerName
                    State        = $global:IntMockSessionState
                    Id           = $global:IntMockSessionId
                }
            } -ModuleName WinRM

            try {
                Clear-WinRMSessionPool

                $res = Invoke-WinRMCommand -ComputerName "localhost" -ScriptBlock { Write-Output "test" } -RetryCount 1 -RetryIntervalSec 1
                $res.Success | Should Be $true
                $res.Data | Should Be "recovered-data"
                $global:IntNewSessionCalls | Should Be 2
            }
            finally {
                Clear-WinRMSessionPool
                # Clean mock references
                $global:IntMockSessionId = $null
                $global:IntMockSessionState = $null
                $global:IntNewSessionCalls = $null
                $global:IntThrowOnNewSession = $null
            }
        }
    }

    # 7. Standard Result Model Checks
    Context "7. Return Object Schemas" {
        It "Returns Success/Error models matching specification properties" {
            # Verify result model structure
            $res = New-EngineResult -Success $true -Data "Payload" -Warnings @("WarnMsg") -ExecutionTimeMs 15
            $res.Success | Should Be $true
            $res.Data | Should Be "Payload"
            $res.Warnings[0] | Should Be "WarnMsg"
            $res.ExecutionTimeMs | Should Be 15
            
            # Verify error mapping properties
            $err = New-EngineError -Message "Failure message" -Category "SecurityAudit"
            $err.Message | Should Be "Failure message"
            $err.Category | Should Be "SecurityAudit"
            $err.Timestamp | Should Not Be $null
        }
    }

    # 8. Error Handling Boundaries
    Context "8. Global Exception Handling Boundaries" {
        It "Safely intercepts configuration anomalies and logs error models cleanly" {
            $bootstrapPath = Join-Path $engineRoot "Bootstrap.ps1"
            
            # Execute with missing config, check standard exit error models
            $result = & $bootstrapPath -Environment "Development" -ConfigPath "non_existent_override_settings.json"
            $result.Success | Should Be $false
            $result.Errors.Count | Should Be 1
            $result.Errors[0].Category | Should Be "EngineInitialization"
            $result.Errors[0].Message | Should Match "Config override file not found"
        }
    }
}
