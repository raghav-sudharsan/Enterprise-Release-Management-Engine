# Release Package Analyzer Module Guide - ERME

The Package Analyzer module (`PackageAnalyzer` module) provides deep analysis of release folders. It scans and indexes directories recursively, computes cryptographic hashes, identifies duplicate files, enforces layout validation rules, and generates interactive SRE reports.

---

## 1. File Classification Engine

Files are dynamically categorized based on their extension:

| Category | Extensions Mapped | Description |
|---|---|---|
| **BIN** | `.dll`, `.exe`, `.pdb`, `.so`, `.bin` | Binary execution logic and symbols. |
| **JS** | `.js`, `.mjs`, `.ts` | Client or server scripting assets. |
| **CSS** | `.css`, `.scss` | Layout styling files. |
| **RDL** | `.rdl` | SQL Server Reporting Services reports. |
| **Config** | `.config`, `.json`, `.xml`, `.yaml`, `.yml`, `.ini` | Structural configuration settings. |
| **Images** | `.png`, `.jpg`, `.jpeg`, `.gif`, `.svg`, `.ico` | Image graphical assets. |
| **SQL** | `.sql` | Database schema or migration scripts. |
| **Other** | *any other extension* | Unclassified text, code, or data structures. |

---

## 2. Validation & Security Checks

During package validation (`Test-ReleasePackage`), the engine scans for architectural anomalies and issues warnings for:
1. **Empty Files**: Identifies any file with a size of `0 bytes`.
2. **Unauthorized Assets**: Scans for source control folders (`.git`), editor config directories (`.vscode`), and developer package folders (`node_modules`) to avoid checking development clutter into release branches.
3. **Temporary Logs**: Warns if temporary files (`*.tmp` or files containing `temp` in name) are present in the package path.

---

## 3. Duplicate Detection

The engine groups all files by their computed SHA-256 hash. If multiple relative file paths map to the same hash, they are flagged as a duplicate group. This lets DevOps engineers find and remove redundant files to minimize package footprints.

---

## 4. API Reference

### `Get-ReleasePackageInventory`
Recursively walks the release folder and compiles file details.
* **Syntax**: `Get-ReleasePackageInventory -FolderPath <string>`
* **Returns**: Standardized result containing a list of file details (relative path, size, extension, type, SHA256 checksum).

### `Test-ReleasePackage`
Audits the release package folder structure.
* **Syntax**: `Test-ReleasePackage -FolderPath <string>`
* **Returns**: Standardized result including validation status, summary breakdown counts, list of duplicate file groups, warnings list, and the inventory array.

### `New-ReleaseManifest`
Creates a release manifest object.
* **Syntax**: `New-ReleaseManifest -FolderPath <string> -Name <string> -Version <string>`
* **Returns**: Standardized result containing the full release manifest PSCustomObject.

### `Export-ReleaseReport`
Generates JSON and HTML reports.
* **Syntax**: `Export-ReleaseReport -Manifest <PSCustomObject> -OutputPathDir <string> [-ReportName <string>]`
* **Outputs**:
  * `<ReportName>.json`: Compressed raw manifest file.
  * `<ReportName>.html`: Responsive dark-themed HTML file with embedded styles. It presents key stats cards, category progress indicators, validation warning blocks, duplicate charts, and the full inventory table.
