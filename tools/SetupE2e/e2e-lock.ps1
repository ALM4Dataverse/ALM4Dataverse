#Requires -Version 7.0
<#
.SYNOPSIS
    Coordinates exclusive access to shared setup end-to-end test resources.
.DESCRIPTION
    Stores one lease per shared resource set as an annotated tag
    refs/tags/e2e-lock-<name> in a GitHub coordination repository. Creating the ref
    is atomic, so two runs cannot acquire the same resource set; the second fails
    with the current holder details or waits when configured. Leases include the
    owning PR, branch, commit, scenario and acquisition/expiry time. Expired leases
    are advisory only: verify the test resources before clearing an abandoned
    lease rather than allowing automatic takeover.

    Dot-source this file for the helper functions or invoke it directly with
    -Status, -Release or -ForceRelease for a shared resource set.
.PARAMETER Repository
    GitHub owner/repository holding the lease tag.
.PARAMETER Name
    Resource set name. Defaults to shared.
.PARAMETER Status
    Prints the current holder or reports that the resource set is available.
.PARAMETER Release
    Releases the lock when LeaseId matches the current holder.
.PARAMETER LeaseId
    Lease ID returned by the harness for -Release.
.PARAMETER ForceRelease
    Removes the current holder without matching a run lease after verifying the shared resources.
#>
[CmdletBinding()]
param(
    [Alias('Repository')][string]$E2eLockCliRepository,
    [Alias('Name')][string]$E2eLockCliName = 'shared',
    [Alias('Status')][switch]$E2eLockCliStatus,
    [Alias('Release')][switch]$E2eLockCliRelease,
    [Alias('LeaseId')][string]$E2eLockCliLeaseId,
    [Alias('ForceRelease')][switch]$E2eLockCliForceRelease
)

function Get-SetupE2eLockTagName {
    <#
    .SYNOPSIS
        Returns the deterministic tag name for a shared E2E resource set.
    .PARAMETER Name
        Resource set name containing letters, digits, dots, underscores or hyphens.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Name
    )

    if ([string]::IsNullOrWhiteSpace($Name) -or $Name -notmatch '^[A-Za-z0-9._-]+$') {
        throw "Invalid setup E2E lock name '$Name'. Use letters, digits, dots, underscores or hyphens."
    }
    return "e2e-lock-$Name"
}

function Invoke-SetupE2eGhApi {
    <#
    .SYNOPSIS
        Runs one GitHub CLI API request for the E2E lock implementation.
    .DESCRIPTION
        Returns the exit code and combined output so callers can inspect expected
        failures such as an absent or already existing lock ref. Non-allowed failures
        throw with the CLI output.
    .OUTPUTS
        PSCustomObject with ExitCode and Text.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [switch]$AllowFailure
    )

    $output = @(& gh @Arguments 2>&1)
    $exitCode = if (Test-Path variable:global:LASTEXITCODE) { [int]$global:LASTEXITCODE } else { 0 }
    $text = ($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine
    if ($exitCode -ne 0 -and -not $AllowFailure) {
        throw "GitHub API request '$($Arguments -join ' ')' failed with exit code $exitCode`: $text"
    }
    return [pscustomobject]@{ ExitCode = $exitCode; Text = $text }
}

function Get-SetupE2eLockRepositoryFromRemoteUrl {
    <#
    .SYNOPSIS
        Extracts owner/repository from a GitHub remote URL.
    .PARAMETER RemoteUrl
        Remote URL such as https://github.com/owner/repo.git or git@github.com:owner/repo.git.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RemoteUrl
    )

    $trimmed = $RemoteUrl.Trim()
    if ($trimmed -match 'github\.com[:/](?<owner>[^/\s]+)/(?<name>[^/\s]+?)(?:\.git)?/?$') {
        return "$($Matches.owner)/$($Matches.name)"
    }
    throw "Cannot determine a GitHub owner/repository from '$RemoteUrl'. Set lock.repository in tools/SetupE2e/config.local.psd1."
}

