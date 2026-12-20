<#
.SYNOPSIS
    Downloads the latest successful BUILD and the target's deployed BUILD artifacts.
.DESCRIPTION
    Uses read-only GitHub APIs and the gh CLI. A missing deployment pointer is
    reported as an empty baseline; a present pointer whose artifacts and release
    asset are unavailable fails explicitly. No repository refs or Dataverse
    resources are changed.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$EnvironmentName,
    [Parameter(Mandatory)][string]$BranchName,
    [Parameter(Mandatory)][string]$OutputRoot
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot '../../../pipelines/scripts/ci-output.ps1')
. (Join-Path $PSScriptRoot '../../../pipelines/scripts/rest.ps1')

function Invoke-GitHubGet {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [switch]$AllowNotFound)

    $uri = "https://api.github.com/repos/$($env:GITHUB_REPOSITORY)/$Path"
    try {
        return Invoke-AlmRestMethod -Method Get -Uri $uri -Headers @{
            Authorization = "Bearer $env:GH_TOKEN"
            Accept = 'application/vnd.github+json'
            'X-GitHub-Api-Version' = '2022-11-28'
        } -TimeoutSec 30
    }
    catch {
        $statusCode = $null
        if ($_.Exception.Response) {
            $statusCode = [int]$_.Exception.Response.StatusCode
        }
        if ($AllowNotFound -and $statusCode -eq 404) {
            return $null
        }
        throw
    }
}

function Invoke-GhCommand {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][string[]]$Arguments)

    $output = @(& gh @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "GitHub CLI command failed: gh $($Arguments -join ' ')`n$($output -join [Environment]::NewLine)"
    }
    return $output
}

function Test-BuildRun {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Run)

    return (
        [string]$Run.status -eq 'completed' -and
        [string]$Run.conclusion -eq 'success' -and
        [string]$Run.path -match '(?i)(^|/)\.github/workflows/build\.ya?ml(?:@.+)?$'
    )
}

function Get-BuildReleaseIdentity {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Release)

    $body = [string]$Release.body
    $branch = [regex]::Match($body, '(?im)<!--\s*alm4dataverse-build-branch:(?<value>[^\s]+)\s*-->')
    $build = [regex]::Match($body, '(?im)^Build:\s*(?<value>[^\r\n]+)\s*$')
    $commit = [regex]::Match($body, '(?im)^Source commit:\s*(?<value>[0-9a-f]{40})\s*$')
    $run = [regex]::Match($body, '(?im)^BUILD run:\s*\[(?<value>\d+)\]\s*\(')
    if (-not $branch.Success -or -not $build.Success -or -not $commit.Success -or -not $run.Success) {
        return $null
    }

    return [pscustomobject]@{
        Branch = [System.Uri]::UnescapeDataString($branch.Groups['value'].Value).Trim()
        RunId = $run.Groups['value'].Value
    }
}

function Find-LatestBuildReleaseForBranch {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$BranchName)

    $latestMatch = $null
    for ($page = 1; $page -le 100; $page++) {
        $releases = @(Invoke-GitHubGet -Path "releases?per_page=100&page=$page")
        if ($releases.Count -eq 0) { break }
        foreach ($release in $releases) {
            if (-not [bool]$release.prerelease) { continue }
            $metadata = Get-BuildReleaseIdentity -Release $release
            if ($null -eq $metadata -or $metadata.Branch -cne $BranchName) { continue }

            $buildRunId = [long]$metadata.RunId
            if ($null -ne $latestMatch -and $buildRunId -le $latestMatch.BuildRunId) {
                continue
            }
            $buildRun = Invoke-GitHubGet -Path "actions/runs/$buildRunId" -AllowNotFound
            if ($null -eq $buildRun -or -not (Test-BuildRun -Run $buildRun)) { continue }
            if ($null -eq $latestMatch -or $buildRunId -gt $latestMatch.BuildRunId) {
                $latestMatch = [pscustomobject]@{
                    Release = $release
                    Metadata = $metadata
                    BuildRunId = $buildRunId
                    BuildRun = $buildRun
                }
            }
        }
    }

    return $latestMatch
}

