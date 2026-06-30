# Acceptance.Tests.ps1 - Acceptance tests for ERME

$engineRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

$bootstrapPath = Join-Path $engineRoot "src\Bootstrap.ps1"
$mainPath = Join-Path $engineRoot "src\Main.ps1"

Describe "ERME Engine Acceptance Suite" {

    Context "Clean environment runtime bootstrap" {
        It "Creates missing folders, loads configs, starts logging, and exits successfully" {
            $acceptanceConfig = Join-Path $PSScriptRoot "acceptance_settings.json"
            $logsDirectory = $null
            
            try {
                if (Test-Path $acceptanceConfig) { Remove-Item $acceptanceConfig -Force }

                # Trigger orchestrator
                $res = & $bootstrapPath -ConfigPath $acceptanceConfig -Environment "Staging"
                
                # Check status
                $res.Success | Should Be $true
                (Test-Path $acceptanceConfig) | Should Be $true

                $logsDirectory = Join-Path $engineRoot $res.Data.Paths.LogsDirectory
                (Test-Path $logsDirectory) | Should Be $true

                # Verify dynamic daily log folder content
                $todayStr = [DateTime]::Now.ToString("yyyy-MM-dd")
                $dailyLogs = Join-Path $logsDirectory $todayStr
                (Test-Path $dailyLogs) | Should Be $true
                
                $appLog = Join-Path $dailyLogs "application.log"
                (Test-Path $appLog) | Should Be $true
                (Get-Content -Path $appLog -Raw) | Should Match "Engine runtime initialized successfully"
            }
            finally {
                if (Test-Path $acceptanceConfig) { Remove-Item $acceptanceConfig -Force -ErrorAction SilentlyContinue }
                if ($null -ne $logsDirectory -and (Test-Path $logsDirectory)) { Remove-Item $logsDirectory -Recurse -Force -ErrorAction SilentlyContinue }
                Get-ChildItem -Path $PSScriptRoot -Filter "*.bak" | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Context "Orchestrator Negative Acceptance Boundaries" {
        It "Fails predictably and formats error traces when loading corrupted configurations" {
            $acceptanceConfig = Join-Path $PSScriptRoot "corrupted_settings.json"
            try {
                if (Test-Path $acceptanceConfig) { Remove-Item $acceptanceConfig -Force }
                
                # Corrupted schema: missing Required Paths block
                $corruptedData = [PSCustomObject]@{
                    Metadata = [PSCustomObject]@{ Version = 1; SchemaVersion = "1.0.0" }
                    Engine = [PSCustomObject]@{ Name = "ERME" }
                    Logging = [PSCustomObject]@{ MinLogLevel = "INFO" }
                }
                ConvertTo-Json -InputObject $corruptedData | Out-File -FilePath $acceptanceConfig -Encoding utf8

                $res = & $bootstrapPath -ConfigPath $acceptanceConfig
                $res.Success | Should Be $false
                $res.ErrorCode | Should Be "InitializationError"
                $res.Message | Should Match "Schema validation failed"
            }
            finally {
                if (Test-Path $acceptanceConfig) { Remove-Item $acceptanceConfig -Force -ErrorAction SilentlyContinue }
            }
        }

        It "Handles missing config file gracefully by initializing default configs" {
            $nonExistentConfig = Join-Path $PSScriptRoot "non_existent_settings.json"
            try {
                if (Test-Path $nonExistentConfig) { Remove-Item $nonExistentConfig -Force }

                $res = & $bootstrapPath -ConfigPath $nonExistentConfig
                $res.Success | Should Be $true
                (Test-Path $nonExistentConfig) | Should Be $true
            }
            finally {
                if (Test-Path $nonExistentConfig) { Remove-Item $nonExistentConfig -Force -ErrorAction SilentlyContinue }
            }
        }

        It "Fails with standard result object when trying to write to read-only directories" {
            $readOnlyConfig = "Z:\InvalidPath_XYZZY\settings.json" # Unresolvable target path
            
            $res = & $bootstrapPath -ConfigPath $readOnlyConfig
            $res.Success | Should Be $false
            $res.ErrorCode | Should Be "InitializationError"
            $res.Message | Should Match "Failed to initialize default configuration"
        }
    }
}
