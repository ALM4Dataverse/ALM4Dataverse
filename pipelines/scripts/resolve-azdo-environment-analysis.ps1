<#
.SYNOPSIS
    Downloads the latest successful BUILD and the deployed BUILD for analysis.
.DESCRIPTION
    Uses Azure DevOps read APIs to resolve the named BUILD definition and
    download the latest successful run on the requested branch. The environment
    pointer tag is fetched read-only from the application repository. A missing
    pointer leaves the baseline path empty; unresolved pointers and unavailable
    artifacts fail explicitly. Legacy pointers without a BUILD run ID resolve by
    their source commit and must match exactly one successful BUILD run.
.PARAMETER BuildPipelineName
    Exact Azure DevOps BUILD pipeline definition name.
.PARAMETER BranchName
    Branch used to select the latest successful candidate BUILD.
.PARAMETER EnvironmentName
    Target environment short name used by the deployment pointer tag.
.PARAMETER OutputRoot
    Directory for downloaded candidate and optional baseline artifacts.
.PARAMETER RepositoryPath
    Checked-out application repository whose origin contains deployment tags.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BuildPipelineName,
    [Parameter(Mandatory)][string]$BranchName,
    [Parameter(Mandatory)][string]$EnvironmentName,
    [Parameter(Mandatory)][string]$OutputRoot,
    [Parameter(Mandatory)][string]$RepositoryPath
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'ci-output.ps1')
. (Join-Path $PSScriptRoot 'rest.ps1')

function Invoke-AzDoGet {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Uri)

    return Invoke-AlmRestMethod -Method Get -Uri $Uri -Headers @{
        Authorization = "Bearer $env:SYSTEM_ACCESSTOKEN"
        Accept = 'application/json'
    } -TimeoutSec 30
}

function Get-AzDoBuildDefinition {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)

    $encodedName = [System.Uri]::EscapeDataString($Name)
    $uri = "$script:projectApi/build/definitions?name=$encodedName&api-version=7.1"
    $response = Invoke-AzDoGet -Uri $uri
    $definitions = @($response.value | Where-Object { [string]$_.name -ceq $Name })
    if ($definitions.Count -ne 1) {
        throw "Expected one Azure DevOps BUILD pipeline named '$Name'; found $($definitions.Count)."
    }
    return $definitions[0]
}

function Get-AzDoBuild {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$BuildId)

    $build = Invoke-AzDoGet -Uri "$script:projectApi/build/builds/${BuildId}?api-version=7.1"
    if ([string]$build.definition.id -ne $script:buildDefinitionId -or
        [string]$build.status -ne 'completed' -or
        [string]$build.result -ne 'succeeded') {
        throw "Azure DevOps run '$BuildId' is not a successful build from '$script:buildPipelineName'."
    }
    return $build
}

function Find-AzDoBuildForCommit {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$CommitSha)

    $continuationToken = ''
    $matchingBuildIds = [System.Collections.Generic.List[string]]::new()
    do {
        $uri = "$script:projectApi/build/builds?definitions=$script:buildDefinitionId&statusFilter=completed&resultFilter=succeeded&queryOrder=finishTimeDescending&%24top=100&api-version=7.1"
        if (-not [string]::IsNullOrWhiteSpace($continuationToken)) {
            $uri += "&continuationToken=$([System.Uri]::EscapeDataString($continuationToken))"
        }

        $response = Invoke-WebRequest -Method Get -Uri $uri -Headers @{
            Authorization = "Bearer $env:SYSTEM_ACCESSTOKEN"
            Accept = 'application/json'
        } -SkipHttpErrorCheck -TimeoutSec 30
        if ([int]$response.StatusCode -lt 200 -or [int]$response.StatusCode -ge 300) {
            throw "Azure DevOps BUILD query failed with HTTP $($response.StatusCode): $($response.Content)"
        }
        $payload = $response.Content | ConvertFrom-Json
        $matchingBuilds = @($payload.value | Where-Object {
                [string]$_.definition.id -eq $script:buildDefinitionId -and
                [string]$_.status -eq 'completed' -and
                [string]$_.result -eq 'succeeded' -and
                [string]$_.sourceVersion -ieq $CommitSha
            })
        foreach ($match in $matchingBuilds) {
            $matchingBuildId = [string]$match.id
            if (-not $matchingBuildIds.Contains($matchingBuildId)) {
                $matchingBuildIds.Add($matchingBuildId)
            }
        }
        $continuationToken = [string]$response.Headers['x-ms-continuationtoken']
    } while (-not [string]::IsNullOrWhiteSpace($continuationToken))

    if ($matchingBuildIds.Count -gt 1) {
        throw "Multiple successful BUILD runs match deployment pointer commit '$CommitSha'; deploy again to refresh its BUILD run metadata."
    }
    if ($matchingBuildIds.Count -eq 0) {
        throw "No successful BUILD run was found for deployment pointer commit '$CommitSha'."
    }
    return $matchingBuildIds[0]
}

