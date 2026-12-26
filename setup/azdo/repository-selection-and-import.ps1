function Test-AzDoGitRepositoryCommit {
    # False means no commit was observed, including lookup errors; it is not proof of emptiness.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$RepositoryId
    )

    # Use VSTeam command to get commits - if repo is empty, no commits are returned
    try {
        $commits = @(Get-VSTeamGitCommit -ProjectName $Project -RepositoryId $RepositoryId -Top 1 -ErrorAction SilentlyContinue)
        return ($commits.Count -gt 0)
    }
    catch {
        # If we can't get commits, assume empty repo
        return $false
    }
}

function Start-AzDoGitRepositoryImport {
    <#
    .SYNOPSIS
    Starts an Azure DevOps server-side Git import and returns its request response.
    .NOTES
    Uses the current VSTeam context. Completion is separate: pass the response to
    Wait-AzDoGitRepositoryImport. A declined ShouldProcess returns no response.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][string]$SourceGitUrl
    )

    # Use Invoke-VSTeamRequest since VSTeam doesn't support repository import directly
    if (-not $PSCmdlet.ShouldProcess($RepositoryId, 'Start repository import')) { return }

    $resource = "git/repositories/$RepositoryId/importRequests"
    $body = @{
        parameters = @{
            gitSource = @{
                url = $SourceGitUrl
            }
        }
    }
    return Invoke-VSTeamRequest -Method POST -Resource $resource -Body ($body | ConvertTo-Json -Depth 10) -ContentType 'application/json' -Version '7.1-preview.1'
}

function Wait-AzDoGitRepositoryImport {
    <#
    .SYNOPSIS
    Polls an import response's request ID until success, failure or the timeout in seconds.
    .OUTPUTS
    System.Object. The successful status response.
    .NOTES
    Accepts alternate request-ID and status field names. Polls every five seconds;
    missing IDs, terminal failure states and elapsed deadlines throw.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][object]$ImportResponse,
        [Parameter()][int]$TimeoutSeconds = 600
    )

    $importId = $null
    foreach ($prop in @('importRequestId', 'id', 'ImportRequestId')) {
        if ($null -ne $ImportResponse.PSObject.Properties[$prop]) {
            $importId = $ImportResponse.$prop
            if ($importId) { break }
        }
    }

    if (-not $importId) {
        throw "Unable to determine import request ID from response."
    }

    # Use Invoke-VSTeamRequest since VSTeam doesn't support repository import status directly
    $resource = "git/repositories/$RepositoryId/importRequests/$importId"
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)

    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 5

        $status = Invoke-VSTeamRequest -Method GET -Resource $resource -Version '7.1-preview.1'

        if (-not $status) { continue }

        $state = $null
        foreach ($prop in @('status', 'state')) {
            if ($null -ne $status.PSObject.Properties[$prop]) {
                $state = $status.$prop
                if ($state) { break }
            }
        }

        if ($state) {
            Write-Host "Import status: $state" -ForegroundColor DarkGray
        }

        if ($state -in @('completed', 'succeeded', 'success')) {
            return $status
        }
        if ($state -in @('failed', 'rejected', 'canceled', 'cancelled')) {
            $details = $status | ConvertTo-Json -Depth 20
            throw "Repository import did not succeed. Status: $state. Details: $details"
        }
    }

    throw "Timed out waiting for repository import to complete after $TimeoutSeconds seconds."
}

function Get-AzDoSharedRepositorySyncState {
    <#
    .SYNOPSIS
    Clones into WorkRoot and compares HEAD with an upstream ref without changing the remote.
    .OUTPUTS
    System.Management.Automation.PSCustomObject. UpstreamRef, LocalHash, UpstreamHash,
    CanFastForward and IsAhead; both flags are false for equal or divergent histories.
    .NOTES
    WorkRoot must be suitable for git clone. Branch refs resolve to upstream tracking
    refs, and tags or commit SHAs resolve to the commit they name, including annotated
    tags whose advertised object is the tag itself. The caller owns clone cleanup;
    preference state is restored.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRemoteUrl,
        [Parameter(Mandatory)][string]$WorkRoot,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = ''
    )

    # Git can write progress to stderr on success. Use exit codes for native failures
    # and restore the caller's terminating-error policy after the comparison.
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $upstreamAuthArguments = @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource $UpstreamGitSource -AccessToken $UpstreamAccessToken)

        & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" clone $RepositoryRemoteUrl $WorkRoot | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "Git clone failed with exit code $LASTEXITCODE"
        }

        & git -C $WorkRoot remote add upstream $UpstreamGitSource | Out-Null
        & git @upstreamAuthArguments -C $WorkRoot fetch upstream | Out-Null

        & git @upstreamAuthArguments -C $WorkRoot ls-remote --exit-code upstream $Reference | Out-Null
        $lsRemoteExitCode = $LASTEXITCODE
        if ($lsRemoteExitCode -notin @(0, 2)) {
            throw "Git ls-remote failed with exit code $lsRemoteExitCode"
        }

        $targetRef = $Reference
        if ($lsRemoteExitCode -eq 0) {
            $lsRemoteOutput = (& git @upstreamAuthArguments -C $WorkRoot ls-remote upstream $Reference | Select-Object -First 1)
            if ($lsRemoteOutput -match '^([a-f0-9]+)\s+(.+)$') {
                $commitSha = $Matches[1]
                $fullRef = $Matches[2]
                if ($fullRef -match '^refs/heads/(.+)$') {
                    $targetRef = "upstream/$($Matches[1])"
                }
                elseif ($fullRef -match '^refs/tags/') {
                    $targetRef = $commitSha
                }
                else {
                    $targetRef = $Reference
                }
            }
        }

        $localHash = (& git -C $WorkRoot rev-parse HEAD).Trim()
        # Peel the resolved ref so an annotated tag object and a branch tip compare as
        # commits. A commit SHA is not advertised by ls-remote; the fetch above already
        # brought it, so the same local lookup resolves it.
        $upstreamHash = (& git -C $WorkRoot rev-parse --verify --quiet "$targetRef^{commit}" 2>$null | Select-Object -First 1)
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($upstreamHash)) {
            throw "Could not resolve reference '$Reference' from upstream repository."
        }
        $upstreamHash = ([string]$upstreamHash).Trim()

        $canFastForward = $false
        $isAhead = $false
        if ($localHash -ne $upstreamHash) {
            & git -C $WorkRoot merge-base --is-ancestor HEAD $targetRef
            $canFastForward = ($LASTEXITCODE -eq 0)

            if (-not $canFastForward) {
                & git -C $WorkRoot merge-base --is-ancestor $targetRef HEAD
                $isAhead = ($LASTEXITCODE -eq 0)
            }
        }

        return [pscustomobject]@{
            UpstreamRef    = $targetRef
            LocalHash      = $localHash
            UpstreamHash   = $upstreamHash
            CanFastForward = $canFastForward
            IsAhead        = $isAhead
        }
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

function Initialize-AzDoSharedRepositoryFromUpstream {
    <#
    .SYNOPSIS
    Seeds an empty Azure DevOps shared repository from the configured upstream ref.
    .DESCRIPTION
    Initializes a temporary repository, resolves Reference from UpstreamGitSource,
    pushes the upstream history to the selected repository, and returns after cleanup.
    The caller has already established that the target repository has no commits.
    .PARAMETER RepositoryName
    Display name used in messages and errors.
    .PARAMETER RepositoryRemoteUrl
    Authenticated remote URL of the empty shared repository.
    .PARAMETER UpstreamGitSource
    Git source containing the ALM4Dataverse template ref.
    .PARAMETER Reference
    Branch, tag or commit to seed into the shared repository.
    .PARAMETER AccessToken
    Bearer token used to push to RepositoryRemoteUrl.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepositoryRemoteUrl', Justification = 'Used by the nested repository push callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UpstreamGitSource', Justification = 'Used by the nested repository seed callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Reference', Justification = 'Used by the nested repository seed callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Used by the nested repository push callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UpstreamAccessToken', Justification = 'Used by the nested upstream fetch callback.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$RepositoryRemoteUrl,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = ''
    )

    Invoke-WithErrorHandling -OperationName "Initializing Shared Repository" -ScriptBlock {
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            Write-Host "Repository '$RepositoryName' has no commits. Seeding it from the upstream repo..." -ForegroundColor Yellow

            $upstreamSource = $UpstreamGitSource
            $selectedSourceCommit = $null
            if ([System.IO.Directory]::Exists($UpstreamGitSource)) {
                $isShallowSource = [string](& git -C $UpstreamGitSource rev-parse --is-shallow-repository 2>$null)
                $sourceGitExitCode = $LASTEXITCODE
                if ($sourceGitExitCode -eq 0 -and $isShallowSource.Trim() -eq 'true') {
                    $selectedSourceCommit = [string](& git -C $UpstreamGitSource rev-parse --verify ($Reference + '^{commit}') 2>$null)
                    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($selectedSourceCommit)) {
                        throw "Selected reference '$Reference' cannot be resolved in the shallow upstream source for '$RepositoryName'."
                    }
                    $selectedSourceCommit = $selectedSourceCommit.Trim()

                    $upstreamSource = [string](& git -C $UpstreamGitSource remote get-url origin 2>$null)
                    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($upstreamSource)) {
                        throw "The shallow upstream source for '$RepositoryName' has no origin remote; complete history is required to seed it."
                    }
                    $upstreamSource = $upstreamSource.Trim()
                }
            }

            $workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-Init-" + [guid]::NewGuid().ToString('n'))
            New-Item -ItemType Directory -Path $workRoot -Force | Out-Null
            $upstreamAuthArguments = @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource $upstreamSource -AccessToken $UpstreamAccessToken)

            try {
                Push-Location $workRoot

                & git init --initial-branch=main | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Git init failed with exit code $LASTEXITCODE" }

                & git remote add origin $upstreamSource | Out-Null
                & git @upstreamAuthArguments fetch origin | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Git fetch failed with exit code $LASTEXITCODE" }

                & git @upstreamAuthArguments ls-remote --exit-code origin $Reference | Out-Null
                $lsRemoteExitCode = $LASTEXITCODE
                if ($lsRemoteExitCode -notin @(0, 2)) {
                    throw "Git ls-remote failed with exit code $lsRemoteExitCode"
                }

                # A commit SHA is not advertised by ls-remote, and the fetch above already
                # brought it, so the reference itself is checked out when nothing matched.
                $targetRef = $Reference
                $pushRefspecs = @('main')
                if ($lsRemoteExitCode -eq 0) {
                    $lsRemoteOutput = (& git @upstreamAuthArguments ls-remote origin $Reference | Select-Object -First 1)
                    if ($lsRemoteOutput -match '^([a-f0-9]+)\s+(.+)$') {
                        $commitSha = $Matches[1]
                        $fullRef = $Matches[2]
                        if ($fullRef -match '^refs/heads/(.+)$') {
                            $targetRef = "origin/$($Matches[1])"
                        }
                        elseif ($fullRef -match '^refs/tags/') {
                            $targetRef = $commitSha
                            # Applications can pin this release, so the shared repository needs its tag.
                            $pushRefspecs += "${commitSha}:$fullRef"
                        }
                    }
                }
                else {
                    $fetchedReferenceCommit = (& git rev-parse --verify --quiet "$targetRef^{commit}" 2>$null | Select-Object -First 1)
                    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($fetchedReferenceCommit)) {
                        throw "Could not resolve reference '$Reference' from upstream repository."
                    }
                }

                if ($null -ne $selectedSourceCommit) {
                    $fetchedSourceCommit = [string](& git rev-parse --verify ($targetRef + '^{commit}') 2>$null)
                    if ($LASTEXITCODE -ne 0 -or $fetchedSourceCommit.Trim() -ne $selectedSourceCommit) {
                        throw "The origin reference '$Reference' does not match the selected local commit; cannot seed '$RepositoryName' from incomplete or outdated history."
                    }
                }

                & git checkout -B main $targetRef | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Git checkout failed with exit code $LASTEXITCODE" }

                & git remote set-url origin $RepositoryRemoteUrl | Out-Null
                & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" push -u origin @pushRefspecs
                if ($LASTEXITCODE -ne 0) { throw "Git push failed with exit code $LASTEXITCODE" }

                Write-Host "Shared repository initialized successfully."
            }
            finally {
                if ((Get-Location).Path -eq $workRoot) { Pop-Location }
                try { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the temporary repository; continuing cleanup.' }
            }
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
    } -StatusMessage "Initializing shared repository '$RepositoryName'..." -CaptureOutputInPanel
}

function Get-AzDoSharedRepositoryUpdateState {
    <#
    .SYNOPSIS
    Checks the shared repository against the configured upstream ref without changing history.
    .DESCRIPTION
    An empty repository is reported as needing a seed. Otherwise the shared repository is
    cloned into a temporary work tree and compared with Reference to report up-to-date,
    fast-forward, ahead or diverged state. The temporary clone is removed before returning.
    ContinueOnError records a failed comparison as UpdateKind Error instead of throwing.
    .PARAMETER ProjectName
    Project containing the shared repository.
    .PARAMETER RepositoryId
    Identifier used to detect an empty repository.
    .PARAMETER RepositoryName
    Display name used in status text.
    .PARAMETER RepositoryRemoteUrl
    Authenticated remote URL of the shared repository.
    .PARAMETER UpstreamGitSource
    Git source containing the ALM4Dataverse template ref.
    .PARAMETER Reference
    Branch, tag or commit to compare with.
    .PARAMETER AccessToken
    Bearer token used to clone the shared repository.
    .PARAMETER ContinueOnError
    Returns an Error result instead of throwing when the comparison fails.
    .OUTPUTS
    System.Management.Automation.PSCustomObject. UpdateKind, UpdateStatus, PendingUpdate,
    CanFastForward, IsAhead, MatchesCanonicalUpstreamDefault and Changed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepositoryRemoteUrl', Justification = 'Used by the nested repository check callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UpstreamGitSource', Justification = 'Used by the nested repository check callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Used by the nested repository check callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UpstreamAccessToken', Justification = 'Used by the nested upstream comparison callback.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$RepositoryRemoteUrl,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][switch]$ContinueOnError,
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = ''
    )

    try {
        $hasCommits = Test-AzDoGitRepositoryCommit -Project $ProjectName -RepositoryId $RepositoryId
        if (-not $hasCommits) {
            return [pscustomobject]@{
                UpdateKind                      = 'Seed'
                UpdateStatus                    = "Seed from '$Reference' is required."
                PendingUpdate                   = $true
                CanFastForward                  = $false
                IsAhead                         = $false
                MatchesCanonicalUpstreamDefault = $false
                Changed                         = $false
            }
        }

        $workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-Check-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $workRoot -Force | Out-Null
        try {
            $syncState = Invoke-WithSpectreStatus -Status "Checking shared repository '$RepositoryName' against upstream..." -ScriptBlock {
                Get-AzDoSharedRepositorySyncState `
                    -RepositoryRemoteUrl $RepositoryRemoteUrl `
                    -WorkRoot $workRoot `
                    -UpstreamGitSource $UpstreamGitSource `
                    -Reference $Reference `
                    -AccessToken $AccessToken `
                    -UpstreamAccessToken $UpstreamAccessToken
            }
            return ConvertTo-AzDoSharedRepositoryUpdateState -SyncState $syncState -Reference $Reference
        }
        finally {
            if ((Get-Location).Path -eq $workRoot) { Pop-Location }
            try { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the temporary repository; continuing cleanup.' }
        }
    }
    catch {
        if (-not $ContinueOnError) {
            throw
        }

        $message = ([string]$_.Exception.Message -replace '\s+', ' ').Trim()
        return [pscustomobject]@{
            UpdateKind                      = 'Error'
            UpdateStatus                    = "Check failed: $message"
            PendingUpdate                   = $false
            CanFastForward                  = $false
            IsAhead                         = $false
            MatchesCanonicalUpstreamDefault = $false
            Changed                         = $false
        }
    }
}