function Get-SetupE2eLockOption {
    <#
    .SYNOPSIS
        Reads and validates lock settings from the E2E configuration.
    .DESCRIPTION
        An omitted lock section uses the checkout's GitHub origin repository and the
        shared resource-set name. A configured repository overrides the origin, so a
        fork or separate coordination repository can be selected.
    .OUTPUTS
        PSCustomObject with Repository, Name, LeaseMinutes, WaitSeconds and PollSeconds.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowNull()][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $lockConfig = if ($null -ne $Config -and $Config.Contains('lock')) { $Config['lock'] } else { @{} }
    if ($null -ne $lockConfig -and $lockConfig -isnot [System.Collections.IDictionary]) {
        throw "Setup E2E configuration 'lock' must be a hashtable."
    }
    if ($null -eq $lockConfig) {
        $lockConfig = @{}
    }

    $repository = if ($lockConfig.Contains('repository') -and -not [string]::IsNullOrWhiteSpace([string]$lockConfig['repository'])) {
        [string]$lockConfig['repository'] -replace '\s', ''
    }
    else {
        $remoteLines = @(& git -C $RepositoryRoot remote get-url origin 2>$null)
        $gitExitCode = if (Test-Path variable:global:LASTEXITCODE) { [int]$global:LASTEXITCODE } else { 0 }
        $remote = ($remoteLines | ForEach-Object { [string]$_ }) -join ''
        if ($gitExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($remote)) {
            throw "Cannot determine the GitHub origin repository for the setup E2E lock. Set lock.repository in config.local.psd1 or add a GitHub origin remote."
        }
        Get-SetupE2eLockRepositoryFromRemoteUrl -RemoteUrl $remote.Trim()
    }
    if ($repository -notmatch '^[^/\s]+/[^/\s]+$') {
        throw "Setup E2E lock repository '$repository' must be in owner/repository format."
    }

    $name = if ($lockConfig.Contains('name') -and -not [string]::IsNullOrWhiteSpace([string]$lockConfig['name'])) { [string]$lockConfig['name'] } else { 'shared' }
    [void](Get-SetupE2eLockTagName -Name $name)
    $leaseMinutes = if ($lockConfig.Contains('leaseMinutes')) { [int]$lockConfig['leaseMinutes'] } else { 120 }
    if ($leaseMinutes -lt 1) { throw "Setup E2E lock 'leaseMinutes' must be a positive integer." }
    $waitSeconds = if ($lockConfig.Contains('waitSeconds')) { [int]$lockConfig['waitSeconds'] } else { 0 }
    if ($waitSeconds -lt 0) { throw "Setup E2E lock 'waitSeconds' must be zero or a positive integer." }
    $pollSeconds = if ($lockConfig.Contains('pollSeconds')) { [int]$lockConfig['pollSeconds'] } else { 10 }
    if ($pollSeconds -lt 1) { throw "Setup E2E lock 'pollSeconds' must be a positive integer." }

    return [pscustomobject]@{
        Repository   = $repository
        Name         = $name
        LeaseMinutes = $leaseMinutes
        WaitSeconds  = $waitSeconds
        PollSeconds  = $pollSeconds
    }
}

