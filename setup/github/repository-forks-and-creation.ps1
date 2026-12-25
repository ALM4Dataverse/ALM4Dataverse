function Get-GitHubAccessibleRepository {
    <#
    .SYNOPSIS
        Returns repositories accessible to the authenticated GitHub account.
    .DESCRIPTION
        Filters the first 100 repositories owned by the user, available through
        organization membership, or accessible as a collaborator. Returns unique,
        sorted objects containing full_name only.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param()

    $repos = Invoke-GhApi -Endpoint 'user/repos?affiliation=owner,collaborator,organization_member&sort=updated&per_page=100'
    if (-not $repos) {
        return @()
    }

    $normalized = @()
    foreach ($repo in @($repos)) {
        $repoFullName = $null

        if ($repo.PSObject.Properties.Name -contains 'full_name' -and -not [string]::IsNullOrWhiteSpace($repo.full_name)) {
            $repoFullName = [string]$repo.full_name
        }
        elseif (
            ($repo.PSObject.Properties.Name -contains 'owner') -and $repo.owner -and
            ($repo.owner.PSObject.Properties.Name -contains 'login') -and -not [string]::IsNullOrWhiteSpace($repo.owner.login) -and
            ($repo.PSObject.Properties.Name -contains 'name') -and -not [string]::IsNullOrWhiteSpace($repo.name)
        ) {
            $repoFullName = "$($repo.owner.login)/$($repo.name)"
        }

        if ([string]::IsNullOrWhiteSpace($repoFullName)) {
            continue
        }

        $normalized += [pscustomobject]@{
            full_name = $repoFullName
        }
    }

    return @($normalized | Sort-Object -Property full_name -Unique)
}

function Resolve-GitHubRepoFullNameFromSource {
    <#
    .SYNOPSIS
        Resolves a GitHub repository full name (owner/repo) from URL, owner/repo text, or a local git repository path.
    .DESCRIPTION
        A local path is inspected through remote.origin.url without changing it.
        Returns Fallback for blank/unrecognized input or an unreadable local origin;
        this helper does not verify that the resulting repository exists.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Source,
        [Parameter()][string]$Fallback = 'ALM4Dataverse/ALM4Dataverse'
    )

    if (-not [string]::IsNullOrWhiteSpace($Source)) {
        $trimmed = $Source.Trim()

        if ($trimmed -match '^[^/\s]+/[^/\s]+$') {
            return $trimmed
        }

        if ($trimmed -match 'github\.com[:/]+([^/]+)/([^/]+?)(?:\.git)?/?$') {
            return "$($Matches[1])/$($Matches[2])"
        }

        if (Test-Path -LiteralPath $trimmed) {
            try {
                $originUrl = (& git -C $trimmed config --get remote.origin.url 2>$null).Trim()
                if (-not [string]::IsNullOrWhiteSpace($originUrl) -and $originUrl -match 'github\.com[:/]+([^/]+)/([^/]+?)(?:\.git)?/?$') {
                    return "$($Matches[1])/$($Matches[2])"
                }
            }
            catch {
                Write-Verbose 'Could not resolve the local repository origin; using the fallback repository.'
            }
        }
    }

    return $Fallback
}

function Resolve-UpstreamGitRemoteSource {
    <#
    .SYNOPSIS
        Resolves an upstream git remote source usable by `git fetch`/`git clone`.
    .DESCRIPTION
        Existing local paths and HTTP/git@ sources pass through; owner/repo expands
        to an HTTPS GitHub URL. Unrecognized input falls back to GitHubFullName.
        Resolution does not test remote connectivity.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$ConfiguredSource,
        [Parameter(Mandatory)][string]$GitHubFullName
    )

    if (-not [string]::IsNullOrWhiteSpace($ConfiguredSource)) {
        $trimmed = $ConfiguredSource.Trim()

        if (Test-Path -LiteralPath $trimmed) {
            return $trimmed
        }

        if ($trimmed -match '^https?://' -or $trimmed -match '^git@') {
            return $trimmed
        }

        if ($trimmed -match '^[^/\s]+/[^/\s]+$') {
            return "https://github.com/$trimmed.git"
        }

        if ($trimmed -match 'github\.com[:/]+([^/]+)/([^/]+?)(?:\.git)?/?$') {
            return "https://github.com/$($Matches[1])/$($Matches[2]).git"
        }
    }

    return "https://github.com/$GitHubFullName.git"
}

function Resolve-GitTargetRefFromRemote {
    <#
    .SYNOPSIS
        Resolves a branch/tag/commit ref against a remote to a local git ref for checkout/merge operations.
    .DESCRIPTION
        Uses the first ls-remote match: branches become RemoteName/branch and tags
        become the tag's commit. Other matches, including a commit SHA that the remote
        does not advertise as a ref, are resolved locally because the caller has already
        fetched the objects. Throws when neither lookup finds the ref. Does not fetch:
        callers must already have the objects locally. GitAuthArguments are inserted
        before the Git command so private upstream lookups can authenticate for that call
        without storing credentials.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RemoteName,
        [Parameter(Mandatory)][string]$Ref,
        [Parameter()][string]$RepositoryPath,
        [Parameter()][AllowEmptyCollection()][string[]]$GitAuthArguments = @()
    )

    $gitArgs = @()
    if (-not [string]::IsNullOrWhiteSpace($RepositoryPath)) {
        $gitArgs += @('-C', $RepositoryPath)
    }

    $lsRemoteOutput = $null
    & git @GitAuthArguments @gitArgs ls-remote --exit-code $RemoteName $Ref | Out-Null
    $remoteLookupExitCode = $LASTEXITCODE
    if ($remoteLookupExitCode -eq 0) {
        $lsRemoteOutput = (& git @GitAuthArguments @gitArgs ls-remote $RemoteName $Ref | Select-Object -First 1)
    }
    elseif ($remoteLookupExitCode -ne 2) {
        throw "git ls-remote failed for '$RemoteName' with exit code $remoteLookupExitCode"
    }

    if ($lsRemoteOutput -match '^([a-f0-9]+)\s+(.+)$') {
        $commitSha = $Matches[1]
        $fullRef = $Matches[2]

        if ($fullRef -match '^refs/heads/(.+)$') {
            return "$RemoteName/$($Matches[1])"
        }
        elseif ($fullRef -match '^refs/tags/') {
            # Annotated tags advertise the tag object's ID, so peel it before the caller
            # compares it with a branch tip.
            $peeledCommit = (& git @GitAuthArguments @gitArgs rev-parse --verify --quiet "$commitSha^{commit}" 2>$null | Select-Object -First 1)
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($peeledCommit)) {
                return ([string]$peeledCommit).Trim()
            }
            return $commitSha
        }
        else {
            return $Ref
        }
    }

    # Some servers do not advertise a commit SHA as a ref, and ls-remote exits 2 for it.
    # The caller fetched the objects first, so resolve the value from the local repository.
    $localCommit = (& git @GitAuthArguments @gitArgs rev-parse --verify --quiet "$Ref^{commit}" 2>$null | Select-Object -First 1)
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($localCommit)) {
        return ([string]$localCommit).Trim()
    }

    throw "Could not resolve reference '$Ref' from remote '$RemoteName'."
}

