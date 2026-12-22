<#
.SYNOPSIS
    Resolves an Azure DevOps validation baseline to BuildValidationBaselineBuildId.
.DESCRIPTION
    Reads the selected branch's buildValidation.baselineRelease from ConfigPath,
    falling back to the legacy global selector: a numeric run ID, exact build number
    or @environment pointer. Requires REST access to the specified collection/project/
    BUILD definition and Git origin access for pointers. Emits an Azure task variable,
    not a pipeline result object. Blank selectors and absent remote pointers clear the
    variable for candidate-only validation; lookup failures, invalid selectors and
    unsuccessful/wrong-definition builds throw.
.PARAMETER SourceDirectory
    Git working tree used to fetch deployment pointer tags (local tags may be replaced).
.PARAMETER BranchName
    Source branch whose BUILD validation baseline should be resolved.
.PARAMETER AccessToken
    Bearer token for Azure DevOps REST requests; never written to diagnostics here.
.EXAMPLE
    .\resolvebuildvalidationbaseline.ps1 -ConfigPath .\alm-config.psd1 -SourceDirectory . -CollectionUri $env:SYSTEM_COLLECTIONURI -Project $env:SYSTEM_TEAMPROJECT -DefinitionId 7 -AccessToken $env:SYSTEM_ACCESSTOKEN
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'CollectionUri', Justification = 'Used by nested Azure DevOps REST helpers.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Project', Justification = 'Used by nested Azure DevOps REST helpers.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DefinitionId', Justification = 'Used by nested build-selection helpers.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Used by nested Azure DevOps REST helpers.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ConfigPath,
    [Parameter(Mandatory)][string]$SourceDirectory,
    [Parameter(Mandatory)][string]$CollectionUri,
    [Parameter(Mandatory)][string]$Project,
    [Parameter(Mandatory)][string]$DefinitionId,
    [Parameter(Mandatory)][string]$AccessToken,
    [Parameter()][AllowEmptyString()][string]$BranchName = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

function Get-AzureBuild {
    # Uses the enclosing script's project/token; REST failures propagate unchanged.
    param([Parameter(Mandatory)][string]$BuildId)

    $projectSegment = [System.Uri]::EscapeDataString($Project)
    $uri = "$($CollectionUri.TrimEnd('/'))/$projectSegment/_apis/build/builds/${BuildId}?api-version=7.1"
    return Invoke-AlmRestMethod -Method Get -Uri $uri -Headers @{ Authorization = "Bearer $AccessToken" } -TimeoutSec 30
}

function Assert-SuccessfulBuild {
    # Return the server's numeric ID only after verifying definition and completed
    # success; fixed selectors and pointer-derived IDs pass through the same gate.
    param([Parameter(Mandatory)][string]$BuildId)

    if ($BuildId -notmatch '^\d+$') {
        throw "BUILD validation baseline resolved to invalid Azure DevOps build ID '$BuildId'."
    }

    $build = Get-AzureBuild -BuildId $BuildId
    if ([string]$build.definition.id -ne $DefinitionId) {
        throw "Baseline build '$BuildId' belongs to pipeline definition '$($build.definition.id)', not BUILD definition '$DefinitionId'."
    }
    if ([string]$build.status -ne 'completed' -or [string]$build.result -ne 'succeeded') {
        throw "Baseline build '$BuildId' is not a successfully completed BUILD run."
    }

    return [string]$build.id
}

