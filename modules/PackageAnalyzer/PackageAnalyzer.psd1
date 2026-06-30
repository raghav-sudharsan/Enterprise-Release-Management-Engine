@{
    ModuleVersion = '1.0.0'
    GUID = 'bc246bb2-f81d-4eb4-b912-9c169b1df9a0'
    Author = 'Enterprise Release Management Engine'
    CompanyName = 'Enterprise'
    Copyright = '(c) 2026 Enterprise. All rights reserved.'
    Description = 'Release Package Analyzer module providing dynamic file classification, duplicate scanning, checksum generation, and reporting'
    PowerShellVersion = '5.1'
    RootModule = 'PackageAnalyzer.psm1'
    FunctionsToExport = @(
        'Get-ReleasePackageInventory',
        'Test-ReleasePackage',
        'New-ReleaseManifest',
        'Export-ReleaseReport'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
    PrivateData = @{
        PSData = @{
            Tags = @('Enterprise', 'ReleaseManagement', 'Analyzer')
        }
    }
}
