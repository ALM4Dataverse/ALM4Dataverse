<#
.SYNOPSIS
Starts the ALM4Dataverse CLI for this application repository.
.DESCRIPTION
Reads alm-config.psd1 from origin's default branch, fetches the configured shared
repository version, and runs the alm4d CLI from that exact shared checkout. The
application checkout is supplied as the default local target, so commands such as
`./alm4d.ps1 setup`, `./alm4d.ps1 change-set plan ...` and `./alm4d.ps1 help` work
without repeating a target.
With no arguments it prints the CLI help message. It does not change the local
working copy or fall back to a newer shared release. Git must be installed and able
to read both repositories.
.EXAMPLE
./alm4d.ps1
Prints the CLI help message.
.EXAMPLE
./alm4d.ps1 setup
Opens guided setup for the application's configured shared version.
.EXAMPLE
./alm4d.ps1 setup --apply-config --preview
Reviews caller regeneration from committed configuration without publishing.
#>

$ErrorActionPreference = 'Stop'
$forwardedArguments = [System.Collections.Generic.List[string]]::new()
$repositoryPath = $PSScriptRoot
for ($argumentIndex = 0; $argumentIndex -lt @($args).Count; $argumentIndex++) {
    $argument = [string]$args[$argumentIndex]
    if ($argument -in @('-RepositoryPath', '--repository-path')) {
        if ($argumentIndex + 1 -ge @($args).Count) {
            throw 'RepositoryPath requires a path to the application clone.'
        }
        $repositoryPath = [string]$args[++$argumentIndex]
        continue
    }
    $forwardedArguments.Add($argument)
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

$origin = Invoke-LauncherGit 'read the application origin' @('-C', $repositoryPath, 'config', '--get', 'remote.origin.url')
$gitHub = $origin -match '^(?<transport>https://|ssh://git@|git@)github\.com[:/](?<owner>[a-z0-9][a-z0-9-]*)/(?<repo>[\w.-]+?)(?:\.git)?/?$'
$gitLabBaseUrl = ''
foreach ($gitLabUrlVariable in @('ALM_GITLAB_URL', 'GITLAB_URL', 'CI_SERVER_URL')) {
    $gitLabUrlValue = [Environment]::GetEnvironmentVariable($gitLabUrlVariable)
    if (-not [string]::IsNullOrWhiteSpace($gitLabUrlValue)) {
        $gitLabBaseUrl = $gitLabUrlValue.Trim().TrimEnd('/')
        break
    }
}
if (-not $gitLabBaseUrl) { $gitLabBaseUrl = 'https://gitlab.com' }
$gitLabHost = ([uri]$gitLabBaseUrl).Host
$gitLab = $false
$gitLabTransport = ''
if (-not $gitHub -and -not [string]::IsNullOrWhiteSpace($gitLabHost)) {
    $gitLabPattern = '^(?<transport>https://|ssh://git@|git@)(?:[^@/:\s]+@)?' + [regex]::Escape($gitLabHost) + '[:/](?<path>[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+?)(?:\.git)?/?$'
    $gitLabMatch = [regex]::Match($origin, $gitLabPattern)
    if ($gitLabMatch.Success) {
        $gitLab = $true
        $gitLabTransport = [string]$gitLabMatch.Groups['transport'].Value
        $applicationUrl = $origin
    }
}
if ($gitHub) {
    $transport = $Matches.transport
    $applicationUrl = $origin
} elseif ($gitLab) {
    $applicationUrl = $origin
} elseif (
    $origin -match '^https://(?:[^@/:\s]+@)?(?<host>dev\.azure\.com)/(?<org>[\w-]+)/(?<project>[^/#?\s]+)/_git/(?<repo>[^/#?\s]+)/?$' -or
    $origin -match '^https://(?:[^@/:\s]+@)?(?<org>[\w-]+)\.(?<host>visualstudio\.com)/(?<project>[^/#?\s]+)/_git/(?<repo>[^/#?\s]+)/?$' -or
    $origin -match '^(?:ssh://)?git@(?<host>ssh\.dev\.azure\.com)[:/]v3/(?<org>[\w-]+)/(?<project>[^/#?\s]+)/(?<repo>[^/#?\s]+)/?$'
) {
    $organization = $Matches.org
    $projectName = [uri]::UnescapeDataString($Matches.project)
    $repoName = [uri]::UnescapeDataString($Matches.repo)
    $projectPath = [uri]::EscapeDataString($projectName)
    $applicationRepoPath = [uri]::EscapeDataString($repoName)
    $remotePrefix = switch ($Matches.host) {
        'dev.azure.com' { "https://dev.azure.com/$organization/$projectPath/_git/" }
        'visualstudio.com' { "https://$organization.visualstudio.com/$projectPath/_git/" }
        'ssh.dev.azure.com' { "git@ssh.dev.azure.com:v3/$organization/$projectPath/" }
    }
    $applicationUrl = "$remotePrefix$applicationRepoPath"
} else {
    throw 'Run this script from a clone with a GitHub.com, Azure DevOps Services or configured GitLab origin. Set origin to the application repository and, for a self-hosted GitLab instance, set ALM_GITLAB_URL or GITLAB_URL, then try again.'
}

$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "alm-cli-$([guid]::NewGuid().ToString('N'))"
$null = New-Item -ItemType Directory -Path $tempRoot
$exitCode = 0
try {
    # The CLI and the configuration it reads must come from the same committed shared
    # source. Read the application default branch too, so a stale local checkout or
    # uncommitted config cannot select different executable code.
    $application = Join-Path $tempRoot 'application'
    $shared = Join-Path $tempRoot 'shared'
    Invoke-LauncherGit 'initialize a temporary application repository' @('init', '--quiet', $application)
    Invoke-LauncherGit 'read the default branch of the application repository' @('-C', $application, 'fetch', '--quiet', '--depth=1', '--no-tags', '--', $applicationUrl, 'HEAD')
    Invoke-LauncherGit 'read alm-config.psd1 from the application default branch' @('-C', $application, 'checkout', 'FETCH_HEAD', '--', 'alm-config.psd1')
    $templatePaths = @(& $git -C $application ls-tree -r --name-only FETCH_HEAD -- .github/workflows pipelines .gitlab-ci.yml .gitlab-ci.yaml 2>$null | Where-Object { $_ -match '\.(yml|yaml)$' })
    foreach ($templatePath in $templatePaths) {
        Invoke-LauncherGit "read $templatePath from the application default branch" @('-C', $application, 'checkout', 'FETCH_HEAD', '--', [string]$templatePath)
    }
    try {
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $application 'alm-config.psd1')
    }
    catch {
        throw "Could not read the committed alm-config.psd1 on the application default branch: $($_.Exception.Message)"
    }
    $repository = $config['repository']
    $ref = $config['ref']
    $provider = if ($gitHub) { 'GitHub' } elseif ($gitLab) { 'GitLab' } else { 'azDO' }
    if ($config['provider'] -ne $provider -or $repository -isnot [string] -or $ref -isnot [string] -or [string]::IsNullOrWhiteSpace($ref)) {
        throw "The committed alm-config.psd1 must specify provider '$provider', a shared repository and a ref. Use the released setup script once to finish configuring this repository."
    }

    if ($gitHub) {
        if ($repository -notmatch '^[a-z0-9][a-z0-9-]*/(?!\.{1,2}$)[\w.-]+$') {
            throw 'The shared GitHub repository in alm-config.psd1 must use owner/repository format.'
        }
        $separator = if ($transport -eq 'git@') { ':' } else { '/' }
        $sharedUrl = "${transport}github.com$separator$repository.git"
    }
    elseif ($gitLab) {
        if ($repository -notmatch '^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$') {
            throw 'The shared GitLab project in alm-config.psd1 must use group/project format, including nested groups.'
        }
        if ($gitLabTransport -eq 'https://') {
            $sharedUrl = "$gitLabBaseUrl/$repository.git"
        }
        elseif ($gitLabTransport -eq 'ssh://git@') {
            $sharedUrl = "ssh://git@$gitLabHost/$repository.git"
        }
        else {
            $sharedUrl = "git@$gitLabHost`:$repository.git"
        }
    }
    else {
        if ($repository -match '[/\\]' -or $repository -in @('', '.', '..') -or [string]::IsNullOrWhiteSpace($repository)) {
            throw 'Specify the shared Azure DevOps repository by name in alm-config.psd1. It must be in the application project.'
        }
        $sharedUrl = "$remotePrefix$([uri]::EscapeDataString($repository))"
    }

    $commitRef = $ref -match '^[a-f0-9]{40}$'
    if (-not $commitRef) {
        $branchRef = if ($ref.StartsWith('refs/')) { $ref } else { "refs/heads/$ref" }
        if ($branchRef -cnotmatch '^refs/(heads|tags)/' -or $ref.StartsWith('-')) {
            throw "Invalid ALM4Dataverse version '$ref'. Use a branch, release tag or full commit SHA."
        }
        Invoke-LauncherGit "validate ALM4Dataverse version '$ref'" @('check-ref-format', $branchRef)
        if (($gitHub -or $gitLab) -and -not $ref.StartsWith('refs/')) {
            # GitHub Actions and the generated GitLab pipeline resolve an unqualified tag before a same-named branch.
            $tagRef = "refs/tags/$ref"
            $tags = Invoke-LauncherGit "look up tag '$ref'" @('ls-remote', '--refs', '--', $sharedUrl, $tagRef)
            if ($tags) { $branchRef = $tagRef }
        }
    }

    Invoke-LauncherGit 'initialize a temporary shared repository' @('init', '--quiet', $shared)
    Invoke-LauncherGit 'record the shared repository origin' @('-C', $shared, 'remote', 'add', 'origin', $sharedUrl)
    $refspec = if ($commitRef) { $ref } else { "${branchRef}:$branchRef" }
    Invoke-LauncherGit "fetch '$ref' from '$repository'" @('-C', $shared, 'fetch', '--quiet', '--no-tags', '--update-head-ok', 'origin', $refspec)
    Invoke-LauncherGit "check out '$ref' from '$repository'" @('-C', $shared, 'checkout', '--quiet', '--detach', 'FETCH_HEAD')
    $cliPath = Join-Path $shared 'cli/bin/alm4d.ps1'
    if (-not (Test-Path -LiteralPath $cliPath -PathType Leaf)) {
        throw "Shared repository '$repository' at '$ref' does not contain cli/bin/alm4d.ps1. Update the shared ALM4Dataverse version, then try again."
    }

    $cliArguments = [System.Collections.Generic.List[string]]::new()
    foreach ($argument in $forwardedArguments) { $cliArguments.Add($argument) }
    $hasExplicitTarget = @($forwardedArguments | Where-Object { $_ -in @('--local', '--github', '--azdo', '--gitlab', '--context') -or $_ -like '--local=*' -or $_ -like '--github=*' -or $_ -like '--azdo=*' -or $_ -like '--gitlab=*' -or $_ -like '--context=*' }).Count -gt 0
    if (-not $hasExplicitTarget) {
        $cliArguments.Add('--local')
        $cliArguments.Add($repositoryPath)
        $cliArguments.Add('--config-source')
        $cliArguments.Add((Join-Path $application 'alm-config.psd1'))
    }

    $cliArgumentArray = $cliArguments.ToArray()
    $previousNoExit = $env:ALM4D_LAUNCHER_NO_EXIT
    $env:ALM4D_LAUNCHER_NO_EXIT = '1'
    try {
        $cliResult = @(& $cliPath @cliArgumentArray)
        if ($cliResult.Count -gt 0 -and $cliResult[-1] -is [int]) {
            $exitCode = [int]$cliResult[-1]
            $cliLines = if ($cliResult.Count -gt 1) { @($cliResult[0..($cliResult.Count - 2)]) } else { @() }
        }
        else {
            $cliLines = @($cliResult)
            $exitCode = if ($LASTEXITCODE) { [int]$LASTEXITCODE } else { 0 }
        }
        foreach ($line in $cliLines) { Write-Output $line }
    }
    finally {
        if ($null -eq $previousNoExit) { Remove-Item Env:\ALM4D_LAUNCHER_NO_EXIT -ErrorAction SilentlyContinue }
        else { $env:ALM4D_LAUNCHER_NO_EXIT = [string]$previousNoExit }
    }
}
finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
if ($exitCode -ne 0) { exit $exitCode }