function Get-GitHubForkSyncState {
    <#
    .SYNOPSIS
        Clones a GitHub shared workflow repository into a temporary working tree and computes its sync state against upstream.
    .DESCRIPTION
        Deletes any existing WorkRoot, clones the repository, and checks out its
        default branch when it has commits. Empty repositories are identified before
        checkout so they can be seeded from upstream. Returns hashes, UpstreamRef,
        ancestry flags and an optional canonical-upstream-default match used for
        initial alignment. Canonical comparison is best-effort; required clone/fetch
        failures throw. Leaves WorkRoot for the caller to update and remove.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ForkFullName,
        [Parameter(Mandatory)][string]$WorkRoot,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = ''
    )

    $upstreamAuthArguments = @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource $UpstreamGitSource -AccessToken $UpstreamAccessToken)

    if (Test-Path -LiteralPath $WorkRoot) {
        try {
            Remove-Item -LiteralPath $WorkRoot -Recurse -Force -ErrorAction Stop
        }
        catch {
            throw
        }
    }

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $cloneOutput = @(& gh repo clone $ForkFullName $WorkRoot 2>&1)
        $cloneExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if ($cloneExitCode -ne 0) {
        $cloneErrorDetails = @($cloneOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $cloneErrorMessage = if ($cloneErrorDetails.Count -gt 0) { $cloneErrorDetails[-1] } else { "Exit code: $cloneExitCode" }
        throw "Failed to clone repository '$ForkFullName'. $cloneErrorMessage"
    }

    Set-GitHubCloneCredentialHelper -RepoRoot $WorkRoot

    $isEmpty = $false
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        [void](& git -C $WorkRoot rev-parse --verify HEAD 2>&1)
        $headExitCode = $LASTEXITCODE
        if ($headExitCode -ne 0) {
            $remoteRefOutput = @(& git -C $WorkRoot ls-remote origin 2>&1)
            $remoteRefExitCode = $LASTEXITCODE
        }
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if ($headExitCode -ne 0) {
        if ($remoteRefExitCode -ne 0) {
            $remoteRefErrorDetails = @($remoteRefOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $remoteRefErrorMessage = if ($remoteRefErrorDetails.Count -gt 0) { $remoteRefErrorDetails[-1] } else { "Exit code: $remoteRefExitCode" }
            throw "Failed to inspect repository refs for '$ForkFullName'. $remoteRefErrorMessage"
        }

        $remoteRefs = @($remoteRefOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $isEmpty = $remoteRefs.Count -eq 0
    }

    if (-not $isEmpty) {
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $checkoutOutput = @(& git -C $WorkRoot checkout $DefaultBranch 2>&1)
            $checkoutExitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }

        if ($checkoutExitCode -ne 0) {
            $checkoutErrorDetails = @($checkoutOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $checkoutErrorMessage = if ($checkoutErrorDetails.Count -gt 0) { $checkoutErrorDetails[-1] } else { "Exit code: $checkoutExitCode" }
            $previousErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $checkoutOutput = @(& git -C $WorkRoot checkout -b $DefaultBranch "origin/$DefaultBranch" 2>&1)
                $checkoutExitCode = $LASTEXITCODE
            }
            finally {
                $ErrorActionPreference = $previousErrorActionPreference
            }

            if ($checkoutExitCode -ne 0) {
                $checkoutErrorDetails = @($checkoutOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                $checkoutErrorMessage = if ($checkoutErrorDetails.Count -gt 0) { $checkoutErrorDetails[-1] } else { "Exit code: $checkoutExitCode" }
                throw "Failed to check out repository default branch '$DefaultBranch'. $checkoutErrorMessage"
            }
        }
    }

    & git -C $WorkRoot remote remove upstream 2>$null | Out-Null
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $addRemoteOutput = @(& git -C $WorkRoot remote add upstream $UpstreamGitSource 2>&1)
        $addRemoteExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if ($addRemoteExitCode -ne 0) {
        $addRemoteErrorDetails = @($addRemoteOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $addRemoteErrorMessage = if ($addRemoteErrorDetails.Count -gt 0) { $addRemoteErrorDetails[-1] } else { "Exit code: $addRemoteExitCode" }
        throw "Failed to add upstream remote '$UpstreamGitSource'. $addRemoteErrorMessage"
    }

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $fetchUpstreamOutput = @(& git @upstreamAuthArguments -C $WorkRoot fetch upstream 2>&1)
        $fetchUpstreamExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if ($fetchUpstreamExitCode -ne 0) {
        $fetchUpstreamErrorDetails = @($fetchUpstreamOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $fetchUpstreamErrorMessage = if ($fetchUpstreamErrorDetails.Count -gt 0) { $fetchUpstreamErrorDetails[-1] } else { "Exit code: $fetchUpstreamExitCode" }
        throw "Failed to fetch upstream remote. $fetchUpstreamErrorMessage"
    }

    $upstreamRef = Resolve-GitTargetRefFromRemote -RemoteName 'upstream' -Ref $Reference -RepositoryPath $WorkRoot -GitAuthArguments $upstreamAuthArguments

    # Peel the resolved ref so a tag object and a branch tip are compared as commits.
    $upstreamHash = (& git -C $WorkRoot rev-parse "$upstreamRef^{commit}").Trim()
    if ($isEmpty) {
        return [pscustomobject]@{
            IsEmpty                         = $true
            UpstreamRef                     = $upstreamRef
            LocalHash                       = ''
            UpstreamHash                    = $upstreamHash
            MatchesCanonicalUpstreamDefault = $false
            CanFastForward                  = $false
            IsAhead                         = $false
        }
    }

    $localHash = (& git -C $WorkRoot rev-parse HEAD).Trim()
    $matchesCanonicalUpstreamDefault = $false

    $canonicalUpstreamSource = Resolve-UpstreamGitRemoteSource -ConfiguredSource $UpstreamFullName -GitHubFullName $UpstreamFullName
    if (-not [string]::IsNullOrWhiteSpace($canonicalUpstreamSource)) {
        $remoteNames = @(& git -C $WorkRoot remote 2>$null)
        $hasCanonicalUpstreamRemote = (@($remoteNames | ForEach-Object { [string]$_ } | Where-Object { $_ -eq 'upstream-github' }).Count -gt 0)
        if ($hasCanonicalUpstreamRemote) {
            $previousErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                [void](& git -C $WorkRoot remote remove upstream-github 2>&1)
            }
            finally {
                $ErrorActionPreference = $previousErrorActionPreference
            }
        }

        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            [void](& git -C $WorkRoot remote add upstream-github $canonicalUpstreamSource 2>&1)
            $addCanonicalRemoteExitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }

        if ($addCanonicalRemoteExitCode -eq 0) {
            $canonicalAuthArguments = @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource $canonicalUpstreamSource -AccessToken $UpstreamAccessToken)
            $previousErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                [void](& git @canonicalAuthArguments -C $WorkRoot fetch upstream-github $DefaultBranch 2>&1)
                $fetchCanonicalRemoteExitCode = $LASTEXITCODE
            }
            finally {
                $ErrorActionPreference = $previousErrorActionPreference
            }

            if ($fetchCanonicalRemoteExitCode -eq 0) {
                $canonicalUpstreamHash = (& git -C $WorkRoot rev-parse "upstream-github/$DefaultBranch").Trim()
                $matchesCanonicalUpstreamDefault = ($localHash -eq $canonicalUpstreamHash)
            }
        }
    }

    $canFastForward = $false
    $isAhead = $false
    if ($localHash -ne $upstreamHash) {
        & git -C $WorkRoot merge-base --is-ancestor HEAD $upstreamRef
        $canFastForward = ($LASTEXITCODE -eq 0)

        if (-not $canFastForward) {
            & git -C $WorkRoot merge-base --is-ancestor $upstreamRef HEAD
            $isAhead = ($LASTEXITCODE -eq 0)
        }
    }

    return [pscustomobject]@{
        IsEmpty                         = $false
        UpstreamRef                     = $upstreamRef
        LocalHash                       = $localHash
        UpstreamHash                    = $upstreamHash
        MatchesCanonicalUpstreamDefault = $matchesCanonicalUpstreamDefault
        CanFastForward                  = $canFastForward
        IsAhead                         = $isAhead
    }
}

