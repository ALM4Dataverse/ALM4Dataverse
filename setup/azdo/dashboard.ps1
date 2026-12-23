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
        $parameters.Body = ConvertTo-Json -InputObject $Body -Depth 10 -Compress
        $parameters.ContentType = 'application/json'
    }
    Invoke-RestMethod @parameters
}

function Get-AzDoDashboardEnvironmentStageName {
    # Mirrors the identifier expression in the generated deploy-environment stage.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$EnvironmentName)

    $identifier = $EnvironmentName.Replace(' ', '_').Replace('-', '_').Replace('.', '_').Replace('(', '_').Replace(')', '_').Replace('/', '_')
    return "Deploy_$identifier"
}

function Get-AzDoDashboardPipelineDefinition {
    [CmdletBinding()]
    [OutputType([System.Array])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$PipelineName,
        [Parameter(Mandatory)][string]$AccessToken
    )

    $definitionUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/definitions?name=$([uri]::EscapeDataString($PipelineName))&api-version=7.1"
    $definitionResponse = Invoke-AzDoDashboardApi -Uri $definitionUri -AccessToken $AccessToken
    @((Get-OptionalObjectPropertyValue -InputObject $definitionResponse -PropertyName 'value') | Where-Object {
            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -ceq $PipelineName
        } | Select-Object -First 1)
}

function Get-AzDoDashboardBuildUrl {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][object]$Build
    )

    $buildLinks = Get-OptionalObjectPropertyValue -InputObject $Build -PropertyName '_links'
    $webLink = Get-OptionalObjectPropertyValue -InputObject $buildLinks -PropertyName 'web'
    $webUrl = [string](Get-OptionalObjectPropertyValue -InputObject $webLink -PropertyName 'href')
    if (-not [string]::IsNullOrWhiteSpace($webUrl)) {
        return $webUrl
    }

    $buildId = [string](Get-OptionalObjectPropertyValue -InputObject $Build -PropertyName 'id')
    if ($buildId -match '^\d+$') {
        return "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_build/results?buildId=$buildId"
    }
    return ''
}

function Get-AzDoDashboardBuildStatus {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][object]$Build)

    $status = [string](Get-OptionalObjectPropertyValue -InputObject $Build -PropertyName 'status')
    if ($status -in @('notStarted', 'inProgress')) { return 'running' }
    $result = [string](Get-OptionalObjectPropertyValue -InputObject $Build -PropertyName 'result')
    if ($result -eq 'succeeded') { return 'success' }
    if ($result -in @('failed', 'canceled', 'partiallySucceeded')) { return 'failed' }
    'unknown'
}

function Get-AzDoDashboardPullRequestCheckStatus {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][string]$PullRequestId,
        [Parameter()][string]$ProjectId,
        [Parameter(Mandatory)][string]$AccessToken
    )

    $base = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/git/repositories/$([uri]::EscapeDataString($RepositoryId))/pullRequests/$PullRequestId"
    $latestIterationId = $null
    $statusSourceUnavailable = $false
    try {
        $iterationsUri = "$base/iterations?api-version=7.1"
        $iterationsResponse = Invoke-AzDoDashboardApi -Uri $iterationsUri -AccessToken $AccessToken
        $latestIteration = @((Get-OptionalObjectPropertyValue -InputObject $iterationsResponse -PropertyName 'value') |
            Sort-Object -Property { [int](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'id') } -Descending |
            Select-Object -First 1)
        if ($latestIteration.Count -gt 0) {
            $latestIterationId = [int](Get-OptionalObjectPropertyValue -InputObject $latestIteration[0] -PropertyName 'id')
        }
    } catch {
        Write-Verbose "Could not retrieve Azure DevOps pull request iterations for '$PullRequestId': $($_.Exception.Message)"
        $statusSourceUnavailable = $true
    }

    try {
        $statusesUri = "$base/statuses?api-version=7.1"
        $statusesResponse = Invoke-AzDoDashboardApi -Uri $statusesUri -AccessToken $AccessToken
        $statuses = @((Get-OptionalObjectPropertyValue -InputObject $statusesResponse -PropertyName 'value') | Where-Object {
                $iterationId = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'iterationId'
                if ($null -eq $iterationId -or [string]::IsNullOrWhiteSpace([string]$iterationId) -or [int]$iterationId -eq 0) {
                    $true
                } elseif ($null -ne $latestIterationId) {
                    [int]$iterationId -eq $latestIterationId
                } else { $false }
            })
    } catch {
        Write-Verbose "Could not retrieve Azure DevOps pull request statuses for '$PullRequestId': $($_.Exception.Message)"
        $statuses = @()
        $statusSourceUnavailable = $true
    }

    $states = [System.Collections.Generic.List[string]]::new()
    if ($statusSourceUnavailable) {
        [void]$states.Add('unknown')
    }
    foreach ($status in $statuses) {
        $state = [string](Get-OptionalObjectPropertyValue -InputObject $status -PropertyName 'state')
        switch ($state) {
            { $_ -in @('failed', 'error') } { [void]$states.Add('failed') }
            { $_ -in @('pending', 'notSet') } { [void]$states.Add('pending') }
            'succeeded' { [void]$states.Add('success') }
            'notApplicable' { }
            default { [void]$states.Add('unknown') }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($ProjectId)) {
        $artifactId = [uri]::EscapeDataString("vstfs:///CodeReview/CodeReviewId/$ProjectId/$PullRequestId")
        $evaluationsUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/policy/evaluations?artifactId=$artifactId&api-version=7.1-preview.1"
        try {
            $evaluationsResponse = Invoke-AzDoDashboardApi -Uri $evaluationsUri -AccessToken $AccessToken
            $evaluations = Get-OptionalObjectPropertyValue -InputObject $evaluationsResponse -PropertyName 'value'
            foreach ($evaluation in @($evaluations)) {
                $configuration = Get-OptionalObjectPropertyValue -InputObject $evaluation -PropertyName 'configuration'
                if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'isEnabled') -or
                    -not [bool](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'isBlocking') -or
                    [bool](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'isDeleted')) {
                    continue
                }
                $state = [string](Get-OptionalObjectPropertyValue -InputObject $evaluation -PropertyName 'status')
                switch ($state) {
                    { $_ -in @('rejected', 'broken') } { [void]$states.Add('failed') }
                    { $_ -in @('queued', 'running') } { [void]$states.Add('pending') }
                    'approved' { [void]$states.Add('success') }
                    'notApplicable' { }
                    default { [void]$states.Add('unknown') }
                }
            }
        } catch {
            Write-Verbose "Could not retrieve Azure DevOps pull request policy evaluations for '$PullRequestId': $($_.Exception.Message)"
            [void]$states.Add('unknown')
        }
    }

    if ($states.Count -eq 0) { return 'unknown' }
    if (@($states | Where-Object { $_ -in @('failed', 'error') }).Count -gt 0) { return 'failed' }
    if (@($states | Where-Object { $_ -eq 'pending' }).Count -gt 0) { return 'pending' }
    if (@($states | Where-Object { $_ -eq 'success' }).Count -gt 0 -and
        @($states | Where-Object { $_ -notin @('success', 'unknown') }).Count -eq 0 -and
        @($states | Where-Object { $_ -eq 'unknown' }).Count -eq 0) {
        return 'success'
    }
    'unknown'
}

