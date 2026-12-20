<#
.SYNOPSIS
    Deploys an optional Release baseline, then candidate artifacts to validation.
.DESCRIPTION
    Reads the selected branch's buildValidation.baselineRelease from the candidate's
    alm-config.psd1, falling back to the legacy global selector. Blank config or a
    missing @environment pointer deploys only the candidate. Other resolution/
    download failures throw, not silently skip. Baselines use Release artifacts.zip,
    not expiring Actions artifacts, and invoke their own bundled deploy.ps1 before
    invoking the candidate's copy.
.PARAMETER ArtifactsPath
    Candidate artifact root containing alm/pipelines/scripts/deploy.ps1.
.PARAMETER EnvironmentName
    Diagnostic label; the caller must already establish the Dataverse connection.
.PARAMETER BranchName
    Source branch whose BUILD validation baseline should be resolved.
.PARAMETER InstallDependenciesScript
    Current shared dependency installer used to switch infrastructure CLI locks
    between baseline and candidate artifacts. Defaults to the pipeline script
    shipped beside this action.
.NOTES
    Requires installed dependencies; baseline lookup also needs GITHUB_TOKEN,
    GITHUB_REPOSITORY, gh and writable RUNNER_TEMP. Temporary downloads/extractions
    are removed in finally. Dataverse deployment effects are not rolled back.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ArtifactsPath,
    [Parameter(Mandatory)][string]$EnvironmentName,
    [Parameter()][AllowEmptyString()][string]$BranchName = '',
    [Parameter()][string]$InstallDependenciesScript = ''
)

if ([string]::IsNullOrWhiteSpace($InstallDependenciesScript)) {
    $InstallDependenciesScript = Join-Path $PSScriptRoot '../../../pipelines/scripts/installdependencies.ps1'
}

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../../pipelines/scripts/ci-output.ps1')
. (Join-Path $PSScriptRoot '../../../pipelines/scripts/rest.ps1')
if (-not (Get-Command Get-AlmBuildValidationConfiguration -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot '../../../pipelines/scripts/common.ps1')
}

function Get-GitHubApiHeader {
    return @{
        Authorization = "Bearer $env:GITHUB_TOKEN"
        Accept = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
    }
}

function Invoke-GitHubApi {
    # Repository-relative GET; only an opted-in 404 becomes null. Other errors
    # must not be mistaken for an absent baseline on first deployment.
    param(
        [Parameter(Mandatory)][string]$RelativePath,
        [switch]$AllowNotFound
    )

    $uri = "https://api.github.com/repos/$($env:GITHUB_REPOSITORY)/$RelativePath"
    try {
        return Invoke-AlmRestMethod -Method Get -Uri $uri -Headers (Get-GitHubApiHeader) -TimeoutSec 30
    }
    catch {
        $statusCode = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
        if ($AllowNotFound -and $statusCode -eq 404) {
            return $null
        }
        throw
    }
}

function Get-ReleaseInformation {
    # Require the BUILD producer's marker, name, source SHA and linked run ID.
    # Return BuildName/SourceCommit/RunId/TagName; branch presence is checked but
    # branch is not returned or used to restrict an explicitly selected baseline.
    param([Parameter(Mandatory)][object]$Release)

    $body = [string]$Release.body
    $branch = [regex]::Match($body, '(?im)<!--\s*alm4dataverse-build-branch:(?<value>[^\s]+)\s*-->')
    $build = [regex]::Match($body, '(?im)^Build:\s*(?<value>[^\r\n]+)\s*$')
    $commit = [regex]::Match($body, '(?im)^Source commit:\s*(?<value>[0-9a-f]{40})\s*$')
    $run = [regex]::Match($body, '(?im)^BUILD run:\s*\[(?<value>\d+)\]\s*\(')
    if (-not $branch.Success -or -not $build.Success -or -not $commit.Success -or -not $run.Success) {
        throw "Release '$($Release.tag_name)' does not contain complete ALM4Dataverse build metadata."
    }

    return [pscustomobject]@{
        BuildName = $build.Groups['value'].Value.Trim()
        SourceCommit = $commit.Groups['value'].Value
        RunId = $run.Groups['value'].Value
        TagName = [string]$Release.tag_name
    }
}

