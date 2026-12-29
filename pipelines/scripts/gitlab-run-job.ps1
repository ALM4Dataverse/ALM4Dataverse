<#
.SYNOPSIS
    Runs one generated GitLab CI job for ALM4Dataverse.
.DESCRIPTION
    Entry point invoked by the generated .gitlab-ci.yml. Clones are prepared by
    the pipeline before_script, then this script resolves environment values,
    authenticates with GitLab OIDC federation or a client secret, and runs the
    requested EXPORT, BUILD, DEPLOY, IMPORT, COMPARE, TEST or APPLY-CONFIG
    operation. Deployment and comparison download BUILD artifacts through the
    GitLab API and record deployment pointers as annotated Git tags.
.PARAMETER Operation
    Operation to run.
.PARAMETER SharedTemplateVersion
    Shared template version embedded in the generated caller. A mismatch stops
    the job with a regeneration instruction.
.PARAMETER EnvironmentName
    Target environment name for deployment, import, comparison or tests.
.PARAMETER BranchName
    Source branch name. Defaults to ALM_BRANCH, then CI_COMMIT_REF_NAME.
.PARAMETER DefaultBranchName
    Repository default branch. Defaults to CI_DEFAULT_BRANCH.
.PARAMETER BuildId
    Optional BUILD pipeline ID for DEPLOY or COMPARE.
.PARAMETER CommitMessage
    Commit message for EXPORT.
.PARAMETER SourceDirectory
    Application source directory. Defaults to CI_PROJECT_DIR.
.PARAMETER ArtifactsPath
    Artifact staging directory. Defaults to CI_PROJECT_DIR/artifacts.
.PARAMETER TestFilter
    Optional Playwright --grep filter for TEST.
.EXAMPLE
    .\pipelines\scripts\gitlab-run-job.ps1 -Operation Build -SharedTemplateVersion 15
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Export', 'Build', 'Deploy', 'Import', 'Compare', 'Test', 'ApplyConfig')][string]$Operation,
    [Parameter()][AllowEmptyString()][string]$SharedTemplateVersion = '',
    [Parameter()][AllowEmptyString()][string]$EnvironmentName = '',
    [Parameter()][AllowEmptyString()][string]$BranchName = '',
    [Parameter()][AllowEmptyString()][string]$DefaultBranchName = '',
    [Parameter()][AllowEmptyString()][string]$BuildId = '',
    [Parameter()][AllowEmptyString()][string]$CommitMessage = '',
    [Parameter()][AllowEmptyString()][string]$SourceDirectory = '',
    [Parameter()][AllowEmptyString()][string]$ArtifactsPath = '',
    [Parameter()][AllowEmptyString()][string]$TestFilter = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'ci-output.ps1')
. (Join-Path $PSScriptRoot 'environment-values.ps1')
. (Join-Path $PSScriptRoot 'rest.ps1')

function Invoke-GitLabScriptFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter()][hashtable]$Arguments = @{}
    )
    & $Path @Arguments
}

function Get-GitLabJobPropertyValue {
    [CmdletBinding()]
    param(
        [Parameter()][object]$InputObject,
        [Parameter(Mandatory)][string]$PropertyName
    )
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        if ($InputObject.Contains($PropertyName)) { return $InputObject[$PropertyName] }
        return $null
    }
    $property = $InputObject.PSObject.Properties[$PropertyName]
    if ($null -ne $property) { return $property.Value }
    return $null
}

function Get-GitLabJobSharedTemplateVersion {
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if (Get-Command -Name Get-AlmSharedTemplateVersion -ErrorAction SilentlyContinue) {
        return Get-AlmSharedTemplateVersion
    }
    $versionScript = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'setup/common/shared-template-version.ps1'
    if (-not (Test-Path -LiteralPath $versionScript -PathType Leaf)) {
        throw 'The shared template version source setup/common/shared-template-version.ps1 was not found.'
    }
    . $versionScript
    return Get-AlmSharedTemplateVersion
}

function Get-GitLabJobToken {
    foreach ($name in @('GITLAB_PUSH_TOKEN', 'GITLAB_TOKEN', 'GL_TOKEN', 'GITLAB_PAT', 'CI_JOB_TOKEN')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
    }
    return ''
}

function Get-GitLabJobGitUserName {
    <#
    .SYNOPSIS
        Returns the Basic auth username matching the selected GitLab job token.
    .DESCRIPTION
        Personal, OAuth and project access tokens authenticate as oauth2, while the
        built-in job token requires the gitlab-ci-token username.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    foreach ($name in @('GITLAB_PUSH_TOKEN', 'GITLAB_TOKEN', 'GL_TOKEN', 'GITLAB_PAT')) {
        if (-not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name))) { return 'oauth2' }
    }
    if (-not [string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable('CI_JOB_TOKEN'))) { return 'gitlab-ci-token' }
    return 'oauth2'
}

function Get-GitLabDeploymentPointerTagName {
    <#
    .SYNOPSIS
        Builds a valid GitLab tag name for an environment deployment pointer.
    .DESCRIPTION
        Git references cannot contain spaces or several punctuation characters. The
        documented deployed/<environment> convention is preserved for names already
        valid in a tag; other runs of disallowed characters become one hyphen.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Environment)

    $normalized = ($Environment.Trim() -replace '[^A-Za-z0-9._-]+', '-').Trim('-', '.')
    if ([string]::IsNullOrWhiteSpace($normalized)) { $normalized = 'environment' }
    return "deployed/$normalized"
}

function Invoke-GitLabJobApi {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Returns parsed JSON objects or raw text depending on RawText; the return shape varies with the request.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$Method = 'GET',
        [object]$Body = $null,
        [switch]$AllowNotFound,
        [switch]$RawText
    )
    $apiUrl = if (-not [string]::IsNullOrWhiteSpace($env:CI_API_V4_URL)) { $env:CI_API_V4_URL.TrimEnd('/') } else { 'https://gitlab.com/api/v4' }
    $projectId = [string]$env:CI_PROJECT_ID
    if ([string]::IsNullOrWhiteSpace($projectId)) { throw 'CI_PROJECT_ID is required to call the GitLab API.' }
    $token = Get-GitLabJobToken
    if ([string]::IsNullOrWhiteSpace($token)) { throw 'A GitLab token is required to call the GitLab API.' }
    $headers = @{ Accept = 'application/json' }
    $ciJobToken = [Environment]::GetEnvironmentVariable('CI_JOB_TOKEN')
    if (-not [string]::IsNullOrWhiteSpace($ciJobToken) -and $token -ceq $ciJobToken.Trim()) {
        $headers['JOB-TOKEN'] = $token
    }
    else {
        $headers['Authorization'] = "Bearer $token"
    }
    $uri = "$apiUrl/projects/$([uri]::EscapeDataString($projectId))/$($Path.TrimStart('/'))"
    $parameters = @{ Uri = $uri; Method = $Method; Headers = $headers; ErrorAction = 'Stop' }
    if ($null -ne $Body) {
        $parameters['Body'] = ConvertTo-Json -InputObject $Body -Depth 20 -Compress
        $parameters['ContentType'] = 'application/json'
    }
    try {
        $response = Invoke-AlmRestMethod @parameters
        if ($RawText) { return [string]$response }
        if ($null -eq $response) { return $null }
        return (ConvertTo-Json -InputObject $response -Depth 60 | ConvertFrom-Json -AsHashtable -Depth 60)
    }
    catch {
        $statusCode = [string](Get-AlmRestErrorStatusCode -ErrorRecord $_)
        if ([string]::IsNullOrWhiteSpace($statusCode)) { $statusCode = 0 }
        if ($AllowNotFound -and $statusCode -eq 404) { return $null }
        throw "GitLab API $Method $Path failed with HTTP ${statusCode}: $($_.Exception.Message)"
    }
}

