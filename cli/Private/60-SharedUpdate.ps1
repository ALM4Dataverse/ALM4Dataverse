function ConvertTo-Alm4dUpstreamReleaseVersion {
    <#
    .SYNOPSIS
        Parses a GitHub release tag into a value ordered the same way as setup's picker.
    .DESCRIPTION
        Returns $null for tags that are not versions, including a numeric part too large
        for a .NET version, so one unusual published tag cannot stop release listing.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Tag)

    $pattern = '^v?(?<numbers>\d+(\.\d+){1,3})(-(?<label>[0-9A-Za-z.-]+))?(\+[0-9A-Za-z.-]+)?$'
    $match = [regex]::Match($Tag, $pattern)
    if (-not $match.Success) { return $null }
    $numbers = [System.Collections.Generic.List[long]]::new()
    foreach ($part in $match.Groups['numbers'].Value.Split('.')) {
        [long]$number = 0
        if (-not [long]::TryParse($part, [ref]$number) -or $number -gt [int]::MaxValue) { return $null }
        $numbers.Add($number)
    }
    $padded = @($numbers) + @(0L, 0L, 0L) | Select-Object -First 4
    return [pscustomobject]@{
        Version         = [version]::new([int]$padded[0], [int]$padded[1], [int]$padded[2], [int]$padded[3])
        PreReleaseLabel = $match.Groups['label'].Value
    }
}

function ConvertTo-Alm4dSharedGitHubRepositoryName {
    <#
    .SYNOPSIS
        Strips a clone URL's .git suffix from an owner/repository name.
    .DESCRIPTION
        Accepts owner/repository and owner/repository.git so options and saved plans that
        use either form build the same HTTPS URL. Other values are trimmed and returned
        unchanged for the caller's own validation. Blank input returns an empty string.
        Use this function only for GitHub names: an Azure Repos repository name is not an
        owner/repository value and may legitimately end in .git.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowEmptyString()][AllowNull()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    $trimmed = $Value.Trim()
    if ($trimmed -match '^(?<path>[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+)$') {
        $repository = $Matches['path'] -replace '\.git$', ''
        if (-not [string]::IsNullOrWhiteSpace($repository)) { return $repository }
    }
    return $trimmed
}

function ConvertTo-Alm4dSharedRepositoryName {
    <#
    .SYNOPSIS
        Normalizes a shared repository name for its Git platform.
    .DESCRIPTION
        GitHub owner/repository values lose a trailing .git that belongs to a clone URL
        shorthand. Azure Repos and other names are not owner/repository values and may
        legitimately end in .git, so they are only trimmed. Pass the provider recorded in
        the plan or configuration.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyString()][AllowNull()][string]$Value,
        [Parameter()][AllowEmptyString()][string]$Provider = ''
    )

    if ($Provider -in @('GitHub', 'GitLab')) { return (ConvertTo-Alm4dSharedGitHubRepositoryName -Value $Value) }
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    return $Value.Trim()
}

function Compare-Alm4dPreReleaseLabel {
    <#
    .SYNOPSIS
        Orders two SemVer prerelease labels with numeric identifiers compared numerically.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][string]$Left,
        [Parameter(Mandatory)][string]$Right
    )

    $leftIdentifiers = $Left.Split('.')
    $rightIdentifiers = $Right.Split('.')
    $sharedCount = [Math]::Min($leftIdentifiers.Count, $rightIdentifiers.Count)
    for ($index = 0; $index -lt $sharedCount; $index++) {
        $leftIdentifier = $leftIdentifiers[$index]
        $rightIdentifier = $rightIdentifiers[$index]
        $leftIsNumeric = $leftIdentifier -match '^\d+$'
        $rightIsNumeric = $rightIdentifier -match '^\d+$'
        if ($leftIsNumeric -and $rightIsNumeric) {
            $order = ([bigint]$leftIdentifier).CompareTo([bigint]$rightIdentifier)
        }
        elseif ($leftIsNumeric) { return -1 }
        elseif ($rightIsNumeric) { return 1 }
        else { $order = [string]::CompareOrdinal($leftIdentifier, $rightIdentifier) }
        if ($order -ne 0) { return [Math]::Sign($order) }
    }
    return $leftIdentifiers.Count.CompareTo($rightIdentifiers.Count)
}

function Compare-Alm4dUpstreamReleaseVersion {
    <#
    .SYNOPSIS
        Orders two parsed release records with stable releases above prereleases.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Left,
        [Parameter(Mandatory)][pscustomobject]$Right
    )

    $order = $Left.Version.CompareTo($Right.Version)
    if ($order -ne 0) { return [Math]::Sign($order) }
    $leftStable = [string]::IsNullOrEmpty($Left.PreReleaseLabel)
    $rightStable = [string]::IsNullOrEmpty($Right.PreReleaseLabel)
    if ($leftStable -and $rightStable) { return 0 }
    if ($leftStable) { return 1 }
    if ($rightStable) { return -1 }
    return Compare-Alm4dPreReleaseLabel -Left $Left.PreReleaseLabel -Right $Right.PreReleaseLabel
}

function Get-Alm4dUpstreamGitHubToken {
    <#
    .SYNOPSIS
        Returns the token used for reading a GitHub upstream repository.
    .DESCRIPTION
        Uses UPSTREAM_READ_TOKEN first so a private upstream can be read without
        sending the fork token to it, then falls back to the normal GitHub CLI or
        environment login. Returns an empty string when no token is available.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    foreach ($name in @('UPSTREAM_READ_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN')) {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
    }
    $gh = Invoke-Alm4dProcess -FilePath 'gh' -Arguments @('auth', 'token')
    if ($gh.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($gh.StdOut)) { return $gh.StdOut.Trim() }
    return ''
}

function Get-Alm4dSharedUpstreamReleases {
    <#
    .SYNOPSIS
        Lists published GitHub releases of an upstream repository.
    .DESCRIPTION
        Returns parseable release tags newest first with prerelease labels and
        whether the tag is the latest stable release. Drafts are ignored. Reads every page
        of the releases API, so a repository with more than 100 releases is not truncated.
        Uses the upstream read token when available so private upstream repositories work.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns the catalog of upstream releases.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$UpstreamRepository)

    $token = Get-Alm4dUpstreamGitHubToken
    $headers = @{ Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28'; 'User-Agent' = 'alm4d' }
    if ($token) { $headers.Authorization = "Bearer $token" }
    $published = [System.Collections.Generic.List[object]]::new()
    $uri = ''
    try {
        $page = 1
        while ($true) {
            $uri = "https://api.github.com/repos/$UpstreamRepository/releases?per_page=100&page=$page"
            $pageItems = @(Invoke-Alm4dHttpJson -Uri $uri -Headers $headers)
            foreach ($item in $pageItems) {
                if ($null -ne $item) { $published.Add($item) }
            }
            # The releases API returns fewer than per_page items on its last page.
            if ($pageItems.Count -lt 100) { break }
            $page++
        }
    }
    catch {
        Stop-Alm4d -ExitCode 3 -Code 'upstream_repository_fetch_failed' -Message "Could not list the releases of upstream repository '$UpstreamRepository'." -Hint 'Sign in to GitHub or set UPSTREAM_READ_TOKEN with read access to the upstream repository.' -Details @{ upstreamRepository = $UpstreamRepository; uri = $uri }
    }
    $releases = [System.Collections.Generic.List[pscustomobject]]::new()
    foreach ($item in $published) {
        if ($null -eq $item -or [bool](Get-Alm4dMapValue -Map $item -Key 'draft' -Default $false)) { continue }
        $tag = [string](Get-Alm4dMapValue -Map $item -Key 'tag_name' -Default '')
        $parsed = if ($tag) { ConvertTo-Alm4dUpstreamReleaseVersion -Tag $tag } else { $null }
        if ($null -eq $parsed) { continue }
        $flagPrerelease = [bool](Get-Alm4dMapValue -Map $item -Key 'prerelease' -Default $false)
        $releases.Add([pscustomobject]@{
                Tag             = $tag
                Version         = $parsed.Version
                PreReleaseLabel = $parsed.PreReleaseLabel
                IsPrerelease    = $flagPrerelease -or -not [string]::IsNullOrEmpty($parsed.PreReleaseLabel)
                PublishedAt     = [string](Get-Alm4dMapValue -Map $item -Key 'published_at' -Default '')
                Url             = [string](Get-Alm4dMapValue -Map $item -Key 'html_url' -Default '')
            })
    }
    $releases.Sort([Comparison[pscustomobject]] { param($left, $right) Compare-Alm4dUpstreamReleaseVersion -Left $right -Right $left })
    $latestStable = $releases | Where-Object { -not $_.IsPrerelease } | Select-Object -First 1
    foreach ($release in $releases) {
        $release | Add-Member -NotePropertyName IsLatestStable -NotePropertyValue ($null -ne $latestStable -and $release.Tag -ceq $latestStable.Tag) -Force
    }
    return [pscustomobject]@{ Releases = @($releases.ToArray()); LatestStable = if ($null -ne $latestStable) { [string]$latestStable.Tag } else { '' } }
}

