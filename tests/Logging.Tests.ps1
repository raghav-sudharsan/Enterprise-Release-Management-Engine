# Logging.Tests.ps1 - Pester tests for Logging module

$parentPath = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineRoot = Split-Path $parentPath -Parent
$coreModulePath = Join-Path $engineRoot "modules\Core\Core.psd1"
$loggingModulePath = Join-Path $engineRoot "modules\Logging\Logging.psd1"

# Import both modules to wire up configuration and shared structures
Import-Module -Name $coreModulePath -Force
Import-Module -Name $loggingModulePath -Force

Describe "Logging Module Tests" {
    $script:TestLogsDir = Join-Path $PSScriptRoot "test_logs"
    if (-not (Test-Path $script:TestLogsDir)) {
        $null = New-Item -ItemType Directory -Path $script:TestLogsDir -Force
    }

    Context "Write-ReleaseLog Integration" {
        It "Successfully writes a log line to file" {
            try {
                $configMock = [PSCustomObject]@{
                    Logging = [PSCustomObject]@{
                        MinLogLevel = "TRACE"
                        LogToConsole = $false
                        LogToFile = $true
                        JsonLogging = $true
                        MaxLogFileSizeMb = 10.0
                        MaxLogFilesRetention = 5
                    }
                    Paths = [PSCustomObject]@{
                        LogsDirectory = $script:TestLogsDir
                    }
                }
                
                Set-EngineConfig -Config $configMock

                $result = Write-ReleaseLog -Message "Test Deployment Log Event" -Level "INFO" -Category "Deployment"
                
                $result.Success | Should Be $true
                
                $dateStr = [DateTime]::Now.ToString("yyyy-MM-dd")
                $logFile = Join-Path $script:TestLogsDir "$dateStr\deployment.log"
                $jsonFile = Join-Path $script:TestLogsDir "$dateStr\deployment.json"
                
                (Test-Path $logFile) | Should Be $true
                (Test-Path $jsonFile) | Should Be $true
                
                $logContent = Get-Content -Path $logFile -Raw
                $logContent | Should Match '\[INFO\] Test Deployment Log Event'
                
                $jsonContent = Get-Content -Path $jsonFile -Raw
                $jsonObj = ConvertFrom-Json -InputObject $jsonContent
                $jsonObj.Message | Should Be "Test Deployment Log Event"
                $jsonObj.Level | Should Be "INFO"
                $jsonObj.Category | Should Be "Deployment"
            }
            finally {
                if (Test-Path $script:TestLogsDir) {
                    Remove-Item -Path $script:TestLogsDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }

        It "Filters out log levels below the MinLogLevel" {
            try {
                $configMock = [PSCustomObject]@{
                    Logging = [PSCustomObject]@{
                        MinLogLevel = "WARN"
                        LogToConsole = $false
                        LogToFile = $true
                        JsonLogging = $false
                        MaxLogFileSizeMb = 10.0
                        MaxLogFilesRetention = 5
                    }
                    Paths = [PSCustomObject]@{
                        LogsDirectory = $script:TestLogsDir
                    }
                }
                
                Set-EngineConfig -Config $configMock

                $dateStr = [DateTime]::Now.ToString("yyyy-MM-dd")
                $logFile = Join-Path $script:TestLogsDir "$dateStr\application.log"
                if (Test-Path $logFile) { Remove-Item $logFile -Force }

                # Info is below Warn, should not write
                $resultInfo = Write-ReleaseLog -Message "Filtered info" -Level "INFO" -Category "Application"
                $resultInfo.Data | Should Be "LogLevelFiltered"
                (Test-Path $logFile) | Should Be $false

                # Warn is equal to Warn, should write
                $resultWarn = Write-ReleaseLog -Message "Not filtered warn" -Level "WARN" -Category "Application"
                $resultWarn.Data | Should Be "Logged"
                (Test-Path $logFile) | Should Be $true
            }
            finally {
                if (Test-Path $script:TestLogsDir) {
                    Remove-Item -Path $script:TestLogsDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    Context "Log Rotation Tests" {
        It "Rotates a file when it exceeds the maximum size limit" {
            try {
                $dateStr = [DateTime]::Now.ToString("yyyy-MM-dd")
                $logFolder = Join-Path $script:TestLogsDir $dateStr
                $testLogFile = Join-Path $logFolder "rotation_test.log"
                
                if (-not (Test-Path $logFolder)) {
                    $null = New-Item -ItemType Directory -Path $logFolder -Force
                }
                if (Test-Path $testLogFile) { Remove-Item $testLogFile -Force }
                
                # Create a small file that exceeds 0.01 MB (10.24 KB)
                $data = "A" * 512
                for ($i = 0; $i -lt 30; $i++) {
                    $data | Out-File -FilePath $testLogFile -Append -Encoding utf8
                }
                
                $rotationResult = Start-LogRotation -FilePath $testLogFile -MaxFileSizeMb 0.01 -MaxRetention 2
                
                $rotationResult.Success | Should Be $true
                $rotationResult.Data | Should Be "Rotated"
                
                (Test-Path "$testLogFile.1") | Should Be $true
                (Test-Path $testLogFile) | Should Be $false
            }
            finally {
                if (Test-Path $script:TestLogsDir) {
                    Remove-Item -Path $script:TestLogsDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
