# Logging.Tests.ps1 - Unit tests for Logging module

$engineRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$commonPath = Join-Path $engineRoot "Modules\Common\Common.psd1"
$loggingPath = Join-Path $engineRoot "Modules\Logging\Logging.psd1"

Import-Module -Name $commonPath -Force
Import-Module -Name $loggingPath -Force

Describe "Logging Module Unit Tests" {
    $script:TestLogDir = Join-Path $PSScriptRoot "test_logs"

    Context "Log Write Integration" {
        It "Concurrently outputs plaintext and JSON files under dynamic directories" {
            try {
                $config = [PSCustomObject]@{
                    Paths = [PSCustomObject]@{
                        LogsDirectory = $script:TestLogDir
                    }
                    Logging = [PSCustomObject]@{
                        MinLogLevel = "INFO"
                        LogToConsole = $false
                        LogToFile = $true
                        JsonLogging = $true
                        MaxLogFileSizeMb = 10
                        MaxLogFilesRetention = 5
                    }
                }

                $res = Write-ReleaseLog -Message "TEST MESSAGE WRITE" -Level "INFO" -Category "Deployment" -ConfigOverride $config
                $res.Success | Should Be $true

                $todayStr = [DateTime]::Now.ToString("yyyy-MM-dd")
                $dailyPath = Join-Path $script:TestLogDir $todayStr
                (Test-Path $dailyPath) | Should Be $true

                $txtFile = Join-Path $dailyPath "deployment.log"
                $jsonFile = Join-Path $dailyPath "deployment.json"

                (Test-Path $txtFile) | Should Be $true
                (Test-Path $jsonFile) | Should Be $true

                # Read and check contents
                (Get-Content -Path $txtFile -Raw) | Should Match "TEST MESSAGE WRITE"
                (Get-Content -Path $jsonFile -Raw) | Should Match "TEST MESSAGE WRITE"
            }
            finally {
                if (Test-Path $script:TestLogDir) {
                    Remove-Item -Path $script:TestLogDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }

        It "Filters out log messages below the minimum severity level" {
            $config = [PSCustomObject]@{
                Paths = [PSCustomObject]@{ LogsDirectory = $script:TestLogDir }
                Logging = [PSCustomObject]@{
                    MinLogLevel = "ERROR"
                    LogToConsole = $false
                    LogToFile = $true
                }
            }

            $res = Write-ReleaseLog -Message "DEBUG MESSAGE" -Level "DEBUG" -Category "Application" -ConfigOverride $config
            $res.Success | Should Be $true
            $res.Data | Should Be "Filtered"
        }
    }

    Context "Log Rotation and Thread Safety" {
        It "Rotates active log file when it exceeds the size threshold limit" {
            $logFile = Join-Path $PSScriptRoot "rotation_test.log"
            try {
                # Create fake big file
                "A" * 1024 | Out-File -FilePath $logFile -Encoding utf8
                
                # Force rotation on a very low limit (e.g. 0.0001 MB = 100 bytes)
                $res = Start-LogRotation -FilePath $logFile -MaxFileSizeMb 0.0001 -MaxRetention 2
                $res.Success | Should Be $true
                $res.Data | Should Be "Rotated"

                # Original file rotated to .1
                (Test-Path "$logFile.1") | Should Be $true
            }
            finally {
                if (Test-Path $logFile) { Remove-Item $logFile -Force }
                if (Test-Path "$logFile.1") { Remove-Item "$logFile.1" -Force }
            }
        }
    }
}