function Get-AzDoDashboardRunningDeploymentJob {
    [CmdletBinding()]
    [OutputType([System.Array], [object[]])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$RepositoryId,
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter(Mandatory)][string]$DeploymentDefinitionId,
        [Parameter(Mandatory)][object]$BranchConfiguration,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][AllowEmptyCollection()][object[]]$PendingApprovals = @()
    )

    $environmentNames = @(
        (Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'deploymentEnvironments') |
            ForEach-Object { [string]$_ } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
    if ($environmentNames.Count -eq 0) { return @() }

    $branchPath = [uri]::EscapeDataString("refs/heads/$BranchName")
    $buildsUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds?definitions=$DeploymentDefinitionId&repositoryId=$([uri]::EscapeDataString($RepositoryId))&branchName=$branchPath&statusFilter=inProgress&`$top=100&queryOrder=queueTimeDescending&api-version=7.1"
    $buildsResponse = Invoke-AzDoDashboardApi -Uri $buildsUri -AccessToken $AccessToken
    $runningBuilds = @((Get-OptionalObjectPropertyValue -InputObject $buildsResponse -PropertyName 'value') | Where-Object {
            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -eq 'inProgress' -and
            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'sourceBranch') -ieq "refs/heads/$BranchName"
        })
    $jobs = [System.Collections.Generic.List[object]]::new()

    foreach ($build in $runningBuilds) {
        $buildId = [string](Get-OptionalObjectPropertyValue -InputObject $build -PropertyName 'id')
        if ([string]::IsNullOrWhiteSpace($buildId)) { continue }
        try {
            $timelineUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds/$buildId/timeline?api-version=7.1"
            $timelineResponse = Invoke-AzDoDashboardApi -Uri $timelineUri -AccessToken $AccessToken
            $timelineRecords = @(Get-OptionalObjectPropertyValue -InputObject $timelineResponse -PropertyName 'records')
            foreach ($stage in @($timelineRecords | Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'type') -eq 'Stage' -and
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'state') -eq 'inProgress'
                    })) {
                $stageName = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'name')
                $stageIdentifier = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'identifier')
                # This mirrors the generated DEPLOY stage identifier, so environment mapping is based on the run timeline rather than timing or branch guesses.
                $matchingEnvironments = @($environmentNames | Where-Object {
                        $identifier = $_.Replace(' ', '_').Replace('-', '_').Replace('.', '_').Replace('(', '_').Replace(')', '_').Replace('/', '_')
                        "Deploy_$identifier" -ceq $stageName -or "Deploy_$identifier" -ceq $stageIdentifier
                    })
                if ($matchingEnvironments.Count -ne 1) { continue }

                $stageId = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'id')
                $deploymentJobs = @($timelineRecords | Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'type') -eq 'Job' -and
                        (
                            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -ieq 'Deploy' -or
                            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'identifier') -ieq 'Deploy'
                        ) -and
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'parentId') -eq $stageId -and
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'state') -eq 'inProgress'
                    })
                if ($deploymentJobs.Count -eq 0) { continue }

                $buildLinks = Get-OptionalObjectPropertyValue -InputObject $build -PropertyName '_links'
                $webLink = Get-OptionalObjectPropertyValue -InputObject $buildLinks -PropertyName 'web'
                $buildUrl = [string](Get-OptionalObjectPropertyValue -InputObject $webLink -PropertyName 'href')
                if ([string]::IsNullOrWhiteSpace($buildUrl)) {
                    $buildUrl = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_build/results?buildId=$buildId"
                }
                [void]$jobs.Add([pscustomobject]@{
                        Name = 'DEPLOY'
                        Status = 'inProgress'
                        Environment = $matchingEnvironments[0]
                        Url = $buildUrl
                    })
            }
        } catch {
            Write-Verbose "Could not retrieve the Azure DevOps deployment timeline for build '$buildId': $($_.Exception.Message)"
        }
    }

    $pipelineApproval = @($PendingApprovals | Where-Object {
            $approvalPipeline = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'pipeline'
            [string](Get-OptionalObjectPropertyValue -InputObject $approvalPipeline -PropertyName 'id') -eq $DeploymentDefinitionId
        })
    if ($pipelineApproval.Count -eq 1) {
        $approvalId = [string](Get-OptionalObjectPropertyValue -InputObject $pipelineApproval[0] -PropertyName 'id')
        if (-not [string]::IsNullOrWhiteSpace($approvalId)) {
            $pipelineRunsUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/pipelines/$([uri]::EscapeDataString($DeploymentDefinitionId))/runs?`$top=100&api-version=7.1"
            $pipelineRunsResponse = Invoke-AzDoDashboardApi -Uri $pipelineRunsUri -AccessToken $AccessToken
            $pipelineRuns = @(Get-OptionalObjectPropertyValue -InputObject $pipelineRunsResponse -PropertyName 'value')
            $pendingRunCandidates = [System.Collections.Generic.List[object]]::new()

            foreach ($pipelineRun in @($pipelineRuns | Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'state') -eq 'inProgress'
                    })) {
                $buildId = [string](Get-OptionalObjectPropertyValue -InputObject $pipelineRun -PropertyName 'id')
                if ($buildId -notmatch '^\d+$') { continue }

                $buildUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds/${buildId}?api-version=7.1"
                $build = Invoke-AzDoDashboardApi -Uri $buildUri -AccessToken $AccessToken
                $buildRepository = Get-OptionalObjectPropertyValue -InputObject $build -PropertyName 'repository'
                $buildDefinition = Get-OptionalObjectPropertyValue -InputObject $build -PropertyName 'definition'
                if ([string](Get-OptionalObjectPropertyValue -InputObject $buildRepository -PropertyName 'id') -ne $RepositoryId -or
                    [string](Get-OptionalObjectPropertyValue -InputObject $build -PropertyName 'sourceBranch') -ine "refs/heads/$BranchName" -or
                    [string](Get-OptionalObjectPropertyValue -InputObject $buildDefinition -PropertyName 'id') -ne $DeploymentDefinitionId) {
                    continue
                }

                $timelineUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds/$buildId/timeline?api-version=7.1"
                $timelineResponse = Invoke-AzDoDashboardApi -Uri $timelineUri -AccessToken $AccessToken
                $timelineRecords = @(Get-OptionalObjectPropertyValue -InputObject $timelineResponse -PropertyName 'records')
                foreach ($stage in @($timelineRecords | Where-Object {
                            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'type') -eq 'Stage' -and
                            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'state') -eq 'pending'
                        })) {
                    $stageName = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'name')
                    $stageIdentifier = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'identifier')
                    $matchingEnvironments = @($environmentNames | Where-Object {
                            $identifier = $_.Replace(' ', '_').Replace('-', '_').Replace('.', '_').Replace('(', '_').Replace(')', '_').Replace('/', '_')
                            "Deploy_$identifier" -ceq $stageName -or "Deploy_$identifier" -ceq $stageIdentifier
                        })
                    if ($matchingEnvironments.Count -ne 1) { continue }

                    $buildLinks = Get-OptionalObjectPropertyValue -InputObject $build -PropertyName '_links'
                    $webLink = Get-OptionalObjectPropertyValue -InputObject $buildLinks -PropertyName 'web'
                    $buildUrl = [string](Get-OptionalObjectPropertyValue -InputObject $webLink -PropertyName 'href')
                    if ([string]::IsNullOrWhiteSpace($buildUrl)) {
                        $buildUrl = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_build/results?buildId=$buildId"
                    }
                    $pendingRunCandidates.Add([pscustomobject]@{
                            RunId = $buildId
                            ApprovalId = $approvalId
                            Environment = $matchingEnvironments[0]
                            CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $pipelineRun -PropertyName 'createdDate')
                            Url = $buildUrl
                        })
                }
            }

            if ($pendingRunCandidates.Count -eq 1) {
                $candidate = $pendingRunCandidates[0]
                [void]$jobs.Add([pscustomobject]@{
                        Name = 'DEPLOY'
                        Status = 'waiting'
                        Environment = $candidate.Environment
                        ApprovalId = $candidate.ApprovalId
                        RunId = $candidate.RunId
                        Url = $candidate.Url
                    })
            }
        }
    }

    @($jobs)
}

