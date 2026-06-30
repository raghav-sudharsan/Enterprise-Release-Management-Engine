# Connectivity.Tests.ps1 - Pester tests for Connectivity module

$parentPath = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineRoot = Split-Path $parentPath -Parent
$coreModulePath = Join-Path $engineRoot "modules\Core\Core.psd1"
$connModulePath = Join-Path $engineRoot "modules\Connectivity\Connectivity.psd1"

Import-Module -Name $coreModulePath -Force
Import-Module -Name $connModulePath -Force

Describe "Connectivity Module Tests" {
    $script:ReportDir = Join-Path $PSScriptRoot "test_conn_reports"

    Context "Single Host Connectivity Checks" {
        It "Successfully performs connectivity check on local loopback" {
            # localhost is guaranteed to exist and resolve
            $result = Test-TargetConnectivity -Hostname "127.0.0.1" -TestPorts @(80, 443) -DiskShare ""
            $result.Success | Should Be $true
            
            $data = $result.Data
            $data.Hostname | Should Be "127.0.0.1"
            $data.DnsResolved | Should Be $true
            $data.PingSuccess | Should Be $true
            ($data.LatencyMs -ge 0) | Should Be $true
            $data.TcpPorts.80 | Should Not Be $null
        }

        It "Correctly reports failure for non-existent target hostnames" {
            $result = Test-TargetConnectivity -Hostname "non-existent-hostname-erme-xyz.local" -TestPorts @(80) -DiskShare ""
            $result.Success | Should Be $true # The cmdlet runs successfully but reports failed statuses in payload
            
            $data = $result.Data
            $data.DnsResolved | Should Be $false
            $data.PingSuccess | Should Be $false
            $data.LatencyMs | Should Be -1
        }
    }

    Context "Parallel Executions" {
        It "Successfully runs connection validations in parallel" {
            $targets = @("127.0.0.1", "localhost")
            $parallelResult = Invoke-ParallelConnectivityValidation -Targets $targets -TestPorts @(80) -DiskShare "" -TimeoutSec 15
            
            $parallelResult.Success | Should Be $true
            $parallelResult.Data.Count | Should Be 2
            
            $parallelResult.Data[0].DnsResolved | Should Be $true
            $parallelResult.Data[1].DnsResolved | Should Be $true
        }
    }

    Context "Report Generations" {
        It "Exports JSON and premium HTML dashboard reports" {
            try {
                if (-not (Test-Path $script:ReportDir)) {
                    $null = New-Item -ItemType Directory -Path $script:ReportDir -Force
                }
                
                $targets = @("127.0.0.1")
                $valResult = Invoke-ParallelConnectivityValidation -Targets $targets -TestPorts @(80) -DiskShare ""
                
                $exportResult = Export-ConnectivityReport -ValidationResults $valResult.Data -OutputPathDir $script:ReportDir -ReportName "test_conn_report"
                $exportResult.Success | Should Be $true
                
                $jsonFile = Join-Path $script:ReportDir "test_conn_report.json"
                $htmlFile = Join-Path $script:ReportDir "test_conn_report.html"
                
                (Test-Path $jsonFile) | Should Be $true
                (Test-Path $htmlFile) | Should Be $true
                
                $htmlContent = Get-Content -Path $htmlFile -Raw
                $htmlContent | Should Match "Connectivity Status Dashboard"
            }
            finally {
                if (Test-Path $script:ReportDir) {
                    Remove-Item -Path $script:ReportDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