function Invoke-GitHubSharedWorkflowRepositorySync {
    <#
    .SYNOPSIS
        Checks a shared workflow repository against upstream and optionally applies an update strategy.
    .DESCRIPTION
        Clones RepositoryFullName into WorkRoot, compares its default branch with Reference, and
        returns the update kind and status. A repository that matches the canonical upstream
        default branch is reported as Align because a new fork starts at upstream's default
        rather than the selected release ref. CheckOnly never changes the remote.
        RepositoryFullName must not be the canonical upstream. Setup's update assessment handles
        direct upstream use without calling this reconciliation function; generated workflows use
        Reference against that repository directly.
        PromptForStrategy reproduces the interactive update flow used by direct
        Initialize-GitHubSharedWorkflowFork callers. Otherwise UpdateStrategy must name a
        supported strategy and the remote is reconciled without prompts. A Reset selected
        earlier is a no-op when re-assessment finds the repository up to date or ahead, so
        no history is discarded. The caller owns
        WorkRoot cleanup.
    .PARAMETER RepositoryFullName
        Owner/repository name of the shared workflow repository.
    .PARAMETER DefaultBranch
        Default branch updated by reconciliation pushes.
    .PARAMETER WorkRoot
        Clone directory. Existing content is replaced by Get-GitHubForkSyncState.
    .PARAMETER UpstreamFullName
        Canonical upstream used to detect a fork that still matches upstream's default branch.
    .PARAMETER UpstreamGitSource
        Git source used to locate upstream commits.
    .PARAMETER Reference
        Upstream template ref to compare with and reconcile to.
    .PARAMETER CheckOnly
        Returns the comparison status without changing repository history.
    .PARAMETER UpdateStrategy
        Update to perform without prompting. Use Seed only for an empty repository,
        or None/LeaveUnchanged to leave history alone.
    .PARAMETER PromptForStrategy
        Uses the interactive confirmation and divergence menus instead of UpdateStrategy.
    .PARAMETER CreateBackup
        Creates a backup branch before a Rebase or Reset without prompting.
    .PARAMETER AlignNewRepository
        Treats a mismatched repository as needing alignment even if it does not match the
        canonical upstream default. Used immediately after repository creation.
    .OUTPUTS
    System.Management.Automation.PSCustomObject. UpdateKind, UpdateStatus, PendingUpdate,
    CanFastForward, IsAhead, MatchesCanonicalUpstreamDefault and Changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UpstreamGitSource', Justification = 'Used by the nested repository comparison callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UpstreamAccessToken', Justification = 'Used by the nested repository comparison callback.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryFullName,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$WorkRoot,
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter()][switch]$CheckOnly,
        [Parameter()][ValidateSet('', 'None', 'Seed', 'FastForward', 'Rebase', 'Reset', 'LeaveUnchanged')][string]$UpdateStrategy = '',
        [Parameter()][switch]$PromptForStrategy,
        [Parameter()][switch]$PromptForBackup,
        [Parameter()][bool]$CreateBackup = $false,
        [Parameter()][switch]$AlignNewRepository,
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = ''
    )

    if ($RepositoryFullName.Trim() -ieq $UpstreamFullName.Trim()) {
        throw "Cannot reconcile shared workflow repository '$RepositoryFullName' because it is the upstream repository. The update assessment should have marked it up to date at '$Reference'."
    }

    $forkSyncState = Invoke-WithSpectreStatus -Status "Checking shared workflow repository '$RepositoryFullName' against upstream '$UpstreamFullName'..." -ScriptBlock {
        Get-GitHubForkSyncState `
            -ForkFullName $RepositoryFullName `
            -WorkRoot $WorkRoot `
            -UpstreamGitSource $UpstreamGitSource `
            -UpstreamFullName $UpstreamFullName `
            -Reference $Reference `
            -DefaultBranch $DefaultBranch `
            -UpstreamAccessToken $UpstreamAccessToken
    }

    $isEmpty = [bool](Get-OptionalObjectPropertyValue -InputObject $forkSyncState -PropertyName 'IsEmpty')
    $updateKind = 'UpToDate'
    $updateStatus = "Already up to date with '$Reference'."
    if ($isEmpty) {
        $updateKind = 'Seed'
        $updateStatus = "The repository is empty and must be seeded from '$Reference'."
    }
    elseif ($forkSyncState.LocalHash -ne $forkSyncState.UpstreamHash) {
        if ($AlignNewRepository -or $forkSyncState.MatchesCanonicalUpstreamDefault) {
            $updateKind = 'Align'
            $updateStatus = "Align to '$Reference' is required."
        }
        elseif ($forkSyncState.CanFastForward) {
            $updateKind = 'FastForward'
            $updateStatus = "Fast-forward from '$Reference' is available."
        }
        elseif ($forkSyncState.IsAhead) {
            $updateKind = 'Ahead'
            $updateStatus = "Ahead of '$Reference'; no update is required."
        }
        else {
            $updateKind = 'Diverged'
            $updateStatus = "Diverged from '$Reference'; define an update strategy."
        }
    }

    $result = [pscustomobject]@{
        UpdateKind                      = $updateKind
        UpdateStatus                    = $updateStatus
        PendingUpdate                   = $updateKind -in @('Seed', 'Align', 'FastForward', 'Diverged')
        CanFastForward                  = [bool]$forkSyncState.CanFastForward
        IsAhead                         = [bool]$forkSyncState.IsAhead
        MatchesCanonicalUpstreamDefault = [bool]$forkSyncState.MatchesCanonicalUpstreamDefault
        Changed                         = $false
        BackupBranchCreated             = $false
        BackupBranchName                = ''
        BackupSourceBranch              = ''
    }

    if ($CheckOnly) {
        return $result
    }

    $effectiveStrategy = $UpdateStrategy
    if ($PromptForStrategy) {
        switch ($updateKind) {
            'UpToDate' {
                Write-Host "Shared workflow repository is already up to date for ref '$Reference'."
                $effectiveStrategy = 'None'
            }
            'Ahead' {
                Write-Host "Shared workflow repository is ahead of upstream for ref '$Reference'." -ForegroundColor Yellow
                $effectiveStrategy = 'None'
            }
            'Align' {
                # New forks and canonical-default matches were aligned automatically before
                # the strategy menu existed, so keep that behavior for direct callers.
                $effectiveStrategy = 'Reset'
            }
            'FastForward' {
                $effectiveStrategy = if (Read-YesNo `
                        -Prompt "Updates are available from upstream (fast-forward). Update '$RepositoryFullName'?" `
                        -PromptGuidanceLines @(
                            "This pushes the shared workflow repository to ref '$Reference' during setup.",
                            'The update remains if setup is later stopped.'
                        ) `
                        -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                        -PromptGuidanceRef $ALM4DataverseRef `
                        -DefaultNo) {
                    'FastForward'
                }
                else {
                    'LeaveUnchanged'
                }
            }
            'Diverged' {
                $divergedMenuItems = @(
                    "Rebase '$RepositoryFullName' onto ref '$Reference'",
                    "Reset '$RepositoryFullName' '$DefaultBranch' to ref '$Reference' (force push)",
                    "Leave '$RepositoryFullName' unchanged"
                )
                $divergedSelection = Select-FromMenu -Title "Shared workflow repository '$RepositoryFullName' has diverged from upstream. Choose how to update it." -Items $divergedMenuItems -PromptGuidanceLines @(
                    'Choose how to reconcile divergence between your shared repository and upstream templates.',
                    'Rebase preserves local commits, reset force-aligns to upstream, and leave keeps the current state.'
                ) -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' -PromptGuidanceRef $ALM4DataverseRef

                $effectiveStrategy = switch ($divergedSelection) {
                    0 { 'Rebase' }
                    1 { 'Reset' }
                    default { 'LeaveUnchanged' }
                }
            }
            'Seed' {
                $effectiveStrategy = 'Seed'
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($effectiveStrategy)) {
        if ($result.PendingUpdate) {
            throw "No update strategy was selected for shared workflow repository '$RepositoryFullName'."
        }
        $effectiveStrategy = 'None'
    }

    if ($effectiveStrategy -in @('None', 'LeaveUnchanged')) {
        if ($result.PendingUpdate) {
            Write-Host "Leaving shared workflow repository unchanged." -ForegroundColor Yellow
        }
        return $result
    }

    if ($PromptForStrategy -and $effectiveStrategy -in @('Seed', 'Rebase', 'Reset')) {
        $operationDescription = switch ($effectiveStrategy) {
            'Seed' { "Seed shared workflow repository '$RepositoryFullName' from '$Reference' now?" }
            'Rebase' { "Rebase shared workflow repository '$RepositoryFullName' onto '$Reference' now?" }
            'Reset' { "Reset shared workflow repository '$RepositoryFullName' to '$Reference' now?" }
        }
        $warning = switch ($effectiveStrategy) {
            'Seed' { 'This immediately pushes shared workflow history during setup.' }
            'Rebase' { 'This immediately rewrites and force-pushes shared workflow history during setup.' }
            'Reset' { 'This immediately discards divergent shared workflow history and force-pushes the selected ref.' }
        }
        if (-not (Read-YesNo `
                    -Prompt $operationDescription `
                    -PromptGuidanceLines @(
                        $warning,
                        'The operation is not rolled back if setup later fails or is stopped.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                    -PromptGuidanceRef $ALM4DataverseRef `
                    -DefaultNo)) {
            throw "Updating shared workflow repository '$RepositoryFullName' with strategy '$effectiveStrategy' was not confirmed."
        }
    }

    $shouldCreateBackup = $CreateBackup
    if (
        ($PromptForStrategy -or $PromptForBackup) -and
        $effectiveStrategy -in @('Rebase', 'Reset') -and
        $updateKind -notin @('UpToDate', 'Ahead')
    ) {
        $shouldCreateBackup = Confirm-GitHubSharedWorkflowBackup `
            -RepositoryFullName $RepositoryFullName `
            -DefaultBranch $DefaultBranch `
            -UpdateStrategy $effectiveStrategy
    }
    if (
        $shouldCreateBackup -and
        $effectiveStrategy -in @('Rebase', 'Reset') -and
        $updateKind -notin @('UpToDate', 'Ahead')
    ) {
        $backup = New-SetupRepositoryBackupBranch -RepositoryRoot $WorkRoot -TargetBranch $DefaultBranch
        if ($null -ne $backup) {
            $result.BackupBranchCreated = $true
            $result.BackupBranchName = [string]$backup.BackupBranch
            $result.BackupSourceBranch = [string]$backup.TargetBranch
        }
    }

    if ($effectiveStrategy -eq 'Seed') {
        if (-not $isEmpty) {
            throw "Shared workflow repository '$RepositoryFullName' already has history and cannot be seeded."
        }

        Invoke-WithErrorHandling -OperationName "Seeding shared workflow repository '$RepositoryFullName'" -StatusMessage "Seeding shared workflow repository '$RepositoryFullName' from '$Reference'..." -CaptureOutputInPanel -ScriptBlock {
            $previousErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'

                $seedCheckoutOutput = @(& git -C $WorkRoot checkout -b $DefaultBranch $forkSyncState.UpstreamRef 2>&1)
                if ($LASTEXITCODE -ne 0) {
                    $seedCheckoutErrorDetails = @($seedCheckoutOutput | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                    $seedCheckoutErrorMessage = if ($seedCheckoutErrorDetails.Count -gt 0) { $seedCheckoutErrorDetails[-1] } else { "Exit code: $LASTEXITCODE" }
                    throw "Failed to seed default branch '$DefaultBranch'. $seedCheckoutErrorMessage"
                }

                $seedPushOutput = @(& git -C $WorkRoot push origin $DefaultBranch 2>&1)
                if ($LASTEXITCODE -ne 0) {
                    Assert-GitHubPushSucceeded -Output $seedPushOutput -Target $DefaultBranch
                }
                $seedPushOutput | Out-Host
            }
            finally {
                $ErrorActionPreference = $previousErrorActionPreference
            }
        } | Out-Null

        Write-Host 'Shared workflow repository seeded successfully.'
        $result.UpdateStatus = "Seeded from '$Reference'."
        $result.PendingUpdate = $false
        $result.Changed = $true
        return $result
    }

    switch ($effectiveStrategy) {
        'FastForward' {
            if ($updateKind -in @('UpToDate', 'Ahead')) {
                return $result
            }
            if ($updateKind -ne 'FastForward') {
                throw "Fast-forward is no longer available for shared workflow repository '$RepositoryFullName'. Reopen setup and choose an update strategy again."
            }

            Invoke-WithErrorHandling -OperationName "Fast-forwarding shared workflow repository '$RepositoryFullName'" -StatusMessage "Fast-forwarding shared workflow repository '$RepositoryFullName'..." -CaptureOutputInPanel -ScriptBlock {
                $previousErrorActionPreference = $ErrorActionPreference
                try {
                    $ErrorActionPreference = 'Continue'

                    & git -C $WorkRoot merge --ff-only $forkSyncState.UpstreamRef 2>&1 | Out-Host
                    if ($LASTEXITCODE -ne 0) { throw 'Git merge failed.' }

                    $fastForwardPushOutput = @(& git -C $WorkRoot push origin $DefaultBranch 2>&1)
                    if ($LASTEXITCODE -ne 0) {
                        Assert-GitHubPushSucceeded -Output $fastForwardPushOutput -Target $DefaultBranch
                    }
                    $fastForwardPushOutput | Out-Host
                }
                finally {
                    $ErrorActionPreference = $previousErrorActionPreference
                }
            } | Out-Null
        }
        'Rebase' {
            if ($updateKind -eq 'UpToDate') {
                return $result
            }
            if ($updateKind -ne 'Diverged') {
                throw "Rebase is not available for shared workflow repository '$RepositoryFullName'. Reopen setup and choose an update strategy again."
            }

            Invoke-WithErrorHandling -OperationName "Rebasing shared workflow repository '$RepositoryFullName'" -StatusMessage "Rebasing shared workflow repository '$RepositoryFullName' onto '$Reference'..." -CaptureOutputInPanel -ScriptBlock {
                $previousErrorActionPreference = $ErrorActionPreference
                try {
                    $ErrorActionPreference = 'Continue'

                    & git -C $WorkRoot rebase $forkSyncState.UpstreamRef 2>&1 | Out-Host
                    if ($LASTEXITCODE -ne 0) {
                        # The user cannot resolve conflicts in this disposable work root, and
                        # an in-progress rebase would break Retry, so restore it before failing.
                        & git -C $WorkRoot rebase --abort 2>&1 | Out-Host
                        throw "Git rebase failed because '$RepositoryFullName' and '$Reference' changed the same lines. Choose the reset update strategy to force-align '$RepositoryFullName' with '$Reference', or leave it unchanged, then run setup again."
                    }

                    $rebasePushOutput = @(& git -C $WorkRoot push --force-with-lease origin $DefaultBranch 2>&1)
                    if ($LASTEXITCODE -ne 0) {
                        Assert-GitHubPushSucceeded -Output $rebasePushOutput -Target $DefaultBranch
                    }
                    $rebasePushOutput | Out-Host
                }
                finally {
                    $ErrorActionPreference = $previousErrorActionPreference
                }
            } | Out-Null
        }
        'Reset' {
            # A re-assessment during Apply can find the repository already up to date or
            # ahead of the selected ref. Reset never rewrites history in that case: doing so
            # would discard shared-repository commits and report a change that was not needed.
            if ($updateKind -in @('UpToDate', 'Ahead')) {
                return $result
            }

            Invoke-WithErrorHandling -OperationName "Resetting shared workflow repository '$RepositoryFullName'" -StatusMessage "Resetting shared workflow repository '$RepositoryFullName' to '$Reference'..." -CaptureOutputInPanel -ScriptBlock {
                $previousErrorActionPreference = $ErrorActionPreference
                try {
                    $ErrorActionPreference = 'Continue'

                    & git -C $WorkRoot reset --hard $forkSyncState.UpstreamRef 2>&1 | Out-Host
                    if ($LASTEXITCODE -ne 0) {
                        throw "Failed to reset shared workflow repository '$RepositoryFullName' to ref '$Reference'."
                    }

                    $resetPushOutput = @(& git -C $WorkRoot push --force-with-lease origin $DefaultBranch 2>&1)
                    if ($LASTEXITCODE -ne 0) {
                        Assert-GitHubPushSucceeded -Output $resetPushOutput -Target $DefaultBranch
                    }
                    $resetPushOutput | Out-Host
                }
                finally {
                    $ErrorActionPreference = $previousErrorActionPreference
                }
            } | Out-Null
        }
        default {
            throw "Unsupported update strategy '$effectiveStrategy' for shared workflow repository '$RepositoryFullName'."
        }
    }

    Write-Host "Shared workflow repository updated successfully."
    $result.UpdateStatus = if ($updateKind -eq 'Align') { "Aligned to '$Reference'." } else { "Updated to '$Reference'." }
    $result.PendingUpdate = $false
    $result.Changed = $true
    return $result
}

function Get-GitHubAccessibleForksOfRepository {
    <#
    .SYNOPSIS
        Lists accessible repositories that are forks of the specified upstream repository.
    .DESCRIPTION
        Inspects the first 100 authenticated-user repositories across owner,
        organization-member and collaborator affiliations, resolving missing parent
        metadata with individual detail requests. Matches the immediate parent full
        name and returns one full_name object per repository, not all fork metadata.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter(Mandatory)][string]$UpstreamFullName
    )

    $accessibleRepos = Invoke-GhApi -Endpoint 'user/repos?affiliation=owner,collaborator,organization_member&sort=updated&per_page=100'
    if (-not $accessibleRepos) {
        return @()
    }

    $matchingForks = @()
    $matchingForkFullNames = @{}

    foreach ($repo in @($accessibleRepos)) {
        $isFork = $false
        if ($repo.PSObject.Properties.Name -contains 'fork') {
            $isFork = [bool]$repo.fork
        }
        if (-not $isFork) {
            continue
        }

        $repoFullName = $null
        if ($repo.PSObject.Properties.Name -contains 'full_name' -and -not [string]::IsNullOrWhiteSpace($repo.full_name)) {
            $repoFullName = [string]$repo.full_name
        }
        elseif (
            ($repo.PSObject.Properties.Name -contains 'owner') -and $repo.owner -and
            ($repo.owner.PSObject.Properties.Name -contains 'login') -and -not [string]::IsNullOrWhiteSpace($repo.owner.login) -and
            ($repo.PSObject.Properties.Name -contains 'name') -and -not [string]::IsNullOrWhiteSpace($repo.name)
        ) {
            $repoFullName = "$($repo.owner.login)/$($repo.name)"
        }

        if ([string]::IsNullOrWhiteSpace($repoFullName)) {
            continue
        }

        # Some API responses do not include 'parent'. Resolve using repo details when required.
        $parentFullName = $null
        if (
            ($repo.PSObject.Properties.Name -contains 'parent') -and $repo.parent -and
            ($repo.parent.PSObject.Properties.Name -contains 'full_name') -and -not [string]::IsNullOrWhiteSpace($repo.parent.full_name)
        ) {
            $parentFullName = [string]$repo.parent.full_name
        }
        else {
            $repoDetails = Invoke-GhApi -Endpoint "repos/$repoFullName" -AllowNotFound
            if (
                $repoDetails -and
                ($repoDetails.PSObject.Properties.Name -contains 'parent') -and $repoDetails.parent -and
                ($repoDetails.parent.PSObject.Properties.Name -contains 'full_name') -and -not [string]::IsNullOrWhiteSpace($repoDetails.parent.full_name)
            ) {
                $parentFullName = [string]$repoDetails.parent.full_name
            }
        }

        $normalizedRepoFullName = $repoFullName.ToLowerInvariant()
        if ($parentFullName -ieq $UpstreamFullName -and -not $matchingForkFullNames.ContainsKey($normalizedRepoFullName)) {
            $matchingForkFullNames[$normalizedRepoFullName] = $true
            $matchingForks += [pscustomobject]@{
                full_name = $repoFullName
            }
        }
    }

    return @($matchingForks)
}

function Confirm-GitHubSharedWorkflowBackup {
    <#
    .SYNOPSIS
        Asks whether to back up shared repository history before a rewrite.
    .DESCRIPTION
        This collects the decision before Preview; callers create the branch only
        immediately before applying a Rebase or Reset.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepositoryFullName,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][ValidateSet('Rebase', 'Reset')][string]$UpdateStrategy
    )

    return [bool](Read-YesNo `
            -Prompt "Create a backup branch before rewriting shared workflow repository '$RepositoryFullName'?" `
            -PromptGuidanceLines @(
                "The backup will be created on '$RepositoryFullName' from branch '$DefaultBranch' when you apply changes.",
                "It preserves only the shared repository's current history before the '$UpdateStrategy' operation.",
                'It does not back up application-repository files, secrets, Entra changes, or Dataverse roles.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
            -PromptGuidanceRef $ALM4DataverseRef `
            -DefaultNo)
}

