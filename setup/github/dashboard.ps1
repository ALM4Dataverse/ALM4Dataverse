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
    $releaseResponse = Invoke-GhApi -Endpoint "repos/$Repository/releases?per_page=100" -AllowNotFound
    $releaseByCommit = @{}
    foreach ($release in @($releaseResponse)) {
        $sourceCommitMatch = [regex]::Match([string](Get-OptionalObjectPropertyValue -InputObject $release -PropertyName 'body'), '(?im)^Source commit:\s*(?<value>[0-9a-f]{40})\s*$')
        if ($sourceCommitMatch.Success) {
            $releaseByCommit[$sourceCommitMatch.Groups['value'].Value.ToLowerInvariant()] = [string](Get-OptionalObjectPropertyValue -InputObject $release -PropertyName 'tag_name')
        }
    }
    foreach ($configuredName in $branchConfigurationMap.Keys) {
        $branchName = [string]$configuredName
        $comparison = if ($branchName -eq $DefaultBranch) {
            [pscustomobject]@{ ahead_by = 0; behind_by = 0 }
        }
        else {
            Invoke-GhApi -Endpoint "repos/$Repository/compare/$DefaultBranch...$branchName" -AllowNotFound
        }
        $pullRequestResponse = Invoke-GhApi -Endpoint "repos/$Repository/pulls?head=$([uri]::EscapeDataString(($Repository.Split('/')[0] + ':' + $branchName)))&state=open&per_page=1" -AllowNotFound
        $pullRequest = @($pullRequestResponse | Where-Object { $null -ne $_ }) | Select-Object -First 1
        $commitResponse = if ($branchName -eq $DefaultBranch) {
            Invoke-GhApi -Endpoint "repos/$Repository/commits?sha=$([uri]::EscapeDataString($branchName))&per_page=8" -AllowNotFound
        }
        else {
            Get-OptionalObjectPropertyValue -InputObject $comparison -PropertyName 'commits'
        }
        $runResponse = Invoke-GhApi -Endpoint "repos/$Repository/actions/runs?branch=$([uri]::EscapeDataString($branchName))&per_page=30" -AllowNotFound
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

        $checkStatus = if (@($branchRuns | Where-Object {
                    [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'conclusion') -in @('failure', 'cancelled', 'timed_out', 'action_required')
                }).Count) {
            'failed'
        }
        elseif (@($branchRuns | Where-Object {
                    [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -in @('queued', 'in_progress', 'waiting')
                }).Count) {
            'pending'
        }
        else {
            'success'
        }
        $pullRequestState = if ($pullRequest) {
            [pscustomobject]@{
                Number = [int]$pullRequest.number
                Title = [string]$pullRequest.title
                Url = [string]$pullRequest.html_url
                Draft = [bool]$pullRequest.draft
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
            -ReleaseByCommit $releaseByCommit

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
                    [pscustomobject]@{ Environment = $environment.Name; Status = 'Pending approval'; Branch = $branch.Name }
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
        [Parameter()][System.Collections.IDictionary]$ReleaseByCommit = @{}
    )

    $names = @()
    $development = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'developmentEnvironment'
    if (-not [string]::IsNullOrWhiteSpace([string]$development)) { $names += [string]$development }
    $deployment = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'deploymentEnvironments'
    $names += @($deployment | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    foreach ($name in $names) {
        $deployments = @(Invoke-GhApi -Endpoint "repos/$Repository/deployments?environment=$([uri]::EscapeDataString($name))&per_page=20" -AllowNotFound)
        $latest = $null
        $failures = [System.Collections.Generic.List[object]]::new()
        $latestSuccessfulDeploymentFound = $false
        foreach ($deployment in $deployments | Sort-Object { Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'created_at' } -Descending) {
            $deploymentId = Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'id'
            $deploymentSha = [string](Get-OptionalObjectPropertyValue -InputObject $deployment -PropertyName 'sha')
            $statuses = @(Invoke-GhApi -Endpoint "repos/$Repository/deployments/$deploymentId/statuses" -AllowNotFound)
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
        $pendingRuns = @($Runs | Where-Object {
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -eq 'waiting' -or
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -eq 'pending'
            })
        [pscustomobject]@{
            Name = $name
            IsDevelopment = ([string]$name -eq [string]$development)
            LatestDeployment = $latest
            SubsequentFailures = @($failures)
            PendingApproval = $pendingRuns.Count -gt 0
            ApprovalId = $null
            PendingDeployments = @($pendingRuns | ForEach-Object {
                    $pendingSha = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'head_sha')
                    [pscustomobject]@{
                        Tag = if ($pendingSha) { [string]$ReleaseByCommit[$pendingSha.ToLowerInvariant()] } else { '' }
                        DisplayName = $pendingSha
                        CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'created_at')
                        Url = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'html_url')
                    }
                })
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
            [Parameter()][string]$SelectedCommit
        )

        if ($Operation -notin @('export', 'import')) {
            throw "GitHub dashboard operation '$Operation' is not supported."
        }

        $workflow = if ($Operation -eq 'export') { 'EXPORT.yml' } else { 'IMPORT.yml' }
        $dispatchRef = if ($Operation -eq 'import' -and -not [string]::IsNullOrWhiteSpace($SelectedCommit)) {
            $SelectedCommit.Trim()
        }
        else {
            $Branch
        }
        $body = @{ ref = $dispatchRef }
        if ($Operation -eq 'export') {
            $commitMessage = if ([string]::IsNullOrWhiteSpace($ExportCommitMessage)) {
                "Dashboard export for $Branch"
            }
            else {
                $ExportCommitMessage.Trim()
            }
            $body.inputs = @{ 'commit-message' = $commitMessage }
        }
        Invoke-GhApi `
            -Endpoint "repos/$Repository/actions/workflows/$workflow/dispatches" `
            -Method 'POST' `
            -Body $body | Out-Null
}
