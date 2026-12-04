<#
.SYNOPSIS
Opens guided ALM4Dataverse setup for this application repository.
.DESCRIPTION
Reads the configuration on origin's default branch and runs setup from the shared
repository and ref specified there. Git must be installed and able to read both
repositories. Does not change the local working copy or fall back to a newer release.
.PARAMETER ApplyConfig
Regenerates caller files from committed configuration without provisioning resources.
.PARAMETER PreviewOnly
With ApplyConfig, reviews generated changes without publishing.
.PARAMETER Console
Uses the terminal menu instead of the browser wizard.
.PARAMETER RepositoryPath
Path to the application clone. Defaults to the directory containing this script.
#>
[CmdletBinding()]
param(
    [switch]$ApplyConfig,
    [switch]$PreviewOnly,
    [switch]$Console,
    [string]$RepositoryPath = $PSScriptRoot
)

$ErrorActionPreference = 'Stop'
if ($PreviewOnly -and -not $ApplyConfig) {
    throw 'PreviewOnly requires ApplyConfig.'
}
$git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $git) {
    throw 'Install Git and make it available on PATH, then run this script again.'
}

function Invoke-LauncherGit {
    param([string]$Operation, [string[]]$Arguments)

    $PSNativeCommandUseErrorActionPreference = $false
    & $git @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Could not $Operation (Git exit code $LASTEXITCODE). Check the repository, ref and your Git access, then try again."
    }
}

