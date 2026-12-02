function Invoke-AzDoDashboardApi {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][ValidateSet('Get', 'Post', 'Patch')][string]$Method = 'Get',
        [Parameter()][object]$Body
    )
    $parameters = @{
        Uri = $Uri
        Method = $Method
        Headers = @{ Authorization = "Bearer $AccessToken" }
        ErrorAction = 'Stop'
    }
    if ($null -ne $Body) {
        $parameters.Body = $Body | ConvertTo-Json -Depth 10 -Compress
        $parameters.ContentType = 'application/json'
    }
    Invoke-RestMethod @parameters
}

function Get-AzDoDashboardSnapshot {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Repository,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter()][string]$DefaultBranch = 'main'
    )

    $repoId = [string]$Repository.id
    $branchConfigurationMap = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'branches'
    if ($branchConfigurationMap -isnot [System.Collections.IDictionary]) {
        return Get-SetupDashboardSnapshotModel -Provider azDO -Repository ([string]$Repository.name) -Branches @()
    }

    $branches = [System.Collections.Generic.List[object]]::new()
    foreach ($configuredName in $branchConfigurationMap.Keys) {
        $branchName = [string]$configuredName
        $buildUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds?repositoryId=$repoId&branchName=$([uri]::EscapeDataString("refs/heads/$branchName"))&`$top=30&queryOrder=finishTimeDescending&api-version=7.1"
        $builds = @(Invoke-AzDoDashboardApi -Uri $buildUri -AccessToken $AccessToken).value
        $pullRequestUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/git/repositories/$repoId/pullrequests?searchCriteria.sourceRefName=$([uri]::EscapeDataString("refs/heads/$branchName"))&searchCriteria.targetRefName=$([uri]::EscapeDataString("refs/heads/$DefaultBranch"))&searchCriteria.status=active&`$top=1&api-version=7.1"
        $pullRequest = @((Invoke-AzDoDashboardApi -Uri $pullRequestUri -AccessToken $AccessToken).value | Where-Object { $null -ne $_.pullRequestId }) | Select-Object -First 1
        $checkStatus = if (@($builds | Where-Object { [string]$_.result -in @('failed', 'canceled', 'partiallySucceeded') }).Count) { 'failed' } elseif (@($builds | Where-Object { [string]$_.status -in @('notStarted', 'inProgress') }).Count) { 'pending' } else { 'success' }
        $commits = @($builds | Select-Object -First 8 | ForEach-Object {
                $buildStatus = if ([string]$_.status -in @('notStarted', 'inProgress')) { 'running' } elseif ([string]$_.result -eq 'succeeded') { 'success' } else { 'failed' }
                [pscustomobject]@{
                    Id = [string]$_.sourceVersion.Substring(0, [Math]::Min(8, ([string]$_.sourceVersion).Length))
                    Message = [string]$_.buildNumber
                    CreatedAt = [string]$_.startTime
                    Url = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString([string]$Repository.name))/commit/$([string]$_.sourceVersion)"
                    Build = [pscustomobject]@{
                        Status = $buildStatus
                        Name = [string]$_.buildNumber
                        Tag = if ($buildStatus -eq 'success') { [string]$_.buildNumber } else { '' }
                        Url = [string]$_.url
                    }
                }
            })
        $pullRequestState = if ($pullRequest) {
            [pscustomobject]@{
                Number = [int]$pullRequest.pullRequestId
                Title = [string]$pullRequest.title
                Url = [string]$pullRequest.url
                Draft = [bool]$pullRequest.isDraft
                CheckStatus = $checkStatus
            }
        } else { $null }
        $environments = Get-AzDoDashboardEnvironment `
            -BranchName $branchName -BranchConfiguration $branchConfigurationMap[$configuredName] -Builds $builds
        $branches.Add([pscustomobject]@{
                Name = $branchName
                Url = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString([string]$Repository.name))?version=GB$([uri]::EscapeDataString($branchName))"
                CompareUrl = if ($branchName -ne $DefaultBranch) { "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString([string]$Repository.name))/compare?baseVersion=GB$([uri]::EscapeDataString($DefaultBranch))&targetVersion=GB$([uri]::EscapeDataString($branchName))" } else { $null }
                AheadBy = 0
                BehindBy = 0
                PullRequest = $pullRequestState
                CreatePullRequestUrl = if (-not $pullRequestState) { "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString([string]$Repository.name))/pullrequestcreate?sourceRef=$([uri]::EscapeDataString("refs/heads/$branchName"))&targetRef=$([uri]::EscapeDataString("refs/heads/$DefaultBranch"))" } else { $null }
                Commits = $commits
                Environments = $environments
                RunningJobs = @($builds | Where-Object { [string]$_.status -in @('notStarted', 'inProgress') } | ForEach-Object {
                        [pscustomobject]@{ Name = [string]$_.buildNumber; Status = [string]$_.status; Url = [string]$_.url }
                    })
            })
    }

    $approvalUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/pipelines/approvals?state=pending&api-version=7.1"
    $approvals = @((Invoke-AzDoDashboardApi -Uri $approvalUri -AccessToken $AccessToken).value | ForEach-Object {
            [pscustomobject]@{ Id = [string]$_.id; Environment = [string]$_.environment.name; Status = 'Pending approval'; Branch = [string]$_.pipeline.name }
        })
    foreach ($branch in $branches) {
        foreach ($environment in $branch.Environments) {
            $approval = $approvals | Where-Object { [string]$_.Environment -eq [string]$environment.Name } | Select-Object -First 1
            if ($null -ne $approval) {
                $environment.PendingApproval = $true
                $environment.ApprovalId = $approval.Id
            }
        }
    }
    Get-SetupDashboardSnapshotModel -Provider azDO -Repository ([string]$Repository.name) -Branches $branches -PendingApprovals $approvals
}

function Get-AzDoDashboardEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter(Mandatory)][System.Collections.IDictionary]$BranchConfiguration,
        [Parameter()][object[]]$Builds = @()
    )

    $names = @()
    $development = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'developmentEnvironment'
    if (-not [string]::IsNullOrWhiteSpace([string]$development)) { $names += [string]$development }
    $deployment = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'deploymentEnvironments'
    $names += @($deployment | ForEach-Object { [string]$_ } | Where-Object { $_ })
    foreach ($name in $names) {
        $latest = $Builds | Where-Object { [string]$_.result -eq 'succeeded' } | Select-Object -First 1
        $failures = @($Builds | Where-Object { [string]$_.result -in @('failed', 'partiallySucceeded') })
        [pscustomobject]@{
            Name = $name
            IsDevelopment = ([string]$name -eq [string]$development)
            LatestDeployment = if ($latest) {
                [pscustomobject]@{ Status = 'success'; DisplayName = [string]$latest.buildNumber; Tag = [string]$latest.buildNumber; CreatedAt = [string]$latest.finishTime; Branch = $BranchName; Url = [string]$latest._links.web.href }
            } else { $null }
            SubsequentFailures = @($failures | ForEach-Object {
                    [pscustomobject]@{ Status = 'failure'; DisplayName = [string]$_.buildNumber; CreatedAt = [string]$_.finishTime; Branch = $BranchName }
                })
            PendingApproval = $false
            ApprovalId = $null
        }
    }
    }

function Invoke-AzDoDashboardAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][ValidateSet('export', 'import', 'approve')][string]$Operation,
        [Parameter()][string]$ApprovalId
    )

    $base = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))"
    if ($Operation -eq 'approve') {
        if ([string]::IsNullOrWhiteSpace($ApprovalId)) {
            throw 'The pending Azure DevOps approval did not include an approval ID.'
        }
        Invoke-AzDoDashboardApi `
            -Uri "$base/_apis/pipelines/approvals/$ApprovalId" `
            -AccessToken $AccessToken `
            -Method Patch `
            -Body @{ status = 'approved'; comment = 'Approved from the ALM4Dataverse dashboard.' } | Out-Null
        return
    }

    $pipelineName = "$RepositoryName-$($Operation.ToUpperInvariant())"
    $definitionUri = "$base/_apis/build/definitions?name=$([uri]::EscapeDataString($pipelineName))&api-version=7.1"
    $definition = @((Invoke-AzDoDashboardApi -Uri $definitionUri -AccessToken $AccessToken).value) | Select-Object -First 1
    if ($null -eq $definition) {
        throw "Could not find the Azure DevOps $Operation pipeline '$pipelineName'."
    }
    Invoke-AzDoDashboardApi `
        -Uri "$base/_apis/build/builds?api-version=7.1" `
        -AccessToken $AccessToken `
        -Method Post `
        -Body @{ definition = @{ id = [int]$definition.id }; sourceBranch = "refs/heads/$Branch" } | Out-Null
}
