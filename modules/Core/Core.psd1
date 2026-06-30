@{
    ModuleVersion = '1.0.0'
    GUID = '7b546bb2-f81d-4eb4-b912-9c169b1df9a0'
    Author = 'Enterprise Release Management Engine'
    CompanyName = 'Enterprise'
    Copyright = '(c) 2026 Enterprise. All rights reserved.'
    Description = 'Core helper modules, logging, and error handling framework for ERME'
    PowerShellVersion = '5.1'
    RootModule = 'Core.psm1'
    FunctionsToExport = @(
        'Set-EngineConfig',
        'Get-EngineConfig',
        'New-EngineResult',
        'New-EngineError',
        'Format-EngineException',
        'Write-EngineLog',
        'Get-EngineEnvironment',
        'Merge-EngineObject'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
    PrivateData = @{
        PSData = @{
            Tags = @('Enterprise', 'ReleaseManagement', 'Core')
        }
    }
}