function Get-ReleaseByTag {
    # Explicit tag lookup may return null; selection policy is enforced by callers.
    param([Parameter(Mandatory)][string]$TagName)

    $encodedTag = [System.Uri]::EscapeDataString($TagName)
    return Invoke-GitHubApi -RelativePath "releases/tags/$encodedTag" -AllowNotFound
}

function Resolve-CommitFromTagReference {
    # Peel annotated pointers recursively and require a full commit SHA for legacy
    # release lookup; blobs/trees and incomplete objects are not deployment identities.
    param([Parameter(Mandatory)][object]$Reference)

    $tagObject = $Reference.object
    while ([string]$tagObject.type -eq 'tag') {
        $annotatedTag = Invoke-GitHubApi -RelativePath "git/tags/$([System.Uri]::EscapeDataString([string]$tagObject.sha))"
        $tagObject = $annotatedTag.object
    }
    if ([string]$tagObject.type -ne 'commit' -or [string]$tagObject.sha -notmatch '^[0-9a-fA-F]{40}$') {
        throw 'The deployment pointer does not resolve to a source commit.'
    }
    return [string]$tagObject.sha
}

function Test-GitHubReleasePrerelease {
    # Missing prerelease means false for both REST objects and dictionary inputs.
    param([Parameter(Mandatory)][object]$Release)

    if ($Release -is [System.Collections.IDictionary]) {
        return $Release.Contains('prerelease') -and [bool]$Release['prerelease']
    }
    $property = $Release.PSObject.Properties['prerelease']
    return $null -ne $property -and [bool]$property.Value
}

function Find-UniqueReleaseForCommit {
    # Legacy commit pointers cannot distinguish repeated builds of one commit.
    # Search at most 100 pages of ALM prereleases, return null for none and throw
    # for multiple matches rather than guessing which package was deployed.
    param([Parameter(Mandatory)][string]$CommitSha)

    $matchingReleases = @()
    for ($page = 1; $page -le 100; $page++) {
        $releases = @(Invoke-GitHubApi -RelativePath "releases?per_page=100&page=$page")
        if ($releases.Count -eq 0) {
            break
        }
        foreach ($release in $releases) {
            if (-not (Test-GitHubReleasePrerelease -Release $release)) {
                continue
            }
            try {
                $metadata = Get-ReleaseInformation -Release $release
            }
            catch {
                continue
            }
            if ($metadata.SourceCommit -ine $CommitSha) {
                continue
            }
            $matchingReleases += [pscustomobject]@{
                RunId = $metadata.RunId
                TagName = $metadata.TagName
                Release = $release
            }
        }
    }
    if ($matchingReleases.Count -gt 1) {
        throw "Multiple successful BUILD releases match legacy deployment pointer commit '$CommitSha'. Configure a fixed BUILD run ID instead of @environment-name."
    }
    if ($matchingReleases.Count -eq 1) {
        return $matchingReleases[0]
    }
    return $null
}

function Find-ReleaseForRunId {
    # Run IDs resolve only to one ALM prerelease within 100 pages. Missing or
    # duplicate matches throw: baseline deployment requires a retained Release asset.
    param([Parameter(Mandatory)][string]$RunId)

    $matchingReleases = @()
    for ($page = 1; $page -le 100; $page++) {
        $releases = @(Invoke-GitHubApi -RelativePath "releases?per_page=100&page=$page")
        if ($releases.Count -eq 0) {
            break
        }
        foreach ($release in $releases) {
            if (-not (Test-GitHubReleasePrerelease -Release $release)) {
                continue
            }
            try {
                $metadata = Get-ReleaseInformation -Release $release
            }
            catch {
                continue
            }
            if ($metadata.RunId -ceq $RunId) {
                $matchingReleases += [pscustomobject]@{
                    RunId = $metadata.RunId
                    TagName = $metadata.TagName
                    Release = $release
                }
            }
        }
    }
    if ($matchingReleases.Count -gt 1) {
        throw "Multiple GitHub Releases match BUILD run '$RunId'; select a Release tag directly."
    }
    if ($matchingReleases.Count -eq 0) {
        throw "No GitHub Release was found for BUILD run '$RunId'. Baseline packages must be downloaded from the BUILD Release asset."
    }
    return $matchingReleases[0]
}

