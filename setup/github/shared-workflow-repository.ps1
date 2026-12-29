function Get-GitHubSharedWorkflowRepositoryValidationState {
    <#
    .SYNOPSIS
    Checks whether the configured shared workflow repository is accessible.
    .DESCRIPTION
    Does not open the repository selector. Missing or inaccessible configuration is
    returned with a reason so the guided menu can leave selection incomplete. A configured
    upstream repository uses the current setup ref, while other configured repositories
    preserve their ref. User interrupts are rethrown.
    .PARAMETER Repository
    Configured shared workflow repository in owner/repository form, if present.
    .PARAMETER Reference
    Configured workflow ref to preserve when a non-upstream repository remains selected.
    .PARAMETER UpstreamFullName
    Canonical upstream repository used to resolve the configured repository.
    .PARAMETER DefaultOwner
    Default owner passed to the shared repository resolver.
    .PARAMETER UpstreamGitSource
    Git source passed to the shared repository resolver.
    .PARAMETER ALM4DataverseRef
    Upstream template ref used by the shared repository resolver.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][string]$Repository,
        [Parameter()][string]$Reference,
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$DefaultOwner,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$ALM4DataverseRef
    )

    if ([string]::IsNullOrWhiteSpace($Repository)) {
        return [ordered]@{
            Repository      = ''
            Reference       = ''
            ValidationError = 'No shared workflow repository is configured in alm-config.psd1.'
        }
    }

    try {
        $sharedWorkflowRepository = Initialize-GitHubSharedWorkflowFork `
            -UpstreamFullName $UpstreamFullName `
            -DefaultOwner $DefaultOwner `
            -UpstreamGitSource $UpstreamGitSource `
            -Reference $ALM4DataverseRef `
            -PreferredRepositoryFullName $Repository `
            -SelectOnly `
            -UsePreferredRepository
    }
    catch {
        if (Test-IsUserInterruptException -Exception $_.Exception) {
            throw
        }

        $lookupError = ([string]$_.Exception.Message -replace '\s+', ' ').Trim()
        $referenceToPreserve = if ($Repository -ieq $UpstreamFullName) {
            $ALM4DataverseRef
        }
        elseif ([string]::IsNullOrWhiteSpace($Reference)) {
            'main'
        }
        else {
            $Reference
        }
        return [ordered]@{
            Repository      = $Repository
            Reference       = $referenceToPreserve
            ValidationError = "Could not access configured shared workflow repository '$Repository': $lookupError"
        }
    }

    $resolvedRepository = [string]$sharedWorkflowRepository.nameWithOwner
    if ([string]::IsNullOrWhiteSpace($resolvedRepository)) {
        throw 'Configured shared workflow repository lookup returned no owner/repository name.'
    }

    $defaultBranch = [string](Get-OptionalObjectPropertyValue `
            -InputObject (Get-OptionalObjectPropertyValue -InputObject $sharedWorkflowRepository -PropertyName 'defaultBranchRef') `
            -PropertyName 'name')
    $resolvedReference = Get-GitHubSharedWorkflowRepositoryReference `
        -Repository $resolvedRepository `
        -UpstreamRepository $UpstreamFullName `
        -DefaultBranch $defaultBranch `
        -UpstreamReference $ALM4DataverseRef
    if ($resolvedRepository -ine $UpstreamFullName -and -not [string]::IsNullOrWhiteSpace($Reference)) {
        $resolvedReference = $Reference
    }

    return [ordered]@{
        Repository      = $resolvedRepository
        Reference       = $resolvedReference
        ValidationError = ''
    }
}

function Get-GitHubSharedWorkflowRepositoryReference {
    <#
    .SYNOPSIS
    Gets the ref used for a selected shared workflow repository.
    .DESCRIPTION
    Direct use of the upstream repository stays pinned to the ref setup is running;
    other repositories use their default branch, falling back to main.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$UpstreamRepository,
        [Parameter()][AllowEmptyString()][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$UpstreamReference
    )

    if ($Repository -ieq $UpstreamRepository) {
        return $UpstreamReference
    }
    if (-not [string]::IsNullOrWhiteSpace($DefaultBranch)) {
        return $DefaultBranch
    }
    return 'main'
}

function Select-GitHubSharedWorkflowRepositoryState {
    <#
    .SYNOPSIS
    Selects a shared workflow repository without checking or changing its version.
    .DESCRIPTION
    Re-selecting the current repository preserves its configured ref. A different repository
    uses its default branch, falling back to main when the provider returns no default; direct
    use of the upstream repository uses the setup ref. An empty current repository opens the
    selector without a preferred choice.     A repository created during selection remains recorded as newly created while that
    repository stays selected, even if a later provider response omits the marker. A
    different selection clears the marker so its strategy step is recalculated.
    .PARAMETER RepositoryState
    Mutable repository/ref state shared with setup previews and publication.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$DefaultOwner,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference
    )

    $previousRepository = [string]$RepositoryState.Repository

    $selectedSharedWorkflowRepo = Initialize-GitHubSharedWorkflowFork `
        -UpstreamFullName $UpstreamFullName `
        -DefaultOwner $DefaultOwner `
        -UpstreamGitSource $UpstreamGitSource `
        -Reference $Reference `
        -PreferredRepositoryFullName $previousRepository `
        -SelectOnly
    $selectedRepository = [string]$selectedSharedWorkflowRepo.nameWithOwner
    if ([string]::IsNullOrWhiteSpace($selectedRepository)) {
        throw 'Shared workflow repository selection did not return a valid owner/repository name.'
    }
    $selectedRepositoryParts = $selectedRepository.Split('/', 2)
    if (
        $selectedRepositoryParts.Count -ne 2 -or
        [string]::IsNullOrWhiteSpace($selectedRepositoryParts[0]) -or
        [string]::IsNullOrWhiteSpace($selectedRepositoryParts[1])
    ) {
        throw 'Shared workflow repository selection did not return a valid owner/repository name.'
    }

    $defaultBranch = [string](Get-OptionalObjectPropertyValue `
            -InputObject (Get-OptionalObjectPropertyValue -InputObject $selectedSharedWorkflowRepo -PropertyName 'defaultBranchRef') `
            -PropertyName 'name')
    $selectedReference = Get-GitHubSharedWorkflowRepositoryReference `
        -Repository $selectedRepository `
        -UpstreamRepository $UpstreamFullName `
        -DefaultBranch $defaultBranch `
        -UpstreamReference $Reference
    if (
        $selectedRepository -ieq $previousRepository -and
        $selectedRepository -ine $UpstreamFullName -and
        -not [string]::IsNullOrWhiteSpace([string]$RepositoryState.Reference)
    ) {
        $selectedReference = [string]$RepositoryState.Reference
    }

    if ($selectedRepository -ine $previousRepository) {
        foreach ($stateKey in @(
                'BackupBranchCreatedDuringSetup',
                'BackupBranchName',
                'BackupSourceBranch',
                'ActionsAccessPolicyCheckedDuringSetup',
                'ActionsAccessPolicyChangedDuringSetup',
                'ActionsAccessLevel'
            )) {
            [void]$RepositoryState.Remove($stateKey)
        }
    }
    $RepositoryState.Repository = $selectedRepository
    $RepositoryState.Reference = $selectedReference
    $RepositoryState.IsUpstreamRepository = ($selectedRepository -ieq $UpstreamFullName)
    $RepositoryState.ValidationError = ''
    $RepositoryState.NewlyCreated = (
        [bool](Get-OptionalObjectPropertyValue -InputObject $selectedSharedWorkflowRepo -PropertyName 'NewlyCreated') -or
        (
            $selectedRepository -ieq $previousRepository -and
            [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'NewlyCreated')
        )
    )
    return $RepositoryState
}

function Update-GitHubSharedWorkflowRepositoryState {
    <#
    .SYNOPSIS
    Checks and updates the selected shared workflow repository and its Actions access policy.
    .DESCRIPTION
    Uses the selected repository without reopening the selection menu. Its configured ref is
    preserved for generated workflows while the repository is reconciled to Reference.
    The upstream repository itself is read-only and is never reconciled or modified. Repository
    reconciliation and the Actions access-policy update are gated by ShouldProcess.
    CheckOnly performs only the read-only comparison and never changes the repository;
    ContinueOnCheckError records a failed comparison on the state instead of throwing.
    .PARAMETER RepositoryState
    Mutable repository/ref state shared with setup previews and publication.
    .PARAMETER Reference
    Upstream template ref used to reconcile the selected repository.
    .PARAMETER CheckOnly
    Resolves the selected repository and compares its default branch with Reference
    without changing repository content or the Actions access policy. Records UpdateKind,
    PendingUpdate and UpdateStatus on RepositoryState so the menu and preview can disclose
    the update that Apply will perform.
    .PARAMETER AccessPolicyCheckOnly
    Checks the selected repository's Actions access policy without comparing or changing
    repository history or changing the policy.
    .PARAMETER UpdateStrategy
    Update to perform when not using CheckOnly. Seed initializes an empty repository;
    FastForward, Rebase, Reset and LeaveUnchanged apply to repositories with history.
    An update is required by the current comparison when this is empty.
    .PARAMETER CreateBackup
    Creates a backup branch before a Rebase or Reset without prompting. The caller
    collects the decision before Preview; the branch is created when Apply runs.
    .PARAMETER ContinueOnCheckError
    With CheckOnly, records a failed comparison as UpdateKind Error and returns the state.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$DefaultOwner,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter()][switch]$CheckOnly,
        [Parameter()][switch]$AccessPolicyCheckOnly,
        [Parameter()][ValidateSet('', 'None', 'Seed', 'FastForward', 'Rebase', 'Reset', 'LeaveUnchanged')][string]$UpdateStrategy = '',
        [Parameter()][bool]$CreateBackup = $false,
        [Parameter()][switch]$PromptForBackup,
        [Parameter()][switch]$ContinueOnCheckError,
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = ''
    )

    $currentRepository = [string]$RepositoryState.Repository
    if ([string]::IsNullOrWhiteSpace($currentRepository)) {
        $message = 'A shared workflow repository must be selected before its version can be checked.'
        if ($CheckOnly -and $ContinueOnCheckError) {
            $RepositoryState.UpdateKind = 'Error'
            $RepositoryState.PendingUpdate = $false
            $RepositoryState.UpdateStrategy = ''
            $RepositoryState.UpdateStatus = "Check failed: $message"
            $RepositoryState.Changed = $false
            return $RepositoryState
        }
        throw $message
    }
    if ($currentRepository -ieq $UpstreamFullName) {
        $RepositoryState.Reference = $Reference
        $RepositoryState.IsUpstreamRepository = $true
        $RepositoryState.UpdateKind = 'UpToDate'
        $RepositoryState.PendingUpdate = $false
        $RepositoryState.UpdateStatus = "Using the upstream repository directly at '$Reference'; the source repository will not be modified."
        $RepositoryState.UpdateStrategy = 'None'
        $RepositoryState.CanFastForward = $false
        $RepositoryState.IsAhead = $false
        $RepositoryState.MatchesCanonicalUpstreamDefault = $false
        $RepositoryState.Changed = $false
        return $RepositoryState
    }
    if ($AccessPolicyCheckOnly) {
        $selectedRepositoryParts = $currentRepository.Split('/', 2)
        if (
            $selectedRepositoryParts.Count -ne 2 -or
            [string]::IsNullOrWhiteSpace($selectedRepositoryParts[0]) -or
            [string]::IsNullOrWhiteSpace($selectedRepositoryParts[1])
        ) {
            throw 'Shared workflow repository check did not return a valid owner/repository name.'
        }

        $accessPolicyState = Get-GitHubSharedWorkflowAccessPolicyState `
            -Owner $selectedRepositoryParts[0] `
            -Repo $selectedRepositoryParts[1]
        $RepositoryState.ActionsAccessPolicyCheckedDuringSetup = $true
        $RepositoryState.ActionsAccessPolicyChangedDuringSetup = [bool](Get-OptionalObjectPropertyValue `
                -InputObject $RepositoryState `
                -PropertyName 'ActionsAccessPolicyChangedDuringSetup')
        $RepositoryState.ActionsAccessPolicyChangeRequired = [bool]$accessPolicyState.ChangeRequired
        $RepositoryState.ActionsAccessLevel = [string]$accessPolicyState.DesiredAccessLevel
        return $RepositoryState
    }
    if (-not $CheckOnly -and [string]::IsNullOrWhiteSpace($UpdateStrategy)) {
        throw 'UpdateStrategy is required when not using CheckOnly.'
    }
    if (-not $CheckOnly -and -not $PSCmdlet.ShouldProcess($currentRepository, 'Update shared workflow repository and Actions access policy')) {
        return $RepositoryState
    }

    $workParent = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-ForkCheck-" + [guid]::NewGuid().ToString('n'))
    $workRoot = Join-Path $workParent 'repo'
    New-DirectoryIfMissing -Path $workParent
    try {
        try {
            # Resolve without opening the selection menu. The temporary clone is
            # discarded after the comparison or reconciliation.
            $sharedWorkflowRepo = Initialize-GitHubSharedWorkflowFork `
                -UpstreamFullName $UpstreamFullName `
                -DefaultOwner $DefaultOwner `
                -UpstreamGitSource $UpstreamGitSource `
                -Reference $Reference `
                -PreferredRepositoryFullName $currentRepository `
                -SelectOnly `
                -UsePreferredRepository
            $selectedRepository = [string]$sharedWorkflowRepo.nameWithOwner
            if ([string]::IsNullOrWhiteSpace($selectedRepository)) {
                throw 'Shared workflow repository check did not return a valid owner/repository name.'
            }
            $defaultBranch = 'main'
            if ($sharedWorkflowRepo.defaultBranchRef -and $sharedWorkflowRepo.defaultBranchRef.name) {
                $defaultBranch = [string]$sharedWorkflowRepo.defaultBranchRef.name
            }

            $syncResult = Invoke-GitHubSharedWorkflowRepositorySync `
                -RepositoryFullName $selectedRepository `
                -DefaultBranch $defaultBranch `
                -WorkRoot $workRoot `
                -UpstreamFullName $UpstreamFullName `
                -UpstreamGitSource $UpstreamGitSource `
                -Reference $Reference `
                -CheckOnly:$CheckOnly `
                -UpdateStrategy $UpdateStrategy `
                -CreateBackup:$CreateBackup `
                -PromptForBackup:$PromptForBackup `
                -UpstreamAccessToken $UpstreamAccessToken

            $RepositoryState.Repository = $selectedRepository
            $RepositoryState.IsUpstreamRepository = ($selectedRepository -ieq $UpstreamFullName)
            $RepositoryState.DefaultBranch = $defaultBranch
            $RepositoryState.UpdateKind = [string]$syncResult.UpdateKind
            $RepositoryState.PendingUpdate = [bool]$syncResult.PendingUpdate
            $RepositoryState.UpdateStatus = [string]$syncResult.UpdateStatus
            $RepositoryState.CanFastForward = [bool]$syncResult.CanFastForward
            $RepositoryState.IsAhead = [bool]$syncResult.IsAhead
            $RepositoryState.MatchesCanonicalUpstreamDefault = [bool]$syncResult.MatchesCanonicalUpstreamDefault
            $RepositoryState.Changed = [bool]$syncResult.Changed
            $RepositoryState.BackupBranchCreatedDuringSetup = [bool](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupBranchCreated')
            $RepositoryState.BackupBranchName = [string](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupBranchName')
            $RepositoryState.BackupSourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupSourceBranch')
            if ($CheckOnly) {
                $RepositoryState.UpdateStrategy = if ([bool]$syncResult.PendingUpdate) { '' } else { 'None' }
                if (-not $RepositoryState.IsUpstreamRepository) {
                    $selectedRepositoryParts = $selectedRepository.Split('/', 2)
                    if ($selectedRepositoryParts.Count -ne 2) {
                        throw 'Shared workflow repository check did not return a valid owner/repository name.'
                    }
                    $accessPolicyState = Get-GitHubSharedWorkflowAccessPolicyState `
                        -Owner $selectedRepositoryParts[0] `
                        -Repo $selectedRepositoryParts[1]
                    $RepositoryState.ActionsAccessPolicyCheckedDuringSetup = $true
                    $RepositoryState.ActionsAccessPolicyChangedDuringSetup = $false
                    $RepositoryState.ActionsAccessPolicyChangeRequired = [bool]$accessPolicyState.ChangeRequired
                    $RepositoryState.ActionsAccessLevel = [string]$accessPolicyState.DesiredAccessLevel
                }
                else {
                    $RepositoryState.ActionsAccessPolicyCheckedDuringSetup = $false
                    $RepositoryState.ActionsAccessPolicyChangeRequired = $false
                }
            }
        }
        catch {
            if (-not $CheckOnly -or -not $ContinueOnCheckError) {
                throw
            }

            $message = ([string]$_.Exception.Message -replace '\s+', ' ').Trim()
            $RepositoryState.UpdateKind = 'Error'
            $RepositoryState.PendingUpdate = $false
            $RepositoryState.UpdateStrategy = ''
            $RepositoryState.UpdateStatus = "Check failed: $message"
            $RepositoryState.CanFastForward = $false
            $RepositoryState.IsAhead = $false
            $RepositoryState.MatchesCanonicalUpstreamDefault = $false
            $RepositoryState.Changed = $false
            $RepositoryState.ActionsAccessPolicyCheckedDuringSetup = $false
            $RepositoryState.ActionsAccessPolicyChangeRequired = $false
            return $RepositoryState
        }
    }
    finally {
        if (Test-Path -LiteralPath $workParent) {
            try { Remove-Item -LiteralPath $workParent -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the shared workflow repository check clone; continuing cleanup.' }
        }
    }

    if (-not $CheckOnly) {
        $selectedRepositoryParts = ([string]$RepositoryState.Repository).Split('/', 2)
        if (
            $selectedRepositoryParts.Count -ne 2 -or
            [string]::IsNullOrWhiteSpace($selectedRepositoryParts[0]) -or
            [string]::IsNullOrWhiteSpace($selectedRepositoryParts[1])
        ) {
            throw 'Shared workflow repository update did not return a valid owner/repository name.'
        }

        $accessPolicyResult = Invoke-WithSpectreStatus -Status "Checking Actions access policy on shared workflow repository '$($RepositoryState.Repository)'..." -ScriptBlock {
            Initialize-GitHubSharedWorkflowAccessPolicy -Owner $selectedRepositoryParts[0] -Repo $selectedRepositoryParts[1]
        }
        $RepositoryState.ActionsAccessPolicyCheckedDuringSetup = [bool]$accessPolicyResult.Verified
        $RepositoryState.ActionsAccessPolicyChangedDuringSetup = [bool]$accessPolicyResult.Changed
        $RepositoryState.ActionsAccessLevel = [string]$accessPolicyResult.AccessLevel
        $RepositoryState.ActionsAccessPolicyChangeRequired = $false
    }

    return $RepositoryState
}

function Get-GitHubSharedRepositoryUpstreamMetadata {
    <#
    .SYNOPSIS
        Reads upstream tracking hints for a shared repository on GitHub.
    .DESCRIPTION
        Reads .github/upstream-release.json from the shared repository, the repository
        variable UPSTREAM_REPOSITORY used by track-upstream-release, and a local
        checkout state file when setup runs from one. Each lookup is best effort; missing
        or unreadable values are returned blank so setup can prompt with the next hint.
    .PARAMETER RepositoryFullName
        Selected shared repository in owner/repository form.
    .PARAMETER DefaultBranch
        Branch used when reading .github/upstream-release.json.
    .PARAMETER LocalRepositoryRoot
        Optional local checkout containing .github/upstream-release.json.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns the tracking metadata fields used by upstream release discovery.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][string]$RepositoryFullName,
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = '',
        [Parameter()][AllowEmptyString()][string]$LocalRepositoryRoot = ''
    )

    $metadata = [ordered]@{
        StateFileUpstreamRepository = ''
        StateFileTag                = ''
        RepositoryVariableUpstream  = ''
        LocalUpstreamRepository     = ''
        LocalTag                    = ''
    }
    $localMetadata = Read-SharedRepositoryTrackingMetadataFile -RepositoryRoot $LocalRepositoryRoot
    if ($null -ne $localMetadata) {
        $metadata.LocalUpstreamRepository = [string]$localMetadata.UpstreamRepository
        $metadata.LocalTag = [string]$localMetadata.Tag
    }

    $parts = $RepositoryFullName.Split('/', 2)
    if ($parts.Count -ne 2 -or [string]::IsNullOrWhiteSpace($parts[0]) -or [string]::IsNullOrWhiteSpace($parts[1])) {
        return $metadata
    }
    $owner = $parts[0]
    $repo = $parts[1]
    $ref = if ([string]::IsNullOrWhiteSpace($DefaultBranch)) { 'main' } else { $DefaultBranch }
    try {
        $stateFileResponse = Invoke-GhApi -Endpoint "repos/$owner/$repo/contents/.github/upstream-release.json?ref=$([uri]::EscapeDataString($ref))" -AllowNotFound
        if ($stateFileResponse -and -not [string]::IsNullOrWhiteSpace([string]$stateFileResponse.content)) {
            $decoded = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String(([string]$stateFileResponse.content -replace '\s', '')))
            $stateMetadata = ConvertFrom-SharedRepositoryTrackingMetadataJson -JsonContent $decoded
            if ($null -ne $stateMetadata) {
                $metadata.StateFileUpstreamRepository = [string]$stateMetadata.UpstreamRepository
                $metadata.StateFileTag = [string]$stateMetadata.Tag
            }
        }
    }
    catch {
        Write-Verbose "Could not read .github/upstream-release.json from '$RepositoryFullName': $($_.Exception.Message)"
    }
    try {
        $variableResponse = Invoke-GhApi -Endpoint "repos/$owner/$repo/actions/variables/UPSTREAM_REPOSITORY" -AllowNotFound -AllowForbidden
        if ($variableResponse -and -not [string]::IsNullOrWhiteSpace([string]$variableResponse.value)) {
            $metadata.RepositoryVariableUpstream = ([string]$variableResponse.value).Trim()
        }
    }
    catch {
        Write-Verbose "Could not read the UPSTREAM_REPOSITORY variable from '$RepositoryFullName': $($_.Exception.Message)"
    }
    return $metadata
}

function Get-GitHubSharedRepositoryHistoryUpstreamTag {
    <#
    .SYNOPSIS
        Finds a shared repository's current upstream release from its Git history.
    .DESCRIPTION
        Clones the shared repository into a temporary directory, fetches upstream tags
        under a private ref namespace, and returns the newest release tag reachable from
        the default branch. Lookup failures are reported as a verbose message so setup
        can fall back to the running setup version instead of blocking the update flow.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryFullName,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter()][AllowEmptyCollection()][pscustomobject[]]$Releases = @(),
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = '',
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = 'main'
    )

    if (@($Releases).Count -eq 0) {
        return ''
    }
    $workParent = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-UpstreamHistory-" + [guid]::NewGuid().ToString('n'))
    $workRoot = Join-Path $workParent 'repo'
    New-DirectoryIfMissing -Path $workParent
    try {
        $cloneOutput = @()
        $cloneExitCode = 1
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $cloneOutput = @(& gh repo clone $RepositoryFullName $workRoot 2>&1)
            $cloneExitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
        if ($cloneExitCode -ne 0) {
            Write-Verbose "Could not clone '$RepositoryFullName' to inspect its upstream release history: $($cloneOutput -join ' ')"
            return ''
        }
        Set-GitHubCloneCredentialHelper -RepoRoot $workRoot
        $branch = if ([string]::IsNullOrWhiteSpace($DefaultBranch)) { 'main' } else { $DefaultBranch }
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & git -C $workRoot checkout $branch 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                & git -C $workRoot checkout -b $branch "origin/$branch" 2>&1 | Out-Null
            }
            & git -C $workRoot remote add upstream-tags $UpstreamGitSource 2>&1 | Out-Null
            $authArguments = @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource $UpstreamGitSource -AccessToken $UpstreamAccessToken)
            & git @authArguments -C $workRoot fetch --quiet --no-tags upstream-tags '+refs/tags/*:refs/setup-upstream-tags/*' 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Verbose "Could not fetch upstream tags for '$RepositoryFullName'; using the fallback release baseline."
                return ''
            }
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
        return Find-SharedRepositoryUpstreamHistoryTag -RepositoryPath $workRoot -Releases $Releases
    }
    catch {
        Write-Verbose "Could not determine the upstream release history of '$RepositoryFullName': $($_.Exception.Message)"
        return ''
    }
    finally {
        if (Test-Path -LiteralPath $workParent) {
            try { Remove-Item -LiteralPath $workParent -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the upstream history clone; continuing cleanup.' }
        }
    }
}

function Get-GitHubSharedWorkflowAccessPolicyPlanChange {
    <#
    .SYNOPSIS
    Describes the Actions access-policy change that shared-repository setup performs or already performed.
    .DESCRIPTION
    Returns an action/Resource/Target/Details object for the private shared repository's
    Actions access policy. Apply always checks the policy and changes it when required, so
    setup previews and the application-resource plan must disclose the same write. Returns
    nothing for the upstream repository, which is never modified, or when no repository is
    selected. A token that could not verify the policy is reported as a review item instead
    of being treated as a no-op.
    .PARAMETER RepositoryState
    State recorded by Update-GitHubSharedWorkflowRepositoryState.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState
    )

    if ([bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'IsUpstreamRepository')) {
        return
    }
    $sharedRepository = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'Repository')
    if ([string]::IsNullOrWhiteSpace($sharedRepository)) {
        return
    }

    $policyChecked = [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'ActionsAccessPolicyCheckedDuringSetup')
    $policyChanged = [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'ActionsAccessPolicyChangedDuringSetup')
    $accessLevel = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'ActionsAccessLevel')
    if ($policyChanged) {
        return [pscustomobject]@{
            Action   = 'Already applied'
            Resource = 'GitHub shared-workflow Actions access policy'
            Target   = $sharedRepository
            Details  = "Changed the private repository access level to '$accessLevel' during setup. This policy is already applied."
        }
    }
    if ($policyChecked -and [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'ActionsAccessPolicyChangeRequired')) {
        return [pscustomobject]@{
            Action   = 'Update'
            Resource = 'GitHub shared-workflow Actions access policy'
            Target   = $sharedRepository
            Details  = "Set the private repository access level to '$accessLevel' so its composite actions can be used by other repositories owned by the same account or organization."
        }
    }
    if (-not $policyChecked) {
        return [pscustomobject]@{
            Action   = 'Review'
            Resource = 'GitHub shared-workflow Actions access policy'
            Target   = $sharedRepository
            Details  = 'The current token could not verify the access policy. No change was made during setup.'
        }
    }
}

function Get-GitHubSharedWorkflowRepositoryUpdateSummary {
    <#
    .SYNOPSIS
    Formats the shared workflow repository update state for the guided setup menu.
    .DESCRIPTION
    Returns a short status that distinguishes a required strategy, a selected strategy
    and a completed comparison with no action required. Errors are returned verbatim so
    the user can see why the check failed.
    .PARAMETER RepositoryState
    State recorded by Update-GitHubSharedWorkflowRepositoryState.
    .PARAMETER Reference
    Upstream template ref used in strategy descriptions.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter(Mandatory)][string]$Reference
    )

    $updateKind = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateKind')
    $updateStatus = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateStatus')
    $pendingUpdate = [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'PendingUpdate')
    $updateStrategy = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateStrategy')

    if ($updateKind -eq 'Error') {
        return $updateStatus
    }

    switch ($updateStrategy) {
        'Seed' { return "Seed from '$Reference' on apply" }
        'FastForward' { return "Fast-forward to '$Reference' on apply" }
        'Rebase' { return "Rebase onto '$Reference' on apply" }
        'Reset' { return "Reset to '$Reference' on apply" }
        'LeaveUnchanged' { return 'Leave unchanged (no repository update on apply)' }
        'None' { return "No action needed. $updateStatus" }
    }

    if ($pendingUpdate) {
        if ([string]::IsNullOrWhiteSpace($updateStatus)) {
            return "Update strategy required against '$Reference'"
        }
        return "Update strategy required. $updateStatus"
    }

    if ([string]::IsNullOrWhiteSpace($updateStatus)) {
        return "Check against '$Reference'"
    }
    return "No action needed. $updateStatus"
}

function Invoke-GitHubSharedRepositoryOnlySetup {
    <#
    .SYNOPSIS
        Runs guided setup for one GitHub shared repository without an application repository.
    .DESCRIPTION
        Authenticates with GitHub, selects an existing shared repository copy or the
        upstream repository, assesses its update state against the setup reference,
        and applies the selected strategy after Preview and Apply confirmation. No
        application repository is cloned, edited, or required. The completion screen
        explains how consuming repositories adopt the updated shared history.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter()][string]$DefaultOwner = 'ALM4Dataverse',
        [Parameter()][string]$PreferredRepositoryFullName = '',
        [Parameter()][string]$PreferredReference = '',
        [Parameter()][string]$PreferredUpstreamRepository = '',
        [Parameter()][string]$PreferredUpstreamRef = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][switch]$WebMode
    )

    $script:SharedRepositoryOnlySetup = @{
        UpstreamFullName            = $UpstreamFullName
        UpstreamGitSource           = $UpstreamGitSource
        DefaultUpstreamFullName     = $UpstreamFullName
        DefaultUpstreamGitSource    = $UpstreamGitSource
        UpstreamAccessToken         = ''
        Reference                   = $Reference
        TargetReference             = $Reference
        CurrentUpstreamRelease      = ''
        CurrentUpstreamReleaseSource = ''
        AvailableReleases           = @()
        DefaultOwner                = if ([string]::IsNullOrWhiteSpace($DefaultOwner)) { 'ALM4Dataverse' } else { $DefaultOwner }
        PreferredRepositoryFullName = $PreferredRepositoryFullName
        PreferredReference          = $PreferredReference
        PreferredUpstreamRepository = $PreferredUpstreamRepository
        PreferredUpstreamRef        = $PreferredUpstreamRef
        TenantId                    = $TenantId
        WebMode                     = [bool]$WebMode
        Authenticated               = $false
        State                       = [ordered]@{
            Repository                      = ''
            Reference                       = ''
            IsUpstreamRepository            = $false
            ValidationError                 = ''
            NewlyCreated                    = $false
            UpdateKind                      = 'Unknown'
            PendingUpdate                   = $false
            UpdateStatus                    = ''
            UpdateStrategy                  = ''
            DefaultBranch                   = ''
            CreateBackupBeforeUpdate        = $false
            BackupChoiceConfirmed           = $false
            CanFastForward                  = $false
            IsAhead                         = $false
            MatchesCanonicalUpstreamDefault = $false
            Changed                         = $false
            BackupBranchCreatedDuringSetup  = $false
            BackupBranchName                = ''
            BackupSourceBranch              = ''
            UpstreamRepository              = $UpstreamFullName
            TargetReference                 = $Reference
            CurrentUpstreamRelease          = ''
            CurrentUpstreamReleaseSource    = ''
        }
    }

    $script:SharedRepositoryOnlySetup.RefreshAssessment = {
        $setup = $script:SharedRepositoryOnlySetup
        $state = $setup.State
        if ([string]::IsNullOrWhiteSpace([string]$state.Repository)) { return }
        if ([bool]$state.NewlyCreated) {
            [void](Update-GitHubSharedWorkflowRepositoryState `
                -RepositoryState $state `
                -UpstreamFullName $setup.UpstreamFullName `
                -DefaultOwner $setup.DefaultOwner `
                -UpstreamGitSource $setup.UpstreamGitSource `
                -Reference $setup.TargetReference `
                -UpstreamAccessToken $setup.UpstreamAccessToken `
                -AccessPolicyCheckOnly)
            $state.UpdateKind = 'UpToDate'
            $state.PendingUpdate = $false
            $state.UpdateStatus = "Created and aligned to '$($setup.TargetReference)'."
            $state.UpdateStrategy = 'None'
            return
        }
        [void](Update-GitHubSharedWorkflowRepositoryState `
            -RepositoryState $state `
            -UpstreamFullName $setup.UpstreamFullName `
            -DefaultOwner $setup.DefaultOwner `
            -UpstreamGitSource $setup.UpstreamGitSource `
            -Reference $setup.TargetReference `
            -UpstreamAccessToken $setup.UpstreamAccessToken `
            -CheckOnly `
            -ContinueOnCheckError)
    }

    $setupSteps = @(
        [pscustomobject]@{
            Name = 'Authenticate with GitHub'
            HelpDocRelativePath = 'docs/setup/automated-setup.md#before-you-start'
            LockAfterCompletion = $true
            Summary = {
                if ($script:SharedRepositoryOnlySetup.Authenticated) { 'Signed in to GitHub' } else { 'Not signed in' }
            }
            Action = {
                $setup = $script:SharedRepositoryOnlySetup
                $authentication = Initialize-GitHubSetupAuthentication -TenantId $setup.TenantId -GitHubOnly
                if ($authentication) { $setup.TenantId = [string]$authentication.TenantId }
                $setup.Authenticated = $true
                if ($setup.WebMode) { Publish-SetupWebIdentity -Reference $setup.Reference -Repository $setup.UpstreamFullName }
            }
            IsComplete = { [bool]$script:SharedRepositoryOnlySetup.Authenticated }
        },
        [pscustomobject]@{
            Name = 'Select shared repository'
            HelpDocRelativePath = 'docs/usage/shared-repository.md#update-a-shared-repository-only'
            Summary = {
                $state = $script:SharedRepositoryOnlySetup.State
                if ([string]::IsNullOrWhiteSpace([string]$state.Repository)) { 'Not selected' }
                elseif (-not [string]::IsNullOrWhiteSpace([string]$state.TargetReference)) {
                    "$($state.Repository) ($($state.Reference)) <- $($state.UpstreamRepository) ($($state.TargetReference))"
                }
                else { "$($state.Repository) ($($state.Reference))" }
            }
            Action = {
                $setup = $script:SharedRepositoryOnlySetup
                $selectionParameters = @{
                    UpstreamFullName  = $setup.UpstreamFullName
                    DefaultOwner      = $setup.DefaultOwner
                    UpstreamGitSource = $setup.UpstreamGitSource
                    Reference         = $setup.Reference
                    SelectOnly        = $true
                    ExistingOnly      = $true
                }
                if (-not [string]::IsNullOrWhiteSpace($setup.PreferredRepositoryFullName)) {
                    $selectionParameters.PreferredRepositoryFullName = $setup.PreferredRepositoryFullName
                    $selectionParameters.UsePreferredRepository = $true
                }
                $selected = Initialize-GitHubSharedWorkflowFork @selectionParameters
                $repository = [string]$selected.nameWithOwner
                if ([string]::IsNullOrWhiteSpace($repository)) {
                    throw 'Shared repository selection did not return owner/repository.'
                }
                $defaultBranch = [string](Get-OptionalObjectPropertyValue `
                        -InputObject (Get-OptionalObjectPropertyValue -InputObject $selected -PropertyName 'defaultBranchRef') `
                        -PropertyName 'name')
                if ([string]::IsNullOrWhiteSpace($defaultBranch)) { $defaultBranch = 'main' }
                $reference = if ($repository -ieq $setup.UpstreamFullName) {
                    $setup.Reference
                }
                elseif (
                    -not [string]::IsNullOrWhiteSpace($setup.PreferredReference) -and
                    $repository -ieq $setup.PreferredRepositoryFullName
                ) {
                    $setup.PreferredReference
                }
                else {
                    Get-GitHubSharedWorkflowRepositoryReference `
                        -Repository $repository `
                        -UpstreamRepository $setup.UpstreamFullName `
                        -DefaultBranch $defaultBranch `
                        -UpstreamReference $setup.Reference
                }
                $state = $setup.State
                $state.Repository = $repository
                $state.Reference = $reference
                $state.DefaultBranch = $defaultBranch
                $state.IsUpstreamRepository = $repository -ieq $setup.UpstreamFullName
                $state.NewlyCreated = [bool](Get-OptionalObjectPropertyValue -InputObject $selected -PropertyName 'NewlyCreated')
                $state.UpdateKind = 'Unknown'
                $state.PendingUpdate = $false
                $state.UpdateStatus = ''
                $state.UpdateStrategy = ''
                $state.CreateBackupBeforeUpdate = $false
                $state.BackupChoiceConfirmed = $false
                $state.Changed = $false

                $localRepositoryRoot = if ($script:SetupRepositoryRoot) { [string]$script:SetupRepositoryRoot } else { '' }
                $metadata = Get-GitHubSharedRepositoryUpstreamMetadata `
                    -RepositoryFullName $repository `
                    -DefaultBranch $defaultBranch `
                    -LocalRepositoryRoot $localRepositoryRoot
                $detectedUpstream = ''
                foreach ($candidate in @(
                        [string]$env:UPSTREAM_REPOSITORY,
                        [string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'StateFileUpstreamRepository'),
                        [string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'RepositoryVariableUpstream'),
                        [string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'LocalUpstreamRepository')
                    )) {
                    if (-not [string]::IsNullOrWhiteSpace($candidate)) { $detectedUpstream = $candidate; break }
                }
                $selectedUpstream = Resolve-SharedRepositoryUpstreamTarget `
                    -DetectedRepository $detectedUpstream `
                    -PreferredRepository $setup.PreferredUpstreamRepository `
                    -FallbackRepository $setup.DefaultUpstreamFullName `
                    -PreferredRef $setup.PreferredUpstreamRef `
                    -FallbackCurrentTag $setup.Reference `
                    -StateFileUpstreamRepository ([string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'StateFileUpstreamRepository')) `
                    -StateFileTag ([string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'StateFileTag')) `
                    -FindHistoryTag {
                        param($releaseList, $accessToken, $upstreamRepository)
                        Get-GitHubSharedRepositoryHistoryUpstreamTag `
                            -RepositoryFullName $repository `
                            -UpstreamGitSource (ConvertTo-SharedRepositoryUpstreamGitSource -RepositoryFullName $upstreamRepository) `
                            -Releases $releaseList `
                            -UpstreamAccessToken ([string]$accessToken) `
                            -DefaultBranch $defaultBranch
                    } `
                    -AllowLoginToken `
                    -SelectionTitle "Select the upstream release to update '$repository' to" `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#update-a-shared-repository-only' `
                    -PromptGuidanceRef $setup.Reference
                $setup.UpstreamFullName = [string]$selectedUpstream.UpstreamRepository
                $setup.UpstreamGitSource = [string]$selectedUpstream.UpstreamGitSource
                $setup.UpstreamAccessToken = [string]$selectedUpstream.UpstreamAccessToken
                $setup.TargetReference = [string]$selectedUpstream.TargetReference
                $setup.CurrentUpstreamRelease = [string]$selectedUpstream.CurrentRelease
                $setup.CurrentUpstreamReleaseSource = [string]$selectedUpstream.CurrentReleaseSource
                $setup.AvailableReleases = @($selectedUpstream.AvailableReleases)
                $state.UpstreamRepository = [string]$setup.UpstreamFullName
                $state.TargetReference = [string]$setup.TargetReference
                $state.CurrentUpstreamRelease = [string]$setup.CurrentUpstreamRelease
                $state.CurrentUpstreamReleaseSource = [string]$setup.CurrentUpstreamReleaseSource
                $state.IsUpstreamRepository = $repository -ieq $setup.UpstreamFullName

                Set-Alm4DataverseDocumentationSource -Repository $repository -Ref $reference
                if ($setup.WebMode) { Publish-SetupWebIdentity -Reference $reference -Repository $repository }
                & $setup.RefreshAssessment
            }
            IsComplete = { -not [string]::IsNullOrWhiteSpace([string]$script:SharedRepositoryOnlySetup.State.Repository) }
        },
        [pscustomobject]@{
            Name = 'Assess shared repository update'
            HelpDocRelativePath = 'docs/usage/shared-repository.md#update-a-shared-repository-only'
            Summary = {
                $setup = $script:SharedRepositoryOnlySetup
                Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState $setup.State -Reference $setup.TargetReference
            }
            Action = {
                $setup = $script:SharedRepositoryOnlySetup
                & $setup.RefreshAssessment
                $state = $setup.State
                if ([string]$state.UpdateKind -eq 'Error') {
                    Write-Host $state.UpdateStatus -ForegroundColor Red
                    Request-SetupWizardBack
                }
                $branch = if (-not [string]::IsNullOrWhiteSpace([string]$state.DefaultBranch)) { [string]$state.DefaultBranch } else { [string]$state.Reference }
                $accessPolicyChange = Get-GitHubSharedWorkflowAccessPolicyPlanChange -RepositoryState $state
                $accessPolicyPlan = if ([bool]$state.IsUpstreamRepository) {
                    'Not changed; the upstream repository is read-only.'
                }
                elseif ($accessPolicyChange) {
                    "$($accessPolicyChange.Action): $($accessPolicyChange.Details)"
                }
                else {
                    'No change required.'
                }
                Write-Section -Message 'Shared repository update assessment'
                Show-KeyValueSummaryTable -Heading 'Shared repository assessment' -Values ([ordered]@{
                    'Shared repository'  = [string]$state.Repository
                    'Shared branch'      = $branch
                    'Shared reference'   = [string]$state.Reference
                    'Upstream repository' = [string]$setup.UpstreamFullName
                    'Current upstream release' = if (-not [string]::IsNullOrWhiteSpace([string]$setup.CurrentUpstreamRelease)) { "$($setup.CurrentUpstreamRelease) ($(Get-SharedRepositoryCurrentReleaseSourceText -Source ([string]$setup.CurrentUpstreamReleaseSource)))" } else { 'Unknown' }
                    'Target version'     = [string]$setup.TargetReference
                    'Assessment'         = Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState $state -Reference $setup.TargetReference
                    'Status'             = [string]$state.UpdateStatus
                    'Actions access policy' = $accessPolicyPlan
                })
            }
            IsComplete = {
                $updateKind = [string]$script:SharedRepositoryOnlySetup.State.UpdateKind
                -not [string]::IsNullOrWhiteSpace([string]$script:SharedRepositoryOnlySetup.State.Repository) -and
                $updateKind -notin @('Unknown', 'Error')
            }
        },
        [pscustomobject]@{
            Name = 'Define shared repository update strategy'
            HelpDocRelativePath = 'docs/usage/shared-repository.md#choose-an-update-strategy'
            Summary = {
                $setup = $script:SharedRepositoryOnlySetup
                Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState $setup.State -Reference $setup.TargetReference
            }
            Action = {
                $setup = $script:SharedRepositoryOnlySetup
                $state = $setup.State
                $state.UpdateStrategy = ''
                $state.CreateBackupBeforeUpdate = $false
                $state.BackupChoiceConfirmed = $false
                & $setup.RefreshAssessment
                $updateKind = [string]$state.UpdateKind
                $targetReference = [string]$setup.TargetReference
                if ($updateKind -eq 'Error') {
                    Write-Host $state.UpdateStatus -ForegroundColor Red
                    Request-SetupWizardBack
                }
                if ($updateKind -eq 'Seed') {
                    $state.UpdateStrategy = 'Seed'
                    Write-Host "The empty shared repository will be seeded from '$targetReference' when you choose Apply." -ForegroundColor Yellow
                    return
                }
                if (-not [bool]$state.PendingUpdate) {
                    $state.UpdateStrategy = 'None'
                    Write-Host "Shared repository: $($state.UpdateStatus)" -ForegroundColor Green
                    return
                }
                $selectedRepository = [string]$state.Repository
                if ([bool]$state.NewlyCreated) {
                    $state.UpdateStrategy = if ($updateKind -eq 'Align') { 'Reset' } else { 'FastForward' }
                    return
                }
                $menuItems = switch ($updateKind) {
                    'Align' {
                        @(
                            "Reset '$selectedRepository' to '$targetReference' (force push)"
                            "Leave '$selectedRepository' unchanged"
                        )
                    }
                    'FastForward' {
                        @(
                            "Fast-forward '$selectedRepository' to '$targetReference'"
                            "Leave '$selectedRepository' unchanged"
                        )
                    }
                    default {
                        @(
                            "Rebase '$selectedRepository' onto '$targetReference'"
                            "Reset '$selectedRepository' to '$targetReference' (force push)"
                            "Leave '$selectedRepository' unchanged"
                        )
                    }
                }
                $strategies = switch ($updateKind) {
                    'Align' { @('Reset', 'LeaveUnchanged') }
                    'FastForward' { @('FastForward', 'LeaveUnchanged') }
                    default { @('Rebase', 'Reset', 'LeaveUnchanged') }
                }
                $selection = Select-FromMenu `
                    -Title "Choose how to update shared repository '$selectedRepository'" `
                    -Items $menuItems `
                    -PromptGuidanceLines @(
                        "The repository differs from upstream release '$targetReference' in $($setup.UpstreamFullName).",
                        'Rebase preserves local commits, reset force-aligns to the upstream ref, and leave keeps the current history.',
                        'The selected update runs when you choose Apply.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                    -PromptGuidanceRef $targetReference
                if ($null -eq $selection) { Request-SetupWizardBack }
                $selectedStrategy = [string]$strategies[$selection]
                $createBackup = $false
                $backupChoiceConfirmed = $false
                if ($selectedStrategy -in @('Rebase', 'Reset')) {
                    $createBackup = Confirm-GitHubSharedWorkflowBackup `
                        -RepositoryFullName $selectedRepository `
                        -DefaultBranch ([string]$state.DefaultBranch) `
                        -UpdateStrategy $selectedStrategy
                    $backupChoiceConfirmed = $true
                }
                $state.UpdateStrategy = $selectedStrategy
                $state.CreateBackupBeforeUpdate = $createBackup
                $state.BackupChoiceConfirmed = $backupChoiceConfirmed
                Write-Host "Shared repository update strategy: $(Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState $state -Reference $targetReference)." -ForegroundColor Green
            }
            IsComplete = {
                $state = $script:SharedRepositoryOnlySetup.State
                -not [string]::IsNullOrWhiteSpace([string]$state.Repository) -and
                [string]$state.UpdateKind -notin @('Unknown', 'Error') -and (
                    -not [bool]$state.PendingUpdate -or
                    -not [string]::IsNullOrWhiteSpace([string]$state.UpdateStrategy)
                )
            }
        }
    )

    $previewAction = {
        $setup = $script:SharedRepositoryOnlySetup
        $state = $setup.State
        if ([string]$state.UpdateKind -eq 'Error') {
            Write-Host $state.UpdateStatus -ForegroundColor Red
            return $false
        }
        $branch = if (-not [string]::IsNullOrWhiteSpace([string]$state.DefaultBranch)) { [string]$state.DefaultBranch } else { [string]$state.Reference }
        $targetReference = [string]$setup.TargetReference
        $strategy = if ([string]::IsNullOrWhiteSpace([string]$state.UpdateStrategy)) { 'None' } else { [string]$state.UpdateStrategy }
        $planAction = if ([bool]$state.PendingUpdate -and $strategy -notin @('None', 'LeaveUnchanged')) {
            switch ($strategy) {
                'Seed' { "Seed '$($state.Repository)' from '$targetReference'" }
                'FastForward' { "Fast-forward '$($state.Repository)' to '$targetReference'" }
                'Rebase' { "Rebase '$($state.Repository)' onto '$targetReference'" }
                'Reset' { "Reset '$($state.Repository)' to '$targetReference'" }
            }
        }
        else { 'No repository update required' }
        $accessPolicyChange = Get-GitHubSharedWorkflowAccessPolicyPlanChange -RepositoryState $state
        $accessPolicyPlan = if ([bool]$state.IsUpstreamRepository) {
            'Not changed; the upstream repository is read-only.'
        }
        elseif ($accessPolicyChange) {
            "$($accessPolicyChange.Action): $($accessPolicyChange.Details)"
        }
        else {
            'No change required.'
        }
        Write-Section -Message 'Preview shared repository update'
        Show-KeyValueSummaryTable -Heading 'Shared repository update plan' -Values ([ordered]@{
            'Shared repository'   = [string]$state.Repository
            'Shared branch'       = $branch
            'Upstream repository' = [string]$setup.UpstreamFullName
            'Current upstream release' = if (-not [string]::IsNullOrWhiteSpace([string]$setup.CurrentUpstreamRelease)) { "$($setup.CurrentUpstreamRelease) ($(Get-SharedRepositoryCurrentReleaseSourceText -Source ([string]$setup.CurrentUpstreamReleaseSource)))" } else { 'Unknown' }
            'Target version'      = $targetReference
            'Assessment'          = Get-GitHubSharedWorkflowRepositoryUpdateSummary -RepositoryState $state -Reference $targetReference
            'Strategy'            = $strategy
            'Backup branch'       = if ([bool]$state.CreateBackupBeforeUpdate) { 'Create before rewriting history' } else { 'None' }
            'Actions access policy' = $accessPolicyPlan
            'Planned change'      = $planAction
        })
        return $true
    }

    $applyAction = {
        $setup = $script:SharedRepositoryOnlySetup
        $state = $setup.State
        $targetReference = [string]$setup.TargetReference
        $strategy = if ([string]::IsNullOrWhiteSpace([string]$state.UpdateStrategy)) { 'None' } else { [string]$state.UpdateStrategy }
        $shouldUpdate = [bool]$state.PendingUpdate -and -not [bool]$state.IsUpstreamRepository -and $strategy -notin @('None', 'LeaveUnchanged')
        if ($shouldUpdate -and $strategy -in @('Rebase', 'Reset') -and -not [bool]$state.BackupChoiceConfirmed) {
            throw "A backup decision must be confirmed before rewriting shared repository '$($state.Repository)' with strategy '$strategy'. Reopen setup and choose the update strategy again."
        }
        if ($shouldUpdate) {
            Write-Section -Message "Updating shared repository '$($state.Repository)'"
            [void](Update-GitHubSharedWorkflowRepositoryState `
                -RepositoryState $state `
                -UpstreamFullName $setup.UpstreamFullName `
                -DefaultOwner $setup.DefaultOwner `
                -UpstreamGitSource $setup.UpstreamGitSource `
                -Reference $targetReference `
                -UpdateStrategy $strategy `
                -CreateBackup ([bool]$state.CreateBackupBeforeUpdate) `
                -UpstreamAccessToken $setup.UpstreamAccessToken)
            $state.UpdateStrategy = $strategy
        }
        return [pscustomobject]@{
            Repository          = [string]$state.Repository
            Branch              = if (-not [string]::IsNullOrWhiteSpace([string]$state.DefaultBranch)) { [string]$state.DefaultBranch } else { [string]$state.Reference }
            Reference           = [string]$state.Reference
            UpstreamRepository  = [string]$setup.UpstreamFullName
            TargetVersion       = $targetReference
            CurrentUpstreamRelease = [string]$setup.CurrentUpstreamRelease
            UpdateKind          = [string]$state.UpdateKind
            UpdateStatus        = [string]$state.UpdateStatus
            Strategy            = $strategy
            Changed             = [bool]$state.Changed
            BackupBranchCreated = [bool]$state.BackupBranchCreatedDuringSetup
            BackupBranchName    = [string]$state.BackupBranchName
        }
    }

    try {
        $result = Invoke-SetupWizard `
            -Title 'GitHub shared repository setup' `
            -Steps $setupSteps `
            -PreviewAction $previewAction `
            -PreviewActionName 'Preview shared repository update' `
            -RequirePreview `
            -ApplyAction $applyAction `
            -ApplyActionName 'Apply shared repository update' `
            -HelpDocRelativePath 'docs/usage/shared-repository.md#update-a-shared-repository-only' `
            -HelpRef $Reference `
            -RequireSequentialSteps
    }
    catch {
        if (
            $_.Exception.Message -in @('Setup cancelled before changes were applied.', 'Setup exited without applying changes.') -or
            (Test-IsSetupWizardBackException -Exception $_.Exception)
        ) {
            Write-Host 'Shared repository setup exited before applying changes.' -ForegroundColor Yellow
            if ($WebMode) {
                Show-SetupWebStopScreen -Title 'Shared repository setup stopped' -Message 'Setup exited before applying changes. Any changes completed during setup are not rolled back.'
            }
            return $null
        }
        throw
    }
    if ($null -eq $result) { return $null }

    $state = $script:SharedRepositoryOnlySetup.State
    $completionRepository = if (-not [string]::IsNullOrWhiteSpace([string]$state.Repository)) { [string]$state.Repository } else { $UpstreamFullName }
    $completionReference = if (-not [string]::IsNullOrWhiteSpace([string]$state.Reference)) { [string]$state.Reference } else { $Reference }
    Set-Alm4DataverseDocumentationSource -Repository $completionRepository -Ref $completionReference
    $updatedText = if ([bool]$result.Changed) { "Updated with '$($result.Strategy)'" } elseif ([string]$result.Strategy -eq 'LeaveUnchanged') { 'Left unchanged by request' } else { 'No update required' }
    $backupText = if ([bool]$result.BackupBranchCreated -and -not [string]::IsNullOrWhiteSpace([string]$result.BackupBranchName)) { [string]$result.BackupBranchName } else { 'None' }
    Show-SetupCompletionScreen `
        -Heading 'Shared repository setup completed successfully!' `
        -AccessLabel 'Open the shared repository' `
        -AccessUrl "https://github.com/$completionRepository" `
        -SummaryValues ([ordered]@{
            'Shared repository'      = $completionRepository
            'Shared branch'          = [string]$result.Branch
            'Shared reference'       = [string]$result.Reference
            'Upstream repository'    = [string]$result.UpstreamRepository
            'Current upstream release' = if (-not [string]::IsNullOrWhiteSpace([string]$result.CurrentUpstreamRelease)) { [string]$result.CurrentUpstreamRelease } else { 'Unknown' }
            'Target version'         = [string]$result.TargetVersion
            'Assessment'             = [string]$result.UpdateStatus
            'Update strategy'        = [string]$result.Strategy
            'Shared repository state' = $updatedText
            'Backup branch'          = $backupText
        }) `
        -NextStepGuidance @(Get-SetupSharedRepositoryConsumerGuidance) `
        -NextStepLinks @(
            @{ Label = 'Update the applications that use this copy'; Detail = 'An application on a fixed version does not change until you update it.'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/updating.md#update-an-application') },
            @{ Label = 'Read about shared repository update strategies'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy') }
        )
    return $result
}

function Invoke-GitHubSharedRepositoryCreateOnlySetup {
    <#
    .SYNOPSIS
        Runs guided setup that creates one GitHub shared repository copy without an application repository.
    .DESCRIPTION
        Authenticates with GitHub, collects the owner, repository name and creation mode,
        previews the planned repository creation, and creates and seeds the repository
        only after Apply is confirmed. Public forks and private repositories are aligned
        to Reference and have their Actions access policy configured. The completion
        screen explains how consuming repositories adopt the new shared repository.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$UpstreamFullName,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter()][string]$DefaultOwner = 'ALM4Dataverse',
        [Parameter()][string]$PreferredRepositoryFullName = '',
        [Parameter()][string]$PreferredUpstreamRepository = '',
        [Parameter()][string]$PreferredUpstreamRef = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][switch]$WebMode
    )

    $upstreamOwner = 'ALM4Dataverse'
    $upstreamName = 'ALM4Dataverse'
    $upstreamParts = $UpstreamFullName.Split('/', 2)
    if ($upstreamParts.Count -eq 2) {
        $upstreamOwner = $upstreamParts[0]
        $upstreamName = $upstreamParts[1]
    }
    $preferredOwner = $upstreamOwner
    $preferredName = $upstreamName
    $hasPreferredRepository = -not [string]::IsNullOrWhiteSpace($PreferredRepositoryFullName)
    if ($hasPreferredRepository) {
        $preferredParts = $PreferredRepositoryFullName.Split('/', 2)
        if ($preferredParts.Count -eq 2) {
            $preferredOwner = $preferredParts[0]
            $preferredName = $preferredParts[1]
        }
    }
    $initialOwner = if ($hasPreferredRepository) { $preferredOwner } elseif (-not [string]::IsNullOrWhiteSpace($DefaultOwner)) { $DefaultOwner } else { $upstreamOwner }

    $script:GitHubSharedRepositoryCreateSetup = @{
        UpstreamFullName            = $UpstreamFullName
        UpstreamGitSource           = $UpstreamGitSource
        DefaultUpstreamFullName     = $UpstreamFullName
        DefaultUpstreamGitSource    = $UpstreamGitSource
        UpstreamAccessToken         = ''
        TargetReference             = $Reference
        CurrentUpstreamRelease      = ''
        CurrentUpstreamReleaseSource = ''
        Reference                   = $Reference
        DefaultOwner                = $DefaultOwner
        PreferredRepositoryFullName = $PreferredRepositoryFullName
        PreferredUpstreamRepository = $PreferredUpstreamRepository
        PreferredUpstreamRef        = $PreferredUpstreamRef
        HasPreferredRepository      = $hasPreferredRepository
        TenantId                    = $TenantId
        WebMode                     = [bool]$WebMode
        Authenticated               = $false
        CurrentUser                 = ''
        OwnerEdited                 = $false
        State                       = [ordered]@{
            Owner               = $initialOwner
            RepositoryName      = $preferredName
            CreationMode        = ''
            Repository          = ''
            Reference           = $Reference
            DefaultBranch       = 'main'
            Created             = $false
            Changed             = $false
            UpdateStatus        = ''
            AccessPolicyStatus  = ''
        }
    }

    $script:GitHubSharedRepositoryCreateSetup.RefreshState = {
        $setup = $script:GitHubSharedRepositoryCreateSetup
        $state = $setup.State
        if ([string]::IsNullOrWhiteSpace([string]$state.Owner) -or [string]::IsNullOrWhiteSpace([string]$state.RepositoryName)) {
            $state.Repository = ''
            return
        }
        $state.Repository = "$($state.Owner)/$($state.RepositoryName)"
    }

    $setupSteps = @(
        [pscustomobject]@{
            Name = 'Authenticate with GitHub'
            HelpDocRelativePath = 'docs/setup/automated-setup.md#before-you-start'
            LockAfterCompletion = $true
            Summary = {
                if ($script:GitHubSharedRepositoryCreateSetup.Authenticated) { 'Signed in to GitHub' } else { 'Not signed in' }
            }
            Action = {
                $setup = $script:GitHubSharedRepositoryCreateSetup
                $authentication = Initialize-GitHubSetupAuthentication -TenantId $setup.TenantId -GitHubOnly
                if ($authentication) {
                    $setup.TenantId = [string]$authentication.TenantId
                    $setup.CurrentUser = [string]$authentication.GitHubUser
                }
                if (-not $setup.HasPreferredRepository -and -not $setup.OwnerEdited -and $authentication -and $authentication.GitHubUser) {
                    $setup.State.Owner = [string]$authentication.GitHubUser
                    & $setup.RefreshState
                }
                $setup.Authenticated = $true
                if ($setup.WebMode) { Publish-SetupWebIdentity -Reference $setup.Reference -Repository $setup.UpstreamFullName }
            }
            IsComplete = { [bool]$script:GitHubSharedRepositoryCreateSetup.Authenticated }
        },
        [pscustomobject]@{
            Name = 'Configure new shared repository'
            HelpDocRelativePath = 'docs/usage/shared-repository.md#create-a-shared-repository-only'
            Summary = {
                $state = $script:GitHubSharedRepositoryCreateSetup.State
                if ([string]::IsNullOrWhiteSpace([string]$state.Repository) -or [string]::IsNullOrWhiteSpace([string]$state.CreationMode)) { 'Not configured' }
                elseif ([string]$state.CreationMode -eq 'Fork') { "$($state.Repository) (public fork)" }
                else { "$($state.Repository) (private)" }
            }
            Action = {
                $setup = $script:GitHubSharedRepositoryCreateSetup
                $state = $setup.State
                $state.Owner = ([string](Read-TextWithDefault -Prompt 'Shared workflow repository owner (user or organization)' -DefaultValue ([string]$state.Owner))).Trim()
                if ([string]::IsNullOrWhiteSpace([string]$state.Owner)) {
                    throw 'Shared workflow repository owner cannot be empty.'
                }
                $setup.OwnerEdited = $true
                while ($true) {
                    $state.RepositoryName = ([string](Read-TextWithDefault -Prompt 'Shared workflow repository name' -DefaultValue ([string]$state.RepositoryName))).Trim()
                    if ($state.RepositoryName -match '^[A-Za-z0-9._-]+$') { break }
                    Write-Warning 'Repository name contains invalid characters. Use letters, numbers, dot (.), underscore (_), or hyphen (-).'
                }
                & $setup.RefreshState
                $creationModeSelection = Select-FromMenu `
                    -Title "How should '$($state.Repository)' be created?" `
                    -Items @('Public (fork)', 'Private') `
                    -PromptGuidanceLines @(
                        'Choose whether the shared workflow repository should be a public fork of upstream or a private repository.',
                        'The repository is created during Apply, after Preview and confirmation.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository-only' `
                    -PromptGuidanceRef $setup.Reference
                if ($null -eq $creationModeSelection) { Request-SetupWizardBack }
                $state.CreationMode = if ($creationModeSelection -eq 0) { 'Fork' } else { 'Private' }

                $localRepositoryRoot = if ($script:SetupRepositoryRoot) { [string]$script:SetupRepositoryRoot } else { '' }
                $localMetadata = Read-SharedRepositoryTrackingMetadataFile -RepositoryRoot $localRepositoryRoot
                $detectedUpstream = ''
                foreach ($candidate in @(
                        [string]$env:UPSTREAM_REPOSITORY,
                        [string](Get-OptionalObjectPropertyValue -InputObject $localMetadata -PropertyName 'UpstreamRepository')
                    )) {
                    if (-not [string]::IsNullOrWhiteSpace($candidate)) { $detectedUpstream = $candidate; break }
                }
                $selectedUpstream = Resolve-SharedRepositoryUpstreamTarget `
                    -DetectedRepository $detectedUpstream `
                    -PreferredRepository $setup.PreferredUpstreamRepository `
                    -FallbackRepository $setup.DefaultUpstreamFullName `
                    -PreferredRef $setup.PreferredUpstreamRef `
                    -FallbackCurrentTag $setup.Reference `
                    -AllowLoginToken `
                    -IncludeAllReleases `
                    -SelectionTitle "Select the upstream release to seed '$($state.Repository)' from" `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository-only' `
                    -PromptGuidanceRef $setup.Reference
                $setup.UpstreamFullName = [string]$selectedUpstream.UpstreamRepository
                $setup.UpstreamGitSource = [string]$selectedUpstream.UpstreamGitSource
                $setup.UpstreamAccessToken = [string]$selectedUpstream.UpstreamAccessToken
                $setup.TargetReference = [string]$selectedUpstream.TargetReference
                $setup.CurrentUpstreamRelease = [string]$selectedUpstream.CurrentRelease
                $setup.CurrentUpstreamReleaseSource = [string]$selectedUpstream.CurrentReleaseSource
                $state.Reference = $setup.TargetReference
                $state.UpdateStatus = if ($state.CreationMode -eq 'Fork') { "Fork and align to '$($setup.TargetReference)'." } else { "Create and seed from '$($setup.TargetReference)'." }
                Set-Alm4DataverseDocumentationSource -Repository ([string]$state.Repository) -Ref ([string]$state.Reference)
                if ($setup.WebMode) { Publish-SetupWebIdentity -Reference $setup.TargetReference -Repository ([string]$state.Repository) }
            }
            IsComplete = {
                $state = $script:GitHubSharedRepositoryCreateSetup.State
                -not [string]::IsNullOrWhiteSpace([string]$state.Repository) -and
                -not [string]::IsNullOrWhiteSpace([string]$state.CreationMode)
            }
        }
    )

    $previewAction = {
        $setup = $script:GitHubSharedRepositoryCreateSetup
        $state = $setup.State
        $modeText = if ([string]$state.CreationMode -eq 'Fork') { 'Public fork' } else { 'Private repository' }
        $targetReference = [string]$setup.TargetReference
        $plannedChange = if ([string]$state.CreationMode -eq 'Fork') {
            "Create public fork from '$($setup.UpstreamFullName)' and align '$($state.DefaultBranch)' to '$targetReference'."
        }
        else {
            "Create private repository and seed '$($state.DefaultBranch)' from '$targetReference'."
        }
        Write-Section -Message 'Preview shared repository creation'
        Show-KeyValueSummaryTable -Heading 'Shared repository creation plan' -Values ([ordered]@{
            'Shared repository'  = [string]$state.Repository
            'Repository type'    = $modeText
            'Shared branch'      = [string]$state.DefaultBranch
            'Shared reference'   = [string]$state.Reference
            'Upstream repository' = [string]$setup.UpstreamFullName
            'Target version'     = $targetReference
            'Planned change'     = $plannedChange
        })
        return $true
    }

    $applyAction = {
        $setup = $script:GitHubSharedRepositoryCreateSetup
        $state = $setup.State
        Write-Section -Message "Creating shared repository '$($state.Repository)'"
        $null = New-GitHubSharedWorkflowRepository `
            -UpstreamFullName $setup.UpstreamFullName `
            -RepositoryFullName ([string]$state.Repository) `
            -CreationMode ([string]$state.CreationMode) `
            -CurrentUser ([string]$setup.CurrentUser) `
            -FailIfExists
        $repositoryDetails = Wait-GitHubRepositoryReady -Owner ([string]$state.Owner) -Repo ([string]$state.RepositoryName)
        $defaultBranch = [string](Get-OptionalObjectPropertyValue `
                -InputObject (Get-OptionalObjectPropertyValue -InputObject $repositoryDetails -PropertyName 'defaultBranchRef') `
                -PropertyName 'name')
        if ([string]::IsNullOrWhiteSpace($defaultBranch)) { $defaultBranch = 'main' }
        $state.DefaultBranch = $defaultBranch

        $workParent = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-ShareCreate-" + [guid]::NewGuid().ToString('n'))
        $workRoot = Join-Path $workParent 'repo'
        New-DirectoryIfMissing -Path $workParent
        try {
            $syncParameters = @{
                RepositoryFullName = [string]$state.Repository
                DefaultBranch      = $defaultBranch
                WorkRoot           = $workRoot
                UpstreamFullName   = $setup.UpstreamFullName
                UpstreamGitSource  = $setup.UpstreamGitSource
                Reference          = $setup.TargetReference
                UpstreamAccessToken = $setup.UpstreamAccessToken
            }
            if ([string]$state.CreationMode -eq 'Fork') {
                $syncParameters.UpdateStrategy = 'Reset'
                $syncParameters.AlignNewRepository = $true
            }
            else {
                $syncParameters.UpdateStrategy = 'Seed'
            }
            $syncResult = Invoke-GitHubSharedWorkflowRepositorySync @syncParameters
        }
        finally {
            if (Test-Path -LiteralPath $workParent) {
                try { Remove-Item -LiteralPath $workParent -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the shared repository create clone; continuing cleanup.' }
            }
        }
        $accessPolicy = Initialize-GitHubSharedWorkflowAccessPolicy -Owner ([string]$state.Owner) -Repo ([string]$state.RepositoryName)
        $policyChanged = [bool](Get-OptionalObjectPropertyValue -InputObject $accessPolicy -PropertyName 'Changed')
        $policyVerified = [bool](Get-OptionalObjectPropertyValue -InputObject $accessPolicy -PropertyName 'Verified')
        $policyAccessLevel = [string](Get-OptionalObjectPropertyValue -InputObject $accessPolicy -PropertyName 'AccessLevel')
        $state.AccessPolicyStatus = if ($policyChanged) {
            "Updated to '$policyAccessLevel'"
        }
        elseif ($policyVerified -and -not [string]::IsNullOrWhiteSpace($policyAccessLevel)) {
            "Verified '$policyAccessLevel'"
        }
        elseif ($policyVerified) {
            'Verified'
        }
        else {
            'Not verified'
        }
        $state.Created = $true
        $state.Changed = [bool]$syncResult.Changed
        $state.UpdateStatus = if ([string]$state.CreationMode -eq 'Fork') {
            "Created public fork and aligned to '$($setup.TargetReference)'."
        }
        else {
            "Created private repository and seeded from '$($setup.TargetReference)'."
        }
        return [pscustomobject]@{
            Repository          = [string]$state.Repository
            CreationMode        = [string]$state.CreationMode
            Branch              = [string]$state.DefaultBranch
            Reference           = [string]$state.Reference
            UpstreamRepository  = [string]$setup.UpstreamFullName
            TargetVersion       = [string]$setup.TargetReference
            UpdateStatus        = [string]$state.UpdateStatus
            AccessPolicyStatus  = [string]$state.AccessPolicyStatus
            Changed             = [bool]$state.Changed
            Created             = [bool]$state.Created
        }
    }

    try {
        $result = Invoke-SetupWizard `
            -Title 'GitHub shared repository creation' `
            -Steps $setupSteps `
            -PreviewAction $previewAction `
            -PreviewActionName 'Preview shared repository creation' `
            -RequirePreview `
            -ApplyAction $applyAction `
            -ApplyActionName 'Create shared repository' `
            -HelpDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository-only' `
            -HelpRef $Reference `
            -RequireSequentialSteps
    }
    catch {
        if (
            $_.Exception.Message -in @('Setup cancelled before changes were applied.', 'Setup exited without applying changes.') -or
            (Test-IsSetupWizardBackException -Exception $_.Exception)
        ) {
            Write-Host 'Shared repository setup exited before applying changes.' -ForegroundColor Yellow
            if ($WebMode) {
                Show-SetupWebStopScreen -Title 'Shared repository setup stopped' -Message 'Setup exited before applying changes. Any changes completed during setup are not rolled back.'
            }
            return $null
        }
        throw
    }
    if ($null -eq $result) { return $null }

    $state = $script:GitHubSharedRepositoryCreateSetup.State
    Set-Alm4DataverseDocumentationSource -Repository ([string]$state.Repository) -Ref ([string]$state.Reference)
    $modeText = if ([string]$state.CreationMode -eq 'Fork') { 'Public fork' } else { 'Private repository' }
    Show-SetupCompletionScreen `
        -Heading 'Shared repository created successfully!' `
        -AccessLabel 'Open the shared repository' `
        -AccessUrl "https://github.com/$($state.Repository)" `
        -SummaryValues ([ordered]@{
            'Shared repository'       = [string]$state.Repository
            'Repository type'         = $modeText
            'Shared branch'           = [string]$state.DefaultBranch
            'Shared reference'        = [string]$state.Reference
            'Upstream repository'     = [string]$result.UpstreamRepository
            'Target version'          = [string]$result.TargetVersion
            'Shared repository state' = [string]$result.UpdateStatus
            'Actions access policy'   = [string]$result.AccessPolicyStatus
        }) `
        -NextStepGuidance @(Get-SetupSharedRepositoryCreatedGuidance) `
        -NextStepLinks @(
            @{ Label = 'Update the applications that use this copy'; Detail = 'An application on a fixed version does not change until you update it.'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/updating.md#update-an-application') },
            @{ Label = 'Keep this copy up to date'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/shared-repository.md#keep-a-shared-copy-up-to-date') }
        )
    return $result
}

function Get-GitHubSharedRuntimeDependencyDefaults {
    <#
    .SYNOPSIS
        Reads shared runtime defaults from the selected GitHub shared repository and reference.
    .DESCRIPTION
        An empty repository uses TemplateRoot, the local copy of the release that Apply
        will seed it from.
    .PARAMETER RepositoryState
        Selected shared repository state. Repository is empty until the user selects one.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete shared defaults set as one value.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TemplateRoot', Justification = 'Used by the nested content reader.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter(Mandatory)][string]$TemplateRoot
    )

    $repository = [string]$RepositoryState['Repository']
    $reference = [string]$RepositoryState['Reference']
    if (
        [string]::IsNullOrWhiteSpace($repository) -or
        [string]::IsNullOrWhiteSpace($reference) -or
        -not [string]::IsNullOrWhiteSpace([string]$RepositoryState['ValidationError'])
    ) {
        return Get-SetupSharedRuntimeDependencyDefaults
    }

    $updateKind = [string]$RepositoryState['UpdateKind']
    $cacheKey = @('github', $repository, $reference, $updateKind, $RepositoryState['PendingUpdate']) -join '|'
    return Get-SetupSharedRuntimeDependencyDefaults -Source "'$repository' at '$reference'" -CacheKey $cacheKey -ReadContent {
        if ($updateKind -eq 'Seed') {
            return Get-SetupTemplateSourceDefaultsContent -TemplateRoot $TemplateRoot
        }
        $file = Invoke-GhApi -Endpoint "repos/$repository/contents/alm-config-defaults.psd1?ref=$([uri]::EscapeDataString($reference))"
        return [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String(([string]$file.content -replace '\s', '')))
    }
}
