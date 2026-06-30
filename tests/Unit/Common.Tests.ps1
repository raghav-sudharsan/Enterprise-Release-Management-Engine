# Common.Tests.ps1 - Unit tests for Common module

$engineRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$commonModulePath = Join-Path $engineRoot "Modules\Common\Common.psd1"

Import-Module -Name $commonModulePath -Force

Describe "Common Module Unit Tests" {
    
    Context "New-EngineResult constructor" {
        It "Creates a correctly structured result object with all required properties" {
            $ex = [System.NullReferenceException]::new("Null Ref")
            $res = New-EngineResult -Success $true -Module "TestMod" -Function "TestFunc" -Message "Passed successfully" -ErrorCode "Code-01" -Exception $ex -Data "Payload" -Duration 120

            $res.Success | Should Be $true
            $res.Module | Should Be "TestMod"
            $res.Function | Should Be "TestFunc"
            $res.Message | Should Be "Passed successfully"
            $res.ErrorCode | Should Be "Code-01"
            $res.Exception.Message | Should Be "Null Ref"
            $res.Data | Should Be "Payload"
            $res.Duration | Should Be 120
            $res.Timestamp | Should Not Be $null
        }
    }

    Context "Format-EngineException formatter" {
        It "Recursively formats nested inner exceptions and traces stack paths" {
            $inner = [System.IO.FileNotFoundException]::new("File Not Found")
            $outer = [System.InvalidOperationException]::new("Invalid state", $inner)

            $formatted = Format-EngineException -Exception $outer
            $formatted | Should Match "System.InvalidOperationException"
            $formatted | Should Match "Invalid state"
            $formatted | Should Match "System.IO.FileNotFoundException"
            $formatted | Should Match "File Not Found"
        }
    }

    Context "Get-EngineEnvironment utility" {
        It "Successfully resolves active env variables and utilizes fallbacks" {
            $key = "ERME_TEMP_ENV_VAR_TEST"
            [System.Environment]::SetEnvironmentVariable($key, "ActiveValue")

            try {
                $val = Get-EngineEnvironment -Name $key -DefaultValue "FallbackValue"
                $val | Should Be "ActiveValue"

                $fallback = Get-EngineEnvironment -Name "NON_EXISTENT_VAR_XYZZY" -DefaultValue "FallbackValue"
                $fallback | Should Be "FallbackValue"
            }
            finally {
                [System.Environment]::SetEnvironmentVariable($key, $null)
            }
        }
    }
}
