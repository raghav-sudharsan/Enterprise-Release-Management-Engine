# Logging.psm1 - Logging module for Enterprise Release Management Engine

# Private helpers for standalone result mapping
function Get-ResultObject {
    param(
        [bool]$Success,
        $Data = $null,
        $Errors = @(),
        $Warnings = @(),
        [long]$ExecutionTimeMs = 0
    )
    if (Get-Command -Name New-EngineResult -ErrorAction SilentlyContinue) {
        return New-EngineResult -Success $Success -Data $Data -Errors $Errors -Warnings $Warnings -ExecutionTimeMs $ExecutionTimeMs
    }
    return [PSCustomObject]@{
        Success         = $Success
        Data            = $Data
        Errors          = $Errors
        Warnings        = $Warnings
        ExecutionTimeMs = $ExecutionTimeMs
    }
}

function Get-ErrorObject {
    param(
        [string]$Message,
        [string]$Category = 'Logging',
        $Exception = $null
    )
    if (Get-Command -Name New-EngineError -ErrorAction SilentlyContinue) {
        return New-EngineError -Message $Message -Category $Category -Exception $Exception
    }
    return [PSCustomObject]@{
        Message      = $Message
        Category     = $Category
        Timestamp    = [DateTime]::UtcNow
        Exception    = $Exception
        TargetObject = $null
    }
}

function Out-LogFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [Parameter(Mandatory = $true)]
        [string]$Content,
        [Parameter(Mandatory = $true)]
        [double]$MaxFileSizeMb,
        [Parameter(Mandatory = $true)]
        [int]$MaxRetention
    )
    process {
        # Replace non-alphanumeric chars to make valid mutex name
        $cleanPath = $FilePath -replace '[^a-zA-Z0-9]', '_'
        if ($cleanPath.Length -gt 200) {
            $cleanPath = $cleanPath.Substring($cleanPath.Length - 200)
        }
        $mutexName = "Local\ERME_Log_$cleanPath"
        $mutex = New-Object System.Threading.Mutex($false, $mutexName)
        $acquired = $false
        try {
            # Wait up to 5 seconds to acquire lock
            $acquired = $mutex.WaitOne(5000)
            if ($acquired) {
                # Append line to file
                $Content | Out-File -FilePath $FilePath -Append -Encoding utf8 -ErrorAction Stop
                
                # Check log rotation
                $null = Start-LogRotation -FilePath $FilePath -MaxFileSizeMb $MaxFileSizeMb -MaxRetention $MaxRetention
            } else {
                Write-Warning "Mutex acquisition timed out for path: $FilePath"
            }
        }
        finally {
            if ($null -ne $mutex) {
                if ($acquired) {
                    $mutex.ReleaseMutex()
                }
                $mutex.Dispose()
            }
        }
    }
}

