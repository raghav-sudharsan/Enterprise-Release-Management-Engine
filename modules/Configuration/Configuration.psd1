@{
    ModuleVersion = '1.0.0'
    GUID = 'bf9dc1f0-0b61-4876-b6ef-9a57962c4501'
    Author = 'Enterprise Release Management Engine'
    CompanyName = 'Enterprise'
    Copyright = '(c) 2026 Enterprise. All rights reserved.'
    Description = 'Configuration management module supporting loading, validation, caching, backing up, and default generation'
    PowerShellVersion = '5.1'
    RootModule = 'Configuration.psm1'
    FunctionsToExport = @(
        'Get-ReleaseConfig',
        'Save-ReleaseConfig',
        'Test-ReleaseConfig',
        'Initialize-DefaultConfig'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
