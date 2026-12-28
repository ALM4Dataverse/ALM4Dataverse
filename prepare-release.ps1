#Requires -Version 7.0

<#
.SYNOPSIS
    Prepares setup installers for release.
    This extracts the release logic from the GitHub workflow for testability.

.DESCRIPTION
    Processes setup-azdo.ps1 and setup-github.ps1 by replacing placeholders with actual values,
    packages the alm4d CLI, and writes SHA256SUMS for every published release asset.
    This script can be run locally to test the release preparation process.

.PARAMETER TagName
    The release tag (e.g., v1.0.0)

.PARAMETER OutputDir
    Directory where the processed setup scripts will be written

.PARAMETER UpstreamRepo
    (Optional) URL of the upstream repository. Defaults to https://github.com/ALM4Dataverse/ALM4Dataverse.git

.EXAMPLE
    .\prepare-release.ps1 -TagName v1.2.3 -OutputDir ./release

.EXAMPLE
    .\prepare-release.ps1 -TagName v1.2.3 -OutputDir ./release -UpstreamRepo https://github.com/myorg/MyRepo.git
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$TagName,

    [Parameter(Mandatory = $true, Position = 1)]
    [string]$OutputDir,

    [Parameter(Position = 2)]
    [string]$UpstreamRepo = 'https://github.com/ALM4Dataverse/ALM4Dataverse.git'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = $PSScriptRoot

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Preparing setup scripts for release" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Configuration:"
Write-Host "  Tag:          $TagName"
Write-Host "  Output dir:   $OutputDir"
Write-Host "  Upstream URL: $UpstreamRepo"
Write-Host "  Script dir:   $ScriptDir"
Write-Host ""

# Step 1: Extract Rnwood.Dataverse.Data.PowerShell version from alm-config-defaults.psd1
Write-Host "Step 1: Extracting version from alm-config-defaults.psd1..." -ForegroundColor Yellow

$ConfigFile = Join-Path $ScriptDir 'alm-config-defaults.psd1'
if (-not (Test-Path $ConfigFile)) {
    Write-Host "ERROR: Config file not found: $ConfigFile" -ForegroundColor Red
    exit 1
}