function Set-Alm4dSharedWorkRepositoryGitAuthentication {
    <#
    .SYNOPSIS
        Configures temporary Git credentials for a shared repository and its upstream.
    .DESCRIPTION
        Keeps the fork and upstream tokens separate for private upstreams. When
        UPSTREAM_READ_TOKEN is set, URL-scoped headers send the normal platform token
        only to the shared repository and the upstream read token only to the
        upstream repository. Without it, existing host-scoped behavior is preserved.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes temporary credential headers only into an ephemeral repository that is cleared before deletion.')]
    param(
        [Parameter(Mandatory)][string]$RepositoryPath,
        [Parameter()][string]$SharedProvider = '',
        [Parameter()][string]$SharedRepositoryUrl = '',
        [Parameter()][string]$UpstreamRepository = ''
    )

    $upstreamToken = [Environment]::GetEnvironmentVariable('UPSTREAM_READ_TOKEN')
    $upstreamRepositoryName = ConvertTo-Alm4dSharedGitHubRepositoryName -Value $UpstreamRepository
    $upstreamUrl = if ($upstreamRepositoryName) { "https://github.com/$upstreamRepositoryName.git" } else { '' }
    if ([string]::IsNullOrWhiteSpace($upstreamToken)) {
        if ($SharedProvider -eq 'azDO') {
            Set-Alm4dGitAuthentication -RepositoryPath $RepositoryPath -Provider 'azDO'
            if ($upstreamRepositoryName) { Set-Alm4dGitAuthentication -RepositoryPath $RepositoryPath -Provider 'GitHub' }
        }
        elseif ($SharedProvider -eq 'GitLab') {
            Set-Alm4dGitAuthentication -RepositoryPath $RepositoryPath -Provider 'GitLab'
            if ($upstreamRepositoryName) { Set-Alm4dGitAuthentication -RepositoryPath $RepositoryPath -Provider 'GitHub' }
        }
        elseif ($SharedProvider -eq 'GitHub' -or $upstreamRepositoryName) {
            Set-Alm4dGitAuthentication -RepositoryPath $RepositoryPath -Provider 'GitHub'
        }
        return
    }
    $upstreamToken = $upstreamToken.Trim()
    $upstreamBasic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes("x-access-token:$upstreamToken"))
    if ($SharedProvider -eq 'azDO') {
        Set-Alm4dGitAuthentication -RepositoryPath $RepositoryPath -Provider 'azDO'
    }
    elseif ($SharedProvider -eq 'GitLab') {
        Set-Alm4dGitAuthentication -RepositoryPath $RepositoryPath -Provider 'GitLab'
    }
    elseif ($SharedProvider -eq 'GitHub' -and $SharedRepositoryUrl) {
        $sharedToken = Get-Alm4dGitHubToken -Optional
        if ($sharedToken) {
            $sharedBasic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes("x-access-token:$sharedToken"))
            Write-Alm4dGitAuthenticationConfig -RepositoryPath $RepositoryPath -UrlPrefix $SharedRepositoryUrl -Basic $sharedBasic
        }
    }
    if ($upstreamUrl) {
        Write-Alm4dGitAuthenticationConfig -RepositoryPath $RepositoryPath -UrlPrefix $upstreamUrl -Basic $upstreamBasic
    }
}

function Get-Alm4dSharedRepositoryTrackingMetadata {
    <#
    .SYNOPSIS
        Reads .github/upstream-release.json from a shared repository branch.
    .DESCRIPTION
        Uses a temporary Git repository and the existing platform authentication so
        detection follows the same committed tracking state as track-upstream-release.
        Azure DevOps project and repository names are percent-encoded, so names with
        spaces produce a usable Git URL. Missing or unreadable metadata returns $null.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns the tracking metadata state object.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$SharedProvider,
        [Parameter(Mandatory)][string]$SharedRepository,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter()][string]$Organization = '',
        [Parameter()][string]$Project = ''
    )

    $sharedRepositoryName = ConvertTo-Alm4dSharedRepositoryName -Value $SharedRepository -Provider $SharedProvider
    $sharedUrl = if ($SharedProvider -eq 'GitHub') {
        "https://github.com/$sharedRepositoryName.git"
    }
    elseif ($SharedProvider -eq 'GitLab') {
        "$(Get-Alm4dGitLabBaseUrl)/$sharedRepositoryName.git"
    }
    else {
        Get-Alm4dAzureDevOpsRepositoryUrl -Organization $Organization -Project $Project -Repository $sharedRepositoryName
    }
    $workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-shared-metadata-" + [guid]::NewGuid().ToString('n'))
    $null = New-Item -ItemType Directory -Path $workRoot -Force
    try {
        $init = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('init', '--quiet', $workRoot)
        $origin = if ($init.ExitCode -eq 0) { Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'remote', 'add', 'origin', $sharedUrl) } else { $init }
        if ($origin.ExitCode -ne 0) { return $null }
        Set-Alm4dSharedWorkRepositoryGitAuthentication -RepositoryPath $workRoot -SharedProvider $SharedProvider -SharedRepositoryUrl $sharedUrl
        $fetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'fetch', '--quiet', '--no-tags', 'origin', "+refs/heads/${Branch}:refs/remotes/origin/${Branch}")
        if ($fetch.ExitCode -ne 0) { return $null }
        $show = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'show', "refs/remotes/origin/${Branch}:.github/upstream-release.json")
        if ($show.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($show.StdOut)) { return $null }
        try {
            $state = ConvertTo-Json -InputObject ($show.StdOut | ConvertFrom-Json) -Depth 10 | ConvertFrom-Json -AsHashtable
        }
        catch { return $null }
        $upstreamRepository = [string](Get-Alm4dMapValue -Map $state -Key 'upstreamRepository' -Default '')
        $tag = [string](Get-Alm4dMapValue -Map $state -Key 'tag' -Default '')
        if (-not $upstreamRepository -and -not $tag) { return $null }
        return [pscustomobject]@{ UpstreamRepository = $upstreamRepository.Trim(); Tag = $tag.Trim() }
    }
    catch { return $null }
    finally {
        Remove-Alm4dSharedUpdateWorkRoot -WorkRoot $workRoot
    }
}

function Resolve-Alm4dSharedUpstreamRepository {
    <#
    .SYNOPSIS
        Resolves the upstream GitHub repository for a shared update or create plan.
    .DESCRIPTION
        Explicit --upstream-github wins, followed by UPSTREAM_REPOSITORY, the shared
        repository's committed .github/upstream-release.json tracking metadata, and
        finally ALM4Dataverse/ALM4Dataverse. An owner/repository.git shorthand is returned
        as owner/repository so callers build one .git URL suffix.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Options,
        [Parameter()][string]$SharedProvider = '',
        [Parameter()][string]$SharedRepository = '',
        [Parameter()][string]$Branch = '',
        [Parameter()][string]$Organization = '',
        [Parameter()][string]$Project = ''
    )

    $explicit = ([string](Get-Alm4dIntentOption -Options $Options -Name 'upstream-github' -Default '')).Trim()
    if ($explicit) { return (ConvertTo-Alm4dSharedGitHubRepositoryName -Value $explicit) }
    $environment = [Environment]::GetEnvironmentVariable('UPSTREAM_REPOSITORY')
    if (-not [string]::IsNullOrWhiteSpace($environment)) { return (ConvertTo-Alm4dSharedGitHubRepositoryName -Value $environment) }
    if ($SharedProvider -in @('GitHub', 'azDO', 'GitLab') -and $SharedRepository -and $Branch) {
        $metadata = Get-Alm4dSharedRepositoryTrackingMetadata -SharedProvider $SharedProvider -SharedRepository $SharedRepository -Branch $Branch -Organization $Organization -Project $Project
        if ($null -ne $metadata -and -not [string]::IsNullOrWhiteSpace([string]$metadata.UpstreamRepository)) {
            return (ConvertTo-Alm4dSharedGitHubRepositoryName -Value ([string]$metadata.UpstreamRepository))
        }
    }
    return 'ALM4Dataverse/ALM4Dataverse'
}

function Resolve-Alm4dSharedUpstreamRef {
    <#
    .SYNOPSIS
        Resolves the upstream ref, expanding latest to the latest stable GitHub release.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Options,
        [Parameter(Mandatory)][string]$UpstreamRepository,
        [Parameter(Mandatory)][string]$DefaultRef
    )

    $requested = ([string](Get-Alm4dIntentOption -Options $Options -Name 'upstream-ref' -Default '')).Trim()
    if (-not $requested) { return $DefaultRef }
    if ($requested -ieq 'latest') {
        $listing = Get-Alm4dSharedUpstreamReleases -UpstreamRepository $UpstreamRepository
        if ([string]::IsNullOrWhiteSpace([string]$listing.LatestStable)) {
            Stop-Alm4d -ExitCode 4 -Code 'upstream_release_not_found' -Message "Upstream repository '$UpstreamRepository' has no stable published release." -Hint 'Pass an explicit --upstream-ref tag or branch instead of latest.'
        }
        return [string]$listing.LatestStable
    }
    return $requested
}

function Invoke-Alm4dSharedUpstreamRead {
    <#
    .SYNOPSIS
        Lists published upstream GitHub releases for a target's shared repository.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Context)

    $target = Get-Alm4dTargetForContext -Context $Context
    $sharedProvider = if ($target.Provider -in @('GitHub', 'azDO', 'GitLab')) { $target.Provider } elseif ($target.Provider -in @('azDO', 'AzureDevOps')) { 'azDO' } else { '' }
    $sharedRepository = ConvertTo-Alm4dSharedRepositoryName -Value ([string](Get-Alm4dMapValue -Map $target.Config -Key 'repository')) -Provider $sharedProvider
    $branch = ([string](Get-Alm4dMapValue -Map $target.Config -Key 'ref')).Trim()
    if ($branch.StartsWith('refs/heads/', [StringComparison]::OrdinalIgnoreCase)) { $branch = $branch.Substring('refs/heads/'.Length) }
    $upstreamRepository = Resolve-Alm4dSharedUpstreamRepository -Options $Context.Options -SharedProvider $sharedProvider -SharedRepository $sharedRepository -Branch $branch -Organization ([string]$target.Organization) -Project ([string]$target.Project)
    if ($upstreamRepository -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "The upstream GitHub repository '$upstreamRepository' must use owner/repository format." -Hint 'Pass --upstream-github owner/repository.'
    }
    $listing = Get-Alm4dSharedUpstreamReleases -UpstreamRepository $upstreamRepository
    $rows = @($listing.Releases | ForEach-Object {
            [ordered]@{ Tag = $_.Tag; Type = if ($_.IsPrerelease) { 'prerelease' } else { 'stable' }; LatestStable = if ($_.IsLatestStable) { 'yes' } else { '' }; PublishedAt = $_.PublishedAt }
        })
    $data = [ordered]@{ upstreamRepository = $upstreamRepository; latestStable = $listing.LatestStable; releases = $rows }
    return New-Alm4dResult -Data $data -Human @(Format-Alm4dTable -Rows $rows -Properties 'Tag', 'Type', 'LatestStable', 'PublishedAt' -EmptyText "No published releases were found in '$upstreamRepository'.")
}