function Resolve-Baseline {
    <#
    .SYNOPSIS
        Resolves a run ID, exact Release tag or @environment deployment pointer.
    .DESCRIPTION
        Returns a RunId/TagName-bearing object. Only an absent environment pointer
        returns null. Annotated pointer BUILD run metadata takes priority over
        legacy commit lookup; Release tag text in the message is not used to choose.
        Invalid selectors and missing/ambiguous Release identities throw.
    #>
    param([Parameter(Mandatory)][string]$Selector)

    if ($Selector -match '^\d+$') {
        return Find-ReleaseForRunId -RunId $Selector
    }

    if ($Selector.StartsWith('@')) {
        $environment = $Selector.Substring(1)
        if ([string]::IsNullOrWhiteSpace($environment) -or $environment -match '(^|/)\.\.?(/|$)') {
            throw "Invalid BUILD validation baseline environment selector '$Selector'."
        }
        $pointerTag = "deployed/$environment"
        $encodedPointerTag = ($pointerTag -split '/' | ForEach-Object { [System.Uri]::EscapeDataString($_) }) -join '/'
        $reference = Invoke-GitHubApi -RelativePath "git/ref/tags/$encodedPointerTag" -AllowNotFound
        if ($null -eq $reference) {
            return $null
        }

        if ([string]$reference.object.type -eq 'tag') {
            $annotatedTag = Invoke-GitHubApi -RelativePath "git/tags/$([System.Uri]::EscapeDataString([string]$reference.object.sha))"
            $tagMessage = [string]$annotatedTag.message
            $runMatch = [regex]::Match($tagMessage, '(?im)^BUILD run:\s*(?<id>\d+)\s*$')
            $releaseMatch = [regex]::Match($tagMessage, '(?im)^Release tag:\s*(?<tag>[^\r\n]+)\s*$')
            if ($runMatch.Success) {
                return Find-ReleaseForRunId -RunId $runMatch.Groups['id'].Value
            }
        }

        $commitSha = Resolve-CommitFromTagReference -Reference $reference
        $releaseMatch = Find-UniqueReleaseForCommit -CommitSha $commitSha
        if ($null -eq $releaseMatch) {
            throw "No successful BUILD release was found for the commit currently deployed to '$environment' ($commitSha)."
        }
        return $releaseMatch
    }

    $release = Get-ReleaseByTag -TagName $Selector
    if ($null -eq $release) {
        throw "GitHub Release tag '$Selector' was not found. Use a BUILD run ID, an existing BUILD Release tag, or @environment-name."
    }
    $metadata = Get-ReleaseInformation -Release $release
    return [pscustomobject]@{
        RunId = $metadata.RunId
        TagName = $metadata.TagName
    }
}

function Resolve-BaselineReleaseTag {
    # A normal baseline has one tag. For noisy/array output, split and deduplicate
    # candidates, then require exactly one whose metadata matches the BUILD run.
    param([Parameter(Mandatory)][object]$Baseline)

    $tagCandidates = @(
        foreach ($value in @($Baseline.TagName)) {
            foreach ($tag in ([string]$value -split '\s+')) {
                if (-not [string]::IsNullOrWhiteSpace($tag)) {
                    $tag
                }
            }
        }
    )
    $tagCandidates = @($tagCandidates | Select-Object -Unique)

    if ($tagCandidates.Count -eq 0) {
        throw "The BUILD baseline for run '$($Baseline.RunId)' has no Release tag."
    }
    if ($tagCandidates.Count -eq 1) {
        return [string]$tagCandidates[0]
    }
    if ([string]$Baseline.RunId -notmatch '^\d+$') {
        throw 'Multiple BUILD baseline Release tags were returned without a valid BUILD run ID; refusing to choose one.'
    }

    $matchingTags = @()
    foreach ($tagCandidate in $tagCandidates) {
        $release = Get-ReleaseByTag -TagName $tagCandidate
        if ($null -eq $release) {
            continue
        }
        try {
            $metadata = Get-ReleaseInformation -Release $release
        }
        catch {
            continue
        }
        if ($metadata.RunId -ceq [string]$Baseline.RunId) {
            $matchingTags += [string]$release.tag_name
        }
    }

    if ($matchingTags.Count -ne 1) {
        throw "Could not uniquely resolve a Release tag for BUILD run '$($Baseline.RunId)' from the returned baseline tags."
    }
    return $matchingTags[0]
}

