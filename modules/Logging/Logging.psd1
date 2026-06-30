@{
    ModuleVersion = '1.0.0'
    GUID = 'bf9dc1f0-0b61-4876-b6ef-9a57962c4516'
    Author = 'Enterprise Release Management Engine'
    CompanyName = 'Enterprise'
    Copyright = '(c) 2026 Enterprise. All rights reserved.'
    Description = 'Reusable, thread-safe daily dynamic logging module with JSON and plaintext outputs'
    PowerShellVersion = '5.1'
    RootModule = 'Logging.psm1'
    FunctionsToExport = @(
        'Write-ReleaseLog',
        'Start-LogRotation'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