function Set-GitLabJobGitAuthentication {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes a temporary credential header into the job checkout so export and deployment pointers can push.')]
    param([Parameter(Mandatory)][string]$RepositoryPath)
    $token = Get-GitLabJobToken
    if ([string]::IsNullOrWhiteSpace($token)) { return }
    $base = if (-not [string]::IsNullOrWhiteSpace($env:CI_SERVER_URL)) { $env:CI_SERVER_URL.TrimEnd('/') } else { 'https://gitlab.com' }
    $userName = Get-GitLabJobGitUserName
    $basic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes("${userName}:$token"))
    $configPath = Join-Path (Join-Path $RepositoryPath '.git') 'config'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { return }
    $content = [System.IO.File]::ReadAllText($configPath)
    $header = "[http `"$base/`"]"
    if ($content -notmatch [regex]::Escape($header)) {
        $content = $content.TrimEnd() + "`n$header`n`textraheader = AUTHORIZATION: basic $basic`n"
    }
    else {
        $content = [regex]::Replace($content, '(?ms)(' + [regex]::Escape($header) + '\r?\n)(?:[ \t]*extraheader\s*=\s*AUTHORIZATION:\s*basic\s*[^\r\n]*\r?\n)?', "`$1`textraheader = AUTHORIZATION: basic $basic`n")
    }
    if (-not [string]::IsNullOrWhiteSpace($env:CI_PROJECT_PATH)) {
        $originUrl = "$base/$($env:CI_PROJECT_PATH.Trim().Trim('/')).git"
        $content = [regex]::Replace($content, '(?ms)(^\[remote "origin"\]\r?\n(?:(?!^\[).)*?^[ \t]*url[ \t]*=\s*)[^\r\n]*', "`$1$originUrl")
    }
    # The runner image enables Git Credential Manager, whose Windows store cannot
    # persist CI credentials and writes fatal stderr noise that looks like command
    # output to callers capturing combined git streams. Clear inherited helpers for
    # this job checkout; the temporary authorization header above handles pushes.
    $content = [regex]::Replace($content, '(?m)^([ \t]*helper[ \t]*=)[^\r\n]*', '$1')
    if ($content -notmatch '(?m)^[ \t]*helper[ \t]*=\s*$') {
        $content = $content.TrimEnd() + "`n[credential]`n`thelper =`n"
    }
    [System.IO.File]::WriteAllText($configPath, $content, [System.Text.UTF8Encoding]::new($false))
}

function Expand-GitLabArtifactZip {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$JobId,
        [Parameter(Mandatory)][string]$Destination
    )
    $apiUrl = if (-not [string]::IsNullOrWhiteSpace($env:CI_API_V4_URL)) { $env:CI_API_V4_URL.TrimEnd('/') } else { 'https://gitlab.com/api/v4' }
    $projectId = [string]$env:CI_PROJECT_ID
    $token = Get-GitLabJobToken
    $uri = "$apiUrl/projects/$([uri]::EscapeDataString($projectId))/jobs/$([uri]::EscapeDataString($JobId))/artifacts"
    $headers = @{ Accept = 'application/octet-stream' }
    $ciJobToken = [Environment]::GetEnvironmentVariable('CI_JOB_TOKEN')
    if (-not [string]::IsNullOrWhiteSpace($ciJobToken) -and $token -ceq $ciJobToken.Trim()) {
        $headers['JOB-TOKEN'] = $token
    }
    else {
        $headers['Authorization'] = "Bearer $token"
    }
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Recurse -Force }
    $null = New-Item -ItemType Directory -Path $Destination -Force
    $zipPath = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-gitlab-artifacts-$([guid]::NewGuid().ToString('n')).zip"
    try {
        Invoke-WebRequest -Uri $uri -Headers $headers -OutFile $zipPath -UseBasicParsing
        Expand-Archive -LiteralPath $zipPath -DestinationPath $Destination -Force
    }
    finally {
        if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue }
    }
    $artifactConfigPath = Join-Path $Destination 'alm-config.psd1'
    $nestedArtifactsPath = Join-Path $Destination 'artifacts'
    # GitLab artifacts keep the repository-relative artifacts/ path from the generated
    # pipeline. Flatten that single build directory so callers see the same root layout
    # as the other platforms, while still accepting archives that already start at root.
    if (-not (Test-Path -LiteralPath $artifactConfigPath -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $nestedArtifactsPath 'alm-config.psd1') -PathType Leaf)) {
        foreach ($artifactItem in @(Get-ChildItem -LiteralPath $nestedArtifactsPath -Force)) {
            Move-Item -LiteralPath $artifactItem.FullName -Destination (Join-Path $Destination $artifactItem.Name) -Force
        }
        Remove-Item -LiteralPath $nestedArtifactsPath -Recurse -Force
    }
    if (-not (Test-Path -LiteralPath $artifactConfigPath -PathType Leaf)) {
        throw "BUILD job '$JobId' artifacts do not contain alm-config.psd1."
    }
}

function Find-GitLabBuildJob {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$PipelineId)
    $jobs = @(Invoke-GitLabJobApi -Path "pipelines/$([uri]::EscapeDataString($PipelineId))/jobs?per_page=100&include_retried=true")
    $buildJob = @($jobs | Where-Object {
            [string](Get-GitLabJobPropertyValue -InputObject $_ -PropertyName 'name') -in @('build', 'build-validation') -and
            [string](Get-GitLabJobPropertyValue -InputObject $_ -PropertyName 'status') -eq 'success' -and
            $null -ne (Get-GitLabJobPropertyValue -InputObject $_ -PropertyName 'artifacts_file')
        }) | Sort-Object { [long](Get-GitLabJobPropertyValue -InputObject $_ -PropertyName 'id') } -Descending | Select-Object -First 1
    return $buildJob
}