function Get-SetupE2eLockRunInfo {
    <#
    .SYNOPSIS
        Collects the current checkout and operator identity for a lock lease.
    .DESCRIPTION
        Branch and commit identify the exact code being tested. The pull request
        comes from -PullRequestNumber or GITHUB_PR_NUMBER when present. The owner
        defaults to the current user and machine name so contention messages identify
        the active operator or agent host.
    .OUTPUTS
        PSCustomObject with Owner, Branch, Commit and PullRequestNumber.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [int]$PullRequestNumber = 0,
        [string]$Owner = ''
    )

    $branchLines = @(& git -C $RepositoryRoot rev-parse --abbrev-ref HEAD 2>$null)
    $branchExitCode = if (Test-Path variable:global:LASTEXITCODE) { [int]$global:LASTEXITCODE } else { 0 }
    $commitLines = @(& git -C $RepositoryRoot rev-parse HEAD 2>$null)
    $commitExitCode = if (Test-Path variable:global:LASTEXITCODE) { [int]$global:LASTEXITCODE } else { 0 }
    $branch = ($branchLines | ForEach-Object { [string]$_ }) -join ''
    $commit = ($commitLines | ForEach-Object { [string]$_ }) -join ''
    if ($branchExitCode -ne 0 -or $commitExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($branch) -or [string]::IsNullOrWhiteSpace($commit)) {
        throw "Setup E2E requires a Git checkout with a branch and commit for lock metadata. Repository root: $RepositoryRoot"
    }

    $leasePullRequest = if ($PullRequestNumber -gt 0) {
        $PullRequestNumber
    }
    elseif (-not [string]::IsNullOrWhiteSpace($env:GITHUB_PR_NUMBER) -and $env:GITHUB_PR_NUMBER -match '^\d+$') {
        [int]$env:GITHUB_PR_NUMBER
    }
    else {
        0
    }
    $leaseOwner = if (-not [string]::IsNullOrWhiteSpace($Owner)) {
        $Owner.Trim()
    }
    else {
        "$([Environment]::UserName)@$([Environment]::MachineName)"
    }

    return [pscustomobject]@{
        Owner              = $leaseOwner
        Branch             = $branch.Trim()
        Commit             = $commit.Trim()
        PullRequestNumber  = $leasePullRequest
    }
}

function Get-SetupE2eLock {
    <#
    .SYNOPSIS
        Reads the current lease for a shared E2E resource set.
    .DESCRIPTION
        Returns null when the coordination tag does not exist. A malformed lock tag
        throws instead of appearing available, so a corrupt lock cannot silently allow
        concurrent access to shared test resources.
    .OUTPUTS
        PSCustomObject describing the lock and lease, or null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Name
    )

    $tagName = Get-SetupE2eLockTagName -Name $Name
    $refResult = Invoke-SetupE2eGhApi -Arguments @('api', "repos/$Repository/git/ref/tags/$tagName") -AllowFailure
    if ($refResult.ExitCode -ne 0) {
        if ($refResult.Text -match 'HTTP 404|Not Found') {
            return $null
        }
        throw "Could not read setup E2E lock '$Name' in '$Repository': $($refResult.Text)"
    }
    try {
        $ref = $refResult.Text | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Setup E2E lock reference '$tagName' in '$Repository' returned unreadable metadata: $($_.Exception.Message)"
    }
    if ($null -eq $ref.object -or [string]$ref.object.type -ne 'tag' -or [string]::IsNullOrWhiteSpace([string]$ref.object.sha)) {
        throw "Setup E2E lock '$Name' in '$Repository' is not an annotated tag lease. Inspect refs/tags/$tagName and force-release only after verifying no run is active."
    }

    $tagResult = Invoke-SetupE2eGhApi -Arguments @('api', "repos/$Repository/git/tags/$($ref.object.sha)")
    try {
        $tag = $tagResult.Text | ConvertFrom-Json -ErrorAction Stop
        $lease = [string]$tag.message | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        throw "Setup E2E lock '$Name' in '$Repository' has unreadable lease metadata. Inspect refs/tags/$tagName and force-release only after verifying no run is active."
    }
    if ($null -eq $lease -or $null -eq $lease.PSObject.Properties['leaseId'] -or [string]::IsNullOrWhiteSpace([string]$lease.leaseId)) {
        throw "Setup E2E lock '$Name' in '$Repository' is missing leaseId metadata. Inspect refs/tags/$tagName and force-release only after verifying no run is active."
    }
    foreach ($requiredProperty in @('owner', 'branch', 'commit', 'scenario', 'acquiredAt', 'expiresAt', 'state')) {
        if ($null -eq $lease.PSObject.Properties[$requiredProperty]) {
            throw "Setup E2E lock '$Name' in '$Repository' is missing '$requiredProperty' metadata. Inspect refs/tags/$tagName and force-release only after verifying no run is active."
        }
    }

    return [pscustomobject]@{
        Repository    = $Repository
        Name          = $Name
        TagName       = $tagName
        RefObjectSha  = [string]$ref.object.sha
        Tag           = $tag
        Lease         = $lease
    }
}

