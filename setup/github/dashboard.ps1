function Invoke-GitHubDashboardApi {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Endpoint,
        [Parameter()][string]$Method = 'GET',
        [Parameter()][object]$Body,
        [Parameter()][switch]$AllowNotFound,
        [Parameter()][switch]$AllowForbidden
    )

    $retryCount = 0
    while ($true) {
        try {
            $parameters = @{
                Endpoint = $Endpoint
                Method = $Method
            }
            if ($PSBoundParameters.ContainsKey('Body')) { $parameters.Body = $Body }
            if ($AllowNotFound) { $parameters.AllowNotFound = $true }
            if ($AllowForbidden) { $parameters.AllowForbidden = $true }
            return Invoke-GhApi @parameters
        }
        catch {
            $errorMessage = $_.Exception.Message
            if ($retryCount -ge 3 -or $errorMessage -notmatch '(?i)(rate limit|secondary rate|abuse detection)') {
                throw
            }

            $retrySeconds = $null
            $retryAfterMatch = [regex]::Match($errorMessage, '(?im)^\s*retry-after\s*:\s*(?<seconds>\d+)\s*$')
            if (-not $retryAfterMatch.Success) {
                $retryAfterMatch = [regex]::Match($errorMessage, '(?i)retry after\s+(?<seconds>\d+)\s+seconds?')
            }
            if ($retryAfterMatch.Success) {
                $retrySeconds = [int]$retryAfterMatch.Groups['seconds'].Value
            }

            $resetMatch = [regex]::Match($errorMessage, '(?im)^\s*x-ratelimit-reset\s*:\s*(?<reset>\d+)\s*$')
            if ($null -eq $retrySeconds -and $resetMatch.Success) {
                $retrySeconds = [Math]::Max(1, [int]$resetMatch.Groups['reset'].Value - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
            }

            if ($null -eq $retrySeconds) {
                try {
                    $rateLimit = Invoke-GhApi -Endpoint 'rate_limit' -AllowNotFound
                    $coreLimit = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $rateLimit -PropertyName 'resources') -PropertyName 'core') -PropertyName 'remaining'
                    $coreReset = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $rateLimit -PropertyName 'resources') -PropertyName 'core') -PropertyName 'reset'
                    if ($null -ne $coreLimit -and [long]$coreLimit -le 0 -and $null -ne $coreReset) {
                        $retrySeconds = [Math]::Max(1, [long]$coreReset - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
                    }
                }
                catch {
                    Write-Verbose 'Could not read the GitHub API reset time; using exponential retry backoff.'
                }
            }

            if ($null -eq $retrySeconds) {
                $retrySeconds = [int][Math]::Min(30, [Math]::Pow(2, $retryCount + 1))
            }
            if ($retrySeconds -gt 120) {
                throw "GitHub rate limiting requires waiting $retrySeconds seconds before retrying. Refresh the dashboard later. Original error: $errorMessage"
            }

            Start-Sleep -Seconds $retrySeconds
            $retryCount++
        }
    }
}

function Get-GitHubDashboardCheckStatus {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][object[]]$CheckRuns = @(),
        [Parameter()][object]$CombinedStatus
    )

    $states = [System.Collections.Generic.List[string]]::new()
    foreach ($checkRun in $CheckRuns) {
        $status = [string](Get-OptionalObjectPropertyValue -InputObject $checkRun -PropertyName 'status')
        if ($status -ne 'completed') {
            [void]$states.Add('pending')
            continue
        }

        $conclusion = [string](Get-OptionalObjectPropertyValue -InputObject $checkRun -PropertyName 'conclusion')
        if ($conclusion -in @('failure', 'cancelled', 'timed_out', 'action_required', 'startup_failure', 'stale')) {
            [void]$states.Add('failed')
            continue
        }
        if ($conclusion -in @('success', 'neutral', 'skipped')) {
            [void]$states.Add('success')
        }
        else {
            [void]$states.Add('unknown')
        }
    }

    $combinedState = [string](Get-OptionalObjectPropertyValue -InputObject $CombinedStatus -PropertyName 'state')
    $totalStatusCount = Get-OptionalObjectPropertyValue -InputObject $CombinedStatus -PropertyName 'total_count'
    if ($null -eq $totalStatusCount -or [int]$totalStatusCount -gt 0) {
        switch ($combinedState) {
            'success' { [void]$states.Add('success') }
            'pending' { [void]$states.Add('pending') }
            { $_ -in @('failure', 'error') } { [void]$states.Add('failed') }
            { -not [string]::IsNullOrWhiteSpace($_) } { [void]$states.Add('unknown') }
        }
    }

    if ($states.Count -eq 0) { return 'unknown' }
    if ($states -contains 'failed') { return 'failed' }
    if ($states -contains 'pending') { return 'pending' }
    if ($states -contains 'unknown') { return 'unknown' }
    'success'
}