function Resolve-GitLabBuildArtifact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Branch,
        [Parameter()][AllowEmptyString()][string]$PipelineId = '',
        [Parameter(Mandatory)][string]$Destination
    )
    $pipeline = $null
    if (-not [string]::IsNullOrWhiteSpace($PipelineId)) {
        $pipeline = Invoke-GitLabJobApi -Path "pipelines/$([uri]::EscapeDataString($PipelineId))" -AllowNotFound
        if ($null -eq $pipeline) { throw "GitLab pipeline '$PipelineId' was not found." }
        if ([string](Get-GitLabJobPropertyValue -InputObject $pipeline -PropertyName 'status') -ne 'success') {
            throw "GitLab pipeline '$PipelineId' is not successful (status '$([string](Get-GitLabJobPropertyValue -InputObject $pipeline -PropertyName 'status'))')."
        }
    }
    else {
        $pipelines = @(Invoke-GitLabJobApi -Path "pipelines?ref=$([uri]::EscapeDataString($Branch))&status=success&per_page=30&order_by=updated_at&sort=desc")
        foreach ($candidate in $pipelines) {
            $candidateId = [string](Get-GitLabJobPropertyValue -InputObject $candidate -PropertyName 'id')
            $candidateJob = Find-GitLabBuildJob -PipelineId $candidateId
            if ($null -ne $candidateJob) { $pipeline = $candidate; break }
        }
        if ($null -eq $pipeline) { throw "No successful BUILD pipeline with artifacts was found for branch '$Branch'." }
    }
    $resolvedPipelineId = [string](Get-GitLabJobPropertyValue -InputObject $pipeline -PropertyName 'id')
    $buildJob = Find-GitLabBuildJob -PipelineId $resolvedPipelineId
    if ($null -eq $buildJob) { throw "GitLab pipeline '$resolvedPipelineId' has no successful BUILD job with artifacts." }
    $jobId = [string](Get-GitLabJobPropertyValue -InputObject $buildJob -PropertyName 'id')
    Expand-GitLabArtifactZip -JobId $jobId -Destination $Destination
    $metadataPath = Join-Path $Destination 'build-version.json'
    $metadata = if (Test-Path -LiteralPath $metadataPath -PathType Leaf) { Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json -AsHashtable } else { @{} }
    return [pscustomobject]@{
        PipelineId = $resolvedPipelineId
        JobId      = $jobId
        BuildId    = $resolvedPipelineId
        Version    = [string](Get-GitLabJobPropertyValue -InputObject $metadata -PropertyName 'version')
        Tag        = [string](Get-GitLabJobPropertyValue -InputObject $metadata -PropertyName 'tag')
        Branch     = [string](Get-GitLabJobPropertyValue -InputObject $metadata -PropertyName 'branch')
        SourceCommit = [string](Get-GitLabJobPropertyValue -InputObject $metadata -PropertyName 'sourceCommit')
    }
}

function Resolve-GitLabBaselineArtifact {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Environment,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Destination,
        [switch]$MetadataOnly
    )
    $pointerTag = Get-GitLabDeploymentPointerTagName -Environment $Environment
    $tag = Invoke-GitLabJobApi -Path "repository/tags/$([uri]::EscapeDataString($pointerTag))" -AllowNotFound
    if ($null -eq $tag) {
        return [pscustomobject]@{ State = 'NoDeploymentRecorded'; BuildId = ''; JobId = ''; Tag = ''; SourceCommit = '' }
    }
    $message = [string](Get-GitLabJobPropertyValue -InputObject $tag -PropertyName 'message')
    $runMatch = [regex]::Match($message, '(?im)^BUILD run:\s*(?<id>\d+)\s*$')
    $releaseMatch = [regex]::Match($message, '(?im)^Release tag:\s*(?<tag>\S+)\s*$')
    $commitMatch = [regex]::Match($message, '(?im)^Source commit:\s*(?<commit>[0-9a-fA-F]{40})\s*$')
    $baselineBuildId = if ($runMatch.Success) { $runMatch.Groups['id'].Value } else { '' }
    $releaseTag = if ($releaseMatch.Success) { $releaseMatch.Groups['tag'].Value } else { '' }
    if ([string]::IsNullOrWhiteSpace($baselineBuildId)) {
        throw "Deployment pointer '$pointerTag' exists but has no resolvable BUILD pipeline identity. Deploy again to refresh its metadata."
    }
    if ($MetadataOnly) {
        $sourceCommit = if ($commitMatch.Success) { $commitMatch.Groups['commit'].Value.ToLowerInvariant() } else { '' }
        return [pscustomobject]@{ State = 'Available'; BuildId = $baselineBuildId; JobId = ''; Tag = $releaseTag; SourceCommit = $sourceCommit }
    }
    if ([string]::IsNullOrWhiteSpace($Destination)) {
        throw "A destination directory is required to download the baseline artifact for '$pointerTag'."
    }
    $resolved = Resolve-GitLabBuildArtifact -Branch ([string](Get-GitLabJobPropertyValue -InputObject $tag -PropertyName 'name')) -PipelineId $baselineBuildId -Destination $Destination
    return [pscustomobject]@{ State = 'Available'; BuildId = $baselineBuildId; JobId = $resolved.JobId; Tag = $releaseTag; SourceCommit = $resolved.SourceCommit }
}

function Resolve-GitLabBuildValidationBaseline {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Selector,
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter(Mandatory)][string]$Destination
    )
    if ([string]::IsNullOrWhiteSpace($Selector)) { return $null }
    if ($Selector -match '^\d+$') {
        $resolved = Resolve-GitLabBuildArtifact -Branch $BranchName -PipelineId $Selector -Destination $Destination
        return [pscustomobject]@{ BuildId = [string]$resolved.PipelineId; Directory = $Destination; ReleaseTag = [string]$resolved.Tag }
    }
    if ($Selector.StartsWith('@')) {
        $environment = $Selector.Substring(1)
        if ([string]::IsNullOrWhiteSpace($environment) -or $environment -match '(^|/)\.\.?(/|$)') {
            throw "Invalid BUILD validation baseline environment selector '$Selector'."
        }
        $baseline = Resolve-GitLabBaselineArtifact -Environment $environment -Destination $Destination
        if ($baseline.State -ne 'Available') { return $null }
        return [pscustomobject]@{ BuildId = [string]$baseline.BuildId; Directory = $Destination; ReleaseTag = [string]$baseline.Tag }
    }
    $release = Invoke-GitLabJobApi -Path "releases/$([uri]::EscapeDataString($Selector))" -AllowNotFound
    if ($null -eq $release) {
        throw "GitLab release '$Selector' was not found. Use a BUILD pipeline ID, an existing BUILD release tag, or @environment-name."
    }
    $description = [string](Get-GitLabJobPropertyValue -InputObject $release -PropertyName 'description')
    $runMatch = [regex]::Match($description, '(?im)^BUILD run:\s*\[?(?<id>\d+)\]?\s*(?:\(|$)')
    if (-not $runMatch.Success) {
        throw "GitLab release '$Selector' does not contain complete ALM4Dataverse build metadata."
    }
    $pipelineId = $runMatch.Groups['id'].Value
    $resolved = Resolve-GitLabBuildArtifact -Branch $BranchName -PipelineId $pipelineId -Destination $Destination
    return [pscustomobject]@{ BuildId = $pipelineId; Directory = $Destination; ReleaseTag = [string]$resolved.Tag }
}

function Test-GitLabArtifactHasInfrastructureDependency {
    [CmdletBinding()]
    [OutputType([bool])]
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

function Restore-GitLabBuildInfrastructureDependency {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$BuildArtifactsPath)
    Push-Location $BuildArtifactsPath
    try {
        Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'installdependencies.ps1') -Arguments @{ InfrastructureOnly = $true }
    }
    finally {
        Pop-Location
    }
}