function Get-Alm4dSharedUpdateRequestFromPayload {
    <#
    .SYNOPSIS
        Builds the shared-update request stored on a planned action.
    .DESCRIPTION
        Plans persist the resolved shared repository, branch and upstream target so
        apply does not depend on re-reading an edited alm-config.psd1. Reject missing
        or invalid fields before building any remote URL.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Payload)

    $provider = [string](Get-Alm4dMapValue -Map $Payload -Key 'sharedProvider')
    $request = @{
        sharedProvider     = $provider
        sharedRepository   = ConvertTo-Alm4dSharedRepositoryName -Value ([string](Get-Alm4dMapValue -Map $Payload -Key 'sharedRepository')) -Provider $provider
        branch             = [string](Get-Alm4dMapValue -Map $Payload -Key 'branch')
        organization       = [string](Get-Alm4dMapValue -Map $Payload -Key 'organization')
        project            = [string](Get-Alm4dMapValue -Map $Payload -Key 'project')
        upstreamRepository = ConvertTo-Alm4dSharedGitHubRepositoryName -Value ([string](Get-Alm4dMapValue -Map $Payload -Key 'upstreamRepository'))
        upstreamRef        = [string](Get-Alm4dMapValue -Map $Payload -Key 'upstreamRef')
    }
    if ($request.sharedProvider -notin @('GitHub', 'azDO', 'GitLab') -or
        [string]::IsNullOrWhiteSpace($request.sharedRepository) -or
        [string]::IsNullOrWhiteSpace($request.branch) -or
        [string]::IsNullOrWhiteSpace($request.upstreamRepository) -or
        [string]::IsNullOrWhiteSpace($request.upstreamRef)) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The shared update plan is missing its resolved repository, branch or upstream target.' -Hint 'Create a new shared update plan.'
    }
    if ($request.sharedProvider -eq 'azDO' -and
        ([string]::IsNullOrWhiteSpace($request.organization) -or [string]::IsNullOrWhiteSpace($request.project))) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The Azure DevOps shared update plan is missing its organization or project.' -Hint 'Create a new shared update plan from an Azure DevOps application repository target.'
    }
    return $request
}

function Remove-Alm4dSharedUpdateWorkRoot {
    <#
    .SYNOPSIS
        Removes the temporary Git repository used to inspect or update a shared copy.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Cleans the temporary repository created for one CLI invocation.')]
    param([Parameter(Mandatory)][string]$WorkRoot)

    if (Test-Path -LiteralPath $WorkRoot) {
        try { Clear-Alm4dGitAuthentication -RepositoryPath $WorkRoot } catch { Write-Verbose "Could not clear temporary Git authentication: $($_.Exception.Message)" }
        try { Remove-Item -LiteralPath $WorkRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose "Could not remove temporary shared-update repository: $($_.Exception.Message)" }
    }
}

function Get-Alm4dSharedUpdateRemoteState {
    <#
    .SYNOPSIS
        Fetches the shared repository branch and upstream target, then compares history.
    .DESCRIPTION
        Uses an ephemeral Git repository with separate origin and upstream remotes so
        it never touches an application checkout. Platform tokens are written to that
        ephemeral Git config with host-scoped headers; private upstream repositories
        use GitHub authentication just like private shared repositories. Azure DevOps
        project and repository names are percent-encoded in the origin URL. When WorkRoot
        is omitted the temporary directory is removed before returning.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Request,
        [Parameter()][AllowEmptyString()][string]$WorkRoot = ''
    )

    $provider = [string]$Request['sharedProvider']
    $sharedRepository = ConvertTo-Alm4dSharedRepositoryName -Value ([string]$Request['sharedRepository']) -Provider $provider
    $branch = [string]$Request['branch']
    $upstreamRepository = ConvertTo-Alm4dSharedGitHubRepositoryName -Value ([string]$Request['upstreamRepository'])
    $upstreamRef = [string]$Request['upstreamRef']
    $sharedUrl = if ($provider -eq 'GitHub') {
        "https://github.com/$sharedRepository.git"
    }
    elseif ($provider -eq 'GitLab') {
        "$(Get-Alm4dGitLabBaseUrl)/$sharedRepository.git"
    }
    else {
        Get-Alm4dAzureDevOpsRepositoryUrl -Organization ([string]$Request['organization']) -Project ([string]$Request['project']) -Repository $sharedRepository
    }
    $upstreamUrl = "https://github.com/$upstreamRepository.git"

    $ownsWorkRoot = [string]::IsNullOrWhiteSpace($WorkRoot)
    if ($ownsWorkRoot) { $WorkRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-shared-update-" + [guid]::NewGuid().ToString('n')) }
    if (-not (Test-Path -LiteralPath $WorkRoot)) { $null = New-Item -ItemType Directory -Path $WorkRoot -Force }

    try {
        $init = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('init', '--quiet', $WorkRoot)
        if ($init.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'shared_repository_fetch_failed' -Message "Could not prepare a temporary repository for the shared update: $(($init.StdErr + $init.StdOut).Trim())"
        }
        $origin = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'remote', 'add', 'origin', $sharedUrl)
        $upstream = if ($origin.ExitCode -eq 0) {
            Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'remote', 'add', 'upstream', $upstreamUrl)
        }
        else { $origin }
        if ($origin.ExitCode -ne 0 -or $upstream.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'shared_repository_fetch_failed' -Message "Could not configure the shared update remotes: $(($upstream.StdErr + $upstream.StdOut).Trim())"
        }

        Set-Alm4dSharedWorkRepositoryGitAuthentication -RepositoryPath $WorkRoot -SharedProvider $provider -SharedRepositoryUrl $sharedUrl -UpstreamRepository $upstreamRepository

        $sharedRefspec = "+refs/heads/${branch}:refs/remotes/origin/${branch}"
        $fetchShared = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'fetch', '--no-tags', '--quiet', 'origin', $sharedRefspec)
        if ($fetchShared.ExitCode -ne 0) {
            $message = ($fetchShared.StdErr + "`n" + $fetchShared.StdOut).Trim()
            if ($message -match '(?i)couldn''t find remote ref|could not find remote ref|unknown revision|not our ref') {
                Stop-Alm4d -ExitCode 4 -Code 'shared_branch_not_found' -Message "The shared repository branch '$branch' was not found in '$sharedRepository'." -Hint 'Check provider, repository and ref in alm-config.psd1; fast-forward moves a branch named by ref.'
            }
            $exitCode = if ($message -match '(?i)auth|permission|denied|could not read username|not found|401|403') { 3 } else { 4 }
            Stop-Alm4d -ExitCode $exitCode -Code 'shared_repository_fetch_failed' -Message "Could not fetch branch '$branch' from shared repository '$sharedRepository': $message" -Hint 'Check the shared repository, branch and platform sign-in, then retry.'
        }

        $targetCommit = ''
        $fetchUpstream = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'fetch', '--no-tags', '--quiet', 'upstream', $upstreamRef)
        $upstreamMessage = ($fetchUpstream.StdErr + "`n" + $fetchUpstream.StdOut).Trim()
        if ($fetchUpstream.ExitCode -eq 0) {
            $resolve = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'rev-parse', '--verify', 'FETCH_HEAD^{commit}')
            if ($resolve.ExitCode -eq 0) { $targetCommit = $resolve.StdOut.Trim() }
        }
        else {
            # Some servers do not advertise direct fetch by commit SHA. Fetch all refs
            # and retry resolution before reporting the upstream target missing. The full
            # fetch stores branches under refs/remotes/upstream and tags under refs/tags,
            # so a branch or tag name is also resolved from those namespaces.
            $fullFetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'fetch', '--no-tags', '--quiet', 'upstream')
            if ($fullFetch.ExitCode -eq 0) {
                foreach ($candidate in @("${upstreamRef}^{commit}", "refs/remotes/upstream/$upstreamRef^{commit}", "refs/tags/$upstreamRef^{commit}")) {
                    $resolve = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'rev-parse', '--verify', $candidate)
                    if ($resolve.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($resolve.StdOut)) {
                        $targetCommit = $resolve.StdOut.Trim()
                        break
                    }
                }
            }
            else {
                $upstreamMessage = ($fullFetch.StdErr + "`n" + $fullFetch.StdOut).Trim()
            }
        }
        if (-not $targetCommit) {
            if ($upstreamMessage -match '(?i)auth|permission|denied|could not read username|not found|401|403' -and $upstreamMessage -notmatch '(?i)couldn''t find remote ref|unknown revision') {
                Stop-Alm4d -ExitCode 3 -Code 'upstream_repository_fetch_failed' -Message "Could not fetch upstream repository '$upstreamRepository' at '$upstreamRef': $upstreamMessage" -Hint 'Sign in to GitHub or set GH_TOKEN or GITHUB_TOKEN, and check the upstream repository and ref.'
            }
            Stop-Alm4d -ExitCode 4 -Code 'upstream_ref_not_found' -Message "Could not resolve upstream ref '$upstreamRef' in '$upstreamRepository'." -Hint 'Check --upstream-github and --upstream-ref, and sign in to GitHub if the upstream is private.'
        }

        $currentResult = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'rev-parse', '--verify', "refs/remotes/origin/${branch}^{commit}")
        if ($currentResult.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($currentResult.StdOut)) {
            Stop-Alm4d -ExitCode 4 -Code 'shared_branch_not_found' -Message "Could not resolve shared repository branch '$branch' in '$sharedRepository'." -Hint 'Check provider, repository and ref in alm-config.psd1.'
        }
        $currentCommit = $currentResult.StdOut.Trim()

        $relationship = 'up-to-date'
        if ($currentCommit -ne $targetCommit) {
            $fastForward = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'merge-base', '--is-ancestor', $currentCommit, $targetCommit)
            if ($fastForward.ExitCode -eq 0) { $relationship = 'fast-forward' }
            else {
                $ahead = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'merge-base', '--is-ancestor', $targetCommit, $currentCommit)
                $relationship = if ($ahead.ExitCode -eq 0) { 'ahead' } else { 'diverged' }
            }
        }

        return [pscustomobject]@{
            CurrentCommit = $currentCommit
            TargetCommit  = $targetCommit
            Relationship  = $relationship
            SharedUrl     = $sharedUrl
        }
    }
    finally {
        if ($ownsWorkRoot) { Remove-Alm4dSharedUpdateWorkRoot -WorkRoot $WorkRoot }
    }
}