function Get-AzDoDashboardEnvironment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter(Mandatory)][object]$BranchConfiguration,
        [Parameter()][string]$DeploymentDefinitionId,
        [Parameter(Mandatory)][string]$AccessToken
    )

    $branchName = $BranchName
    $names = @()
    $development = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'developmentEnvironment'
    if (-not [string]::IsNullOrWhiteSpace([string]$development)) { $names += [string]$development }
    $deployment = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'deploymentEnvironments'
    $names += @($deployment | ForEach-Object { [string]$_ } | Where-Object { $_ })

    foreach ($name in @($names | Select-Object -Unique)) {
        $records = @()
        if (-not [string]::IsNullOrWhiteSpace($DeploymentDefinitionId)) {
            $environmentUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/distributedtask/environments?name=$([uri]::EscapeDataString($name))&api-version=7.1-preview.1"
            $environmentResponse = Invoke-AzDoDashboardApi -Uri $environmentUri -AccessToken $AccessToken
            $environment = (Get-OptionalObjectPropertyValue -InputObject $environmentResponse -PropertyName 'value') | Where-Object {
                    [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -ceq $name
                } | Select-Object -First 1
            $environmentId = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'id')
            if (-not [string]::IsNullOrWhiteSpace($environmentId)) {
                $recordsUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/distributedtask/environments/$environmentId/environmentdeploymentrecords?top=100&api-version=7.1"
                $recordsResponse = Invoke-AzDoDashboardApi -Uri $recordsUri -AccessToken $AccessToken
                $records = @((Get-OptionalObjectPropertyValue -InputObject $recordsResponse -PropertyName 'value') | Where-Object {
                        $recordDefinition = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'definition'
                        [string](Get-OptionalObjectPropertyValue -InputObject $recordDefinition -PropertyName 'id') -eq $DeploymentDefinitionId
                    } | Sort-Object -Property @{
                        Expression = {
                            $timestamp = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'finishTime'
                            if ([string]::IsNullOrWhiteSpace([string]$timestamp)) {
                                $timestamp = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'startTime'
                            }
                            [string]$timestamp
                        }
                        Descending = $true
                    })
            }
        }

        $successfulRecords = @($records | Where-Object {
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'result') -in @('succeeded', 'succeededWithIssues')
            })
        $latest = $successfulRecords | Select-Object -First 1
        $latestTimestamp = if ($latest) {
            $timestamp = Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'finishTime'
            if ([string]::IsNullOrWhiteSpace([string]$timestamp)) {
                [string](Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'startTime')
            } else { [string]$timestamp }
        } else { $null }
        $failures = @($records | Where-Object {
                $result = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'result')
                $timestamp = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'finishTime'
                if ([string]::IsNullOrWhiteSpace([string]$timestamp)) {
                    $timestamp = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'startTime'
                }
                if ($result -in @('failed', 'canceled', 'abandoned')) {
                    if (-not $latest) { $true } else { [string]$timestamp -gt $latestTimestamp }
                } else { $false }
            })

        $toDeploymentItem = {
            param($Record, $Status)
            $owner = Get-OptionalObjectPropertyValue -InputObject $Record -PropertyName 'owner'
            $buildNumber = [string](Get-OptionalObjectPropertyValue -InputObject $Record -PropertyName 'buildNumber')
            $sourceVersion = [string](Get-OptionalObjectPropertyValue -InputObject $Record -PropertyName 'sourceVersion')
            $timestamp = Get-OptionalObjectPropertyValue -InputObject $Record -PropertyName 'finishTime'
            if ([string]::IsNullOrWhiteSpace([string]$timestamp)) {
                $timestamp = Get-OptionalObjectPropertyValue -InputObject $Record -PropertyName 'startTime'
            }
            [pscustomobject]@{
                Status = $Status
                DisplayName = if ($buildNumber) { $buildNumber } else { [string](Get-OptionalObjectPropertyValue -InputObject $owner -PropertyName 'name') }
                Tag = $buildNumber
                SourceCommit = $sourceVersion
                CreatedAt = [string]$timestamp
                Branch = $branchName
                Url = $null
            }
        }
        $isDevelopment = ([string]$name -eq [string]$development)
        [pscustomobject]@{
            Name = $name
            IsDevelopment = $isDevelopment
            CompareAvailable = -not $isDevelopment
            ScheduledAnalysis = (Test-SetupDashboardScheduledAnalysis -BranchConfiguration $BranchConfiguration -EnvironmentName $name)
            LatestDeployment = if ($latest) { & $toDeploymentItem $latest 'success' } else { $null }
            DeploymentHistory = @($successfulRecords | ForEach-Object { & $toDeploymentItem $_ 'success' })
            SubsequentFailures = @($failures | ForEach-Object { & $toDeploymentItem $_ 'failure' })
            PendingApproval = $false
            ApprovalId = $null
            PendingDeployments = @()
        }
    }
}