# Use Import-PowerShellDataFile to reliably read the version
try {
    $config = Import-PowerShellDataFile -Path $ConfigFile

    if (-not $config.ContainsKey('scriptDependencies')) {
        throw "Config file is missing 'scriptDependencies' key"
    }

    if (-not $config.scriptDependencies.ContainsKey('Rnwood.Dataverse.Data.PowerShell')) {
        throw "Config file scriptDependencies is missing 'Rnwood.Dataverse.Data.PowerShell' key"
    }

    $DataverseVersion = $config.scriptDependencies.'Rnwood.Dataverse.Data.PowerShell'

    if ([string]::IsNullOrWhiteSpace($DataverseVersion)) {
        throw "Version string is empty or null"
    }

    Write-Host "  Found version: $DataverseVersion" -ForegroundColor Green
}
catch {
    Write-Host "ERROR: Could not extract Rnwood.Dataverse.Data.PowerShell version from config file" -ForegroundColor Red
    Write-Host "  Details: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

Write-Host ""

# Define placeholders used during release preparation
$Alm4DataverseRefPlaceholder       = '__ALM4DATAVERSE_REF__'
$Alm4DataverseVersionPlaceholder   = '__ALM4DATAVERSE_VERSION__'
$RnwoodDataverseVersionPlaceholder = '__RNWOOD_DATAVERSE_VERSION__'
$UpstreamRepoPlaceholder           = '__UPSTREAM_REPO__'
$SetupCommonLibPlaceholder         = '__SETUP_COMMON_LIB__'
$SetupAzDoBootstrapLibPlaceholder  = '__SETUP_AZDO_BOOTSTRAP_LIB__'
$SetupAzDoLibPlaceholder           = '__SETUP_AZDO_LIB__'
$SetupGitHubBootstrapLibPlaceholder = '__SETUP_GITHUB_BOOTSTRAP_LIB__'
$SetupGitHubLibPlaceholder         = '__SETUP_GITHUB_LIB__'
$SetupGitLabBootstrapLibPlaceholder = '__SETUP_GITLAB_BOOTSTRAP_LIB__'
$SetupGitLabLibPlaceholder         = '__SETUP_GITLAB_LIB__'

$SetupSourceDirectory = Join-Path $ScriptDir 'setup'
$SetupSourceManifestPath = Join-Path $SetupSourceDirectory 'setup-sources.psd1'
if (-not (Test-Path -LiteralPath $SetupSourceManifestPath -PathType Leaf)) {
    Write-Host "ERROR: Setup source manifest not found: $SetupSourceManifestPath" -ForegroundColor Red
    exit 1
}

try {
    $setupSourceManifest = Import-PowerShellDataFile -LiteralPath $SetupSourceManifestPath
    foreach ($sourceGroup in @('Common', 'AzDoBootstrap', 'AzDo', 'GitHubBootstrap', 'GitHub', 'GitLabBootstrap', 'GitLab')) {
        if (-not $setupSourceManifest.ContainsKey($sourceGroup) -or @($setupSourceManifest[$sourceGroup]).Count -eq 0) {
            throw "Setup source manifest is missing the '$sourceGroup' source list."
        }
    }
}
catch {
    Write-Host "ERROR: Could not read $SetupSourceManifestPath`: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

function Get-SetupSourceContent {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$RelativePaths)

    $sourceContents = [System.Collections.Generic.List[string]]::new()
    foreach ($relativePath in $RelativePaths) {
        $sourcePath = Join-Path $SetupSourceDirectory $relativePath
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
            throw "Setup source file not found: $sourcePath"
        }
        $sourceContents.Add((Get-Content -LiteralPath $sourcePath -Raw))
    }
    return $sourceContents -join [Environment]::NewLine
}

function ConvertTo-EmbeddedSetupSource {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Content)

    return $Content
}