function Get-Alm4dSharedUpdatePlan {
    <#
    .SYNOPSIS
        Plans a shared repository update action for the current application target.
    .DESCRIPTION
        Supports fast-forward updates of the configured shared repository branch from
        a GitHub upstream (the public ALM4Dataverse repository by default). Rebase,
        reset and backup plans stay blocked with guidance. Diverged history is a
        non-retryable conflict error because fast-forward cannot resolve it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Intent
    )

    $actions = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $blockers = [System.Collections.Generic.List[string]]::new()
    $options = if ($Intent['options'] -is [System.Collections.IDictionary]) { $Intent['options'] } else { @{} }

    $strategy = ([string](Get-Alm4dIntentOption -Options $options -Name 'strategy' -Default 'fast-forward')).Trim().ToLowerInvariant()
    if ($strategy -notin @('fast-forward', 'rebase', 'reset')) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Shared update strategy '$strategy' is not supported." -Hint 'Use fast-forward. Rebase and reset are not implemented by alm4d yet.'
    }
    $backup = [bool](Get-Alm4dIntentOption -Options $options -Name 'backup' -Default $false)
    $upstreamOption = [string](Get-Alm4dIntentOption -Options $options -Name 'upstream-ref' -Default '')
    $explicitUpstream = ConvertTo-Alm4dSharedGitHubRepositoryName -Value ([string](Get-Alm4dIntentOption -Options $options -Name 'upstream-github' -Default ''))
    if ($explicitUpstream -and $explicitUpstream -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "The upstream GitHub repository '$explicitUpstream' must use owner/repository format." -Hint 'Pass --upstream-github owner/repository.'
    }
    if ($upstreamOption -match '\s') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Upstream ref '$upstreamOption' is not valid." -Hint 'Pass a branch, tag or commit without whitespace.'
    }

    if ($strategy -in @('rebase', 'reset')) {
        $blockers.Add("The '$strategy' strategy is not implemented by alm4d yet, so no shared repository history was changed. Use the setup wizard to choose Rebase or Reset, or resolve the update through a pull request.")
        return [pscustomobject]@{ Actions = @(); Warnings = @(); Blockers = @($blockers) }
    }
    if ($backup) {
        $blockers.Add('A fast-forward update does not rewrite history, so no backup branch is created. Pass --backup off to plan the fast-forward update.')
        return [pscustomobject]@{ Actions = @(); Warnings = @(); Blockers = @($blockers) }
    }

    $sharedProviderRaw = [string](Get-Alm4dMapValue -Map $Target.Config -Key 'provider')
    $sharedProvider = if ($sharedProviderRaw -ieq 'GitHub') { 'GitHub' } elseif ($sharedProviderRaw -in @('azDO', 'AzureDevOps')) { 'azDO' } elseif ($sharedProviderRaw -ieq 'GitLab') { 'GitLab' } else { '' }
    $sharedRepository = ConvertTo-Alm4dSharedRepositoryName -Value ([string](Get-Alm4dMapValue -Map $Target.Config -Key 'repository')) -Provider $sharedProvider
    $branch = ([string](Get-Alm4dMapValue -Map $Target.Config -Key 'ref')).Trim()
    if ($branch.StartsWith('refs/heads/', [StringComparison]::OrdinalIgnoreCase)) { $branch = $branch.Substring('refs/heads/'.Length) }
    if (-not $sharedProvider) { $blockers.Add('The configured shared source must use GitHub, Azure DevOps or GitLab. Set provider, repository and ref in alm-config.psd1.') }
    if ([string]::IsNullOrWhiteSpace($sharedRepository)) { $blockers.Add('The shared source repository is not configured in alm-config.psd1.') }
    if ([string]::IsNullOrWhiteSpace($branch)) { $blockers.Add('The shared source branch or ref is not configured in alm-config.psd1.') }
    if ($blockers.Count -gt 0) { return [pscustomobject]@{ Actions = @(); Warnings = @(); Blockers = @($blockers) } }

    $upstreamRepository = Resolve-Alm4dSharedUpstreamRepository -Options $options -SharedProvider $sharedProvider -SharedRepository $sharedRepository -Branch $branch -Organization ([string]$Target.Organization) -Project ([string]$Target.Project)
    if ($upstreamRepository -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "The upstream GitHub repository '$upstreamRepository' must use owner/repository format." -Hint 'Pass --upstream-github owner/repository.'
    }
    $upstreamRef = Resolve-Alm4dSharedUpstreamRef -Options $options -UpstreamRepository $upstreamRepository -DefaultRef $branch

    if ($branch -match '^[0-9a-fA-F]{40}$' -or $branch.StartsWith('refs/', [StringComparison]::OrdinalIgnoreCase)) {
        $blockers.Add("The configured shared ref '$branch' is not a branch. Fast-forward moves a branch, so point ref at the shared branch you want to update.")
        return [pscustomobject]@{ Actions = @(); Warnings = @(); Blockers = @($blockers) }
    }
    if ($sharedProvider -eq 'GitHub') {
        if ($sharedRepository -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') {
            $blockers.Add("The configured GitHub shared repository '$sharedRepository' must use owner/repository format.")
        }
        elseif ($sharedRepository -ieq $upstreamRepository) {
            $blockers.Add("The configured shared repository '$sharedRepository' is the upstream repository itself and is never modified. Configure a GitHub fork or Azure Repos copy before updating.")
        }
    }
    elseif ($sharedProvider -eq 'GitLab') {
        if ($sharedRepository -notmatch '^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+$') {
            $blockers.Add("The configured GitLab shared project '$sharedRepository' must use group/project format, including nested groups.")
        }
        elseif ($sharedRepository -ieq $upstreamRepository) {
            $blockers.Add("The configured shared repository '$sharedRepository' is the upstream repository itself and is never modified. Configure a GitLab fork or copy before updating.")
        }
    }
    else {
        if ($sharedRepository -match '[/\\]' -or $sharedRepository -in @('.', '..')) {
            $blockers.Add("The configured Azure DevOps shared repository '$sharedRepository' must be a repository name in the application project.")
        }
        elseif ([string]::IsNullOrWhiteSpace([string]$Target.Organization) -or [string]::IsNullOrWhiteSpace([string]$Target.Project)) {
            $blockers.Add('Azure DevOps shared repository updates require an application target resolved to an organization and project.')
        }
    }
    if ($blockers.Count -gt 0) { return [pscustomobject]@{ Actions = @(); Warnings = @(); Blockers = @($blockers) } }

    $request = @{
        sharedProvider     = $sharedProvider
        sharedRepository   = $sharedRepository
        branch             = $branch
        organization       = [string]$Target.Organization
        project            = [string]$Target.Project
        upstreamRepository = $upstreamRepository
        upstreamRef        = $upstreamRef
    }
    $state = Get-Alm4dSharedUpdateRemoteState -Request $request
    if ($state.Relationship -eq 'diverged') {
        Stop-Alm4d -ExitCode 4 -Code 'shared_update_diverged' `
            -Message "Shared repository '$sharedRepository' branch '$branch' has diverged from upstream '$upstreamRepository' at '$upstreamRef' (shared $($state.CurrentCommit), target $($state.TargetCommit))." `
            -Hint 'Fast-forward is not possible. Merge upstream through a pull request, or use setup to choose Rebase or Reset. Rebase and Reset are not yet available in alm4d.' `
            -Details @{ sharedRepository = $sharedRepository; branch = $branch; currentCommit = $state.CurrentCommit; targetCommit = $state.TargetCommit; upstreamRepository = $upstreamRepository; upstreamRef = $upstreamRef }
    }

    if ($state.Relationship -eq 'up-to-date') {
        $title = "Verify shared repository '$sharedRepository' branch '$branch' is up to date"
        $summary = "Shared repository '$sharedRepository' branch '$branch' is already up to date at $($state.CurrentCommit) (upstream '$upstreamRepository' at '$upstreamRef'; strategy fast-forward; backup: none)."
    }
    elseif ($state.Relationship -eq 'ahead') {
        $title = "Leave shared repository '$sharedRepository' branch '$branch' unchanged"
        $summary = "Shared repository '$sharedRepository' branch '$branch' at $($state.CurrentCommit) is ahead of upstream '$upstreamRepository' target $($state.TargetCommit) at '$upstreamRef'; no update is required (strategy fast-forward; backup: none)."
    }
    else {
        $title = "Fast-forward shared repository '$sharedRepository' branch '$branch'"
        $summary = "Move shared repository '$sharedRepository' branch '$branch' from $($state.CurrentCommit) to $($state.TargetCommit) from upstream '$upstreamRepository' at '$upstreamRef' (strategy fast-forward; backup: none)."
    }
    $payload = @{
        strategy           = 'fast-forward'
        sharedProvider     = $sharedProvider
        sharedRepository   = $sharedRepository
        branch             = $branch
        organization       = [string]$Target.Organization
        project            = [string]$Target.Project
        currentCommit      = $state.CurrentCommit
        targetCommit       = $state.TargetCommit
        relationship       = $state.Relationship
        upstreamRepository = $upstreamRepository
        upstreamRef        = $upstreamRef
        backup             = $false
    }
    $null = Add-Alm4dPlanAction -Actions $actions -Type 'shared.repository.update' -Title $title -Summary $summary -Payload $payload
    return [pscustomobject]@{ Actions = @($actions); Warnings = @($warnings); Blockers = @($blockers) }
}

function Assert-Alm4dSharedUpdatePlanCurrent {
    <#
    .SYNOPSIS
        Refuses to apply a shared update plan when either remote moved after planning.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Checks remote state before apply and does not change the remote.')]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Action)

    $payload = $Action['payload']
    if ($payload -isnot [System.Collections.IDictionary]) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The shared update action is missing its planned details.' -Hint 'Create a new shared update plan.'
    }
    if ([string](Get-Alm4dMapValue -Map $payload -Key 'strategy') -ne 'fast-forward') {
        Stop-Alm4d -ExitCode 4 -Code 'unsupported_action' -Message 'Only fast-forward shared repository updates can be applied by alm4d.' -Hint 'Create a new fast-forward plan or use the setup wizard.'
    }
    $request = Get-Alm4dSharedUpdateRequestFromPayload -Payload $payload
    $state = Get-Alm4dSharedUpdateRemoteState -Request $request
    $sharedRepository = [string]$request['sharedRepository']
    $branch = [string]$request['branch']
    $plannedCurrent = [string](Get-Alm4dMapValue -Map $payload -Key 'currentCommit')
    $plannedTarget = [string](Get-Alm4dMapValue -Map $payload -Key 'targetCommit')
    if ($state.CurrentCommit -ne $plannedCurrent) {
        Stop-Alm4d -ExitCode 4 -Code 'plan_stale' `
            -Message "Shared repository '$sharedRepository' branch '$branch' moved from $plannedCurrent to $($state.CurrentCommit) after planning." `
            -Hint 'Create a new shared update plan against the current shared repository state.'
    }
    if ($state.TargetCommit -ne $plannedTarget) {
        Stop-Alm4d -ExitCode 4 -Code 'plan_stale' `
            -Message "Upstream '$($request['upstreamRepository'])' at '$($request['upstreamRef'])' moved from $plannedTarget to $($state.TargetCommit) after planning." `
            -Hint 'Create a new shared update plan against the current upstream state.'
    }
}

function Invoke-Alm4dSharedRepositoryUpdateAction {
    <#
    .SYNOPSIS
        Applies one planned fast-forward shared repository update.
    .DESCRIPTION
        Rechecks both remote commits before pushing, uses a plain non-force push so the
        server still rejects a concurrent rewrite, and verifies the remote branch tip
        afterwards. A push whose result cannot be verified is marked unconfirmed so the
        apply engine does not retry it blindly.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Action)

    $payload = $Action['payload']
    if ($payload -isnot [System.Collections.IDictionary]) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The shared update action is missing its planned details.' -Hint 'Create a new shared update plan.'
    }
    if ([string](Get-Alm4dMapValue -Map $payload -Key 'strategy') -ne 'fast-forward') {
        Stop-Alm4d -ExitCode 4 -Code 'unsupported_action' -Message 'Only fast-forward shared repository updates can be applied by alm4d.' -Hint 'Create a new fast-forward plan or use the setup wizard.'
    }
    $request = Get-Alm4dSharedUpdateRequestFromPayload -Payload $payload
    $sharedRepository = [string]$request['sharedRepository']
    $branch = [string]$request['branch']
    $plannedCurrent = [string](Get-Alm4dMapValue -Map $payload -Key 'currentCommit')
    $plannedTarget = [string](Get-Alm4dMapValue -Map $payload -Key 'targetCommit')
    $workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-shared-update-" + [guid]::NewGuid().ToString('n'))
    $null = New-Item -ItemType Directory -Path $workRoot -Force
    try {
        $state = Get-Alm4dSharedUpdateRemoteState -Request $request -WorkRoot $workRoot
        if ($state.CurrentCommit -ne $plannedCurrent) {
            Stop-Alm4d -ExitCode 4 -Code 'plan_stale' -Message "Shared repository '$sharedRepository' branch '$branch' moved from $plannedCurrent to $($state.CurrentCommit) after planning." -Hint 'Create a new shared update plan against the current shared repository state.'
        }
        if ($state.TargetCommit -ne $plannedTarget) {
            Stop-Alm4d -ExitCode 4 -Code 'plan_stale' -Message "Upstream '$($request['upstreamRepository'])' at '$($request['upstreamRef'])' moved from $plannedTarget to $($state.TargetCommit) after planning." -Hint 'Create a new shared update plan against the current upstream state.'
        }
        if ($state.Relationship -in @('up-to-date', 'ahead')) {
            $summary = if ($state.Relationship -eq 'up-to-date') {
                "Shared repository '$sharedRepository' branch '$branch' is already up to date at $($state.CurrentCommit)."
            }
            else {
                "Shared repository '$sharedRepository' branch '$branch' is ahead of upstream '$($request['upstreamRepository'])' at '$($request['upstreamRef'])'; no update was required."
            }
            return [pscustomobject]@{
                Summary            = $summary
                SharedProvider     = $request['sharedProvider']
                SharedRepository   = $sharedRepository
                Branch             = $branch
                CurrentCommit      = $state.CurrentCommit
                TargetCommit       = $state.TargetCommit
                UpstreamRepository = $request['upstreamRepository']
                UpstreamRef        = $request['upstreamRef']
                Strategy           = 'fast-forward'
                BackupCreated      = $false
                Changed            = $false
            }
        }
        if ($state.Relationship -ne 'fast-forward') {
            Stop-Alm4d -ExitCode 4 -Code 'shared_update_diverged' -Message "Shared repository '$sharedRepository' branch '$branch' has diverged from upstream '$($request['upstreamRepository'])' at '$($request['upstreamRef'])'." -Hint 'Fast-forward is not possible. Merge upstream through a pull request, or use setup to choose Rebase or Reset.'
        }

        $push = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'push', '--quiet', 'origin', "${plannedTarget}:refs/heads/$branch")
        if ($push.ExitCode -ne 0) {
            $message = ($push.StdErr + "`n" + $push.StdOut).Trim()
            $hint = if ($message -match '(?i)non-fast-forward|fetch first|rejected') {
                'The shared repository branch changed or rejected the fast-forward. Create a new shared update plan.'
            }
            else {
                'Check the shared repository write permissions and platform sign-in, then retry.'
            }
            Stop-Alm4d -ExitCode 4 -Code 'shared_update_push_failed' -Message "Could not fast-forward shared repository '$sharedRepository' branch '$branch': $message" -Hint $hint
        }
        $verify = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'ls-remote', 'origin', "refs/heads/$branch")
        $remoteCommit = ''
        if ($verify.ExitCode -eq 0 -and $verify.StdOut.Trim()) { $remoteCommit = ($verify.StdOut.Trim() -split '\s+')[0] }
        if ($verify.ExitCode -ne 0 -or $remoteCommit -ne $plannedTarget) {
            Stop-Alm4d -ExitCode 4 -Code 'shared_update_unconfirmed' -Message "Could not confirm that shared repository '$sharedRepository' branch '$branch' reached $plannedTarget after pushing." -Hint 'Inspect the shared repository branch before retrying; the update may already have been applied.' -Details @{ unconfirmed = $true; sharedRepository = $sharedRepository; branch = $branch; targetCommit = $plannedTarget }
        }
        $summary = "Fast-forwarded shared repository '$sharedRepository' branch '$branch' from $($state.CurrentCommit) to $plannedTarget."
        return [pscustomobject]@{
            Summary            = $summary
            SharedProvider     = $request['sharedProvider']
            SharedRepository   = $sharedRepository
            Branch             = $branch
            CurrentCommit      = $state.CurrentCommit
            TargetCommit       = $plannedTarget
            UpstreamRepository = $request['upstreamRepository']
            UpstreamRef        = $request['upstreamRef']
            Strategy           = 'fast-forward'
            BackupCreated      = $false
            Changed            = $true
        }
    }
    finally {
        Remove-Alm4dSharedUpdateWorkRoot -WorkRoot $workRoot
    }
}