function Expand-BaselineArchive {
    # Replaces DestinationPath completely, then requires the package's deployment
    # entry point. This is a structural check, not archive authenticity validation.
    param(
        [Parameter(Mandatory)][string]$ArchivePath,
        [Parameter(Mandatory)][string]$DestinationPath
    )

    if (Test-Path -LiteralPath $DestinationPath) {
        Remove-Item -LiteralPath $DestinationPath -Recurse -Force
    }
    New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null
    Expand-Archive -LiteralPath $ArchivePath -DestinationPath $DestinationPath -Force
    $deployScript = Join-Path $DestinationPath 'alm/pipelines/scripts/deploy.ps1'
    if (-not (Test-Path -LiteralPath $deployScript)) {
        throw "Downloaded baseline package does not contain '$deployScript'."
    }
}

function Test-BuildArtifactHasInfrastructureDependency {
    # Modules or Fabric workspaces need CLI lock switching before deployment. Read
    # bundled main and defaults tables so older packages without defaults still work.
    param([Parameter(Mandatory)][string]$BuildArtifactsPath)

    $tables = @()
    $configurationPath = Join-Path $BuildArtifactsPath 'alm-config.psd1'
    if (Test-Path -LiteralPath $configurationPath -PathType Leaf) {
        $tables += Import-PowerShellDataFile -LiteralPath $configurationPath
    }
    $defaultsPath = Join-Path $BuildArtifactsPath 'alm/alm-config-defaults.psd1'
    if (Test-Path -LiteralPath $defaultsPath -PathType Leaf) {
        $tables += Import-PowerShellDataFile -LiteralPath $defaultsPath
    }
    foreach ($table in $tables) {
        if ($null -eq $table -or $table -isnot [System.Collections.IDictionary]) { continue }
        if ($table.Contains('modules') -and $null -ne $table['modules'] -and @($table['modules']).Count -gt 0) {
            return $true
        }
        if ($table.Contains('fabric') -and $null -ne $table['fabric'] -and $table['fabric'] -is [System.Collections.IDictionary] -and
            $table['fabric'].Contains('workspaces') -and $null -ne $table['fabric']['workspaces'] -and
            @($table['fabric']['workspaces']).Count -gt 0) {
            return $true
        }
    }
    return $false
}

function Restore-BuildInfrastructureDependency {
    # Run the current shared installer from the selected artifact so its lock file
    # and configuration control infrastructure and Fabric CLI versions.
    param([Parameter(Mandatory)][string]$BuildArtifactsPath)

    Push-Location $BuildArtifactsPath
    try {
        & $InstallDependenciesScript -InfrastructureOnly
    }
    finally {
        Pop-Location
    }
}

