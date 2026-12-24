function Resolve-SetupScaffoldTargetPath {
    <#
    .SYNOPSIS
        Validates a repository-relative project path for scaffolding.
    .DESCRIPTION
        Normalizes separators and rejects absolute paths, parent traversal, Git metadata
        and the repository root itself. Returns the normalized relative path so callers
        can safely join it to the repository working tree.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyString()][string]$RelativePath = '',
        [Parameter()][string]$Label = 'Project'
    )

    $normalized = ([string]$RelativePath).Trim().Replace('\', '/').Trim('/')
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        throw "$Label path is required."
    }
    if ($normalized.StartsWith('/') -or $normalized -match '^[A-Za-z]:' -or @($normalized.Split('/') | Where-Object { $_ -in @('', '.', '..', '.git') }).Count -gt 0) {
        throw "$Label path '$RelativePath' must be repository-relative without '.' or '..' segments or Git metadata."
    }

    $repositoryFull = [System.IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $targetFull = [System.IO.Path]::GetFullPath((Join-Path $repositoryFull ($normalized -replace '/', [System.IO.Path]::DirectorySeparatorChar)))
    $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    if (-not $targetFull.StartsWith($repositoryFull + [System.IO.Path]::DirectorySeparatorChar, $comparison)) {
        throw "$Label path '$RelativePath' must remain inside the repository."
    }
    return $normalized
}

function New-SetupScaffoldFileSet {
    <#
    .SYNOPSIS
        Writes missing starter files under a scaffold root without overwriting existing files.
    .DESCRIPTION
        Accepts a dictionary of repository-relative file paths and text content. Parent
        directories are created as needed. Existing files are reported as skipped and
        left byte-for-byte unchanged. Returns the created and skipped relative paths.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes starter project files requested by the caller scaffold action, which owns confirmation.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RootPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Files
    )

    $created = [System.Collections.Generic.List[string]]::new()
    $skipped = [System.Collections.Generic.List[string]]::new()
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    foreach ($relativePath in @($Files.Keys)) {
        $fileRelativePath = ([string]$relativePath).Replace('\', '/').TrimStart('/')
        $destination = Join-Path $RootPath ($fileRelativePath -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        if (Test-Path -LiteralPath $destination) {
            $skipped.Add($fileRelativePath)
            continue
        }
        $directory = Split-Path -Parent $destination
        if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory -PathType Container)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }
        [System.IO.File]::WriteAllText($destination, [string]$Files[$relativePath], $utf8)
        $created.Add($fileRelativePath)
    }
    return [pscustomobject]@{
        RootPath = $RootPath
        Created  = @($created.ToArray())
        Skipped  = @($skipped.ToArray())
    }
}

function Invoke-SetupScaffoldTool {
    <#
    .SYNOPSIS
        Runs a published scaffolding tool in a repository working directory.
    .DESCRIPTION
        Resolves the executable on PATH, runs it without a shell, captures combined output
        and throws a concise error when the tool is missing or exits non-zero. Tests stub
        this function to exercise scaffolds without network or external tools.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter()][AllowEmptyCollection()][string[]]$Arguments = @(),
        [Parameter(Mandatory)][string]$WorkingDirectory
    )

    $command = Get-Command -Name $FilePath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $command) {
        throw "Required scaffolding tool '$FilePath' was not found on PATH. Install it and rerun setup."
    }
    if (-not (Test-Path -LiteralPath $WorkingDirectory -PathType Container)) {
        throw "Scaffolding working directory '$WorkingDirectory' does not exist."
    }

    Push-Location -LiteralPath $WorkingDirectory
    try {
        $output = @(& $command.Source @Arguments 2>&1 | ForEach-Object { [string]$_ })
        $exitCode = $LASTEXITCODE
    }
    finally {
        Pop-Location
    }
    if ($exitCode -ne 0) {
        $detail = (@($output) | Select-Object -Last 8) -join [Environment]::NewLine
        throw "Scaffolding tool '$FilePath' failed with exit code $exitCode. $detail".Trim()
    }
    return [string[]]@($output)
}

