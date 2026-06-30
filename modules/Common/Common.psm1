# Common.psm1 - Helper utilities for ERME

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function New-EngineResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [bool]$Success,

        [Parameter(Mandatory = $true)]
        [string]$Module,

        [Parameter(Mandatory = $true)]
        [string]$Function,

        [Parameter(Mandatory = $true)]
        [string]$Message,

        [Parameter(Mandatory = $false)]
        [string]$ErrorCode = $null,

        [Parameter(Mandatory = $false)]
        [System.Exception]$Exception = $null,

        [Parameter(Mandatory = $false)]
        $Data = $null,

        [Parameter(Mandatory = $false)]
        [long]$Duration = 0
    )
    process {
        return [PSCustomObject][ordered]@{
            Success    = $Success
            Module     = $Module
            Function   = $Function
            Message    = $Message
            ErrorCode  = $ErrorCode
            Exception  = $Exception
            Timestamp  = [DateTime]::UtcNow
            Duration   = $Duration
            Data       = $Data
        }
    }
}

function Format-EngineException {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Exception]$Exception
    )
    process {
        $builder = [System.Text.StringBuilder]::new()
        $current = $Exception
        $depth = 0
        while ($null -ne $current) {
            $indent = "  " * $depth
            if ($depth -gt 0) {
                [void]$builder.AppendLine("$indent--- Inner Exception ---")
            }
            [void]$builder.AppendLine("$($indent)Type: $($current.GetType().FullName)")
            [void]$builder.AppendLine("$($indent)Message: $($current.Message)")
            if ($null -ne $current.StackTrace) {
                [void]$builder.AppendLine("$($indent)StackTrace:")
                $current.StackTrace -split "`r?`n" | ForEach-Object {
                    [void]$builder.AppendLine("$($indent)  $_")
                }
            }
            $current = $current.InnerException
            $depth++
        }
        return $builder.ToString()
    }
}

function Get-EngineEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $false)]
        [string]$DefaultValue = $null
    )
    process {
        $val = [System.Environment]::GetEnvironmentVariable($Name)
        if ($null -eq $val -or $val -eq '') {
            return $DefaultValue
        }
        return $val
    }
}

$script:EngineConfig = $null

function Set-EngineConfig {
    [CmdletBinding()]
    param([object]$Config)
    process {
        $script:EngineConfig = $Config
    }
}

function Get-EngineConfig {
    [CmdletBinding()]
    param()
    process {
        return $script:EngineConfig
    }
}

Export-ModuleMember -Function @(
    'New-EngineResult',
    'Format-EngineException',
    'Get-EngineEnvironment',
    'Set-EngineConfig',
    'Get-EngineConfig'
)
