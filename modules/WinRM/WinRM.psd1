@{
    ModuleVersion = '1.0.0'
    GUID = 'dc246bb2-f81d-4eb4-b912-9c169b1df9a0'
    Author = 'Enterprise Release Management Engine'
    CompanyName = 'Enterprise'
    Copyright = '(c) 2026 Enterprise. All rights reserved.'
    Description = 'WinRM module providing connection diagnostics, structured command execution, remote file checking, and session pooling'
    PowerShellVersion = '5.1'
    RootModule = 'WinRM.psm1'
    FunctionsToExport = @(
        'Get-WinRMSession',
        'Close-WinRMSession',
        'Clear-WinRMSessionPool',
        'Invoke-WinRMCommand',
        'Test-WinRMFileExists',
        'Test-WinRMDiagnostics'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
    PrivateData = @{
        PSData = @{
            Tags = @('Enterprise', 'ReleaseManagement', 'WinRM')
        }
    }
}