function New-GitHubSharedWorkflowRepository {
    <#
    .SYNOPSIS
        Creates a public fork or private GitHub repository for shared workflow content.
    .DESCRIPTION
        Uses the GitHub CLI with the same arguments as guided setup's shared repository
        creation. The caller must gather explicit confirmation before invoking this
        helper. Existing repositories are reported so interactive setup can continue
        while create-only setup can fail without replacing a repository the user did
        not intend to change.
    .PARAMETER UpstreamFullName
        Canonical upstream repository used as the fork source.
    .PARAMETER RepositoryFullName
        New repository in owner/name form.
    .PARAMETER CreationMode
        Fork creates a public fork; Private creates a private repository.
    .PARAMETER CurrentUser
        Signed-in GitHub login used to decide whether --org is required for a fork.
    .PARAMETER FailIfExists
        Throws instead of returning when GitHub reports that the repository exists.
    .OUTPUTS
        PSCustomObject with RepositoryFullName, CreationMode, Created and AlreadyExisted.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The guided setup caller obtains explicit confirmation before calling this repository creation helper.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'CurrentUser', Justification = 'Used by the nested repository creation callback.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$RepositoryFullName,
        [Parameter(Mandatory)][ValidateSet('Fork', 'Private')][string]$CreationMode,
        [Parameter()][AllowEmptyString()][string]$CurrentUser = '',
        [Parameter()][switch]$FailIfExists
    )

    $parts = $RepositoryFullName.Split('/', 2)
    if ($parts.Count -ne 2 -or [string]::IsNullOrWhiteSpace($parts[0]) -or [string]::IsNullOrWhiteSpace($parts[1])) {
        throw "Shared workflow repository '$RepositoryFullName' must use owner/repository format."
    }
    $repositoryOwner = $parts[0]
    $repositoryName = $parts[1]
    if ($CreationMode -eq 'Fork') {
        $createResult = Invoke-WithSpectreStatus -Status "Creating public fork '$RepositoryFullName' from '$UpstreamFullName'..." -ScriptBlock {
            $createArgs = @('repo', 'fork', $UpstreamFullName, '--clone=false', '--fork-name', $repositoryName)
            if ($repositoryOwner -ine $CurrentUser) {
                $createArgs += @('--org', $repositoryOwner)
            }
            $createOutput = @(& gh @createArgs 2>&1)
            return [pscustomobject]@{
                ExitCode = $LASTEXITCODE
                Output   = $createOutput
            }
        }
    }
    else {
        $createResult = Invoke-WithSpectreStatus -Status "Creating private shared workflow repository '$RepositoryFullName'..." -ScriptBlock {
            $createArgs = @('repo', 'create', $RepositoryFullName, '--private')
            $createOutput = @(& gh @createArgs 2>&1)
            return [pscustomobject]@{
                ExitCode = $LASTEXITCODE
                Output   = $createOutput
            }
        }
    }

    if ($createResult.ExitCode -ne 0) {
        $errText = @($createResult.Output) -join "`n"
        if ($errText -match 'already exists') {
            if ($FailIfExists) {
                throw "Shared workflow repository '$RepositoryFullName' already exists. Use Update a shared repository only to use it, or choose a different name."
            }
            Write-Host "Repository '$RepositoryFullName' already exists; continuing." -ForegroundColor Yellow
            return [pscustomobject]@{ RepositoryFullName = $RepositoryFullName; CreationMode = $CreationMode; Created = $false; AlreadyExisted = $true }
        }
        throw "Failed to create shared workflow repository '$RepositoryFullName': $errText"
    }
    return [pscustomobject]@{ RepositoryFullName = $RepositoryFullName; CreationMode = $CreationMode; Created = $true; AlreadyExisted = $false }
}

