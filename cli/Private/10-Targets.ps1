$script:Alm4dEphemeralPaths = [System.Collections.Generic.List[string]]::new()
$script:Alm4dGitAuthPaths = [System.Collections.Generic.List[string]]::new()

function Get-Alm4dGitLabBaseUrl {
    <#
    .SYNOPSIS
        Returns the GitLab instance base URL used for repository and API operations.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    foreach ($name in @('ALM_GITLAB_URL', 'GITLAB_URL', 'CI_SERVER_URL')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim().TrimEnd('/') }
    }
    return 'https://gitlab.com'
}

function Get-Alm4dTargetDescriptor {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][hashtable]$Global,
        [Parameter(Mandatory)][string]$StateDir
    )

    $selectors = @()
    if ($Global.Local) { $selectors += 'local' }
    if ($Global.GitHub) { $selectors += 'github' }
    if ($Global.AzDo) { $selectors += 'azdo' }
    if ($Global.GitLab) { $selectors += 'gitlab' }
    if ($Global.Context) { $selectors += 'context' }
    if ($selectors.Count -eq 0) {
        Stop-Alm4d -ExitCode 2 -Code 'target_required' -Message 'A target is required.' -Hint 'Pass --local <path>, --github <owner>/<repo>, --azdo <org>/<project>/<repo>, --gitlab <group>/<project> or --context <name>.'
    }
    if ($selectors.Count -gt 1) {
        Stop-Alm4d -ExitCode 2 -Code 'multiple_targets' -Message 'Specify only one target selector.' -Hint 'Choose one of --local, --github, --azdo, --gitlab or --context.'
    }

    if ($Global.Context) {
        $contexts = Get-Alm4dContexts -StateDir $StateDir
        $name = [string]$Global.Context
        $match = $null
        foreach ($key in $contexts.Keys) {
            if ([string]$key -ieq $name) { $match = $contexts[$key]; break }
        }
        if ($null -eq $match) {
            Stop-Alm4d -ExitCode 4 -Code 'context_not_found' -Message "Context '$name' does not exist." -Hint 'Run alm4d context list to see saved targets.'
        }
        $descriptor = @{
            Mode = [string]$match['mode']; Provider = [string]$match['provider']
            Path = [string]$match['path']; Repository = [string]$match['repository']
            Owner = [string]$match['owner']; RepoName = [string]$match['repoName']
            Organization = [string]$match['organization']; Project = [string]$match['project']
            Ref = if ($Global.Ref) { [string]$Global.Ref } else { [string]$match['ref'] }
            ConfigSource = [string]$Global.ConfigSource
            ContextName = $name
        }
        return $descriptor
    }

    if ($Global.Local) {
        return @{ Mode = 'Local'; Provider = ''; Path = [System.IO.Path]::GetFullPath([string]$Global.Local); Repository = ''; Owner = ''; RepoName = ''; Organization = ''; Project = ''; Ref = ''; ConfigSource = [string]$Global.ConfigSource; ContextName = '' }
    }
    if ($Global.GitHub) {
        $full = [string]$Global.GitHub
        if ($full -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_target' -Message "GitHub target '$full' must use owner/repository format."
        }
        if ($Global.ConfigSource) {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message '--config-source is supported only with local targets.'
        }
        $parts = $full.Split('/', 2)
        return @{ Mode = 'GitHub'; Provider = 'GitHub'; Path = ''; Repository = "$($parts[0])/$($parts[1])"; Owner = $parts[0]; RepoName = $parts[1]; Organization = $parts[0]; Project = ''; Ref = [string]$Global.Ref; ConfigSource = ''; ContextName = '' }
    }
    if ($Global.GitLab) {
        $full = ([string]$Global.GitLab).Trim().Trim('/')
        if ($full -notmatch '^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$') {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_target' -Message "GitLab target '$full' must use group/project format, including nested groups."
        }
        if ($Global.ConfigSource) {
            Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message '--config-source is supported only with local targets.'
        }
        $parts = @($full.Split('/'))
        $projectName = $parts[-1]
        $groupPath = ($parts[0..($parts.Count - 2)] -join '/')
        return @{ Mode = 'GitLab'; Provider = 'GitLab'; Path = ''; Repository = $full; Owner = $groupPath; RepoName = $projectName; Organization = $groupPath; Project = ''; Ref = [string]$Global.Ref; ConfigSource = ''; ContextName = '' }
    }
    $parts = @(([string]$Global.AzDo).Split('/'))
    if ($parts.Count -ne 3 -or @($parts | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_target' -Message "Azure DevOps target '$($Global.AzDo)' must use organization/project/repository format."
    }
    if ($Global.ConfigSource) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_option' -Message '--config-source is supported only with local targets.'
    }
    return @{ Mode = 'AzDo'; Provider = 'azDO'; Path = ''; Repository = "$($parts[0])/$($parts[1])/$($parts[2])"; Owner = ''; RepoName = $parts[2]; Organization = $parts[0]; Project = $parts[1]; Ref = [string]$Global.Ref; ConfigSource = ''; ContextName = '' }
}