try {
    $commonLibraryContent = ConvertTo-EmbeddedSetupSource -Content (Get-SetupSourceContent -RelativePaths $setupSourceManifest.Common)
    $azdoBootstrapLibraryContent = ConvertTo-EmbeddedSetupSource -Content (Get-SetupSourceContent -RelativePaths $setupSourceManifest.AzDoBootstrap)
    $azdoLibraryContent = ConvertTo-EmbeddedSetupSource -Content (Get-SetupSourceContent -RelativePaths $setupSourceManifest.AzDo)
    $githubBootstrapLibraryContent = ConvertTo-EmbeddedSetupSource -Content (Get-SetupSourceContent -RelativePaths $setupSourceManifest.GitHubBootstrap)
    $githubLibraryContent = ConvertTo-EmbeddedSetupSource -Content (Get-SetupSourceContent -RelativePaths $setupSourceManifest.GitHub)
    $gitlabBootstrapLibraryContent = ConvertTo-EmbeddedSetupSource -Content (Get-SetupSourceContent -RelativePaths $setupSourceManifest.GitLabBootstrap)
    $gitlabLibraryContent = ConvertTo-EmbeddedSetupSource -Content (Get-SetupSourceContent -RelativePaths $setupSourceManifest.GitLab)
}
catch {
    Write-Host "ERROR: Could not assemble setup source: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

function Invoke-ProcessSetupScript {
    <#
    .SYNOPSIS
        Writes one standalone installer using the release values in script scope.
    .DESCRIPTION
        Substitutes release/version/upstream placeholders, embeds shared and provider
        source, then validates the standalone installer syntax. Exits the process on
        read/write/parse failure or a required placeholder remaining in the output;
        it does not publish the generated installer.
    .PARAMETER PlaceholdersToVerify
        Placeholders required to disappear for this provider's source template.
    .PARAMETER ProviderLibraryPlaceholder
        The provider source marker to replace in this installer template.
    .PARAMETER ProviderLibraryContent
        Ordered provider source fragments embedded at the marker.
    .PARAMETER BootstrapLibraryPlaceholder
        The provider bootstrap source marker to replace in this installer template.
    .PARAMETER BootstrapLibraryContent
        Ordered provider bootstrap source fragments embedded at the marker.
    #>
    param(
        [Parameter(Mandatory)][string]$SourceFile,
        [Parameter(Mandatory)][string]$OutputFile,
        [Parameter(Mandatory)][string]$ScriptLabel,
        [Parameter()][string[]]$PlaceholdersToVerify,
        [Parameter(Mandatory)][string]$ProviderLibraryPlaceholder,
        [Parameter(Mandatory)][string]$ProviderLibraryContent,
        [Parameter(Mandatory)][string]$BootstrapLibraryPlaceholder,
        [Parameter(Mandatory)][string]$BootstrapLibraryContent
    )

    Write-Host "Processing $ScriptLabel..." -ForegroundColor Yellow

    if (-not (Test-Path $SourceFile)) {
        Write-Host "ERROR: Source file not found: $SourceFile" -ForegroundColor Red
        exit 1
    }

    try {
        $content = Get-Content -Path $SourceFile -Raw
    }
    catch {
        Write-Host "ERROR: Could not read $SourceFile`: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }

    # Replace all known placeholders (scripts that don't use a placeholder simply won't be affected)
    $content = $content -replace [regex]::Escape($Alm4DataverseRefPlaceholder),       $TagName
    $content = $content -replace [regex]::Escape($Alm4DataverseVersionPlaceholder),   $TagName
    $content = $content -replace [regex]::Escape($RnwoodDataverseVersionPlaceholder), $DataverseVersion
    $content = $content -replace [regex]::Escape($UpstreamRepoPlaceholder),           $UpstreamRepo
    $content = $content.Replace($SetupCommonLibPlaceholder, $commonLibraryContent)
    $content = $content.Replace($BootstrapLibraryPlaceholder, $BootstrapLibraryContent)
    $content = $content.Replace($ProviderLibraryPlaceholder, $ProviderLibraryContent)

    try {
        # Windows PowerShell 5.1 reads a UTF-8 file without a BOM as ANSI and then
        # fails to parse the Unicode banner and status markers in the installer.
        [System.IO.File]::WriteAllText($OutputFile, $content, [System.Text.UTF8Encoding]::new($true))
    }
    catch {
        Write-Host "ERROR: Could not write $OutputFile`: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }

    Write-Host "  Processed $ScriptLabel with:" -ForegroundColor Green
    Write-Host "    ALM4DATAVERSE_REF:        $TagName"
    Write-Host "    ALM4DATAVERSE_VERSION:    $TagName"
    Write-Host "    RNWOOD_DATAVERSE_VERSION: $DataverseVersion"
    Write-Host "    UPSTREAM_REPO:            $UpstreamRepo"
    Write-Host ""

    # Verify that the required placeholders were replaced
    $outContent = Get-Content -Path $OutputFile -Raw
    $remaining  = @()

    foreach ($ph in $PlaceholdersToVerify) {
        if ($outContent -match [regex]::Escape($ph)) {
            $remaining += $ph
        }
    }

    if ($remaining.Count -gt 0) {
        Write-Host "ERROR: Placeholders were not fully replaced in $ScriptLabel!" -ForegroundColor Red
        foreach ($ph in $remaining) {
            Write-Host "  - $ph" -ForegroundColor Red
        }
        exit 1
    }

    $tokens = $null
    $parseErrors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($OutputFile, [ref]$tokens, [ref]$parseErrors)
    if (@($parseErrors).Count -gt 0) {
        Write-Host "ERROR: Generated installer $ScriptLabel has invalid PowerShell syntax:" -ForegroundColor Red
        foreach ($parseError in $parseErrors) {
            Write-Host ("  {0}:{1}: {2}" -f $parseError.Extent.StartLineNumber, $parseError.Extent.StartColumnNumber, $parseError.Message) -ForegroundColor Red
        }
        exit 1
    }

    Write-Host "  ✓ All placeholders replaced in $ScriptLabel" -ForegroundColor Green
    Write-Host ""
}

# Step 2: Process setup-azdo.ps1
Write-Host "Step 2: Processing setup-azdo.ps1 ..." -ForegroundColor Yellow
Invoke-ProcessSetupScript `
    -SourceFile  (Join-Path $ScriptDir 'setup-azdo.ps1') `
    -OutputFile  (Join-Path $OutputDir 'setup-azdo.ps1') `
    -ScriptLabel 'setup-azdo.ps1' `
    -PlaceholdersToVerify @($Alm4DataverseRefPlaceholder, $Alm4DataverseVersionPlaceholder, $RnwoodDataverseVersionPlaceholder, $UpstreamRepoPlaceholder, $SetupCommonLibPlaceholder, $SetupAzDoBootstrapLibPlaceholder, $SetupAzDoLibPlaceholder) `
    -ProviderLibraryPlaceholder $SetupAzDoLibPlaceholder `
    -ProviderLibraryContent $azdoLibraryContent `
    -BootstrapLibraryPlaceholder $SetupAzDoBootstrapLibPlaceholder `
    -BootstrapLibraryContent $azdoBootstrapLibraryContent

# Step 3: Process setup-github.ps1
Write-Host "Step 3: Processing setup-github.ps1 ..." -ForegroundColor Yellow
Invoke-ProcessSetupScript `
    -SourceFile  (Join-Path $ScriptDir 'setup-github.ps1') `
    -OutputFile  (Join-Path $OutputDir 'setup-github.ps1') `
    -ScriptLabel 'setup-github.ps1' `
    -PlaceholdersToVerify @($Alm4DataverseRefPlaceholder, $Alm4DataverseVersionPlaceholder, $RnwoodDataverseVersionPlaceholder, $SetupCommonLibPlaceholder, $SetupGitHubBootstrapLibPlaceholder, $SetupGitHubLibPlaceholder) `
    -ProviderLibraryPlaceholder $SetupGitHubLibPlaceholder `
    -ProviderLibraryContent $githubLibraryContent `
    -BootstrapLibraryPlaceholder $SetupGitHubBootstrapLibPlaceholder `
    -BootstrapLibraryContent $githubBootstrapLibraryContent

# Step 3b: Process setup-gitlab.ps1
Write-Host "Step 3b: Processing setup-gitlab.ps1 ..." -ForegroundColor Yellow
Invoke-ProcessSetupScript `
    -SourceFile  (Join-Path $ScriptDir 'setup-gitlab.ps1') `
    -OutputFile  (Join-Path $OutputDir 'setup-gitlab.ps1') `
    -ScriptLabel 'setup-gitlab.ps1' `
    -PlaceholdersToVerify @($Alm4DataverseRefPlaceholder, $Alm4DataverseVersionPlaceholder, $RnwoodDataverseVersionPlaceholder, $SetupCommonLibPlaceholder, $SetupGitLabBootstrapLibPlaceholder, $SetupGitLabLibPlaceholder) `
    -ProviderLibraryPlaceholder $SetupGitLabLibPlaceholder `
    -ProviderLibraryContent $gitlabLibraryContent `
    -BootstrapLibraryPlaceholder $SetupGitLabBootstrapLibPlaceholder `
    -BootstrapLibraryContent $gitlabBootstrapLibraryContent

# Step 4: Package the alm4d CLI with the shared setup and runtime sources it loads.
Write-Host "Step 4: Packaging alm4d CLI ..." -ForegroundColor Yellow
$cliPackagePath = Join-Path $OutputDir 'alm4d-cli.zip'
$cliStagingPath = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-cli-" + [guid]::NewGuid().ToString('n'))
try {
    $null = New-Item -ItemType Directory -Path $cliStagingPath -Force
    foreach ($relativeDirectory in @('cli', 'setup', 'pipelines/scripts', 'copy-to-your-repo')) {
        $sourceDirectory = Join-Path $ScriptDir $relativeDirectory
        if (-not (Test-Path -LiteralPath $sourceDirectory -PathType Container)) {
            throw "CLI package source directory not found: $sourceDirectory"
        }
        $destinationDirectory = Join-Path $cliStagingPath $relativeDirectory
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $destinationDirectory) -Force
        Copy-Item -LiteralPath $sourceDirectory -Destination $destinationDirectory -Recurse -Force
    }
    Copy-Item -LiteralPath (Join-Path $ScriptDir 'alm-config-defaults.psd1') -Destination (Join-Path $cliStagingPath 'alm-config-defaults.psd1') -Force
    foreach ($generatedSetupName in @('setup-github.ps1', 'setup-azdo.ps1', 'setup-gitlab.ps1')) {
        $generatedSetupPath = Join-Path $OutputDir $generatedSetupName
        if (-not (Test-Path -LiteralPath $generatedSetupPath -PathType Leaf)) {
            throw "Generated setup script not found for CLI packaging: $generatedSetupPath"
        }
        Copy-Item -LiteralPath $generatedSetupPath -Destination (Join-Path $cliStagingPath $generatedSetupName) -Force
    }
    if (Test-Path -LiteralPath $cliPackagePath) { Remove-Item -LiteralPath $cliPackagePath -Force }
    Compress-Archive -Path (Join-Path $cliStagingPath '*') -DestinationPath $cliPackagePath -CompressionLevel Optimal
    Write-Host "  Packaged $cliPackagePath" -ForegroundColor Green
}
catch {
    Write-Host "ERROR: Could not package the alm4d CLI: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    if (Test-Path -LiteralPath $cliStagingPath) { Remove-Item -LiteralPath $cliStagingPath -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host ""

# Step 5: Generate checksums for every published release asset.
Write-Host "Step 5: Generating SHA256SUMS ..." -ForegroundColor Yellow
$checksumPath = Join-Path $OutputDir 'SHA256SUMS'
$checksumLines = [System.Collections.Generic.List[string]]::new()
try {
    foreach ($assetName in @('setup-azdo.ps1', 'setup-github.ps1', 'setup-gitlab.ps1', 'alm4d-cli.zip')) {
        $assetPath = Join-Path $OutputDir $assetName
        if (-not (Test-Path -LiteralPath $assetPath -PathType Leaf)) {
            throw "Release asset not found for checksum generation: $assetPath"
        }
        $assetHash = (Get-FileHash -LiteralPath $assetPath -Algorithm SHA256).Hash.ToLowerInvariant()
        # Standard sha256sum text format: lowercase digest, two spaces, then the asset name.
        $checksumLines.Add("$assetHash  $assetName")
    }
    $checksumContent = ($checksumLines -join "`n") + "`n"
    [System.IO.File]::WriteAllText($checksumPath, $checksumContent, [System.Text.UTF8Encoding]::new($false))
    Write-Host "  Wrote $checksumPath" -ForegroundColor Green
}
catch {
    Write-Host "ERROR: Could not generate SHA256SUMS: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
Write-Host ""

# Step 6: Display summary
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "✓ Release preparation complete" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Output files:"
Write-Host "  $(Join-Path $OutputDir 'setup-azdo.ps1')"
Write-Host "  $(Join-Path $OutputDir 'setup-github.ps1')"
Write-Host "  $(Join-Path $OutputDir 'setup-gitlab.ps1')"
Write-Host "  $cliPackagePath"
Write-Host "  $checksumPath"
Write-Host ""
Write-Host "Next steps:"
Write-Host "  1. Review the processed files"
Write-Host "  2. Upload to GitHub release as assets, including SHA256SUMS"
Write-Host ""