function Get-GitHubDashboardRunIdentity {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][object]$Run)

    $displayTitle = [string](Get-OptionalObjectPropertyValue -InputObject $Run -PropertyName 'display_title')
    if ([string]::IsNullOrWhiteSpace($displayTitle)) {
        $displayTitle = [string](Get-OptionalObjectPropertyValue -InputObject $Run -PropertyName 'run_name')
    }
    $match = [regex]::Match($displayTitle, '(?i)^ALM4Dataverse (?:BUILD|DEPLOY) branch=(?<branch>.+) sha=(?<sha>[0-9a-f]{40})(?: build=(?<build>\d+))?$')
    if (-not $match.Success) {
        return $null
    }

    [pscustomobject]@{
        Branch = $match.Groups['branch'].Value
        SourceCommit = $match.Groups['sha'].Value
        BuildRunId = $match.Groups['build'].Value
    }
}

function Get-GitHubDashboardEnvironmentPointer {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Environment
    )

    $pointerTag = "deployed/$Environment"
    $reference = Invoke-GitHubDashboardApi `
        -Endpoint "repos/$Repository/git/ref/tags/$([uri]::EscapeDataString($pointerTag))" `
        -AllowNotFound
    $pointerObject = Get-OptionalObjectPropertyValue -InputObject $reference -PropertyName 'object'
    if ([string](Get-OptionalObjectPropertyValue -InputObject $pointerObject -PropertyName 'type') -ne 'tag') {
        return $null
    }

    $tagObjectSha = [string](Get-OptionalObjectPropertyValue -InputObject $pointerObject -PropertyName 'sha')
    if ($tagObjectSha -notmatch '^[0-9a-fA-F]{40}$') {
        return $null
    }
    $tagObject = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/git/tags/$tagObjectSha" -AllowNotFound
    $message = [string](Get-OptionalObjectPropertyValue -InputObject $tagObject -PropertyName 'message')
    if ([string]::IsNullOrWhiteSpace($message)) {
        return $null
    }

    $runMatch = [regex]::Match($message, '(?im)^BUILD run:\s*(?<id>\d+)\s*$')
    $releaseMatch = [regex]::Match($message, '(?im)^Release tag:\s*(?<tag>.+?)\s*$')
    $sourceMatch = [regex]::Match($message, '(?im)^Source commit:\s*(?<sha>[0-9a-f]{40})\s*$')
    [pscustomobject]@{
        BuildRunId = if ($runMatch.Success) { $runMatch.Groups['id'].Value } else { '' }
        ReleaseTag = if ($releaseMatch.Success) { $releaseMatch.Groups['tag'].Value } else { '' }
        SourceCommit = if ($sourceMatch.Success) { $sourceMatch.Groups['sha'].Value } else { '' }
    }
}

