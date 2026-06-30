# PackageAnalyzer.psm1 - Package Analyzer module for Enterprise Release Management Engine

# Private helpers for standalone result mapping
function Get-ResultObject {
    param(
        [bool]$Success,
        $Data = $null,
        $Errors = @(),
        $Warnings = @(),
        [long]$ExecutionTimeMs = 0
    )
    if (Get-Command -Name New-EngineResult -ErrorAction SilentlyContinue) {
        return New-EngineResult -Success $Success -Data $Data -Errors $Errors -Warnings $Warnings -ExecutionTimeMs $ExecutionTimeMs
    }
    return [PSCustomObject]@{
        Success         = $Success
        Data            = $Data
        Errors          = $Errors
        Warnings        = $Warnings
        ExecutionTimeMs = $ExecutionTimeMs
    }
}

function Get-ErrorObject {
    param(
        [string]$Message,
        [string]$Category = 'Analyzer',
        $Exception = $null
    )
    if (Get-Command -Name New-EngineError -ErrorAction SilentlyContinue) {
        return New-EngineError -Message $Message -Category $Category -Exception $Exception
    }
    return [PSCustomObject]@{
        Message      = $Message
        Category     = $Category
        Timestamp    = [DateTime]::UtcNow
        Exception    = $Exception
        TargetObject = $null
    }
}

function Get-FileChecksum {
    param([string]$FilePath)
    if (Test-Path $FilePath) {
        $hashObj = Get-FileHash -Path $FilePath -Algorithm SHA256 -ErrorAction Stop
        return $hashObj.Hash
    }
    return $null
}

function Get-FileType {
    param([string]$Extension)
    $ext = $Extension.ToLower().TrimStart('.')
    switch ($ext) {
        'dll'    { return 'BIN' }
        'exe'    { return 'BIN' }
        'pdb'    { return 'BIN' }
        'so'     { return 'BIN' }
        'bin'    { return 'BIN' }
        'js'     { return 'JS' }
        'mjs'    { return 'JS' }
        'ts'     { return 'JS' }
        'css'    { return 'CSS' }
        'scss'   { return 'CSS' }
        'rdl'    { return 'RDL' }
        'config' { return 'Config' }
        'json'   { return 'Config' }
        'xml'    { return 'Config' }
        'yaml'   { return 'Config' }
        'yml'    { return 'Config' }
        'ini'    { return 'Config' }
        'png'    { return 'Images' }
        'jpg'    { return 'Images' }
        'jpeg'   { return 'Images' }
        'gif'    { return 'Images' }
        'svg'    { return 'Images' }
        'ico'    { return 'Images' }
        'sql'    { return 'SQL' }
        default  { return 'Other' }
    }
}