function Resolve-FixedBuildIdentifier {
    # Numeric input always means run ID, never build number. Named lookup is exact
    # and case-sensitive within the first 100 successful matches, and must be unique.
    param([Parameter(Mandatory)][string]$Identifier)

    if ($Identifier -match '^\d+$') {
        return Assert-SuccessfulBuild -BuildId $Identifier
    }

    $projectSegment = [System.Uri]::EscapeDataString($Project)
    $buildNumber = [System.Uri]::EscapeDataString($Identifier)
    $uri = "$($CollectionUri.TrimEnd('/'))/$projectSegment/_apis/build/builds?definitions=$DefinitionId&buildNumber=$buildNumber&statusFilter=completed&resultFilter=succeeded&queryOrder=finishTimeDescending&%24top=100&api-version=7.1"
    $response = Invoke-AlmRestMethod -Method Get -Uri $uri -Headers @{ Authorization = "Bearer $AccessToken" } -TimeoutSec 30
    $matchingBuilds = @($response.value | Where-Object {
        [string]$_.definition.id -eq $DefinitionId -and
        [string]$_.status -eq 'completed' -and
        [string]$_.result -eq 'succeeded' -and
        [string]$_.buildNumber -ceq $Identifier
    })
    if ($matchingBuilds.Count -eq 0) {
        throw "No successful BUILD run with build number '$Identifier' was found in this Azure DevOps project."
    }
    if ($matchingBuilds.Count -gt 1) {
        throw "More than one successful BUILD run has build number '$Identifier'; use its numeric run ID instead."
    }
    return [string]$matchingBuilds[0].id
}

function Find-SuccessfulBuildForCommit {
    # Legacy pointers lack run identity. Inspect every match on every page and
    # reject multiple matches rather than silently choosing one run for the
    # deployed commit, including two matches returned by the same page.
    param([Parameter(Mandatory)][string]$CommitSha)

    $projectSegment = [System.Uri]::EscapeDataString($Project)
    $baseUri = "$($CollectionUri.TrimEnd('/'))/$projectSegment/_apis/build/builds"
    $continuationToken = ''
    $matchingBuildIds = @()
    do {
        $uri = "$baseUri`?definitions=$DefinitionId&statusFilter=completed&resultFilter=succeeded&queryOrder=finishTimeDescending&%24top=100&api-version=7.1"
        if (-not [string]::IsNullOrWhiteSpace($continuationToken)) {
            $uri += "&continuationToken=$([System.Uri]::EscapeDataString($continuationToken))"
        }

        $response = Invoke-WebRequest -Method Get -Uri $uri -Headers @{ Authorization = "Bearer $AccessToken" } -SkipHttpErrorCheck -TimeoutSec 30
        if ([int]$response.StatusCode -lt 200 -or [int]$response.StatusCode -ge 300) {
            throw "Azure DevOps build query failed with HTTP $($response.StatusCode): $($response.Content)"
        }
        $payload = $response.Content | ConvertFrom-Json
        $builds = @($payload.value)
        # Collect every match on the page: a page can legitimately contain two
        # successful runs for the same commit, and silently keeping one would
        # deploy a different package than the pointer names.
        $pageMatches = @($builds | Where-Object {
            [string]$_.definition.id -eq $DefinitionId -and
            [string]$_.status -eq 'completed' -and
            [string]$_.result -eq 'succeeded' -and
            [string]$_.sourceVersion -ieq $CommitSha
        })
        foreach ($pageMatch in $pageMatches) {
            $matchingBuildIds += [string]$pageMatch.id
        }

        $continuationToken = [string]$response.Headers['x-ms-continuationtoken']
    } while (-not [string]::IsNullOrWhiteSpace($continuationToken))

    if ($matchingBuildIds.Count -gt 1) {
        throw "Multiple successful BUILD runs match legacy deployment pointer commit '$CommitSha'. Configure a fixed BUILD run ID or build number instead of @environment-name."
    }
    if ($matchingBuildIds.Count -eq 0) {
        throw "No successful BUILD run was found for source commit '$CommitSha'."
    }
    return $matchingBuildIds[0]
}

if (-not (Test-Path -LiteralPath $ConfigPath)) {
    throw "BUILD validation configuration was not found: $ConfigPath"
}

$config = Import-PowerShellDataFile -LiteralPath $ConfigPath
$effectiveBranchName = $BranchName
if ([string]::IsNullOrWhiteSpace($effectiveBranchName)) {
    $effectiveBranchName = [string]$env:BUILD_BRANCH
}
$buildValidationConfiguration = Get-AlmBuildValidationConfiguration -Config $config -BranchName $effectiveBranchName
$selector = [string]$buildValidationConfiguration.BaselineRelease

if ([string]::IsNullOrWhiteSpace($selector)) {
    Write-Host 'No BUILD validation baseline is configured.'
    Write-Host '##vso[task.setvariable variable=BuildValidationBaselineBuildId]'
    return
}