function Format-SetupE2eLockHolder {
    <#
    .SYNOPSIS
        Formats an actionable contention or status message for a held lock.
    .PARAMETER Lock
        Lock object returned by Get-SetupE2eLock.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Lock
    )

    $lease = $Lock.Lease
    $pullRequest = if ($null -ne $lease.PSObject.Properties['pullRequest'] -and $null -ne $lease.pullRequest -and [string]$lease.pullRequest -ne '0') {
        "PR #$($lease.pullRequest)"
    }
    else {
        'no PR recorded'
    }
    $status = "Setup E2E lock '$($Lock.Name)' in '$($Lock.Repository)' is held by $pullRequest (owner: $($lease.owner); branch: $($lease.branch); commit: $($lease.commit); scenario: $($lease.scenario); acquired: $($lease.acquiredAt); expires: $($lease.expiresAt); state: $($lease.state))."
    return "$status Wait for that run to finish and resolve its lock. Release only a lease you received from your own run. If your run was abandoned, verify the shared test repositories and environments are clean, then release the lease with -Release -LeaseId or e2e-lock.ps1 -ForceRelease."
}

function Invoke-SetupE2eLock {
    <#
    .SYNOPSIS
        Acquires the exclusive lease for shared setup E2E resources.
    .DESCRIPTION
        Fails with holder details when another run holds the lease and no wait was
        configured. WaitSeconds polls with the configured interval. Creation uses a
        GitHub ref create request, so only one contender can win. The lease records
        the PR, branch, commit, scenario and expiry for status and force-release.
    .OUTPUTS
        PSCustomObject representing the acquired lease.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter()][string]$Scenario = '',
        [Parameter()][int]$PullRequestNumber = 0,
        [Parameter()][ValidateRange(1, 10080)][int]$LeaseMinutes = 120,
        [Parameter()][ValidateRange(0, 86400)][int]$WaitSeconds = 0,
        [Parameter()][ValidateRange(1, 3600)][int]$PollSeconds = 10,
        [Parameter()][string]$HostName = [Environment]::MachineName
    )

    $tagName = Get-SetupE2eLockTagName -Name $Name
    $deadline = [DateTimeOffset]::UtcNow.AddSeconds($WaitSeconds)
    $existing = Get-SetupE2eLock -Repository $Repository -Name $Name
    while ($true) {
        if ($null -ne $existing) {
            $remainingSeconds = ($deadline - [DateTimeOffset]::UtcNow).TotalSeconds
            if ($remainingSeconds -le 0) {
                throw (Format-SetupE2eLockHolder -Lock $existing)
            }
            $sleepSeconds = [Math]::Min($PollSeconds, [Math]::Max(1, [int][Math]::Ceiling($remainingSeconds)))
            Start-Sleep -Seconds $sleepSeconds
            $existing = Get-SetupE2eLock -Repository $Repository -Name $Name
            continue
        }

        $leaseId = [guid]::NewGuid().ToString('N')
        $acquiredAt = [DateTimeOffset]::UtcNow
        $lease = [ordered]@{
            leaseId      = $leaseId
            owner        = $Owner
            pullRequest  = if ($PullRequestNumber -gt 0) { $PullRequestNumber } else { $null }
            branch       = $Branch
            commit       = $Commit
            scenario     = $Scenario
            host         = $HostName
            acquiredAt   = $acquiredAt.ToString('o')
            expiresAt    = $acquiredAt.AddMinutes($LeaseMinutes).ToString('o')
            state        = 'active'
        }
        $leaseJson = $lease | ConvertTo-Json -Compress -Depth 5

        $repoResult = Invoke-SetupE2eGhApi -Arguments @('api', "repos/$Repository")
        try {
            $repoInfo = $repoResult.Text | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            throw "Could not read coordination repository '$Repository': $($_.Exception.Message)"
        }
        if ($null -eq $repoInfo.PSObject.Properties['default_branch'] -or [string]::IsNullOrWhiteSpace([string]$repoInfo.default_branch)) {
            throw "Coordination repository '$Repository' did not report a default branch."
        }
        $headResult = Invoke-SetupE2eGhApi -Arguments @('api', "repos/$Repository/commits/$($repoInfo.default_branch)")
        try {
            $head = $headResult.Text | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            throw "Could not resolve the default branch commit in '$Repository': $($_.Exception.Message)"
        }
        if ([string]::IsNullOrWhiteSpace([string]$head.sha)) {
            throw "Coordination repository '$Repository' default branch commit did not report a SHA."
        }

        $tagResult = Invoke-SetupE2eGhApi -Arguments @(
            'api', '--method', 'POST', "repos/$Repository/git/tags",
            '-f', "tag=$tagName", '-f', "message=$leaseJson", '-f', "object=$($head.sha)", '-f', 'type=commit'
        )
        try {
            $tagObject = $tagResult.Text | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            throw "Could not create lock metadata tag '$tagName' in '$Repository': $($_.Exception.Message)"
        }
        if ([string]::IsNullOrWhiteSpace([string]$tagObject.sha)) {
            throw "Lock metadata tag '$tagName' in '$Repository' did not report a SHA."
        }

        $createResult = Invoke-SetupE2eGhApi -Arguments @(
            'api', '--method', 'POST', "repos/$Repository/git/refs",
            '-f', "ref=refs/tags/$tagName", '-f', "sha=$($tagObject.sha)"
        ) -AllowFailure
        if ($createResult.ExitCode -eq 0) {
            return [pscustomobject]@{
                Repository     = $Repository
                Name           = $Name
                TagName        = $tagName
                RefObjectSha   = [string]$tagObject.sha
                Lease          = [pscustomobject]$lease
            }
        }

        $existing = Get-SetupE2eLock -Repository $Repository -Name $Name
        if ($null -eq $existing) {
            throw "Could not create setup E2E lock '$Name' in '$Repository': $($createResult.Text)"
        }
        $remainingSeconds = ($deadline - [DateTimeOffset]::UtcNow).TotalSeconds
        if ($remainingSeconds -le 0) {
            throw (Format-SetupE2eLockHolder -Lock $existing)
        }
        $sleepSeconds = [Math]::Min($PollSeconds, [Math]::Max(1, [int][Math]::Ceiling($remainingSeconds)))
        Start-Sleep -Seconds $sleepSeconds
    }
}

