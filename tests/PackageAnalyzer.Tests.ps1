# PackageAnalyzer.Tests.ps1 - Pester tests for PackageAnalyzer module

$parentPath = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineRoot = Split-Path $parentPath -Parent
$coreModulePath = Join-Path $engineRoot "modules\Core\Core.psd1"
$analyzerModulePath = Join-Path $engineRoot "modules\PackageAnalyzer\PackageAnalyzer.psd1"

Import-Module -Name $coreModulePath -Force
Import-Module -Name $analyzerModulePath -Force

Describe "Package Analyzer Module Tests" {
    $script:TestDir = Join-Path $PSScriptRoot "test_package"
    $script:ReportDir = Join-Path $PSScriptRoot "test_reports"

    # Helper to generate test mock package directories
    function Setup-MockPackage {
        if (-not (Test-Path $script:TestDir)) {
            $null = New-Item -ItemType Directory -Path $script:TestDir -Force
        }
        
        # 1. Create different category files
        "SELECT * FROM Users" | Out-File -FilePath (Join-Path $script:TestDir "schema.sql") -Encoding utf8
        "body { color: white; }" | Out-File -FilePath (Join-Path $script:TestDir "theme.css") -Encoding utf8
        "console.log('hello');" | Out-File -FilePath (Join-Path $script:TestDir "app.js") -Encoding utf8
        "{}" | Out-File -FilePath (Join-Path $script:TestDir "appsettings.json") -Encoding utf8
        "RDLReport" | Out-File -FilePath (Join-Path $script:TestDir "sales.rdl") -Encoding utf8
        
        # Create folder structure for binaries and images
        $binDir = Join-Path $script:TestDir "bin"
        $null = New-Item -ItemType Directory -Path $binDir -Force
        "binaryContent" | Out-File -FilePath (Join-Path $binDir "service.dll") -Encoding utf8

        $imgDir = Join-Path $script:TestDir "images"
        $null = New-Item -ItemType Directory -Path $imgDir -Force
        "imageContent" | Out-File -FilePath (Join-Path $imgDir "logo.png") -Encoding utf8
        
        # 2. Create duplicate files (same content)
        "duplicateData" | Out-File -FilePath (Join-Path $script:TestDir "dup1.txt") -Encoding utf8
        "duplicateData" | Out-File -FilePath (Join-Path $script:TestDir "dup2.txt") -Encoding utf8

        # 3. Create warnings (empty file, unauthorized folder)
        $emptyFile = Join-Path $script:TestDir "empty.txt"
        $null = New-Item -ItemType File -Path $emptyFile -Force
        
        $gitDir = Join-Path $script:TestDir ".git"
        $null = New-Item -ItemType Directory -Path $gitDir -Force
        "gitcontent" | Out-File -FilePath (Join-Path $gitDir "config") -Encoding utf8
    }

    Context "Package Inventory Scan" {
        It "Correctly indexes files and classifies their types" {
            try {
                Setup-MockPackage
                
                $result = Get-ReleasePackageInventory -FolderPath $script:TestDir
                $result.Success | Should Be $true
                
                $inventory = $result.Data
                $inventory.Count | Should Be 11

                # Verify classification mappings
                ($inventory | Where-Object { $_.Name -eq "schema.sql" }).Type | Should Be "SQL"
                ($inventory | Where-Object { $_.Name -eq "theme.css" }).Type | Should Be "CSS"
                ($inventory | Where-Object { $_.Name -eq "app.js" }).Type | Should Be "JS"
                ($inventory | Where-Object { $_.Name -eq "appsettings.json" }).Type | Should Be "Config"
                ($inventory | Where-Object { $_.Name -eq "sales.rdl" }).Type | Should Be "RDL"
                ($inventory | Where-Object { $_.Name -eq "service.dll" }).Type | Should Be "BIN"
                ($inventory | Where-Object { $_.Name -eq "logo.png" }).Type | Should Be "Images"
            }
            finally {
                if (Test-Path $script:TestDir) {
                    Remove-Item -Path $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    Context "Package Validations and Duplicate Detection" {
        It "Successfully identifies duplicates and reports warnings" {
            try {
                Setup-MockPackage
                
                $result = Test-ReleasePackage -FolderPath $script:TestDir
                $result.Success | Should Be $true
                
                $data = $result.Data
                
                # Check duplicates (dup1.txt and dup2.txt)
                $data.Duplicates.Count | Should Be 1
                $data.Duplicates[0].FileCount | Should Be 2
                
                # Check warnings (empty file, git folder warning)
                ($data.Warnings.Count -gt 0) | Should Be $true
                $warningsStr = ($data.Warnings) -join " "
                $warningsStr | Should Match "Empty file found"
                $warningsStr | Should Match "Unauthorized workspace directory"
            }
            finally {
                if (Test-Path $script:TestDir) {
                    Remove-Item -Path $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    Context "Manifest Building and Report Exports" {
        It "Creates manifest and exports both HTML and JSON reports" {
            try {
                Setup-MockPackage
                
                $manifestResult = New-ReleaseManifest -FolderPath $script:TestDir -Name "PaymentPortal" -Version "1.2.3"
                $manifestResult.Success | Should Be $true
                
                $manifest = $manifestResult.Data
                $manifest.Name | Should Be "PaymentPortal"
                $manifest.Version | Should Be "1.2.3"
                
                # Export reports
                $exportResult = Export-ReleaseReport -Manifest $manifest -OutputPathDir $script:ReportDir -ReportName "test_report"
                $exportResult.Success | Should Be $true
                
                $jsonReport = Join-Path $script:ReportDir "test_report.json"
                $htmlReport = Join-Path $script:ReportDir "test_report.html"
                
                (Test-Path $jsonReport) | Should Be $true
                (Test-Path $htmlReport) | Should Be $true
                
                # Read HTML report to verify embedded stylesheet title
                $htmlContent = Get-Content -Path $htmlReport -Raw
                $htmlContent | Should Match "Release Package Analysis"
            }
            finally {
                if (Test-Path $script:TestDir) {
                    Remove-Item -Path $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
                }
                if (Test-Path $script:ReportDir) {
                    Remove-Item -Path $script:ReportDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