$baselineBuildId = ''
if ($selector -notmatch '^@') {
    $baselineBuildId = Resolve-FixedBuildIdentifier -Identifier $selector
}
elseif ($selector -match '^@(?<environment>[A-Za-z0-9._/-]+)$' -and $Matches.environment -notmatch '(^|/)\.\.?(/|$)') {
    $environmentName = $Matches.environment
    $pointerTag = "deployed/$environmentName"
    $tagRef = "refs/tags/$pointerTag"
    $fetchRefspec = "+$tagRef`:$tagRef"
    Push-Location $SourceDirectory
    try {
        $pointerLookupOutput = @(& git ls-remote --exit-code origin $tagRef 2>&1)
        $pointerLookupExitCode = $LASTEXITCODE
        if ($pointerLookupExitCode -eq 2) {
            # ls-remote --exit-code uses 2 for no matching ref. Only this case is
            # an expected first deployment; transport/authentication errors must fail.
            Write-AlmCiWarning "No successful deployment pointer exists for '$environmentName'; skipping the baseline and validating the candidate only."
            Write-Host '##vso[task.setvariable variable=BuildValidationBaselineBuildId]'
            $global:LASTEXITCODE = 0
            return
        }
        if ($pointerLookupExitCode -ne 0) {
            throw "Could not check deployment pointer '$pointerTag': $($pointerLookupOutput -join ' ')"
        }

        & git fetch --force origin $fetchRefspec 2>&1 | Write-Host
        if ($LASTEXITCODE -ne 0) {
            throw "Could not fetch deployment pointer '$pointerTag'. Ensure '$environmentName' has a successful deployment."
        }

        $tagTypeLines = @(& git cat-file -t $tagRef 2>$null)
        $tagTypeExitCode = $LASTEXITCODE
        if ($tagTypeExitCode -ne 0) {
            throw "Deployment pointer '$pointerTag' could not be read (git cat-file exited with code $tagTypeExitCode)."
        }
        $tagType = ($tagTypeLines -join "`n").Trim()

        if ($tagType -eq 'tag') {
            # Annotated pointer metadata preserves the deployed BUILD identity even
            # when several successful runs have the same source commit.
            $tagContents = @(& git cat-file -p $tagRef)
            if ($LASTEXITCODE -ne 0) {
                throw "Annotated deployment pointer '$pointerTag' could not be read."
            }
            $tagContentsText = $tagContents -join "`n"
            $runIdMatch = [regex]::Match([string]$tagContentsText, '(?im)^(?:BUILD run|Build ID):\s*(?<id>\d+)\s*$')
            if ($runIdMatch.Success) {
                $baselineBuildId = Assert-SuccessfulBuild -BuildId $runIdMatch.Groups['id'].Value
            }
        }

        if ([string]::IsNullOrWhiteSpace($baselineBuildId)) {
            $commitShaLines = @(& git rev-list -n 1 $tagRef 2>$null)
            $commitShaExitCode = $LASTEXITCODE
            if ($commitShaExitCode -ne 0) {
                throw "Deployment pointer '$pointerTag' does not resolve to a source commit (git rev-list exited with code $commitShaExitCode)."
            }
            $commitSha = ($commitShaLines -join "`n").Trim()
            if ($commitSha -notmatch '^[0-9a-fA-F]{40}$') {
                throw "Deployment pointer '$pointerTag' does not resolve to a source commit."
            }
            Write-Host "The '$pointerTag' pointer predates build-ID metadata; resolving a successful BUILD run for commit $commitSha."
            $baselineBuildId = Find-SuccessfulBuildForCommit -CommitSha $commitSha
        }
    }
    finally {
        Pop-Location
    }
}
else {
    throw "Unsupported BUILD validation baseline '$selector'. Use an Azure DevOps BUILD run ID or @environment-name."
}

$baselineBuildId = Assert-SuccessfulBuild -BuildId $baselineBuildId
Write-Host "Resolved BUILD validation baseline to Azure DevOps run $baselineBuildId."
Write-Host "##vso[task.setvariable variable=BuildValidationBaselineBuildId]$baselineBuildId"
