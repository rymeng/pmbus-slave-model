Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$rootPrefix = $root.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
$comparison = [System.StringComparison]::OrdinalIgnoreCase

function Assert-InWorkspace {
    param([string]$Path)
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    if (-not $fullPath.StartsWith($rootPrefix, $comparison)) {
        throw "Path is outside the workspace: $fullPath"
    }
    return $fullPath
}

function Get-RelativePath {
    param([string]$Path)
    $fullPath = Assert-InWorkspace $Path
    return $fullPath.Substring($rootPrefix.Length).Replace('\', '/')
}

function Test-KeptFile {
    param([string]$RelativePath)
    if ($RelativePath -match '^[^/]+\.xpr$') { return $true }
    if ($RelativePath -eq '.gitignore' -or $RelativePath -eq 'LICENSE') { return $true }
    if ($RelativePath -eq 'README.md' -or $RelativePath -eq 'README_CHN.md') { return $true }
    if ($RelativePath -match '^(hardware|doc)/') { return $true }
    if ($RelativePath -match '^\.agent/' -or $RelativePath -match '^\.vscode/') { return $true }
    if ($RelativePath -eq 'pmbus-slave-model.scripts/build/build.tcl') { return $true }
    if ($RelativePath -eq 'pmbus-slave-model.scripts/build/build.ps1') { return $true }
    if ($RelativePath -eq 'pmbus-slave-model.scripts/clean/clean.ps1') { return $true }
    if ($RelativePath -match '^pmbus-slave-model\.srcs/(rtl|verification)/.+\.sv$') { return $true }
    if ($RelativePath -match '^pmbus-slave-model\.srcs/constraint/.+\.xdc$') { return $true }
    return $false
}

function Get-WorkspaceInventory {
    $files = New-Object 'System.Collections.Generic.List[System.IO.FileInfo]'
    $directories = New-Object 'System.Collections.Generic.List[System.IO.DirectoryInfo]'
    $reparsePoints = New-Object 'System.Collections.Generic.List[System.IO.FileSystemInfo]'
    $pending = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $pending.Push((Get-Item -LiteralPath $root))
    while ($pending.Count -gt 0) {
        $directory = $pending.Pop()
        foreach ($item in Get-ChildItem -LiteralPath $directory.FullName -Force) {
            $relativePath = Get-RelativePath $item.FullName
            if ($relativePath -eq '.git' -or $relativePath -match '^\.git/' -or
                $relativePath -eq 'hardware' -or $relativePath -eq 'doc') { continue }
            if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                $reparsePoints.Add($item)
            } elseif ($item.PSIsContainer) {
                $directories.Add($item)
                $pending.Push($item)
            } else {
                $files.Add($item)
            }
        }
    }
    return [pscustomobject]@{
        Files = $files
        Directories = $directories
        ReparsePoints = $reparsePoints
    }
}

$inventory = Get-WorkspaceInventory
if ($inventory.ReparsePoints.Count -ne 0) {
    $inventory.ReparsePoints | ForEach-Object { Write-Warning "Reparse point: $($_.FullName)" }
    throw 'Symbolic links or junctions require manual review before cleaning.'
}

$kept = @($inventory.Files | Where-Object { Test-KeptFile (Get-RelativePath $_.FullName) })
$doomed = @($inventory.Files | Where-Object { -not (Test-KeptFile (Get-RelativePath $_.FullName)) })
$expected = @(
    'pmbus-slave-model.xpr',
    'pmbus-slave-model.scripts/build/build.tcl',
    'pmbus-slave-model.scripts/build/build.ps1',
    'pmbus-slave-model.scripts/clean/clean.ps1',
    '.agent/clear-style.md',
    '.gitignore',
    'LICENSE'
)
foreach ($relativePath in $expected) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $relativePath) -PathType Leaf)) {
        throw "Required protected file is missing: $relativePath"
    }
}
if ($kept.Count -lt 50) {
    throw "Only $($kept.Count) protected files found; expected at least 50. Cleaning stopped."
}

$bytes = ($doomed | Measure-Object -Property Length -Sum).Sum
if ($null -eq $bytes) { $bytes = 0 }
Write-Output ("Protected files: {0}; files to delete: {1}; reclaim: {2:N1} MB" -f $kept.Count, $doomed.Count, ($bytes / 1MB))
$doomed | Select-Object -First 50 | ForEach-Object { Write-Output (Get-RelativePath $_.FullName) }
if ($doomed.Count -gt 50) { Write-Output ("... and {0} more files" -f ($doomed.Count - 50)) }

foreach ($file in $doomed) {
    Remove-Item -LiteralPath (Assert-InWorkspace $file.FullName) -Force
}

foreach ($directory in @($inventory.Directories | Sort-Object { $_.FullName.Length } -Descending)) {
    $path = Assert-InWorkspace $directory.FullName
    $relativePath = Get-RelativePath $path
    if ($relativePath -eq 'hardware' -or $relativePath -match '^hardware/' -or
        $relativePath -eq 'doc' -or $relativePath -match '^doc/' -or
        $relativePath -eq '.agent' -or $relativePath -match '^\.agent/' -or
        $relativePath -eq '.vscode' -or $relativePath -match '^\.vscode/') { continue }
    if (@(Get-ChildItem -LiteralPath $path -Force).Count -eq 0) {
        Remove-Item -LiteralPath $path -Force
    }
}

$remaining = Get-WorkspaceInventory
$unprotected = @($remaining.Files | Where-Object { -not (Test-KeptFile (Get-RelativePath $_.FullName)) })
if ($unprotected.Count -ne 0) {
    throw "$($unprotected.Count) unprotected files remain after cleaning."
}
Write-Output ("Done. Deleted {0} files ({1:N1} MB); kept {2} protected files." -f $doomed.Count, ($bytes / 1MB), $kept.Count)