function Get-AzDoDashboardAnalysisStatusMap {
    <#
    .SYNOPSIS
        Finds the latest COMPARE stage result for each branch/environment target.
    .DESCRIPTION
        The generated analysis template names each stage 'Analyze <branch> / <environment>'.
        Recent COMPARE builds are inspected newest first through their timelines, which
        covers both scheduled runs with several stages and manual runs with one target.
        Missing pipelines and provider errors leave targets unassessed.
    .OUTPUTS
        System.Collections.Hashtable keyed by '<branch> / <environment>'.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Hashtable])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter()][AllowEmptyCollection()][string[]]$Targets = @()
    )

    $statusByTarget = @{}
    if (@($Targets).Count -eq 0) { return $statusByTarget }
    $comparePipelineName = "$RepositoryName-COMPARE"
    $definition = @(Get-AzDoDashboardPipelineDefinition `
            -Organization $Organization -Project $Project -PipelineName $comparePipelineName -AccessToken $AccessToken) | Select-Object -First 1
    $definitionId = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'id')
    if ([string]::IsNullOrWhiteSpace($definitionId)) { return $statusByTarget }

    $buildsUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds?definitions=$definitionId&`$top=8&queryOrder=finishTimeDescending&api-version=7.1"
    $buildsResponse = Invoke-AzDoDashboardApi -Uri $buildsUri -AccessToken $AccessToken
    $remainingTargets = @($Targets)
    $checkedBuilds = 0
    foreach ($build in @((Get-OptionalObjectPropertyValue -InputObject $buildsResponse -PropertyName 'value') | Where-Object { $null -ne $_ })) {
        if ($checkedBuilds -ge 6 -or $remainingTargets.Count -eq 0) { break }
        $buildId = [string](Get-OptionalObjectPropertyValue -InputObject $build -PropertyName 'id')
        if ([string]::IsNullOrWhiteSpace($buildId)) { continue }
        $checkedBuilds++
        try {
            $timelineUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds/$buildId/timeline?api-version=7.1"
            $timelineResponse = Invoke-AzDoDashboardApi -Uri $timelineUri -AccessToken $AccessToken
        }
        catch {
            Write-Verbose "Could not read COMPARE timeline for build '$buildId': $($_.Exception.Message)"
            continue
        }
        $buildUrl = Get-AzDoDashboardBuildUrl -Organization $Organization -Project $Project -Build $build
        foreach ($stage in @((Get-OptionalObjectPropertyValue -InputObject $timelineResponse -PropertyName 'records') | Where-Object { $null -ne $_ })) {
            if ([string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'type') -ne 'Stage') { continue }
            $stageName = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'name')
            $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'displayName')
            $targetMatch = [regex]::Match($stageName, '^Analyze (?<target>.+)$')
            if (-not $targetMatch.Success) {
                $targetMatch = [regex]::Match($displayName, '^Analyze (?<target>.+)$')
            }
            if (-not $targetMatch.Success) { continue }
            $target = $targetMatch.Groups['target'].Value
            if ($statusByTarget.ContainsKey($target)) { continue }

            $state = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'state')
            $result = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'result')
            $normalizedStatus = if ($state -in @('inProgress', 'notStarted')) {
                'running'
            }
            elseif ($result -eq 'succeeded') {
                'succeeded'
            }
            elseif ($result -in @('failed', 'partiallySucceeded', 'canceled')) {
                'failed'
            }
            else {
                'unknown'
            }
            $statusByTarget[$target] = [pscustomobject]@{
                Status      = $normalizedStatus
                Detail      = if ($result) { $result } else { $state }
                CompletedAt = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'finishTime')
                StartedAt   = [string](Get-OptionalObjectPropertyValue -InputObject $stage -PropertyName 'startTime')
                Url         = $buildUrl
            }
            $remainingTargets = @($remainingTargets | Where-Object { $_ -ne $target })
        }
    }
    return $statusByTarget
}

