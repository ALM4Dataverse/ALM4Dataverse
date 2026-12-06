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
    param([Parameter()][object[]]$CheckRuns = @())

    if ($CheckRuns.Count -eq 0) { return 'unknown' }

    $hasPendingChecks = $false
    $hasUnknownChecks = $false
    foreach ($checkRun in $CheckRuns) {
        $status = [string](Get-OptionalObjectPropertyValue -InputObject $checkRun -PropertyName 'status')
        if ($status -ne 'completed') {
            $hasPendingChecks = $true
            continue
        }

        $conclusion = [string](Get-OptionalObjectPropertyValue -InputObject $checkRun -PropertyName 'conclusion')
        if ($conclusion -in @('failure', 'cancelled', 'timed_out', 'action_required', 'startup_failure', 'stale')) {
            return 'failed'
        }
        if ($conclusion -notin @('success', 'neutral', 'skipped')) {
            $hasUnknownChecks = $true
        }
    }

    if ($hasPendingChecks) { return 'pending' }
    if ($hasUnknownChecks) { return 'unknown' }
    return 'success'
}

function Get-GitHubDashboardSnapshot {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration
    )

    $branchConfigurationMap = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'branches'
    if ($branchConfigurationMap -isnot [System.Collections.IDictionary]) {
        return Get-SetupDashboardSnapshotModel -Provider GitHub -Repository $Repository -Branches @()
    }

    $branches = [System.Collections.Generic.List[object]]::new()
    $releaseResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/releases?per_page=100" -AllowNotFound
    $releaseByCommit = @{}
    foreach ($release in @($releaseResponse)) {
        $sourceCommitMatch = [regex]::Match([string](Get-OptionalObjectPropertyValue -InputObject $release -PropertyName 'body'), '(?im)^Source commit:\s*(?<value>[0-9a-f]{40})\s*$')
        if ($sourceCommitMatch.Success) {
            $releaseByCommit[$sourceCommitMatch.Groups['value'].Value.ToLowerInvariant()] = [string](Get-OptionalObjectPropertyValue -InputObject $release -PropertyName 'tag_name')
        }
    }
    $environmentHistoryCache = @{}
    $deploymentStatusCache = @{}
    $pendingDeploymentCache = @{}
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
        $runResponse = Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/actions/runs?branch=$([uri]::EscapeDataString($branchName))&per_page=30" -AllowNotFound
        $branchRuns = @((Get-OptionalObjectPropertyValue -InputObject $runResponse -PropertyName 'workflow_runs') | Where-Object { $null -ne $_ })
        $buildRuns = @($branchRuns | Where-Object {
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -match '(?i)build' -or
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'path') -match '(?i)(^|/)BUILD\.yml$'
            })
        $commits = @($commitResponse | ForEach-Object {
                $sha = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'sha')
                $buildRun = $buildRuns | Where-Object {
                    [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'head_sha') -ieq $sha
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
                        Tag = if ($buildStatus -eq 'success') { [string]$releaseByCommit[$sha.ToLowerInvariant()] } else { '' }
                        Url = [string](Get-OptionalObjectPropertyValue -InputObject $buildRun -PropertyName 'html_url')
                    }
                }
                $commit = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'commit'
                $author = Get-OptionalObjectPropertyValue -InputObject $commit -PropertyName 'author'
                [pscustomobject]@{
                    Id      = $sha.Substring(0, [Math]::Min(8, $sha.Length))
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
        $checkStatus = Get-GitHubDashboardCheckStatus -CheckRuns $checkRuns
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
            -ReleaseByCommit $releaseByCommit `
            -EnvironmentHistoryCache $environmentHistoryCache `
            -DeploymentStatusCache $deploymentStatusCache `
            -PendingDeploymentCache $pendingDeploymentCache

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
                        [pscustomobject]@{
                            Name = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name')
                            Status = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status')
                            Url = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'html_url')
                        }
                    })
            })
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
    Get-SetupDashboardSnapshotModel -Provider GitHub -Repository $Repository -Branches $branches -PendingApprovals $approvals
}

function Get-GitHubDashboardEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][System.Collections.IDictionary]$BranchConfiguration,
        [Parameter()][object[]]$Runs = @(),
        [Parameter()][System.Collections.IDictionary]$ReleaseByCommit = @{},
        [Parameter()][System.Collections.IDictionary]$EnvironmentHistoryCache = @{},
        [Parameter()][System.Collections.IDictionary]$DeploymentStatusCache = @{},
        [Parameter()][System.Collections.IDictionary]$PendingDeploymentCache = @{}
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
            $deployments = @(Invoke-GitHubDashboardApi -Endpoint "repos/$Repository/deployments?environment=$([uri]::EscapeDataString($name))&per_page=20" -AllowNotFound)
            $EnvironmentHistoryCache[$environmentCacheKey] = @($deployments)
        }
        $latest = $null
        $failures = [System.Collections.Generic.List[object]]::new()
        $latestSuccessfulDeploymentFound = $false
        foreach ($deployment in $deployments | Sort-Object { Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'created_at' } -Descending) {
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
                Tag = if ($deploymentSha) { [string]$ReleaseByCommit[$deploymentSha.ToLowerInvariant()] } else { '' }
                CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'created_at')
                Branch = [string](Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'ref')
                Url = [string](Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'html_url')
            }
            if ($item.Status -eq 'success') {
                $latest = $item
                $latestSuccessfulDeploymentFound = $true
                break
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

                $pendingSha = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'head_sha')
                $pendingDeployments.Add([pscustomobject]@{
                        Tag = if ($pendingSha) { [string]$ReleaseByCommit[$pendingSha.ToLowerInvariant()] } else { '' }
                        DisplayName = $pendingSha
                        CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'created_at')
                        Url = [string](Get-OptionalObjectPropertyValue -InputObject $run -PropertyName 'html_url')
                        RunId = $runId
                        EnvironmentId = [string](Get-OptionalObjectPropertyValue -InputObject $pendingEnvironment -PropertyName 'id')
                    })
            }
        }
        [pscustomobject]@{
            Name = $name
            IsDevelopment = ([string]$name -eq [string]$development)
            LatestDeployment = $latest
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
            [Parameter()][string]$EnvironmentId
        )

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