function Get-Alm4dProviderFromGitUrl {
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return @{} }
    $gitLabBase = Get-Alm4dGitLabBaseUrl
    $gitLabHost = ([uri]$gitLabBase).Host
    $escapedHost = [regex]::Escape($gitLabHost)
    $match = [regex]::Match($Url, "(?i)(?:https?://|ssh://)?(?:[^/@]+@)?${escapedHost}[:/](?<path>[^/]+(?:/[^/]+)+?)(?:\.git)?/?$")
    if ($match.Success) {
        $projectPath = ($match.Groups['path'].Value -replace '\.git$', '').Trim('/')
        $parts = @($projectPath.Split('/'))
        if ($parts.Count -ge 2) {
            $projectName = $parts[-1]
            $groupPath = ($parts[0..($parts.Count - 2)] -join '/')
            return @{ Provider = 'GitLab'; Owner = $groupPath; Repository = $projectPath; RepoName = $projectName; Organization = $groupPath; Project = '' }
        }
    }
    $match = [regex]::Match($Url, '(?i)github\.com[:/](?<owner>[^/]+)/(?<repo>[^/]+?)(?:\.git)?/?$')
    if ($match.Success) {
        return @{ Provider = 'GitHub'; Owner = $match.Groups['owner'].Value; Repository = "$($match.Groups['owner'].Value)/$($match.Groups['repo'].Value)"; RepoName = $match.Groups['repo'].Value; Organization = $match.Groups['owner'].Value; Project = '' }
    }
    $match = [regex]::Match($Url, '(?i)dev\.azure\.com/(?<org>[^/]+)/(?<project>[^/]+)/_git/(?<repo>[^/]+?)(?:\.git)?/?$')
    if ($match.Success) {
        return @{ Provider = 'azDO'; Owner = ''; Repository = "$($match.Groups['org'].Value)/$($match.Groups['project'].Value)/$($match.Groups['repo'].Value)"; RepoName = $match.Groups['repo'].Value; Organization = $match.Groups['org'].Value; Project = $match.Groups['project'].Value }
    }
    $match = [regex]::Match($Url, '(?i)(?:ssh://)?(?:[^/@]+@)?ssh\.dev\.azure\.com(?::|/)v3/(?<org>[^/]+)/(?<project>[^/]+)/(?<repo>[^/]+?)(?:\.git)?/?$')
    if ($match.Success) {
        $organization = $match.Groups['org'].Value
        $projectName = [uri]::UnescapeDataString($match.Groups['project'].Value)
        $repositoryName = [uri]::UnescapeDataString($match.Groups['repo'].Value)
        return @{ Provider = 'azDO'; Owner = ''; Repository = "$organization/$projectName/$repositoryName"; RepoName = $repositoryName; Organization = $organization; Project = $projectName }
    }
    $match = [regex]::Match($Url, '(?i)(?<org>[^/@]+)@dev\.azure\.com[:/](?:v3/)?(?<project>[^/]+)/(?<repo>[^/]+?)(?:\.git)?/?$')
    if ($match.Success) {
        return @{ Provider = 'azDO'; Owner = ''; Repository = "$($match.Groups['org'].Value)/$($match.Groups['project'].Value)/$($match.Groups['repo'].Value)"; RepoName = $match.Groups['repo'].Value; Organization = $match.Groups['org'].Value; Project = $match.Groups['project'].Value }
    }
    return @{}
}