function Get-GitHubDashboardAnalysisStatusMap {
    <#
    .SYNOPSIS
        Finds the latest COMPARE job for each branch/environment target.
    .DESCRIPTION
        The generated COMPARE workflow names each job 'Compare <branch> / <environment>'.
        Jobs for recent runs are checked newest first so the dashboard can show a compact
        last-analysis status without downloading report artifacts. Missing workflows and
        provider errors leave targets unassessed rather than failing the dashboard.
    .OUTPUTS
        System.Collections.Hashtable keyed by '<branch> / <environment>'.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Hashtable])]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter()][AllowEmptyCollection()][string[]]$Targets = @()
    )

    $statusByTarget = @{}
    if (@($Targets).Count -eq 0) { return $statusByTarget }
    $remainingTargets = @($Targets)
    $runResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/actions/workflows/COMPARE.yml/runs?per_page=10" -AllowNotFound
    $runs = @((Get-OptionalObjectPropertyValue -InputObject $runResponse -PropertyName 'workflow_runs') | Where-Object { $null -ne $_ })
    $checkedRuns = 0
    foreach ($run in $runs) {
        if ($checkedRuns -ge 8 -or $remainingTargets.Count -eq 0) { break }
        $runId = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'id')
        if ([string]::IsNullOrWhiteSpace($runId)) { continue }
        $checkedRuns++
        try {
            $jobResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/actions/runs/$runId/jobs?per_page=100" -AllowNotFound
        }
        catch {
            Write-Verbose "Could not read COMPARE jobs for run '$runId': $($_.Exception.Message)"
            continue
        }
        foreach ($job in @((Get-OptionalObjectPropertyValue -InputObject $jobResponse -PropertyName 'jobs') | Where-Object { $null -ne $_ })) {
            $jobName = [string](Get-OptionalObjectPropertyValue -InputObject $job -PropertyName 'name')
            $match = [regex]::Match($jobName, '^Compare (?<target>.+)$')
            if (-not $match.Success) { continue }
            $target = $match.Groups['target'].Value
            if ($statusByTarget.ContainsKey($target)) { continue }

            $jobStatus = [string](Get-OptionalObjectPropertyValue -InputObject $job -PropertyName 'status')
            $conclusion = [string](Get-OptionalObjectPropertyValue -InputObject $job -PropertyName 'conclusion')
            $normalizedStatus = if ($jobStatus -ne 'completed') {
                'running'
            }
            elseif ($conclusion -eq 'success') {
                'succeeded'
            }
            elseif ($conclusion -in @('failure', 'timed_out', 'cancelled', 'action_required', 'startup_failure')) {
                'failed'
            }
            else {
                'unknown'
            }
            $statusByTarget[$target] = [pscustomobject]@{
                Status      = $normalizedStatus
                Detail      = if ($conclusion) { $conclusion } else { $jobStatus }
                CompletedAt = [string](Get-OptionalObjectPropertyValue -InputObject $job -PropertyName 'completed_at')
                StartedAt   = [string](Get-OptionalObjectPropertyValue -InputObject $job -PropertyName 'started_at')
                Url         = [string](Get-OptionalObjectPropertyValue -InputObject $job -PropertyName 'html_url')
            }
            $remainingTargets = @($remainingTargets | Where-Object { $_ -ne $target })
        }
    }
    return $statusByTarget
}

