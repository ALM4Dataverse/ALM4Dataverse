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
        [Parameter()][switch]$ContinueOnCheckError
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
                -PromptForBackup:$PromptForBackup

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
