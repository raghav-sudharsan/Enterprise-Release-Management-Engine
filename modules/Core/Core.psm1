# Core.psm1 - Core module functionality for Enterprise Release Management Engine

# Script-scoped state for logging and config settings
$script:EngineConfig = $null

function Set-EngineConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]
        $Config
    )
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

function Format-EngineException {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Exception]
        $Exception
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

function New-EngineError {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]
        $Message,

        [Parameter(Mandatory = $false)]
        [string]
        $Category = 'Execution',

        [Parameter(Mandatory = $false)]
        [System.Exception]
        $Exception = $null,

        [Parameter(Mandatory = $false)]
        [object]
        $TargetObject = $null
    )
    process {
        $errorObj = [ordered]@{
            Message      = $Message
            Category     = $Category
            Timestamp    = [DateTime]::UtcNow
            Exception    = $Exception
            TargetObject = $TargetObject
        }
        return [PSCustomObject]$errorObj
    }
}

function New-EngineResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [bool]
        $Success,

        [Parameter(Mandatory = $false)]
        $Data = $null,

        [Parameter(Mandatory = $false)]
        [array]
        $Errors = @(),

        [Parameter(Mandatory = $false)]
        [array]
        $Warnings = @(),

        [Parameter(Mandatory = $false)]
        [long]
        $ExecutionTimeMs = 0
    )
    process {
        $result = [ordered]@{
            Success         = $Success
            Data            = $Data
            Errors          = $Errors
            Warnings        = $Warnings
            ExecutionTimeMs = $ExecutionTimeMs
        }
        return [PSCustomObject]$result
    }
}

function Get-EngineEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]
        $Name,

        [Parameter(Mandatory = $false)]
        [string]
        $DefaultValue = $null
    )
    process {
        $val = [System.Environment]::GetEnvironmentVariable($Name)
        if ($null -eq $val -or $val -eq '') {
            return $DefaultValue
        }
        return $val
    }
}

function Write-EngineLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')]
        [string]
        $Level,

        [Parameter(Mandatory = $true)]
        [string]
        $Message,

        [Parameter(Mandatory = $false)]
        [System.Exception]
        $Exception = $null
    )
    process {
        $levels = @{
            'DEBUG' = 0
            'INFO'  = 1
            'WARN'  = 2
            'ERROR' = 3
        }

        $minLevelName = 'INFO'
        $logToConsole = $true
        $logToFile = $false
        $logFilePath = $null
        $colors = @{
            'DEBUG' = 'Gray'
            'INFO'  = 'White'
            'WARN'  = 'Yellow'
            'ERROR' = 'Red'
        }

        if ($null -ne $script:EngineConfig) {
            if ($null -ne $script:EngineConfig.Logging) {
                if ($null -ne $script:EngineConfig.Logging.MinLogLevel) {
                    $minLevelName = $script:EngineConfig.Logging.MinLogLevel
                }
                if ($null -ne $script:EngineConfig.Logging.LogToConsole) {
                    $logToConsole = $script:EngineConfig.Logging.LogToConsole
                }
                if ($null -ne $script:EngineConfig.Logging.LogToFile) {
                    $logToFile = $script:EngineConfig.Logging.LogToFile
                }
                if ($null -ne $script:EngineConfig.Logging.ConsoleColors) {
                    $colors = $script:EngineConfig.Logging.ConsoleColors
                }
            }
            if ($null -ne $script:EngineConfig.Paths -and $null -ne $script:EngineConfig.Paths.LogsDirectory) {
                $logDir = $script:EngineConfig.Paths.LogsDirectory
                $logFilePath = Join-Path $logDir "engine.log"
            }
        }

        # Resolve min severity value
        $currentVal = 1
        if ($levels.ContainsKey($Level.ToUpper())) {
            $currentVal = $levels[$Level.ToUpper()]
        }
        $minVal = 1
        if ($levels.ContainsKey($minLevelName.ToUpper())) {
            $minVal = $levels[$minLevelName.ToUpper()]
        }

        if ($currentVal -lt $minVal) {
            return
        }

        $timestamp = [DateTime]::Now.ToString("yyyy-MM-dd HH:mm:ss.fff")
        $logLine = "[$timestamp] [$Level] $Message"
        if ($null -ne $Exception) {
            $formattedEx = Format-EngineException -Exception $Exception
            $logLine += "`n$formattedEx"
        }

        # Console write
        if ($logToConsole) {
            $color = 'White'
            if ($null -ne $colors -and $null -ne $colors[$Level]) {
                $color = $colors[$Level]
            }
            Write-Host $logLine -ForegroundColor $color
        }

        # File write
        if ($logToFile -and $null -ne $logFilePath) {
            try {
                $parentDir = Split-Path $logFilePath -Parent
                if ($null -ne $parentDir -and $parentDir -ne '' -and -not (Test-Path $parentDir)) {
                    $null = New-Item -ItemType Directory -Path $parentDir -Force
                }
                $logLine | Out-File -FilePath $logFilePath -Append -Encoding utf8
            }
            catch {
                Write-Warning "Failed to write to log file: $_"
            }
        }
    }
}

function Merge-EngineObject {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [PSCustomObject]$Primary,

        [Parameter(Mandatory = $false)]
        [PSCustomObject]$Secondary
    )
    process {
        if ($null -eq $Primary) { return $Secondary }
        if ($null -eq $Secondary) { return $Primary }

        $merged = [ordered]@{}
        foreach ($prop in $Primary.PSObject.Properties) {
            $merged[$prop.Name] = $prop.Value
        }

        foreach ($prop in $Secondary.PSObject.Properties) {
            if ($merged.Contains($prop.Name)) {
                $val1 = $merged[$prop.Name]
                $val2 = $prop.Value
                if ($val1 -is [System.Management.Automation.PSCustomObject] -and $val2 -is [System.Management.Automation.PSCustomObject]) {
                    $merged[$prop.Name] = Merge-EngineObject -Primary $val1 -Secondary $val2
                } else {
                    $merged[$prop.Name] = $val2
                }
            } else {
                $merged[$prop.Name] = $prop.Value
            }
        }
        return [PSCustomObject]$merged
    }
}

# Export functions explicitly
Export-ModuleMember -Function @(
    'Set-EngineConfig',
    'Get-EngineConfig',
    'New-EngineResult',
    'New-EngineError',
    'Format-EngineException',
    'Write-EngineLog',
    'Get-EngineEnvironment',
    'Merge-EngineObject'
)