function Initialize-GitHubSharedWorkflowFork {
    <#
    .SYNOPSIS
        Ensures an accessible shared workflow repository and optionally updates it from upstream.
    .DESCRIPTION
        Offers accessible repositories, public-fork creation or private-repository
        creation. The owner prompt for a new repository defaults to DefaultOwner.
        The upstream repository is offered directly before other choices when no
        configured repository is available; it is never modified by setup.
        Duplicate fork entries are shown only once, matched case-insensitively by
        owner and repository name.
        Newly created repositories are initialized from Reference without a separate
        update-strategy or backup prompt; private repositories are created empty before
        they are seeded. Canonical-default matches are force-aligned with lease protection;
        other repositories follow ancestry-based update prompts. Creating a repository
        requires an explicit confirmation because the write happens during selection,
        before preview and Apply. SelectOnly returns
        existing repository details without checking or changing its version; a
        repository created during selection is still aligned because it has no usable
        history. UsePreferredRepository skips the selection prompt and resolves
        PreferredRepositoryFullName directly. ExistingOnly omits repository creation
        so update-only flows cannot create or seed a repository before Preview and
        Apply. This interactive operation is not guarded by ShouldProcess.
    .PARAMETER PreferredRepositoryFullName
        Existing repository offered first during selection, or resolved directly with
        UsePreferredRepository.
    .PARAMETER SelectOnly
        Returns an existing repository without checking or changing its version. A
        repository created during selection is initialized from the upstream ref first.
    .PARAMETER UsePreferredRepository
        Skips the selection menu and loads PreferredRepositoryFullName directly.
    .PARAMETER ExistingOnly
        Offers and accepts only existing repositories, omitting the creation action.
        Used by update-only setup so selection never creates or changes a repository.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$DefaultOwner,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter()][string]$PreferredRepositoryFullName,
        [Parameter()][switch]$SelectOnly,
        [Parameter()][switch]$UsePreferredRepository,
        [Parameter()][switch]$ExistingOnly
    )

    if ($UsePreferredRepository -and [string]::IsNullOrWhiteSpace($PreferredRepositoryFullName)) {
        throw 'UsePreferredRepository requires PreferredRepositoryFullName.'
    }
    if ($UsePreferredRepository -and $PreferredRepositoryFullName -notmatch '^[^/]+/[^/]+$') {
        throw 'PreferredRepositoryFullName must use owner/repository format.'
    }

    $sharedRepositoryOptions = if ($UsePreferredRepository) {
        $null
    }
    else {
        Invoke-WithSpectreStatus -Status 'Retrieving shared workflow repository options...' -ScriptBlock {
            [pscustomobject]@{
                ExistingForks = @(Get-GitHubAccessibleForksOfRepository -UpstreamFullName $UpstreamFullName)
                AccessibleRepos = @(Get-GitHubAccessibleRepository)
            }
        }
    }

    $existingForks = @()
    $accessibleRepos = @()
    if ($sharedRepositoryOptions) {
        $existingForks = @($sharedRepositoryOptions.ExistingForks)
        $accessibleRepos = @($sharedRepositoryOptions.AccessibleRepos)
    }

    $menuItems = @()
    $menuActions = @()
    $upstreamRepositoryOffered = $false

    if (-not [string]::IsNullOrWhiteSpace($PreferredRepositoryFullName)) {
        $preferredRepo = $accessibleRepos | Where-Object { $_.full_name -ieq $PreferredRepositoryFullName } | Select-Object -First 1
        if ($preferredRepo) {
            $menuItems += "Use current shared workflow repository: $($preferredRepo.full_name)"
            $menuActions += @{ Type = 'UseExisting'; FullName = $preferredRepo.full_name }
            $upstreamRepositoryOffered = $preferredRepo.full_name -ieq $UpstreamFullName

            $existingForks = @($existingForks | Where-Object { $_.full_name -ine $preferredRepo.full_name })
            $accessibleRepos = @($accessibleRepos | Where-Object { $_.full_name -ine $preferredRepo.full_name })
        }
    }

    if (-not $upstreamRepositoryOffered) {
        $menuItems += "Use the shared ALM4Dataverse repository directly: $UpstreamFullName"
        $menuActions += @{ Type = 'UseExisting'; FullName = $UpstreamFullName }
    }
    $existingForks = @($existingForks | Where-Object { $_.full_name -ine $UpstreamFullName })
    $accessibleRepos = @($accessibleRepos | Where-Object { $_.full_name -ine $UpstreamFullName })

    $forkFullNameMap = @{}
    foreach ($fork in $existingForks) {
        $forkFullName = [string]$fork.full_name
        if ([string]::IsNullOrWhiteSpace($forkFullName)) {
            continue
        }

        $normalizedForkFullName = $forkFullName.ToLowerInvariant()
        if ($forkFullNameMap.ContainsKey($normalizedForkFullName)) {
            continue
        }

        $forkFullNameMap[$normalizedForkFullName] = $true
        $menuItems += "Use existing fork: $forkFullName"
        $menuActions += @{ Type = 'UseExisting'; FullName = $forkFullName }
    }

    $nonForkRepos = @($accessibleRepos | Where-Object {
        $repoFullName = $_.full_name
        if ([string]::IsNullOrWhiteSpace($repoFullName)) {
            return $false
        }

        return -not $forkFullNameMap.ContainsKey($repoFullName.ToLowerInvariant())
    })

    $actionItems = @()
    if (-not $ExistingOnly) {
        $menuItems += 'Create a new repository'
        $menuActions += @{ Type = 'CreateNew' }
        $actionItems = @('Create a new repository')
    }

    foreach ($repo in $nonForkRepos) {
        $menuItems += "Use existing repository: $($repo.full_name)"
        $menuActions += @{ Type = 'UseExisting'; FullName = $repo.full_name }
    }



    if ($UsePreferredRepository) {
        $selectedAction = @{
            Type = 'UseExisting'
            FullName = $PreferredRepositoryFullName
        }
    }
    else {
        $selection = Select-FromMenu `
            -Title "Select shared workflow repository" `
            -Items $menuItems `
            -ActionItems $actionItems `
            -PromptGuidanceLines @(
                'Use the shared ALM4Dataverse repository directly to avoid maintaining a separate copy.',
                'Enterprise teams should use a fork they control for change control and release management.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#shared-repository-locations' `
            -PromptGuidanceRef $ALM4DataverseRef
        if ($null -eq $selection) {
            throw "No shared workflow repository selected."
        }

        $selectedAction = $menuActions[$selection]
    }

    if ($ExistingOnly -and $selectedAction.Type -eq 'CreateNew') {
        throw 'Update-only setup requires an existing shared repository and cannot create one.'
    }

    $selectedSharedRepositoryFullName = $null
    $createdNewSharedRepository = $false
    if ($selectedAction.Type -eq 'UseExisting') {
        $selectedSharedRepositoryFullName = $selectedAction.FullName
    }

    if (-not $selectedSharedRepositoryFullName) {
        $upstreamParts = $UpstreamFullName.Split('/', 2)
        $defaultRepositoryName = $upstreamParts[1]
        if (-not [string]::IsNullOrWhiteSpace($PreferredRepositoryFullName) -and $PreferredRepositoryFullName -match '^[^/]+/(.+)$') {
            $defaultRepositoryName = $Matches[1]
        }

        $repositoryOwner = Read-TextWithDefault -Prompt 'Shared workflow repository owner (user or organization)' -DefaultValue $DefaultOwner
        if ([string]::IsNullOrWhiteSpace($repositoryOwner)) {
            throw 'Shared workflow repository owner cannot be empty.'
        }

        while ($true) {
            $repositoryName = Read-TextWithDefault -Prompt 'Shared workflow repository name' -DefaultValue $defaultRepositoryName

            if ($repositoryName -match '^[A-Za-z0-9._-]+$') {
                break
            }

            Write-Warning "Repository name contains invalid characters. Use letters, numbers, dot (.), underscore (_), or hyphen (-)."
        }

        $selectedSharedRepositoryFullName = "$repositoryOwner/$repositoryName"

        $creationModeItems = @(
            'Public (fork)',
            'Private'
        )
        $creationModeSelection = Select-FromMenu -Title "How should '$selectedSharedRepositoryFullName' be created?" -Items $creationModeItems -PromptGuidanceLines @(
            'Choose whether the shared workflow repository should be public (fork style) or private.'
        ) -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository' -PromptGuidanceRef $ALM4DataverseRef
        if ($null -eq $creationModeSelection) {
            throw 'No shared workflow repository type selected.'
        }

        $creationLabel = if ($creationModeSelection -eq 0) { 'public fork' } else { 'private repository' }
        $confirmCreation = Read-YesNo `
            -Prompt "Create $creationLabel '$selectedSharedRepositoryFullName' now?" `
            -PromptGuidanceLines @(
                'Creating the shared workflow repository is an immediate write; it is not deferred until Apply.',
                'Choose No to return to the repository selection menu without creating anything.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository' `
            -PromptGuidanceRef $ALM4DataverseRef `
            -DefaultNo
        if (-not $confirmCreation) {
            Request-SetupWizardBack
        }

        $creationMode = if ($creationModeSelection -eq 0) { 'Fork' } else { 'Private' }
        $createdRepository = New-GitHubSharedWorkflowRepository `
            -UpstreamFullName $UpstreamFullName `
            -RepositoryFullName $selectedSharedRepositoryFullName `
            -CreationMode $creationMode `
            -CurrentUser ([string]$script:ghUser)
        $createdNewSharedRepository = [bool]$createdRepository.Created
    }

    $sharedRepoParts = $selectedSharedRepositoryFullName.Split('/', 2)
    $sharedRepoOwnerName = $sharedRepoParts[0]
    $sharedRepoName = $sharedRepoParts[1]

    # GitHub can return from creation before the repository is visible through gh.
    # Wait before the first metadata read or clone so a freshly created repository
    # never aborts setup; reuse the details the wait returned instead of looking
    # the repository up a second time.
    $createdRepositoryDetails = $null
    if ($createdNewSharedRepository) {
        $createdRepositoryDetails = Invoke-WithSpectreStatus -Status "Waiting for newly created shared workflow repository '$selectedSharedRepositoryFullName' to become available..." -ScriptBlock {
            Wait-GitHubRepositoryReady -Owner $sharedRepoOwnerName -Repo $sharedRepoName
        }
    }

    $sharedRepo = if ($null -ne $createdRepositoryDetails) {
        $createdRepositoryDetails
    }
    else {
        Invoke-WithSpectreStatus -Status "Loading repository details for '$selectedSharedRepositoryFullName'..." -ScriptBlock {
            Get-GitHubRepo -Owner $sharedRepoOwnerName -Repo $sharedRepoName
        }
    }

    $defaultBranch = 'main'
    if ($sharedRepo.defaultBranchRef -and $sharedRepo.defaultBranchRef.name) {
        $defaultBranch = $sharedRepo.defaultBranchRef.name
    }

    if ($selectedSharedRepositoryFullName -ieq $UpstreamFullName) {
        return $sharedRepo
    }

    if ($SelectOnly -and -not $createdNewSharedRepository) {
        return $sharedRepo
    }

    $workParent = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-ForkSync-" + [guid]::NewGuid().ToString('n'))
    $workRoot = Join-Path $workParent 'repo'
    New-DirectoryIfMissing -Path $workParent

    try {
        $syncParameters = @{
            RepositoryFullName = $selectedSharedRepositoryFullName
            DefaultBranch = $defaultBranch
            WorkRoot = $workRoot
            UpstreamFullName = $UpstreamFullName
            UpstreamGitSource = $UpstreamGitSource
            Reference = $Reference
        }
        if ($createdNewSharedRepository) {
            $syncParameters.UpdateStrategy = if ($creationModeSelection -eq 0) { 'Reset' } else { 'Seed' }
            $syncParameters.AlignNewRepository = $true
        }
        else {
            $syncParameters.PromptForStrategy = $true
        }
        [void](Invoke-GitHubSharedWorkflowRepositorySync @syncParameters)
    }
    finally {
        try { Remove-Item -LiteralPath $workParent -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the shared workflow repository; continuing cleanup.' }
    }

    $resultRepository = if ($null -ne $createdRepositoryDetails) {
        $createdRepositoryDetails
    }
    else {
        Wait-GitHubRepositoryReady -Owner $sharedRepoOwnerName -Repo $sharedRepoName
    }
    if ($createdNewSharedRepository) {
        $resultRepository | Add-Member -NotePropertyName 'NewlyCreated' -NotePropertyValue $true
    }
    return $resultRepository
}

function New-GitHubRepositoryInteractive {
    <#
    .SYNOPSIS
        Interactively creates a new GitHub repository.
    .DESCRIPTION
        Prompts for owner, valid repository name and visibility, creates with a README,
        then returns Get-GitHubRepo metadata. Cancellation of visibility selection or
        CLI failure throws; declining ShouldProcess skips prompts and returns nothing.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$DefaultOwner
    )

    if (-not $PSCmdlet.ShouldProcess($DefaultOwner, 'Create GitHub repository interactively')) { return }

    Write-Host ""
    Write-Host "Create a new GitHub repository" -ForegroundColor Green
    Write-Host ""

    $owner = Read-TextWithDefault -Prompt 'Repository owner (user or organization)' -DefaultValue $DefaultOwner

    $repoName = $null
    while ($true) {
        $repoName = Read-TextWithDefault -Prompt 'New repository name'
        if ([string]::IsNullOrWhiteSpace($repoName)) {
            Write-Warning "Repository name cannot be empty."
            continue
        }

        if ($repoName -match '^[A-Za-z0-9._-]+$') {
            break
        }

        Write-Warning "Repository name contains invalid characters. Use letters, numbers, dot (.), underscore (_), or hyphen (-)."
    }

    $visibilityItems = @('Private', 'Public')
    $visibilitySelection = Select-FromMenu -Title "Select repository visibility" -Items $visibilityItems -PromptGuidanceLines @(
        'Choose whether the new repository should be private or public.',
        'Private is recommended unless you intentionally want public visibility.'
    ) -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' -PromptGuidanceRef $ALM4DataverseRef
    if ($null -eq $visibilitySelection) {
        throw "No repository visibility selected."
    }

    $visibilityFlag = if ($visibilitySelection -eq 0) { '--private' } else { '--public' }
    $repoFullName = "$owner/$repoName"
    $visibilityName = $visibilityFlag.TrimStart('-')
    if (-not (Read-YesNo `
                -Prompt "Create GitHub repository '$repoFullName' now?" `
                -PromptGuidanceLines @(
                    "Visibility: $visibilityName.",
                    'Repository creation happens immediately, before preview. If setup is later stopped, the repository remains.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' `
                -PromptGuidanceRef $ALM4DataverseRef `
                -DefaultNo)) {
        throw "Creation of GitHub repository '$repoFullName' was not confirmed."
    }

    $createResult = Invoke-WithSpectreStatus -Status "Creating repository '$repoFullName'..." -ScriptBlock {
        $createArgs = @('repo', 'create', $repoFullName, $visibilityFlag, '--add-readme')
        $output = @(& gh @createArgs 2>&1)
        return [pscustomobject]@{
            ExitCode = $LASTEXITCODE
            Output   = $output
        }
    }

    if ($createResult.ExitCode -ne 0) {
        throw "Failed to create repository '$repoFullName': $(@($createResult.Output) -join "`n")"
    }

    Write-Host "Created repository '$repoFullName'." -ForegroundColor Green
    return Invoke-WithSpectreStatus -Status "Loading repository details for '$repoFullName'..." -ScriptBlock {
        Get-GitHubRepo -Owner $owner -Repo $repoName
    }
}