function ConvertTo-AzDoSharedRepositoryUpdateState {
    <#
    .SYNOPSIS
    Maps an Azure DevOps shared repository comparison to an update kind and status.
    .PARAMETER SyncState
    Result from Get-AzDoSharedRepositorySyncState.
    .PARAMETER Reference
    Upstream ref used in status text.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$SyncState,
        [Parameter(Mandatory)][string]$Reference
    )

    if ([string]$SyncState.LocalHash -eq [string]$SyncState.UpstreamHash) {
        return [pscustomobject]@{
            UpdateKind                      = 'UpToDate'
            UpdateStatus                    = "Already up to date with '$Reference'."
            PendingUpdate                   = $false
            CanFastForward                  = $false
            IsAhead                         = $false
            MatchesCanonicalUpstreamDefault = $false
            Changed                         = $false
            BackupBranchCreated             = $false
            BackupBranchName                = ''
            BackupSourceBranch              = ''
        }
    }
    if ([bool]$SyncState.CanFastForward) {
        return [pscustomobject]@{
            UpdateKind                      = 'FastForward'
            UpdateStatus                    = "Fast-forward from '$Reference' is available."
            PendingUpdate                   = $true
            CanFastForward                  = $true
            IsAhead                         = $false
            MatchesCanonicalUpstreamDefault = $false
            Changed                         = $false
            BackupBranchCreated             = $false
            BackupBranchName                = ''
            BackupSourceBranch              = ''
        }
    }
    if ([bool]$SyncState.IsAhead) {
        return [pscustomobject]@{
            UpdateKind                      = 'Ahead'
            UpdateStatus                    = "Ahead of '$Reference'; no update is required."
            PendingUpdate                   = $false
            CanFastForward                  = $false
            IsAhead                         = $true
            MatchesCanonicalUpstreamDefault = $false
            Changed                         = $false
            BackupBranchCreated             = $false
            BackupBranchName                = ''
            BackupSourceBranch              = ''
        }
    }
    return [pscustomobject]@{
        UpdateKind                      = 'Diverged'
        UpdateStatus                    = "Diverged from '$Reference'; define an update strategy."
        PendingUpdate                   = $true
        CanFastForward                  = $false
        IsAhead                         = $false
        MatchesCanonicalUpstreamDefault = $false
        Changed                         = $false
        BackupBranchCreated             = $false
        BackupBranchName                = ''
        BackupSourceBranch              = ''
    }
}

