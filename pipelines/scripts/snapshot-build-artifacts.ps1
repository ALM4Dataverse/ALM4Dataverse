<#
.SYNOPSIS
    Copies a BUILD staging tree before deployment validation can modify it.
.DESCRIPTION
    Creates a new, independent publish tree. Links and Terraform state/runtime
    directories are rejected rather than followed or silently removed. A failed
    copy must not be published; callers publish only after this script returns.
    This does not inspect arbitrary file contents for secrets.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SourcePath,
    [Parameter(Mandatory)][string]$DestinationPath
)

$ErrorActionPreference = 'Stop'
$source = [System.IO.Path]::GetFullPath($SourcePath)
$destination = [System.IO.Path]::GetFullPath($DestinationPath)
$comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
$separator = [System.IO.Path]::DirectorySeparatorChar
if ($destination.Equals($source, $comparison) -or
    $destination.StartsWith($source.TrimEnd($separator) + $separator, $comparison) -or
    $source.StartsWith($destination.TrimEnd($separator) + $separator, $comparison)) {
    throw 'The BUILD snapshot and staging directories must be separate.'
}
if (Test-Path -LiteralPath $destination) {
    throw "BUILD snapshot destination already exists: '$destination'."
}

function Copy-BuildSnapshotItem {
    param([string]$Source, [string]$Destination)

    $item = Get-Item -LiteralPath $Source -Force
    if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Cannot publish BUILD artifacts containing a linked or reparse path: '$Source'."
    }
    if (($item.PSIsContainer -and $item.Name -ieq '.terraform') -or
        (-not $item.PSIsContainer -and $item.Name -imatch '(^|\.)tfstate(\.|$)')) {
        throw "Cannot publish BUILD artifacts containing Terraform state or runtime files: '$Source'. Remove sensitive files from the build inputs and retry."
    }
    if ($item.PSIsContainer) {
        $null = New-Item -ItemType Directory -Path $Destination
        foreach ($child in @(Get-ChildItem -LiteralPath $Source -Force)) {
            Copy-BuildSnapshotItem -Source $child.FullName -Destination (Join-Path $Destination $child.Name)
        }
    }
    else {
        Copy-Item -LiteralPath $Source -Destination $Destination
    }
}

Copy-BuildSnapshotItem -Source $source -Destination $destination