function Get-BuildRun {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RunId,
        [Parameter()][switch]$AllowNotFound
    )

    $run = Invoke-GitHubGet -Path "actions/runs/$RunId" -AllowNotFound:$AllowNotFound
    if ($null -eq $run) {
        return $null
    }
    if (-not (Test-BuildRun -Run $run)) {
        throw "GitHub run '$RunId' is not a successful BUILD workflow run."
    }
    return $run
}

function Expand-BuildArtifact {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][string]$Destination,
        [Parameter()][AllowEmptyString()][string]$ReleaseTag = ''
    )

    $null = New-Item -ItemType Directory -Path $Destination -Force
    try {
        $null = Invoke-GhCommand -Arguments @(
            'run', 'download', $RunId,
            '--repo', $env:GITHUB_REPOSITORY,
            '--name', 'artifacts',
            '--dir', $Destination
        )
        if (Test-Path -LiteralPath (Join-Path $Destination 'alm-config.psd1') -PathType Leaf) {
            return 'ActionsArtifact'
        }
    }
    catch {
        Write-AlmCiWarning "BUILD run '$RunId' artifact download failed; checking its retained Release asset."
    }

    if (-not [string]::IsNullOrWhiteSpace($ReleaseTag)) {
        Get-ChildItem -LiteralPath $Destination -Force | Remove-Item -Recurse -Force
        try {
            $null = Invoke-GhCommand -Arguments @(
                'release', 'download', $ReleaseTag,
                '--repo', $env:GITHUB_REPOSITORY,
                '--pattern', 'artifacts.zip',
                '--dir', $Destination
            )
            $archivePath = Join-Path $Destination 'artifacts.zip'
            if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) {
                throw "Release '$ReleaseTag' did not provide artifacts.zip."
            }
            Expand-Archive -LiteralPath $archivePath -DestinationPath $Destination -Force
            Remove-Item -LiteralPath $archivePath -Force
            if (Test-Path -LiteralPath (Join-Path $Destination 'alm-config.psd1') -PathType Leaf) {
                return 'ReleaseAsset'
            }
        }
        catch {
            throw "Could not download BUILD run '$RunId' or its Release asset '$ReleaseTag': $($_.Exception.Message)"
        }
    }

    throw "BUILD run '$RunId' artifacts are unavailable and no retained Release tag was recorded."
}

if ([string]::IsNullOrWhiteSpace($env:GITHUB_REPOSITORY) -or
    [string]::IsNullOrWhiteSpace($env:GH_TOKEN) -or
    [string]::IsNullOrWhiteSpace($env:RUNNER_TEMP)) {
    throw 'GITHUB_REPOSITORY, GH_TOKEN and RUNNER_TEMP are required to resolve BUILD artifacts.'
}
if ($EnvironmentName -notmatch '^[A-Za-z0-9._-]+$') {
    throw "Environment name '$EnvironmentName' is not valid for deployment-pointer lookup."
}
if ([string]::IsNullOrWhiteSpace($BranchName)) {
    throw 'A source branch is required to select the candidate BUILD.'
}

$candidateRelease = Find-LatestBuildReleaseForBranch -BranchName $BranchName
if ($null -eq $candidateRelease) {
    throw "No successful BUILD release was found for source branch '$BranchName'."
}
$candidateRun = $candidateRelease.BuildRun

