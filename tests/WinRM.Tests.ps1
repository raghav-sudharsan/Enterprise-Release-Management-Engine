# WinRM.Tests.ps1 - Pester tests for WinRM module

$parentPath = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineRoot = Split-Path $parentPath -Parent
$coreModulePath = Join-Path $engineRoot "modules\Core\Core.psd1"
$winrmModulePath = Join-Path $engineRoot "modules\WinRM\WinRM.psd1"

Import-Module -Name $coreModulePath -Force
Import-Module -Name $winrmModulePath -Force

Describe "WinRM Module Caching and Retry Tests" {
    # 1. Global mock state controls for module scope resolution
    $global:MockSessionId = 123
    $global:MockSessionState = "Opened"
    $global:NewSessionCallCount = 0
    $global:ThrowOnNewSession = $false

    # 2. Globally defined mocks inside WinRM module scope
    Mock New-PSSession {
        $global:NewSessionCallCount++
        if ($global:ThrowOnNewSession) {
            throw "Transient WSMan Connection Outage"
        }
        return [PSCustomObject]@{
            ComputerName = $ComputerName
            State        = $global:MockSessionState
            Id           = $global:MockSessionId
        }
    } -ModuleName WinRM

    Mock Remove-PSSession {
        # Mock remove session
    } -ModuleName WinRM

    Mock Invoke-Command {
        return "hello-world"
    } -ModuleName WinRM

    Context "Session Pooling and Caching" {
        It "Successfully creates a session and caches it in pool" {
            $global:MockSessionId = 123
            $global:MockSessionState = "Opened"
            $global:ThrowOnNewSession = $false
            $global:NewSessionCallCount = 0

            try {
                Clear-WinRMSessionPool
                
                $res1 = Get-WinRMSession -ComputerName "localhost"
                $res1.Success | Should Be $true
                $session1 = $res1.Data
                $session1.Id | Should Be 123
                
                # Retrieve again, should reuse the cached object (no second mock invocation needed)
                $res2 = Get-WinRMSession -ComputerName "localhost"
                $res2.Success | Should Be $true
                $session2 = $res2.Data
                $session2.Id | Should Be 123
                
                # Check call count of New-PSSession should be 1
                $global:NewSessionCallCount | Should Be 1
            }
            finally {
                Clear-WinRMSessionPool
                $global:NewSessionCallCount = 0
            }
        }

        It "Culls session and recreates if pool session state is closed" {
            $global:NewSessionCallCount = 0
            $global:ThrowOnNewSession = $false
            $global:MockSessionId = 401
            $global:MockSessionState = "Closed"

            try {
                Clear-WinRMSessionPool
                
                $res1 = Get-WinRMSession -ComputerName "localhost"
                $res1.Success | Should Be $true
                $res1.Data.Id | Should Be 401
                
                # Change state control so the next New-PSSession call returns opened
                $global:MockSessionState = "Opened"
                $global:MockSessionId = 402

                $res2 = Get-WinRMSession -ComputerName "localhost"
                $res2.Success | Should Be $true
                $res2.Data.Id | Should Be 402
                
                # Total calls should be 2 (first call + recreation call)
                $global:NewSessionCallCount | Should Be 2
            }
            finally {
                Clear-WinRMSessionPool
                $global:NewSessionCallCount = 0
            }
        }
    }

    Context "Remote Command Executions and Retries" {
        It "Successfully runs remote commands over pooled sessions" {
            $global:MockSessionId = 999
            $global:MockSessionState = "Opened"
            $global:ThrowOnNewSession = $false
            $global:NewSessionCallCount = 0

            try {
                Clear-WinRMSessionPool
                $res = Invoke-WinRMCommand -ComputerName "localhost" -ScriptBlock { Write-Output "test" }
                $res.Success | Should Be $true
                $res.Data | Should Be "hello-world"
            }
            finally {
                Clear-WinRMSessionPool
                $global:NewSessionCallCount = 0
            }
        }
    }

    Context "Transient Failures and Retries" {
        It "Retries and recovers after transient failures" {
            $global:NewSessionCallCount = 0
            $global:ThrowOnNewSession = $true # Force throw on first call
            
            $global:MockSessionId = 777
            $global:MockSessionState = "Opened"
            
            # Setup a helper mock wrapper to dynamically toggle the flag in global scope
            Mock New-PSSession {
                $global:NewSessionCallCount++
                if ($global:ThrowOnNewSession) {
                    $global:ThrowOnNewSession = $false # Turn off throw for next retry attempt!
                    throw "Transient WSMan Connection Outage"
                }
                return [PSCustomObject]@{
                    ComputerName = $ComputerName
                    State        = $global:MockSessionState
                    Id           = $global:MockSessionId
                }
            } -ModuleName WinRM

            try {
                Clear-WinRMSessionPool
                
                $res = Invoke-WinRMCommand -ComputerName "localhost" -ScriptBlock { Write-Output "test" } -RetryCount 2 -RetryIntervalSec 1
                $res.Success | Should Be $true
                $res.Data | Should Be "hello-world"
                $global:NewSessionCallCount | Should Be 2
            }
            finally {
                Clear-WinRMSessionPool
                # Clean up globals
                $global:MockSessionId = $null
                $global:MockSessionState = $null
                $global:NewSessionCallCount = $null
                $global:ThrowOnNewSession = $null
            }
        }
    }
}
