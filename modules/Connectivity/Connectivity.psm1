# Connectivity.psm1 - Connectivity module for Enterprise Release Management Engine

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
        [string]$Category = 'Connectivity',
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

function Test-TargetConnectivity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Hostname,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential = $null,

        [Parameter(Mandatory = $false)]
        [int[]]$TestPorts = @(80, 443, 5985, 5986),

        [Parameter(Mandatory = $false)]
        [string]$DiskShare = 'C$'
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            # 1. DNS Lookup
            $dnsStatus = $false
            $ipAddress = ""
            try {
                $ips = [System.Net.Dns]::GetHostAddresses($Hostname)
                if ($ips.Length -gt 0) {
                    $dnsStatus = $true
                    $ipAddress = $ips[0].ToString()
                }
            }
            catch {}

            # 2. Ping & Latency
            $pingStatus = $false
            $latency = -1
            if ($dnsStatus) {
                try {
                    $pingObj = [System.Net.NetworkInformation.Ping]::new()
                    $reply = $pingObj.Send($ipAddress, 1000) # 1 sec timeout
                    if ($reply.Status -eq 'Success') {
                        $pingStatus = $true
                        $latency = $reply.RoundtripTime
                    }
                }
                catch {}
            }

            # 3. TCP Port Verification
            $portResults = [ordered]@{}
            foreach ($port in $TestPorts) {
                $connected = $false
                if ($dnsStatus) {
                    try {
                        $tcpClient = New-Object System.Net.Sockets.TcpClient
                        $connect = $tcpClient.BeginConnect($ipAddress, $port, $null, $null)
                        $wait = $connect.AsyncWaitHandle.WaitOne(1000)
                        if ($tcpClient.Connected) {
                            $connected = $true
                            $tcpClient.Close()
                        }
                    }
                    catch {}
                }
                $portResults[$port.ToString()] = $connected
            }

            # 4. WinRM Availability Check
            $wsmanConnected = $false
            $winrmPortCheck = ($portResults.Contains('5985') -and $portResults['5985']) -or ($portResults.Contains('5986') -and $portResults['5986'])
            if ($winrmPortCheck) {
                try {
                    $wsmanTest = Test-WSMan -ComputerName $Hostname -ErrorAction SilentlyContinue
                    if ($null -ne $wsmanTest) {
                        $wsmanConnected = $true
                    }
                }
                catch {}
            }

            # 5. Credential Verification
            $credentialValid = $false
            if ($null -ne $Credential -and $wsmanConnected) {
                try {
                    $opt = New-PSSessionOption -SkipCACheck -SkipCNCheck -SkipRevocationCheck
                    $session = New-PSSession -ComputerName $Hostname -Credential $Credential -SessionOption $opt -ErrorAction Stop
                    if ($null -ne $session) {
                        $credentialValid = $true
                        Remove-PSSession -Session $session -ErrorAction SilentlyContinue
                    }
                }
                catch {
                    # Capture warning/failure message
                }
            }

            # 6. Disk Accessibility Check
            $diskAccessible = $false
            if ($dnsStatus -and -not [string]::IsNullOrEmpty($DiskShare)) {
                $uncPath = "\\$Hostname\$DiskShare"
                try {
                    if (Test-Path -Path $uncPath -ErrorAction SilentlyContinue) {
                        $diskAccessible = $true
                    }
                }
                catch {}
            }

            $targetData = [PSCustomObject][ordered]@{
                Hostname        = $Hostname
                IPAddress       = $ipAddress
                DnsResolved     = $dnsStatus
                PingSuccess     = $pingStatus
                LatencyMs       = $latency
                TcpPorts        = [PSCustomObject]$portResults
                WinRMAvailable  = $wsmanConnected
                CredentialValid = $credentialValid
                DiskAccessible  = $diskAccessible
                Timestamp       = [DateTime]::UtcNow.ToString("o")
            }

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data $targetData -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Connection validation failed for $($Hostname): $_" -Category "ConnectionTest" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Invoke-ParallelConnectivityValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Targets,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential = $null,

        [Parameter(Mandatory = $false)]
        [int[]]$TestPorts = @(80, 443, 5985, 5986),

        [Parameter(Mandatory = $false)]
        [string]$DiskShare = 'C$',

        [Parameter(Mandatory = $false)]
        [int]$TimeoutSec = 30
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            $jobs = @()
            $modulePath = $MyInvocation.MyCommand.ScriptBlock.File
            if ($null -eq $modulePath -or $modulePath -eq '') {
                # Attempt lookup from loaded modules
                $mod = Get-Module Connectivity
                if ($null -ne $mod) {
                    $modulePath = $mod.Path
                }
            }

            foreach ($target in $Targets) {
                $jobParams = @{
                    Hostname   = $target
                    Credential = $Credential
                    TestPorts  = $TestPorts
                    DiskShare  = $DiskShare
                }

                $job = Start-Job -ScriptBlock {
                    param($Params, $ModPath)
                    try {
                        if (-not [string]::IsNullOrEmpty($ModPath) -and (Test-Path $ModPath)) {
                            Import-Module -Name $ModPath -Force
                        }
                        $res = Test-TargetConnectivity @Params
                        return $res
                    }
                    catch {
                        return [PSCustomObject]@{
                            Success = $false
                            Errors  = @($_)
                        }
                    }
                } -ArgumentList $jobParams, $modulePath
                $jobs += $job
            }

            # Wait with safety timeout
            $start = Get-Date
            $timeout = New-TimeSpan -Seconds $TimeoutSec
            while ($jobs | Where-Object { $_.State -eq 'Running' }) {
                if ((Get-Date) - $start -gt $timeout) {
                    break
                }
                Start-Sleep -Milliseconds 150
            }

            # Gather outputs
            $validationResults = [System.Collections.Generic.List[object]]::new()
            foreach ($j in $jobs) {
                $val = Receive-Job -Job $j
                if ($null -eq $val) {
                    $val = Get-ResultObject -Success $false -Errors @("Job execution timed out")
                }
                
                # Check if it was returned wrapped or raw
                if ($null -ne $val.Data) {
                    $validationResults.Add($val.Data)
                } elseif ($null -ne $val.Success) {
                    # Error result
                    $validationResults.Add([PSCustomObject]@{
                        Hostname    = $j.Name
                        DnsResolved = $false
                        PingSuccess = $false
                        LatencyMs   = -1
                        Status      = "FailedJob"
                    })
                } else {
                    $validationResults.Add($val)
                }

                Stop-Job -Job $j -ErrorAction SilentlyContinue
                Remove-Job -Job $j -Force -ErrorAction SilentlyContinue
            }

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data @($validationResults.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Parallel validation orchestration failed: $_" -Category "ParallelValidation" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Export-ConnectivityReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [array]$ValidationResults,

        [Parameter(Mandatory = $true)]
        [string]$OutputPathDir,

        [Parameter(Mandatory = $false)]
        [string]$ReportName = 'connectivity_report'
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            if (-not (Test-Path $OutputPathDir)) {
                $null = New-Item -ItemType Directory -Path $OutputPathDir -Force -ErrorAction Stop
            }

            $jsonReportPath = Join-Path $OutputPathDir "$ReportName.json"
            $htmlReportPath = Join-Path $OutputPathDir "$ReportName.html"

            # 1. Export JSON
            $jsonContent = ConvertTo-Json -InputObject $ValidationResults -Depth 10
            $jsonContent | Out-File -FilePath $jsonReportPath -Encoding utf8 -Force -ErrorAction Stop

            # 2. Render HTML Dashboard
            $totalCount = $ValidationResults.Count
            $successCount = 0
            $failureCount = 0
            $latencySum = 0
            $latencyCount = 0

            foreach ($res in $ValidationResults) {
                if ($res.DnsResolved -and $res.PingSuccess) {
                    $successCount++
                } else {
                    $failureCount++
                }
                if ($res.LatencyMs -ge 0) {
                    $latencySum += $res.LatencyMs
                    $latencyCount++
                }
            }

            $avgLatency = 0
            if ($latencyCount -gt 0) {
                $avgLatency = [math]::Round($latencySum / $latencyCount, 1)
            }

            $failColor = if ($failureCount -gt 0) { 'var(--accent-danger)' } else { 'var(--text-main)' }

            # Generate target grid cards and table rows
            $cardsHtml = ""
            $tableRows = ""

            foreach ($res in $ValidationResults) {
                $dnsStatusText = if ($res.DnsResolved) { "Resolved" } else { "Failed" }
                $dnsStatusColor = if ($res.DnsResolved) { "var(--accent-success)" } else { "var(--accent-danger)" }
                
                $pingStatusText = if ($res.PingSuccess) { "$($res.LatencyMs) ms" } else { "Unreachable" }
                $pingStatusColor = if ($res.PingSuccess) { "var(--accent-success)" } else { "var(--accent-danger)" }
                
                $winrmStatusText = if ($res.WinRMAvailable) { "Available" } else { "Offline" }
                $winrmStatusColor = if ($res.WinRMAvailable) { "var(--accent-success)" } else { "var(--accent-danger)" }
                
                $diskStatusText = if ($res.DiskAccessible) { "Accessible" } else { "Inaccessible" }
                $diskStatusColor = if ($res.DiskAccessible) { "var(--accent-success)" } else { "var(--accent-danger)" }

                # Render Card
                $cardsHtml += @"
                <div class="card-server">
                    <div class="server-header">
                        <div class="server-title">$($res.Hostname)</div>
                        <div class="server-ip">$($res.IPAddress)</div>
                    </div>
                    <div class="metric-row">
                        <span class="metric-name">DNS Resolution</span>
                        <span class="badge" style="background-color: ${dnsStatusColor}1A; color: $dnsStatusColor;">$dnsStatusText</span>
                    </div>
                    <div class="metric-row">
                        <span class="metric-name">ICMP Ping</span>
                        <span class="badge" style="background-color: ${pingStatusColor}1A; color: $pingStatusColor;">$pingStatusText</span>
                    </div>
                    <div class="metric-row">
                        <span class="metric-name">WinRM Endpoint</span>
                        <span class="badge" style="background-color: ${winrmStatusColor}1A; color: $winrmStatusColor;">$winrmStatusText</span>
                    </div>
                    <div class="metric-row">
                        <span class="metric-name">Disk Share Access</span>
                        <span class="badge" style="background-color: ${diskStatusColor}1A; color: $diskStatusColor;">$diskStatusText</span>
                    </div>
                </div>
"@

                # Render Table Row
                $portsList = @()
                if ($null -ne $res.TcpPorts) {
                    foreach ($prop in $res.TcpPorts.PSObject.Properties) {
                        $pStatus = if ($prop.Value) { "OK" } else { "Closed" }
                        $pColor = if ($prop.Value) { "#10b981" } else { "#ef4444" }
                        $portsList += "<span style='color:$pColor; font-weight:600; margin-right:8px;'>$($prop.Name):$pStatus</span>"
                    }
                }
                $portsFormatted = $portsList -join " "

                $tableRows += @"
                <tr>
                    <td style="font-weight:600;">$($res.Hostname)</td>
                    <td>$($res.IPAddress)</td>
                    <td><span style="color:$dnsStatusColor; font-weight:600;">$dnsStatusText</span></td>
                    <td><span style="color:$pingStatusColor; font-weight:600;">$pingStatusText</span></td>
                    <td>$portsFormatted</td>
                    <td><span style="color:$winrmStatusColor; font-weight:600;">$winrmStatusText</span></td>
                    <td><span style="color:$diskStatusColor; font-weight:600;">$diskStatusText</span></td>
                </tr>
"@
            }

            $htmlTemplate = @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>ERME - Connectivity Status Dashboard</title>
    <style>
        @import url('https://fonts.googleapis.com/css2?family=Inter:wght@300;400;500;600;700&display=swap');
        :root {
            --bg-color: #0f172a;
            --card-bg: #1e293b;
            --text-main: #f8fafc;
            --text-muted: #94a3b8;
            --accent-primary: #3b82f6;
            --accent-success: #10b981;
            --accent-warning: #f59e0b;
            --accent-danger: #ef4444;
            --border-color: #334155;
        }
        body {
            font-family: 'Inter', sans-serif;
            background-color: var(--bg-color);
            color: var(--text-main);
            margin: 0;
            padding: 2rem;
        }
        .container {
            max-width: 1200px;
            margin: 0 auto;
        }
        .header {
            background: linear-gradient(135deg, #1e3a8a, #0f172a);
            padding: 2.5rem;
            border-radius: 12px;
            border: 1px solid var(--border-color);
            margin-bottom: 2rem;
            box-shadow: 0 4px 20px rgba(0, 0, 0, 0.3);
        }
        .header h1 {
            margin: 0 0 0.5rem 0;
            font-size: 2.2rem;
            font-weight: 700;
        }
        .header-meta {
            color: var(--text-muted);
            font-size: 0.95rem;
        }
        .grid-stats {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
            gap: 1.5rem;
            margin-bottom: 2rem;
        }
        .card-stat {
            background-color: var(--card-bg);
            padding: 1.5rem;
            border-radius: 10px;
            border: 1px solid var(--border-color);
        }
        .stat-title {
            color: var(--text-muted);
            font-size: 0.85rem;
            text-transform: uppercase;
            font-weight: 600;
        }
        .stat-value {
            font-size: 1.8rem;
            font-weight: 700;
            margin: 0.5rem 0;
        }
        .stat-desc {
            font-size: 0.8rem;
            color: var(--text-muted);
        }
        .section-title {
            font-size: 1.25rem;
            font-weight: 600;
            margin-bottom: 1rem;
            border-bottom: 1px solid var(--border-color);
            padding-bottom: 0.5rem;
        }
        .grid-servers {
            display: grid;
            grid-template-columns: repeat(auto-fill, minmax(280px, 1fr));
            gap: 1.5rem;
            margin-bottom: 2.5rem;
        }
        .card-server {
            background-color: var(--card-bg);
            border-radius: 10px;
            border: 1px solid var(--border-color);
            padding: 1.25rem;
        }
        .server-header {
            margin-bottom: 1rem;
            border-bottom: 1px solid var(--border-color);
            padding-bottom: 0.5rem;
        }
        .server-title {
            font-weight: 700;
            font-size: 1.1rem;
        }
        .server-ip {
            color: var(--text-muted);
            font-size: 0.8rem;
        }
        .metric-row {
            display: flex;
            justify-content: space-between;
            align-items: center;
            font-size: 0.85rem;
            margin-bottom: 0.5rem;
        }
        .metric-name {
            color: var(--text-muted);
        }
        .badge {
            display: inline-block;
            padding: 0.2rem 0.5rem;
            border-radius: 4px;
            font-size: 0.75rem;
            font-weight: 600;
        }
        .table-card {
            background-color: var(--card-bg);
            border-radius: 10px;
            border: 1px solid var(--border-color);
            padding: 1.5rem;
        }
        table {
            width: 100%;
            border-collapse: collapse;
            font-size: 0.85rem;
            text-align: left;
        }
        th, td {
            padding: 0.75rem;
            border-bottom: 1px solid var(--border-color);
        }
        th {
            color: var(--text-muted);
        }
        tr:hover td {
            background-color: rgba(255, 255, 255, 0.02);
        }
    </style>
</head>
<body>
    <div class="container">
        <!-- Header -->
        <div class="header">
            <h1>Connectivity Status Dashboard</h1>
            <div class="header-meta">
                <span><strong>Analyzed at:</strong> $([DateTime]::UtcNow.ToString("o"))</span>
            </div>
        </div>

        <!-- Summary Statistics -->
        <div class="grid-stats">
            <div class="card-stat">
                <div class="stat-title">Total Targets</div>
                <div class="stat-value">$totalCount</div>
                <div class="stat-desc">Hosts evaluated</div>
            </div>
            <div class="card-stat">
                <div class="stat-title">Unreachable</div>
                <div class="stat-value" style="color: $failColor;">$failureCount</div>
                <div class="stat-desc">Failed Ping or DNS checks</div>
            </div>
            <div class="card-stat">
                <div class="stat-title">Healthy Links</div>
                <div class="stat-value" style="color: var(--accent-success);">$successCount</div>
                <div class="stat-desc">Active DNS and Ping links</div>
            </div>
            <div class="card-stat">
                <div class="stat-title">Average Latency</div>
                <div class="stat-value">$avgLatency ms</div>
                <div class="stat-desc">Roundtrip response time</div>
            </div>
        </div>

        <!-- Server Grid Cards -->
        <h2 class="section-title">Host Link Cards</h2>
        <div class="grid-servers">
            $cardsHtml
        </div>

        <!-- Detailed Status Table -->
        <div class="table-card">
            <h2 class="section-title" style="border:none; padding:0; margin-bottom:1rem;">Detailed Port & Connection Log</h2>
            <table>
                <thead>
                    <tr>
                        <th>Hostname</th>
                        <th>IP Address</th>
                        <th>DNS</th>
                        <th>ICMP Ping</th>
                        <th>TCP Ports Checked</th>
                        <th>WinRM Status</th>
                        <th>Disk Share</th>
                    </tr>
                </thead>
                <tbody>
                    $tableRows
                </tbody>
            </table>
        </div>
    </div>
</body>
</html>
"@

            $htmlTemplate | Out-File -FilePath $htmlReportPath -Encoding utf8 -Force -ErrorAction Stop

            $stopwatch.Stop()
            $reportPathsObj = [PSCustomObject]@{
                JsonReportPath = $jsonReportPath
                HtmlReportPath = $htmlReportPath
            }
            return (Get-ResultObject -Success $true -Data $reportPathsObj -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Exporting report failed: $_" -Category "ReportExport" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

Export-ModuleMember -Function @(
    'Test-TargetConnectivity',
    'Invoke-ParallelConnectivityValidation',
    'Export-ConnectivityReport'
)