function Start-LogRotation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [Parameter(Mandatory = $false)]
        [double]$MaxFileSizeMb = 10,

        [Parameter(Mandatory = $false)]
        [int]$MaxRetention = 5
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            if (-not (Test-Path $FilePath)) {
                $stopwatch.Stop()
                return (Get-ResultObject -Success $true -Data "FileDoesNotExist" -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
            }

            $fileInfo = Get-Item -Path $FilePath -ErrorAction Stop
            $maxSizeBytes = $MaxFileSizeMb * 1024 * 1024

            if ($fileInfo.Length -le $maxSizeBytes) {
                $stopwatch.Stop()
                return (Get-ResultObject -Success $true -Data "RotationNotNeeded" -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
            }

            # Rotate historical backups
            for ($i = $MaxRetention - 1; $i -ge 1; $i--) {
                $oldFile = "$FilePath.$i"
                $newFile = "$FilePath.$($i + 1)"
                if (Test-Path $oldFile) {
                    if (Test-Path $newFile) {
                        Remove-Item -Path $newFile -Force -ErrorAction Stop
                    }
                    Rename-Item -Path $oldFile -NewName (Split-Path $newFile -Leaf) -Force -ErrorAction Stop
                }
            }

            $rotatedFile = "$FilePath.1"
            if (Test-Path $rotatedFile) {
                Remove-Item -Path $rotatedFile -Force -ErrorAction Stop
            }
            
            Rename-Item -Path $FilePath -NewName (Split-Path $rotatedFile -Leaf) -Force -ErrorAction Stop

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data "Rotated" -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Log rotation failed for $($FilePath): $_" -Category "LogRotation" -Exception $_.Exception
            return (Get-ResultObject -Success $false -Errors @($errObj) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Write-ReleaseLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [Parameter(Mandatory = $false)]
        [ValidateSet('INFO', 'WARN', 'ERROR', 'DEBUG', 'TRACE', 'AUDIT')]
        [string]$Level = 'INFO',

        [Parameter(Mandatory = $false)]
        [ValidateSet('Deployment', 'Application', 'Audit')]
        [string]$Category = 'Application',

        [Parameter(Mandatory = $false)]
        [System.Exception]$Exception = $null,

        [Parameter(Mandatory = $false)]
        [object]$Payload = $null
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()
        $warnings = [System.Collections.Generic.List[string]]::new()

        try {
            $config = $null
            if (Get-Command -Name Get-EngineConfig -ErrorAction SilentlyContinue) {
                $config = Get-EngineConfig
            }

            # Config Fallbacks
            $minLogLevelName = 'INFO'
            $logToConsole = $true
            $logToFile = $true
            $jsonLogging = $true
            $maxLogFileSizeMb = 10
            $maxLogFilesRetention = 5
            $logsDir = "logs"
            $colors = @{
                'TRACE' = 'DarkGray'
                'DEBUG' = 'Gray'
                'INFO'  = 'White'
                'WARN'  = 'Yellow'
                'ERROR' = 'Red'
                'AUDIT' = 'Cyan'
            }

            if ($null -ne $config) {
                if ($null -ne $config.Logging) {
                    if ($null -ne $config.Logging.MinLogLevel) { $minLogLevelName = $config.Logging.MinLogLevel }
                    if ($null -ne $config.Logging.LogToConsole) { $logToConsole = $config.Logging.LogToConsole }
                    if ($null -ne $config.Logging.LogToFile) { $logToFile = $config.Logging.LogToFile }
                    if ($null -ne $config.Logging.JsonLogging) { $jsonLogging = $config.Logging.JsonLogging }
                    if ($null -ne $config.Logging.MaxLogFileSizeMb) { $maxLogFileSizeMb = $config.Logging.MaxLogFileSizeMb }
                    if ($null -ne $config.Logging.MaxLogFilesRetention) { $maxLogFilesRetention = $config.Logging.MaxLogFilesRetention }
                    if ($null -ne $config.Logging.ConsoleColors) { $colors = $config.Logging.ConsoleColors }
                }
                if ($null -ne $config.Paths -and $null -ne $config.Paths.LogsDirectory) {
                    $logsDir = $config.Paths.LogsDirectory
                }
            }

            $levels = @{
                'TRACE' = 0
                'DEBUG' = 1
                'INFO'  = 2
                'WARN'  = 3
                'ERROR' = 4
                'AUDIT' = 5
            }

            $currentVal = 2
            if ($levels.ContainsKey($Level.ToUpper())) {
                $currentVal = $levels[$Level.ToUpper()]
            }

            $minVal = 2
            if ($levels.ContainsKey($minLogLevelName.ToUpper())) {
                $minVal = $levels[$minLogLevelName.ToUpper()]
            }

            if ($currentVal -lt $minVal) {
                $stopwatch.Stop()
                return (Get-ResultObject -Success $true -Data "LogLevelFiltered" -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
            }

            $timestampStr = [DateTime]::Now.ToString("yyyy-MM-dd HH:mm:ss.fff")
            $dateFolderStr = [DateTime]::Now.ToString("yyyy-MM-dd")

            # 1. Console Writer
            if ($logToConsole) {
                $color = 'White'
                if ($null -ne $colors -and $null -ne $colors[$Level]) {
                    $color = $colors[$Level]
                }
                $consoleLine = "[$timestampStr] [$Level] [$Category] $Message"
                if ($null -ne $Exception) {
                    $formattedEx = $Exception.Message
                    if (Get-Command -Name Format-EngineException -ErrorAction SilentlyContinue) {
                        $formattedEx = Format-EngineException -Exception $Exception
                    }
                    $consoleLine += "`n$formattedEx"
                }
                Write-Host $consoleLine -ForegroundColor $color
            }

            # 2. File Writer
            if ($logToFile) {
                if (-not [System.IO.Path]::IsPathRooted($logsDir)) {
                    $engineRoot = $PSScriptRoot
                    if ($null -eq $engineRoot -or $engineRoot -eq '') {
                        $engineRoot = [System.IO.Directory]::GetCurrentDirectory()
                    }
                    $logsDir = [System.IO.Path]::GetFullPath((Join-Path $engineRoot $logsDir))
                }

                $dailyLogsDir = Join-Path $logsDir $dateFolderStr
                if (-not (Test-Path $dailyLogsDir)) {
                    $null = New-Item -ItemType Directory -Path $dailyLogsDir -Force -ErrorAction Stop
                }

                $categoryNameLower = $Category.ToLower()
                $textFilePath = Join-Path $dailyLogsDir "$categoryNameLower.log"
                $jsonFilePath = Join-Path $dailyLogsDir "$categoryNameLower.json"

                # Text format file write
                $textLine = "[$timestampStr] [$Level] $Message"
                if ($null -ne $Exception) {
                    $formattedEx = $Exception.Message
                    if (Get-Command -Name Format-EngineException -ErrorAction SilentlyContinue) {
                        $formattedEx = Format-EngineException -Exception $Exception
                    }
                    $textLine += "`n$formattedEx"
                }

                Out-LogFile -FilePath $textFilePath -Content $textLine -MaxFileSizeMb $maxLogFileSizeMb -MaxRetention $maxLogFilesRetention

                # JSON format file write
                if ($jsonLogging) {
                    $serializedEx = $null
                    if ($null -ne $Exception) {
                        $serializedEx = @{
                            Type       = $Exception.GetType().FullName
                            Message    = $Exception.Message
                            StackTrace = $Exception.StackTrace
                        }
                    }

                    $logObject = [ordered]@{
                        Timestamp = [DateTime]::UtcNow.ToString("o")
                        Level     = $Level
                        Category  = $Category
                        Message   = $Message
                        Exception = $serializedEx
                        Payload   = $Payload
                    }

                    $jsonLine = ConvertTo-Json -InputObject $logObject -Depth 10 -Compress
                    Out-LogFile -FilePath $jsonFilePath -Content $jsonLine -MaxFileSizeMb $maxLogFileSizeMb -MaxRetention $maxLogFilesRetention
                }
            }

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data "Logged" -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Failed writing to log streams: $_" -Category "Logging" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

Export-ModuleMember -Function @(
    'Write-ReleaseLog',
    'Start-LogRotation'
)
