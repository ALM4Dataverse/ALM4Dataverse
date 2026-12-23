function Get-SetupDashboardSnapshotModel {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][ValidateSet('GitHub', 'azDO')][string]$Provider,
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Branches,
        [Parameter()][AllowEmptyCollection()][object[]]$PendingApprovals = @(),
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$Issues = @(),
        [Parameter()][datetime]$RetrievedAt = (Get-Date)
    )

    [pscustomobject]@{
        Provider         = $Provider
        Repository       = $Repository
        RetrievedAt      = $RetrievedAt
        Branches         = @($Branches)
        PendingApprovals = @($PendingApprovals)
        Issues           = @($Issues | Where-Object { $null -ne $_ })
    }
}

function Test-SetupDashboardScheduledAnalysis {
    <#
    .SYNOPSIS
        Returns whether an environment participates in scheduled COMPARE runs.
    .DESCRIPTION
        The dashboard shows scheduled analysis as a secondary detail on the COMPARE
        action. An omitted or malformed list simply means the action is manual-only;
        setup validation reports malformed configuration separately.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][object]$BranchConfiguration,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $configuredNames = Get-OptionalObjectPropertyValue -InputObject $BranchConfiguration -PropertyName 'scheduledAnalysisEnvironments'
    foreach ($configuredName in @($configuredNames)) {
        if ([string]$configuredName -ieq $EnvironmentName) { return $true }
    }
    return $false
}