$runRoot = [System.IO.Path]::GetFullPath($OutputRoot)
$expectedRoot = [System.IO.Path]::GetFullPath((Join-Path $env:RUNNER_TEMP 'alm4dataverse-environment-analysis'))
if (-not [string]::Equals($runRoot, $expectedRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'OutputRoot must be the dedicated ALM4Dataverse analysis directory under RUNNER_TEMP.'
}
$runDirectory = Join-Path $runRoot "run-$([guid]::NewGuid().ToString('N'))"
$candidateDirectory = Join-Path $runDirectory 'candidate'
$baselineDirectory = Join-Path $runDirectory 'baseline'
$null = New-Item -ItemType Directory -Path $runDirectory -Force
$candidateSource = Expand-BuildArtifact `
    -RunId ([string]$candidateRun.id) `
    -Destination $candidateDirectory `
    -ReleaseTag ([string]$candidateRelease.Release.tag_name)

$buildWorkflowPath = [System.Uri]::EscapeDataString('BUILD.yml')
$baselineState = 'NoDeploymentRecorded'
$baselineRunId = ''
$baselineSource = ''
$pointerTag = "deployed/$EnvironmentName"
$escapedPointerTag = [System.Uri]::EscapeDataString($pointerTag)
$pointer = Invoke-GitHubGet -Path "git/ref/tags/$escapedPointerTag" -AllowNotFound
if ($null -ne $pointer) {
    $pointerObject = $pointer.object
    $releaseTag = ''
    if ([string]$pointerObject.type -eq 'tag') {
        $tag = Invoke-GitHubGet -Path "git/tags/$($pointerObject.sha)"
        $message = [string]$tag.message
        $runMatch = [regex]::Match($message, '(?im)^BUILD run:\s*(?<id>\d+)\s*$')
        $releaseMatch = [regex]::Match($message, '(?im)^Release tag:\s*(?<tag>\S+)\s*$')
        if ($runMatch.Success) {
            $baselineRunId = $runMatch.Groups['id'].Value
        }
        if ($releaseMatch.Success) {
            $releaseTag = $releaseMatch.Groups['tag'].Value
        }
    }
    elseif ([string]$pointerObject.type -eq 'commit') {
        $runs = Invoke-GitHubGet -Path "actions/workflows/$buildWorkflowPath/runs?head_sha=$($pointerObject.sha)&status=success&per_page=100"
        $matchingRuns = @($runs.workflow_runs | Where-Object { (Test-BuildRun -Run $_) -and [string]$_.head_sha -ieq [string]$pointerObject.sha })
        if ($matchingRuns.Count -gt 1) {
            throw "More than one successful BUILD run matches the legacy deployment pointer for '$EnvironmentName'; the pointer must be updated by a new deployment before analysis."
        }
        if ($matchingRuns.Count -eq 1) {
            $baselineRunId = [string]$matchingRuns[0].id
        }
    }

    if ([string]::IsNullOrWhiteSpace($baselineRunId)) {
        throw "Deployment pointer '$pointerTag' exists but has no resolvable BUILD run identity. Deploy again to refresh its metadata."
    }
    $baselineRun = Get-BuildRun -RunId $baselineRunId -AllowNotFound
    if ($null -eq $baselineRun -and [string]::IsNullOrWhiteSpace($releaseTag)) {
        throw "Deployment pointer '$pointerTag' references BUILD run '$baselineRunId', which no longer exists, and has no retained Release tag."
    }
    if ($null -eq $baselineRun) {
        Write-AlmCiWarning "BUILD run '$baselineRunId' no longer exists; trying its retained Release asset."
    }
    $baselineSource = Expand-BuildArtifact -RunId $baselineRunId -Destination $baselineDirectory -ReleaseTag $releaseTag
    $baselineState = 'Available'
}

Write-AlmCiInfo "Resolved candidate BUILD run $($candidateRun.id) from $candidateSource for branch '$BranchName'."
if ($baselineState -eq 'Available') {
    Write-AlmCiInfo "Resolved deployed baseline BUILD run '$baselineRunId' from $baselineSource for environment '$EnvironmentName'."
}
else {
    Write-AlmCiInfo "No deployed baseline is recorded for environment '$EnvironmentName'; analysis will compare the proposed build only."
}
"candidate_path=$candidateDirectory" | Out-File -LiteralPath $env:GITHUB_OUTPUT -Append -Encoding utf8
"baseline_path=$(if ($baselineState -eq 'Available') { $baselineDirectory } else { '' })" | Out-File -LiteralPath $env:GITHUB_OUTPUT -Append -Encoding utf8
"candidate_run_id=$($candidateRun.id)" | Out-File -LiteralPath $env:GITHUB_OUTPUT -Append -Encoding utf8
"baseline_run_id=$baselineRunId" | Out-File -LiteralPath $env:GITHUB_OUTPUT -Append -Encoding utf8
"candidate_source=$candidateSource" | Out-File -LiteralPath $env:GITHUB_OUTPUT -Append -Encoding utf8
"baseline_source=$baselineSource" | Out-File -LiteralPath $env:GITHUB_OUTPUT -Append -Encoding utf8
"baseline_state=$baselineState" | Out-File -LiteralPath $env:GITHUB_OUTPUT -Append -Encoding utf8