function Invoke-SetupE2eLockRelease {
    <#
    .SYNOPSIS
        Releases an acquired setup E2E lease.
    .DESCRIPTION
        Verifies the current lock lease ID matches this run unless Force is specified,
        then deletes the coordination tag ref. Force is the recovery path for
        abandoned, corrupt or unreadable locks and must only be used after checking
        the shared resources.
    .PARAMETER Lease
        Lease returned by Invoke-SetupE2eLock or Get-SetupE2eLock.
    .PARAMETER Force
        Delete the current lock even when its lease ID differs or metadata is unavailable.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Lease,
        [switch]$Force
    )

    $repository = [string]$Lease.Repository
    $name = [string]$Lease.Name
    $tagName = Get-SetupE2eLockTagName -Name $name
    if (-not $Force) {
        $existing = Get-SetupE2eLock -Repository $repository -Name $name
        if ($null -eq $existing) {
            Write-Warning "Setup E2E lock '$name' in '$repository' is not present; nothing to release."
            return
        }
        $expectedLeaseId = if ($Lease.PSObject.Properties['Lease'] -and $null -ne $Lease.Lease.PSObject.Properties['leaseId']) { [string]$Lease.Lease.leaseId } else { '' }
        if ([string]::IsNullOrWhiteSpace($expectedLeaseId) -or [string]$existing.Lease.leaseId -ne $expectedLeaseId) {
            throw "Refusing to release setup E2E lock '$name' in '$repository': it is held by $($existing.Lease.owner) (lease $($existing.Lease.leaseId)), not this run (lease $expectedLeaseId). Verify no run is active and use e2e-lock.ps1 -ForceRelease."
        }
    }

    $deleteResult = Invoke-SetupE2eGhApi -Arguments @('api', '--method', 'DELETE', "repos/$repository/git/refs/tags/$tagName") -AllowFailure
    if ($deleteResult.ExitCode -ne 0 -and $deleteResult.Text -notmatch 'HTTP 404|Not Found') {
        throw "Could not release setup E2E lock '$name' in '$repository': $($deleteResult.Text)"
    }
}