function Add-SetupScaffoldDependencyUpdateConfig {
    <#
    .SYNOPSIS
        Ensures a repository has active dependency update coverage for scaffolded projects.
    .DESCRIPTION
        Preserves an existing Renovate or Dependabot configuration so setup never replaces
        deliberate update policy. When neither exists, creates a root renovate.json using
        Renovate's published recommended configuration, which covers npm, NuGet, Terraform
        and GitHub Actions locations and satisfies ALM-117 for the new project.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates the repository dependency update configuration requested by the caller scaffold action.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $existingCandidates = @(
        'renovate.json', 'renovate.jsonc', 'renovate.json5',
        '.github/renovate.json', '.github/renovate.jsonc', '.github/renovate.json5',
        '.gitlab/renovate.json', '.gitlab/renovate.jsonc', '.gitlab/renovate.json5',
        '.renovaterc', '.renovaterc.json', '.renovaterc.jsonc', '.renovaterc.json5',
        '.github/dependabot.yml', '.github/dependabot.yaml',
        '.azuredevops/dependabot.yml', '.azuredevops/dependabot.yaml'
    )
    foreach ($candidate in $existingCandidates) {
        if (Test-Path -LiteralPath (Join-Path $RepositoryRoot ($candidate -replace '/', [System.IO.Path]::DirectorySeparatorChar)) -PathType Leaf) {
            return [pscustomobject]@{ Action = 'Preserved'; Path = $candidate }
        }
    }

    $content = @'
{
  "$schema": "https://docs.renovatebot.com/renovate-schema.json",
  "extends": [
    "config:recommended"
  ]
}
'@
    $result = New-SetupScaffoldFileSet -RootPath $RepositoryRoot -Files ([ordered]@{ 'renovate.json' = $content })
    return [pscustomobject]@{ Action = 'Created'; Path = 'renovate.json'; Created = @($result.Created) }
}

function Get-SetupScaffoldNpmAnalyzerPackageJson {
    <#
    .SYNOPSIS
        Returns shared Dataverse analyzer package and lint metadata for npm scaffolds.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    return [pscustomobject]@{
        AnalyzerPackage = '@alm4dataverse/dataverse-analyzers'
        AnalyzerVersion = '0.2.1'
        EslintVersion   = '^10.0.0'
        TypeScriptVersion = '^5.9.3'
        VitestVersion   = '^5.1.2'
        EslintConfig = @'
import dataverse from '@alm4dataverse/dataverse-analyzers'

export default [
    ...dataverse,
    {
        rules: {
            // Optional project-specific overrides go after the recommended preset.
        },
    },
]
'@
        TestFile = @'
import { describe, expect, it } from 'vitest'

describe('scaffold', () => {
    it('runs a starter test', () => {
        expect(true).toBe(true)
    })
})
'@
    }
}

function New-SetupScaffoldProjectResult {
    <#
    .SYNOPSIS
        Builds the common result object returned by source-project scaffold functions.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory result object and changes no files.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter()][AllowEmptyCollection()][string[]]$Created = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Skipped = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Warnings = @(),
        [Parameter()][AllowNull()][object]$Mapping = $null,
        [Parameter()][AllowNull()][object]$Module = $null,
        [Parameter()][AllowNull()][object]$SharePointSet = $null,
        [Parameter()][AllowNull()][object]$FabricWorkspace = $null,
        [Parameter()][AllowNull()][object]$Hook = $null,
        [Parameter()][AllowNull()][string]$CodeSitePath = $null
    )

    return [pscustomobject]@{
        Kind              = $Kind
        ProjectPath       = $ProjectPath
        Created           = @($Created)
        Skipped           = @($Skipped)
        Warnings          = @($Warnings)
        Mapping           = $Mapping
        Module            = $Module
        SharePointSet     = $SharePointSet
        FabricWorkspace   = $FabricWorkspace
        Hook              = $Hook
        CodeSitePath      = $CodeSitePath
    }
}