function Save-BaselineReleaseAsset {
    <#
    .SYNOPSIS
        Downloads artifacts.zip from one Release and extracts a deployable baseline.
    .DESCRIPTION
        Requires a single nonblank tag and the named asset. Uses gh with GH_TOKEN
        set from GITHUB_TOKEN (not restored here), replaces DestinationPath through
        Expand-BaselineArchive and removes its private download directory in finally.
        Missing assets, failed downloads and invalid package structure throw.
    #>
    param(
        [Parameter(Mandatory)][string]$ReleaseTag,
        [Parameter(Mandatory)][string]$DestinationPath
    )

    if ([string]::IsNullOrWhiteSpace($ReleaseTag) -or $ReleaseTag -match '\s') {
        throw 'The resolved BUILD baseline Release tag must be a single non-empty line.'
    }

    $release = Get-ReleaseByTag -TagName $ReleaseTag
    if ($null -eq $release) {
        throw "GitHub Release '$ReleaseTag' was not found."
    }
    $asset = @($release.assets | Where-Object { [string]$_.name -eq 'artifacts.zip' } | Select-Object -First 1)
    if ($asset.Count -eq 0) {
        throw "GitHub Release '$ReleaseTag' does not contain the required 'artifacts.zip' baseline asset."
    }

    $downloadDirectory = Join-Path $env:RUNNER_TEMP "alm4dataverse-release-baseline-$([guid]::NewGuid().ToString('N'))"
    $archivePath = Join-Path $downloadDirectory 'artifacts.zip'
    try {
        New-Item -ItemType Directory -Path $downloadDirectory -Force | Out-Null
        $env:GH_TOKEN = $env:GITHUB_TOKEN
        & gh release download $ReleaseTag --repo $env:GITHUB_REPOSITORY --pattern 'artifacts.zip' --dir $downloadDirectory --clobber
        if ($LASTEXITCODE -ne 0) {
            throw "Could not download 'artifacts.zip' from GitHub Release '$ReleaseTag'."
        }

        if (-not (Test-Path -LiteralPath $archivePath)) {
            throw "GitHub Release '$ReleaseTag' did not download the expected 'artifacts.zip' asset."
        }
        Expand-BaselineArchive -ArchivePath $archivePath -DestinationPath $DestinationPath
    }
    finally {
        if (Test-Path -LiteralPath $downloadDirectory) {
            Remove-Item -LiteralPath $downloadDirectory -Recurse -Force
        }
    }
}

function Invoke-ArtifactDeployScript {
    # Older release artifacts bundle a deploy.ps1 without -Operation. Detect the
    # script's parameter block before adding operation context so baseline and older
    # deployments keep their original invocation contract. The timing scope keeps
    # candidate and baseline phase entries distinct in the shared BUILD breakdown.
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][string]$Operation,
        [Parameter()][AllowEmptyString()][string]$TimingScope = ''
    )

    $previousTimingScope = $env:ALM_TIMING_SCOPE
    if (-not [string]::IsNullOrWhiteSpace($TimingScope)) {
        $env:ALM_TIMING_SCOPE = $TimingScope
    }
    try {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$tokens, [ref]$parseErrors)
        $supportsOperation = @($parseErrors).Count -eq 0 -and $null -ne $ast.ParamBlock -and
            @($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -ieq 'Operation' }).Count -gt 0
        if (-not $supportsOperation) {
            Write-Warning "Artifact deploy script '$ScriptPath' does not support -Operation; running its original deployment contract. Rebuild the artifact with the current ALM4Dataverse version to enable operation context and assurance receipts."
            & $ScriptPath -ArtifactsPath $ArtifactsPath
            return
        }
        & $ScriptPath -ArtifactsPath $ArtifactsPath -Operation $Operation
    }
    finally {
        $env:ALM_TIMING_SCOPE = $previousTimingScope
    }
}

$configPath = Join-Path $ArtifactsPath 'alm-config.psd1'
$configuration = if (Test-Path -LiteralPath $configPath) {
    Import-PowerShellDataFile -LiteralPath $configPath
}
else {
    @{}
}
$effectiveBranchName = $BranchName
if ([string]::IsNullOrWhiteSpace($effectiveBranchName)) {
    $effectiveBranchName = [string]$env:BUILD_BRANCH
}
$buildValidationConfiguration = Get-AlmBuildValidationConfiguration -Config $configuration -BranchName $effectiveBranchName
$baselineSelector = [string]$buildValidationConfiguration.BaselineRelease

$timingPath = Get-AlmCiTimingPath
$candidateScope = 'Build validation (candidate)'
if ([string]::IsNullOrWhiteSpace($baselineSelector)) {
    Write-Host 'No BUILD validation baseline is configured; deploying only the candidate artifacts.'
    Invoke-ArtifactDeployScript -ScriptPath (Join-Path $ArtifactsPath 'alm/pipelines/scripts/deploy.ps1') -ArtifactsPath $ArtifactsPath -Operation BUILD_VALIDATION -TimingScope $candidateScope
    return
}

