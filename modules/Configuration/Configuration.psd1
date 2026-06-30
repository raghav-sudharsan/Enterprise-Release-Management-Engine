@{
    ModuleVersion = '1.0.0'
    GUID = 'ac246bb2-f81d-4eb4-b912-9c169b1df9a0'
    Author = 'Enterprise Release Management Engine'
    CompanyName = 'Enterprise'
    Copyright = '(c) 2026 Enterprise. All rights reserved.'
    Description = 'Configuration management module with caching, schema checks, backup, versioning, and integrity checks for ERME'
    PowerShellVersion = '5.1'
    RootModule = 'Configuration.psm1'
    FunctionsToExport = @(
        'Get-ReleaseConfig',
        'Save-ReleaseConfig',
        'Update-ReleaseConfig',
        'Test-ReleaseConfig',
        'Resolve-ReleaseSecret'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
    PrivateData = @{
        PSData = @{
            Tags = @('Enterprise', 'ReleaseManagement', 'Configuration')
        }
    }
}