function Get-Alm4dSharedCreateRequestFromPayload {
    <#
    .SYNOPSIS
        Builds the shared-repository creation or seed request stored on a planned action.
    .DESCRIPTION
        Persisted actions carry the resolved target and upstream details so apply does
        not depend on the original selector or an edited application checkout. Reject
        incomplete requests before building remote URLs or calling a provider.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Payload)

    $provider = [string](Get-Alm4dMapValue -Map $Payload -Key 'sharedProvider' -Default ([string](Get-Alm4dMapValue -Map $Payload -Key 'provider')))
    $request = @{
        sharedProvider     = $provider
        sharedRepository   = [string](Get-Alm4dMapValue -Map $Payload -Key 'repository')
        owner              = [string](Get-Alm4dMapValue -Map $Payload -Key 'owner')
        repoName           = [string](Get-Alm4dMapValue -Map $Payload -Key 'repoName')
        organization       = [string](Get-Alm4dMapValue -Map $Payload -Key 'organization')
        project            = [string](Get-Alm4dMapValue -Map $Payload -Key 'project')
        branch             = [string](Get-Alm4dMapValue -Map $Payload -Key 'branch')
        visibility         = ([string](Get-Alm4dMapValue -Map $Payload -Key 'visibility' -Default 'private')).ToLowerInvariant()
        upstreamRepository = ConvertTo-Alm4dSharedGitHubRepositoryName -Value ([string](Get-Alm4dMapValue -Map $Payload -Key 'upstreamRepository'))
        upstreamRef        = [string](Get-Alm4dMapValue -Map $Payload -Key 'upstreamRef')
        targetCommit       = [string](Get-Alm4dMapValue -Map $Payload -Key 'targetCommit')
    }
    if ($request.sharedProvider -notin @('GitHub', 'azDO', 'GitLab') -or
        [string]::IsNullOrWhiteSpace($request.sharedRepository) -or
        [string]::IsNullOrWhiteSpace($request.branch) -or
        [string]::IsNullOrWhiteSpace($request.upstreamRepository) -or
        [string]::IsNullOrWhiteSpace($request.upstreamRef) -or
        $request.visibility -notin @('private', 'public')) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The shared create plan is missing its resolved repository, branch or upstream target.' -Hint 'Create a new shared create plan.'
    }
    if ($request.sharedProvider -in @('GitHub', 'GitLab') -and ([string]::IsNullOrWhiteSpace($request.repoName) -or [string]::IsNullOrWhiteSpace($request.owner))) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The GitHub or GitLab shared create plan is missing its owner or repository name.' -Hint 'Create a new shared create plan.'
    }
    if ($request.sharedProvider -eq 'azDO' -and
        ([string]::IsNullOrWhiteSpace($request.organization) -or [string]::IsNullOrWhiteSpace($request.project) -or [string]::IsNullOrWhiteSpace($request.repoName))) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The Azure DevOps shared create plan is missing its organization, project or repository name.' -Hint 'Create a new shared create plan from an Azure DevOps target.'
    }
    return $request
}