function Get-Alm4dAzureDevOpsRepositoryUrl {
    <#
    .SYNOPSIS
        Builds an Azure DevOps Git repository URL with percent-encoded path segments.
    .DESCRIPTION
        Organization, project and repository are raw names, not values that are already
        percent-encoded. Each path segment is encoded once, so a project named
        "ALM Project" becomes "ALM%20Project" and Git can clone the repository.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$Repository
    )

    return "https://dev.azure.com/$([uri]::EscapeDataString($Organization))/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString($Repository))"
}

function Get-Alm4dRepositoryUrl {
    param([Parameter(Mandatory)][hashtable]$Descriptor)
    if ($Descriptor.Mode -eq 'GitHub') {
        return "https://github.com/$($Descriptor.Owner)/$($Descriptor.RepoName).git"
    }
    if ($Descriptor.Mode -eq 'AzDo') {
        return Get-Alm4dAzureDevOpsRepositoryUrl -Organization $Descriptor.Organization -Project $Descriptor.Project -Repository $Descriptor.RepoName
    }
    if ($Descriptor.Mode -eq 'GitLab') {
        return "$(Get-Alm4dGitLabBaseUrl)/$($Descriptor.Repository).git"
    }
    return ''
}

function New-Alm4dRemoteSnapshot {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an ephemeral local snapshot used during planning; it does not change the target repository.')]
    param(
        [Parameter(Mandatory)][hashtable]$Descriptor,
        [Parameter(Mandatory)][string]$StateDir
    )

    $snapshotRoot = Join-Path $StateDir 'snapshots'
    $snapshot = Join-Path $snapshotRoot ("snapshot-" + [guid]::NewGuid().ToString('n'))
    $null = New-Item -ItemType Directory -Path $snapshot -Force
    $script:Alm4dEphemeralPaths.Add($snapshot)
    $url = Get-Alm4dRepositoryUrl -Descriptor $Descriptor
    $init = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('init', '--quiet', $snapshot)
    if ($init.ExitCode -ne 0) {
        $message = ($init.StdErr + "`n" + $init.StdOut).Trim()
        Stop-Alm4d -ExitCode 4 -Code 'remote_clone_failed' -Message "Could not prepare snapshot for $($Descriptor.Repository): $message"
    }
    $remote = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'remote', 'add', 'origin', $url)
    if ($remote.ExitCode -ne 0) {
        Stop-Alm4d -ExitCode 4 -Code 'remote_clone_failed' -Message "Could not configure origin for $($Descriptor.Repository): $(($remote.StdErr + $remote.StdOut).Trim())"
    }
    # Configure the provider token in local git config before fetching so private
    # repositories work even when no Git credential helper is installed.
    Set-Alm4dGitAuthentication -RepositoryPath $snapshot -Provider ([string]$Descriptor.Provider)
    $defaultBranch = ''
    $symref = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'ls-remote', '--symref', 'origin', 'HEAD')
    if ($symref.ExitCode -eq 0) {
        $symrefMatch = [regex]::Match([string]$symref.StdOut, '(?m)^ref:\s+refs/heads/(?<branch>[^\s]+)\s+HEAD\s*$')
        if ($symrefMatch.Success) {
            $defaultBranch = $symrefMatch.Groups['branch'].Value
            $null = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'symbolic-ref', 'refs/remotes/origin/HEAD', "refs/remotes/origin/$defaultBranch")
        }
    }
    $ref = [string]$Descriptor.Ref
    if ([string]::IsNullOrWhiteSpace($ref)) {
        $fetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'fetch', '--quiet', '--depth', '1', 'origin', 'HEAD')
        if ($fetch.ExitCode -ne 0) {
            $fetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'fetch', '--quiet', 'origin', 'HEAD')
        }
        if ($fetch.ExitCode -ne 0) {
            $message = ($fetch.StdErr + "`n" + $fetch.StdOut).Trim()
            $exitCode = if ($message -match '(?i)auth|permission|denied|could not read username|not found') { 3 } else { 4 }
            Stop-Alm4d -ExitCode $exitCode -Code 'remote_clone_failed' -Message "Could not fetch $($Descriptor.Repository): $message" -Hint 'Sign in with git or alm4d auth login, then retry.'
        }
        if ($defaultBranch) {
            $checkout = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'checkout', '--quiet', '-B', $defaultBranch, 'FETCH_HEAD')
        }
        else {
            $checkout = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'checkout', '--quiet', '--detach', 'FETCH_HEAD')
        }
    }
    else {
        $fetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'fetch', '--quiet', '--depth', '1', 'origin', $ref)
        if ($fetch.ExitCode -ne 0) {
            $fetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'fetch', '--quiet', 'origin', $ref)
        }
        if ($fetch.ExitCode -ne 0) {
            $message = ($fetch.StdErr + "`n" + $fetch.StdOut).Trim()
            $exitCode = if ($message -match '(?i)auth|permission|denied|could not read username|not found') { 3 } else { 4 }
            Stop-Alm4d -ExitCode $exitCode -Code 'remote_ref_not_found' -Message "Could not fetch ref '$ref' from $($Descriptor.Repository): $message" -Hint 'Check the branch, tag or commit and sign in, then try again.'
        }
        $checkout = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'checkout', '--quiet', '--detach', 'FETCH_HEAD')
    }
    if ($checkout.ExitCode -ne 0) {
        Stop-Alm4d -ExitCode 4 -Code 'remote_checkout_failed' -Message "Could not check out $($Descriptor.Repository): $(($checkout.StdErr + $checkout.StdOut).Trim())"
    }
    return $snapshot
}

