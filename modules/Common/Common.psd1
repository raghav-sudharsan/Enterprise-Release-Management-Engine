@{
    ModuleVersion = '1.0.0'
    GUID = '9d9de281-79ce-4927-aa87-0b19d4538804'
    Author = 'Enterprise Release Management Engine'
    CompanyName = 'Enterprise'
    Copyright = '(c) 2026 Enterprise. All rights reserved.'
    Description = 'Common helper utilities, trace formatting exception framework, and standard result constructors'
    PowerShellVersion = '5.1'
    RootModule = 'Common.psm1'
    FunctionsToExport = @(
        'New-EngineResult',
        'Format-EngineException',
        'Get-EngineEnvironment',
        'Set-EngineConfig',
        'Get-EngineConfig'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
