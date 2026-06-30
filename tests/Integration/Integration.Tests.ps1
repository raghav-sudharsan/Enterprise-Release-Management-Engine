# Integration.Tests.ps1 - Integration tests for ERME

$engineRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

$bootstrapPath = Join-Path $engineRoot "src\Bootstrap.ps1"
$mainPath = Join-Path $engineRoot "src\Main.ps1"

Describe "ERME Orchestration Integration Tests" {
    
    Context "Bootstrap and Main orchestrator sequence" {
        It "Successfully boot straps the engine and initializes all subsystems" {
            # Execute Bootstrap with a temporary test config override
            $tempConfig = Join-Path $PSScriptRoot "temp_integration_settings.json"
            try {
                if (Test-Path $tempConfig) { Remove-Item $tempConfig -Force }
                
                # Execute bootstrap (triggers Initialize-ReleaseEngine, folder creation, module imports)
                $res = & $bootstrapPath -ConfigPath $tempConfig -Environment "Staging"
                
                # Verify successful integration result object
                $res.Success | Should Be $true
                $res.Module | Should Be "Orchestration"
                $res.Function | Should Be "Main"
                $res.Data.Engine.Environment | Should Be "Staging"
                
                # Ensure logs and output directories created
                (Test-Path (Join-Path $engineRoot $res.Data.Paths.LogsDirectory)) | Should Be $true
                (Test-Path (Join-Path $engineRoot $res.Data.Paths.OutputDirectory)) | Should Be $true
                (Test-Path (Join-Path $engineRoot $res.Data.Paths.TempDirectory)) | Should Be $true
            }
            finally {
                if (Test-Path $tempConfig) { Remove-Item $tempConfig -Force -ErrorAction SilentlyContinue }
                # Clean backups
                Get-ChildItem -Path $PSScriptRoot -Filter "*.bak" | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
    }
}