function Get-Alm4dGitInfo {
    param([Parameter(Mandatory)][string]$Path)
    $info = @{ Commit = ''; Branch = ''; DefaultBranch = ''; RemoteUrl = '' }
    if (-not (Test-Path -LiteralPath (Join-Path $Path '.git'))) { return $info }
    $commit = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $Path, 'rev-parse', 'HEAD')
    if ($commit.ExitCode -eq 0) { $info.Commit = $commit.StdOut.Trim() }
    $branch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $Path, 'rev-parse', '--abbrev-ref', 'HEAD')
    if ($branch.ExitCode -eq 0) {
        $branchName = $branch.StdOut.Trim()
        if ($branchName -ne 'HEAD') { $info.Branch = $branchName }
    }
    $remote = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $Path, 'remote', 'get-url', 'origin')
    if ($remote.ExitCode -eq 0) { $info.RemoteUrl = $remote.StdOut.Trim() }
    $defaultBranch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $Path, 'symbolic-ref', '--short', 'refs/remotes/origin/HEAD')
    if ($defaultBranch.ExitCode -eq 0) {
        $info.DefaultBranch = $defaultBranch.StdOut.Trim() -replace '^origin/', ''
    }
    return $info
}

function Resolve-Alm4dTarget {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][hashtable]$Descriptor,
        [Parameter(Mandatory)][string]$StateDir
    )

    $target = @{
        Mode = $Descriptor.Mode; Provider = $Descriptor.Provider; Path = $Descriptor.Path
        Repository = $Descriptor.Repository; Owner = $Descriptor.Owner; RepoName = $Descriptor.RepoName
        Organization = $Descriptor.Organization; Project = $Descriptor.Project
        Ref = $Descriptor.Ref; ConfigSource = [string]$Descriptor.ConfigSource; Branch = ''; DefaultBranch = ''; Commit = ''
        ContextName = $Descriptor.ContextName; ConfigPath = ''; ConfigText = ''; Config = @{}
        Exists = $false; SnapshotDir = ''; RemoteUrl = ''; IsLocal = ($Descriptor.Mode -eq 'Local')
    }

    if ($Descriptor.Mode -eq 'Local') {
        $path = $Descriptor.Path
        if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path -PathType Container)) {
            Stop-Alm4d -ExitCode 4 -Code 'path_not_found' -Message "Local repository path '$path' does not exist or is not a directory."
        }
        $gitInfo = Get-Alm4dGitInfo -Path $path
        $target.Commit = $gitInfo.Commit
        $target.Branch = $gitInfo.Branch
        $target.DefaultBranch = $gitInfo.DefaultBranch
        $target.RemoteUrl = $gitInfo.RemoteUrl
        $remoteInfo = Get-Alm4dProviderFromGitUrl -Url $gitInfo.RemoteUrl
        foreach ($key in $remoteInfo.Keys) { $target[$key] = $remoteInfo[$key] }
        if (-not $target.DefaultBranch) { $target.DefaultBranch = $target.Branch }
    }
    else {
        $snapshot = New-Alm4dRemoteSnapshot -Descriptor $Descriptor -StateDir $StateDir
        $target.Path = $snapshot
        $target.SnapshotDir = $snapshot
        $target.Exists = $true
        $gitInfo = Get-Alm4dGitInfo -Path $snapshot
        $target.Commit = $gitInfo.Commit
        $target.DefaultBranch = $gitInfo.DefaultBranch
        if (-not $target.DefaultBranch) {
            $symbolic = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $snapshot, 'symbolic-ref', '--short', 'refs/remotes/origin/HEAD')
            if ($symbolic.ExitCode -eq 0) { $target.DefaultBranch = $symbolic.StdOut.Trim() -replace '^origin/', '' }
        }
        if ($Descriptor.Ref -and $Descriptor.Ref -notmatch '^[0-9a-fA-F]{7,40}$') { $target.Branch = $Descriptor.Ref }
        elseif ($target.DefaultBranch) { $target.Branch = $target.DefaultBranch }
        $target.RemoteUrl = Get-Alm4dRepositoryUrl -Descriptor $Descriptor
    }

    $configPath = Join-Path $target.Path 'alm-config.psd1'
    if ($Descriptor.Mode -eq 'Local' -and -not [string]::IsNullOrWhiteSpace([string]$Descriptor.ConfigSource)) {
        $configPath = [System.IO.Path]::GetFullPath([string]$Descriptor.ConfigSource)
        if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
            Stop-Alm4d -ExitCode 4 -Code 'config_not_found' -Message "Configuration source '$configPath' does not exist or is not a file."
        }
    }
    $target.ConfigPath = $configPath
    if (Test-Path -LiteralPath $configPath -PathType Leaf) {
        $target.Exists = $true
        $target.ConfigText = Get-Content -LiteralPath $configPath -Raw
        try {
            $target.Config = Get-AlmConfigForSetup -ConfigPath $configPath
        }
        catch {
            Stop-Alm4d -ExitCode 2 -Code 'config_invalid' -Message $_.Exception.Message -Hint 'Fix alm-config.psd1 or run alm4d config validate after correcting the syntax.'
        }
    }
    if (-not $target.Provider -and $target.Config.ContainsKey('provider') -and $target.Config['provider']) {
        $configuredProvider = [string]$target.Config['provider']
        if ($configuredProvider -ieq 'GitHub') { $target.Provider = 'GitHub' }
        elseif ($configuredProvider -ieq 'azDO' -or $configuredProvider -ieq 'AzureDevOps') { $target.Provider = 'azDO' }
        elseif ($configuredProvider -ieq 'GitLab') { $target.Provider = 'GitLab' }
    }
    if (-not $target.DefaultBranch -and $target.Config.ContainsKey('branches') -and $target.Config['branches'] -is [System.Collections.IDictionary]) {
        $branchNames = @($target.Config['branches'].Keys)
        if ($branchNames -contains 'main') { $target.DefaultBranch = 'main' }
        elseif ($branchNames.Count -gt 0) { $target.DefaultBranch = [string]$branchNames[0] }
    }
    return $target
}