function Invoke-GitLabArtifactDeployScript {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][string]$Operation,
        [Parameter()][AllowEmptyString()][string]$TimingScope = ''
    )
    if (-not (Test-Path -LiteralPath $ScriptPath -PathType Leaf)) {
        throw "Baseline artifact does not contain deploy script '$ScriptPath'."
    }
    $previousTimingScope = $env:ALM_TIMING_SCOPE
    if (-not [string]::IsNullOrWhiteSpace($TimingScope)) { $env:ALM_TIMING_SCOPE = $TimingScope }
    try {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$tokens, [ref]$parseErrors)
        $supportsOperation = @($parseErrors).Count -eq 0 -and $null -ne $ast.ParamBlock -and
            @($ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -ieq 'Operation' }).Count -gt 0
        $arguments = @{ ArtifactsPath = $ArtifactsPath }
        if ($supportsOperation) { $arguments['Operation'] = $Operation }
        Invoke-GitLabScriptFile -Path $ScriptPath -Arguments $arguments
    }
    finally {
        $env:ALM_TIMING_SCOPE = $previousTimingScope
    }
}

function Invoke-GitLabBuildValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ConfigRoot,
        [Parameter(Mandatory)][string]$SourceDirectory,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter(Mandatory)][object]$BuildValidation,
        [Parameter(Mandatory)][string]$BranchName
    )
    $environmentName = [string]$BuildValidation.EnvironmentName
    if ([string]::IsNullOrWhiteSpace($environmentName)) { return }
    Resolve-AlmEnvironmentValues -ConfigRoot $ConfigRoot -RepositoryRoot $SourceDirectory -EnvironmentName $environmentName | Out-Null
    Connect-GitLabJobEnvironment -ConfigRoot $ConfigRoot -Environment $environmentName -SourceDirectory $SourceDirectory -RequireServiceAccount
    $baselineDirectory = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-gitlab-baseline-$([guid]::NewGuid().ToString('n'))"
    $baseline = $null
    try {
        $candidateHasInfrastructure = Test-GitLabArtifactHasInfrastructureDependency -BuildArtifactsPath $ArtifactsPath
        $selector = [string]$BuildValidation.BaselineRelease
        if (-not [string]::IsNullOrWhiteSpace($selector)) {
            $baseline = Resolve-GitLabBuildValidationBaseline -Selector $selector -BranchName $BranchName -Destination $baselineDirectory
            if ($null -eq $baseline) {
                Write-AlmCiWarning "No successful deployment pointer exists for '$($selector.Substring(1))'; skipping the baseline and validating the candidate only."
            }
        }
        if ($null -eq $baseline) {
            Write-Host 'No BUILD validation baseline is configured; deploying only the candidate artifacts.'
            Invoke-GitLabArtifactDeployScript -ScriptPath (Join-Path $ArtifactsPath 'alm/pipelines/scripts/deploy.ps1') -ArtifactsPath $ArtifactsPath -Operation 'BUILD_VALIDATION' -TimingScope 'Build validation (candidate)'
            return
        }
        $baselineHasInfrastructure = Test-GitLabArtifactHasInfrastructureDependency -BuildArtifactsPath $baseline.Directory
        Write-Host "Deploying BUILD baseline release '$($baseline.ReleaseTag)' (BUILD pipeline $($baseline.BuildId)) to validation environment '$environmentName'."
        Invoke-GitLabArtifactDeployScript -ScriptPath (Join-Path $baseline.Directory 'alm/pipelines/scripts/deploy.ps1') -ArtifactsPath $baseline.Directory -Operation 'BUILD_VALIDATION' -TimingScope 'Build validation (baseline)'
        if ($baselineHasInfrastructure -and $candidateHasInfrastructure) {
            Restore-GitLabBuildInfrastructureDependency -BuildArtifactsPath $ArtifactsPath
        }
        Write-Host "Deploying candidate BUILD artifacts to validation environment '$environmentName'."
        Invoke-GitLabArtifactDeployScript -ScriptPath (Join-Path $ArtifactsPath 'alm/pipelines/scripts/deploy.ps1') -ArtifactsPath $ArtifactsPath -Operation 'BUILD_VALIDATION' -TimingScope 'Build validation (candidate)'
    }
    finally {
        if (Test-Path -LiteralPath $baselineDirectory) {
            Remove-Item -LiteralPath $baselineDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function New-GitLabTag {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Pipeline jobs publish the shared build and deployment pointer tags as part of the operation the user triggered.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TagName,
        [Parameter(Mandatory)][string]$Ref,
        [Parameter()][AllowEmptyString()][string]$Message = ''
    )
    $existing = Invoke-GitLabJobApi -Path "repository/tags/$([uri]::EscapeDataString($TagName))" -AllowNotFound
    if ($null -ne $existing) {
        $null = Invoke-GitLabJobApi -Path "repository/tags/$([uri]::EscapeDataString($TagName))" -Method 'DELETE' -AllowNotFound
    }
    $body = @{ tag_name = $TagName; ref = $Ref }
    if (-not [string]::IsNullOrWhiteSpace($Message)) { $body['message'] = $Message }
    return Invoke-GitLabJobApi -Path 'repository/tags' -Method 'POST' -Body $body
}

function New-GitLabRelease {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Pipeline jobs publish the shared build release as part of the operation the user triggered.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TagName,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Description
    )
    $existing = Invoke-GitLabJobApi -Path "releases/$([uri]::EscapeDataString($TagName))" -AllowNotFound
    $body = @{ name = $Name; tag_name = $TagName; description = $Description }
    if ($null -ne $existing) {
        $body.Remove('tag_name')
        return Invoke-GitLabJobApi -Path "releases/$([uri]::EscapeDataString($TagName))" -Method 'PUT' -Body $body
    }
    return Invoke-GitLabJobApi -Path 'releases' -Method 'POST' -Body $body
}

function Connect-GitLabJobEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ConfigRoot,
        [Parameter()][AllowEmptyString()][string]$Environment = '',
        [Parameter()][AllowEmptyString()][string]$SourceDirectory = '',
        [switch]$RequireServiceAccount
    )
    if ([string]::IsNullOrWhiteSpace($SourceDirectory)) { $SourceDirectory = (Get-Location).Path }
    $null = Initialize-AlmGitLabFederatedTokenFile
    if (-not [string]::IsNullOrWhiteSpace($Environment)) {
        Resolve-AlmEnvironmentValues -ConfigRoot $ConfigRoot -RepositoryRoot $SourceDirectory -EnvironmentName $Environment | Out-Null
    }
    $config = Get-AlmConfig -BaseDirectory $ConfigRoot -LogConfig:$false
    $requiresDataverse = Test-AlmRequiresDataverse -Config $config
    $validateScript = Join-Path $PSScriptRoot 'validate-deployment-inputs.ps1'
    if (Test-Path -LiteralPath $validateScript -PathType Leaf) {
        $validateParameters = @{ ConfigRoot = $ConfigRoot; EnvironmentUrl = [string]$env:DATAVERSE_URL }
        if ($RequireServiceAccount) { $validateParameters['RequireServiceAccount'] = $true }
        Invoke-GitLabScriptFile -Path $validateScript -Arguments $validateParameters
    }
    $connectAzScript = Join-Path $PSScriptRoot 'connect-az.ps1'
    if ((Test-Path -LiteralPath $connectAzScript -PathType Leaf) -and
        -not [string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID) -and
        -not [string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID) -and
        (-not [string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_SECRET) -or -not [string]::IsNullOrWhiteSpace($env:AZURE_FEDERATED_TOKEN_FILE))) {
        Invoke-GitLabScriptFile -Path $connectAzScript
    }
    if ($requiresDataverse -or -not [string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
        if ([string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) { throw 'DATAVERSE_URL is required for this operation.' }
        Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'connect.ps1') -Arguments @{ Url = $env:DATAVERSE_URL }
    }
}

