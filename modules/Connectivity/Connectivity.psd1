@{
    ModuleVersion = '1.0.0'
    GUID = 'cc246bb2-f81d-4eb4-b912-9c169b1df9a0'
    Author = 'Enterprise Release Management Engine'
    CompanyName = 'Enterprise'
    Copyright = '(c) 2026 Enterprise. All rights reserved.'
    Description = 'Connectivity module providing parallel DNS, Ping, TCP, WinRM, Credential, and Disk validation checks'
    PowerShellVersion = '5.1'
    RootModule = 'Connectivity.psm1'
    FunctionsToExport = @(
        'Test-TargetConnectivity',
        'Invoke-ParallelConnectivityValidation',
        'Export-ConnectivityReport'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
    PrivateData = @{
        PSData = @{
            Tags = @('Enterprise', 'ReleaseManagement', 'Connectivity')
        }
    }
}