function Get-ReleasePackageInventory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FolderPath
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()
        
        try {
            if (-not (Test-Path $FolderPath)) {
                throw [System.IO.DirectoryNotFoundException]::new("Release folder not found at: '$FolderPath'")
            }

            $files = Get-ChildItem -Path $FolderPath -File -Recurse -ErrorAction Stop
            $inventory = [System.Collections.Generic.List[object]]::new()

            $folderAbsPath = [System.IO.Path]::GetFullPath($FolderPath)

            foreach ($file in $files) {
                # Calculate relative path with forward slashes for portability
                $fileAbsPath = $file.FullName
                $relPath = $fileAbsPath.Substring($folderAbsPath.Length).TrimStart([System.IO.Path]::DirectorySeparatorChar)
                $relPath = $relPath -replace '\\', '/'

                $checksum = Get-FileChecksum -FilePath $file.FullName
                $type = Get-FileType -Extension $file.Extension

                $inventory.Add([PSCustomObject]@{
                    RelativePath = $relPath
                    Name         = $file.Name
                    Size         = $file.Length
                    Extension    = $file.Extension
                    Type         = $type
                    SHA256       = $checksum
                })
            }

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data $inventory -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Inventory scan failed: $_" -Category "InventoryScan" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Test-ReleasePackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FolderPath
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            $invResult = Get-ReleasePackageInventory -FolderPath $FolderPath
            if (-not $invResult.Success) {
                return $invResult
            }
            $inventory = $invResult.Data

            # 1. Category Summary
            $categories = @{
                'BIN'    = 0
                'JS'     = 0
                'CSS'    = 0
                'RDL'    = 0
                'Config' = 0
                'Images' = 0
                'SQL'    = 0
                'Other'  = 0
            }
            $totalSize = 0L
            foreach ($file in $inventory) {
                $categories[$file.Type]++
                $totalSize += $file.Size
            }

            # 2. Duplicate Detection (by SHA256)
            $duplicates = [System.Collections.Generic.List[object]]::new()
            $groups = $inventory | Group-Object SHA256
            foreach ($g in $groups) {
                if ($null -ne $g.Name -and $g.Name -ne "" -and $g.Count -gt 1) {
                    $dupPaths = $g.Group | ForEach-Object { $_.RelativePath }
                    $duplicates.Add([PSCustomObject]@{
                        SHA256    = $g.Name
                        FileCount = $g.Count
                        Paths     = $dupPaths
                    })
                }
            }

            # 3. Warnings and Rule Validations
            $warningsList = [System.Collections.Generic.List[string]]::new()
            foreach ($file in $inventory) {
                if ($file.Size -eq 0) {
                    $warningsList.Add("Empty file found: $($file.RelativePath)")
                }
                
                # Detect unauthorized folders / source control details
                if ($file.RelativePath -like "*.git*" -or $file.RelativePath -like "*node_modules*" -or $file.RelativePath -like "*.vscode*") {
                    $warningsList.Add("Unauthorized workspace directory artifact found: $($file.RelativePath)")
                }
                
                # Detect temporary files
                if ($file.RelativePath -like "*.tmp" -or $file.RelativePath -like "*temp*") {
                    $warningsList.Add("Temporary file found in package: $($file.RelativePath)")
                }
            }

            $summary = [PSCustomObject]@{
                TotalFiles     = $inventory.Count
                TotalSize      = $totalSize
                CategoryCounts = [PSCustomObject]$categories
            }

            $status = [PSCustomObject]@{
                IsValid    = ($errors.Count -eq 0)
                Summary    = $summary
                Duplicates = $duplicates
                Warnings   = $warningsList
                Inventory  = $inventory
            }

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data $status -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Package validation failed: $_" -Category "PackageValidation" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function New-ReleaseManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FolderPath,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$Version
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            $valResult = Test-ReleasePackage -FolderPath $FolderPath
            if (-not $valResult.Success) {
                return $valResult
            }
            $valData = $valResult.Data

            $manifest = [ordered]@{
                Name        = $Name
                Version     = $Version
                Timestamp   = [DateTime]::UtcNow.ToString("o")
                Summary     = $valData.Summary
                Warnings    = $valData.Warnings
                Duplicates  = $valData.Duplicates
                Inventory   = $valData.Inventory
            }

            $stopwatch.Stop()
            return (Get-ResultObject -Success $true -Data ([PSCustomObject]$manifest) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Failed to build release manifest: $_" -Category "ManifestBuild" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

function Export-ReleaseReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Manifest,

        [Parameter(Mandatory = $true)]
        [string]$OutputPathDir,

        [Parameter(Mandatory = $false)]
        [string]$ReportName = 'release_analysis_report'
    )
    process {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $errors = [System.Collections.Generic.List[object]]::new()

        try {
            if (-not (Test-Path $OutputPathDir)) {
                $null = New-Item -ItemType Directory -Path $OutputPathDir -Force -ErrorAction Stop
            }

            $jsonReportPath = Join-Path $OutputPathDir "$ReportName.json"
            $htmlReportPath = Join-Path $OutputPathDir "$ReportName.html"

            # 1. Save JSON Report
            $jsonContent = ConvertTo-Json -InputObject $Manifest -Depth 10
            $jsonContent | Out-File -FilePath $jsonReportPath -Encoding utf8 -Force -ErrorAction Stop

            # 2. Generate HTML Report
            $warningsHtml = ""
            $dupColor = if ($Manifest.Duplicates.Count -gt 0) { 'var(--accent-warning)' } else { 'var(--text-main)' }
            $warnColor = if ($Manifest.Warnings.Count -gt 0) { 'var(--accent-danger)' } else { 'var(--text-main)' }

            if ($Manifest.Warnings.Count -gt 0) {
                foreach ($w in $Manifest.Warnings) {
                    $warningsHtml += "<div class='alert-row'>$w</div>"
                }
            } else {
                $warningsHtml = "<div class='alert-row' style='background-color:rgba(16,185,129,0.1); border-left: 4px solid var(--accent-success);'>No warnings found. Package is valid.</div>"
            }

            # Generate Category Flex bars
            $categoryBars = ""
            $totalCount = $Manifest.Summary.TotalFiles
            foreach ($prop in $Manifest.Summary.CategoryCounts.PSObject.Properties) {
                $count = $prop.Value
                $pct = 0
                if ($totalCount -gt 0) {
                    $pct = [math]::Round(($count / $totalCount) * 100, 1)
                }
                $categoryBars += @"
                <div class="progress-bar-container">
                    <div class="progress-label">
                        <span>$($prop.Name)</span>
                        <span>$count ($pct%)</span>
                    </div>
                    <div class="progress-track">
                        <div class="progress-fill" style="width: $pct%;"></div>
                    </div>
                </div>
"@
            }

            # Generate Duplicates rows
            $dupRows = ""
            if ($Manifest.Duplicates.Count -gt 0) {
                foreach ($d in $Manifest.Duplicates) {
                    $pathsList = ($d.Paths | ForEach-Object { "<li>$_</li>" }) -join ""
                    $dupRows += @"
                    <tr>
                        <td style="font-family:monospace; color:var(--text-muted); font-size:0.8rem;">$($d.SHA256)</td>
                        <td>$($d.FileCount)</td>
                        <td><ul style="margin:0; padding-left:1.2rem;">$pathsList</ul></td>
                    </tr>
"@
                }
            } else {
                $dupRows = "<tr><td colspan='3' style='text-align:center; color:var(--text-muted);'>No duplicate files found.</td></tr>"
            }

            # Generate Inventory rows
            $invRows = ""
            foreach ($f in $Manifest.Inventory) {
                $sizeKb = [math]::Round($f.Size / 1024, 2)
                $badgeClass = "badge-other"
                switch ($f.Type) {
                    'BIN'    { $badgeClass = "badge-bin" }
                    'JS'     { $badgeClass = "badge-js" }
                    'CSS'    { $badgeClass = "badge-css" }
                    'Config' { $badgeClass = "badge-config" }
                    'SQL'    { $badgeClass = "badge-sql" }
                }
                $invRows += @"
                <tr>
                    <td style="font-weight:500;">$($f.Name)</td>
                    <td style="color:var(--text-muted);">$($f.RelativePath)</td>
                    <td><span class="badge $badgeClass">$($f.Type)</span></td>
                    <td>$sizeKb KB</td>
                    <td style="font-family:monospace; color:var(--text-muted); font-size:0.75rem;">$($f.SHA256)</td>
                </tr>
"@
            }

            # Size Formatting
            $sizeFormatted = ""
            $sizeInBytes = $Manifest.Summary.TotalSize
            if ($sizeInBytes -gt 1GB) {
                $sizeFormatted = "$([math]::Round($sizeInBytes / 1GB, 2)) GB"
            } elseif ($sizeInBytes -gt 1MB) {
                $sizeFormatted = "$([math]::Round($sizeInBytes / 1MB, 2)) MB"
            } else {
                $sizeFormatted = "$([math]::Round($sizeInBytes / 1KB, 2)) KB"
            }

            $htmlTemplate = @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>ERME - Release Package Analysis</title>
    <style>
        @import url('https://fonts.googleapis.com/css2?family=Inter:wght@300;400;500;600;700&display=swap');
        :root {
            --bg-color: #0f172a;
            --card-bg: #1e293b;
            --text-main: #f8fafc;
            --text-muted: #94a3b8;
            --accent-primary: #3b82f6;
            --accent-success: #10b981;
            --accent-warning: #f59e0b;
            --accent-danger: #ef4444;
            --border-color: #334155;
        }
        body {
            font-family: 'Inter', sans-serif;
            background-color: var(--bg-color);
            color: var(--text-main);
            margin: 0;
            padding: 2rem;
        }
        .container {
            max-width: 1200px;
            margin: 0 auto;
        }
        .header {
            background: linear-gradient(135deg, #1e3a8a, #0f172a);
            padding: 2.5rem;
            border-radius: 12px;
            border: 1px solid var(--border-color);
            margin-bottom: 2rem;
            box-shadow: 0 4px 20px rgba(0, 0, 0, 0.3);
        }
        .header h1 {
            margin: 0 0 0.5rem 0;
            font-size: 2.2rem;
            font-weight: 700;
        }
        .header-meta {
            color: var(--text-muted);
            font-size: 0.95rem;
            display: flex;
            gap: 2rem;
        }
        .grid-stats {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
            gap: 1.5rem;
            margin-bottom: 2rem;
        }
        .card-stat {
            background-color: var(--card-bg);
            padding: 1.5rem;
            border-radius: 10px;
            border: 1px solid var(--border-color);
            transition: transform 0.2s, box-shadow 0.2s;
        }
        .card-stat:hover {
            transform: translateY(-2px);
            box-shadow: 0 4px 15px rgba(0, 0, 0, 0.2);
        }
        .stat-title {
            color: var(--text-muted);
            font-size: 0.85rem;
            text-transform: uppercase;
            font-weight: 600;
            letter-spacing: 0.05em;
        }
        .stat-value {
            font-size: 1.8rem;
            font-weight: 700;
            margin: 0.5rem 0;
        }
        .stat-desc {
            font-size: 0.8rem;
            color: var(--text-muted);
        }
        .grid-main {
            display: grid;
            grid-template-columns: 1fr 2fr;
            gap: 1.5rem;
            margin-bottom: 2rem;
        }
        @media (max-width: 900px) {
            .grid-main {
                grid-template-columns: 1fr;
            }
        }
        .section-card {
            background-color: var(--card-bg);
            padding: 1.5rem;
            border-radius: 10px;
            border: 1px solid var(--border-color);
            margin-bottom: 1.5rem;
        }
        .section-title {
            margin-top: 0;
            font-size: 1.25rem;
            font-weight: 600;
            border-bottom: 1px solid var(--border-color);
            padding-bottom: 0.75rem;
            margin-bottom: 1rem;
        }
        .progress-bar-container {
            margin-bottom: 1rem;
        }
        .progress-label {
            display: flex;
            justify-content: space-between;
            font-size: 0.85rem;
            margin-bottom: 0.25rem;
        }
        .progress-track {
            background-color: #0f172a;
            height: 8px;
            border-radius: 4px;
            overflow: hidden;
        }
        .progress-fill {
            background-color: var(--accent-primary);
            height: 100%;
        }
        table {
            width: 100%;
            border-collapse: collapse;
            font-size: 0.85rem;
            text-align: left;
        }
        th, td {
            padding: 0.75rem;
            border-bottom: 1px solid var(--border-color);
        }
        th {
            color: var(--text-muted);
            font-weight: 600;
        }
        tr:hover td {
            background-color: rgba(255, 255, 255, 0.02);
        }
        .badge {
            display: inline-block;
            padding: 0.2rem 0.5rem;
            border-radius: 4px;
            font-size: 0.75rem;
            font-weight: 600;
        }
        .badge-bin { background-color: rgba(59, 130, 246, 0.15); color: #60a5fa; }
        .badge-js { background-color: rgba(16, 185, 129, 0.15); color: #34d399; }
        .badge-css { background-color: rgba(245, 158, 11, 0.15); color: #fbbf24; }
        .badge-config { background-color: rgba(6, 182, 212, 0.15); color: #22d3ee; }
        .badge-sql { background-color: rgba(139, 92, 246, 0.15); color: #a78bfa; }
        .badge-other { background-color: rgba(148, 163, 184, 0.15); color: #cbd5e1; }
        .alert-row {
            background-color: rgba(239, 68, 68, 0.1);
            border-left: 4px solid var(--accent-danger);
            padding: 0.75rem;
            border-radius: 4px;
            margin-bottom: 0.5rem;
            font-size: 0.85rem;
        }
    </style>
</head>
<body>
    <div class="container">
        <!-- Header -->
        <div class="header">
            <h1>Release Package Analysis</h1>
            <div class="header-meta">
                <span><strong>Package:</strong> $($Manifest.Name)</span>
                <span><strong>Version:</strong> v$($Manifest.Version)</span>
                <span><strong>Analyzed at:</strong> $($Manifest.Timestamp)</span>
            </div>
        </div>

        <!-- Summary Statistics -->
        <div class="grid-stats">
            <div class="card-stat">
                <div class="stat-title">Total Files</div>
                <div class="stat-value">$($Manifest.Summary.TotalFiles)</div>
                <div class="stat-desc">Included in package</div>
            </div>
            <div class="card-stat">
                <div class="stat-title">Total Package Size</div>
                <div class="stat-value">$sizeFormatted</div>
                <div class="stat-desc">Size on disk</div>
            </div>
            <div class="card-stat">
                <div class="stat-title">Duplicate Groups</div>
                <div class="stat-value" style="color: $dupColor;">$($Manifest.Duplicates.Count)</div>
                <div class="stat-desc">Duplicate file clusters</div>
            </div>
            <div class="card-stat">
                <div class="stat-title">Validation Warnings</div>
                <div class="stat-value" style="color: $warnColor;">$($Manifest.Warnings.Count)</div>
                <div class="stat-desc">Non-critical package alerts</div>
            </div>
        </div>

        <div class="grid-main">
            <!-- Left Pane: Breakdowns and Warnings -->
            <div>
                <div class="section-card">
                    <h2 class="section-title">File Types Breakdown</h2>
                    $categoryBars
                </div>

                <div class="section-card">
                    <h2 class="section-title">Validation Alerts</h2>
                    $warningsHtml
                </div>
            </div>

            <!-- Right Pane: Duplicates and Inventory -->
            <div>
                <div class="section-card">
                    <h2 class="section-title">Duplicate Redundancies</h2>
                    <table>
                        <thead>
                            <tr>
                                <th>SHA256 Hash</th>
                                <th>Count</th>
                                <th>Redundant Paths</th>
                            </tr>
                        </thead>
                        <tbody>
                            $dupRows
                        </tbody>
                    </table>
                </div>

                <div class="section-card">
                    <h2 class="section-title">Full Package Inventory</h2>
                    <table>
                        <thead>
                            <tr>
                                <th>Name</th>
                                <th>Relative Path</th>
                                <th>Type</th>
                                <th>Size</th>
                                <th>SHA256 Checksum</th>
                            </tr>
                        </thead>
                        <tbody>
                            $invRows
                        </tbody>
                    </table>
                </div>
            </div>
        </div>
    </div>
</body>
</html>
"@

            $htmlTemplate | Out-File -FilePath $htmlReportPath -Encoding utf8 -Force -ErrorAction Stop

            $stopwatch.Stop()
            $reportPathsObj = [PSCustomObject]@{
                JsonReportPath = $jsonReportPath
                HtmlReportPath = $htmlReportPath
            }
            return (Get-ResultObject -Success $true -Data $reportPathsObj -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
        catch {
            $stopwatch.Stop()
            $errObj = Get-ErrorObject -Message "Exporting report failed: $_" -Category "ReportExport" -Exception $_.Exception
            $errors.Add($errObj)
            return (Get-ResultObject -Success $false -Errors @($errors.ToArray()) -ExecutionTimeMs $stopwatch.ElapsedMilliseconds)
        }
    }
}

Export-ModuleMember -Function @(
    'Get-ReleasePackageInventory',
    'Test-ReleasePackage',
    'New-ReleaseManifest',
    'Export-ReleaseReport'
)