function Get-GitHubDashboardSnapshot {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter()][string]$RepositoryRoot = ''
    )

    $issues = if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        @()
    }
    else {
        @(Get-SetupConfigurationWarningIssue -Configuration $Configuration -RepositoryRoot $RepositoryRoot)
    }
    $branchConfigurationMap = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'branches'
    if ($branchConfigurationMap -isnot [System.Collections.IDictionary]) {
        return Get-SetupDashboardSnapshotModel -Provider GitHub -Repository $Repository -Branches @() -Issues $issues
    }

    $branches = [System.Collections.Generic.List[object]]::new()
    $releaseResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/releases?per_page=100" -AllowNotFound
    $releaseByBuildRun = @{}
    foreach ($release in @($releaseResponse)) {
        $runMatch = [regex]::Match([string](Get-OptionalObjectPropertyValue -InputObject $release -PropertyName 'body'), '(?im)^BUILD run:\s*(?:\[(?<linkedId>\d+)\]\([^)]+\)|(?<id>\d+))\s*$')
        $buildRunId = if ($runMatch.Groups['linkedId'].Success) { $runMatch.Groups['linkedId'].Value } else { $runMatch.Groups['id'].Value }
        if ($runMatch.Success -and -not $releaseByBuildRun.ContainsKey($buildRunId)) {
            $releaseByBuildRun[$buildRunId] = [string](Get-OptionalObjectPropertyValue -InputObject $release -PropertyName 'tag_name')
        }
    }
    $dispatchRunResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/actions/runs?event=repository_dispatch&per_page=100" -AllowNotFound
    $dispatchRuns = @((Get-OptionalObjectPropertyValue -InputObject $dispatchRunResponse -PropertyName 'workflow_runs') | Where-Object { $null -ne $_ })
    $environmentHistoryCache = @{}
    $deploymentStatusCache = @{}
    $pendingDeploymentCache = @{}
    $deploymentPointerCache = @{}
    foreach ($configuredName in $branchConfigurationMap.Keys) {
        $branchName = [string]$configuredName
        $comparison = if ($branchName -eq $DefaultBranch) {
            [pscustomobject]@{ ahead_by = 0; behind_by = 0 }
        }
        else {
            Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/compare/$DefaultBranch...$branchName" -AllowNotFound
        }
        $pullRequestResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/pulls?head=$([uri]::EscapeDataString(($Repository.Split('/')[0] + ':' + $branchName)))&state=open&per_page=1" -AllowNotFound
        $pullRequest = @($pullRequestResponse | Where-Object { $null -ne $_ }) | Select-Object -First 1
        $commitResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/commits?sha=$([uri]::EscapeDataString($branchName))&per_page=8" -AllowNotFound
        $runResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/actions/runs?branch=$([uri]::EscapeDataString($branchName))&per_page=100" -AllowNotFound
        $branchRunsList = [System.Collections.Generic.List[object]]::new()
        $seenRunIds = @{}
        foreach ($run in @((Get-OptionalObjectPropertyValue -InputObject $runResponse -PropertyName 'workflow_runs') | Where-Object { $null -ne $_ })) {
            if ([string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'event') -eq 'repository_dispatch') {
                $identity = Get-GitHubDashboardRunIdentity -Run $run
                if (-not $identity -or $identity.Branch -cne $branchName) { continue }
            }
            $runId = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'id')
            if ([string]::IsNullOrWhiteSpace($runId) -or -not $seenRunIds.ContainsKey($runId)) {
                $branchRunsList.Add($run)
                if (-not [string]::IsNullOrWhiteSpace($runId)) { $seenRunIds[$runId] = $true }
            }
        }
        foreach ($run in $dispatchRuns) {
            $identity = Get-GitHubDashboardRunIdentity -Run $run
            if (-not $identity -or $identity.Branch -cne $branchName) { continue }
            $runId = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'id')
            if ([string]::IsNullOrWhiteSpace($runId) -or -not $seenRunIds.ContainsKey($runId)) {
                $branchRunsList.Add($run)
                if (-not [string]::IsNullOrWhiteSpace($runId)) { $seenRunIds[$runId] = $true }
            }
        }
        $branchRuns = @($branchRunsList.ToArray())
        $buildRuns = @($branchRuns | Where-Object {
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -match '(?i)build' -or
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'path') -match '(?i)(^|/)BUILD\.yml$'
            })
        $commits = @($commitResponse | ForEach-Object {
                $sha = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'sha')
                $buildRun = $buildRuns | Where-Object {
                    $identity = Get-GitHubDashboardRunIdentity -Run $_
                    $sourceSha = if ($identity) { [string]$identity.SourceCommit } else { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'head_sha') }
                    $sourceSha -ieq $sha
                } | Sort-Object { Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'created_at' } -Descending | Select-Object -First 1
                $build = if ($buildRun) {
                    $buildStatus = if ([string](Get-OptionalObjectPropertyValue -InputObject $buildRun -PropertyName 'status') -ne 'completed') {
                        'running'
                    } elseif ([string](Get-OptionalObjectPropertyValue -InputObject $buildRun -PropertyName 'conclusion') -eq 'success') {
                        'success'
                    } else { 'failed' }
                    [pscustomobject]@{
                        Status = $buildStatus
                        Name = [string](Get-OptionalObjectPropertyValue -InputObject $buildRun -PropertyName 'name')
                        Tag = if ($buildStatus -eq 'success') {
                            [string]$releaseByBuildRun[[string](Get-OptionalObjectPropertyValue -InputObject $buildRun -PropertyName 'id')]
                        } else { '' }
                        RunId = [string](Get-OptionalObjectPropertyValue -InputObject $buildRun -PropertyName 'id')
                        Url = [string](Get-OptionalObjectPropertyValue -InputObject $buildRun -PropertyName 'html_url')
                    }
                }
                $commit = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'commit'
                $author = Get-OptionalObjectPropertyValue -InputObject $commit -PropertyName 'author'
                [pscustomobject]@{
                    Id      = $sha.Substring(0, [Math]::Min(8, $sha.Length))
                    Sha     = $sha
                    Message = (([string](Get-OptionalObjectPropertyValue -InputObject $commit -PropertyName 'message')) -split "`r?`n")[0]
                    CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $author -PropertyName 'date')
                    Url     = "https://github.com/$Repository/commit/$sha"
                    Build   = $build
                }
            })

        $pullRequestHead = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $pullRequest -PropertyName 'head') -PropertyName 'sha'
        $checkResponse = if ($pullRequest -and -not [string]::IsNullOrWhiteSpace([string]$pullRequestHead)) {
            Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/commits/$pullRequestHead/check-runs?filter=latest&per_page=100" -AllowNotFound
        }
        $checkRuns = @((Get-OptionalObjectPropertyValue -InputObject $checkResponse -PropertyName 'check_runs') | Where-Object { $null -ne $_ })
        $combinedStatusResponse = if ($pullRequest -and -not [string]::IsNullOrWhiteSpace([string]$pullRequestHead)) {
            Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/commits/$pullRequestHead/status" -AllowNotFound
        }
        $checkStatus = Get-GitHubDashboardCheckStatus -CheckRuns $checkRuns -CombinedStatus $combinedStatusResponse
        $pullRequestState = if ($pullRequest) {
            [pscustomobject]@{
                Number = [int]$pullRequest.number
                Title = [string]$pullRequest.title
                Url = [string]$pullRequest.html_url
                Draft = [bool](Get-OptionalObjectPropertyValue -InputObject $pullRequest -PropertyName 'draft')
                CheckStatus = $checkStatus
            }
        }
        else {
            $null
        }
        $environments = Get-GitHubDashboardEnvironment `
            -Repository $Repository `
            -BranchConfiguration $branchConfigurationMap[$configuredName] `
            -Runs $branchRuns `
            -ReleaseByBuildRun $releaseByBuildRun `
            -EnvironmentHistoryCache $environmentHistoryCache `
            -DeploymentStatusCache $deploymentStatusCache `
            -PendingDeploymentCache $pendingDeploymentCache `
            -DeploymentPointerCache $deploymentPointerCache

        $branches.Add([pscustomobject]@{
                Name = $branchName
                Url = "https://github.com/$Repository/tree/$([uri]::EscapeDataString($branchName))"
                CompareUrl = if ($branchName -ne $DefaultBranch) { "https://github.com/$Repository/compare/$DefaultBranch...$([uri]::EscapeDataString($branchName))?expand=1" } else { $null }
                AheadBy = [int](Get-OptionalObjectPropertyValue -InputObject $comparison -PropertyName 'ahead_by')
                BehindBy = [int](Get-OptionalObjectPropertyValue -InputObject $comparison -PropertyName 'behind_by')
                PullRequest = $pullRequestState
                CreatePullRequestUrl = if (-not $pullRequestState -and ([int](Get-OptionalObjectPropertyValue -InputObject $comparison -PropertyName 'ahead_by') -gt 0)) { "https://github.com/$Repository/compare/$DefaultBranch...$([uri]::EscapeDataString($branchName))?expand=1" } else { $null }
                Commits = $commits
                Environments = $environments
                RunningJobs = @($branchRuns | Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -in @('queued', 'in_progress', 'waiting')
                    } | ForEach-Object {
                        $runPath = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'path')
                        $runName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name')
                        $jobName = if ($runPath -match '(?i)(^|/)EXPORT\.yml$' -or $runName -match '(?i)export') {
                            'EXPORT'
                        } elseif ($runPath -match '(?i)(^|/)IMPORT\.yml$' -or $runName -match '(?i)import') {
                            'IMPORT'
                        } elseif ($runPath -match '(?i)(^|/)DEPLOY-[^/]+\.yml$' -or $runName -match '(?i)deploy') {
                            'DEPLOY'
                        } else {
                            $runName
                        }
                        $developmentEnvironment = [string](Get-OptionalObjectPropertyValue -InputObject $branchConfigurationMap[$configuredName] -PropertyName 'developmentEnvironment')
                        [pscustomobject]@{
                            Name = $jobName
                            Status = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status')
                            Url = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'html_url')
                            Environment = if ($jobName -in @('EXPORT', 'IMPORT') -and $developmentEnvironment) { $developmentEnvironment } else { $null }
                        }
                    })
            })
    }

    # COMPARE jobs are named per target, so one bounded scan of recent runs can show a
    # last-analysis status for every deployment environment without fetching artifacts.
    $analysisTargets = @(foreach ($branch in $branches) {
            foreach ($environment in $branch.Environments) {
                if (-not $environment.IsDevelopment) { "$($branch.Name) / $($environment.Name)" }
            }
        })
    $analysisStatusByTarget = Get-GitHubDashboardAnalysisStatusMap -Repository $Repository -Targets $analysisTargets
    foreach ($branch in $branches) {
        foreach ($environment in $branch.Environments) {
            $target = "$($branch.Name) / $($environment.Name)"
            $analysisStatus = if ($analysisStatusByTarget.ContainsKey($target)) { $analysisStatusByTarget[$target] } else { $null }
            $environment | Add-Member -NotePropertyName 'CompareStatus' -NotePropertyValue $(if ($analysisStatus) { [string]$analysisStatus.Status } else { '' }) -Force
            $environment | Add-Member -NotePropertyName 'CompareDetail' -NotePropertyValue $(if ($analysisStatus) { [string]$analysisStatus.Detail } else { '' }) -Force
            $environment | Add-Member -NotePropertyName 'CompareAt' -NotePropertyValue $(if ($analysisStatus) { if (-not [string]::IsNullOrWhiteSpace($analysisStatus.CompletedAt)) { [string]$analysisStatus.CompletedAt } else { [string]$analysisStatus.StartedAt } } else { '' }) -Force
            $environment | Add-Member -NotePropertyName 'CompareUrl' -NotePropertyValue $(if ($analysisStatus) { [string]$analysisStatus.Url } else { '' }) -Force
        }
    }

    $approvals = @(foreach ($branch in $branches) {
            foreach ($environment in $branch.Environments) {
                if ($environment.PendingApproval) {
                    $pendingDeployment = @($environment.PendingDeployments | Select-Object -First 1)
                    [pscustomobject]@{
                        Environment = $environment.Name
                        Status = 'Pending approval'
                        Branch = $branch.Name
                        Url = if ($pendingDeployment.Count -gt 0) { [string]$pendingDeployment[0].Url } else { $null }
                    }
                }
            }
        })
    Get-SetupDashboardSnapshotModel -Provider GitHub -Repository $Repository -Branches $branches -PendingApprovals $approvals -Issues $issues
}