function New-Alm4dCreationTarget {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory target description for planned repository or project creation.')]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Descriptor)
    return @{
        Mode = [string]$Descriptor['Mode']; Provider = [string]$Descriptor['Provider']; Path = ''; Repository = [string]$Descriptor['Repository']
        Owner = [string]$Descriptor['Owner']; RepoName = [string]$Descriptor['RepoName']; Organization = [string]$Descriptor['Organization']
        Project = [string]$Descriptor['Project']; Ref = [string]$Descriptor['Ref']; ConfigSource = ''; Branch = ''; DefaultBranch = 'main'; Commit = ''
        ContextName = [string]$Descriptor['ContextName']; ConfigPath = ''; ConfigText = ''; Config = @{}
        Exists = $false; SnapshotDir = ''; RemoteUrl = (Get-Alm4dRepositoryUrl -Descriptor ([hashtable]$Descriptor)); IsLocal = $false
    }
}

function Get-Alm4dTargetForContext {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)
    if ($Context.ContainsKey('ResolvedTarget') -and $null -ne $Context['ResolvedTarget']) {
        return $Context['ResolvedTarget']
    }
    $descriptor = Get-Alm4dTargetDescriptor -Global $Context.Global -StateDir $Context.StateDir
    $target = Resolve-Alm4dTarget -Descriptor $descriptor -StateDir $Context.StateDir
    $target.Selector = $descriptor
    $Context['ResolvedTarget'] = $target
    return $target
}