function Get-Alm4dSharedCreateUpstreamCommitInRepository {
    <#
    .SYNOPSIS
        Fetches the upstream ref in a prepared temporary repository and returns its commit.
    .DESCRIPTION
        Uses the existing upstream remote and host-scoped credential headers. Some servers
        do not fetch a commit or ref directly; fetch all refs and resolve the target before
        reporting it missing.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$WorkRoot,
        [Parameter(Mandatory)][string]$UpstreamRepository,
        [Parameter(Mandatory)][string]$UpstreamRef
    )

    $fetchUpstream = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'fetch', '--no-tags', '--quiet', 'upstream', $UpstreamRef)
    $upstreamMessage = ($fetchUpstream.StdErr + "`n" + $fetchUpstream.StdOut).Trim()
    if ($fetchUpstream.ExitCode -eq 0) {
        $resolve = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'rev-parse', '--verify', 'FETCH_HEAD^{commit}')
        if ($resolve.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($resolve.StdOut)) { return $resolve.StdOut.Trim() }
    }
    else {
        $fullFetch = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'fetch', '--no-tags', '--quiet', 'upstream')
        if ($fullFetch.ExitCode -eq 0) {
            foreach ($candidate in @("$UpstreamRef^{commit}", "refs/remotes/upstream/$UpstreamRef^{commit}", "refs/tags/$UpstreamRef^{commit}")) {
                $resolve = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $WorkRoot, 'rev-parse', '--verify', $candidate)
                if ($resolve.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($resolve.StdOut)) { return $resolve.StdOut.Trim() }
            }
        }
        else {
            $upstreamMessage = ($fullFetch.StdErr + "`n" + $fullFetch.StdOut).Trim()
        }
    }
    if ($upstreamMessage -match '(?i)auth|permission|denied|could not read username|not found|401|403' -and $upstreamMessage -notmatch '(?i)couldn''t find remote ref|unknown revision') {
        Stop-Alm4d -ExitCode 3 -Code 'upstream_repository_fetch_failed' -Message "Could not fetch upstream repository '$UpstreamRepository' at '$UpstreamRef': $upstreamMessage" -Hint 'Sign in to GitHub or set GH_TOKEN or GITHUB_TOKEN, and check the upstream repository and ref.'
    }
    Stop-Alm4d -ExitCode 4 -Code 'upstream_ref_not_found' -Message "Could not resolve upstream ref '$UpstreamRef' in '$UpstreamRepository'." -Hint 'Check --upstream-github and --upstream-ref, and sign in to GitHub if the upstream is private.'
}

function Get-Alm4dSharedCreateUpstreamCommit {
    <#
    .SYNOPSIS
        Resolves an upstream repository ref to a commit in a temporary repository.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$UpstreamRepository,
        [Parameter(Mandatory)][string]$UpstreamRef
    )

    $workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-shared-create-check-" + [guid]::NewGuid().ToString('n'))
    $null = New-Item -ItemType Directory -Path $workRoot -Force
    try {
        $upstreamRepositoryName = ConvertTo-Alm4dSharedGitHubRepositoryName -Value $UpstreamRepository
        $init = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('init', '--quiet', $workRoot)
        if ($init.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'upstream_repository_fetch_failed' -Message "Could not prepare a temporary repository for the shared create plan: $(($init.StdErr + $init.StdOut).Trim())"
        }
        $upstream = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'remote', 'add', 'upstream', "https://github.com/$upstreamRepositoryName.git")
        if ($upstream.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'upstream_repository_fetch_failed' -Message "Could not configure the upstream remote for '$UpstreamRepository': $(($upstream.StdErr + $upstream.StdOut).Trim())"
        }
        Set-Alm4dSharedWorkRepositoryGitAuthentication -RepositoryPath $workRoot -UpstreamRepository $upstreamRepositoryName
        return (Get-Alm4dSharedCreateUpstreamCommitInRepository -WorkRoot $workRoot -UpstreamRepository $upstreamRepositoryName -UpstreamRef $UpstreamRef)
    }
    finally {
        Remove-Alm4dSharedUpdateWorkRoot -WorkRoot $workRoot
    }
}

function Test-Alm4dSharedCreateTargetRepository {
    <#
    .SYNOPSIS
        Checks whether the target shared repository already exists.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Request)

    if ([string]$Request['sharedProvider'] -eq 'GitHub') {
        $existing = Invoke-Alm4dGitHubApi -Endpoint "repos/$($Request['sharedRepository'])" -Optional
        return ($null -ne $existing)
    }
    if ([string]$Request['sharedProvider'] -eq 'GitLab') {
        $existing = Invoke-Alm4dGitLabApi -Path "projects/$([uri]::EscapeDataString([string]$Request['sharedRepository']))" -Optional
        return ($null -ne $existing)
    }
    $response = Invoke-Alm4dAzDoApi -Organization ([string]$Request['organization']) -Project ([string]$Request['project']) -Path 'git/repositories?api-version=7.1'
    foreach ($repository in @(Get-Alm4dMapValue -Map $response -Key 'value' -Default @())) {
        if ([string](Get-Alm4dMapValue -Map $repository -Key 'name') -ieq [string]$Request['repoName']) { return $true }
    }
    return $false
}