function Get-GitHubDashboardEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][System.Collections.IDictionary]$BranchConfiguration,
        [Parameter()][object[]]$Runs = @(),
        [Parameter()][System.Collections.IDictionary]$ReleaseByBuildRun = @{},
        [Parameter()][System.Collections.IDictionary]$EnvironmentHistoryCache = @{},
        [Parameter()][System.Collections.IDictionary]$DeploymentStatusCache = @{},
        [Parameter()][System.Collections.IDictionary]$PendingDeploymentCache = @{},
        [Parameter()][System.Collections.IDictionary]$DeploymentPointerCache = @{}
    )

    $names = @()
    $development = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'developmentEnvironment'
    if (-not [string]::IsNullOrWhiteSpace([string]$development)) { $names += [string]$development }
    $deployment = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'deploymentEnvironments'
    $names += @($deployment | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    foreach ($name in @($names | Select-Object -Unique)) {
        $environmentCacheKey = $name.ToUpperInvariant()
        if ($EnvironmentHistoryCache.Contains($environmentCacheKey)) {
            $deployments = @($EnvironmentHistoryCache[$environmentCacheKey])
        }
        else {
            $deployments = @(Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/deployments?environment=$([uri]::EscapeDataString($name))&per_page=10" -AllowNotFound)
            $EnvironmentHistoryCache[$environmentCacheKey] = @($deployments)
        }
        $latest = $null
        $failures = [System.Collections.Generic.List[object]]::new()
        $deploymentHistory = [System.Collections.Generic.List[object]]::new()
        $latestSuccessfulDeploymentFound = $false
        $processedDeployments = 0
        foreach ($deployment in $deployments | Sort-Object { Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'created_at' } -Descending) {
            if ($processedDeployments -ge 10) { break }
            $processedDeployments++
            $deploymentId = Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'id'
            $deploymentSha = [string](Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'sha')
            $deploymentIdKey = [string]$deploymentId
            if ([string]::IsNullOrWhiteSpace($deploymentIdKey)) {
                $statuses = @()
            }
            elseif ($DeploymentStatusCache.Contains($deploymentIdKey)) {
                $statuses = @($DeploymentStatusCache[$deploymentIdKey])
            }
            else {
                $statuses = @(Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/deployments/$deploymentIdKey/statuses" -AllowNotFound)
                $DeploymentStatusCache[$deploymentIdKey] = @($statuses)
            }
            $status = $statuses | Select-Object -First 1
            $item = [pscustomobject]@{
                Status = if ($status) { [string](Get-OptionalObjectPropertyValue -InputObject $status -PropertyName 'state') } else { 'unknown' }
                DisplayName = $deploymentSha
                Tag = ''
                SourceCommit = $deploymentSha
                CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'created_at')
                Branch = [string](Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'ref')
                Url = [string](Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'html_url')
            }
            if ($item.Status -eq 'success') {
                if ($null -eq $latest) { $latest = $item }
                $deploymentHistory.Add($item)
                $latestSuccessfulDeploymentFound = $true
            }
            elseif (-not $latestSuccessfulDeploymentFound -and $item.Status -in @('failure', 'error')) {
                $failures.Add($item)
            }
        }
        $pendingDeployments = [System.Collections.Generic.List[object]]::new()
        foreach ($run in $Runs | Where-Object {
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -in @('waiting', 'pending')
            }) {
            $runId = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'id')
            if ([string]::IsNullOrWhiteSpace($runId)) { continue }
            if ($PendingDeploymentCache.Contains($runId)) {
                $runPendingDeployments = @($PendingDeploymentCache[$runId])
            }
            else {
                $runPendingDeployments = @(Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/actions/runs/$runId/pending_deployments" -AllowNotFound)
                $PendingDeploymentCache[$runId] = @($runPendingDeployments)
            }
            foreach ($pendingDeployment in $runPendingDeployments) {
                $pendingEnvironment = Get-OptionalObjectPropertyValue -InputObject $pendingDeployment -PropertyName 'environment'
                $pendingEnvironmentName = if ($pendingEnvironment -is [string]) {
                    [string]$pendingEnvironment
                }
                else {
                    [string](Get-OptionalObjectPropertyValue -InputObject $pendingEnvironment -PropertyName 'name')
                }
                if ($pendingEnvironmentName -ine [string]$name) { continue }

                $runIdentity = Get-GitHubDashboardRunIdentity -Run $run
                $pendingSha = if ($runIdentity) { [string]$runIdentity.SourceCommit } else { [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'head_sha') }
                $buildRunId = if ($runIdentity) { [string]$runIdentity.BuildRunId } else { '' }
                $pendingDeployments.Add([pscustomobject]@{
                        Tag = if ($buildRunId) { [string]$ReleaseByBuildRun[$buildRunId] } else { '' }
                        DisplayName = $pendingSha
                        SourceCommit = $pendingSha
                        CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'created_at')
                        Url = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'html_url')
                        RunId = $runId
                        EnvironmentId = [string](Get-OptionalObjectPropertyValue -InputObject $pendingEnvironment -PropertyName 'id')
                        Branch = if ($runIdentity) { [string]$runIdentity.Branch } else { [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'head_branch') }
                    })
            }
        }
        if ($latest) {
            $pointerCacheKey = $environmentCacheKey
            if ($DeploymentPointerCache.Contains($pointerCacheKey)) {
                $deploymentPointer = $DeploymentPointerCache[$pointerCacheKey]
            }
            else {
                $deploymentPointer = Get-GitHubDashboardEnvironmentPointer -Repository $Repository -Environment $name
                $DeploymentPointerCache[$pointerCacheKey] = $deploymentPointer
            }
            if ($deploymentPointer) {
                $pointerBuildRunId = [string](Get-OptionalObjectPropertyValue -InputObject $deploymentPointer -PropertyName 'BuildRunId')
                $latest.Tag = [string](Get-OptionalObjectPropertyValue -InputObject $deploymentPointer -PropertyName 'ReleaseTag')
                if ([string]::IsNullOrWhiteSpace($latest.Tag) -and $pointerBuildRunId) {
                    $latest.Tag = [string]$ReleaseByBuildRun[$pointerBuildRunId]
                }
                $latest.DisplayName = if ($pointerBuildRunId) {
                    [string]$ReleaseByBuildRun[$pointerBuildRunId]
                } else {
                    [string](Get-OptionalObjectPropertyValue -InputObject $deploymentPointer -PropertyName 'SourceCommit')
                }
                if ([string]::IsNullOrWhiteSpace($latest.DisplayName)) {
                    $latest.DisplayName = [string](Get-OptionalObjectPropertyValue -InputObject $deploymentPointer -PropertyName 'SourceCommit')
                }
            }
        }
        $isDevelopment = ([string]$name -eq [string]$development)
        [pscustomobject]@{
            Name = $name
            IsDevelopment = $isDevelopment
            CompareAvailable = -not $isDevelopment
            ScheduledAnalysis = (Test-SetupDashboardScheduledAnalysis -BranchConfiguration $BranchConfiguration -EnvironmentName $name)
            LatestDeployment = $latest
            DeploymentHistory = @($deploymentHistory)
            SubsequentFailures = @($failures)
            PendingApproval = $pendingDeployments.Count -gt 0
            ApprovalId = $null
            PendingDeployments = @($pendingDeployments)
        }
    }
}

