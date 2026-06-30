# Configuration.Tests.ps1 - Unit tests for Configuration module

$engineRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$commonPath = Join-Path $engineRoot "Modules\Common\Common.psd1"
$configPath = Join-Path $engineRoot "Modules\Configuration\Configuration.psd1"

Import-Module -Name $commonPath -Force
Import-Module -Name $configPath -Force

Describe "Configuration Module Unit Tests" {
    $script:TestConfigDir = Join-Path $PSScriptRoot "test_config"
    $script:TestConfigFile = Join-Path $script:TestConfigDir "settings.json"

    Context "Default Configuration Creation" {
        It "Creates missing settings.json files with correct structures" {
            try {
                if (Test-Path $script:TestConfigFile) { Remove-Item $script:TestConfigFile -Force }

                $initRes = Initialize-DefaultConfig -Path $script:TestConfigFile
                $initRes.Success | Should Be $true
                (Test-Path $script:TestConfigFile) | Should Be $true

                $loadRes = Get-ReleaseConfig -Path $script:TestConfigFile
                $loadRes.Success | Should Be $true
                $loadRes.Data.Metadata.Version | Should Be 1
            }
            finally {
                if (Test-Path $script:TestConfigDir) {
                    Remove-Item -Path $script:TestConfigDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    Context "Save, Load, Caching, and Backups" {
        It "Enforces caching and creates backup version files during saves" {
            try {
                # Create default config
                $initRes = Initialize-DefaultConfig -Path $script:TestConfigFile
                $config = $initRes.Data

                # Save config (increments version metadata to 2, backs up v1)
                $saveRes = Save-ReleaseConfig -Config $config -Path $script:TestConfigFile
                $saveRes.Success | Should Be $true
                $saveRes.Data.Metadata.Version | Should Be 2

                # Verify version backup v1 was created
                (Test-Path "$script:TestConfigFile.v1.bak") | Should Be $true

                # Verify Cache reads
                $loadRes = Get-ReleaseConfig -Path $script:TestConfigFile
                $loadRes.Success | Should Be $true
                $loadRes.Message | Should Match "cache"
            }
            finally {
                if (Test-Path $script:TestConfigDir) {
                    Remove-Item -Path $script:TestConfigDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    Context "Negative Validation Tests" {
        It "Fails loaded operations on invalid JSON syntax" {
            try {
                if (-not (Test-Path $script:TestConfigDir)) { New-Item -ItemType Directory -Path $script:TestConfigDir -Force }
                "{ invalid json: }" | Out-File -FilePath $script:TestConfigFile -Encoding utf8

                $loadRes = Get-ReleaseConfig -Path $script:TestConfigFile -Force
                $loadRes.Success | Should Be $false
                $loadRes.ErrorCode | Should Be "ConfigLoadError"
                $loadRes.Message | Should Match "JSON"
            }
            finally {
                if (Test-Path $script:TestConfigDir) {
                    Remove-Item -Path $script:TestConfigDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }

        It "Fails loaded operations when mandatory configuration sections are missing" {
            try {
                if (-not (Test-Path $script:TestConfigDir)) { New-Item -ItemType Directory -Path $script:TestConfigDir -Force }
                
                # Missing 'Logging' section
                $badConfig = [PSCustomObject]@{
                    Metadata = [PSCustomObject]@{ Version = 1; SchemaVersion = "1.0.0" }
                    Engine = [PSCustomObject]@{ Name = "ERME" }
                    Paths = [PSCustomObject]@{ ModulesDirectory = "M"; LogsDirectory = "L" }
                }
                ConvertTo-Json -InputObject $badConfig | Out-File -FilePath $script:TestConfigFile -Encoding utf8

                $loadRes = Get-ReleaseConfig -Path $script:TestConfigFile -Force
                $loadRes.Success | Should Be $false
                $loadRes.ErrorCode | Should Be "InvalidConfigSchema"
            }
            finally {
                if (Test-Path $script:TestConfigDir) {
                    Remove-Item -Path $script:TestConfigDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