function Get-Alm4dCallerTemplateVersion {
    param([Parameter(Mandatory)][hashtable]$Target)
    $root = [string]$Target.Path
    if ($Target.ContainsKey('ConfigSource') -and -not [string]::IsNullOrWhiteSpace([string]$Target.ConfigSource)) {
        $root = Split-Path -Parent ([System.IO.Path]::GetFullPath([string]$Target.ConfigSource))
    }
    if (-not $root -or -not (Test-Path -LiteralPath $root -PathType Container)) { return '' }
    $files = @(
        Get-ChildItem -LiteralPath (Join-Path $root '.github/workflows') -Filter '*.yml' -File -ErrorAction SilentlyContinue
        Get-ChildItem -LiteralPath (Join-Path $root 'pipelines') -Filter '*.yml' -File -ErrorAction SilentlyContinue
        Get-ChildItem -LiteralPath $root -Filter '.gitlab-ci.yml' -File -ErrorAction SilentlyContinue
    )
    foreach ($file in $files) {
        $content = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction SilentlyContinue
        $match = [regex]::Match($content, '(?im)(?:shared-template-version|shared_template_version|sharedTemplateVersion)\s*:\s*[''"]?(?<version>\d+)')
        if ($match.Success) { return $match.Groups['version'].Value }
    }
    return ''
}