function Invoke-GitHubDashboardAction {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)][string]$Repository,
            [Parameter(Mandatory)][string]$Branch,
            [Parameter(Mandatory)][string]$Operation,
            [Parameter()][string]$ExportCommitMessage,
            [Parameter()][string]$SelectedCommit,
            [Parameter()][string]$RunId,
            [Parameter()][string]$EnvironmentId,
            [Parameter()][string]$Environment,
            [Parameter()][string]$Ref,
            [Parameter()][string]$Build
        )

        if ($Operation -eq 'deploy') {
            if ([string]::IsNullOrWhiteSpace($Environment) -or [string]::IsNullOrWhiteSpace($Build)) {
                throw 'Choose a build and deployment environment before starting a deployment.'
            }
            # DEPLOY-<branch> accepts a Release tag, exact BUILD name or numeric run ID.
            # The target environment keeps the provider's configured approval gate.
            $workflowFile = "DEPLOY-$Branch.yml"
            $workflowRef = if ([string]::IsNullOrWhiteSpace($Ref)) { $Branch } else { $Ref }
            Invoke-GitHubDashboardApi `
                -Endpoint "repos/$Repository/actions/workflows/$([uri]::EscapeDataString($workflowFile))/dispatches" `
                -Method 'POST' `
                -Body @{
                    ref    = $workflowRef
                    inputs = @{
                        'build-run-name'     = $Build
                        'target-environment' = $Environment
                    }
                } | Out-Null
            return
        }

        if ($Operation -eq 'compare') {
            if ([string]::IsNullOrWhiteSpace($Environment)) {
                throw 'Choose a deployment environment before starting environment analysis.'
            }
            # The workflow target label is the same branch / environment pair that setup
            # writes into COMPARE.yml, so the manual dispatch selects exactly that stage.
            # Prefer the default branch so a branch created before COMPARE.yml existed can
            # still start analysis.
            $workflowRef = if ([string]::IsNullOrWhiteSpace($Ref)) { $Branch } else { $Ref }
            Invoke-GitHubDashboardApi `
                -Endpoint "repos/$Repository/actions/workflows/COMPARE.yml/dispatches" `
                -Method 'POST' `
                -Body @{
                    ref    = $workflowRef
                    inputs = @{ target = "$Branch / $Environment" }
                } | Out-Null
            return
        }

        if ($Operation -eq 'approve') {
            [long]$numericRunId = 0
            [long]$numericEnvironmentId = 0
            if (-not [long]::TryParse($RunId, [ref]$numericRunId) -or $numericRunId -le 0 -or
                -not [long]::TryParse($EnvironmentId, [ref]$numericEnvironmentId) -or $numericEnvironmentId -le 0) {
                throw 'Select a pending GitHub deployment with valid run and environment IDs before approving it.'
            }
            Invoke-GitHubDashboardApi `
                -Endpoint "repos/$Repository/actions/runs/$numericRunId/pending_deployments" `
                -Method 'POST' `
                -Body @{
                    environment_ids = @($numericEnvironmentId)
                    state = 'approved'
                    comment = 'Approved from the ALM4Dataverse dashboard.'
                } | Out-Null
            return
        }

        if ($Operation -notin @('export', 'import')) {
            throw "GitHub dashboard operation '$Operation' is not supported."
        }

        $workflow = if ($Operation -eq 'export') { 'EXPORT.yml' } else { 'IMPORT.yml' }
        $body = @{ ref = $Branch }
        if ($Operation -eq 'export') {
            $commitMessage = if ([string]::IsNullOrWhiteSpace($ExportCommitMessage)) {
                "Dashboard export for $Branch"
            }
            else {
                $ExportCommitMessage.Trim()
            }
            $body.inputs = @{ 'commit-message' = $commitMessage }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($SelectedCommit)) {
            $selectedCommit = $SelectedCommit.Trim()
            if ($selectedCommit -notmatch '^[0-9a-fA-F]{40}$') {
                $resolvedCommit = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/commits/$([uri]::EscapeDataString($selectedCommit))" -AllowNotFound
                $selectedCommit = [string](Get-OptionalObjectPropertyValue -InputObject $resolvedCommit -PropertyName 'sha')
            }
            if ($selectedCommit -notmatch '^[0-9a-fA-F]{40}$') {
                throw 'The selected GitHub IMPORT commit could not be resolved to a full commit SHA.'
            }
            $body.inputs = @{ 'source-commit' = $selectedCommit }
        }
        Invoke-GitHubDashboardApi `
            -Endpoint "repos/$Repository/actions/workflows/$workflow/dispatches" `
            -Method 'POST' `
            -Body $body | Out-Null
}