function Write-GitLabOperationSummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$OperationName,
        [Parameter(Mandatory)][string]$Status,
        [Parameter()][System.Collections.IDictionary]$Fields = @{},
        [Parameter()][AllowEmptyCollection()][string[]]$Notes = @()
    )
    Write-AlmCiOperationSummary -Operation $OperationName -Status $Status -Fields $Fields -Notes $Notes
}

function Invoke-GitLabJobOperation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Export', 'Build', 'Deploy', 'Import', 'Compare', 'Test', 'ApplyConfig')][string]$Operation,
        [Parameter()][AllowEmptyString()][string]$SharedTemplateVersion = '',
        [Parameter()][AllowEmptyString()][string]$EnvironmentName = '',
        [Parameter()][AllowEmptyString()][string]$BranchName = '',
        [Parameter()][AllowEmptyString()][string]$DefaultBranchName = '',
        [Parameter()][AllowEmptyString()][string]$BuildId = '',
        [Parameter()][AllowEmptyString()][string]$CommitMessage = '',
        [Parameter()][AllowEmptyString()][string]$SourceDirectory = '',
        [Parameter()][AllowEmptyString()][string]$ArtifactsPath = '',
        [Parameter()][AllowEmptyString()][string]$TestFilter = ''
    )

    $ErrorActionPreference = 'Stop'
    if ([string]::IsNullOrWhiteSpace($SourceDirectory)) {
        $SourceDirectory = if (-not [string]::IsNullOrWhiteSpace($env:CI_PROJECT_DIR)) { $env:CI_PROJECT_DIR } else { (Get-Location).Path }
    }
    if ([string]::IsNullOrWhiteSpace($ArtifactsPath)) { $ArtifactsPath = Join-Path $SourceDirectory 'artifacts' }
    if ([string]::IsNullOrWhiteSpace($BranchName)) {
        $BranchName = if (-not [string]::IsNullOrWhiteSpace($env:ALM_BRANCH)) { $env:ALM_BRANCH } elseif (-not [string]::IsNullOrWhiteSpace($env:CI_COMMIT_REF_NAME)) { $env:CI_COMMIT_REF_NAME } else { 'main' }
    }
    if ([string]::IsNullOrWhiteSpace($DefaultBranchName)) {
        $DefaultBranchName = if (-not [string]::IsNullOrWhiteSpace($env:ALM_DEFAULT_BRANCH)) { $env:ALM_DEFAULT_BRANCH } elseif (-not [string]::IsNullOrWhiteSpace($env:CI_DEFAULT_BRANCH)) { $env:CI_DEFAULT_BRANCH } else { 'main' }
    }
    if ([string]::IsNullOrWhiteSpace($EnvironmentName)) {
        $EnvironmentName = if (-not [string]::IsNullOrWhiteSpace($env:ALM_ENVIRONMENT_NAME)) { $env:ALM_ENVIRONMENT_NAME } else { [string]$env:ALM_ENVIRONMENT }
    }
    if ([string]::IsNullOrWhiteSpace($BuildId)) { $BuildId = [string]$env:ALM_BUILD_ID }
    if ([string]::IsNullOrWhiteSpace($CommitMessage)) {
        $CommitMessage = if (-not [string]::IsNullOrWhiteSpace($env:ALM_COMMIT_MESSAGE)) { $env:ALM_COMMIT_MESSAGE } else { "ALM4Dataverse export for branch '$BranchName'" }
    }

    if (-not [string]::IsNullOrWhiteSpace($SharedTemplateVersion)) {
        $expectedVersion = Get-GitLabJobSharedTemplateVersion
        if ($SharedTemplateVersion -ne $expectedVersion) {
            throw "ALM4D_OUTDATED_WORKFLOW: This GitLab pipeline was generated for shared template version '$SharedTemplateVersion', but the ALM4Dataverse scripts it references require version '$expectedVersion'. Run APPLY-CONFIG or setup-gitlab.ps1 -ApplyConfig to regenerate .gitlab-ci.yml."
        }
    }

    # Export and BUILD reserve Git tags or content claims in the checked-out
    # repository, so configure push authentication and suppress the runner's
    # credential-store warning before any operation script runs.
    Set-GitLabJobGitAuthentication -RepositoryPath $SourceDirectory
    # GitLab-hosted Windows runners do not include Azure CLI. Deployment, import,
    # comparison, test and validation jobs use connect-az.ps1, so install the
    # configured infrastructure CLIs before any environment resolution runs.
    $connectsToAzure = $Operation -in @('Deploy', 'Compare', 'Import', 'Test') -or
        ($Operation -eq 'Build' -and -not [string]::IsNullOrWhiteSpace($EnvironmentName))
    if ($connectsToAzure -and
        -not [string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID) -and
        -not [string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID)) {
        Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'installdependencies.ps1') -Arguments @{ InfrastructureOnly = $true }
        if ([string]::Equals([string]$env:GITLAB_CI, 'true', [System.StringComparison]::OrdinalIgnoreCase) -and $IsWindows) {
            # Deploy can invoke an older artifact's connect-az.ps1; set the no-encryption
            # cache preference at job scope so both shared and artifact scripts sign in.
            $azCliCommand = Get-Command -Name 'az' -ErrorAction SilentlyContinue
            if ($azCliCommand) {
                & $azCliCommand.Source config set core.encrypt_token_cache=false --output none
                if ($LASTEXITCODE -ne 0) {
                    throw "Azure CLI could not disable token cache encryption (exit code $LASTEXITCODE)."
                }
            }
        }
    }
    $operationStatus = 'Failed'
    try {
        switch ($Operation) {
        'Export' {
            $exportEnvironment = if (-not [string]::IsNullOrWhiteSpace($EnvironmentName)) { $EnvironmentName } else { "Dev-$BranchName" }
            $null = Initialize-AlmGitLabFederatedTokenFile
            Resolve-AlmEnvironmentValues -ConfigRoot $SourceDirectory -RepositoryRoot $SourceDirectory -EnvironmentName $exportEnvironment | Out-Null
            $config = Get-AlmConfig -BaseDirectory $SourceDirectory -LogConfig:$false
            $requiresDataverse = Test-AlmRequiresDataverse -Config $config
            Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'installdependencies.ps1') -Arguments @{ ForPlaywrightTests = $true }
            if ($requiresDataverse -or -not [string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
                Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'connect.ps1') -Arguments @{ Url = $env:DATAVERSE_URL }
            }
            $exportStaging = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-export-staging-$([guid]::NewGuid().ToString('n'))"
            $exportTemp = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-export-temp-$([guid]::NewGuid().ToString('n'))"
            $null = New-Item -ItemType Directory -Path $exportStaging -Force
            $null = New-Item -ItemType Directory -Path $exportTemp -Force
            Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'export.ps1') -Arguments @{
                SourceDirectory = $SourceDirectory
                ArtifactStagingDirectory = $exportStaging
                TempDirectory = $exportTemp
                EnvironmentName = $exportEnvironment
                BranchName = $BranchName
                DefaultBranchName = $DefaultBranchName
            }
            $exportLogs = Join-Path $exportStaging 'export-logs'
            if (Test-Path -LiteralPath $exportLogs) {
                $targetLogs = Join-Path $SourceDirectory 'export-logs'
                if (Test-Path -LiteralPath $targetLogs) { Remove-Item -LiteralPath $targetLogs -Recurse -Force }
                Copy-Item -LiteralPath $exportLogs -Destination $targetLogs -Recurse -Force
            }
            $null = & git -C $SourceDirectory config user.email 'alm4dataverse@users.noreply.gitlab.com'
            $null = & git -C $SourceDirectory config user.name 'ALM4Dataverse export'
            # The job checkout contains the shared runtime clone in alm; never stage it
            # into the application repository. The push starts the generated BUILD job.
            $null = & git -C $SourceDirectory add -A -- . ':(exclude)playwright-report' ':(exclude)playwright-results' ':(exclude)export-logs' ':(exclude)alm4dataverse-summary.md' ':(exclude)alm'
            $null = & git -C $SourceDirectory add -A -- . ':(exclude)playwright-report' ':(exclude)playwright-results' ':(exclude)export-logs' ':(exclude)alm4dataverse-summary.md' ':(exclude)alm'
            $staged = @(& git -C $SourceDirectory diff --cached --name-only 2>&1)
            $pushed = $false
            $pushedSha = ''
            if (@($staged | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) {
                $commit = & git -C $SourceDirectory commit --quiet -m $CommitMessage 2>&1
                if ($LASTEXITCODE -ne 0) { throw "Could not commit exported changes: $($commit -join ' ')" }
                $push = & git -C $SourceDirectory push --quiet origin "HEAD:refs/heads/$BranchName" 2>&1
                if ($LASTEXITCODE -ne 0) { throw "Could not push exported changes to '$BranchName': $($push -join ' ')" }
                $pushedSha = (& git -C $SourceDirectory rev-parse HEAD).Trim()
                $pushed = $true
            }
            $operationStatus = 'Succeeded'
            Write-GitLabOperationSummary -OperationName 'EXPORT' -Status $operationStatus -Fields ([ordered]@{
                    'Environment' = $exportEnvironment
                    'Branch'      = $BranchName
                    'Result'      = if ($pushed) { "Committed and pushed $pushedSha" } else { 'No source changes were exported.' }
                    'Pipeline'    = if ($env:CI_PIPELINE_ID) { "[$($env:CI_PIPELINE_ID)]($($env:CI_PIPELINE_URL))" } else { '' }
                })
        }
        'Build' {
            $null = Initialize-AlmGitLabFederatedTokenFile
            if (-not [string]::IsNullOrWhiteSpace($EnvironmentName)) {
                Resolve-AlmEnvironmentValues -ConfigRoot $SourceDirectory -RepositoryRoot $SourceDirectory -EnvironmentName $EnvironmentName | Out-Null
            }
            Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'installdependencies.ps1') -Arguments @{ ForBuild = $true; ForPlaywrightTests = $true }
            if (-not [string]::IsNullOrWhiteSpace($EnvironmentName)) {
                Connect-GitLabJobEnvironment -ConfigRoot $SourceDirectory -Environment $EnvironmentName -SourceDirectory $SourceDirectory
            }
            if (Test-Path -LiteralPath $ArtifactsPath) {
                $existing = @(Get-ChildItem -LiteralPath $ArtifactsPath -Force -ErrorAction SilentlyContinue)
                if ($existing.Count -gt 0) { throw "BUILD staging directory is not empty: '$ArtifactsPath'. Inspect it before retrying." }
            }
            Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'build.ps1') -Arguments @{ SourceDirectory = $SourceDirectory; ArtifactStagingDirectory = $ArtifactsPath }
            $config = Get-AlmConfig -BaseDirectory $SourceDirectory -LogConfig:$false
            $runNumber = if (-not [string]::IsNullOrWhiteSpace($env:CI_PIPELINE_IID)) { $env:CI_PIPELINE_IID } else { '1' }
            $runId = if (-not [string]::IsNullOrWhiteSpace($env:CI_PIPELINE_ID)) { $env:CI_PIPELINE_ID } else { '1' }
            $sourceCommit = if (-not [string]::IsNullOrWhiteSpace($env:CI_COMMIT_SHA)) { $env:CI_COMMIT_SHA } else { (& git -C $SourceDirectory rev-parse HEAD).Trim() }
            $version = Resolve-AlmBuildVersion -Config $config -BranchName $BranchName -RunNumber $runNumber -Provider gitlab
            $null = Write-AlmBuildVersionInfo -ArtifactsPath $ArtifactsPath -BuildVersion $version -RunId $runId -SourceCommit $sourceCommit
            $buildValidation = Get-AlmBuildValidationConfiguration -Config $config -BranchName $BranchName
            if ($buildValidation.Enabled) {
                Invoke-GitLabBuildValidation -ConfigRoot $SourceDirectory -SourceDirectory $SourceDirectory -ArtifactsPath $ArtifactsPath -BuildValidation $buildValidation -BranchName $BranchName
            }
            $tagName = $version.TagName
            $releaseUrl = ''
            try {
                $null = New-GitLabTag -TagName $tagName -Ref $sourceCommit -Message "ALM4Dataverse BUILD $($version.Version)"
                $description = @(
                    "Build: $($version.Version)"
                    "Branch: $BranchName"
                    "Source commit: $sourceCommit"
                    "BUILD run: [$runId]($($env:CI_PIPELINE_URL))"
                    "Release tag: $tagName"
                    "<!-- alm4dataverse-build-branch:$([uri]::EscapeDataString($BranchName)) -->"
                ) -join "`n"
                $release = New-GitLabRelease -TagName $tagName -Name $version.Version -Description $description
                $releaseUrl = [string](Get-GitLabJobPropertyValue -InputObject $release -PropertyName '_links')
                if ($releaseUrl -is [System.Collections.IDictionary]) { $releaseUrl = [string](Get-GitLabJobPropertyValue -InputObject $releaseUrl -PropertyName 'self') }
            }
            catch {
                Write-AlmCiWarning "BUILD artifacts were created, but publishing the GitLab tag or release failed: $($_.Exception.Message)"
            }
            $operationStatus = 'Succeeded'
            Write-GitLabOperationSummary -OperationName 'BUILD' -Status $operationStatus -Fields ([ordered]@{
                    'Version'      = $version.Version
                    'Branch'       = $BranchName
                    'Source commit' = $sourceCommit
                    'Release tag'  = $tagName
                    'Pipeline'     = if ($env:CI_PIPELINE_ID) { "[$($env:CI_PIPELINE_ID)]($($env:CI_PIPELINE_URL))" } else { '' }
                })
        }
        'Deploy' {
            if ([string]::IsNullOrWhiteSpace($EnvironmentName)) { throw 'DEPLOY requires an environment name.' }
            $candidateDirectory = Join-Path $SourceDirectory 'artifacts'
            $candidate = Resolve-GitLabBuildArtifact -Branch $BranchName -PipelineId $BuildId -Destination $candidateDirectory
            # Deploy records the previous deployment pointer for its summary only and
            # does not need the old build artifacts; expired artifacts must not block a new deploy.
            $baseline = [pscustomobject]@{ State = 'NoDeploymentRecorded'; BuildId = ''; JobId = ''; Tag = ''; SourceCommit = '' }
            try {
                $baseline = Resolve-GitLabBaselineArtifact -Environment $EnvironmentName -Destination '' -MetadataOnly
            }
            catch {
                Write-AlmCiWarning "Could not read the previous deployment pointer for '$EnvironmentName': $($_.Exception.Message)"
                $baseline = [pscustomobject]@{ State = 'Unavailable'; BuildId = ''; JobId = ''; Tag = ''; SourceCommit = '' }
            }
            $artifactScripts = Join-Path $candidateDirectory 'alm/pipelines/scripts'
            if (-not (Test-Path -LiteralPath $artifactScripts -PathType Container)) { throw 'The selected BUILD artifact does not include alm/pipelines/scripts.' }
            Invoke-GitLabScriptFile -Path (Join-Path $artifactScripts 'installdependencies.ps1') -Arguments @{ ForPlaywrightTests = $true }
            $null = Initialize-AlmGitLabFederatedTokenFile
            Resolve-AlmEnvironmentValues -ConfigRoot $candidateDirectory -RepositoryRoot $SourceDirectory -EnvironmentName $EnvironmentName | Out-Null
            $validateScript = Join-Path $artifactScripts 'validate-deployment-inputs.ps1'
            if (Test-Path -LiteralPath $validateScript -PathType Leaf) {
                Invoke-GitLabScriptFile -Path $validateScript -Arguments @{ ConfigRoot = $candidateDirectory; EnvironmentUrl = [string]$env:DATAVERSE_URL; RequireServiceAccount = $true }
            }
            $connectAzScript = Join-Path $artifactScripts 'connect-az.ps1'
            if ((Test-Path -LiteralPath $connectAzScript -PathType Leaf) -and
                -not [string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID) -and
                -not [string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID) -and
                (-not [string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_SECRET) -or -not [string]::IsNullOrWhiteSpace($env:AZURE_FEDERATED_TOKEN_FILE))) {
                Invoke-GitLabScriptFile -Path $connectAzScript
            }
            $deployConfig = Get-AlmConfig -BaseDirectory $candidateDirectory -LogConfig:$false
            if ((Test-AlmRequiresDataverse -Config $deployConfig) -or -not [string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
                Invoke-GitLabScriptFile -Path (Join-Path $artifactScripts 'connect.ps1') -Arguments @{ Url = $env:DATAVERSE_URL }
            }
            Invoke-GitLabScriptFile -Path (Join-Path $artifactScripts 'deploy.ps1') -Arguments @{ ArtifactsPath = $candidateDirectory; Operation = 'DEPLOY' }
            $pointerMessage = @(
                "Build: $($candidate.Version)"
                "Branch: $BranchName"
                "Source commit: $($candidate.SourceCommit)"
                "BUILD run: $($candidate.PipelineId)"
                "Release tag: $($candidate.Tag)"
            ) -join "`n"
            $pointerRef = if (-not [string]::IsNullOrWhiteSpace($candidate.SourceCommit)) { $candidate.SourceCommit } elseif (-not [string]::IsNullOrWhiteSpace($env:CI_COMMIT_SHA)) { $env:CI_COMMIT_SHA } else { 'HEAD' }
            $null = New-GitLabTag -TagName (Get-GitLabDeploymentPointerTagName -Environment $EnvironmentName) -Ref $pointerRef -Message $pointerMessage
            $operationStatus = 'Succeeded'
            Write-GitLabOperationSummary -OperationName 'DEPLOY' -Status $operationStatus -Fields ([ordered]@{
                    'Environment'  = $EnvironmentName
                    'Branch'       = $BranchName
                    'Build'        = $candidate.Version
                    'BUILD run'    = $candidate.PipelineId
                    'Baseline'     = if ($baseline.State -eq 'Available') { $baseline.BuildId } elseif ($baseline.State -eq 'Unavailable') { 'Previous pointer unavailable' } else { 'No deployment recorded' }
                    'Pipeline'     = if ($env:CI_PIPELINE_ID) { "[$($env:CI_PIPELINE_ID)]($($env:CI_PIPELINE_URL))" } else { '' }
                })
        }
        'Import' {
            if ([string]::IsNullOrWhiteSpace($EnvironmentName)) { $EnvironmentName = "Dev-$BranchName" }
            $null = Initialize-AlmGitLabFederatedTokenFile
            Resolve-AlmEnvironmentValues -ConfigRoot $SourceDirectory -RepositoryRoot $SourceDirectory -EnvironmentName $EnvironmentName | Out-Null
            Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'installdependencies.ps1') -Arguments @{ ForBuild = $true; ForPlaywrightTests = $true }
            Connect-GitLabJobEnvironment -ConfigRoot $SourceDirectory -Environment $EnvironmentName -SourceDirectory $SourceDirectory -RequireServiceAccount
            $importStaging = Join-Path ([System.IO.Path]::GetTempPath()) "alm4dataverse-import-staging-$([guid]::NewGuid().ToString('n'))"
            $null = New-Item -ItemType Directory -Path $importStaging -Force
            Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'import.ps1') -Arguments @{ SourceDirectory = $SourceDirectory; ArtifactStagingDirectory = $importStaging }
            foreach ($folder in @('playwright-report', 'playwright-results')) {
                $sourceFolder = Join-Path $importStaging $folder
                if (Test-Path -LiteralPath $sourceFolder) {
                    $targetFolder = Join-Path $SourceDirectory $folder
                    if (Test-Path -LiteralPath $targetFolder) { Remove-Item -LiteralPath $targetFolder -Recurse -Force }
                    Copy-Item -LiteralPath $sourceFolder -Destination $targetFolder -Recurse -Force
                }
            }
            $operationStatus = 'Succeeded'
            Write-GitLabOperationSummary -OperationName 'IMPORT' -Status $operationStatus -Fields ([ordered]@{
                    'Environment' = $EnvironmentName
                    'Branch'      = $BranchName
                    'Pipeline'    = if ($env:CI_PIPELINE_ID) { "[$($env:CI_PIPELINE_ID)]($($env:CI_PIPELINE_URL))" } else { '' }
                })
        }
        'Compare' {
            if ([string]::IsNullOrWhiteSpace($EnvironmentName)) { throw 'COMPARE requires an environment name.' }
            $candidateDirectory = Join-Path $SourceDirectory 'artifacts'
            $candidate = Resolve-GitLabBuildArtifact -Branch $BranchName -PipelineId $BuildId -Destination $candidateDirectory
            $baselineDirectory = Join-Path $SourceDirectory 'baseline'
            $baseline = Resolve-GitLabBaselineArtifact -Environment $EnvironmentName -Destination $baselineDirectory
            $artifactScripts = Join-Path $candidateDirectory 'alm/pipelines/scripts'
            if (-not (Test-Path -LiteralPath $artifactScripts -PathType Container)) { throw 'The selected BUILD artifact does not include alm/pipelines/scripts.' }
            Invoke-GitLabScriptFile -Path (Join-Path $artifactScripts 'installdependencies.ps1')
            $null = Initialize-AlmGitLabFederatedTokenFile
            Resolve-AlmEnvironmentValues -ConfigRoot $candidateDirectory -RepositoryRoot $SourceDirectory -EnvironmentName $EnvironmentName | Out-Null
            $validateScript = Join-Path $artifactScripts 'validate-deployment-inputs.ps1'
            if (Test-Path -LiteralPath $validateScript -PathType Leaf) {
                Invoke-GitLabScriptFile -Path $validateScript -Arguments @{ ConfigRoot = $candidateDirectory; EnvironmentUrl = [string]$env:DATAVERSE_URL }
            }
            $connectAzScript = Join-Path $artifactScripts 'connect-az.ps1'
            if ((Test-Path -LiteralPath $connectAzScript -PathType Leaf) -and
                -not [string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_ID) -and
                -not [string]::IsNullOrWhiteSpace($env:AZURE_TENANT_ID) -and
                (-not [string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_SECRET) -or -not [string]::IsNullOrWhiteSpace($env:AZURE_FEDERATED_TOKEN_FILE))) {
                Invoke-GitLabScriptFile -Path $connectAzScript
            }
            $analysisConfig = Get-AlmConfig -BaseDirectory $candidateDirectory -LogConfig:$false
            if ((Test-AlmRequiresDataverse -Config $analysisConfig) -or -not [string]::IsNullOrWhiteSpace($env:DATAVERSE_URL)) {
                Invoke-GitLabScriptFile -Path (Join-Path $artifactScripts 'connect.ps1') -Arguments @{ Url = $env:DATAVERSE_URL }
            }
            $reportPath = Join-Path $SourceDirectory 'environment-analysis-report.json'
            $arguments = @{
                CandidateArtifactsPath = $candidateDirectory
                EnvironmentName        = $EnvironmentName
                BaselineBuildId        = $baseline.BuildId
                CandidateBuildId       = $candidate.PipelineId
                BaselineState          = $baseline.State
                ReportPath             = $reportPath
            }
            if ($baseline.State -eq 'Available') { $arguments['BaselineArtifactsPath'] = $baselineDirectory }
            Invoke-GitLabScriptFile -Path (Join-Path $artifactScripts 'analyze-environment.ps1') -Arguments $arguments
            $summaryPath = [System.IO.Path]::ChangeExtension($reportPath, '.md')
            if (Test-Path -LiteralPath $summaryPath -PathType Leaf) { Write-AlmCiSummaryFile -Path $summaryPath }
            $gateScript = Join-Path $artifactScripts 'assert-environment-analysis-drift.ps1'
            if (Test-Path -LiteralPath $gateScript -PathType Leaf) { Invoke-GitLabScriptFile -Path $gateScript -Arguments @{ ReportPath = $reportPath } }
            $operationStatus = 'Succeeded'
            Write-GitLabOperationSummary -OperationName 'COMPARE' -Status $operationStatus -Fields ([ordered]@{
                    'Environment' = $EnvironmentName
                    'Branch'      = $BranchName
                    'Candidate'   = $candidate.PipelineId
                    'Baseline'    = if ($baseline.State -eq 'Available') { $baseline.BuildId } else { 'No deployment recorded' }
                })
        }
        'Test' {
            $testEnvironment = if (-not [string]::IsNullOrWhiteSpace($EnvironmentName)) { $EnvironmentName } else { "Dev-$BranchName" }
            $null = Initialize-AlmGitLabFederatedTokenFile
            Resolve-AlmEnvironmentValues -ConfigRoot $SourceDirectory -RepositoryRoot $SourceDirectory -EnvironmentName $testEnvironment | Out-Null
            Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'installdependencies.ps1') -Arguments @{ ForPlaywrightTests = $true }
            Connect-GitLabJobEnvironment -ConfigRoot $SourceDirectory -Environment $testEnvironment -SourceDirectory $SourceDirectory
            Invoke-GitLabScriptFile -Path (Join-Path $PSScriptRoot 'run-playwright-tests.ps1') -Arguments @{
                BaseDirectory = $SourceDirectory
                Stage = 'standalone'
                EnvironmentName = $testEnvironment
                BaseUrl = [string]$env:DATAVERSE_URL
                TestFilter = $TestFilter
            }
            $operationStatus = 'Succeeded'
            Write-GitLabOperationSummary -OperationName 'TEST' -Status $operationStatus -Fields ([ordered]@{
                    'Environment' = $testEnvironment
                    'Branch'      = $BranchName
                })
        }
        'ApplyConfig' {
            $setupScript = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'setup-gitlab.ps1'
            if (-not (Test-Path -LiteralPath $setupScript -PathType Leaf)) {
                $setupScript = Join-Path $SourceDirectory 'alm/setup-gitlab.ps1'
            }
            if (-not (Test-Path -LiteralPath $setupScript -PathType Leaf)) { throw 'setup-gitlab.ps1 was not found in the shared ALM4Dataverse checkout.' }
            $token = Get-GitLabJobToken
            $projectPath = if (-not [string]::IsNullOrWhiteSpace($env:CI_PROJECT_PATH)) { $env:CI_PROJECT_PATH } else { [string]$env:CI_PROJECT_ID }
            Invoke-GitLabScriptFile -Path $setupScript -Arguments @{
                ApplyConfig = $true
                RepositoryFullName = $projectPath
                AccessToken = $token
                ALM4DataverseRef = [string]$env:ALM_SHARED_REF
                Commit = $true
            }
            $operationStatus = 'Succeeded'
            Write-GitLabOperationSummary -OperationName 'APPLY-CONFIG' -Status $operationStatus -Fields ([ordered]@{
                    'Project' = $projectPath
                    'Ref'     = [string]$env:ALM_SHARED_REF
                })
        }
    }
}
catch {
    $operationStatus = 'Failed'
    Write-AlmCiError $_.Exception.Message
    Write-GitLabOperationSummary -OperationName $Operation.ToUpperInvariant() -Status $operationStatus -Fields ([ordered]@{
            'Environment' = $EnvironmentName
            'Branch'      = $BranchName
            'Error'       = $_.Exception.Message
        })
    throw
    }
    finally {
        Clear-AlmGitLabFederatedTokenFile
    }
}

if ($env:ALM_GITLAB_JOB_SKIP_MAIN -ne 'true') {
    Invoke-GitLabJobOperation `
        -Operation $Operation `
        -SharedTemplateVersion $SharedTemplateVersion `
        -EnvironmentName $EnvironmentName `
        -BranchName $BranchName `
        -DefaultBranchName $DefaultBranchName `
        -BuildId $BuildId `
        -CommitMessage $CommitMessage `
        -SourceDirectory $SourceDirectory `
        -ArtifactsPath $ArtifactsPath `
        -TestFilter $TestFilter
}
