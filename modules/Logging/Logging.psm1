# Logging.psm1 - Logging module for ERME

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Private helper to build results when Common module is not fully loaded
function Get-LocalResult {
    param(
        [bool]$Success,
        [string]$Function,
        [string]$Message,
        [string]$ErrorCode = $null,
        [System.Exception]$Exception = $null,
        $Data = $null,
        [long]$Duration = 0
    )
    if (Get-Command -Name New-EngineResult -ErrorAction SilentlyContinue) {
        return New-EngineResult -Success $Success -Module "Logging" -Function $Function -Message $Message -ErrorCode $ErrorCode -Exception $Exception -Data $Data -Duration $Duration
    }
    return [PSCustomObject][ordered]@{
        Success    = $Success
        Module     = "Logging"
        Function   = $Function
        Message    = $Message
        ErrorCode  = $ErrorCode
        Exception  = $Exception
        Timestamp  = [DateTime]::UtcNow
        Duration   = $Duration
        Data       = $Data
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
        # Synchronize concurrent file write access using a named Mutex
        $cleanPath = $FilePath -replace '[^a-zA-Z0-9]', '_'
        if ($cleanPath.Length -gt 200) {
            $cleanPath = $cleanPath.Substring($cleanPath.Length - 200)
        }
        $mutexName = "Local\ERME_Log_$cleanPath"
        $mutex = New-Object System.Threading.Mutex($false, $mutexName)
        $acquired = $false
        try {
            $acquired = $mutex.WaitOne(5000)
            if ($acquired) {
                # Append text encoding utf8
                $Content | Out-File -FilePath $FilePath -Append -Encoding utf8 -ErrorAction Stop
                
                # Perform log rotation checks
                $null = Start-LogRotation -FilePath $FilePath -MaxFileSizeMb $MaxFileSizeMb -MaxRetention $MaxRetention
            } else {
                Write-Warning "Mutex acquisition timed out for logging path: $FilePath"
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
                return (Get-LocalResult -Success $true -Function "Start-LogRotation" -Message "File does not exist" -Data "RotationNotNeeded" -Duration $stopwatch.ElapsedMilliseconds)
            }

            $fileInfo = Get-Item -Path $FilePath -ErrorAction Stop
            $maxSizeBytes = $MaxFileSizeMb * 1024 * 1024

            if ($fileInfo.Length -le $maxSizeBytes) {
                $stopwatch.Stop()
                return (Get-LocalResult -Success $true -Function "Start-LogRotation" -Message "Rotation not needed" -Data "RotationNotNeeded" -Duration $stopwatch.ElapsedMilliseconds)
            }

            # Rotate existing history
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
            return (Get-LocalResult -Success $true -Function "Start-LogRotation" -Message "Rotation completed successfully" -Data "Rotated" -Duration $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            return (Get-LocalResult -Success $false -Function "Start-LogRotation" -Message "Log rotation failed: $_" -ErrorCode "LogRotationError" -Exception $_.Exception -Duration $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Get-SafeProperty {
    param(
        $Object,
        [string]$PropertyName,
        $DefaultValue
    )
    if ($null -eq $Object) { return $DefaultValue }
    $prop = $Object.PSObject.Properties[$PropertyName]
    if ($null -ne $prop) {
        return $prop.Value
    }
    return $DefaultValue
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
        [string]$Category = 'Application',

        [Parameter(Mandatory = $false)]
        [System.Exception]$Exception = $null,

        [Parameter(Mandatory = $false)]
        $Payload = $null,

        [Parameter(Mandatory = $false)]
        [object]$ConfigOverride = $null
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            # Retrieve global config from memory cache if available
            $config = $ConfigOverride
            if ($null -eq $config -and (Get-Command -Name Get-EngineConfig -ErrorAction SilentlyContinue)) {
                $config = Get-EngineConfig
            }

            # Config Defaults
            $minLogLevelName = 'INFO'
            $logToConsole = $true
            $logToFile = $true
            $jsonLogging = $true
            $maxLogFileSizeMb = 10
            $maxLogFilesRetention = 5
            $logsDir = 'logs'
            $colors = @{
                'TRACE' = 'DarkGray'
                'DEBUG' = 'Gray'
                'INFO'  = 'White'
                'WARN'  = 'Yellow'
                'ERROR' = 'Red'
                'AUDIT' = 'Cyan'
            }

            # Map options if config present with strict mode safety
            if ($null -ne $config) {
                $configLogging = Get-SafeProperty -Object $config -PropertyName "Logging" -DefaultValue $null
                if ($null -ne $configLogging) {
                    $minLogLevelName = Get-SafeProperty -Object $configLogging -PropertyName "MinLogLevel" -DefaultValue $minLogLevelName
                    $logToConsole = Get-SafeProperty -Object $configLogging -PropertyName "LogToConsole" -DefaultValue $logToConsole
                    $logToFile = Get-SafeProperty -Object $configLogging -PropertyName "LogToFile" -DefaultValue $logToFile
                    $jsonLogging = Get-SafeProperty -Object $configLogging -PropertyName "JsonLogging" -DefaultValue $jsonLogging
                    $maxLogFileSizeMb = Get-SafeProperty -Object $configLogging -PropertyName "MaxLogFileSizeMb" -DefaultValue $maxLogFileSizeMb
                    $maxLogFilesRetention = Get-SafeProperty -Object $configLogging -PropertyName "MaxLogFilesRetention" -DefaultValue $maxLogFilesRetention
                    
                    $customColors = Get-SafeProperty -Object $configLogging -PropertyName "ConsoleColors" -DefaultValue $null
                    if ($null -ne $customColors) {
                        foreach ($prop in $customColors.PSObject.Properties) {
                            $colors[$prop.Name.ToUpper()] = $prop.Value
                        }
                    }
                }
                $configPaths = Get-SafeProperty -Object $config -PropertyName "Paths" -DefaultValue $null
                if ($null -ne $configPaths) {
                    $logsDir = Get-SafeProperty -Object $configPaths -PropertyName "LogsDirectory" -DefaultValue $logsDir
                }
            }

            # Severity ordering maps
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

            # Filter level check
            if ($currentVal -lt $minVal) {
                $stopwatch.Stop()
                return (Get-LocalResult -Success $true -Function "Write-ReleaseLog" -Message "Filtered by log severity level" -Data "Filtered" -Duration $stopwatch.ElapsedMilliseconds)
            }

            $timestampStr = [DateTime]::Now.ToString("yyyy-MM-dd HH:mm:ss.fff")
            $dateFolderStr = [DateTime]::Now.ToString("yyyy-MM-dd")

            # 1. Write Console
            if ($logToConsole) {
                $color = 'White'
                if ($colors.ContainsKey($Level.ToUpper())) {
                    $color = $colors[$Level.ToUpper()]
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

            # 2. Write File
            if ($logToFile) {
                # Ensure logs base dir exists
                if (-not [System.IO.Path]::IsPathRooted($logsDir)) {
                    $engineRoot = [System.IO.Directory]::GetCurrentDirectory()
                    $logsDir = [System.IO.Path]::GetFullPath((Join-Path $engineRoot $logsDir))
                }

                $dailyLogsDir = Join-Path $logsDir $dateFolderStr
                if (-not (Test-Path $dailyLogsDir)) {
                    $null = New-Item -ItemType Directory -Path $dailyLogsDir -Force -ErrorAction Stop
                }

                $categoryNameLower = $Category.ToLower()
                $textFilePath = Join-Path $dailyLogsDir "$categoryNameLower.log"
                $jsonFilePath = Join-Path $dailyLogsDir "$categoryNameLower.json"

                # Standard text log output
                $textLine = "[$timestampStr] [$Level] $Message"
                if ($null -ne $Exception) {
                    $formattedEx = $Exception.Message
                    if (Get-Command -Name Format-EngineException -ErrorAction SilentlyContinue) {
                        $formattedEx = Format-EngineException -Exception $Exception
                    }
                    $textLine += "`n$formattedEx"
                }

                Out-LogFile -FilePath $textFilePath -Content $textLine -MaxFileSizeMb $maxLogFileSizeMb -MaxRetention $maxLogFilesRetention

                # JSON log output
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
            return (Get-LocalResult -Success $true -Function "Write-ReleaseLog" -Message "Log entry written successfully" -Data "Success" -Duration $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            return (Get-LocalResult -Success $false -Function "Write-ReleaseLog" -Message "Failed writing to log streams: $_" -ErrorCode "LoggingError" -Exception $_.Exception -Duration $stopwatch.ElapsedMilliseconds)
        }
    }
}

Export-ModuleMember -Function @(
    'Write-ReleaseLog',
    'Start-LogRotation'
)