if ([string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN) -or [string]::IsNullOrWhiteSpace($env:GITHUB_REPOSITORY)) {
    throw 'GITHUB_TOKEN and GITHUB_REPOSITORY are required to resolve the BUILD validation baseline.'
}

$baseline = Resolve-Baseline -Selector $baselineSelector
if ($null -eq $baseline) {
    Write-AlmCiWarning "No successful deployment pointer exists for '$($baselineSelector.Substring(1))'; skipping the baseline and validating the candidate only."
    Invoke-ArtifactDeployScript -ScriptPath (Join-Path $ArtifactsPath 'alm/pipelines/scripts/deploy.ps1') -ArtifactsPath $ArtifactsPath -Operation BUILD_VALIDATION -TimingScope $candidateScope
    return
}

$candidateHasInfrastructure = Test-BuildArtifactHasInfrastructureDependency -BuildArtifactsPath $ArtifactsPath
$baselineArtifactsPath = Join-Path $env:RUNNER_TEMP "alm4dataverse-baseline-$([guid]::NewGuid().ToString('N'))"
# Use each package's bundled deployment implementation, but the caller's current
# connection/dependencies. A baseline failure must stop before candidate deployment.
try {
    $baselineReleaseTag = Resolve-BaselineReleaseTag -Baseline $baseline
    $baselineTiming = Start-AlmCiTimingPhase -Name 'Baseline deployment preparation' -Category 'Validation' -Detail "Release: $baselineReleaseTag" -Path $timingPath -Scope 'Build validation (baseline)'
    try {
        Save-BaselineReleaseAsset -ReleaseTag $baselineReleaseTag -DestinationPath $baselineArtifactsPath
        $baselineHasInfrastructure = Test-BuildArtifactHasInfrastructureDependency -BuildArtifactsPath $baselineArtifactsPath
        if ($baselineHasInfrastructure) {
            Restore-BuildInfrastructureDependency -BuildArtifactsPath $baselineArtifactsPath
        }
    }
    finally {
        $baselinePreparationSucceeded = $?
        Stop-AlmCiTimingPhase -Timer $baselineTiming -Status $(if ($baselinePreparationSucceeded) { 'Succeeded' } else { 'Failed' })
    }

    $baselineDeployTiming = Start-AlmCiTimingPhase -Name 'Baseline deployment' -Category 'Validation' -Detail "Release: $baselineReleaseTag" -Path $timingPath -Scope 'Build validation (baseline)'
    try {
        Write-Host "Deploying GitHub Release '$baselineReleaseTag' (BUILD run $($baseline.RunId)) to validation environment '$EnvironmentName'."
        Invoke-ArtifactDeployScript -ScriptPath (Join-Path $baselineArtifactsPath 'alm/pipelines/scripts/deploy.ps1') -ArtifactsPath $baselineArtifactsPath -Operation BUILD_VALIDATION -TimingScope 'Build validation (baseline)'
    }
    finally {
        $baselineDeploySucceeded = $?
        Stop-AlmCiTimingPhase -Timer $baselineDeployTiming -Status $(if ($baselineDeploySucceeded) { 'Succeeded' } else { 'Failed' })
    }

    if ($baselineHasInfrastructure -and $candidateHasInfrastructure) {
        # Restore the candidate's CLI lock after deploying the baseline.
        Restore-BuildInfrastructureDependency -BuildArtifactsPath $ArtifactsPath
    }
    Write-Host "Deploying candidate BUILD artifacts to validation environment '$EnvironmentName'."
    Invoke-ArtifactDeployScript -ScriptPath (Join-Path $ArtifactsPath 'alm/pipelines/scripts/deploy.ps1') -ArtifactsPath $ArtifactsPath -Operation BUILD_VALIDATION -TimingScope $candidateScope
}
finally {
    if (Test-Path -LiteralPath $baselineArtifactsPath) {
        Remove-Item -LiteralPath $baselineArtifactsPath -Recurse -Force
    }
}