function Invoke-AzDoSharedRepositorySync {
    <#
    .SYNOPSIS
    Checks the shared repository against upstream and reconciles it using a selected strategy.
    .DESCRIPTION
    An empty repository is seeded from Reference. A non-empty repository is cloned and
    compared; FastForward, Rebase, Reset and LeaveUnchanged update the remote without
    prompts. A Reset selected earlier is a no-op when re-assessment finds the repository
    already up to date or ahead, so no history is discarded. PromptForStrategy reproduces
    the interactive flow used by direct
    Initialize-AzDoProjectAndRepository callers. Temporary clones are removed before returning.
    .PARAMETER ProjectName
    Project containing the shared repository.
    .PARAMETER RepositoryId
    Identifier used to detect an empty repository.
    .PARAMETER RepositoryName
    Display name used in messages and errors.
    .PARAMETER RepositoryRemoteUrl
    Authenticated remote URL of the shared repository.
    .PARAMETER UpstreamGitSource
    Git source containing the ALM4Dataverse template ref.
    .PARAMETER Reference
    Branch or tag to reconcile to.
    .PARAMETER AccessToken
    Bearer token used to clone and push the shared repository.
    .PARAMETER UpdateStrategy
    Seed, FastForward, Rebase, Reset, None or LeaveUnchanged.
    .PARAMETER PromptForStrategy
    Uses the interactive confirmation and divergence menus instead of UpdateStrategy.
    .PARAMETER CreateBackup
    Creates a backup branch in the shared repository before a Rebase or Reset rewrite
    when PromptForStrategy is not collecting that decision interactively.
    .OUTPUTS
    System.Management.Automation.PSCustomObject. UpdateKind, UpdateStatus, PendingUpdate,
    CanFastForward, IsAhead, MatchesCanonicalUpstreamDefault and Changed; when a backup
    branch is created, BackupBranchCreated, BackupBranchName and BackupSourceBranch too.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$RepositoryRemoteUrl,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][ValidateSet('', 'None', 'Seed', 'FastForward', 'Rebase', 'Reset', 'LeaveUnchanged')][string]$UpdateStrategy = '',
        [Parameter()][switch]$PromptForStrategy,
        [Parameter()][bool]$CreateBackup = $false,
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = ''
    )

    try {
        $hasCommits = Test-AzDoGitRepositoryCommit -Project $ProjectName -RepositoryId $RepositoryId
        if (-not $hasCommits) {
            $result = [pscustomobject]@{
                UpdateKind                      = 'Seed'
                UpdateStatus                    = "Seed from '$Reference' is required."
                PendingUpdate                   = $true
                CanFastForward                  = $false
                IsAhead                         = $false
                MatchesCanonicalUpstreamDefault = $false
                Changed                         = $false
            }
            $effectiveStrategy = if ($PromptForStrategy) { 'Seed' } else { $UpdateStrategy }
            if ([string]::IsNullOrWhiteSpace($effectiveStrategy) -or $effectiveStrategy -in @('None', 'LeaveUnchanged')) {
                return $result
            }
            if ($effectiveStrategy -ne 'Seed') {
                throw "Shared repository '$RepositoryName' is empty; choose Seed from '$Reference'."
            }

            if (
                $PromptForStrategy -and
                -not (Read-YesNo `
                        -Prompt "Seed Azure DevOps shared repository '$RepositoryName' from '$Reference' now?" `
                        -PromptGuidanceLines @(
                            'This immediately pushes the shared workflow history before setup preview.',
                            'The seeded history remains if setup is later stopped.'
                        ) `
                        -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository' `
                        -PromptGuidanceRef $ALM4DataverseRef `
                        -DefaultNo)
            ) {
                throw "Seeding shared repository '$RepositoryName' was not confirmed."
            }

            [void](Initialize-AzDoSharedRepositoryFromUpstream `
                -RepositoryName $RepositoryName `
                -RepositoryRemoteUrl $RepositoryRemoteUrl `
                -UpstreamGitSource $UpstreamGitSource `
                -Reference $Reference `
                -AccessToken $AccessToken `
                -UpstreamAccessToken $UpstreamAccessToken)
            $result.UpdateStatus = "Seeded from '$Reference'."
            $result.PendingUpdate = $false
            $result.Changed = $true
            return $result
        }

        $workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-Check-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $workRoot -Force | Out-Null
        try {
            $syncState = Invoke-WithSpectreStatus -Status "Checking shared repository '$RepositoryName' against upstream..." -ScriptBlock {
                Get-AzDoSharedRepositorySyncState `
                    -RepositoryRemoteUrl $RepositoryRemoteUrl `
                    -WorkRoot $workRoot `
                    -UpstreamGitSource $UpstreamGitSource `
                    -Reference $Reference `
                    -AccessToken $AccessToken `
                    -UpstreamAccessToken $UpstreamAccessToken
            }
            $result = ConvertTo-AzDoSharedRepositoryUpdateState -SyncState $syncState -Reference $Reference

            $effectiveStrategy = $UpdateStrategy
            if ($PromptForStrategy) {
                switch ($result.UpdateKind) {
                    'UpToDate' {
                        Write-Host "Shared repository is already up to date."
                        $effectiveStrategy = 'None'
                    }
                    'Ahead' {
                        Write-Host "Shared repository is ahead of the shared repo."
                        $effectiveStrategy = 'None'
                    }
                    'FastForward' {
                        $effectiveStrategy = if (Read-YesNo `
                                -Prompt "Updates are available from the shared repo (fast-forward). Update '$RepositoryName'?" `
                                -PromptGuidanceLines @(
                                    "This immediately pushes the shared repository to ref '$Reference' before setup preview.",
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
                            "Rebase '$RepositoryName' onto ref '$Reference'",
                            "Reset '$RepositoryName' to ref '$Reference' (force push)",
                            "Leave '$RepositoryName' unchanged"
                        )
                        $divergedSelection = Select-FromMenu `
                            -Title "The shared repo '$RepositoryName' has diverged. Choose how to update it." `
                            -Items $divergedMenuItems `
                            -PromptGuidanceLines @(
                                "Choose how to reconcile '$RepositoryName' with upstream ALM4Dataverse template history.",
                                'Rebase preserves local commits, reset force-aligns to upstream, and leave unchanged keeps current state.'
                            ) `
                            -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                            -PromptGuidanceRef $ALM4DataverseRef

                        $effectiveStrategy = switch ($divergedSelection) {
                            0 { 'Rebase' }
                            1 { 'Reset' }
                            default { 'LeaveUnchanged' }
                        }
                    }
                }
            }

            if ([string]::IsNullOrWhiteSpace($effectiveStrategy)) {
                if ($result.PendingUpdate) {
                    throw "No update strategy was selected for shared repository '$RepositoryName'."
                }
                $effectiveStrategy = 'None'
            }

            if ($effectiveStrategy -in @('None', 'LeaveUnchanged')) {
                if ($result.PendingUpdate) {
                    Write-Host "Leaving shared repository unchanged." -ForegroundColor Yellow
                }
                return $result
            }

            if ($PromptForStrategy -and $effectiveStrategy -in @('Rebase', 'Reset')) {
                $operationDescription = if ($effectiveStrategy -eq 'Rebase') {
                    "Rebase Azure DevOps shared repository '$RepositoryName' onto '$Reference' now?"
                }
                else {
                    "Reset Azure DevOps shared repository '$RepositoryName' to '$Reference' now?"
                }
                $warning = if ($effectiveStrategy -eq 'Rebase') {
                    'This immediately rewrites and force-pushes shared repository history before setup preview.'
                }
                else {
                    'This immediately discards divergent history from the shared repository and force-pushes the selected ref.'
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
                    throw "Updating shared repository '$RepositoryName' with strategy '$effectiveStrategy' was not confirmed."
                }
            }

            if (
                $PromptForStrategy -and
                $effectiveStrategy -in @('Rebase', 'Reset') -and
                $result.UpdateKind -notin @('UpToDate', 'Ahead')
            ) {
                $backupTargetBranch = (& git -C $workRoot branch --show-current 2>$null | Out-String).Trim()
                if ([string]::IsNullOrWhiteSpace($backupTargetBranch)) {
                    throw "Could not identify the default branch of shared repository '$RepositoryName' for a backup."
                }
                $createBackup = Read-YesNo `
                    -Prompt "Create a backup branch before rewriting shared repository '$RepositoryName'?" `
                    -PromptGuidanceLines @(
                        "The backup will be created on '$RepositoryName' from branch '$backupTargetBranch'.",
                        "It preserves only the shared repository's current history before the '$effectiveStrategy' operation.",
                        'It does not back up application-repository files, secrets, Entra changes, or Dataverse roles.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                    -PromptGuidanceRef $ALM4DataverseRef `
                    -DefaultNo
                if ($createBackup) {
                    [void](New-SetupRepositoryBackupBranch `
                            -RepositoryRoot $workRoot `
                            -TargetBranch $backupTargetBranch `
                            -AccessToken $AccessToken)
                }
            }

            if (
                $CreateBackup -and
                -not $PromptForStrategy -and
                $effectiveStrategy -in @('Rebase', 'Reset') -and
                $result.UpdateKind -notin @('UpToDate', 'Ahead')
            ) {
                $backupTargetBranch = (& git -C $workRoot branch --show-current 2>$null | Out-String).Trim()
                if ([string]::IsNullOrWhiteSpace($backupTargetBranch)) {
                    throw "Could not identify the default branch of shared repository '$RepositoryName' for a backup."
                }
                $backup = New-SetupRepositoryBackupBranch `
                    -RepositoryRoot $workRoot `
                    -TargetBranch $backupTargetBranch `
                    -AccessToken $AccessToken
                if ($null -ne $backup) {
                    $result | Add-Member -NotePropertyName BackupBranchCreated -NotePropertyValue $true -Force
                    $result | Add-Member -NotePropertyName BackupBranchName -NotePropertyValue ([string]$backup.BackupBranch) -Force
                    $result | Add-Member -NotePropertyName BackupSourceBranch -NotePropertyValue ([string]$backup.TargetBranch) -Force
                }
            }

            switch ($effectiveStrategy) {
                'FastForward' {
                    if ($result.UpdateKind -in @('UpToDate', 'Ahead')) {
                        return $result
                    }
                    if ($result.UpdateKind -ne 'FastForward') {
                        throw "Fast-forward is no longer available for shared repository '$RepositoryName'. Reopen setup and choose an update strategy again."
                    }

                    Invoke-WithErrorHandling -OperationName "Fast-forwarding shared repository '$RepositoryName'" -StatusMessage "Fast-forwarding shared repository '$RepositoryName'..." -CaptureOutputInPanel -ScriptBlock {
                        $previousErrorActionPreference = $ErrorActionPreference
                        try {
                            $ErrorActionPreference = 'Continue'

                            & git -C $workRoot merge --ff-only $syncState.UpstreamRef
                            if ($LASTEXITCODE -ne 0) { throw 'Git merge failed' }

                            & git -C $workRoot -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" push origin
                            if ($LASTEXITCODE -ne 0) { throw 'Git push failed' }
                        }
                        finally {
                            $ErrorActionPreference = $previousErrorActionPreference
                        }
                    } | Out-Null
                }
                'Rebase' {
                    if ($result.UpdateKind -eq 'UpToDate') {
                        return $result
                    }
                    if ($result.UpdateKind -ne 'Diverged') {
                        throw "Rebase is not available for shared repository '$RepositoryName'. Reopen setup and choose an update strategy again."
                    }

                    Invoke-WithErrorHandling -OperationName "Rebasing shared repository '$RepositoryName'" -StatusMessage "Rebasing shared repository '$RepositoryName'..." -CaptureOutputInPanel -ScriptBlock {
                        $previousErrorActionPreference = $ErrorActionPreference
                        try {
                            $ErrorActionPreference = 'Continue'

                            & git -C $workRoot rebase $syncState.UpstreamRef
                            if ($LASTEXITCODE -ne 0) { throw "Git rebase failed - this script can't handle conflicts. You need to rebase your local changes manually." }

                            & git -C $workRoot -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" push --force-with-lease origin
                            if ($LASTEXITCODE -ne 0) { throw 'Git push failed' }
                        }
                        finally {
                            $ErrorActionPreference = $previousErrorActionPreference
                        }
                    } | Out-Null
                }
                'Reset' {
                    # Re-assessment during Apply can find the repository up to date or ahead
                    # of the selected ref. Reset must not force-push in that case, because
                    # it would discard shared-repository commits and report an unneeded change.
                    if ($result.UpdateKind -in @('UpToDate', 'Ahead')) {
                        return $result
                    }

                    Invoke-WithErrorHandling -OperationName "Resetting shared repository '$RepositoryName'" -StatusMessage "Resetting shared repository '$RepositoryName' to '$Reference'..." -CaptureOutputInPanel -ScriptBlock {
                        $previousErrorActionPreference = $ErrorActionPreference
                        try {
                            $ErrorActionPreference = 'Continue'

                            & git -C $workRoot reset --hard $syncState.UpstreamRef
                            if ($LASTEXITCODE -ne 0) { throw 'Git reset failed' }

                            & git -C $workRoot -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" push --force-with-lease origin
                            if ($LASTEXITCODE -ne 0) { throw 'Git push failed' }
                        }
                        finally {
                            $ErrorActionPreference = $previousErrorActionPreference
                        }
                    } | Out-Null
                }
                default {
                    throw "Unsupported update strategy '$effectiveStrategy' for shared repository '$RepositoryName'."
                }
            }

            Write-Host "Repository updated successfully."
            $result.UpdateStatus = "Updated to '$Reference'."
            $result.PendingUpdate = $false
            $result.Changed = $true
            return $result
        }
        finally {
            if ((Get-Location).Path -eq $workRoot) { Pop-Location }
            try { Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the temporary repository; continuing cleanup.' }
        }
    }
    catch {
        Write-Host "Failed to check or update repository: $($_.Exception.Message)" -ForegroundColor Red
        throw
    }
}

function Confirm-AzDoSharedRepositoryBackup {
    <#
    .SYNOPSIS
    Asks whether to back up shared repository history before a Rebase or Reset rewrite.
    .DESCRIPTION
    Collects the decision before Preview; callers create the branch only during Apply,
    immediately before rewriting history. The prompt defaults to No and does not change
    the shared repository.
    .PARAMETER RepositoryName
    Shared repository name shown in the prompt.
    .PARAMETER DefaultBranch
    Shared repository branch whose current history is preserved.
    .PARAMETER UpdateStrategy
    Rebase or Reset rewrite that the backup precedes.
    .PARAMETER DocumentationRelativePath
    Help document linked from the prompt.
    .PARAMETER DocumentationRef
    Documentation version or ref linked from the prompt.
    .OUTPUTS
    System.Boolean. True when the user chose to create a backup branch.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][ValidateSet('Rebase', 'Reset')][string]$UpdateStrategy,
        [Parameter()][string]$DocumentationRelativePath = 'docs/usage/shared-repository.md#choose-an-update-strategy',
        [Parameter()][string]$DocumentationRef = $ALM4DataverseRef
    )

    return [bool](Read-YesNo `
            -Prompt "Create a backup branch before rewriting shared repository '$RepositoryName'?" `
            -PromptGuidanceLines @(
                "The backup will be created on '$RepositoryName' from branch '$DefaultBranch' when you apply changes.",
                "It preserves only the shared repository's current history before the '$UpdateStrategy' operation.",
                'It does not back up application-repository files, secrets, Entra changes, or Dataverse roles.'
            ) `
            -PromptGuidanceDocRelativePath $DocumentationRelativePath `
            -PromptGuidanceRef $DocumentationRef `
            -DefaultNo)
}

function Update-AzDoSharedRepositoryAppliedUpdateState {
    <#
    .SYNOPSIS
    Keeps or clears the shared repository update facts that a completed Apply cannot undo.
    .DESCRIPTION
    A shared repository version update and its backup branch become irreversible once the
    push succeeds. A later failure or menu refresh must keep those facts visible when the
    selected repository and target reference still match the completed update. Selecting
    another repository or reference clears them so the next assessment and preview cannot
    reuse a stale result or create a second backup for the old target.
    .PARAMETER RepositoryState
    Mutable shared repository state from full setup.
    .PARAMETER RepositoryId
    Currently selected Azure Repos repository ID.
    .PARAMETER Reference
    Currently selected target template reference.
    .PARAMETER Clear
    Clears the recorded facts even when the repository and reference still match, used when
    the user chooses a new update plan for the same target.
    .OUTPUTS
    System.Boolean true when the recorded facts were preserved.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates in-memory setup state only; it does not change system state.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter()][AllowEmptyString()][string]$RepositoryId = '',
        [Parameter()][AllowEmptyString()][string]$Reference = '',
        [Parameter()][switch]$Clear
    )

    $appliedRepositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'AppliedUpdateRepositoryId')
    $appliedReference = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'AppliedUpdateReference')
    $preserve = (
        -not $Clear -and
        -not [string]::IsNullOrWhiteSpace($appliedRepositoryId) -and
        -not [string]::IsNullOrWhiteSpace($Reference) -and
        $appliedRepositoryId -eq $RepositoryId -and
        $appliedReference -eq $Reference
    )

    if (-not $preserve) {
        $RepositoryState.VersionUpdatedDuringSetup = $false
        $RepositoryState.BackupBranchCreatedDuringSetup = $false
        $RepositoryState.BackupBranchName = ''
        $RepositoryState.BackupSourceBranch = ''
        $RepositoryState.AppliedUpdateRepositoryId = ''
        $RepositoryState.AppliedUpdateReference = ''
        $RepositoryState.AppliedUpdateStrategy = ''
    }

    return $preserve
}

function Invoke-AzDoSharedRepositorySetupUpdate {
    <#
    .SYNOPSIS
    Applies the shared repository update selected during full Azure DevOps setup.
    .DESCRIPTION
    Called only after Apply is confirmed and before application-repository publication.
    Re-assesses the shared repository and rejects a selected strategy that no longer
    matches its current update state. Rebase and Reset require a backup decision that was
    collected before Preview; the backup branch is created immediately before the rewrite.
    When re-assessment shows no pending update, the strategy is treated as already
    satisfied and no history changes. Records the result on RepositoryState for later
    previews and retries. Declined ShouldProcess calls return without checking or changing
    the repository.
    .PARAMETER RepositoryState
    Mutable shared repository state; must identify the selected repository and remote.
    .PARAMETER ProjectName
    Azure DevOps project containing the shared repository.
    .PARAMETER AccessToken
    Bearer token used to check and push the shared repository.
    .PARAMETER UpstreamGitSource
    Git source containing the target template reference.
    .PARAMETER Reference
    Branch, tag or commit to reconcile the shared repository to.
    .PARAMETER UpdateStrategy
    Selected strategy; defaults to RepositoryState.UpdateStrategy when empty.
    .PARAMETER CreateBackup
    Whether the user chose a backup branch before Rebase or Reset.
    .PARAMETER BackupChoiceConfirmed
    Confirms the backup choice was collected. Required for Rebase and Reset.
    .OUTPUTS
    System.Management.Automation.PSCustomObject with UpdateKind, UpdateStatus,
    PendingUpdate, Changed, UpdateStrategy, BackupBranchCreated, BackupBranchName,
    BackupSourceBranch, RefreshTemplateSource and Skipped.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter()][ValidateSet('', 'None', 'Seed', 'FastForward', 'Rebase', 'Reset', 'LeaveUnchanged')][string]$UpdateStrategy = '',
        [Parameter()][bool]$CreateBackup = $false,
        [Parameter()][switch]$BackupChoiceConfirmed
    )

    $repositoryName = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'Name')
    $repository = Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'Repository'
    $repositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'Id')
    $repositoryRemoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'remoteUrl')
    if ([string]::IsNullOrWhiteSpace($repositoryName) -or [string]::IsNullOrWhiteSpace($repositoryId)) {
        throw 'Applying a shared repository update requires the selected shared repository name and ID.'
    }
    if ([string]::IsNullOrWhiteSpace($repositoryRemoteUrl)) {
        throw "Could not determine the remote URL for shared repository '$repositoryName'."
    }

    $strategy = if (-not [string]::IsNullOrWhiteSpace($UpdateStrategy)) {
        $UpdateStrategy
    }
    else {
        [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateStrategy')
    }
    if ([string]::IsNullOrWhiteSpace($strategy)) {
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'PendingUpdate')) {
            throw "No update strategy was selected for shared repository '$repositoryName'."
        }
        $strategy = 'None'
    }

    if ($strategy -in @('None', 'LeaveUnchanged')) {
        $RepositoryState.UpdateStrategy = $strategy
        return [pscustomobject]@{
            UpdateKind             = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateKind')
            UpdateStatus           = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateStatus')
            PendingUpdate          = [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'PendingUpdate')
            Changed                = $false
            UpdateStrategy         = $strategy
            BackupBranchCreated    = $false
            BackupBranchName       = ''
            BackupSourceBranch     = ''
            RefreshTemplateSource  = $false
            Skipped                = $false
        }
    }

    if (-not $PSCmdlet.ShouldProcess("$ProjectName/$repositoryName", "Update shared repository with strategy '$strategy'")) {
        return [pscustomobject]@{
            UpdateKind             = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateKind')
            UpdateStatus           = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateStatus')
            PendingUpdate          = [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'PendingUpdate')
            Changed                = $false
            UpdateStrategy         = $strategy
            BackupBranchCreated    = $false
            BackupBranchName       = ''
            BackupSourceBranch     = ''
            RefreshTemplateSource  = $false
            Skipped                = $true
        }
    }

    $assessment = Get-AzDoSharedRepositoryUpdateState `
        -ProjectName $ProjectName `
        -RepositoryId $repositoryId `
        -RepositoryName $repositoryName `
        -RepositoryRemoteUrl $repositoryRemoteUrl `
        -UpstreamGitSource $UpstreamGitSource `
        -Reference $Reference `
        -AccessToken $AccessToken `
        -ContinueOnError
    if ([string]$assessment.UpdateKind -eq 'Error') {
        throw "Could not check shared repository '$repositoryName' before updating: $($assessment.UpdateStatus)"
    }

    if (-not [bool]$assessment.PendingUpdate) {
        $RepositoryState.UpdateKind = [string]$assessment.UpdateKind
        $RepositoryState.PendingUpdate = $false
        $RepositoryState.UpdateStatus = [string]$assessment.UpdateStatus
        $RepositoryState.CanFastForward = [bool]$assessment.CanFastForward
        $RepositoryState.IsAhead = [bool]$assessment.IsAhead
        $RepositoryState.UpdateStrategy = 'None'
        $RepositoryState.Changed = $false
        return [pscustomobject]@{
            UpdateKind             = [string]$assessment.UpdateKind
            UpdateStatus           = [string]$assessment.UpdateStatus
            PendingUpdate          = $false
            Changed                = $false
            UpdateStrategy         = 'None'
            BackupBranchCreated    = $false
            BackupBranchName       = ''
            BackupSourceBranch     = ''
            RefreshTemplateSource  = $true
            Skipped                = $false
        }
    }

    $expectedUpdateKind = switch ($strategy) {
        'Seed' { 'Seed' }
        'FastForward' { 'FastForward' }
        'Rebase' { 'Diverged' }
        'Reset' { 'Diverged' }
    }
    if ([string]$assessment.UpdateKind -ne $expectedUpdateKind) {
        $strategyUnavailableReason = switch ($strategy) {
            'Seed' { "Seeding is not available for shared repository '$repositoryName'." }
            'FastForward' { "Fast-forward is no longer available for shared repository '$repositoryName'." }
            'Rebase' { "Rebase is not available for shared repository '$repositoryName'." }
            'Reset' { "Reset is not available for shared repository '$repositoryName'." }
        }
        throw "$strategyUnavailableReason The repository is now '$($assessment.UpdateKind)' ($($assessment.UpdateStatus)). Reopen setup and choose an update strategy again."
    }
    if ($strategy -in @('Rebase', 'Reset') -and -not $BackupChoiceConfirmed) {
        throw "A backup decision must be confirmed before rewriting shared repository '$repositoryName' with strategy '$strategy'. Reopen setup and choose the update strategy again."
    }

    $effectiveCreateBackup = $CreateBackup -and $strategy -in @('Rebase', 'Reset')
    Write-Section -Message "Updating shared repository '$repositoryName'"
    $syncResult = Invoke-AzDoSharedRepositorySync `
        -ProjectName $ProjectName `
        -RepositoryId $repositoryId `
        -RepositoryName $repositoryName `
        -RepositoryRemoteUrl $repositoryRemoteUrl `
        -UpstreamGitSource $UpstreamGitSource `
        -Reference $Reference `
        -AccessToken $AccessToken `
        -UpdateStrategy $strategy `
        -CreateBackup $effectiveCreateBackup

    $backupBranchCreated = [bool](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupBranchCreated')
    $backupBranchName = [string](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupBranchName')
    $backupSourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupSourceBranch')
    $changed = [bool](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'Changed')
    $RepositoryState.UpdateKind = [string](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'UpdateKind')
    $RepositoryState.PendingUpdate = [bool](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'PendingUpdate')
    $RepositoryState.UpdateStatus = [string](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'UpdateStatus')
    $RepositoryState.CanFastForward = [bool](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'CanFastForward')
    $RepositoryState.IsAhead = [bool](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'IsAhead')
    $RepositoryState.UpdateStrategy = $strategy
    $RepositoryState.Changed = $changed
    $RepositoryState.VersionUpdatedDuringSetup = $changed
    $RepositoryState.BackupBranchCreatedDuringSetup = $backupBranchCreated
    $RepositoryState.BackupBranchName = $backupBranchName
    $RepositoryState.BackupSourceBranch = $backupSourceBranch
    $RepositoryState.AppliedUpdateRepositoryId = $repositoryId
    $RepositoryState.AppliedUpdateReference = $Reference
    $RepositoryState.AppliedUpdateStrategy = $strategy

    return [pscustomobject]@{
        UpdateKind             = [string]$RepositoryState.UpdateKind
        UpdateStatus           = [string]$RepositoryState.UpdateStatus
        PendingUpdate          = [bool]$RepositoryState.PendingUpdate
        Changed                = $changed
        UpdateStrategy         = $strategy
        BackupBranchCreated    = $backupBranchCreated
        BackupBranchName       = $backupBranchName
        BackupSourceBranch     = $backupSourceBranch
        RefreshTemplateSource  = $true
        Skipped                = $false
    }
}

function Invoke-AzDoSharedRepositorySetupPreApply {
    <#
    .SYNOPSIS
    Applies the pending shared repository update during full Azure DevOps setup Apply.
    .DESCRIPTION
    Runs only after Apply is confirmed and before application-repository publication.
    Applies the pending update and backup choice, then refreshes the template source so
    Apply publishes from the updated shared repository. A local copy-to-your-repo
    scaffold stays in use while any previous clone is cleaned up; otherwise the updated
    shared repository is cloned again. Returns a no-op result when no mutating strategy
    is pending.
    .PARAMETER RepositoryState
    Mutable shared repository state from full setup.
    .PARAMETER ProjectName
    Azure DevOps project containing the shared repository.
    .PARAMETER AccessToken
    Bearer token used for Azure DevOps and Git operations.
    .PARAMETER SharedTemplateGitSource
    Git source containing the target template reference.
    .PARAMETER SharedTemplateRef
    Target template reference used to assess and update the shared repository.
    .PARAMETER UpstreamGitSource
    Git source used to seed templates when a shared repository is empty.
    .PARAMETER SharedSourceProvider
    GitHub or AzureDevOps template source.
    .PARAMETER SharedSourceRepository
    GitHub owner/repository when SharedSourceProvider is GitHub.
    .PARAMETER SharedSourceRef
    GitHub reference when SharedSourceProvider is GitHub.
    .OUTPUTS
    System.Management.Automation.PSCustomObject from the update helper, with
    TemplateSourceRefreshed indicating whether Set-AzDoSharedRepositoryState ran.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][string]$SharedTemplateGitSource,
        [Parameter(Mandatory)][string]$SharedTemplateRef,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter()][ValidateSet('GitHub', 'AzureDevOps')][string]$SharedSourceProvider = 'AzureDevOps',
        [Parameter()][string]$SharedSourceRepository = '',
        [Parameter()][string]$SharedSourceRef = ''
    )

    $strategy = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateStrategy')
    $pendingUpdate = [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'PendingUpdate')
    if (-not $pendingUpdate -or $strategy -in @('', 'None', 'LeaveUnchanged')) {
        return [pscustomobject]@{
            UpdateKind            = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateKind')
            UpdateStatus          = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'UpdateStatus')
            PendingUpdate         = $pendingUpdate
            Changed               = $false
            UpdateStrategy        = $strategy
            BackupBranchCreated   = $false
            BackupBranchName      = ''
            BackupSourceBranch    = ''
            RefreshTemplateSource = $false
            Skipped               = $false
            TemplateSourceRefreshed = $false
        }
    }

    $stateKeysToRestore = @(
        'UpdateKind', 'UpdateStatus', 'PendingUpdate', 'CanFastForward', 'IsAhead',
        'UpdateStrategy', 'Changed'
    )
    $previousStateValues = @{}
    foreach ($stateKey in $stateKeysToRestore) {
        $previousStateValues[$stateKey] = Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName $stateKey
    }

    $updateResult = Invoke-AzDoSharedRepositorySetupUpdate `
        -RepositoryState $RepositoryState `
        -ProjectName $ProjectName `
        -AccessToken $AccessToken `
        -UpstreamGitSource $SharedTemplateGitSource `
        -Reference $SharedTemplateRef `
        -UpdateStrategy $strategy `
        -CreateBackup ([bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'CreateBackupBeforeUpdate')) `
        -BackupChoiceConfirmed:([bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'BackupChoiceConfirmed'))

    $templateSourceRefreshed = $false
    if ([bool]$updateResult.RefreshTemplateSource) {
        $initialization = [pscustomobject]@{
            SharedRepo                    = Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'Repository'
            SharedRepoName                = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'Name')
            SharedRepositoryRef           = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'Ref')
            SharedRepositorySelectionError = ''
        }
        try {
            [void](Set-AzDoSharedRepositoryState `
                    -RepositoryState $RepositoryState `
                    -Initialization $initialization `
                    -AccessToken $AccessToken `
                    -UpstreamGitSource $UpstreamGitSource `
                    -SharedSourceProvider $SharedSourceProvider `
                    -SharedSourceRepository $SharedSourceRepository `
                    -SharedSourceRef $SharedSourceRef)
        }
        catch {
            # The remote update may already have run. Keep the pre-update plan state
            # so a retry re-assesses and refreshes the template source instead of
            # publishing from the stale clone. Do not restore the applied-update and
            # backup facts: those writes already happened and stay visible so a retry
            # does not repeat them.
            foreach ($stateKey in $stateKeysToRestore) {
                $RepositoryState[$stateKey] = $previousStateValues[$stateKey]
            }
            throw
        }
        $templateSourceRefreshed = $true
    }
    $updateResult | Add-Member -NotePropertyName TemplateSourceRefreshed -NotePropertyValue $templateSourceRefreshed -Force
    return $updateResult
}

function Get-AzDoSharedRepositoryUpdateSummary {
    <#
    .SYNOPSIS
    Formats the Azure DevOps shared repository update state for the guided setup menu.
    .DESCRIPTION
    Distinguishes a required strategy, a selected strategy deferred until Apply, a
    completed early operation and a comparison with no action required. Errors are
    returned verbatim so the user can see why it failed.
    .PARAMETER RepositoryState
    State recorded after an Azure DevOps shared repository check or update.
    .PARAMETER Reference
    Upstream ref used in strategy descriptions.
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

    if ([bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'VersionUpdatedDuringSetup')) {
        return $updateStatus
    }

    switch ($updateStrategy) {
        'FastForward' { return "Fast-forward to '$Reference' on apply" }
        'Rebase' { return "Rebase onto '$Reference' on apply" }
        'Reset' { return "Reset to '$Reference' on apply" }
        'Seed' { return "Seed from '$Reference' on apply" }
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

function Initialize-AzDoProjectAndRepository {
    <#
    .SYNOPSIS
    Selects project/repositories, prepares the main clone and optionally reconciles shared template history.
    .OUTPUTS
    System.Management.Automation.PSCustomObject. SelectedProject, MainRepo, MainRepoWorkingTree,
    MainRepoWorkingRoot, AzDevOpsAccessToken, SharedRepo, SharedRepoName,
    SharedRepositorySelectionError and SharedRepositorySeedState; null on project cancellation.
    .PARAMETER DashboardOnly
    Selects an existing project and application repository without provisioning extensions
    or selecting/updating the shared workflow repository.
    .PARAMETER SharedRepositoryOnly
    Reuses supplied project and application-repository context for shared-repository operations;
    cannot be combined with ApplyConfig.
    .PARAMETER SkipSharedRepositoryVersionUpdate
    Skips version checks and reconciliation for existing shared repositories. A new
    shared repository created during this invocation is still seeded automatically.
    .PARAMETER SharedTemplateGitSource
    Git source selected for seeding a newly created shared repository. Defaults to the
    upstream ALM4Dataverse repository.
    .PARAMETER SharedTemplateRef
    Ref selected for seeding a newly created shared repository. Defaults to the setup ref.
    .PARAMETER DeferSharedRepositorySelection
    Checks the configured shared repository without prompting and returns an unavailable
    reason for the guided menu when it cannot be selected. Requires ExistingSetupMode and
    SkipSharedRepositoryVersionUpdate.
    .PARAMETER UsePreferredSharedRepository
    Uses the preferred shared repository without prompting; requires SharedRepositoryOnly and
    fails if that repository is no longer accessible.
    .NOTES
    Depends on authenticated script context. Sets branch and DEV-name script state.
    Normal setup may install extensions and seed a newly created shared repository.
    Existing shared-repository history updates are deferred to Apply, and Rebase/reset
    require an explicit menu choice and backup decision. A shared repository
    created during setup is seeded automatically; main-clone cleanup belongs to the outer
    setup flow.
    ExistingSetupMode restricts project and application-repository selection to existing
    resources. DashboardOnly returns after preparing the main repository and does not
    provision extensions or select/update the shared repository. SharedRepositoryOnly
    reuses the selected project and application repository.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][switch]$ApplyConfig,
        [Parameter()][switch]$ExistingSetupMode,
        [Parameter()][switch]$NewRepository,
        [Parameter()][switch]$DashboardOnly,
        [Parameter()][switch]$SharedRepositoryOnly,
        [Parameter()][switch]$SkipSharedRepositoryVersionUpdate,
        [Parameter()][switch]$DeferSharedRepositorySelection,
        [Parameter()][switch]$UsePreferredSharedRepository,
        [Parameter()][string]$SharedTemplateGitSource = $upstreamRepo,
        [Parameter()][string]$SharedTemplateRef = $ALM4DataverseRef,
        [Parameter()][object]$SelectedProjectForSharedRepository,
        [Parameter()][object]$MainRepoForSharedRepository,
        [Parameter()][object]$MainRepoWorkingTreeForSharedRepository,
        [Parameter()][string]$MainRepoWorkingRootForSharedRepository,
        [Parameter()][string]$AccessTokenForSharedRepository,
        [Parameter()][string]$PreferredSharedRepositoryName,
        [Parameter()][string]$PreferredSharedRepositoryRef,
        [Parameter()][string]$ProjectName,
        [Parameter()][string]$RepositoryName
    )

    if ($DashboardOnly -and ($ApplyConfig -or $SharedRepositoryOnly)) {
        throw 'DashboardOnly cannot be combined with ApplyConfig or SharedRepositoryOnly.'
    }

    $installedExtensionsDuringSetup = [System.Collections.Generic.List[string]]::new()

    if (
        $DeferSharedRepositorySelection -and
        (-not $ExistingSetupMode -or $ApplyConfig -or $SharedRepositoryOnly -or -not $SkipSharedRepositoryVersionUpdate)
    ) {
        throw 'DeferSharedRepositorySelection requires existing-repository setup with shared-repository version updates skipped.'
    }

    if ($SharedRepositoryOnly) {
        if ($ApplyConfig) {
            throw 'SharedRepositoryOnly cannot be used with ApplyConfig.'
        }
        if ($UsePreferredSharedRepository -and [string]::IsNullOrWhiteSpace($PreferredSharedRepositoryName)) {
            throw 'UsePreferredSharedRepository requires PreferredSharedRepositoryName.'
        }
        if (
            $null -eq $SelectedProjectForSharedRepository -or
            $null -eq $MainRepoForSharedRepository -or
            $null -eq $MainRepoWorkingTreeForSharedRepository -or
            [string]::IsNullOrWhiteSpace($MainRepoWorkingRootForSharedRepository) -or
            [string]::IsNullOrWhiteSpace($AccessTokenForSharedRepository)
        ) {
            throw 'SharedRepositoryOnly requires the selected project, application repository, working tree, and access token.'
        }

        $selectedProject = $SelectedProjectForSharedRepository
        $mainRepo = $MainRepoForSharedRepository
        $mainRepoWorkingTree = $MainRepoWorkingTreeForSharedRepository
        $mainRepoWorkingRoot = $MainRepoWorkingRootForSharedRepository
        $azDevOpsAccessToken = $AccessTokenForSharedRepository
        $applyConfiguration = $null
    }
    else {
    if ($UsePreferredSharedRepository) {
        throw 'UsePreferredSharedRepository can only be used with SharedRepositoryOnly.'
    }

    Write-Section `
        -Message "Select target Azure DevOps Project"

    $azDevOpsAccessToken = $adoAccessToken.Token

    $projects = @(Invoke-WithSpectreStatus -Status 'Retrieving Azure DevOps projects...' -ScriptBlock {
        Get-VSTeamProject
    })
    $projectNames = @()
    if ($projects) {
        $projectNames = @($projects | ForEach-Object { $_.Name })
    }

    $existingResourcesOnly = $ApplyConfig -or $ExistingSetupMode -or $DashboardOnly
    if ($existingResourcesOnly -and $projectNames.Count -eq 0) {
        if ($ApplyConfig) {
            throw 'ApplyConfig requires an existing Azure DevOps project containing the application repository.'
        }
        throw 'Existing-repository setup requires an existing Azure DevOps project containing the application repository.'
    }

    $createProjectLabel = 'Create a new project'
    while ($projectNames -contains $createProjectLabel) {
        $createProjectLabel += ' (new)'
    }
    $menuItems = if ($existingResourcesOnly) { $projectNames } else { $projectNames + @($createProjectLabel) }
    $actionItems = if ($existingResourcesOnly) {
        @()
    }
    else {
        @($createProjectLabel)
    }
    $index = $null
    if (-not [string]::IsNullOrWhiteSpace($ProjectName)) {
        # Headless project selection: the caller supplies the project so the guided
        # setup menu is skipped.
        $matchingProjectIndexes = @(0..($projectNames.Count - 1) | Where-Object { $projectNames[$_] -ieq $ProjectName })
        if ($matchingProjectIndexes.Count -eq 0) {
            throw "Project '$ProjectName' is not accessible with the authenticated account or does not exist."
        }
        $index = $matchingProjectIndexes | Select-Object -First 1
    }
    else {
        $index = Select-FromMenu `
            -Title "Select the target Azure DevOps project" `
            -Items $menuItems `
            -ActionItems $actionItems `
            -PromptGuidanceLines @(
                'Choose the long-lived project that will host repositories, pipelines, service connections, and approvals.',
                'Avoid phase-specific project names so the setup can grow with the team.',
                'Use Create a new project only when no existing project should own this ALM setup.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#1-select-the-application-and-shared-repositories' `
            -PromptGuidanceRef $ALM4DataverseRef
    }

    if ($null -eq $index) {
        Write-Host "No project selected." -ForegroundColor Yellow
        return $null
    }

    function Get-AzDoSharedRepositoryRefFromWorkingTree {
        <#
        .SYNOPSIS
        Reads the shared repository ref from setup config.
        .DESCRIPTION
        Missing configuration uses the shared repository's conventional main branch.
        #>
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Branch', Justification = 'Retained for existing callers; shared repository configuration is not branch-specific.')]
        [CmdletBinding()]
        [OutputType([string])]
        param(
            [Parameter(Mandatory)][string]$RepoRoot,
            [Parameter(Mandatory)][string]$Branch
        )

        $configPath = Join-Path $RepoRoot 'alm-config.psd1'
        if (Test-Path -LiteralPath $configPath -PathType Leaf) {
            $config = ConvertFrom-AlmConfigContentForSetup -ConfigContent ([System.IO.File]::ReadAllText($configPath))
            if (
                [string](Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'provider') -ieq 'azDO' -and
                $config.Contains('ref') -and
                -not [string]::IsNullOrWhiteSpace([string]$config.ref)
            ) {
                return [string]$config.ref
            }
        }

        return 'main'
    }

    $createProjectSelected = -not $ApplyConfig -and -not $ExistingSetupMode -and $index -eq ($menuItems.Count - 1)
    if ($createProjectSelected) {
        $name = Read-TextWithDefault -Prompt 'Enter the name for the new Azure DevOps project'

        $created = New-AzDoProject -Organization $orgName -ProjectName $name -Visibility private

        $projects = @(Invoke-WithSpectreStatus -Status 'Refreshing Azure DevOps projects...' -ScriptBlock {
            Get-VSTeamProject
        })
        $selectedProject = $null

        if ($projects) {
            $selectedProject = $projects | Where-Object { $_.Name -eq $name } | Select-Object -First 1
        }
        if (-not $selectedProject -and $created -and $created.name) {
            $selectedProject = [pscustomobject]@{ Name = $created.name; Id = $created.id }
        }
        if (-not $selectedProject) {
            throw "Project creation completed, but the project could not be resolved for selection."
        }

        $selectedProject | Add-Member -NotePropertyName CreatedDuringSetup -NotePropertyValue $true -Force
        Write-Host "Created and selected project: $($selectedProject.Name)"
    }
    else {
        $selectedProject = $projects[$index]
        Write-Host "Selected project: $($selectedProject.Name)"
    }

    if (-not $ApplyConfig -and (Get-Command -Name Set-VSTeamDefaultProject -ErrorAction SilentlyContinue)) {
        Set-VSTeamDefaultProject -Project $selectedProject.Name | Out-Null
        Write-Host "Default VSTeam project set to '$($selectedProject.Name)'."
    }

    $mainRepo = Select-AzDoMainRepository `
        -ProjectName $selectedProject.Name `
        -ExistingOnly:$existingResourcesOnly `
        -ApplyConfig:$ApplyConfig `
        -NewRepository:$NewRepository `
        -RepositoryName $RepositoryName

    # An empty existing repository follows the new-repository flow: scaffold callers
    # and choose the shared repository now instead of expecting alm-config.psd1.
    if (-not $ApplyConfig -and [bool](Get-OptionalObjectPropertyValue -InputObject $mainRepo -PropertyName 'IsNewRepository')) {
        $DeferSharedRepositorySelection = $false
    }

    $script:mainRepoBranch = 'main'
    if ($mainRepo.defaultBranch) {
        $script:mainRepoBranch = ConvertFrom-GitRefToBranchName -Ref $mainRepo.defaultBranch
    }

    $script:devEnvironmentShortName = "Dev-$script:mainRepoBranch"

    $mainRepoWorkingTree = New-AzDoRepoWorkingTree -TargetRepo $mainRepo -AccessToken $azDevOpsAccessToken -PreferredBranch 'main'
    $mainRepoWorkingRoot = $mainRepoWorkingTree.Path

    $applyConfiguration = $null
    if ($ApplyConfig) {
        $applyConfiguration = Get-AlmConfigForSetup -ConfigPath (Join-Path $mainRepoWorkingRoot 'alm-config.psd1')
        [void](Assert-AlmSetupConfigurationForApply -Configuration $applyConfiguration -Provider azDO)
        Show-SetupConfigurationOwnershipForPath -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1') -Heading 'Configuration ownership'
    }

    if ($DashboardOnly) {
        return [pscustomobject]@{
            SelectedProject = $selectedProject
            MainRepo = $mainRepo
            MainRepoWorkingTree = $mainRepoWorkingTree
            MainRepoWorkingRoot = $mainRepoWorkingRoot
            MainRepoIsNew = [bool](Get-OptionalObjectPropertyValue -InputObject $mainRepo -PropertyName 'IsNewRepository')
            AzDevOpsAccessToken = $azDevOpsAccessToken
            SharedRepo = $null
            SharedRepoName = ''
            SharedRepositoryRef = ''
            SharedRepositorySelectionError = ''
        }
    }

    if ($ApplyConfig) {
        $script:useAlm4DataverseExtension = if ($applyConfiguration.Contains('azDOUseAlm4DataverseExtension')) {
            if ($applyConfiguration.azDOUseAlm4DataverseExtension -isnot [bool]) {
                throw 'azDOUseAlm4DataverseExtension in alm-config.psd1 must be a Boolean.'
            }
            [bool]$applyConfiguration.azDOUseAlm4DataverseExtension
        }
        else {
            $true
        }
    }
    else {
        Write-Section `
            -Message "Ensuring Needed Extensions are Enabled"

        $existingExtensionMode = Get-AzDoExtensionModeFromWorkingTree -RepoRoot $mainRepoWorkingRoot -Branch $script:mainRepoBranch
        if ($existingExtensionMode.IsConfigured -and -not $existingExtensionMode.HasConflict) {
            $script:useAlm4DataverseExtension = $existingExtensionMode.UseAlm4DataverseExtension
            Write-Host "Detected existing ALM4Dataverse extension mode in alm-config.psd1: $($script:useAlm4DataverseExtension)" -ForegroundColor Cyan
        }
        else {
            $script:useAlm4DataverseExtension = Read-YesNo `
                -Prompt "Use ALM4Dataverse AzDO extension? (required for Workload Identity Federation)" `
                -PromptGuidanceLines @(
                    'The extension enables Workload Identity Federation and the ALM4Dataverse Set Connection Variables task.',
                    'Disable it only to use the Power Platform Build Tools secret-based fallback path.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/azdo-organisation-requirements.md#alm4dataverse-azure-devops-extension' `
                -PromptGuidanceRef $ALM4DataverseRef
        }
    }

    if (-not $script:useAlm4DataverseExtension) {
        Write-Host "ALM4Dataverse extension mode disabled. Setup will use the PPBT Set Connection Variables task for service-connection-based client secret auth." -ForegroundColor Yellow
    }

    if (-not $ApplyConfig) {
        $requiredExtensions = @(
            "microsoft-IsvExpTools.PowerPlatform-BuildTools"
        )

        if ($script:useAlm4DataverseExtension) {
            $requiredExtensions += "ALM4Dataverse.alm4dataverse-azdo-extensions"
        }

        foreach ($requiredExtension in $requiredExtensions) {
            $parts = $requiredExtension -split '\.'
            $publisherId = $parts[0]
            $extensionId = $parts[1..($parts.Length - 1)] -join '.'

            Invoke-WithErrorHandling -OperationName "Installing extension '$requiredExtension'" -ScriptBlock {
                $installedExtensions = Get-VSTeamExtension
                $installed = $installedExtensions | Where-Object { $_.publisherId -eq $publisherId -and $_.extensionId -eq $extensionId }

                if ($installed) {
                    Write-Host "Extension '$requiredExtension' is already installed (Version: $($installed.version))."
                }
                else {
                    if (-not (Read-YesNo `
                                -Prompt "Extension '$requiredExtension' not found. Install it now?" `
                                -PromptGuidanceLines @(
                                    "This installs Azure DevOps extension '$requiredExtension' in organization '$orgName' immediately, before preview.",
                                    'The extension remains installed if setup is later stopped.'
                                ) `
                                -PromptGuidanceDocRelativePath 'docs/setup/azdo-organisation-requirements.md#alm4dataverse-azure-devops-extension' `
                                -PromptGuidanceRef $ALM4DataverseRef `
                                -DefaultNo)) {
                        throw "Extension '$requiredExtension' is required. Setup cannot continue without it."
                    }
                    Write-Host "Extension '$requiredExtension' not found. Installing..." -ForegroundColor Yellow
                    Write-Host "This may require organization administrative permissions." -ForegroundColor Yellow

                    Add-VSTeamExtension -PublisherId $publisherId -ExtensionId $extensionId

                    $installedExtensions = Get-VSTeamExtension
                    $installed = $installedExtensions | Where-Object { $_.publisherId -eq $publisherId -and $_.extensionId -eq $extensionId }

                    if ($installed) {
                        $installedExtensionsDuringSetup.Add($requiredExtension)
                        Write-Host "Extension '$requiredExtension' installed successfully (Version: $($installed.version))."
                    }
                    else {
                        Write-Host "Please install the extension manually from:" -ForegroundColor Yellow
                        Write-Host "https://marketplace.visualstudio.com/acquisition?itemName=$requiredExtension" -ForegroundColor Yellow
                        throw "Failed to verify extension '$requiredExtension' installation after install command completed."
                    }
                }
            } | Out-Null
        }
    }

    }

    $sharedRepositorySelectionError = ''
    $existingSharedRepoName = if ($SharedRepositoryOnly) {
        $PreferredSharedRepositoryName
    }
    elseif ($ApplyConfig) {
        [string]$applyConfiguration.repository
    }
    elseif (-not [string]::IsNullOrWhiteSpace($PreferredSharedRepositoryName)) {
        $PreferredSharedRepositoryName
    }
    else {
        Get-AzDoSharedRepositoryNameFromWorkingTree -RepoRoot $mainRepoWorkingRoot -Branch $script:mainRepoBranch
    }
    if (-not [string]::IsNullOrWhiteSpace($existingSharedRepoName)) {
        Write-Host "Existing shared repository detected from alm-config.psd1: $existingSharedRepoName" -ForegroundColor DarkGray
    }

    Write-Section `
        -Message "Selecting shared Git repository"

    if ($ApplyConfig) {
        $repo = @(Get-VSTeamGitRepository -ProjectName $selectedProject.Name) |
            Where-Object { $_.Name -ieq $existingSharedRepoName } |
            Select-Object -First 1
        if (-not $repo -or -not $repo.Id) {
            throw "The shared repository '$existingSharedRepoName' configured in alm-config.psd1 was not found in project '$($selectedProject.Name)'."
        }
    }
    elseif ($DeferSharedRepositorySelection) {
        if ([string]::IsNullOrWhiteSpace($existingSharedRepoName)) {
            $repo = $null
            $sharedRepositorySelectionError = 'No shared repository is configured in alm-config.psd1.'
        }
        else {
            try {
                $repo = Select-AzDoSharedRepository `
                    -ProjectName $selectedProject.Name `
                    -PreferredRepositoryName $existingSharedRepoName `
                    -ExcludeRepositoryName $mainRepo.Name `
                    -ValidatePreferredOnly
            }
            catch {
                if (Test-IsUserInterruptException -Exception $_.Exception) {
                    throw
                }

                $lookupError = ([string]$_.Exception.Message -replace '\s+', ' ').Trim()
                $sharedRepositorySelectionError = "Could not verify configured shared repository '$existingSharedRepoName' in project '$($selectedProject.Name)': $lookupError"
                $repo = $null
            }
            if (-not $repo) {
                if ([string]::IsNullOrWhiteSpace($sharedRepositorySelectionError)) {
                    $sharedRepositorySelectionError = "Configured shared repository '$existingSharedRepoName' was not found or accessible in project '$($selectedProject.Name)'."
                }
            }
        }
    }
    else {
        $usePreferredIfAvailable = -not $SharedRepositoryOnly -or $UsePreferredSharedRepository
        $repo = Select-AzDoSharedRepository `
            -ProjectName $selectedProject.Name `
            -PreferredRepositoryName $existingSharedRepoName `
            -ExcludeRepositoryName $mainRepo.Name `
            -UsePreferredIfAvailable:$usePreferredIfAvailable `
            -RequirePreferred:$UsePreferredSharedRepository
    }
    $sharedRepoName = [string](Get-OptionalObjectPropertyValue -InputObject $repo -PropertyName 'Name')
    $sharedRepoDefaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $repo -PropertyName 'defaultBranch')
    $sharedRepositoryRef = if ($ApplyConfig) {
        [string]$applyConfiguration.ref
    }
    elseif ($SharedRepositoryOnly) {
        if (
            $repo.Name -ieq $PreferredSharedRepositoryName -and
            -not [string]::IsNullOrWhiteSpace($PreferredSharedRepositoryRef)
        ) {
            $PreferredSharedRepositoryRef
        }
        elseif (-not [string]::IsNullOrWhiteSpace($sharedRepoDefaultBranch)) {
            ConvertFrom-GitRefToBranchName -Ref $sharedRepoDefaultBranch
        }
        else {
            'main'
        }
    }
    else {
        if (
            -not [string]::IsNullOrWhiteSpace($PreferredSharedRepositoryRef) -and
            $sharedRepoName -ieq $PreferredSharedRepositoryName
        ) {
            $PreferredSharedRepositoryRef
        }
        elseif (
            [string]::IsNullOrWhiteSpace($PreferredSharedRepositoryName) -and
            -not [string]::IsNullOrWhiteSpace($existingSharedRepoName) -and
            $sharedRepoName -ieq $existingSharedRepoName
        ) {
            Get-AzDoSharedRepositoryRefFromWorkingTree -RepoRoot $mainRepoWorkingRoot -Branch $script:mainRepoBranch
        }
        elseif (-not [string]::IsNullOrWhiteSpace($sharedRepoDefaultBranch)) {
            ConvertFrom-GitRefToBranchName -Ref $sharedRepoDefaultBranch
        }
        else {
            'main'
        }
    }
    if ([string]::IsNullOrWhiteSpace($sharedRepositoryRef)) {
        $sharedRepositoryRef = 'main'
    }

    try {
        [void]$Host.UI.RawUI
    }
    catch {
        throw "This script must be run in an interactive PowerShell session."
    }

    $newSharedRepository = [bool](Get-OptionalObjectPropertyValue -InputObject $repo -PropertyName 'CreatedDuringSetup')
    $sharedRepositorySeedState = $null
    if (-not $ApplyConfig -and (-not $SkipSharedRepositoryVersionUpdate -or $newSharedRepository)) {
        Write-Section `
            -Message "Creating/updating shared repository '$sharedRepoName'"

        $repositoryRemoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $repo -PropertyName 'remoteUrl')
        if ([string]::IsNullOrWhiteSpace($repositoryRemoteUrl)) {
            throw "Could not determine remoteUrl for repository '$sharedRepoName'."
        }

        $syncParameters = @{
            ProjectName = $selectedProject.Name
            RepositoryId = [string]$repo.Id
            RepositoryName = $sharedRepoName
            RepositoryRemoteUrl = $repositoryRemoteUrl
            UpstreamGitSource = $SharedTemplateGitSource
            Reference = $SharedTemplateRef
            AccessToken = $azDevOpsAccessToken
        }
        if ($newSharedRepository) {
            $syncParameters.UpdateStrategy = 'Seed'
        }
        else {
            $syncParameters.PromptForStrategy = $true
        }
        $syncState = Invoke-AzDoSharedRepositorySync @syncParameters
        if ($newSharedRepository) {
            $sharedRepositorySeedState = $syncState
        }
    }

    return [pscustomobject]@{
        SelectedProject      = $selectedProject
        MainRepo             = $mainRepo
        MainRepoWorkingTree  = $mainRepoWorkingTree
        MainRepoWorkingRoot  = $mainRepoWorkingRoot
        MainRepoIsNew        = [bool](Get-OptionalObjectPropertyValue -InputObject $mainRepo -PropertyName 'IsNewRepository')
        AzDevOpsAccessToken  = $azDevOpsAccessToken
        SharedRepo           = $repo
        SharedRepoName       = $sharedRepoName
        SharedRepositoryRef  = $sharedRepositoryRef
        SharedRepositorySeedState = $sharedRepositorySeedState
        InstalledExtensionsDuringSetup = @($installedExtensionsDuringSetup)
        SharedRepositorySelectionError = $sharedRepositorySelectionError
    }
}

function Get-AzDoSharedRepositoryUpstreamMetadata {
    <#
    .SYNOPSIS
        Reads upstream tracking hints for an Azure Repos shared repository.
    .DESCRIPTION
        Reads .github/upstream-release.json from the selected repository through the
        Azure DevOps Git Items API and, when present, from the local setup checkout.
        Missing or unreadable metadata returns blank values so setup can prompt.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'The function returns the tracking metadata fields used by upstream release discovery.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][string]$OrganizationName = '',
        [Parameter()][string]$OrganizationUri = '',
        [Parameter()][AllowEmptyString()][string]$LocalRepositoryRoot = ''
    )

    $metadata = [ordered]@{
        StateFileUpstreamRepository = ''
        StateFileTag                = ''
        LocalUpstreamRepository     = ''
        LocalTag                    = ''
    }
    $localMetadata = Read-SharedRepositoryTrackingMetadataFile -RepositoryRoot $LocalRepositoryRoot
    if ($null -ne $localMetadata) {
        $metadata.LocalUpstreamRepository = [string]$localMetadata.UpstreamRepository
        $metadata.LocalTag = [string]$localMetadata.Tag
    }

    $baseUri = if (-not [string]::IsNullOrWhiteSpace($OrganizationUri)) {
        $OrganizationUri.TrimEnd('/')
    }
    else {
        "https://dev.azure.com/$([uri]::EscapeDataString($OrganizationName))"
    }
    if ([string]::IsNullOrWhiteSpace($baseUri) -or [string]::IsNullOrWhiteSpace($ProjectName) -or [string]::IsNullOrWhiteSpace($RepositoryId)) {
        return $metadata
    }
    $uri = "$baseUri/$([uri]::EscapeDataString($ProjectName))/_apis/git/repositories/$([uri]::EscapeDataString($RepositoryId))/items?path=/.github/upstream-release.json&includeContent=true&api-version=7.1"
    try {
        $item = Invoke-RestMethod -Uri $uri -Headers @{ Authorization = "Bearer $AccessToken" }
        $content = [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'content')
        $stateMetadata = ConvertFrom-SharedRepositoryTrackingMetadataJson -JsonContent $content
        if ($null -ne $stateMetadata) {
            $metadata.StateFileUpstreamRepository = [string]$stateMetadata.UpstreamRepository
            $metadata.StateFileTag = [string]$stateMetadata.Tag
        }
    }
    catch {
        Write-Verbose "Could not read .github/upstream-release.json from Azure Repos repository '$RepositoryId': $($_.Exception.Message)"
    }
    return $metadata
}

function Get-AzDoSharedRepositoryHistoryUpstreamTag {
    <#
    .SYNOPSIS
        Finds an Azure Repos shared copy's current upstream release from its Git history.
    .DESCRIPTION
        Clones the shared repository into a temporary directory, fetches upstream tags
        under a private ref namespace, and returns the newest release tag reachable from
        the selected branch. Lookup failures are best effort and return blank.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRemoteUrl,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter()][AllowEmptyCollection()][pscustomobject[]]$Releases = @(),
        [Parameter()][string]$AccessToken = '',
        [Parameter()][AllowEmptyString()][string]$UpstreamAccessToken = '',
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = 'main'
    )

    if (@($Releases).Count -eq 0) {
        return ''
    }
    $workParent = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-AzDoUpstreamHistory-" + [guid]::NewGuid().ToString('n'))
    $workRoot = Join-Path $workParent 'repo'
    New-DirectoryIfMissing -Path $workParent
    try {
        $branch = if ([string]::IsNullOrWhiteSpace($DefaultBranch)) { 'main' } else { $DefaultBranch }
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" clone $RepositoryRemoteUrl $workRoot 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Verbose 'Could not clone the Azure Repos shared repository to inspect its upstream release history.'
                return ''
            }
            & git -C $workRoot checkout $branch 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                & git -C $workRoot checkout -b $branch "origin/$branch" 2>&1 | Out-Null
            }
            & git -C $workRoot remote add upstream-tags $UpstreamGitSource 2>&1 | Out-Null
            $authArguments = @(Get-SharedRepositoryUpstreamGitAuthArguments -UpstreamGitSource $UpstreamGitSource -AccessToken $UpstreamAccessToken)
            & git @authArguments -C $workRoot fetch --quiet --no-tags upstream-tags '+refs/tags/*:refs/setup-upstream-tags/*' 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Verbose 'Could not fetch upstream tags for the Azure Repos shared repository; using the fallback release baseline.'
                return ''
            }
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
        return Find-SharedRepositoryUpstreamHistoryTag -RepositoryPath $workRoot -Releases $Releases
    }
    catch {
        Write-Verbose "Could not determine the upstream release history of the Azure Repos shared repository: $($_.Exception.Message)"
        return ''
    }
    finally {
        if (Test-Path -LiteralPath $workParent) {
            try { Remove-Item -LiteralPath $workParent -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the upstream history clone; continuing cleanup.' }
        }
    }
}

function Invoke-AzDoSharedRepositoryOnlySetup {
    <#
    .SYNOPSIS
        Runs guided setup for one Azure Repos shared repository without an application repository.
    .DESCRIPTION
        Authenticates with Azure DevOps, selects a project and shared repository,
        assesses the shared copy against the configured template source, and applies
        the chosen update strategy after Preview and Apply confirmation. Rebase and
        Reset create a requested backup branch during Apply immediately before the
        history rewrite. The completion screen explains how consuming repositories
        adopt the update.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter()][string]$PreferredSharedRepositoryName = '',
        [Parameter()][string]$PreferredSharedRepositoryRef = '',
        [Parameter()][string]$PreferredUpstreamRepository = '',
        [Parameter()][string]$PreferredUpstreamRef = '',
        [Parameter()][string]$OrganizationName = '',
        [Parameter()][string]$ProjectName = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][string]$PreferredUsername = '',
        [Parameter()][switch]$WebMode
    )

    $defaultUpstreamFullName = 'ALM4Dataverse/ALM4Dataverse'
    try {
        $defaultUpstreamFullName = ConvertTo-SharedRepositoryUpstreamRepositoryName -Value $UpstreamGitSource -Default $defaultUpstreamFullName
    }
    catch {
        Write-Verbose "Could not derive a GitHub upstream repository name from '$UpstreamGitSource'; using '$defaultUpstreamFullName'."
    }
    $script:AzDoSharedRepositoryOnlySetup = @{
        UpstreamGitSource              = $UpstreamGitSource
        DefaultUpstreamGitSource       = $UpstreamGitSource
        DefaultUpstreamFullName        = $defaultUpstreamFullName
        UpstreamRepository             = $defaultUpstreamFullName
        UpstreamAccessToken            = ''
        Reference                      = $Reference
        TargetReference                = $Reference
        CurrentUpstreamRelease         = ''
        CurrentUpstreamReleaseSource   = ''
        AvailableReleases              = @()
        PreferredSharedRepositoryName  = $PreferredSharedRepositoryName
        PreferredSharedRepositoryRef   = $PreferredSharedRepositoryRef
        PreferredUpstreamRepository    = $PreferredUpstreamRepository
        PreferredUpstreamRef           = $PreferredUpstreamRef
        OrganizationName               = $OrganizationName
        ProjectName                    = $ProjectName
        TenantId                       = $TenantId
        PreferredUsername              = $PreferredUsername
        WebMode                        = [bool]$WebMode
        Authenticated                  = $false
        State                          = [ordered]@{
            Organization        = ''
            ProjectName         = ''
            Repository          = $null
            Name                = ''
            Ref                 = ''
            UpdateKind          = 'Unknown'
            UpdateStatus        = ''
            PendingUpdate       = $false
            CanFastForward      = $false
            IsAhead             = $false
            UpdateStrategy      = ''
            CreateBackup        = $false
            BackupChoiceConfirmed = $false
            Changed             = $false
            BackupBranchCreated = $false
            BackupBranchName    = ''
            BackupSourceBranch  = ''
            UpstreamRepository  = $defaultUpstreamFullName
            TargetReference     = $Reference
            CurrentUpstreamRelease = ''
            CurrentUpstreamReleaseSource = ''
        }
    }

    $script:AzDoSharedRepositoryOnlySetup.RefreshAssessment = {
        $setup = $script:AzDoSharedRepositoryOnlySetup
        $state = $setup.State
        if ([string]::IsNullOrWhiteSpace([string]$state.Name)) { return }
        $remoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $state.Repository -PropertyName 'remoteUrl')
        if ([string]::IsNullOrWhiteSpace($remoteUrl)) {
            $state.UpdateKind = 'Error'
            $state.PendingUpdate = $false
            $state.UpdateStatus = 'Check failed: Could not determine the shared repository remote URL.'
            $state.UpdateStrategy = ''
            return
        }
        $token = if ($script:adoAccessToken -and $script:adoAccessToken.Token) { [string]$script:adoAccessToken.Token } else { '' }
        $updateState = Get-AzDoSharedRepositoryUpdateState `
            -ProjectName ([string]$state.ProjectName) `
            -RepositoryId ([string](Get-OptionalObjectPropertyValue -InputObject $state.Repository -PropertyName 'Id')) `
            -RepositoryName ([string]$state.Name) `
            -RepositoryRemoteUrl $remoteUrl `
            -UpstreamGitSource $setup.UpstreamGitSource `
            -Reference $setup.TargetReference `
            -AccessToken $token `
            -ContinueOnError `
            -UpstreamAccessToken $setup.UpstreamAccessToken
        $state.UpdateKind = [string]$updateState.UpdateKind
        $state.UpdateStatus = [string]$updateState.UpdateStatus
        $state.PendingUpdate = [bool]$updateState.PendingUpdate
        $state.CanFastForward = [bool]$updateState.CanFastForward
        $state.IsAhead = [bool]$updateState.IsAhead
        $state.UpdateStrategy = if ([bool]$state.PendingUpdate) { '' } else { 'None' }
    }

    $setupSteps = @(
        [pscustomobject]@{
            Name = 'Authenticate with Azure DevOps'
            HelpDocRelativePath = 'docs/setup/automated-setup.md#before-you-start'
            LockAfterCompletion = $true
            Summary = {
                if ($script:AzDoSharedRepositoryOnlySetup.Authenticated) { 'Signed in to Azure DevOps' } else { 'Not signed in' }
            }
            Action = {
                $setup = $script:AzDoSharedRepositoryOnlySetup
                $authentication = Initialize-AzDoAuthentication -TenantId $setup.TenantId -PreferredUsername $setup.PreferredUsername
                $script:adoAuthResult = $authentication.AuthResult
                $script:adoAccessToken = $authentication.AccessToken
                $script:secureToken = $authentication.SecureToken
                $setup.Authenticated = $true
            }
            IsComplete = { [bool]$script:AzDoSharedRepositoryOnlySetup.Authenticated }
        },
        [pscustomobject]@{
            Name = 'Select Azure DevOps organization'
            HelpDocRelativePath = 'docs/setup/azdo-organisation-requirements.md'
            Summary = {
                $organization = [string]$script:AzDoSharedRepositoryOnlySetup.State.Organization
                if ([string]::IsNullOrWhiteSpace($organization)) { 'Not selected' } else { $organization }
            }
            Action = {
                $setup = $script:AzDoSharedRepositoryOnlySetup
                $organization = Initialize-AzDoOrganization -OrganizationName $setup.OrganizationName
                if (-not $organization) { Request-SetupWizardBack }
                $setup.State.Organization = [string]$organization.Name
                $script:orgName = [string]$organization.Name
                $script:orgUri = [string]$organization.Uri
            }
            IsComplete = { -not [string]::IsNullOrWhiteSpace([string]$script:AzDoSharedRepositoryOnlySetup.State.Organization) }
        },
        [pscustomobject]@{
            Name = 'Select project and shared repository'
            HelpDocRelativePath = 'docs/usage/shared-repository.md#update-a-shared-repository-only'
            Summary = {
                $state = $script:AzDoSharedRepositoryOnlySetup.State
                if ([string]::IsNullOrWhiteSpace([string]$state.Name)) { 'Not selected' }
                elseif (-not [string]::IsNullOrWhiteSpace([string]$state.TargetReference)) {
                    "$($state.ProjectName)/$($state.Name) ($($state.Ref)) <- $($state.UpstreamRepository) ($($state.TargetReference))"
                }
                else { "$($state.ProjectName)/$($state.Name) ($($state.Ref))" }
            }
            Action = {
                $setup = $script:AzDoSharedRepositoryOnlySetup
                $projects = @(Invoke-WithSpectreStatus -Status 'Retrieving Azure DevOps projects...' -ScriptBlock { Get-VSTeamProject })
                if ($projects.Count -eq 0) {
                    throw 'Shared repository setup requires an existing Azure DevOps project.'
                }
                $projectNames = @($projects | ForEach-Object { [string]$_.Name })
                $selectedProject = $null
                if (-not [string]::IsNullOrWhiteSpace([string]$setup.ProjectName)) {
                    $selectedProject = $projects | Where-Object { [string]$_.Name -ieq [string]$setup.ProjectName } | Select-Object -First 1
                    if ($null -eq $selectedProject) {
                        throw "Project '$($setup.ProjectName)' is not accessible with the authenticated account or does not exist."
                    }
                }
                else {
                    $index = Select-FromMenu `
                        -Title 'Select the Azure DevOps project that contains the shared repository' `
                        -Items $projectNames `
                        -PromptGuidanceLines @('Choose the existing project that hosts the shared ALM4Dataverse repository.') `
                        -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#update-a-shared-repository-only' `
                        -PromptGuidanceRef $setup.Reference
                    if ($null -eq $index) { Request-SetupWizardBack }
                    $selectedProject = $projects[$index]
                }
                $preferredRepository = [string]$setup.PreferredSharedRepositoryName
                $repo = Select-AzDoSharedRepository `
                    -ProjectName ([string]$selectedProject.Name) `
                    -PreferredRepositoryName $preferredRepository `
                    -UsePreferredIfAvailable:(-not [string]::IsNullOrWhiteSpace($preferredRepository)) `
                    -ExistingOnly
                $name = [string](Get-OptionalObjectPropertyValue -InputObject $repo -PropertyName 'Name')
                if ([string]::IsNullOrWhiteSpace($name)) { throw 'Shared repository selection did not return a repository name.' }
                $defaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $repo -PropertyName 'defaultBranch')
                $ref = if (
                    -not [string]::IsNullOrWhiteSpace($preferredRepository) -and
                    $name -ieq $preferredRepository -and
                    -not [string]::IsNullOrWhiteSpace([string]$setup.PreferredSharedRepositoryRef)
                ) {
                    [string]$setup.PreferredSharedRepositoryRef
                }
                elseif (-not [string]::IsNullOrWhiteSpace($defaultBranch)) {
                    ConvertFrom-GitRefToBranchName -Ref $defaultBranch
                }
                else { 'main' }
                $state = $setup.State
                $state.ProjectName = [string]$selectedProject.Name
                $state.Repository = $repo
                $state.Name = $name
                $state.Ref = $ref
                $state.UpdateKind = 'Unknown'
                $state.UpdateStatus = ''
                $state.PendingUpdate = $false
                $state.UpdateStrategy = ''
                $state.CreateBackup = $false
                $state.BackupChoiceConfirmed = $false
                $state.Changed = $false
                $state.BackupBranchCreated = $false
                $state.BackupBranchName = ''
                $state.BackupSourceBranch = ''
                $setup.ProjectName = [string]$selectedProject.Name

                $token = if ($script:adoAccessToken -and $script:adoAccessToken.Token) { [string]$script:adoAccessToken.Token } else { '' }
                $localRepositoryRoot = if ($script:SetupRepositoryRoot) { [string]$script:SetupRepositoryRoot } else { '' }
                $metadata = Get-AzDoSharedRepositoryUpstreamMetadata `
                    -ProjectName ([string]$selectedProject.Name) `
                    -RepositoryId ([string](Get-OptionalObjectPropertyValue -InputObject $repo -PropertyName 'Id')) `
                    -AccessToken $token `
                    -OrganizationName ([string]$state.Organization) `
                    -OrganizationUri ([string]$script:orgUri) `
                    -LocalRepositoryRoot $localRepositoryRoot
                $detectedUpstream = ''
                foreach ($candidate in @(
                        [string]$env:UPSTREAM_REPOSITORY,
                        [string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'StateFileUpstreamRepository'),
                        [string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'LocalUpstreamRepository')
                    )) {
                    if (-not [string]::IsNullOrWhiteSpace($candidate)) { $detectedUpstream = $candidate; break }
                }
                $remoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $repo -PropertyName 'remoteUrl')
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
                        Get-AzDoSharedRepositoryHistoryUpstreamTag `
                            -RepositoryRemoteUrl $remoteUrl `
                            -UpstreamGitSource (ConvertTo-SharedRepositoryUpstreamGitSource -RepositoryFullName $upstreamRepository) `
                            -Releases $releaseList `
                            -AccessToken $token `
                            -UpstreamAccessToken ([string]$accessToken) `
                            -DefaultBranch $ref
                    } `
                    -AllowLoginToken `
                    -SelectionTitle "Select the upstream release to update '$name' to" `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#update-a-shared-repository-only' `
                    -PromptGuidanceRef $setup.Reference
                $setup.UpstreamRepository = [string]$selectedUpstream.UpstreamRepository
                $setup.UpstreamGitSource = [string]$selectedUpstream.UpstreamGitSource
                $setup.UpstreamAccessToken = [string]$selectedUpstream.UpstreamAccessToken
                $setup.TargetReference = [string]$selectedUpstream.TargetReference
                $setup.CurrentUpstreamRelease = [string]$selectedUpstream.CurrentRelease
                $setup.CurrentUpstreamReleaseSource = [string]$selectedUpstream.CurrentReleaseSource
                $setup.AvailableReleases = @($selectedUpstream.AvailableReleases)
                $state.UpstreamRepository = [string]$setup.UpstreamRepository
                $state.TargetReference = [string]$setup.TargetReference
                $state.CurrentUpstreamRelease = [string]$setup.CurrentUpstreamRelease
                $state.CurrentUpstreamReleaseSource = [string]$setup.CurrentUpstreamReleaseSource

                Set-Alm4DataverseDocumentationSource -Repository $name -Ref $ref
                & $setup.RefreshAssessment
            }
            IsComplete = { -not [string]::IsNullOrWhiteSpace([string]$script:AzDoSharedRepositoryOnlySetup.State.Name) }
        },
        [pscustomobject]@{
            Name = 'Assess shared repository update'
            HelpDocRelativePath = 'docs/usage/shared-repository.md#update-a-shared-repository-only'
            Summary = {
                $setup = $script:AzDoSharedRepositoryOnlySetup
                Get-AzDoSharedRepositoryUpdateSummary -RepositoryState $setup.State -Reference $setup.TargetReference
            }
            Action = {
                $setup = $script:AzDoSharedRepositoryOnlySetup
                & $setup.RefreshAssessment
                $state = $setup.State
                if ([string]$state.UpdateKind -eq 'Error') {
                    Write-Host $state.UpdateStatus -ForegroundColor Red
                    Request-SetupWizardBack
                }
                Write-Section -Message 'Shared repository update assessment'
                Show-KeyValueSummaryTable -Heading 'Shared repository assessment' -Values ([ordered]@{
                    'Azure DevOps project' = [string]$state.ProjectName
                    'Shared repository'    = [string]$state.Name
                    'Shared branch'        = [string]$state.Ref
                    'Upstream repository'  = [string]$setup.UpstreamRepository
                    'Template source'      = [string]$setup.UpstreamGitSource
                    'Current upstream release' = if (-not [string]::IsNullOrWhiteSpace([string]$setup.CurrentUpstreamRelease)) { "$($setup.CurrentUpstreamRelease) ($(Get-SharedRepositoryCurrentReleaseSourceText -Source ([string]$setup.CurrentUpstreamReleaseSource)))" } else { 'Unknown' }
                    'Target version'       = [string]$setup.TargetReference
                    'Assessment'           = Get-AzDoSharedRepositoryUpdateSummary -RepositoryState $state -Reference $setup.TargetReference
                    'Status'               = [string]$state.UpdateStatus
                })
            }
            IsComplete = {
                $updateKind = [string]$script:AzDoSharedRepositoryOnlySetup.State.UpdateKind
                -not [string]::IsNullOrWhiteSpace([string]$script:AzDoSharedRepositoryOnlySetup.State.Name) -and
                $updateKind -notin @('Unknown', 'Error')
            }
        },
        [pscustomobject]@{
            Name = 'Define shared repository update strategy'
            HelpDocRelativePath = 'docs/usage/shared-repository.md#choose-an-update-strategy'
            Summary = {
                $setup = $script:AzDoSharedRepositoryOnlySetup
                Get-AzDoSharedRepositoryUpdateSummary -RepositoryState $setup.State -Reference $setup.TargetReference
            }
            Action = {
                $setup = $script:AzDoSharedRepositoryOnlySetup
                $state = $setup.State
                $state.UpdateStrategy = ''
                $state.CreateBackup = $false
                $state.BackupChoiceConfirmed = $false
                & $setup.RefreshAssessment
                $updateKind = [string]$state.UpdateKind
                $targetReference = [string]$setup.TargetReference
                if ($updateKind -eq 'Error') {
                    Write-Host $state.UpdateStatus -ForegroundColor Red
                    Request-SetupWizardBack
                }
                if (-not [bool]$state.PendingUpdate) {
                    $state.UpdateStrategy = 'None'
                    Write-Host "Shared repository: $($state.UpdateStatus)" -ForegroundColor Green
                    return
                }
                $repositoryName = [string]$state.Name
                $menuItems = switch ($updateKind) {
                    'Seed' {
                        @(
                            "Seed '$repositoryName' from '$targetReference'"
                            "Leave '$repositoryName' empty"
                        )
                    }
                    'FastForward' {
                        @(
                            "Fast-forward '$repositoryName' to '$targetReference'"
                            "Leave '$repositoryName' unchanged"
                        )
                    }
                    default {
                        @(
                            "Rebase '$repositoryName' onto '$targetReference'"
                            "Reset '$repositoryName' to '$targetReference' (force push)"
                            "Leave '$repositoryName' unchanged"
                        )
                    }
                }
                $strategies = switch ($updateKind) {
                    'Seed' { @('Seed', 'LeaveUnchanged') }
                    'FastForward' { @('FastForward', 'LeaveUnchanged') }
                    default { @('Rebase', 'Reset', 'LeaveUnchanged') }
                }
                $selection = Select-FromMenu `
                    -Title "Choose how to update shared repository '$repositoryName'" `
                    -Items $menuItems `
                    -PromptGuidanceLines @(
                        "The repository differs from upstream release '$targetReference' in $($setup.UpstreamRepository).",
                        'Rebase preserves local commits, reset force-aligns to the source ref, and leave keeps the current history.',
                        'The selected update runs when you choose Apply.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                    -PromptGuidanceRef $targetReference
                if ($null -eq $selection) { Request-SetupWizardBack }
                $selectedStrategy = [string]$strategies[$selection]
                $createBackup = $false
                $backupChoiceConfirmed = $false
                if ($selectedStrategy -in @('Rebase', 'Reset') -and $updateKind -notin @('UpToDate', 'Ahead')) {
                    $defaultBranchRef = [string](Get-OptionalObjectPropertyValue -InputObject $state.Repository -PropertyName 'defaultBranch')
                    $backupSourceBranch = if (-not [string]::IsNullOrWhiteSpace($defaultBranchRef)) {
                        ConvertFrom-GitRefToBranchName -Ref $defaultBranchRef
                    }
                    else {
                        [string]$state.Ref
                    }
                    if ([string]::IsNullOrWhiteSpace($backupSourceBranch)) {
                        $backupSourceBranch = 'main'
                    }
                    $createBackup = Confirm-AzDoSharedRepositoryBackup `
                        -RepositoryName $repositoryName `
                        -DefaultBranch $backupSourceBranch `
                        -UpdateStrategy $selectedStrategy `
                        -DocumentationRelativePath 'docs/usage/shared-repository.md#choose-an-update-strategy' `
                        -DocumentationRef $targetReference
                    $backupChoiceConfirmed = $true
                }
                $state.UpdateStrategy = $selectedStrategy
                $state.CreateBackup = $createBackup
                $state.BackupChoiceConfirmed = $backupChoiceConfirmed
                Write-Host "Shared repository update strategy: $(Get-AzDoSharedRepositoryUpdateSummary -RepositoryState $state -Reference $targetReference)." -ForegroundColor Green
            }
            IsComplete = {
                $state = $script:AzDoSharedRepositoryOnlySetup.State
                -not [string]::IsNullOrWhiteSpace([string]$state.Name) -and
                [string]$state.UpdateKind -notin @('Unknown', 'Error') -and (
                    -not [bool]$state.PendingUpdate -or
                    -not [string]::IsNullOrWhiteSpace([string]$state.UpdateStrategy)
                )
            }
        }
    )

    $previewAction = {
        $setup = $script:AzDoSharedRepositoryOnlySetup
        $state = $setup.State
        if ([string]$state.UpdateKind -eq 'Error') {
            Write-Host $state.UpdateStatus -ForegroundColor Red
            return $false
        }
        $strategy = if ([string]::IsNullOrWhiteSpace([string]$state.UpdateStrategy)) { 'None' } else { [string]$state.UpdateStrategy }
        $targetReference = [string]$setup.TargetReference
        $planAction = if ([bool]$state.PendingUpdate -and $strategy -notin @('None', 'LeaveUnchanged')) {
            switch ($strategy) {
                'Seed' { "Seed '$($state.Name)' from '$targetReference'" }
                'FastForward' { "Fast-forward '$($state.Name)' to '$targetReference'" }
                'Rebase' { "Rebase '$($state.Name)' onto '$targetReference'" }
                'Reset' { "Reset '$($state.Name)' to '$targetReference'" }
            }
        }
        else { 'No repository update required' }
        Write-Section -Message 'Preview shared repository update'
        Show-KeyValueSummaryTable -Heading 'Shared repository update plan' -Values ([ordered]@{
            'Azure DevOps project' = [string]$state.ProjectName
            'Shared repository'    = [string]$state.Name
            'Shared branch'        = [string]$state.Ref
            'Upstream repository'  = [string]$setup.UpstreamRepository
            'Template source'      = [string]$setup.UpstreamGitSource
            'Current upstream release' = if (-not [string]::IsNullOrWhiteSpace([string]$setup.CurrentUpstreamRelease)) { "$($setup.CurrentUpstreamRelease) ($(Get-SharedRepositoryCurrentReleaseSourceText -Source ([string]$setup.CurrentUpstreamReleaseSource)))" } else { 'Unknown' }
            'Target version'       = $targetReference
            'Assessment'           = Get-AzDoSharedRepositoryUpdateSummary -RepositoryState $state -Reference $targetReference
            'Strategy'             = $strategy
            'Backup branch'        = if ([bool]$state.CreateBackup) { 'Create before rewriting history' } else { 'None' }
            'Planned change'       = $planAction
        })
        return $true
    }

    $applyAction = {
        $setup = $script:AzDoSharedRepositoryOnlySetup
        $state = $setup.State
        $targetReference = [string]$setup.TargetReference
        $strategy = if ([string]::IsNullOrWhiteSpace([string]$state.UpdateStrategy)) { 'None' } else { [string]$state.UpdateStrategy }
        $shouldUpdate = [bool]$state.PendingUpdate -and $strategy -notin @('None', 'LeaveUnchanged')
        if ($shouldUpdate -and $strategy -in @('Rebase', 'Reset') -and -not [bool]$state.BackupChoiceConfirmed) {
            throw "A backup decision must be confirmed before rewriting shared repository '$($state.Name)' with strategy '$strategy'. Reopen setup and choose the update strategy again."
        }
        if ($shouldUpdate) {
            Write-Section -Message "Updating shared repository '$($state.Name)'"
            $token = if ($script:adoAccessToken -and $script:adoAccessToken.Token) { [string]$script:adoAccessToken.Token } else { '' }
            $remoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $state.Repository -PropertyName 'remoteUrl')
            $syncResult = Invoke-AzDoSharedRepositorySync `
                -ProjectName ([string]$state.ProjectName) `
                -RepositoryId ([string](Get-OptionalObjectPropertyValue -InputObject $state.Repository -PropertyName 'Id')) `
                -RepositoryName ([string]$state.Name) `
                -RepositoryRemoteUrl $remoteUrl `
                -UpstreamGitSource ([string]$setup.UpstreamGitSource) `
                -Reference $targetReference `
                -AccessToken $token `
                -UpdateStrategy $strategy `
                -CreateBackup ([bool]$state.CreateBackup) `
                -UpstreamAccessToken ([string]$setup.UpstreamAccessToken)
            $state.UpdateKind = [string]$syncResult.UpdateKind
            $state.UpdateStatus = [string]$syncResult.UpdateStatus
            $state.PendingUpdate = [bool]$syncResult.PendingUpdate
            $state.Changed = [bool]$syncResult.Changed
            $state.BackupBranchCreated = [bool](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupBranchCreated')
            $state.BackupBranchName = [string](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupBranchName')
            $state.BackupSourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $syncResult -PropertyName 'BackupSourceBranch')
        }
        return [pscustomobject]@{
            Organization        = [string]$state.Organization
            ProjectName         = [string]$state.ProjectName
            SharedRepository    = [string]$state.Name
            SharedBranch        = [string]$state.Ref
            UpstreamRepository  = [string]$setup.UpstreamRepository
            TemplateSource      = [string]$setup.UpstreamGitSource
            TargetVersion       = $targetReference
            CurrentUpstreamRelease = [string]$setup.CurrentUpstreamRelease
            UpdateKind          = [string]$state.UpdateKind
            UpdateStatus        = [string]$state.UpdateStatus
            Strategy            = $strategy
            Changed             = [bool]$state.Changed
            BackupBranchCreated = [bool]$state.BackupBranchCreated
            BackupBranchName    = [string]$state.BackupBranchName
        }
    }

    try {
        $result = Invoke-SetupWizard `
            -Title 'Azure DevOps shared repository setup' `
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

    $projectName = [string]$result.ProjectName
    $repositoryName = [string]$result.SharedRepository
    Set-Alm4DataverseDocumentationSource -Repository $repositoryName -Ref ([string]$result.SharedBranch)
    $updatedText = if ([bool]$result.Changed) { "Updated with '$($result.Strategy)'" } elseif ([string]$result.Strategy -eq 'LeaveUnchanged') { 'Left unchanged by request' } else { 'No update required' }
    $backupText = if ([bool]$result.BackupBranchCreated -and -not [string]::IsNullOrWhiteSpace([string]$result.BackupBranchName)) { [string]$result.BackupBranchName } else { 'None' }
    Show-SetupCompletionScreen `
        -Heading 'Shared repository setup completed successfully!' `
        -AccessLabel 'Open the shared repository' `
        -AccessUrl "https://dev.azure.com/$([uri]::EscapeDataString([string]$result.Organization))/$([uri]::EscapeDataString($projectName))/_git/$([uri]::EscapeDataString($repositoryName))" `
        -SummaryValues ([ordered]@{
            'Azure DevOps project'   = $projectName
            'Shared repository'      = $repositoryName
            'Shared branch'          = [string]$result.SharedBranch
            'Upstream repository'    = [string]$result.UpstreamRepository
            'Template source'        = [string]$result.TemplateSource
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

function Invoke-AzDoSharedRepositoryCreateOnlySetup {
    <#
    .SYNOPSIS
        Runs guided setup that creates and seeds one Azure Repos shared repository without an application repository.
    .DESCRIPTION
        Authenticates with Azure DevOps, selects or creates a project, chooses the new
        shared repository name, previews the planned creation, and creates and seeds
        the repository from the configured template source only after Apply is
        confirmed. The completion screen explains how consuming repositories adopt the
        new shared repository.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$Reference,
        [Parameter()][string]$PreferredSharedRepositoryName = '',
        [Parameter()][string]$PreferredUpstreamRepository = '',
        [Parameter()][string]$PreferredUpstreamRef = '',
        [Parameter()][string]$OrganizationName = '',
        [Parameter()][string]$ProjectName = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][string]$PreferredUsername = '',
        [Parameter()][switch]$WebMode
    )

    $defaultRepositoryName = if (-not [string]::IsNullOrWhiteSpace($PreferredSharedRepositoryName)) { $PreferredSharedRepositoryName } else { 'ALM4Dataverse' }
    $defaultUpstreamFullName = 'ALM4Dataverse/ALM4Dataverse'
    try {
        $defaultUpstreamFullName = ConvertTo-SharedRepositoryUpstreamRepositoryName -Value $UpstreamGitSource -Default $defaultUpstreamFullName
    }
    catch {
        Write-Verbose "Could not derive a GitHub upstream repository name from '$UpstreamGitSource'; using '$defaultUpstreamFullName'."
    }
    $script:AzDoSharedRepositoryCreateSetup = @{
        UpstreamGitSource              = $UpstreamGitSource
        DefaultUpstreamGitSource       = $UpstreamGitSource
        DefaultUpstreamFullName        = $defaultUpstreamFullName
        UpstreamRepository             = $defaultUpstreamFullName
        UpstreamAccessToken            = ''
        Reference                      = $Reference
        TargetReference                = $Reference
        CurrentUpstreamRelease         = ''
        CurrentUpstreamReleaseSource   = ''
        PreferredSharedRepositoryName  = $PreferredSharedRepositoryName
        PreferredUpstreamRepository    = $PreferredUpstreamRepository
        PreferredUpstreamRef           = $PreferredUpstreamRef
        OrganizationName               = $OrganizationName
        ProjectName                    = $ProjectName
        TenantId                       = $TenantId
        PreferredUsername              = $PreferredUsername
        WebMode                        = [bool]$WebMode
        Authenticated                  = $false
        State                          = [ordered]@{
            Organization                 = ''
            ProjectName                  = ''
            ProjectCreatedDuringSetup    = $false
            RepositoryName               = $defaultRepositoryName
            Repository                   = ''
            DefaultBranch                = 'main'
            Created                      = $false
            Changed                      = $false
            UpdateStatus                 = ''
        }
    }

    $script:AzDoSharedRepositoryCreateSetup.RefreshState = {
        $setup = $script:AzDoSharedRepositoryCreateSetup
        $state = $setup.State
        if ([string]::IsNullOrWhiteSpace([string]$state.ProjectName) -or [string]::IsNullOrWhiteSpace([string]$state.RepositoryName)) {
            $state.Repository = ''
            return
        }
        $state.Repository = "$($state.ProjectName)/$($state.RepositoryName)"
    }

    $setupSteps = @(
        [pscustomobject]@{
            Name = 'Authenticate with Azure DevOps'
            HelpDocRelativePath = 'docs/setup/automated-setup.md#before-you-start'
            LockAfterCompletion = $true
            Summary = {
                if ($script:AzDoSharedRepositoryCreateSetup.Authenticated) { 'Signed in to Azure DevOps' } else { 'Not signed in' }
            }
            Action = {
                $setup = $script:AzDoSharedRepositoryCreateSetup
                $authentication = Initialize-AzDoAuthentication -TenantId $setup.TenantId -PreferredUsername $setup.PreferredUsername
                $script:adoAuthResult = $authentication.AuthResult
                $script:adoAccessToken = $authentication.AccessToken
                $script:secureToken = $authentication.SecureToken
                $setup.Authenticated = $true
            }
            IsComplete = { [bool]$script:AzDoSharedRepositoryCreateSetup.Authenticated }
        },
        [pscustomobject]@{
            Name = 'Select Azure DevOps organization'
            HelpDocRelativePath = 'docs/setup/azdo-organisation-requirements.md'
            Summary = {
                $organization = [string]$script:AzDoSharedRepositoryCreateSetup.State.Organization
                if ([string]::IsNullOrWhiteSpace($organization)) { 'Not selected' } else { $organization }
            }
            Action = {
                $setup = $script:AzDoSharedRepositoryCreateSetup
                $organization = Initialize-AzDoOrganization -OrganizationName $setup.OrganizationName
                if (-not $organization) { Request-SetupWizardBack }
                $setup.State.Organization = [string]$organization.Name
                $script:orgName = [string]$organization.Name
                $script:orgUri = [string]$organization.Uri
            }
            IsComplete = { -not [string]::IsNullOrWhiteSpace([string]$script:AzDoSharedRepositoryCreateSetup.State.Organization) }
        },
        [pscustomobject]@{
            Name = 'Configure new shared repository'
            HelpDocRelativePath = 'docs/usage/shared-repository.md#create-a-shared-repository-only'
            Summary = {
                $state = $script:AzDoSharedRepositoryCreateSetup.State
                if ([string]::IsNullOrWhiteSpace([string]$state.Repository)) { 'Not configured' } else { "$($state.Repository) (new)" }
            }
            Action = {
                $setup = $script:AzDoSharedRepositoryCreateSetup
                $state = $setup.State
                $projects = @(Invoke-WithSpectreStatus -Status 'Retrieving Azure DevOps projects...' -ScriptBlock { Get-VSTeamProject })
                $projectNames = @($projects | ForEach-Object { [string]$_.Name })
                $createProjectLabel = 'Create a new project'
                while ($projectNames -contains $createProjectLabel) { $createProjectLabel += ' (new)' }
                $selectedProjectName = ''
                $createNewProject = $false
                if (-not [string]::IsNullOrWhiteSpace([string]$setup.ProjectName)) {
                    $matchingProject = @($projectNames | Where-Object { $_ -ieq [string]$setup.ProjectName })
                    if ($matchingProject.Count -eq 0) {
                        throw "Project '$($setup.ProjectName)' is not accessible with the authenticated account or does not exist."
                    }
                    $selectedProjectName = $matchingProject[0]
                }
                else {
                    $menuItems = @($projectNames + @($createProjectLabel))
                    $index = Select-FromMenu `
                        -Title 'Select the Azure DevOps project that will host the shared repository' `
                        -Items $menuItems `
                        -ActionItems @($createProjectLabel) `
                        -PromptGuidanceLines @(
                            'Choose the existing project that should host the shared ALM4Dataverse repository.',
                            'Use Create a new project only when no existing project should own the shared repository.'
                        ) `
                        -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository-only' `
                        -PromptGuidanceRef $setup.Reference
                    if ($null -eq $index) { Request-SetupWizardBack }
                    if ($index -eq ($menuItems.Count - 1)) { $createNewProject = $true }
                    else { $selectedProjectName = $projectNames[$index] }
                }
                if ($createNewProject) {
                    $newProjectName = ([string](Read-TextWithDefault -Prompt 'Enter the name for the new Azure DevOps project')).Trim()
                    if ([string]::IsNullOrWhiteSpace($newProjectName)) { throw 'Azure DevOps project name cannot be empty.' }
                    $createdProject = New-AzDoProject -Organization $script:orgName -ProjectName $newProjectName -Visibility private
                    if (-not $createdProject) { throw "Project creation for '$newProjectName' did not return a project." }
                    $selectedProjectName = if ($createdProject.name) { [string]$createdProject.name } else { $newProjectName }
                    $state.ProjectCreatedDuringSetup = $true
                    Write-Host "Created and selected project: $selectedProjectName"
                }
                else {
                    $state.ProjectCreatedDuringSetup = $false
                    Write-Host "Selected project: $selectedProjectName"
                }
                $existingRepositories = @(Invoke-WithSpectreStatus -Status "Checking repositories in project '$selectedProjectName'..." -ScriptBlock { Get-VSTeamGitRepository -ProjectName $selectedProjectName })
                $defaultName = if ([string]::IsNullOrWhiteSpace([string]$state.RepositoryName)) { 'ALM4Dataverse' } else { [string]$state.RepositoryName }
                while ($true) {
                    $repositoryName = ([string](Read-TextWithDefault -Prompt 'Enter the name for the new shared repository' -DefaultValue $defaultName)).Trim()
                    if ([string]::IsNullOrWhiteSpace($repositoryName)) {
                        Write-Warning 'Repository name cannot be empty.'
                        continue
                    }
                    $conflict = @($existingRepositories | Where-Object {
                            $_ -and ([string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Name') -ieq $repositoryName)
                        })
                    if ($conflict.Count -gt 0) {
                        throw "Shared repository '$repositoryName' already exists in project '$selectedProjectName'. Use Update a shared repository only to use it, or choose a different name."
                    }
                    break
                }
                $state.ProjectName = $selectedProjectName
                $state.RepositoryName = $repositoryName
                & $setup.RefreshState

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
                    -SelectionTitle "Select the upstream release to seed '$repositoryName' from" `
                    -PromptGuidanceDocRelativePath 'docs/usage/shared-repository.md#create-a-shared-repository-only' `
                    -PromptGuidanceRef $setup.Reference
                $setup.UpstreamRepository = [string]$selectedUpstream.UpstreamRepository
                $setup.UpstreamGitSource = [string]$selectedUpstream.UpstreamGitSource
                $setup.UpstreamAccessToken = [string]$selectedUpstream.UpstreamAccessToken
                $setup.TargetReference = [string]$selectedUpstream.TargetReference
                $setup.CurrentUpstreamRelease = [string]$selectedUpstream.CurrentRelease
                $setup.CurrentUpstreamReleaseSource = [string]$selectedUpstream.CurrentReleaseSource
                Set-Alm4DataverseDocumentationSource -Repository ([string]$state.RepositoryName) -Ref ([string]$setup.TargetReference)
            }
            IsComplete = {
                $state = $script:AzDoSharedRepositoryCreateSetup.State
                -not [string]::IsNullOrWhiteSpace([string]$state.ProjectName) -and
                -not [string]::IsNullOrWhiteSpace([string]$state.RepositoryName)
            }
        }
    )

    $previewAction = {
        $setup = $script:AzDoSharedRepositoryCreateSetup
        $state = $setup.State
        $targetReference = [string]$setup.TargetReference
        $plannedChange = if ([bool]$state.ProjectCreatedDuringSetup) {
            "Project '$($state.ProjectName)' was created during selection. Create repository '$($state.RepositoryName)' and seed '$($state.DefaultBranch)' from '$targetReference'."
        }
        else {
            "Create repository '$($state.RepositoryName)' in project '$($state.ProjectName)' and seed '$($state.DefaultBranch)' from '$targetReference'."
        }
        Write-Section -Message 'Preview shared repository creation'
        Show-KeyValueSummaryTable -Heading 'Shared repository creation plan' -Values ([ordered]@{
            'Azure DevOps organization' = [string]$state.Organization
            'Azure DevOps project'      = [string]$state.ProjectName
            'Shared repository'         = [string]$state.RepositoryName
            'Shared branch'             = [string]$state.DefaultBranch
            'Upstream repository'       = [string]$setup.UpstreamRepository
            'Template source'           = [string]$setup.UpstreamGitSource
            'Target version'            = $targetReference
            'Planned change'            = $plannedChange
        })
        return $true
    }

    $applyAction = {
        $setup = $script:AzDoSharedRepositoryCreateSetup
        $state = $setup.State
        Write-Section -Message "Creating shared repository '$($state.RepositoryName)'"
        $created = Add-VSTeamGitRepository -ProjectName ([string]$state.ProjectName) -Name ([string]$state.RepositoryName)
        $repositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $created -PropertyName 'Id')
        if ([string]::IsNullOrWhiteSpace($repositoryId)) {
            throw "Failed to create shared repository '$($state.RepositoryName)' in project '$($state.ProjectName)'."
        }
        $remoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $created -PropertyName 'remoteUrl')
        if ([string]::IsNullOrWhiteSpace($remoteUrl)) {
            $remoteUrl = "https://dev.azure.com/$([uri]::EscapeDataString([string]$state.Organization))/$([uri]::EscapeDataString([string]$state.ProjectName))/_git/$([uri]::EscapeDataString([string]$state.RepositoryName))"
        }
        $token = if ($script:adoAccessToken -and $script:adoAccessToken.Token) { [string]$script:adoAccessToken.Token } else { '' }
        $syncResult = Invoke-AzDoSharedRepositorySync `
            -ProjectName ([string]$state.ProjectName) `
            -RepositoryId $repositoryId `
            -RepositoryName ([string]$state.RepositoryName) `
            -RepositoryRemoteUrl $remoteUrl `
            -UpstreamGitSource ([string]$setup.UpstreamGitSource) `
            -Reference ([string]$setup.TargetReference) `
            -AccessToken $token `
            -UpdateStrategy 'Seed' `
            -UpstreamAccessToken ([string]$setup.UpstreamAccessToken)
        $state.Created = $true
        $state.Changed = [bool]$syncResult.Changed
        $state.UpdateStatus = "Created and seeded from '$($setup.TargetReference)'."
        return [pscustomobject]@{
            Organization     = [string]$state.Organization
            ProjectName      = [string]$state.ProjectName
            SharedRepository = [string]$state.RepositoryName
            SharedBranch     = [string]$state.DefaultBranch
            UpstreamRepository = [string]$setup.UpstreamRepository
            TemplateSource   = [string]$setup.UpstreamGitSource
            TargetVersion    = [string]$setup.TargetReference
            UpdateStatus     = [string]$state.UpdateStatus
            Strategy         = 'Seed'
            Changed          = [bool]$state.Changed
            Created          = [bool]$state.Created
        }
    }

    try {
        $result = Invoke-SetupWizard `
            -Title 'Azure DevOps shared repository creation' `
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

    $state = $script:AzDoSharedRepositoryCreateSetup.State
    Set-Alm4DataverseDocumentationSource -Repository ([string]$state.RepositoryName) -Ref ([string]$script:AzDoSharedRepositoryCreateSetup.TargetReference)
    Show-SetupCompletionScreen `
        -Heading 'Shared repository created successfully!' `
        -AccessLabel 'Open the shared repository' `
        -AccessUrl "https://dev.azure.com/$([uri]::EscapeDataString([string]$state.Organization))/$([uri]::EscapeDataString([string]$state.ProjectName))/_git/$([uri]::EscapeDataString([string]$state.RepositoryName))" `
        -SummaryValues ([ordered]@{
            'Azure DevOps organization' = [string]$state.Organization
            'Azure DevOps project'      = [string]$state.ProjectName
            'Shared repository'         = [string]$state.RepositoryName
            'Shared branch'             = [string]$result.SharedBranch
            'Upstream repository'       = [string]$result.UpstreamRepository
            'Template source'           = [string]$result.TemplateSource
            'Target version'            = [string]$result.TargetVersion
            'Shared repository state'   = [string]$result.UpdateStatus
        }) `
        -NextStepGuidance @(Get-SetupSharedRepositoryCreatedGuidance) `
        -NextStepLinks @(
            @{ Label = 'Update the applications that use this copy'; Detail = 'An application on a fixed version does not change until you update it.'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/updating.md#update-an-application') },
            @{ Label = 'Keep this copy up to date'; Url = (Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/shared-repository.md#keep-a-shared-copy-up-to-date') }
        )
    return $result
}