$origin = Invoke-LauncherGit 'read the application origin' @('-C', $RepositoryPath, 'config', '--get', 'remote.origin.url')
$target = @{}
$gitHub = $origin -match '^(?<transport>https://|ssh://git@|git@)github\.com[:/](?<owner>[a-z0-9][a-z0-9-]*)/(?<repo>[\w.-]+?)(?:\.git)?/?$'
if ($gitHub) {
    $transport = $Matches.transport
    $target.RepositoryFullName = "$($Matches.owner)/$($Matches.repo)"
    $applicationUrl = $origin
    $entrypoint = 'setup-github.ps1'
}
elseif (
    $origin -match '^https://(?:[^@/:\s]+@)?(?<host>dev\.azure\.com)/(?<org>[\w-]+)/(?<project>[^/#?\s]+)/_git/(?<repo>[^/#?\s]+)/?$' -or
    $origin -match '^https://(?:[^@/:\s]+@)?(?<org>[\w-]+)\.(?<host>visualstudio\.com)/(?<project>[^/#?\s]+)/_git/(?<repo>[^/#?\s]+)/?$' -or
    $origin -match '^(?:ssh://)?git@(?<host>ssh\.dev\.azure\.com)[:/]v3/(?<org>[\w-]+)/(?<project>[^/#?\s]+)/(?<repo>[^/#?\s]+)/?$'
) {
    $target.OrganizationName = $Matches.org
    $target.ProjectName = [uri]::UnescapeDataString($Matches.project)
    $target.RepositoryName = [uri]::UnescapeDataString($Matches.repo)
    $projectPath = [uri]::EscapeDataString($target.ProjectName)
    $applicationRepoPath = [uri]::EscapeDataString($target.RepositoryName)
    $remotePrefix = switch ($Matches.host) {
        'dev.azure.com' { "https://dev.azure.com/$($target.OrganizationName)/$projectPath/_git/" }
        'visualstudio.com' { "https://$($target.OrganizationName).visualstudio.com/$projectPath/_git/" }
        'ssh.dev.azure.com' { "git@ssh.dev.azure.com:v3/$($target.OrganizationName)/$projectPath/" }
    }
    $applicationUrl = "$remotePrefix$applicationRepoPath"
    $entrypoint = 'setup-azdo.ps1'
}
else {
    throw 'Run this script from a clone with a GitHub.com or Azure DevOps Services origin. Set origin to the application repository, then try again.'
}

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "alm-edit-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $tempRoot | Out-Null
try {
    # Setup reads the remote default branch too. A local edit or stale checkout must
    # not select different executable setup code from the configuration it will edit.
    $application = Join-Path $tempRoot 'application'
    $shared = Join-Path $tempRoot 'shared'
    Invoke-LauncherGit 'initialize a temporary application repository' @('init', '--quiet', $application)
    Invoke-LauncherGit 'read the default branch of the application repository' @('-C', $application, 'fetch', '--quiet', '--depth=1', '--no-tags', '--', $applicationUrl, 'HEAD')
    Invoke-LauncherGit 'read alm-config.psd1 from the application default branch' @('-C', $application, 'checkout', 'FETCH_HEAD', '--', 'alm-config.psd1')
    try {
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $application 'alm-config.psd1')
    }
    catch {
        throw "Could not read the committed alm-config.psd1 on the application default branch: $($_.Exception.Message)"
    }
    $repository = $config['repository']
    $ref = $config['ref']
    $provider = if ($gitHub) { 'GitHub' } else { 'azDO' }
    if ($config['provider'] -ne $provider -or $repository -isnot [string] -or $ref -isnot [string] -or [string]::IsNullOrWhiteSpace($ref)) {
        throw "The committed alm-config.psd1 must specify provider '$provider', a shared repository and a ref. Use guided setup to finish configuring this repository."
    }

    if ($gitHub) {
        if ($repository -notmatch '^[a-z0-9][a-z0-9-]*/(?!\.{1,2}$)[\w.-]+$') {
            throw 'The shared GitHub repository in alm-config.psd1 must use owner/repository format.'
        }
        $separator = if ($transport -eq 'git@') { ':' } else { '/' }
        $sharedUrl = "${transport}github.com$separator$repository.git"
    }
    else {
        if ($repository -match '[/\\]' -or $repository -in @('', '.', '..') -or [string]::IsNullOrWhiteSpace($repository)) {
            throw 'Specify the shared Azure DevOps repository by name in alm-config.psd1. It must be in the application project.'
        }
        $sharedUrl = "$remotePrefix$([uri]::EscapeDataString($repository))"
    }

    if (-not $gitHub -and $ref.StartsWith('refs/')) {
        throw 'Specify the Azure DevOps shared branch name in alm-config.psd1 without a refs/heads/ prefix.'
    }
    $commitRef = $gitHub -and $ref -match '^[a-f0-9]{40}$'
    if (-not $commitRef) {
        $branchRef = if ($ref.StartsWith('refs/')) { $ref } else { "refs/heads/$ref" }
        if ($branchRef -cnotmatch '^refs/(heads|tags)/' -or $ref.StartsWith('-')) {
            throw "Invalid shared ref '$ref'. Use a Git branch, tag or full commit SHA."
        }
        Invoke-LauncherGit "validate shared ref '$ref'" @('check-ref-format', $branchRef)
        if ($gitHub -and -not $ref.StartsWith('refs/')) {
            # GitHub Actions resolves an unqualified tag before a same-named branch.
            $tagRef = "refs/tags/$ref"
            $tags = Invoke-LauncherGit "look up tag '$ref'" @('ls-remote', '--refs', '--', $sharedUrl, $tagRef)
            if ($tags) { $branchRef = $tagRef }
        }
    }

    Write-Host "Loading $provider setup from $repository@$ref ..."
    Invoke-LauncherGit 'initialize a temporary shared repository' @('init', '--quiet', $shared)
    Invoke-LauncherGit 'record the shared repository origin' @('-C', $shared, 'remote', 'add', 'origin', $sharedUrl)
    $refspec = if ($commitRef) { $ref } else { "${branchRef}:$branchRef" }
    Invoke-LauncherGit "fetch '$ref' from '$repository'" @('-C', $shared, 'fetch', '--quiet', '--no-tags', '--update-head-ok', 'origin', $refspec)
    Invoke-LauncherGit "check out '$ref' from '$repository'" @('-C', $shared, 'checkout', '--quiet', '--detach', 'FETCH_HEAD')
    $commit = Invoke-LauncherGit 'identify the shared setup commit' @('-C', $shared, 'rev-parse', 'HEAD')
    $setupPath = Join-Path $shared $entrypoint
    if (-not (Test-Path -LiteralPath $setupPath -PathType Leaf)) {
        throw "Shared repository '$repository' at '$ref' does not contain $entrypoint. Check the configured source."
    }

    Write-Host "Running $entrypoint from $repository@$ref ($commit)."
    $setupArguments = @{ ALM4DataverseRef = $ref }
    foreach ($name in @('ApplyConfig', 'PreviewOnly', 'Console')) {
        if ($PSBoundParameters.ContainsKey($name)) {
            $setupArguments[$name] = $PSBoundParameters[$name]
        }
    }
    $parseErrors = $null
    $setupAst = [System.Management.Automation.Language.Parser]::ParseFile($setupPath, [ref]$null, [ref]$parseErrors)
    if ($parseErrors) {
        throw "Could not parse $entrypoint from '$repository' at '$ref': $($parseErrors[0].Message)"
    }
    if ($setupAst.ParamBlock.Parameters.Name.VariablePath.UserPath -contains 'ConfiguredSharedRepository') {
        $setupArguments.ConfiguredSharedRepository = $repository
        foreach ($name in $target.Keys) {
            $setupArguments[$name] = $target[$name]
        }
    }
    else {
        Write-Warning 'This setup version cannot preselect the application. In the wizard, configure the existing application repository you cloned and leave the shared repository unchanged.'
    }
    & $setupPath @setupArguments
}
finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
}