function Get-Alm4dVersionState {
    <#
    .SYNOPSIS
        Resolves the target's version profile and floating-ref state without executing old code.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][hashtable]$Target)

    $ref = [string](Get-Alm4dMapValue -Map $Target.Config -Key 'ref')
    if ([string]::IsNullOrWhiteSpace($ref)) { $ref = [string]$Target.Ref }
    $callerTemplateVersion = Get-Alm4dCallerTemplateVersion -Target $Target
    $requiredCapability = if ($Target.Provider -eq 'GitLab' -or ([string](Get-Alm4dMapValue -Map $Target.Config -Key 'provider') -ieq 'GitLab')) { 'gitlab' } else { '' }
    $resolvedProfile = Resolve-AlmVersionProfile -Ref $ref -CallerTemplateVersion $callerTemplateVersion -RequiredCapability $requiredCapability
    # Offer only releases whose workflows and pipelines this checkout can generate.
    $upgradeOptions = @(Get-AlmVersionProfileUpgradeOptions -VersionProfile $resolvedProfile)
    $compatibleUpgrades = @(Get-AlmSetupCompatiblePinOptions -PinOptions @($upgradeOptions | ForEach-Object { [string]$_.Label }))
    $upgradeOptions = @($upgradeOptions | Where-Object { $compatibleUpgrades -contains [string]$_.Label })
    $unsupportedFeatures = @(Get-AlmVersionProfileUnsupportedFeatures -VersionProfile $resolvedProfile)
    $warnings = @()
    if ($resolvedProfile.Supported -and $resolvedProfile.Floating) {
        $pinHint = if (@($resolvedProfile.PinOptions).Count -gt 0) { " To use a fixed version instead, run: alm4d version pin $($resolvedProfile.PinOptions[0])" } else { '' }
        $warnings += "The repository follows the moving branch '$ref'. This operation uses the $($resolvedProfile.Label) compatibility profile; future updates to that branch apply automatically.$pinHint"
    }
    elseif ($resolvedProfile.Supported -and $upgradeOptions.Count -gt 0) {
        $warnings += "ALM4Dataverse $($resolvedProfile.Label) has an optional upgrade to $($upgradeOptions[-1].Label). Run 'alm4d setup --upgrade-to $($upgradeOptions[-1].Label)' to upgrade and pin it."
    }
    return @{
        Ref = $ref; Floating = [bool]$resolvedProfile.Floating; TemplateVersion = [string]$resolvedProfile.TemplateVersion; CallerTemplateVersion = $callerTemplateVersion
        Supported = [bool]$resolvedProfile.Supported; ProfileId = [string]$resolvedProfile.ProfileId; Label = [string]$resolvedProfile.Label
        Capabilities = @($resolvedProfile.Capabilities); PinOptions = @($resolvedProfile.PinOptions); Warnings = @($warnings)
        UpgradeOptions = @($upgradeOptions); UnsupportedFeatures = @($unsupportedFeatures)
    }
}

function Read-Alm4dVersionChoice {
    <#
    .SYNOPSIS
        Prompts for a setup version keep, pin or upgrade choice.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param([Parameter(Mandatory)][hashtable]$VersionState)

    $choices = @(Get-AlmSetupVersionChoices -VersionState $VersionState)
    if ($choices.Count -eq 0) { return $null }
    for ($choiceIndex = 0; $choiceIndex -lt $choices.Count; $choiceIndex++) {
        $choice = $choices[$choiceIndex]
        Write-Host "  [$($choiceIndex + 1)] $($choice.Label)"
    }
    $keepChoice = @($choices | Where-Object { $_.Action -in @('Keep', 'KeepFloating') } | Select-Object -First 1)
    $enterHint = if ($keepChoice.Count -gt 0) { 'Enter keeps current' } else { 'Enter cancels' }
    $answer = Read-Host "Choose the ALM4Dataverse version for this repository [1-$($choices.Count)] ($enterHint)"
    if ([string]::IsNullOrWhiteSpace([string]$answer)) {
        if ($keepChoice.Count -gt 0) { return $keepChoice[0] }
        return $null
    }
    $choiceNumber = 0
    if (-not [int]::TryParse([string]$answer, [ref]$choiceNumber) -or $choiceNumber -lt 1 -or $choiceNumber -gt $choices.Count) {
        return $null
    }
    return $choices[$choiceNumber - 1]
}

function Get-Alm4dTargetDisplay {
    param([Parameter(Mandatory)][hashtable]$Target)
    if ($Target.Mode -eq 'Local') {
        if ($Target.Provider -and $Target.Repository) { return "$($Target.Provider):$($Target.Repository) ($($Target.Path))" }
        return [string]$Target.Path
    }
    return "$($Target.Provider):$($Target.Repository)"
}

function Remove-Alm4dEphemeralPaths {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Cleans temporary snapshots created by this CLI invocation after command execution.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Cleans the complete list of temporary snapshot paths.')]
    param()
    foreach ($path in @($script:Alm4dEphemeralPaths)) {
        if ($path -and (Test-Path -LiteralPath $path)) {
            if ($script:Alm4dGitAuthPaths -contains $path) {
                Clear-Alm4dGitAuthentication -RepositoryPath $path
            }
            Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    $script:Alm4dEphemeralPaths.Clear()
}
