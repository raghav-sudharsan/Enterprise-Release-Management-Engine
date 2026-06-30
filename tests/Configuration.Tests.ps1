# Configuration.Tests.ps1 - Pester tests for Configuration module

$parentPath = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineRoot = Split-Path $parentPath -Parent
$coreModulePath = Join-Path $engineRoot "modules\Core\Core.psd1"
$configModulePath = Join-Path $engineRoot "modules\Configuration\Configuration.psd1"

Import-Module -Name $coreModulePath -Force
Import-Module -Name $configModulePath -Force

Describe "Configuration Module Tests" {
    $script:TestDir = Join-Path $PSScriptRoot "test_config"
    $script:TestFile = Join-Path $script:TestDir "release_config.json"

    # Template generator helper
    function Get-TestTemplate {
        return [PSCustomObject]@{
            Metadata = [PSCustomObject]@{
                Version = 1
                SchemaVersion = "1.0.0"
                LastUpdated = "2026-07-01T01:17:02Z"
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
                [PSCustomObject]@{ CredentialName = "IISPoolUser"; SecretStoreProvider = "WinCredManager"; SecretPath = "ERME_IIS_User" }
            )
        }
    }

    Context "Save and Load Operations" {
        It "Successfully saves a valid configuration, creates hash, and updates cache" {
            try {
                if (-not (Test-Path $script:TestDir)) {
                    $null = New-Item -ItemType Directory -Path $script:TestDir -Force
                }
                
                $template = Get-TestTemplate
                $saveResult = Save-ReleaseConfig -Path $script:TestFile -Config $template
                
                $saveResult.Success | Should Be $true
                $saveResult.Data.Metadata.IntegrityHash | Should Not Be $null
                $saveResult.Data.Metadata.Version | Should Be 2 # Save auto-increments version from 1 to 2
                
                (Test-Path $script:TestFile) | Should Be $true

                # Test memory caching on read
                $loadResult = Get-ReleaseConfig -Path $script:TestFile
                $loadResult.Success | Should Be $true
                $loadResult.Data.Metadata.Version | Should Be 2
            }
            finally {
                if (Test-Path $script:TestDir) {
                    Remove-Item -Path $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }

        It "Creates backup version of config file during saves" {
            try {
                if (-not (Test-Path $script:TestDir)) {
                    $null = New-Item -ItemType Directory -Path $script:TestDir -Force
                }
                
                $template = Get-TestTemplate
                $saveResult1 = Save-ReleaseConfig -Path $script:TestFile -Config $template # version becomes 2
                
                $savedConfig = $saveResult1.Data
                $saveResult2 = Save-ReleaseConfig -Path $script:TestFile -Config $savedConfig # version becomes 3
                
                # Should find backup file for version 2
                $backupFile = "$($script:TestFile).v2.bak"
                (Test-Path $backupFile) | Should Be $true
            }
            finally {
                if (Test-Path $script:TestDir) {
                    Remove-Item -Path $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    Context "Integrity and Tamper Verification" {
        It "Fails validation when configuration integrity hash is invalid" {
            try {
                if (-not (Test-Path $script:TestDir)) {
                    $null = New-Item -ItemType Directory -Path $script:TestDir -Force
                }
                
                $template = Get-TestTemplate
                $saveResult = Save-ReleaseConfig -Path $script:TestFile -Config $template
                
                # Modify file content externally (tampering)
                $content = Get-Content -Path $script:TestFile -Raw
                $modifiedContent = $content -replace "srv1.local", "srv-tampered.local"
                $modifiedContent | Out-File -FilePath $script:TestFile -Encoding utf8 -Force
                
                # Load with Force to bypass cache and read file
                $loadResult = Get-ReleaseConfig -Path $script:TestFile -Force
                
                $loadResult.Success | Should Be $false
                $loadResult.Errors[0].Message | Should Match "Integrity Validation Failed"
            }
            finally {
                if (Test-Path $script:TestDir) {
                    Remove-Item -Path $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    Context "Schema Validation and Plaintext Detection" {
        It "Throws security exception if credentials section contains plaintext values" {
            try {
                if (-not (Test-Path $script:TestDir)) {
                    $null = New-Item -ItemType Directory -Path $script:TestDir -Force
                }
                
                $template = Get-TestTemplate
                
                # Violate security rules by adding a plaintext password key
                $badCredential = [PSCustomObject]@{
                    CredentialName = "BadCred"
                    SecretStoreProvider = "Plaintext"
                    SecretPath = "somepath"
                    Password = "my-secret-password-123"
                }
                $template.Credentials = @($badCredential)
                
                $saveResult = Save-ReleaseConfig -Path $script:TestFile -Config $template
                
                $saveResult.Success | Should Be $false
                $saveResult.Errors[0].Message | Should Match "Security Violation: Plaintext secrets are prohibited"
            }
            finally {
                if (Test-Path $script:TestDir) {
                    Remove-Item -Path $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    Context "Secret Store Abstraction" {
        It "Successfully resolves secret path references without storing plaintext values" {
            try {
                if (-not (Test-Path $script:TestDir)) {
                    $null = New-Item -ItemType Directory -Path $script:TestDir -Force
                }
                
                $template = Get-TestTemplate
                $null = Save-ReleaseConfig -Path $script:TestFile -Config $template
                
                # Ensure cache loaded
                $null = Get-ReleaseConfig -Path $script:TestFile
                
                $resolveResult = Resolve-ReleaseSecret -CredentialName "IISPoolUser"
                
                $resolveResult.Success | Should Be $true
                $resolveResult.Data | Should Match "Provider: WinCredManager"
                $resolveResult.Data | Should Match "Path: ERME_IIS_User"
            }
            finally {
                if (Test-Path $script:TestDir) {
                    Remove-Item -Path $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