function Get-SetupDashboardDemoSnapshot {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $now = Get-Date
    $commit = {
        param($id, $message, $age, $build)
        [pscustomobject]@{
            Id = $id
            Sha = $id
            Message = $message
            CreatedAt = $now.AddHours(-$age).ToString('o')
            Url = "https://github.com/demo/Contoso-ALM/commit/$id"
            Build = $build
        }
    }

    $snapshot = Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'demo/Contoso-ALM' -RetrievedAt $now -Branches @(
        [pscustomobject]@{
            Name = 'main'
            Url = 'https://github.com/demo/Contoso-ALM/tree/main'
            CompareUrl = $null
            AheadBy = 0
            BehindBy = 0
            Commits = @(
                (& $commit 'a81f2c9e' 'Release 2.8.0' 2 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.184-main'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit '1c6a9f42' 'Update account form labels' 26 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.183-main'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit '6d3e1b8a' 'Merge pull request #184' 49 ([pscustomobject]@{ Status = 'failed'; Name = 'BUILD'; Tag = ''; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
            )
            RunningJobs = @()
            Environments = @(
                [pscustomobject]@{
                    Name = 'Dev-main'
                    IsDevelopment = $true
                    LatestDeployment = $null
                    SubsequentFailures = @()
                    PendingApproval = $false
                    ApprovalId = $null
                }
                [pscustomobject]@{
                    Name = 'TEST'
                    IsDevelopment = $false
                    LatestDeployment = [pscustomobject]@{ Status = 'success'; DisplayName = 'a81f2c9e'; Tag = '1.0.184-main'; Branch = 'main'; CreatedAt = $now.AddHours(-3).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions' }
                    SubsequentFailures = @()
                    PendingApproval = $false
                    ApprovalId = $null
                }
                [pscustomobject]@{
                    Name = 'PROD'
                    IsDevelopment = $false
                    LatestDeployment = [pscustomobject]@{ Status = 'success'; DisplayName = 'a81f2c9e'; Tag = '1.0.184-main'; Branch = 'main'; CreatedAt = $now.AddHours(-2).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions' }
                    SubsequentFailures = @()
                    PendingApproval = $false
                    ApprovalId = $null
                }
            )
        }
        [pscustomobject]@{
            Name = 'develop'
            Url = 'https://github.com/demo/Contoso-ALM/tree/develop'
            CompareUrl = 'https://github.com/demo/Contoso-ALM/compare/main...develop?expand=1'
            AheadBy = 7
            BehindBy = 0
            PullRequest = [pscustomobject]@{ Number = 186; Title = 'Add customer preferences'; Url = 'https://github.com/demo/Contoso-ALM/pull/186'; Draft = $false; CheckStatus = 'pending' }
            Commits = @(
                (& $commit 'f42d8c11' 'Add customer preferences table' 1 ([pscustomobject]@{ Status = 'running'; Name = 'BUILD'; Tag = ''; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'ce74aa03' 'Add export validation for contacts' 5 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.1.92-develop'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit '91c1db7e' 'Refine solution checker exclusions' 17 $null)
            )
            RunningJobs = @(
                [pscustomobject]@{ Name = 'EXPORT'; Status = 'in_progress'; Environment = 'Dev-develop'; Url = 'https://github.com/demo/Contoso-ALM/actions' }
            )
            Environments = @(
                [pscustomobject]@{
                    Name = 'Dev-develop'
                    IsDevelopment = $true
                    LatestDeployment = $null
                    SubsequentFailures = @()
                    PendingApproval = $false
                    ApprovalId = $null
                }
                [pscustomobject]@{
                    Name = 'TEST'
                    IsDevelopment = $false
                    LatestDeployment = [pscustomobject]@{ Status = 'success'; DisplayName = 'ce74aa03'; Tag = '1.1.92-develop'; Branch = 'develop'; CreatedAt = $now.AddHours(-5).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions' }
                    SubsequentFailures = @([pscustomobject]@{ Status = 'failure'; DisplayName = 'f42d8c11'; Branch = 'develop'; CreatedAt = $now.AddHours(-1).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions' })
                    PendingApproval = $false
                    ApprovalId = $null
                }
                [pscustomobject]@{
                    Name = 'PROD'
                    IsDevelopment = $false
                    LatestDeployment = [pscustomobject]@{ Status = 'success'; DisplayName = 'ce74aa03'; Tag = '1.1.92-develop'; Branch = 'develop'; CreatedAt = $now.AddHours(-4).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions' }
                    SubsequentFailures = @()
                    PendingApproval = $false
                    ApprovalId = $null
                }
            )
        }
        [pscustomobject]@{
            Name = 'hotfix'
            Url = 'https://github.com/demo/Contoso-ALM/tree/hotfix'
            CompareUrl = 'https://github.com/demo/Contoso-ALM/compare/main...hotfix?expand=1'
            AheadBy = 2
            BehindBy = 14
            CreatePullRequestUrl = 'https://github.com/demo/Contoso-ALM/compare/main...hotfix?expand=1'
            Commits = @(
                (& $commit 'b17e4d60' 'Fix contact synchronisation retry' 20 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.185-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'd03f9a12' 'Add regression coverage for retries' 8 ([pscustomobject]@{ Status = 'failed'; Name = 'BUILD'; Tag = ''; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c301' 'Tighten retry backoff' 1 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.188-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c302' 'Add contact merge guard' 2 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.189-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c303' 'Update audit labels' 4 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.190-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c304' 'Remove obsolete plug-in step' 5 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.191-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c305' 'Normalize phone numbers' 6 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.192-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c306' 'Add export filter' 7 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.193-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c307' 'Refine duplicate detection' 9 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.194-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c308' 'Update security role mapping' 10 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.195-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c309' 'Add contact form validation' 11 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.196-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c310' 'Optimize account queries' 12 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.197-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c311' 'Add regression for merge guard' 13 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.198-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
                (& $commit 'a1b2c312' 'Document retry policy' 14 ([pscustomobject]@{ Status = 'success'; Name = 'BUILD'; Tag = '1.0.199-hotfix'; Url = 'https://github.com/demo/Contoso-ALM/actions' }))
            )
            RunningJobs = @(
                [pscustomobject]@{ Name = 'DEPLOY'; Status = 'waiting'; Environment = 'PROD'; Url = 'https://github.com/demo/Contoso-ALM/actions' }
            )
            Environments = @(
                [pscustomobject]@{
                    Name = 'Dev-hotfix'
                    IsDevelopment = $true
                    LatestDeployment = $null
                    SubsequentFailures = @()
                    PendingApproval = $false
                    ApprovalId = $null
                }
                [pscustomobject]@{
                    Name = 'TEST'
                    IsDevelopment = $false
                    LatestDeployment = [pscustomobject]@{ Status = 'success'; DisplayName = 'b17e4d60'; Tag = '1.0.185-hotfix'; Branch = 'hotfix'; CreatedAt = $now.AddHours(-16).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions' }
                    SubsequentFailures = @()
                    PendingApproval = $false
                    ApprovalId = $null
                }
                [pscustomobject]@{
                    Name = 'PROD'
                    IsDevelopment = $false
                    LatestDeployment = [pscustomobject]@{ Status = 'success'; DisplayName = '9c77be10'; Tag = '1.0.184-main'; Branch = 'main'; CreatedAt = $now.AddHours(-18).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions' }
                    SubsequentFailures = @()
                    PendingApproval = $true
                    ApprovalId = $null
                    PendingDeployments = @(
                        [pscustomobject]@{ Tag = '1.0.186-hotfix'; DisplayName = 'b17e4d60'; CreatedAt = $now.AddMinutes(-20).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/123'; RunId = '123'; EnvironmentId = '456' }
                        [pscustomobject]@{ Tag = '1.0.187-hotfix'; DisplayName = 'c28f5a71'; CreatedAt = $now.AddMinutes(-10).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/124'; RunId = '124'; EnvironmentId = '456' }
                    )
                }
            )
        }
    )

    # Mark the demo's deployment environments so the capture shows both on-demand and
    # scheduled COMPARE actions without exposing scheduled-analysis state for DEV.
    $scheduledPairs = @('develop|TEST', 'hotfix|PROD')
    $analysisDemo = @{
        'main|TEST'    = [pscustomobject]@{ Status = 'succeeded'; Detail = 'succeeded'; At = $now.AddHours(-2).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/200' }
        'main|PROD'    = [pscustomobject]@{ Status = 'succeeded'; Detail = 'succeeded'; At = $now.AddHours(-1).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/201' }
        'develop|TEST' = [pscustomobject]@{ Status = 'failed'; Detail = 'failure'; At = $now.AddMinutes(-35).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/202' }
        'develop|PROD' = [pscustomobject]@{ Status = 'succeeded'; Detail = 'succeeded'; At = $now.AddHours(-3).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/203' }
        'hotfix|TEST'  = [pscustomobject]@{ Status = 'succeeded'; Detail = 'succeeded'; At = $now.AddHours(-14).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/204' }
        'hotfix|PROD'  = [pscustomobject]@{ Status = 'failed'; Detail = 'failure'; At = $now.AddMinutes(-12).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/205' }
    }
    foreach ($branch in $snapshot.Branches) {
        foreach ($environment in $branch.Environments) {
            $pair = "$($branch.Name)|$($environment.Name)"
            $analysis = $analysisDemo[$pair]
            $environment | Add-Member -NotePropertyName 'CompareAvailable' -NotePropertyValue (-not $environment.IsDevelopment) -Force
            $environment | Add-Member -NotePropertyName 'ScheduledAnalysis' -NotePropertyValue ($scheduledPairs -contains $pair) -Force
            $environment | Add-Member -NotePropertyName 'CompareStatus' -NotePropertyValue $(if ($analysis) { [string]$analysis.Status } else { '' }) -Force
            $environment | Add-Member -NotePropertyName 'CompareDetail' -NotePropertyValue $(if ($analysis) { [string]$analysis.Detail } else { '' }) -Force
            $environment | Add-Member -NotePropertyName 'CompareAt' -NotePropertyValue $(if ($analysis) { [string]$analysis.At } else { '' }) -Force
            $environment | Add-Member -NotePropertyName 'CompareUrl' -NotePropertyValue $(if ($analysis) { [string]$analysis.Url } else { '' }) -Force
        }
    }

    $historyDemo = @{
        'main|TEST'    = @(
            [pscustomobject]@{ Status = 'success'; DisplayName = 'a81f2c9e'; Tag = '1.0.184-main'; CreatedAt = $now.AddHours(-3).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/210' }
            [pscustomobject]@{ Status = 'success'; DisplayName = '1c6a9f42'; Tag = '1.0.183-main'; CreatedAt = $now.AddHours(-26).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/209' }
        )
        'main|PROD'    = @(
            [pscustomobject]@{ Status = 'success'; DisplayName = 'a81f2c9e'; Tag = '1.0.184-main'; CreatedAt = $now.AddHours(-2).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/210' }
            [pscustomobject]@{ Status = 'success'; DisplayName = '1c6a9f42'; Tag = '1.0.183-main'; CreatedAt = $now.AddHours(-25).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/209' }
        )
        'develop|TEST' = @(
            [pscustomobject]@{ Status = 'success'; DisplayName = 'ce74aa03'; Tag = '1.1.92-develop'; CreatedAt = $now.AddHours(-5).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/220' }
            [pscustomobject]@{ Status = 'success'; DisplayName = '91c1db7e'; Tag = '1.1.90-develop'; CreatedAt = $now.AddHours(-30).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/219' }
        )
        'develop|PROD' = @(
            [pscustomobject]@{ Status = 'success'; DisplayName = 'ce74aa03'; Tag = '1.1.92-develop'; CreatedAt = $now.AddHours(-4).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/220' }
            [pscustomobject]@{ Status = 'success'; DisplayName = '91c1db7e'; Tag = '1.1.90-develop'; CreatedAt = $now.AddHours(-29).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/219' }
        )
        'hotfix|TEST'  = @(
            [pscustomobject]@{ Status = 'success'; DisplayName = 'b17e4d60'; Tag = '1.0.185-hotfix'; CreatedAt = $now.AddHours(-16).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/230' }
            [pscustomobject]@{ Status = 'success'; DisplayName = 'e5f6a7b8'; Tag = '1.0.180-hotfix'; CreatedAt = $now.AddHours(-30).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/229' }
        )
        'hotfix|PROD'  = @(
            [pscustomobject]@{ Status = 'success'; DisplayName = '9c77be10'; Tag = '1.0.184-main'; CreatedAt = $now.AddHours(-18).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/240' }
            [pscustomobject]@{ Status = 'success'; DisplayName = 'c3d4e5f6'; Tag = '1.0.178-main'; CreatedAt = $now.AddHours(-40).ToString('o'); Url = 'https://github.com/demo/Contoso-ALM/actions/runs/239' }
        )
    }
    foreach ($branch in $snapshot.Branches) {
        foreach ($environment in $branch.Environments) {
            $history = $historyDemo["$($branch.Name)|$($environment.Name)"]
            $environment | Add-Member -NotePropertyName 'DeploymentHistory' -NotePropertyValue $(if ($history) { @($history) } else { @() }) -Force
        }
    }

    $snapshot.Issues = @(
        [pscustomobject]@{
            Severity         = 'warning'
            SeverityLabel    = 'Warning'
            RuleId           = 'ALM-001'
            Title            = 'Unmapped solution component'
            Message          = "Solution 'ContosoApp' includes Code App 'Customer Portal', but no codeApps entry points to a project whose power.config.json appDisplayName matches it."
            SetupStep        = 'Configure plug-ins, Code Apps and web resources'
            SolutionName     = 'ContosoApp'
            DocumentationUrl = ''
        }
        [pscustomobject]@{
            Severity         = 'warning'
            SeverityLabel    = 'Warning'
            RuleId           = 'ALM-040'
            Title            = 'Unmapped JavaScript web resource'
            Message          = "Solution 'ContosoApp' includes JavaScript web resource 'contoso_/scripts/customer.js', but no mappings entry covers it."
            SetupStep        = 'Configure plug-ins, Code Apps and web resources'
            SolutionName     = 'ContosoApp'
            DocumentationUrl = ''
        }
        [pscustomobject]@{
            Severity         = 'error'
            SeverityLabel    = 'Error'
            RuleId           = 'ALM-007'
            Title            = 'Managed identity name missing'
            Message          = "A managed identity entry in solution 'contoso_core' has no name."
            SetupStep        = 'Configure solutions'
            SolutionName     = 'contoso_core'
            DocumentationUrl = ''
        }
    )

    return $snapshot
}

function Format-SetupDashboardCommitGraph {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Branches)

    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($branch in $Branches) {
        $name = [string](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Name')
        $ahead = [int](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'AheadBy')
        $behind = [int](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'BehindBy')
        $suffix = if ($ahead -or $behind) { " (+$ahead/-$behind)" } else { '' }
        [void]$lines.Add("* $name$suffix")
        $commits = Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Commits'
        foreach ($commit in @($commits | Select-Object -First 8)) {
            [void]$lines.Add(("  |-- {0} {1}" -f [string](Get-OptionalObjectPropertyValue -InputObject $commit -PropertyName 'Id'), [string](Get-OptionalObjectPropertyValue -InputObject $commit -PropertyName 'Message')))
        }
    }
    return @($lines)
}

function Show-SetupDashboardConsole {
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Snapshot)

    Clear-Host
    Write-Host "ALM4Dataverse PREVIEW dashboard - $($Snapshot.Repository)" -ForegroundColor Cyan
    Write-Host "Provider: $($Snapshot.Provider)  Retrieved: $($Snapshot.RetrievedAt.ToString('u'))" -ForegroundColor DarkGray
    $issues = @(Get-OptionalObjectPropertyValue -InputObject $Snapshot -PropertyName 'Issues' | Where-Object { $null -ne $_ })
    if ($issues.Count -gt 0) {
        $hasErrors = @($issues | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Severity') -ieq 'error' }).Count -gt 0
        Write-Host ''
        Write-Host "Configuration warnings and errors: $(Get-SetupConfigurationWarningSummary -Issues $issues)" -ForegroundColor $(if ($hasErrors) { 'Red' } else { 'Yellow' })
        foreach ($issue in $issues) {
            $severityLabel = [string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'SeverityLabel')
            $ruleId = [string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'RuleId')
            $message = [string](Get-OptionalObjectPropertyValue -InputObject $issue -PropertyName 'Message')
            Write-Host "  $severityLabel $ruleId - $message" -ForegroundColor $(if ($severityLabel -eq 'Error') { 'Red' } else { 'Yellow' })
        }
    }
    Write-Host ''
    Write-Host 'Branches and commits' -ForegroundColor Yellow
    Format-SetupDashboardCommitGraph -Branches $Snapshot.Branches | Write-Host
    Write-Host ''

    foreach ($branch in $Snapshot.Branches) {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Name')
        Write-Host "[$branchName]" -ForegroundColor Green
        $runningJobs = Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'RunningJobs'
        foreach ($job in @($runningJobs)) {
            Write-Host ("  RUNNING: {0} ({1})" -f [string](Get-OptionalObjectPropertyValue -InputObject $job -PropertyName 'Name'), [string](Get-OptionalObjectPropertyValue -InputObject $job -PropertyName 'Status')) -ForegroundColor Magenta
        }
        $environments = Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Environments'
        foreach ($environment in @($environments)) {
            $latest = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'LatestDeployment'
            $latestStatus = Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'Status'
            $latestName = Get-OptionalObjectPropertyValue -InputObject $latest -PropertyName 'DisplayName'
            $status = if ($null -eq $latest) { 'no deployment found' } else { "$latestStatus - $latestName" }
            $subsequentFailures = @(Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'SubsequentFailures')
            if ($subsequentFailures.Count -gt 0) {
                $status += "; subsequent failures: $($subsequentFailures.Count)"
            }
            if (Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PendingApproval') {
                $status += '; PENDING APPROVAL'
            }
            Write-Host ("  {0}: {1}" -f [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Name'), $status)
        }
    }

    $pendingApprovals = @(Get-OptionalObjectPropertyValue -InputObject $Snapshot -PropertyName 'PendingApprovals')
    if ($pendingApprovals.Count -gt 0) {
        Write-Host ''
        Write-Host 'Pending deployment approvals (read-only)' -ForegroundColor Yellow
        foreach ($approval in $pendingApprovals) {
            Write-Host ("  {0} - {1}" -f [string](Get-OptionalObjectPropertyValue -InputObject $approval -PropertyName 'Environment'), [string](Get-OptionalObjectPropertyValue -InputObject $approval -PropertyName 'Status'))
        }
    }
}

function Invoke-SetupDashboardConsole {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$Refresh,
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][scriptblock]$ActionHandler
    )

    $actionError = $null
    while ($true) {
        $snapshot = & $Refresh
        if ($null -eq $snapshot) {
            throw "Could not load the $Title dashboard."
        }
        Show-SetupDashboardConsole -Snapshot $snapshot
        if (-not [string]::IsNullOrWhiteSpace($actionError)) {
            Write-Warning "Dashboard action failed: $actionError"
        }
        $items = [System.Collections.Generic.List[string]]::new()
        $menuActions = [System.Collections.Generic.List[object]]::new()
        $dashboardIssues = @(Get-OptionalObjectPropertyValue -InputObject $snapshot -PropertyName 'Issues' | Where-Object { $null -ne $_ })
        if ($dashboardIssues.Count -gt 0) {
            [void]$items.Add('Review warnings and errors')
            [void]$menuActions.Add([pscustomobject]@{ operation = 'warnings' })
        }
        foreach ($branch in $snapshot.Branches) {
            foreach ($environment in $branch.Environments) {
                $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'Name')
                $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Name')
                if ($environment.IsDevelopment) {
                    [void]$items.Add("EXPORT $branchName")
                    [void]$menuActions.Add([pscustomobject]@{ operation = 'export'; branch = $branchName })
                    [void]$items.Add("IMPORT $branchName")
                    [void]$menuActions.Add([pscustomobject]@{ operation = 'import'; branch = $branchName })
                }
                $approvalId = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ApprovalId'
                $pendingDeployments = @(Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PendingDeployments')
                $canApproveAzure = $snapshot.Provider -in @('Azure DevOps', 'azDO') -and
                    $pendingDeployments.Count -eq 1 -and
                    -not [string]::IsNullOrWhiteSpace([string]$approvalId) -and
                    -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $pendingDeployments[0] -PropertyName 'RunId'))
                $canApproveGitHub = $snapshot.Provider -eq 'GitHub' -and $pendingDeployments.Count -eq 1 -and
                    -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $pendingDeployments[0] -PropertyName 'RunId')) -and
                    -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $pendingDeployments[0] -PropertyName 'EnvironmentId'))
                if ($environment.PendingApproval -and ($canApproveAzure -or $canApproveGitHub)) {
                    [void]$items.Add("APPROVE $branchName/$environmentName")
                    [void]$menuActions.Add([pscustomobject]@{
                            operation = 'approve'
                            branch = $branchName
                            environment = $environmentName
                            approvalId = [string]$approvalId
                            runId = [string](Get-OptionalObjectPropertyValue -InputObject $pendingDeployments[0] -PropertyName 'RunId')
                            environmentId = [string](Get-OptionalObjectPropertyValue -InputObject $pendingDeployments[0] -PropertyName 'EnvironmentId')
                        })
                }
            }
        }
        [void]$items.Add('Refresh dashboard')
        [void]$menuActions.Add([pscustomobject]@{ operation = 'refresh' })
        [void]$items.Add('Return to setup')
        [void]$menuActions.Add([pscustomobject]@{ operation = 'return' })
        $choice = Select-FromMenu `
            -Title "$Title dashboard" `
            -Items @($items) `
            -PreserveExistingContent `
            -PromptGuidanceLines @('Actions require confirmation and use the configured provider pipeline.')
        if ($null -eq $choice) {
            return
        }
        $selectedAction = $menuActions[[int]$choice]
        if ($selectedAction.operation -eq 'return') { return }
        if ($selectedAction.operation -eq 'refresh') { continue }
        if ($selectedAction.operation -eq 'warnings') {
            if ($null -eq $ActionHandler) {
                Write-Warning 'Configuration warnings and errors are available from guided setup.'
                continue
            }
            try {
                & $ActionHandler ([pscustomobject]@{ operation = 'warnings' })
                $actionError = $null
            }
            catch {
                if ($_.Exception -is [System.OperationCanceledException] -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                    throw
                }
                $actionError = $_.Exception.Message
            }
            continue
        }
        if ($null -ne $ActionHandler) {
            $selected = [string]$items[$choice]
            $operation = [string]$selectedAction.operation
            $branch = [string]$selectedAction.branch
            $environment = Get-OptionalObjectPropertyValue -InputObject $selectedAction -PropertyName 'environment'
            $parameter = $null
            $approvalId = Get-OptionalObjectPropertyValue -InputObject $selectedAction -PropertyName 'approvalId'
            $runId = Get-OptionalObjectPropertyValue -InputObject $selectedAction -PropertyName 'runId'
            $environmentId = Get-OptionalObjectPropertyValue -InputObject $selectedAction -PropertyName 'environmentId'
            if ($operation -eq 'import') {
                $branchSnapshot = @($snapshot.Branches | Where-Object Name -eq $branch) | Select-Object -First 1
                $commits = @(Get-OptionalObjectPropertyValue -InputObject $branchSnapshot -PropertyName 'Commits')
                if ($commits.Count -eq 0) {
                    Write-Warning "No commits are available to import from '$branch'."
                    continue
                }
                $commitChoices = @($commits | ForEach-Object {
                        $commitId = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Id')
                        $commitMessage = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Message')
                        "$commitId · $commitMessage"
                    })
                $commitChoice = Select-FromMenu `
                    -Title "Choose a commit to import from '$branch'" `
                    -Items $commitChoices `
                    -PromptGuidanceLines @('Choose the exact commit to import; press Escape to return to the dashboard.')
                if ($null -eq $commitChoice) { continue }
                $parameter = [string](Get-OptionalObjectPropertyValue -InputObject $commits[[int]$commitChoice] -PropertyName 'Id')
            }
            if (-not (Read-YesNo -Prompt "Run ${selected}?" -DefaultNo)) { continue }
            try {
                & $ActionHandler ([pscustomobject]@{
                        operation = $operation
                        branch = $branch
                        environment = $environment
                        parameter = $parameter
                        approvalId = $approvalId
                        runId = $runId
                        environmentId = $environmentId
                    })
                $actionError = $null
            }
            catch {
                if ($_.Exception -is [System.OperationCanceledException] -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                    throw
                }
                $actionError = $_.Exception.Message
            }
        }
    }
}