function Get-Alm4dSharedCreatePlan {
    <#
    .SYNOPSIS
        Plans creation and seeding of a shared repository copy from a GitHub upstream.
    .DESCRIPTION
        Validates the target selector, provider rules, novelty of the target repository
        and the upstream ref. Produces separate create and seed actions so apply can
        report and resume them independently. Azure Repos creates private repositories;
        GitHub supports private repositories and public forks.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Target,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Intent
    )

    $actions = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    $blockers = [System.Collections.Generic.List[string]]::new()
    $options = if ($Intent['options'] -is [System.Collections.IDictionary]) { $Intent['options'] } else { @{} }

    if ([string]$Target.Mode -eq 'Local') {
        $blockers.Add('shared create requires a GitHub, Azure DevOps or GitLab target that names the shared repository to create.')
        return [pscustomobject]@{ Actions = @(); Warnings = @(); Blockers = @($blockers) }
    }
    if ($Target.Provider -eq 'GitHub') { $provider = 'GitHub' }
    elseif ($Target.Provider -in @('azDO', 'AzureDevOps')) { $provider = 'azDO' }
    elseif ($Target.Provider -eq 'GitLab') { $provider = 'GitLab' }
    else {
        $blockers.Add('shared create requires a GitHub, Azure DevOps or GitLab target.')
        return [pscustomobject]@{ Actions = @(); Warnings = @(); Blockers = @($blockers) }
    }

    $visibility = ([string](Get-Alm4dIntentOption -Options $options -Name 'visibility' -Default 'private')).Trim().ToLowerInvariant()
    if ($visibility -notin @('private', 'public')) {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Shared repository visibility '$visibility' is not supported." -Hint 'Use private or public. Public creates a GitHub fork; private creates a private repository.'
    }
    if ($provider -eq 'azDO' -and $visibility -ne 'private') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message 'Azure Repos shared repositories are created privately; public forks are only available on GitHub.' -Hint 'Use --visibility private or omit the option.'
    }
    $branch = ([string](Get-Alm4dIntentOption -Options $options -Name 'branch' -Default 'main')).Trim()
    if ($branch -notmatch '^[A-Za-z0-9][A-Za-z0-9._/-]*$' -or $branch -match '\.\.|//|/\.|/$|\.lock$|@\{') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Shared repository branch '$branch' is not valid." -Hint 'Pass a simple branch name such as main.'
    }
    $upstreamRepository = Resolve-Alm4dSharedUpstreamRepository -Options $options
    if ($upstreamRepository -notmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "The upstream GitHub repository '$upstreamRepository' must use owner/repository format." -Hint 'Pass --upstream-github owner/repository.'
    }
    $upstreamRef = Resolve-Alm4dSharedUpstreamRef -Options $options -UpstreamRepository $upstreamRepository -DefaultRef 'stable'
    if ([string]::IsNullOrWhiteSpace($upstreamRef) -or $upstreamRef -match '\s') {
        Stop-Alm4d -ExitCode 2 -Code 'invalid_value' -Message "Upstream ref '$upstreamRef' is not valid." -Hint 'Pass a branch, tag or commit without whitespace.'
    }

    if ($provider -in @('GitHub', 'GitLab')) {
        $owner = [string]$Target.Owner
        $repoName = [string]$Target.RepoName
        $repository = [string]$Target.Repository
        if ([string]::IsNullOrWhiteSpace($owner) -or [string]::IsNullOrWhiteSpace($repoName)) {
            $blockers.Add("The $provider shared repository target must use group/project format.")
        }
        elseif ($repository -ieq $upstreamRepository) {
            $blockers.Add("The target repository '$repository' is the upstream repository itself and cannot be created as a shared copy.")
        }
        else {
            $request = @{ sharedProvider = $provider; sharedRepository = $repository; owner = $owner; repoName = $repoName; visibility = $visibility }
            if (Test-Alm4dSharedCreateTargetRepository -Request $request) {
                $blockers.Add("$provider repository '$repository' already exists. Choose a different name, or use alm4d shared source set to select it.")
            }
        }
    }
    else {
        $organization = [string]$Target.Organization
        $project = [string]$Target.Project
        $repoName = [string]$Target.RepoName
        $repository = if ($organization -and $project -and $repoName) { "$organization/$project/$repoName" } else { [string]$Target.Repository }
        if ([string]::IsNullOrWhiteSpace($organization) -or [string]::IsNullOrWhiteSpace($project) -or [string]::IsNullOrWhiteSpace($repoName)) {
            $blockers.Add('The Azure DevOps shared repository target must use organization/project/repository format.')
        }
        else {
            $request = @{ sharedProvider = 'azDO'; sharedRepository = $repository; organization = $organization; project = $project; repoName = $repoName; visibility = 'private' }
            if (Test-Alm4dSharedCreateTargetRepository -Request $request) {
                $blockers.Add("Azure DevOps repository '$repoName' already exists in project '$project'. Choose a different name, or use alm4d shared source set to select it.")
            }
        }
    }
    if ($blockers.Count -gt 0) {
        return [pscustomobject]@{ Actions = @(); Warnings = @(); Blockers = @($blockers) }
    }

    $targetCommit = Get-Alm4dSharedCreateUpstreamCommit -UpstreamRepository $upstreamRepository -UpstreamRef $upstreamRef
    $ownerValue = if ($provider -in @('GitHub', 'GitLab')) { [string]$Target.Owner } else { '' }
    $repoNameValue = [string]$Target.RepoName
    $organizationValue = if ($provider -eq 'azDO') { [string]$Target.Organization } else { '' }
    $projectValue = if ($provider -eq 'azDO') { [string]$Target.Project } else { '' }
    $repositoryValue = [string]$Target.Repository
    $creationSummary = if ($provider -eq 'GitHub' -and $visibility -eq 'public') {
        "Fork '$repositoryValue' from '$upstreamRepository' and align branch '$branch' to '$upstreamRef'."
    }
    elseif ($provider -eq 'GitHub') {
        "Create private GitHub repository '$repositoryValue' and seed branch '$branch' from '$upstreamRef'."
    }
    elseif ($provider -eq 'GitLab') {
        "Create GitLab project '$repositoryValue' and seed branch '$branch' from '$upstreamRef'."
    }
    else {
        "Create Azure Repos repository '$repoNameValue' in project '$projectValue' and seed branch '$branch' from '$upstreamRef'."
    }
    $createPayload = @{
        sharedProvider     = $provider
        repository         = $repositoryValue
        owner              = $ownerValue
        repoName           = $repoNameValue
        organization       = $organizationValue
        project            = $projectValue
        visibility         = $visibility
        branch             = $branch
        upstreamRepository = $upstreamRepository
        upstreamRef        = $upstreamRef
        targetCommit       = $targetCommit
    }
    $null = Add-Alm4dPlanAction -Actions $actions -Type 'shared.repository.create' -Title "Create shared repository '$repositoryValue'" -Summary $creationSummary -Payload $createPayload
    $seedSummary = "Push upstream '$upstreamRepository' at '$upstreamRef' ($targetCommit) to branch '$branch' of '$repositoryValue'."
    if ($provider -eq 'GitHub' -and $visibility -eq 'public') {
        $seedSummary = "Align branch '$branch' of fork '$repositoryValue' to upstream '$upstreamRepository' at '$upstreamRef' ($targetCommit)."
    }
    $null = Add-Alm4dPlanAction -Actions $actions -Type 'shared.repository.seed' -Title "Seed shared repository '$repositoryValue' branch '$branch'" -Summary $seedSummary -Payload $createPayload
    return [pscustomobject]@{ Actions = @($actions); Warnings = @($warnings); Blockers = @($blockers) }
}

function Assert-Alm4dSharedCreatePlanCurrent {
    <#
    .SYNOPSIS
        Refuses to apply a shared create plan when the upstream ref moved after planning.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Checks upstream state before apply and does not change any repository.')]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Action)

    $payload = $Action['payload']
    if ($payload -isnot [System.Collections.IDictionary]) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The shared create action is missing its planned details.' -Hint 'Create a new shared create plan.'
    }
    $request = Get-Alm4dSharedCreateRequestFromPayload -Payload $payload
    $plannedTarget = [string]$request['targetCommit']
    $currentTarget = Get-Alm4dSharedCreateUpstreamCommit -UpstreamRepository ([string]$request['upstreamRepository']) -UpstreamRef ([string]$request['upstreamRef'])
    if ([string]::IsNullOrWhiteSpace($plannedTarget) -or $currentTarget -ne $plannedTarget) {
        Stop-Alm4d -ExitCode 4 -Code 'plan_stale' `
            -Message "Upstream '$($request['upstreamRepository'])' at '$($request['upstreamRef'])' moved from $plannedTarget to $currentTarget after planning." `
            -Hint 'Create a new shared create plan against the current upstream state.'
    }
}

function Invoke-Alm4dSharedRepositoryCreateAction {
    <#
    .SYNOPSIS
        Creates the target shared repository through the selected platform API.
    .DESCRIPTION
        GitHub private targets are created as empty private repositories; public targets
        are created as forks of the upstream repository. Azure Repos targets are created
        in the selected project. The seed action initializes content afterwards, so a
        create failure is reported before any history is pushed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Action)

    $payload = $Action['payload']
    if ($payload -isnot [System.Collections.IDictionary]) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The shared create action is missing its planned details.' -Hint 'Create a new shared create plan.'
    }
    $request = Get-Alm4dSharedCreateRequestFromPayload -Payload $payload
    if (Test-Alm4dSharedCreateTargetRepository -Request $request) {
        Stop-Alm4d -ExitCode 4 -Code 'shared_repository_exists' -Message "Shared repository '$($request['sharedRepository'])' already exists." -Hint 'Use alm4d shared source set to reference an existing shared repository, or choose a different target name.'
    }
    if ([string]$request['sharedProvider'] -eq 'GitHub') {
        $user = Invoke-Alm4dGitHubApi -Endpoint 'user'
        $login = [string](Get-Alm4dMapValue -Map $user -Key 'login')
        $owner = [string]$request['owner']
        $repoName = [string]$request['repoName']
        if ([string]$request['visibility'] -eq 'public') {
            $body = @{ name = $repoName }
            if (-not [string]::IsNullOrWhiteSpace($owner) -and -not [string]::IsNullOrWhiteSpace($login) -and $owner -ine $login) {
                $body['organization'] = $owner
            }
            $null = Invoke-Alm4dGitHubApi -Endpoint "repos/$($request['upstreamRepository'])/forks" -Method 'POST' -Body $body
            $ready = $false
            for ($attempt = 0; $attempt -lt 15; $attempt++) {
                $created = Invoke-Alm4dGitHubApi -Endpoint "repos/$($request['sharedRepository'])" -Optional
                if ($null -ne $created) { $ready = $true; break }
                Start-Sleep -Seconds 2
            }
            if (-not $ready) {
                Stop-Alm4d -ExitCode 4 -Code 'shared_repository_unconfirmed' -Message "GitHub did not report the new fork '$($request['sharedRepository'])' as ready." -Hint 'Inspect GitHub before retrying; the fork may already have been created.' -Details @{ unconfirmed = $true; sharedRepository = $request['sharedRepository'] }
            }
            $summary = "Created public GitHub fork '$($request['sharedRepository'])' from '$($request['upstreamRepository'])'."
        }
        else {
            $endpoint = if ([string]::IsNullOrWhiteSpace($owner) -or $owner -ieq $login) { 'user/repos' } else { "orgs/$owner/repos" }
            $body = @{ name = $repoName; private = $true; auto_init = $false }
            $null = Invoke-Alm4dGitHubApi -Endpoint $endpoint -Method 'POST' -Body $body
            $summary = "Created private GitHub repository '$($request['sharedRepository'])'."
        }
        return [pscustomobject]@{ Summary = $summary; SharedProvider = 'GitHub'; SharedRepository = $request['sharedRepository']; Visibility = $request['visibility'] }
    }
    if ([string]$request['sharedProvider'] -eq 'GitLab') {
        $groupPath = [string]$request['owner']
        $body = @{ name = [string]$request['repoName']; path = [string]$request['repoName']; visibility = [string]$request['visibility']; initialize_with_readme = $false }
        if ($groupPath) {
            # Namespaces cover both groups and personal namespaces; the groups API returns 404 for a user.
            $namespace = Invoke-Alm4dGitLabApi -Path "namespaces/$([uri]::EscapeDataString($groupPath))"
            $body['namespace_id'] = [int](Get-Alm4dMapValue -Map $namespace -Key 'id')
        }
        $response = Invoke-Alm4dGitLabApi -Path 'projects' -Method 'POST' -Body $body
        return [pscustomobject]@{
            Summary          = "Created GitLab project '$($response.path_with_namespace)'."
            SharedProvider   = 'GitLab'
            SharedRepository = $request['sharedRepository']
            RepositoryId     = [string](Get-Alm4dMapValue -Map $response -Key 'id' -Default '')
            Url              = [string](Get-Alm4dMapValue -Map $response -Key 'web_url' -Default '')
            Visibility       = [string]$request['visibility']
        }
    }
    $body = @{ name = [string]$request['repoName'] }
    $response = Invoke-Alm4dAzDoApi -Organization ([string]$request['organization']) -Project ([string]$request['project']) -Path 'git/repositories?api-version=7.1' -Method 'POST' -Body $body
    return [pscustomobject]@{
        Summary          = "Created Azure Repos repository '$($request['repoName'])' in project '$($request['project'])'."
        SharedProvider   = 'azDO'
        SharedRepository = $request['sharedRepository']
        RepositoryId     = [string](Get-Alm4dMapValue -Map $response -Key 'id' -Default '')
        Url              = [string](Get-Alm4dMapValue -Map $response -Key 'webUrl' -Default '')
        Visibility       = 'private'
    }
}