function Get-AzDoDashboardSnapshot {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][object]$Repository,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Configuration,
        [Parameter()][string]$DefaultBranch = 'main',
        [Parameter()][string]$RepositoryRoot = ''
    )

    $repoId = [string](Get-OptionalObjectPropertyValue -InputObject $Repository -PropertyName 'id')
    $repositoryName = [string](Get-OptionalObjectPropertyValue -InputObject $Repository -PropertyName 'name')
    $issues = if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
        @()
    }
    else {
        @(Get-SetupConfigurationWarningIssue -Configuration $Configuration -RepositoryRoot $RepositoryRoot)
    }
    $branchConfigurationMap = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'branches'
    if ($branchConfigurationMap -isnot [System.Collections.IDictionary]) {
        return Get-SetupDashboardSnapshotModel -Provider azDO -Repository $repositoryName -Branches @() -Issues $issues
    }

    $branches = [System.Collections.Generic.List[object]]::new()
    $approvalUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/pipelines/approvals?state=pending&api-version=7.1"
    $approvalResponse = Invoke-AzDoDashboardApi -Uri $approvalUri -AccessToken $AccessToken
    $approvalValues = @(Get-OptionalObjectPropertyValue -InputObject $approvalResponse -PropertyName 'value')

    foreach ($configuredName in $branchConfigurationMap.Keys) {
        $branchName = [string]$configuredName
        $branchPath = [uri]::EscapeDataString("refs/heads/$branchName")
        $buildDefinitionName = "$repositoryName-BUILD"
        $buildDefinition = @(Get-AzDoDashboardPipelineDefinition `
                -Organization $Organization -Project $Project -PipelineName $buildDefinitionName -AccessToken $AccessToken) | Select-Object -First 1
        $buildDefinitionId = [string](Get-OptionalObjectPropertyValue -InputObject $buildDefinition -PropertyName 'id')
        $builds = @()
        if (-not [string]::IsNullOrWhiteSpace($buildDefinitionId)) {
            $buildUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds?definitions=$buildDefinitionId&repositoryId=$([uri]::EscapeDataString($repoId))&branchName=$branchPath&`$top=50&queryOrder=finishTimeDescending&api-version=7.1"
            $buildResponse = Invoke-AzDoDashboardApi -Uri $buildUri -AccessToken $AccessToken
            $builds = @(Get-OptionalObjectPropertyValue -InputObject $buildResponse -PropertyName 'value')
        }

        $commitUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/git/repositories/$([uri]::EscapeDataString($repoId))/commits?searchCriteria.itemVersion.version=$([uri]::EscapeDataString($branchName))&searchCriteria.itemVersion.versionType=branch&`$top=30&api-version=7.1"
        $commitResponse = Invoke-AzDoDashboardApi -Uri $commitUri -AccessToken $AccessToken
        $gitCommits = @(Get-OptionalObjectPropertyValue -InputObject $commitResponse -PropertyName 'value')
        $commits = @($gitCommits | Select-Object -First 8 | ForEach-Object {
                $commitId = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'commitId')
                $matchingBuild = @($builds | Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'sourceVersion') -ieq $commitId
                    } | Select-Object -First 1)
                $build = $null
                if ($matchingBuild.Count -gt 0) { $build = $matchingBuild[0] }
                $buildStatus = if ($build) { Get-AzDoDashboardBuildStatus -Build $build } else { $null }
                $buildLinks = Get-OptionalObjectPropertyValue -InputObject $build -PropertyName '_links'
                $webLink = Get-OptionalObjectPropertyValue -InputObject $buildLinks -PropertyName 'web'
                $author = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'author'
                $commitDate = Get-OptionalObjectPropertyValue -InputObject $author -PropertyName 'date'
                if ([string]::IsNullOrWhiteSpace([string]$commitDate)) {
                    $committer = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'committer'
                    $commitDate = Get-OptionalObjectPropertyValue -InputObject $committer -PropertyName 'date'
                }
                $buildNumber = [string](Get-OptionalObjectPropertyValue -InputObject $build -PropertyName 'buildNumber')
                [pscustomobject]@{
                    Id = $commitId
                    Sha = $commitId
                    Message = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'comment')
                    CreatedAt = [string]$commitDate
                    Url = if ($commitId) { "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString($repositoryName))/commit/$commitId" } else { $null }
                    Build = if ($build) {
                        [pscustomobject]@{
                            Status = $buildStatus
                            Name = $buildNumber
                            Tag = if ($buildStatus -eq 'success') { $buildNumber } else { '' }
                            RunId = [string](Get-OptionalObjectPropertyValue -InputObject $build -PropertyName 'id')
                            Url = [string](Get-OptionalObjectPropertyValue -InputObject $webLink -PropertyName 'href')
                        }
                    } else { $null }
                }
            })

        $pullRequestUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/git/repositories/$([uri]::EscapeDataString($repoId))/pullrequests?searchCriteria.sourceRefName=$branchPath&searchCriteria.targetRefName=$([uri]::EscapeDataString("refs/heads/$DefaultBranch"))&searchCriteria.status=active&`$top=1&api-version=7.1"
        $pullRequestResponse = Invoke-AzDoDashboardApi -Uri $pullRequestUri -AccessToken $AccessToken
        $pullRequestValues = Get-OptionalObjectPropertyValue -InputObject $pullRequestResponse -PropertyName 'value'
        $pullRequest = @($pullRequestValues | Where-Object {
                $null -ne (Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'pullRequestId')
            } | Select-Object -First 1)
        if ($pullRequest.Count -gt 0) { $pullRequest = $pullRequest[0] } else { $pullRequest = $null }

        $pullRequestState = if ($pullRequest) {
            $pullRequestRepository = Get-OptionalObjectPropertyValue -InputObject $pullRequest -PropertyName 'repository'
            $pullRequestProject = Get-OptionalObjectPropertyValue -InputObject $pullRequestRepository -PropertyName 'project'
            $pullRequestId = [string](Get-OptionalObjectPropertyValue -InputObject $pullRequest -PropertyName 'pullRequestId')
            [pscustomobject]@{
                Number = [int]$pullRequestId
                Title = [string](Get-OptionalObjectPropertyValue -InputObject $pullRequest -PropertyName 'title')
                Url = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString($repositoryName))/pullrequest/$([uri]::EscapeDataString($pullRequestId))"
                Draft = [bool](Get-OptionalObjectPropertyValue -InputObject $pullRequest -PropertyName 'isDraft')
                CheckStatus = Get-AzDoDashboardPullRequestCheckStatus `
                    -Organization $Organization `
                    -Project $Project `
                    -RepositoryId $repoId `
                    -PullRequestId $pullRequestId `
                    -ProjectId ([string](Get-OptionalObjectPropertyValue -InputObject $pullRequestProject -PropertyName 'id')) `
                    -AccessToken $AccessToken
            }
        } else { $null }

        $aheadBy = $null
        $behindBy = $null
        if ($branchName -eq $DefaultBranch) {
            $aheadBy = 0
            $behindBy = 0
        } else {
            $diffUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/git/repositories/$([uri]::EscapeDataString($repoId))/diffs/commits?baseVersion=$([uri]::EscapeDataString($DefaultBranch))&baseVersionType=branch&targetVersion=$([uri]::EscapeDataString($branchName))&targetVersionType=branch&api-version=7.1"
            try {
                $diffResponse = Invoke-AzDoDashboardApi -Uri $diffUri -AccessToken $AccessToken
                $diffAhead = Get-OptionalObjectPropertyValue -InputObject $diffResponse -PropertyName 'aheadCount'
                $diffBehind = Get-OptionalObjectPropertyValue -InputObject $diffResponse -PropertyName 'behindCount'
                if ($null -ne $diffAhead -and $null -ne $diffBehind) {
                    $aheadBy = [int]$diffAhead
                    $behindBy = [int]$diffBehind
                }
            } catch {
                Write-Verbose "Could not retrieve Azure DevOps branch divergence for '$branchName': $($_.Exception.Message)"
            }
        }
        $compareUrl = if ($null -ne $aheadBy -and $null -ne $behindBy -and $branchName -ne $DefaultBranch) {
            "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString($repositoryName))/compare?baseVersion=GB$([uri]::EscapeDataString($DefaultBranch))&targetVersion=GB$([uri]::EscapeDataString($branchName))"
        } else { $null }

        $deployDefinitionName = "$repositoryName-DEPLOY-$branchName"
        $deployDefinition = @(Get-AzDoDashboardPipelineDefinition `
                -Organization $Organization -Project $Project -PipelineName $deployDefinitionName -AccessToken $AccessToken) | Select-Object -First 1
        $deployDefinitionId = [string](Get-OptionalObjectPropertyValue -InputObject $deployDefinition -PropertyName 'id')
        $branchConfiguration = $branchConfigurationMap[$configuredName]
        $environments = @(Get-AzDoDashboardEnvironment `
                -Organization $Organization `
                -Project $Project `
                -BranchName $branchName `
                -BranchConfiguration $branchConfiguration `
                -DeploymentDefinitionId $deployDefinitionId `
                -AccessToken $AccessToken)
        $branchApprovals = @($approvalValues | Where-Object {
                $approvalPipeline = Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'pipeline'
                [string](Get-OptionalObjectPropertyValue -InputObject $approvalPipeline -PropertyName 'id') -eq $deployDefinitionId
            })
        $runningBuildJobs = @($builds | Where-Object {
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -in @('notStarted', 'inProgress')
            } | ForEach-Object {
                [pscustomobject]@{
                    Name = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'buildNumber')
                    Status = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status')
                    Url = Get-AzDoDashboardBuildUrl -Organization $Organization -Project $Project -Build $_
                }
            })
        $developmentEnvironment = [string](Get-OptionalObjectPropertyValue -InputObject $branchConfiguration -PropertyName 'developmentEnvironment')
        $runningDevelopmentJobs = [System.Collections.Generic.List[object]]::new()
        if (-not [string]::IsNullOrWhiteSpace($developmentEnvironment)) {
            foreach ($operation in @('EXPORT', 'IMPORT')) {
                $operationDefinition = @(Get-AzDoDashboardPipelineDefinition `
                        -Organization $Organization `
                        -Project $Project `
                        -PipelineName "$repositoryName-$operation" `
                        -AccessToken $AccessToken) | Select-Object -First 1
                $operationDefinitionId = [string](Get-OptionalObjectPropertyValue -InputObject $operationDefinition -PropertyName 'id')
                if ([string]::IsNullOrWhiteSpace($operationDefinitionId)) { continue }

                $operationBuildUri = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_apis/build/builds?definitions=$operationDefinitionId&repositoryId=$([uri]::EscapeDataString($repoId))&branchName=$branchPath&`$top=30&queryOrder=queueTimeDescending&api-version=7.1"
                $operationBuildResponse = Invoke-AzDoDashboardApi -Uri $operationBuildUri -AccessToken $AccessToken
                foreach ($operationBuild in @((Get-OptionalObjectPropertyValue -InputObject $operationBuildResponse -PropertyName 'value') | Where-Object {
                            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'status') -in @('notStarted', 'inProgress') -and
                            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'sourceBranch') -ieq "refs/heads/$branchName"
                        })) {
                    $runningDevelopmentJobs.Add([pscustomobject]@{
                            Name = $operation
                            Status = [string](Get-OptionalObjectPropertyValue -InputObject $operationBuild -PropertyName 'status')
                            Environment = $developmentEnvironment
                            Url = Get-AzDoDashboardBuildUrl -Organization $Organization -Project $Project -Build $operationBuild
                        })
                }
            }
        }
        $runningDeploymentJobs = @()
        if (-not [string]::IsNullOrWhiteSpace($deployDefinitionId)) {
            $runningDeploymentJobs = @(Get-AzDoDashboardRunningDeploymentJob `
                    -Organization $Organization `
                    -Project $Project `
                    -RepositoryId $repoId `
                    -BranchName $branchName `
                    -DeploymentDefinitionId $deployDefinitionId `
                    -BranchConfiguration $branchConfiguration `
                    -AccessToken $AccessToken `
                    -PendingApprovals $branchApprovals)
            foreach ($environment in $environments) {
                $pendingJobs = @($runningDeploymentJobs | Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Status') -eq 'waiting' -and
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Environment') -ceq [string]$environment.Name
                    })
                if ($pendingJobs.Count -eq 1) {
                    $pendingJob = $pendingJobs[0]
                    $environment.PendingApproval = $true
                    $environment.ApprovalId = [string](Get-OptionalObjectPropertyValue -InputObject $pendingJob -PropertyName 'ApprovalId')
                    $environment.PendingDeployments = @([pscustomobject]@{
                            RunId = [string](Get-OptionalObjectPropertyValue -InputObject $pendingJob -PropertyName 'RunId')
                            CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $pendingJob -PropertyName 'CreatedAt')
                            Url = [string](Get-OptionalObjectPropertyValue -InputObject $pendingJob -PropertyName 'Url')
                        })
                }
            }
        }
        $runningJobs = @($runningBuildJobs) + @($runningDevelopmentJobs.ToArray()) + @($runningDeploymentJobs)

        $branches.Add([pscustomobject]@{
                Name = $branchName
                Url = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString($repositoryName))?version=GB$([uri]::EscapeDataString($branchName))"
                CompareUrl = $compareUrl
                AheadBy = $aheadBy
                BehindBy = $behindBy
                PullRequest = $pullRequestState
                CreatePullRequestUrl = if (-not $pullRequestState) { "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))/_git/$([uri]::EscapeDataString($repositoryName))/pullrequestcreate?sourceRef=$([uri]::EscapeDataString("refs/heads/$branchName"))&targetRef=$([uri]::EscapeDataString("refs/heads/$DefaultBranch"))" } else { $null }
                Commits = $commits
                Environments = $environments
                RunningJobs = $runningJobs
            })
    }

    $analysisTargets = @(foreach ($branch in $branches) {
            foreach ($environment in $branch.Environments) {
                if (-not $environment.IsDevelopment) { "$($branch.Name) / $($environment.Name)" }
            }
        })
    $analysisStatusByTarget = Get-AzDoDashboardAnalysisStatusMap `
        -Organization $Organization `
        -Project $Project `
        -RepositoryName $repositoryName `
        -AccessToken $AccessToken `
        -Targets $analysisTargets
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

    $approvals = @($approvalValues | ForEach-Object {
            $approvalId = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'id')
            if (-not [string]::IsNullOrWhiteSpace($approvalId)) {
                $mappedBranch = $null
                $mappedEnvironment = $null
                foreach ($branch in $branches) {
                    $candidateEnvironment = @($branch.Environments | Where-Object {
                            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ApprovalId') -eq $approvalId
                        } | Select-Object -First 1)
                    if ($candidateEnvironment.Count -gt 0) {
                        $mappedBranch = $branch
                        $mappedEnvironment = $candidateEnvironment[0]
                        break
                    }
                }
                $pendingDeployment = if ($mappedEnvironment) {
                    @(Get-OptionalObjectPropertyValue -InputObject $mappedEnvironment -PropertyName 'PendingDeployments') | Select-Object -First 1
                } else { $null }
                [pscustomobject]@{
                    Id = $approvalId
                    Status = 'Pending approval'
                    Instructions = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'instructions')
                    CreatedAt = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'createdOn')
                    Branch = if ($mappedBranch) { [string]$mappedBranch.Name } else { $null }
                    Environment = if ($mappedEnvironment) { [string]$mappedEnvironment.Name } else { $null }
                    Url = if ($pendingDeployment) { [string](Get-OptionalObjectPropertyValue -InputObject $pendingDeployment -PropertyName 'Url') } else { $null }
                    MappingStatus = if ($mappedEnvironment) { 'mapped' } else { 'unmapped' }
                }
            }
        })
    Get-SetupDashboardSnapshotModel -Provider azDO -Repository $repositoryName -Branches $branches -PendingApprovals $approvals -Issues $issues
}

function Assert-AzDoDashboardApprovalIdentity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Snapshot,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$Environment,
        [Parameter(Mandatory)][string]$ApprovalId,
        [Parameter(Mandatory)][string]$RunId
    )

    $branchMatches = @((Get-OptionalObjectPropertyValue -InputObject $Snapshot -PropertyName 'Branches') | Where-Object {
            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Name') -ceq $Branch
        })
    $environmentMatches = if ($branchMatches.Count -eq 1) {
        @((Get-OptionalObjectPropertyValue -InputObject $branchMatches[0] -PropertyName 'Environments') | Where-Object {
                [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Name') -ceq $Environment
            })
    } else { @() }
    if ($environmentMatches.Count -ne 1) {
        throw "The selected Azure DevOps approval for '$Branch/$Environment' is no longer uniquely pending. Refresh the dashboard and try again."
    }

    $currentEnvironment = $environmentMatches[0]
    $currentApprovalId = [string](Get-OptionalObjectPropertyValue -InputObject $currentEnvironment -PropertyName 'ApprovalId')
    $pendingDeployments = @(Get-OptionalObjectPropertyValue -InputObject $currentEnvironment -PropertyName 'PendingDeployments')
    $currentRunIds = @($pendingDeployments | ForEach-Object {
            [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'RunId')
        } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if (
        $currentApprovalId -cne $ApprovalId -or
        $currentRunIds.Count -ne 1 -or
        $currentRunIds[0] -cne $RunId
    ) {
        throw "The selected Azure DevOps approval for '$Branch/$Environment' has changed or is no longer pending. Refresh the dashboard and try again."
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
        [Parameter(Mandatory)][ValidateSet('export', 'import', 'approve', 'compare', 'deploy')][string]$Operation,
        [Parameter()][string]$ApprovalId,
        [Parameter()][string]$SelectedCommit,
        [Parameter()][string]$CommitMessage,
        [Parameter()][string]$Environment,
        [Parameter()][string]$BuildRunId,
        [Parameter()][AllowEmptyCollection()][string[]]$StagesToSkip = @()
    )

    $base = "https://dev.azure.com/$Organization/$([uri]::EscapeDataString($Project))"
    if ($Operation -eq 'deploy') {
        if ([string]::IsNullOrWhiteSpace($Environment) -or $BuildRunId -notmatch '^\d+$') {
            throw 'Choose a build and deployment environment before starting a deployment.'
        }
        $deployPipelineName = "$RepositoryName-DEPLOY-$Branch"
        $deployDefinition = @(Get-AzDoDashboardPipelineDefinition `
                -Organization $Organization -Project $Project -PipelineName $deployPipelineName -AccessToken $AccessToken) | Select-Object -First 1
        $deployDefinitionId = [string](Get-OptionalObjectPropertyValue -InputObject $deployDefinition -PropertyName 'id')
        if ([string]::IsNullOrWhiteSpace($deployDefinitionId)) {
            throw "Could not find the Azure DevOps deployment pipeline '$deployPipelineName'."
        }
        # Run Pipeline resolves the BUILD pipeline resource to the selected run and skips
        # every other environment stage. The target stage keeps its environment approval.
        $deployBody = @{
            resources = @{
                repositories = @{ self = @{ refName = "refs/heads/$Branch" } }
                pipelines    = @{ build = @{ runId = [int]$BuildRunId } }
            }
        }
        $stagesToSkip = @($StagesToSkip | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($stagesToSkip.Count -gt 0) {
            $deployBody.stagesToSkip = @($stagesToSkip)
        }
        Invoke-AzDoDashboardApi `
            -Uri "$base/_apis/pipelines/$([uri]::EscapeDataString($deployDefinitionId))/runs?api-version=7.1" `
            -AccessToken $AccessToken `
            -Method Post `
            -Body $deployBody | Out-Null
        return
    }
    if ($Operation -eq 'compare') {
        if ([string]::IsNullOrWhiteSpace($Environment)) {
            throw 'Choose a deployment environment before starting environment analysis.'
        }
        $comparePipelineName = "$RepositoryName-COMPARE"
        $compareDefinition = @(Get-AzDoDashboardPipelineDefinition `
                -Organization $Organization -Project $Project -PipelineName $comparePipelineName -AccessToken $AccessToken) | Select-Object -First 1
        $compareDefinitionId = Get-OptionalObjectPropertyValue -InputObject $compareDefinition -PropertyName 'id'
        if ($null -eq $compareDefinitionId) {
            throw "Could not find the Azure DevOps environment analysis pipeline '$comparePipelineName'."
        }
        # The generated COMPARE pipeline selects its stage from the branch|environment
        # key, matching the manual run parameter instead of relying on the source branch.
        Invoke-AzDoDashboardApi `
            -Uri "$base/_apis/build/builds?api-version=7.1" `
            -AccessToken $AccessToken `
            -Method Post `
            -Body @{
                definition         = @{ id = [int]$compareDefinitionId }
                sourceBranch       = "refs/heads/$Branch"
                templateParameters = @{ analysisTarget = "$Branch|$Environment" }
            } | Out-Null
        return
    }
    if ($Operation -eq 'approve') {
        if ([string]::IsNullOrWhiteSpace($ApprovalId)) {
            throw 'The pending Azure DevOps approval did not include an approval ID.'
        }
        Invoke-AzDoDashboardApi `
            -Uri "$base/_apis/pipelines/approvals?api-version=7.1" `
            -AccessToken $AccessToken `
            -Method Patch `
            -Body @(@{ approvalId = $ApprovalId; status = 'approved'; comment = 'Approved from the ALM4Dataverse dashboard.' }) | Out-Null
        return
    }

    $pipelineName = "$RepositoryName-$($Operation.ToUpperInvariant())"
    $definition = @(Get-AzDoDashboardPipelineDefinition `
            -Organization $Organization -Project $Project -PipelineName $pipelineName -AccessToken $AccessToken) | Select-Object -First 1
    $definitionId = Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'id'
    if ($null -eq $definitionId) {
        throw "Could not find the Azure DevOps $Operation pipeline '$pipelineName'."
    }

    $queueBody = @{
        definition = @{ id = [int]$definitionId }
        sourceBranch = "refs/heads/$Branch"
    }
    if ($Operation -eq 'export') {
        if ([string]::IsNullOrWhiteSpace($CommitMessage)) { $CommitMessage = "Dashboard export for $Branch" }
        $queueBody.templateParameters = @{ commitMessage = $CommitMessage }
    } elseif ($Operation -eq 'import') {
        if ($SelectedCommit -notmatch '^[0-9a-fA-F]{40}$') {
            throw 'Select a full 40-character commit SHA before queueing the Azure DevOps IMPORT pipeline.'
        }
        $queueBody.sourceVersion = $SelectedCommit
    }

    Invoke-AzDoDashboardApi `
        -Uri "$base/_apis/build/builds?api-version=7.1" `
        -AccessToken $AccessToken `
        -Method Post `
        -Body $queueBody | Out-Null
}