function Save-AzDoBuildArtifact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BuildId,
        [Parameter(Mandatory)][string]$Destination
    )

    $artifactName = [System.Uri]::EscapeDataString('artifacts')
    $artifactResponse = Invoke-AzDoGet -Uri "$script:projectApi/build/builds/$BuildId/artifacts?artifactName=$artifactName&api-version=7.1"
    if ($null -eq $artifactResponse) {
        $artifactRows = @()
    }
    elseif ($artifactResponse -is [System.Collections.IDictionary] -and $artifactResponse.Contains('value')) {
        $artifactRows = @($artifactResponse['value'])
    }
    elseif ($artifactResponse.PSObject.Properties.Name -contains 'value') {
        $artifactRows = @($artifactResponse.value)
    }
    else {
        $artifactRows = @($artifactResponse)
    }
    $artifacts = @($artifactRows | Where-Object { [string]$_.name -ceq 'artifacts' })
    if ($artifacts.Count -ne 1 -or [string]::IsNullOrWhiteSpace([string]$artifacts[0].resource.downloadUrl)) {
        throw "Azure DevOps build '$BuildId' does not have a downloadable 'artifacts' artifact."
    }

    $null = New-Item -ItemType Directory -Path $Destination -Force
    $archivePath = Join-Path $Destination 'build-artifacts.zip'
    Invoke-WebRequest `
        -Method Get `
        -Uri ([string]$artifacts[0].resource.downloadUrl) `
        -Headers @{ Authorization = "Bearer $env:SYSTEM_ACCESSTOKEN" } `
        -OutFile $archivePath `
        -TimeoutSec 120
    Expand-Archive -LiteralPath $archivePath -DestinationPath $Destination -Force
    Remove-Item -LiteralPath $archivePath -Force

    $configurationPath = Join-Path $Destination 'alm-config.psd1'
    $wrappedArtifactDirectory = Join-Path $Destination 'artifacts'
    $wrappedConfigurationPath = Join-Path $wrappedArtifactDirectory 'alm-config.psd1'
    if (-not (Test-Path -LiteralPath $configurationPath -PathType Leaf) -and
        (Test-Path -LiteralPath $wrappedConfigurationPath -PathType Leaf)) {
        $stagingDirectory = Join-Path $Destination ".artifact-wrapper-$([guid]::NewGuid().ToString('N'))"
        Move-Item -LiteralPath $wrappedArtifactDirectory -Destination $stagingDirectory
        try {
            foreach ($item in Get-ChildItem -LiteralPath $stagingDirectory -Force) {
                $destinationPath = Join-Path $Destination $item.Name
                if (Test-Path -LiteralPath $destinationPath) {
                    throw "Azure DevOps build '$BuildId' artifact contains conflicting root and artifacts/ paths."
                }
                Move-Item -LiteralPath $item.FullName -Destination $Destination
            }
        }
        finally {
            if (Test-Path -LiteralPath $stagingDirectory -PathType Container) {
                Remove-Item -LiteralPath $stagingDirectory -Recurse -Force
            }
        }
    }

    if (-not (Test-Path -LiteralPath $configurationPath -PathType Leaf)) {
        throw "Azure DevOps build '$BuildId' artifact does not contain alm-config.psd1 at its root."
    }
}

if ([string]::IsNullOrWhiteSpace($env:SYSTEM_ACCESSTOKEN) -or
    [string]::IsNullOrWhiteSpace($env:SYSTEM_COLLECTIONURI) -or
    [string]::IsNullOrWhiteSpace($env:SYSTEM_TEAMPROJECT) -or
    [string]::IsNullOrWhiteSpace($env:AGENT_TEMPDIRECTORY)) {
    throw 'SYSTEM_ACCESSTOKEN, SYSTEM_COLLECTIONURI, SYSTEM_TEAMPROJECT and AGENT_TEMPDIRECTORY are required.'
}
if ($EnvironmentName -notmatch '^[A-Za-z0-9._-]+$') {
    throw "Environment name '$EnvironmentName' is not valid for deployment-pointer lookup."
}
if ([string]::IsNullOrWhiteSpace($BranchName)) {
    throw 'A source branch is required to select the candidate BUILD.'
}

$projectSegment = [System.Uri]::EscapeDataString($env:SYSTEM_TEAMPROJECT)
$script:projectApi = "$($env:SYSTEM_COLLECTIONURI.TrimEnd('/'))/$projectSegment/_apis"
$script:buildPipelineName = $BuildPipelineName
$definition = Get-AzDoBuildDefinition -Name $BuildPipelineName
$script:buildDefinitionId = [string]$definition.id
$encodedBranch = [System.Uri]::EscapeDataString("refs/heads/$BranchName")
$candidateResponse = Invoke-AzDoGet -Uri "$script:projectApi/build/builds?definitions=$script:buildDefinitionId&branchName=$encodedBranch&statusFilter=completed&resultFilter=succeeded&queryOrder=finishTimeDescending&%24top=1&api-version=7.1"
$candidateBuild = @($candidateResponse.value | Where-Object {
        [string]$_.definition.id -eq $script:buildDefinitionId -and
        [string]$_.status -eq 'completed' -and
        [string]$_.result -eq 'succeeded' -and
        [string]$_.sourceBranch -ieq "refs/heads/$BranchName"
    } | Select-Object -First 1)
if ($candidateBuild.Count -eq 0) {
    throw "No successful BUILD run was found for branch '$BranchName'."
}

$outputDirectory = [System.IO.Path]::GetFullPath($OutputRoot)
$agentTempDirectory = [System.IO.Path]::GetFullPath($env:AGENT_TEMPDIRECTORY)
$tempPrefix = $agentTempDirectory.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
if (-not $outputDirectory.StartsWith($tempPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or
    (Split-Path -Leaf $outputDirectory) -notmatch '^environment-analysis-[A-Za-z0-9_-]+$') {
    throw 'OutputRoot must be a dedicated environment-analysis child directory under Agent.TempDirectory.'
}
$null = New-Item -ItemType Directory -Path $outputDirectory -Force
$candidateDirectory = Join-Path $outputDirectory 'candidate'
$baselineDirectory = Join-Path $outputDirectory 'baseline'
foreach ($directory in @($candidateDirectory, $baselineDirectory)) {
    if (Test-Path -LiteralPath $directory -PathType Container) {
        Remove-Item -LiteralPath $directory -Recurse -Force
    }
}
Save-AzDoBuildArtifact -BuildId ([string]$candidateBuild[0].id) -Destination $candidateDirectory

$baselineState = 'NoDeploymentRecorded'
$baselineBuildId = ''
$pointerTag = "deployed/$EnvironmentName"
$pointerRef = "refs/tags/$pointerTag"
Push-Location -LiteralPath $RepositoryPath
try {
    $remotePointer = @(& git ls-remote --exit-code origin $pointerRef 2>&1)
    $pointerExitCode = $LASTEXITCODE
    if ($pointerExitCode -eq 2) {
        $baselineState = 'NoDeploymentRecorded'
        $global:LASTEXITCODE = 0
    }
    elseif ($pointerExitCode -ne 0) {
        throw "Could not check deployment pointer '$pointerTag': $($remotePointer -join ' ')"
    }
    else {
        $fetchOutput = @(& git fetch --force origin "+$pointerRef`:$pointerRef" 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw "Could not fetch deployment pointer '$pointerTag': $($fetchOutput -join ' ')"
        }
        $tagTypeOutput = @(& git cat-file -t $pointerRef 2>$null)
        if ($LASTEXITCODE -ne 0) {
            throw "Deployment pointer '$pointerTag' could not be read."
        }
        $tagType = [string]($tagTypeOutput | Select-Object -First 1)
        if ($tagType -eq 'tag') {
            $tagContents = @(& git cat-file -p $pointerRef 2>$null)
            if ($LASTEXITCODE -ne 0) {
                throw "Annotated deployment pointer '$pointerTag' could not be read."
            }
            $messageSeparator = [Array]::IndexOf($tagContents, '')
            if ($messageSeparator -lt 0 -or $messageSeparator -ge ($tagContents.Count - 1)) {
                throw "Annotated deployment pointer '$pointerTag' does not contain a message."
            }
            $tagMessage = @($tagContents | Select-Object -Skip ($messageSeparator + 1)) -join "`n"
            $runMatch = [regex]::Match($tagMessage, '(?im)^BUILD run:\s*(?<id>\d+)\s*$')
            if ($runMatch.Success) {
                $baselineBuildId = $runMatch.Groups['id'].Value
            }
        }
        elseif ($tagType -ne 'commit') {
            throw "Deployment pointer '$pointerTag' has an unsupported Git object type '$tagType'."
        }
        if ([string]::IsNullOrWhiteSpace($baselineBuildId)) {
            $targetCommitOutput = @(& git rev-list -n 1 $pointerRef 2>$null)
            if ($LASTEXITCODE -ne 0) {
                throw "Deployment pointer '$pointerTag' could not be resolved to a source commit."
            }
            $targetCommit = [string]($targetCommitOutput | Select-Object -First 1)
            if ($targetCommit -notmatch '^[0-9a-fA-F]{40}$') {
                throw "Deployment pointer '$pointerTag' does not resolve to a valid source commit."
            }
            $baselineBuildId = Find-AzDoBuildForCommit -CommitSha $targetCommit
        }
    }
}
finally {
    Pop-Location
}
if (-not [string]::IsNullOrWhiteSpace($baselineBuildId)) {
    $null = Get-AzDoBuild -BuildId $baselineBuildId
    Save-AzDoBuildArtifact -BuildId $baselineBuildId -Destination $baselineDirectory
    $baselineState = 'Available'
}

$baselinePath = if ($baselineState -eq 'Available') { $baselineDirectory } else { '' }
Write-AlmCiInfo "Resolved candidate BUILD run $($candidateBuild[0].id) for branch '$BranchName'."
if ($baselineState -eq 'Available') {
    Write-AlmCiInfo "Resolved deployed baseline BUILD run '$baselineBuildId' for environment '$EnvironmentName'."
}
else {
    Write-AlmCiInfo "No deployed baseline is recorded for environment '$EnvironmentName'; analysis will compare the proposed build only."
}
Write-Output "##vso[task.setvariable variable=AnalysisCandidatePath]$candidateDirectory"
Write-Output "##vso[task.setvariable variable=AnalysisCandidateBuildId]$($candidateBuild[0].id)"
Write-Output "##vso[task.setvariable variable=AnalysisBaselinePath]$baselinePath"
Write-Output "##vso[task.setvariable variable=AnalysisBaselineBuildId]$baselineBuildId"
Write-Output "##vso[task.setvariable variable=AnalysisBaselineState]$baselineState"