function Invoke-Alm4dSharedRepositorySeedAction {
    <#
    .SYNOPSIS
        Seeds or aligns the target shared repository branch from the planned upstream commit.
    .DESCRIPTION
        Re-fetches upstream in an ephemeral repository and refuses to push when the upstream
        ref moved after planning. An absent target branch is created with a normal push; an
        existing branch (such as a newly created fork's branch) is aligned with an explicit
        force-with-lease so concurrent edits are not overwritten. The Azure DevOps target URL
        percent-encodes its organization, project and repository path segments. The remote tip
        is verified after pushing and unconfirmed outcomes are marked so apply does not retry
        blindly.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Action)

    $payload = $Action['payload']
    if ($payload -isnot [System.Collections.IDictionary]) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The shared create seed action is missing its planned details.' -Hint 'Create a new shared create plan.'
    }
    $request = Get-Alm4dSharedCreateRequestFromPayload -Payload $payload
    $provider = [string]$request['sharedProvider']
    $sharedRepository = [string]$request['sharedRepository']
    $branch = [string]$request['branch']
    $plannedTarget = [string]$request['targetCommit']
    if ([string]::IsNullOrWhiteSpace($plannedTarget)) {
        Stop-Alm4d -ExitCode 4 -Code 'invalid_plan' -Message 'The shared create seed action has no planned upstream commit.' -Hint 'Create a new shared create plan.'
    }
    $targetUrl = if ($provider -eq 'GitHub') {
        "https://github.com/$(ConvertTo-Alm4dSharedGitHubRepositoryName -Value $sharedRepository).git"
    }
    elseif ($provider -eq 'GitLab') {
        "$(Get-Alm4dGitLabBaseUrl)/$(ConvertTo-Alm4dSharedGitHubRepositoryName -Value $sharedRepository).git"
    }
    else {
        Get-Alm4dAzureDevOpsRepositoryUrl -Organization ([string]$request['organization']) -Project ([string]$request['project']) -Repository ([string]$request['repoName'])
    }
    $workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-shared-create-" + [guid]::NewGuid().ToString('n'))
    $null = New-Item -ItemType Directory -Path $workRoot -Force
    try {
        $init = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('init', '--quiet', $workRoot)
        if ($init.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'shared_create_failed' -Message "Could not prepare a temporary repository for shared create: $(($init.StdErr + $init.StdOut).Trim())"
        }
        $origin = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'remote', 'add', 'origin', $targetUrl)
        $upstream = if ($origin.ExitCode -eq 0) {
            $upstreamRepositoryName = ConvertTo-Alm4dSharedGitHubRepositoryName -Value ([string]$request['upstreamRepository'])
            Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'remote', 'add', 'upstream', "https://github.com/$upstreamRepositoryName.git")
        }
        else { $origin }
        if ($origin.ExitCode -ne 0 -or $upstream.ExitCode -ne 0) {
            Stop-Alm4d -ExitCode 4 -Code 'shared_create_failed' -Message "Could not configure the shared create remotes: $(($upstream.StdErr + $upstream.StdOut).Trim())"
        }
        Set-Alm4dSharedWorkRepositoryGitAuthentication -RepositoryPath $workRoot -SharedProvider $provider -SharedRepositoryUrl $targetUrl -UpstreamRepository ([string]$request['upstreamRepository'])
        $currentTarget = Get-Alm4dSharedCreateUpstreamCommitInRepository -WorkRoot $workRoot -UpstreamRepository ([string]$request['upstreamRepository']) -UpstreamRef ([string]$request['upstreamRef'])
        if ($currentTarget -ne $plannedTarget) {
            Stop-Alm4d -ExitCode 4 -Code 'plan_stale' -Message "Upstream '$($request['upstreamRepository'])' at '$($request['upstreamRef'])' moved from $plannedTarget to $currentTarget after planning." -Hint 'Create a new shared create plan against the current upstream state.'
        }
        $remoteRef = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'ls-remote', 'origin', "refs/heads/$branch")
        $currentCommit = ''
        if ($remoteRef.ExitCode -eq 0 -and $remoteRef.StdOut.Trim()) { $currentCommit = ($remoteRef.StdOut.Trim() -split '\s+')[0] }
        if ($currentCommit -eq $plannedTarget) {
            return [pscustomobject]@{
                Summary            = "Shared repository '$sharedRepository' branch '$branch' already points to $plannedTarget."
                SharedProvider     = $provider
                SharedRepository   = $sharedRepository
                Branch             = $branch
                TargetCommit       = $plannedTarget
                UpstreamRepository = $request['upstreamRepository']
                UpstreamRef        = $request['upstreamRef']
                Changed            = $false
            }
        }
        $pushArguments = @('-C', $workRoot, 'push', '--quiet')
        if ($currentCommit) { $pushArguments += "--force-with-lease=refs/heads/$branch`:$currentCommit" }
        $pushArguments += @('origin', "${plannedTarget}:refs/heads/$branch")
        $push = Invoke-Alm4dProcess -FilePath 'git' -Arguments $pushArguments
        if ($push.ExitCode -ne 0) {
            $message = ($push.StdErr + "`n" + $push.StdOut).Trim()
            $hint = if ($message -match '(?i)stale info|non-fast-forward|fetch first|rejected') {
                'The target shared repository branch changed during creation. Create a new shared create plan and inspect the repository first.'
            }
            else {
                'Check the shared repository write permissions and platform sign-in, then retry.'
            }
            Stop-Alm4d -ExitCode 4 -Code 'shared_create_push_failed' -Message "Could not seed shared repository '$sharedRepository' branch '$branch': $message" -Hint $hint
        }
        $verify = Invoke-Alm4dProcess -FilePath 'git' -Arguments @('-C', $workRoot, 'ls-remote', 'origin', "refs/heads/$branch")
        $remoteCommit = ''
        if ($verify.ExitCode -eq 0 -and $verify.StdOut.Trim()) { $remoteCommit = ($verify.StdOut.Trim() -split '\s+')[0] }
        if ($verify.ExitCode -ne 0 -or $remoteCommit -ne $plannedTarget) {
            Stop-Alm4d -ExitCode 4 -Code 'shared_create_unconfirmed' -Message "Could not confirm that shared repository '$sharedRepository' branch '$branch' reached $plannedTarget after seeding." -Hint 'Inspect the shared repository branch before retrying; the seed may already have been applied.' -Details @{ unconfirmed = $true; sharedRepository = $sharedRepository; branch = $branch; targetCommit = $plannedTarget }
        }
        $summary = if ($currentCommit) {
            "Aligned shared repository '$sharedRepository' branch '$branch' from $currentCommit to $plannedTarget."
        }
        else {
            "Seeded shared repository '$sharedRepository' branch '$branch' at $plannedTarget from upstream '$($request['upstreamRepository'])' at '$($request['upstreamRef'])'."
        }
        return [pscustomobject]@{
            Summary            = $summary
            SharedProvider     = $provider
            SharedRepository   = $sharedRepository
            Branch             = $branch
            PreviousCommit     = $currentCommit
            TargetCommit       = $plannedTarget
            UpstreamRepository = $request['upstreamRepository']
            UpstreamRef        = $request['upstreamRef']
            Changed            = $true
        }
    }
    finally {
        Remove-Alm4dSharedUpdateWorkRoot -WorkRoot $workRoot
    }
}
