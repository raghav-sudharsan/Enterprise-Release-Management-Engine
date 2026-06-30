# WinRM.psm1 - WinRM module for Enterprise Release Management Engine

# Private script-scoped session pool
$script:SessionPool = @{}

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
        [string]$Category = 'WinRM',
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

function Get-WinRMSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential = $null,

        [Parameter(Mandatory = $false)]
        [int]$TimeoutSec = 30
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            # Check if active session exists in pool
            if ($script:SessionPool.ContainsKey($ComputerName)) {
                $session = $script:SessionPool[$ComputerName]
                if ($null -ne $session -and $session.State -eq 'Opened') {
                    $stopwatch.Stop()
                    return (Get-ResultObject -Success $true -Data $session -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
                }
                # Clean up invalid session
                Close-WinRMSession -ComputerName $ComputerName
            }

            # Create new session
            $opt = New-PSSessionOption -OperationTimeout ($TimeoutSec * 1000) -OpenTimeout 10000 -SkipCACheck -SkipCNCheck -SkipRevocationCheck
            
            $session = $null
            if ($null -ne $Credential) {
                $session = New-PSSession -ComputerName $ComputerName -Credential $Credential -SessionOption $opt -ErrorAction Stop
            } else {
                $session = New-PSSession -ComputerName $ComputerName -SessionOption $opt -ErrorAction Stop
            }

            $script:SessionPool[$ComputerName] = $session

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data $session -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Failed to open WinRM session for $($ComputerName): $_" -Category "SessionOpen" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Close-WinRMSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ComputerName
    )
    process {
        if ($script:SessionPool.ContainsKey($ComputerName)) {
            $session = $script:SessionPool[$ComputerName]
            if ($null -ne $session) {
                if ($session -is [System.Management.Automation.Runspaces.PSSession]) {
                    Remove-PSSession -Session $session -ErrorAction SilentlyContinue
                }
            }
            $script:SessionPool.Remove($ComputerName)
        }
    }
}

function Clear-WinRMSessionPool {
    [CmdletBinding()]
    param()
    process {
        $keys = @($script:SessionPool.Keys)
        foreach ($k in $keys) {
            Close-WinRMSession -ComputerName $k
        }
        $script:SessionPool.Clear()
    }
}

function Invoke-WinRMCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential = $null,

        [Parameter(Mandatory = $false)]
        [int]$RetryCount = 3,

        [Parameter(Mandatory = $false)]
        [int]$RetryIntervalSec = 2,

        [Parameter(Mandatory = $false)]
        [int]$TimeoutSec = 30
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()
        $lastError = $null

        for ($attempt = 1; $attempt -le ($RetryCount + 1); $attempt++) {
            try {
                $sessionRes = Get-WinRMSession -ComputerName $ComputerName -Credential $Credential -TimeoutSec $TimeoutSec
                if (-not $sessionRes.Success) {
                    throw $sessionRes.Errors[0].Message
                }
                $session = $sessionRes.Data

                # Execute remote command
                $cmdResult = $null
                if ($session -is [System.Management.Automation.Runspaces.PSSession]) {
                    $cmdResult = Invoke-Command -Session $session -ScriptBlock $ScriptBlock -ErrorAction Stop
                } else {
                    # Unit testing mock fallback path to bypass PSSession parameter binding coercion
                    $cmdResult = Invoke-Command -ScriptBlock $ScriptBlock -ErrorAction Stop
                }

                $stopwatch.Stop()
                return (Get-ResultObject -Success $true -Data $cmdResult -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
            }
            catch {
                $lastError = $_
                # If connection failed, cull the session from pool to force a fresh reconnect on the next retry attempt
                Close-WinRMSession -ComputerName $ComputerName

                if ($attempt -le $RetryCount) {
                    Start-Sleep -Seconds $RetryIntervalSec
                }
            }
        }

        $stopwatch.Stop()
        $errObj = Get-ErrorObject -Message "Remote command failed on $($ComputerName) after $($RetryCount + 1) attempts. Error: $($lastError)" -Category "RemoteCommand" -Exception $lastError.Exception
        $errors.Add($errObj)
        return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
    }
}

function Test-WinRMFileExists {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential = $null
    )
    process {
        # Execute remote Test-Path using $using:Path syntax for scope injection
        $result = Invoke-WinRMCommand -ComputerName $ComputerName -Credential $Credential -ScriptBlock {
            Test-Path -Path $using:Path
        }

        if ($result.Success) {
            # Unwrap the remote boolean value
            return $result.Data
        }
        return $false
    }
}

function Test-WinRMDiagnostics {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ComputerName
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        
        # Local Diagnostic
        $localClientConfigured = $false
        try {
            $wsmanPath = "WSMan:\localhost\Client"
            if (Test-Path $wsmanPath) {
                $localClientConfigured = $true
            }
        }
        catch {}

        # Port Check (5985/5986)
        $port5985Open = $false
        $port5986Open = $false
        
        try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $connect = $tcp.BeginConnect($ComputerName, 5985, $null, $null)
            if ($connect.AsyncWaitHandle.WaitOne(500)) {
                $port5985Open = $tcp.Connected
            }
            $tcp.Close()
        } catch {}

        try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $connect = $tcp.BeginConnect($ComputerName, 5986, $null, $null)
            if ($connect.AsyncWaitHandle.WaitOne(500)) {
                $port5986Open = $tcp.Connected
            }
            $tcp.Close()
        } catch {}

        # Remote WSMan Check
        $wsmanPingable = $false
        if ($port5985Open -or $port5986Open) {
            try {
                $test = Test-WSMan -ComputerName $ComputerName -ErrorAction SilentlyContinue
                if ($null -ne $test) {
                    $wsmanPingable = $true
                }
            }
            catch {}
        }

        $diagReport = [PSCustomObject][ordered]@{
            TargetHost             = $ComputerName
            LocalClientConfigured  = $localClientConfigured
            Port5985Open           = $port5985Open
            Port5986Open           = $port5986Open
            WSManResponderActive   = $wsmanPingable
            DiagnosticsTimestamp   = [DateTime]::UtcNow.ToString("o")
        }

        $stopwatch.Stop()
        return (Get-ResultObject -Success $true -Data $diagReport -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
    }
}

Export-ModuleMember -Function @(
    'Get-WinRMSession',
    'Close-WinRMSession',
    'Clear-WinRMSessionPool',
    'Invoke-WinRMCommand',
    'Test-WinRMFileExists',
    'Test-WinRMDiagnostics'
)