if ($MyInvocation.InvocationName -eq '.') {
    return
}

$Name = if ([string]::IsNullOrWhiteSpace($E2eLockCliName)) { 'shared' } else { $E2eLockCliName }
if (-not [string]::IsNullOrWhiteSpace($E2eLockCliRepository) -and $E2eLockCliRepository -notmatch '^[^/\s]+/[^/\s]+$') {
    throw 'Specify -Repository in owner/repository format.'
}
$selectedModes = @(
    if ($E2eLockCliStatus) { 'Status' }
    if ($E2eLockCliRelease) { 'Release' }
    if ($E2eLockCliForceRelease) { 'ForceRelease' }
)
if ($selectedModes.Count -ne 1) {
    throw 'Specify exactly one of -Status, -Release or -ForceRelease.'
}
if ([string]::IsNullOrWhiteSpace($E2eLockCliRepository)) {
    throw 'Specify -Repository in owner/repository format.'
}
[void](Get-SetupE2eLockTagName -Name $Name)

if ($E2eLockCliStatus) {
    $currentLock = Get-SetupE2eLock -Repository $E2eLockCliRepository -Name $Name
    if ($null -eq $currentLock) {
        Write-Output "No setup E2E lock '$Name' is held in '$E2eLockCliRepository'."
        return
    }
    Write-Output (Format-SetupE2eLockHolder -Lock $currentLock)
    Write-Output "Lease ID: $($currentLock.Lease.leaseId)"
    return
}

if ($E2eLockCliRelease) {
    if ([string]::IsNullOrWhiteSpace($E2eLockCliLeaseId)) {
        throw 'Specify -LeaseId with -Release.'
    }
    $releaseLock = [pscustomobject]@{
        Repository = $E2eLockCliRepository
        Name       = $Name
        TagName    = Get-SetupE2eLockTagName -Name $Name
        Lease      = [pscustomobject]@{ leaseId = $E2eLockCliLeaseId }
    }
    Invoke-SetupE2eLockRelease -Lease $releaseLock
    Write-Output "Released setup E2E lock '$Name' in '$E2eLockCliRepository' (lease $E2eLockCliLeaseId)."
    return
}

$forceLock = [pscustomobject]@{
    Repository = $E2eLockCliRepository
    Name       = $Name
    TagName    = Get-SetupE2eLockTagName -Name $Name
    Lease      = [pscustomobject]@{ leaseId = '' }
}
try {
    $existingForceLock = Get-SetupE2eLock -Repository $E2eLockCliRepository -Name $Name
}
catch {
    Write-Output "Force-releasing unreadable or incompatible setup E2E lock '$Name' in '$E2eLockCliRepository' ($($_.Exception.Message))."
    $existingForceLock = $null
}
if ($null -eq $existingForceLock) {
    $tagName = Get-SetupE2eLockTagName -Name $Name
    $refResult = Invoke-SetupE2eGhApi -Arguments @('api', "repos/$E2eLockCliRepository/git/ref/tags/$tagName") -AllowFailure
    if ($refResult.ExitCode -ne 0 -and $refResult.Text -match 'HTTP 404|Not Found') {
        Write-Output "No setup E2E lock '$Name' is held in '$E2eLockCliRepository'; nothing to force-release."
        return
    }
    Invoke-SetupE2eLockRelease -Lease $forceLock -Force
    Write-Output "Force-released setup E2E lock '$Name' in '$E2eLockCliRepository'."
    return
}
Invoke-SetupE2eLockRelease -Lease $existingForceLock -Force
Write-Output "Force-released setup E2E lock '$Name' in '$E2eLockCliRepository' (previous lease $($existingForceLock.Lease.leaseId), owner $($existingForceLock.Lease.owner))."
