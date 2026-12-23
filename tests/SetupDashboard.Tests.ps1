BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'setup/github/repository-api-and-access.ps1')
    . (Join-Path $repoRoot 'setup/github/dashboard.ps1')
    . (Join-Path $repoRoot 'setup/azdo/dashboard.ps1')
}

Describe 'setup dashboard' {
    It 'provides representative PREVIEW dashboard demo data' {
        $snapshot = Get-SetupDashboardDemoSnapshot

        $snapshot.Provider | Should -Be 'GitHub'
        $snapshot.Repository | Should -Be 'demo/Contoso-ALM'
        $snapshot.Branches.Count | Should -Be 3
        $snapshot.Branches[1].RunningJobs[0].Name | Should -Be 'EXPORT'
        $snapshot.Branches[1].Environments[1].SubsequentFailures.Count | Should -Be 1
        $snapshot.Branches[2].Environments[2].PendingApproval | Should -BeTrue
        $snapshot.Branches[2].Environments[2].PendingDeployments.Count | Should -Be 2
        $snapshot.Branches[0].Environments[0].CompareAvailable | Should -BeFalse
        $snapshot.Branches[0].Environments[1].CompareAvailable | Should -BeTrue
        $snapshot.Branches[1].Environments[1].ScheduledAnalysis | Should -BeTrue
        $snapshot.Branches[2].Environments[1].ScheduledAnalysis | Should -BeFalse
        $snapshot.Branches[1].Environments[1].CompareStatus | Should -Be 'failed'
        $snapshot.Branches[0].Environments[1].CompareStatus | Should -Be 'succeeded'
        $snapshot.Branches[0].Commits[0].Sha | Should -Be 'a81f2c9e'
        $snapshot.Branches[0].Environments[1].DeploymentHistory.Count | Should -Be 2
        $snapshot.Branches[2].Environments[1].DeploymentHistory[1].Tag | Should -Be '1.0.180-hotfix'
        $snapshot.Issues.Count | Should -Be 3
        @($snapshot.Issues | Where-Object Severity -eq 'error').Count | Should -Be 1
        $snapshot.Issues[0].RuleId | Should -Be 'ALM-001'
        $snapshot.Issues[0].SetupStep | Should -Be 'Configure plug-ins, Code Apps and web resources'
        $snapshot.Issues[0].SolutionName | Should -Be 'ContosoApp'
    }

    It 'derives dashboard warnings and errors from shared configuration diagnostics' {
        $warningRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('alm4d-dashboard-warnings-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $warningRoot -Force | Out-Null
        try {
            $issues = @(Get-SetupConfigurationWarningIssue `
                    -Configuration @{ requiresDataverse = $true; solutions = @(); branches = @{}; warningErrors = @('ALM-004') } `
                    -RepositoryRoot $warningRoot)

            $issues.Count | Should -Be 1
            $issues[0].Severity | Should -Be 'error'
            $issues[0].SeverityLabel | Should -Be 'Error'
            $issues[0].RuleId | Should -Be 'ALM-004'
            $issues[0].SetupStep | Should -Be 'Configure solutions'
            Get-SetupConfigurationWarningSummary -Issues $issues | Should -Be '1 error'
        }
        finally {
            Remove-Item -LiteralPath $warningRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'adds repository configuration findings to the GitHub dashboard snapshot' {
        $warningRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('alm4d-dashboard-snapshot-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $warningRoot -Force | Out-Null
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/actions/runs*') {
                return [pscustomobject]@{ workflow_runs = @() }
            }
            return @()
        }
        try {
            $snapshot = Get-GitHubDashboardSnapshot `
                -Repository 'contoso/app' `
                -DefaultBranch 'main' `
                -Configuration @{ branches = @{}; requiresDataverse = $true; solutions = @(); warningErrors = @('ALM-004') } `
                -RepositoryRoot $warningRoot

            $snapshot.Issues.Count | Should -Be 1
            $snapshot.Issues[0].Severity | Should -Be 'error'
            $snapshot.Issues[0].RuleId | Should -Be 'ALM-004'
        }
        finally {
            Remove-Item -LiteralPath $warningRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'keeps the dashboard issues list empty when there are no configuration warnings' {
        Mock Get-SetupConfigurationWarningIssue { return @() }

        $github = Get-GitHubDashboardSnapshot -Repository 'contoso/app' -DefaultBranch 'main' -Configuration @{}
        $github.Issues.Count | Should -Be 0
        $githubWithRoot = Get-GitHubDashboardSnapshot -Repository 'contoso/app' -DefaultBranch 'main' -Configuration @{} -RepositoryRoot $TestDrive
        $githubWithRoot.Issues.Count | Should -Be 0
        $azdo = Get-AzDoDashboardSnapshot -Organization 'contoso' -Project 'app' -Repository @{ id = 'repo-id'; name = 'app' } -AccessToken 'token' -Configuration @{}
        $azdo.Issues.Count | Should -Be 0
        $azdoWithRoot = Get-AzDoDashboardSnapshot -Organization 'contoso' -Project 'app' -Repository @{ id = 'repo-id'; name = 'app' } -AccessToken 'token' -Configuration @{} -RepositoryRoot $TestDrive
        $azdoWithRoot.Issues.Count | Should -Be 0
        (Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'contoso/app' -Branches @() -Issues $null).Issues.Count | Should -Be 0
    }

    It 'maps warning rules to the setup step that edits them' {
        Get-SetupConfigurationWarningSetupStep -Code 'ALM-001' | Should -Be 'Configure plug-ins, Code Apps and web resources'
        Get-SetupConfigurationWarningSetupStep -Code 'ALM-017' | Should -Be 'Configure Copilot Managed Runtime apps'
        Get-SetupConfigurationWarningSetupStep -Code 'ALM-020' | Should -Be 'Configure UI tests'
        Get-SetupConfigurationWarningSetupStep -Code 'ALM-032' | Should -Be 'Choose branches and environments'
        Get-SetupConfigurationWarningSetupStep -Code 'ALM-118' | Should -Be 'Advanced'
        Get-SetupConfigurationWarningSetupStep -Code 'ALM-042' | Should -Be 'Advanced'
        Get-SetupConfigurationWarningSetupStep -Code 'ALM-044' | Should -Be 'Configure Dataverse requirement'
        Get-SetupConfigurationWarningSetupStep -Code 'ALM-100' | Should -Be 'Advanced'
        Get-SetupConfigurationWarningSummary -Issues @() | Should -Be ''
        Get-SetupConfigurationWarningSummary -Issues @(
            [pscustomobject]@{ Severity = 'error' }
            [pscustomobject]@{ Severity = 'warning' }
            [pscustomobject]@{ Severity = 'warning' }
        ) | Should -Be '1 error and 2 warnings'
    }

    It 'adds warning suppressions and removes the matching error rule from setup settings' {
        $settings = [ordered]@{ warningErrors = @('ALM-004', 'ALM-007') }

        (Add-SetupWarningSuppression -ConfigurationSettings $settings -RuleId 'ALM-004' -Scope 'global' -Reason 'Accepted for this repository.') | Should -BeTrue
        $settings['warningSuppressions'][0].id | Should -Be 'ALM-004'
        $settings['warningSuppressions'][0].scope | Should -Be 'global'
        $settings['warningSuppressions'][0].reason | Should -Be 'Accepted for this repository.'
        $settings['warningErrors'] | Should -Be @('ALM-007')

        (Add-SetupWarningSuppression -ConfigurationSettings $settings -RuleId 'ALM-004' -Scope 'global' -Reason 'Accepted for this repository.') | Should -BeFalse
        (Add-SetupWarningSuppression -ConfigurationSettings $settings -RuleId 'ALM-004' -Scope 'solutions/Contoso' -Reason 'Accepted for Contoso.') | Should -BeTrue
        $settings['warningSuppressions'].Count | Should -Be 2
        ConvertTo-SetupWarningSuppressionScope -Scope 'solutions/Contoso' | Should -Be 'solutions/Contoso'
        ConvertTo-SetupWarningSuppressionScope -Scope 'bad/scope' | Should -Be ''
        { Add-SetupWarningSuppression -ConfigurationSettings $settings -RuleId 'ALM-004' -Scope 'bad/scope' -Reason 'Reason.' } | Should -Throw '*Scope must be global*'
        { Add-SetupWarningSuppression -ConfigurationSettings $settings -RuleId 'ALM-004' -Scope 'global' -Reason '   ' } | Should -Throw '*justification is required*'
        $section = Resolve-SetupMenuSection `
            -Items @('Warning ALM-001') `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Warnings'
                    StartIndex = 0
                    ItemCount = 1
                    Columns = @('Rule', 'Finding')
                    Rows = @([pscustomobject]@{ Cells = @('ALM-001', 'Unmapped app.'); Actions = @([pscustomobject]@{ Name = 'Suppress' }) })
                }
            )
        $section[0].Rows[0].Actions[0].Name | Should -Be 'Suppress'
        (Get-SetupMenuRowAction -Selection ([pscustomobject]@{ Kind = 'RowAction'; Index = '0'; Action = 'Suppress' })).Action | Should -Be 'Suppress'
    }

    It 'overlays pending suppressions and removed warning errors over the saved configuration' {
        $settings = [ordered]@{ warningErrors = @('ALM-004') }
        $savedConfiguration = @{ branches = @{}; requiresDataverse = $true; solutions = @(); warningErrors = @('ALM-004') }
        $warningRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('alm4d-dashboard-overlay-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $warningRoot -Force | Out-Null
        try {
            (Add-SetupWarningSuppression -ConfigurationSettings $settings -RuleId 'ALM-004' -Scope 'global' -Reason 'Accepted for this repository.') | Should -BeTrue
            $merged = Merge-SetupWarningConfiguration -Configuration $savedConfiguration -ConfigurationSettings $settings

            $merged.Contains('warningErrors') | Should -BeFalse
            $merged['warningSuppressions'][0].id | Should -Be 'ALM-004'
            @(Get-SetupConfigurationWarningIssue -Configuration $merged -RepositoryRoot $warningRoot).Count | Should -Be 0

            $savedSuppressionOnly = @{ warningSuppressions = @(@{ id = 'ALM-001'; scope = 'global'; reason = 'Old.' }) }
            $cleared = Merge-SetupWarningConfiguration -Configuration $savedSuppressionOnly -ConfigurationSettings ([ordered]@{})
            $cleared.Contains('warningSuppressions') | Should -BeFalse
        }
        finally {
            Remove-Item -LiteralPath $warningRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'lists dashboard warnings with a suppress row action and opens the selected setup step' {
        $script:reviewItems = [System.Collections.Generic.List[object]]::new()
        $script:reviewSections = [System.Collections.Generic.List[object]]::new()
        $script:reviewAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:reviewAnswers.Enqueue(0)
        $script:reviewAnswers.Enqueue(0)
        $script:reviewAnswers.Enqueue(2)
        $script:reviewOpenedSteps = [System.Collections.Generic.List[string]]::new()
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections, $PromptGuidanceLines)
            $null = $Title, $PromptGuidanceLines
            [void]$script:reviewItems.Add(@($Items))
            [void]$script:reviewSections.Add(@($MenuSections))
            $script:reviewAnswers.Dequeue()
        }
        $issues = @(
            [pscustomobject]@{ Severity = 'error'; SeverityLabel = 'Error'; RuleId = 'ALM-007'; Message = 'Missing name.'; SetupStep = 'Configure solutions' }
            [pscustomobject]@{ Severity = 'warning'; SeverityLabel = 'Warning'; RuleId = 'ALM-001'; Message = 'Unmapped app.'; SetupStep = 'Configure plug-ins, Code Apps and web resources' }
        )

        Invoke-SetupConfigurationWarningReview -Issues $issues -Suppress { return $true } -OpenStep {
            param($StepName)
            [void]$script:reviewOpenedSteps.Add($StepName)
        }

        $script:reviewOpenedSteps | Should -Be @('Configure solutions')
        $script:reviewItems[0][0] | Should -Be 'Error ALM-007 - Missing name.'
        $script:reviewItems[0][2] | Should -Be 'Done'
        $script:reviewItems[1] | Should -Be @('Open setup step', 'Suppress warning', 'Done')
        $script:reviewSections[0][0].Columns | Should -Be @('Severity', 'Rule', 'Finding', 'Setup step')
        $script:reviewSections[0][0].Rows[0].Cells | Should -Be @('Error', 'ALM-007', 'Missing name.', 'Configure solutions')
        $script:reviewSections[0][0].Rows[0].Actions[0].Name | Should -Be 'Suppress'
        $script:reviewSections[0][1].StartIndex | Should -Be 2
        $script:reviewSections[0][1].IsAction | Should -BeTrue
    }

    It 'treats only a non-empty version gate reason as unavailable for suppression' {
        Test-SetupWarningSuppressionAvailable -Gate $null | Should -BeTrue
        Test-SetupWarningSuppressionAvailable -Gate @{ Reason = ''; Warning = '' } | Should -BeTrue
        Test-SetupWarningSuppressionAvailable -Gate ([pscustomobject]@{ Reason = ''; Warning = '' }) | Should -BeTrue
        Test-SetupWarningSuppressionAvailable -Gate @{ Reason = 'Unsupported version.'; Warning = '' } | Should -BeFalse
        Test-SetupWarningSuppressionAvailable -Gate ([pscustomobject]@{ Reason = 'Unsupported version.'; Warning = '' }) | Should -BeFalse
    }

    It 'omits suppression actions when warning suppression is unavailable' {
        $script:noSuppressItems = [System.Collections.Generic.List[object]]::new()
        $script:noSuppressSections = [System.Collections.Generic.List[object]]::new()
        $script:noSuppressAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:noSuppressAnswers.Enqueue(0)
        $script:noSuppressAnswers.Enqueue(1)
        $script:noSuppressAnswers.Enqueue(1)
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections, $PromptGuidanceLines)
            $null = $Title, $PromptGuidanceLines
            [void]$script:noSuppressItems.Add(@($Items))
            [void]$script:noSuppressSections.Add(@($MenuSections))
            return $script:noSuppressAnswers.Dequeue()
        }
        $issue = [pscustomobject]@{ Severity = 'warning'; SeverityLabel = 'Warning'; RuleId = 'ALM-001'; Message = 'Unmapped app.'; SetupStep = 'Configure plug-ins, Code Apps and web resources' }

        Invoke-SetupConfigurationWarningReview -Issues @($issue) -OpenStep { param($StepName) $null = $StepName }

        $script:noSuppressSections[0][0].Rows[0].Actions.Count | Should -Be 0
        $script:noSuppressItems[1] | Should -Be @('Open setup step', 'Done')
    }

    It 'suppresses a warning directly from its table row action using the affected solution by default' {
        $script:suppressReviewItems = [System.Collections.Generic.List[object]]::new()
        $script:suppressReviewSections = [System.Collections.Generic.List[object]]::new()
        $script:suppressReviewScopes = [System.Collections.Generic.List[object]]::new()
        $script:suppressReviewState = @{
            Issues       = @([pscustomobject]@{ Severity = 'warning'; SeverityLabel = 'Warning'; RuleId = 'ALM-001'; Message = 'Unmapped app.'; SetupStep = 'Configure plug-ins, Code Apps and web resources'; SolutionName = 'ContosoApp' })
            Suppressions = [System.Collections.Generic.List[object]]::new()
        }
        $script:suppressReviewPrompts = [System.Collections.Generic.List[string]]::new()
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections, $PromptGuidanceLines)
            $null = $PromptGuidanceLines
            if ($Title -eq 'Suppression scope') {
                [void]$script:suppressReviewScopes.Add(@($Items))
                return 0
            }
            [void]$script:suppressReviewItems.Add(@($Items))
            [void]$script:suppressReviewSections.Add(@($MenuSections))
            return [pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'Suppress' }
        }
        Mock Read-TextWithDefault {
            param($Prompt)
            [void]$script:suppressReviewPrompts.Add([string]$Prompt)
            return 'Accepted for this repository.'
        }

        Invoke-SetupConfigurationWarningReview `
            -Issues $script:suppressReviewState.Issues `
            -Refresh { @($script:suppressReviewState.Issues) } `
            -Suppress {
                param($Issue, $Scope, $Reason)
                [void]$script:suppressReviewState.Suppressions.Add([pscustomobject]@{ Issue = $Issue; Scope = $Scope; Reason = $Reason })
                $script:suppressReviewState.Issues = @()
                return $true
            }

        $script:suppressReviewSections[0][0].Rows[0].Actions[0].Name | Should -Be 'Suppress'
        $script:suppressReviewScopes[0] | Should -Be @("Only solution 'ContosoApp' (solutions/ContosoApp)", 'All solutions (global)')
        $script:suppressReviewPrompts | Should -Be @('Justification for suppressing this warning')
        $script:suppressReviewState.Suppressions.Count | Should -Be 1
        $script:suppressReviewState.Suppressions[0].Issue.RuleId | Should -Be 'ALM-001'
        $script:suppressReviewState.Suppressions[0].Scope | Should -Be 'solutions/ContosoApp'
        $script:suppressReviewState.Suppressions[0].Reason | Should -Be 'Accepted for this repository.'
    }

    It 'uses global scope without a scope choice when a warning has no solution' {
        $script:globalOnlyScopes = [System.Collections.Generic.List[string]]::new()
        $script:globalOnlyPrompts = [System.Collections.Generic.List[string]]::new()
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections, $PromptGuidanceLines)
            $null = $Title, $Items, $MenuSections, $PromptGuidanceLines
            return [pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'Suppress' }
        }
        Mock Read-TextWithDefault {
            param($Prompt)
            [void]$script:globalOnlyPrompts.Add([string]$Prompt)
            return 'Accepted globally.'
        }
        $issue = [pscustomobject]@{ Severity = 'warning'; SeverityLabel = 'Warning'; RuleId = 'ALM-017'; Message = 'Missing metadata.'; SetupStep = 'Configure Copilot Managed Runtime apps'; SolutionName = '' }

        Invoke-SetupConfigurationWarningReview `
            -Issues @($issue) `
            -Suppress {
                param($Issue, $Scope, $Reason)
                $null = $Issue, $Reason
                [void]$script:globalOnlyScopes.Add([string]$Scope)
                return $true
            }

        $script:globalOnlyPrompts | Should -Be @('Justification for suppressing this warning')
        $script:globalOnlyScopes | Should -Be @('global')
    }

    It 'confirms removing the error rule before suppressing an error-level warning' {
        $script:errorSuppressSettings = [ordered]@{ warningErrors = @('ALM-004') }
        $script:errorSuppressStep = 0
        $script:errorSuppressConfirmed = $false
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections, $PromptGuidanceLines)
            $null = $Title, $Items, $MenuSections, $PromptGuidanceLines
            if ($script:errorSuppressStep -eq 0) {
                $script:errorSuppressStep = 1
                return 0
            }
            if ($script:errorSuppressStep -eq 1) {
                $script:errorSuppressStep = 2
                return 1
            }
            return 1
        }
        Mock Read-YesNo {
            $script:errorSuppressConfirmed = $true
            return $true
        }
        Mock Read-TextWithDefault {
            param($Prompt)
            $null = $Prompt
            return 'Accepted error.'
        }
        $issue = [pscustomobject]@{ Severity = 'error'; SeverityLabel = 'Error'; RuleId = 'ALM-004'; Message = 'No solution.'; SetupStep = 'Configure solutions' }
        $script:errorSuppressActive = $true

        Invoke-SetupConfigurationWarningReview `
            -Issues @($issue) `
            -Refresh { if ($script:errorSuppressActive) { @($issue) } else { @() } } `
            -OpenStep { param($StepName) $null = $StepName } `
            -Suppress {
                param($Issue, $Scope, $Reason)
                $changed = Add-SetupWarningSuppression -ConfigurationSettings $script:errorSuppressSettings -RuleId ([string]$Issue.RuleId) -Scope $Scope -Reason $Reason
                $script:errorSuppressActive = $false
                return $changed
            }

        $script:errorSuppressConfirmed | Should -BeTrue
        $script:errorSuppressSettings['warningSuppressions'][0].id | Should -Be 'ALM-004'
        $script:errorSuppressSettings.Contains('warningErrors') | Should -BeFalse
    }

    It 'reads scheduled analysis participation case-insensitively' {
        $branchConfiguration = @{ scheduledAnalysisEnvironments = @('test') }

        Test-SetupDashboardScheduledAnalysis -BranchConfiguration $branchConfiguration -EnvironmentName 'TEST' | Should -BeTrue
        Test-SetupDashboardScheduledAnalysis -BranchConfiguration $branchConfiguration -EnvironmentName 'PROD' | Should -BeFalse
        Test-SetupDashboardScheduledAnalysis -BranchConfiguration @{} -EnvironmentName 'TEST' | Should -BeFalse
    }

    It 'renders configured branches and their commits' {
        $snapshot = Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'contoso/app' -Branches @(
            [pscustomobject]@{
                Name = 'main'
                AheadBy = 1
                BehindBy = 0
                Commits = @([pscustomobject]@{ Id = '12345678'; Message = 'Add feature' })
                Environments = @()
            }
        )

        $lines = @(Format-SetupDashboardCommitGraph -Branches $snapshot.Branches)

        $lines | Should -Contain '* main (+1/-0)'
        $lines | Should -Contain '  |-- 12345678 Add feature'
    }

    It 'renders an empty commit graph when the repository has no configured branches' {
        $lines = @(Format-SetupDashboardCommitGraph -Branches @())

        $lines.Count | Should -Be 0
    }

    It 'collects GitHub configured environments and successful deployment state' {
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/compare/*') {
                return [pscustomobject]@{ ahead_by = 2; behind_by = 1; commits = @() }
            }
            if ($Endpoint -like '*/commits?*') {
                return @([pscustomobject]@{
                        sha = '1234567890abcdef'
                        commit = [pscustomobject]@{ message = 'Recent main commit' }
                    })
            }
            if ($Endpoint -like '*/actions/runs*') {
                return [pscustomobject]@{ workflow_runs = @() }
            }
            if ($Endpoint -like '*/deployments/*/statuses') {
                return @([pscustomobject]@{ state = 'success' })
            }
            if ($Endpoint -like '*/deployments?*') {
                return @([pscustomobject]@{ id = 4; sha = 'abcdef012345'; ref = 'main'; created_at = '2026-01-01T00:00:00Z' })
            }
        }

        $snapshot = Get-GitHubDashboardSnapshot `
            -Repository 'contoso/app' `
            -DefaultBranch 'main' `
            -Configuration @{ branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST') } } }

        $snapshot.Branches[0].Environments.Name | Should -Contain 'DEV'
        $snapshot.Branches[0].Environments[0].LatestDeployment.Status | Should -Be 'success'
        $snapshot.Branches[0].Commits[0].Message | Should -Be 'Recent main commit'
    }

    It 'handles GitHub runs and deployments without optional URLs' {
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/compare/*') {
                return [pscustomobject]@{ ahead_by = 0; behind_by = 0; commits = @() }
            }
            if ($Endpoint -like '*/actions/runs*') {
                return [pscustomobject]@{ workflow_runs = @([pscustomobject]@{ name = 'Build'; status = 'in_progress' }) }
            }
            if ($Endpoint -like '*/deployments/*/statuses') {
                return @([pscustomobject]@{ state = 'success' })
            }
            if ($Endpoint -like '*/deployments?*') {
                return @([pscustomobject]@{ id = 4; sha = 'abcdef012345'; ref = 'main'; created_at = '2026-01-01T00:00:00Z' })
            }
        }

        $snapshot = Get-GitHubDashboardSnapshot `
            -Repository 'contoso/app' `
            -DefaultBranch 'main' `
            -Configuration @{ branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST') } } }

        $snapshot.Branches[0].RunningJobs[0].Url | Should -BeNullOrEmpty
        $snapshot.Branches[0].Environments[1].LatestDeployment.Url | Should -BeNullOrEmpty
    }

    It 'matches GitHub BUILD runs to commits and exposes successful tags' {
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/releases?*') {
                return @([pscustomobject]@{
                        tag_name = '1.0.42-main'
                        body = "Build: 1.0.42-main`nSource commit: abcdef0123456789abcdef0123456789abcdef01`nBUILD run: [42](https://github.com/contoso/app/actions/runs/42)"
                    })
            }
            if ($Endpoint -like '*/commits?*') {
                return @([pscustomobject]@{
                        sha = 'abcdef0123456789abcdef0123456789abcdef01'
                        commit = [pscustomobject]@{ message = 'Buildable commit' }
                    })
            }
            if ($Endpoint -like '*/actions/runs*') {
                return [pscustomobject]@{
                    workflow_runs = @([pscustomobject]@{
                            id = 42
                            name = 'BUILD'
                            path = '.github/workflows/BUILD.yml'
                            head_sha = 'abcdef0123456789abcdef0123456789abcdef01'
                            status = 'completed'
                            conclusion = 'success'
                            html_url = 'https://github.com/contoso/app/actions/runs/42'
                        })
                }
            }
            if ($Endpoint -like '*/pulls?*') {
                return @([pscustomobject]@{
                        number = 42
                        title = 'Buildable commit'
                        html_url = 'https://github.com/contoso/app/pull/42'
                        draft = $false
                    })
            }
            if ($Endpoint -like '*/deployments?*') { return @() }
        }

        $snapshot = Get-GitHubDashboardSnapshot -Repository 'contoso/app' -DefaultBranch 'main' -Configuration @{
            branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @() } }
        }

        $snapshot.Branches[0].Commits[0].Build.Status | Should -Be 'success'
        $snapshot.Branches[0].Commits[0].Build.Tag | Should -Be '1.0.42-main'
        $snapshot.Branches[0].Commits[0].Url | Should -Be 'https://github.com/contoso/app/commit/abcdef0123456789abcdef0123456789abcdef01'
        $snapshot.Branches[0].PullRequest.Number | Should -Be 42
        $snapshot.Branches[0].PullRequest.CheckStatus | Should -Be 'unknown'
    }

    It 'maps dispatched GitHub builds by source branch and run identity and associates DEV jobs' {
        $sourceSha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
        $workflowBuilds = @(
            [pscustomobject]@{
                id = 77
                name = 'BUILD'
                path = '.github/workflows/BUILD.yml'
                display_title = "ALM4Dataverse BUILD branch=feature sha=$sourceSha"
                event = 'repository_dispatch'
                head_sha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
                status = 'completed'
                conclusion = 'success'
                created_at = '2026-01-01T00:00:00Z'
            }
            [pscustomobject]@{
                id = 78
                name = 'BUILD'
                path = '.github/workflows/BUILD.yml'
                display_title = "ALM4Dataverse BUILD branch=feature sha=$sourceSha"
                event = 'repository_dispatch'
                head_sha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
                status = 'completed'
                conclusion = 'success'
                created_at = '2026-01-02T00:00:00Z'
            }
            [pscustomobject]@{
                id = 90
                name = 'DEPLOY-feature'
                path = '.github/workflows/DEPLOY-feature.yml'
                display_title = "ALM4Dataverse DEPLOY branch=feature sha=$sourceSha build=78"
                event = 'repository_dispatch'
                head_sha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
                status = 'in_progress'
                html_url = 'https://github.com/contoso/app/actions/runs/90'
            }
        )
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/releases?*') {
                return @(
                    [pscustomobject]@{ tag_name = 'release-old'; body = 'BUILD run: [77](https://github.com/contoso/app/actions/runs/77)' }
                    [pscustomobject]@{ tag_name = 'release-new'; body = 'BUILD run: [78](https://github.com/contoso/app/actions/runs/78)' }
                )
            }
            if ($Endpoint -like '*/actions/runs?event=repository_dispatch*') {
                return [pscustomobject]@{ workflow_runs = $workflowBuilds }
            }
            if ($Endpoint -like '*/actions/runs?branch=feature*') {
                return [pscustomobject]@{
                    workflow_runs = @(
                        [pscustomobject]@{ id = 81; name = 'Export'; path = '.github/workflows/EXPORT.yml'; head_branch = 'feature'; status = 'in_progress'; html_url = 'https://github.com/contoso/app/actions/runs/81' }
                        [pscustomobject]@{ id = 82; name = 'Import'; path = '.github/workflows/IMPORT.yml'; head_branch = 'feature'; status = 'queued'; html_url = 'https://github.com/contoso/app/actions/runs/82' }
                    )
                }
            }
            if ($Endpoint -like '*/commits?sha=feature*') {
                return @([pscustomobject]@{ sha = $sourceSha; commit = [pscustomobject]@{ message = 'Dispatched source commit' } })
            }
            if ($Endpoint -like '*/commits?*') { return @() }
            if ($Endpoint -like '*/pulls?*') { return @() }
            if ($Endpoint -like '*/compare/*') { return [pscustomobject]@{ ahead_by = 1; behind_by = 0 } }
            if ($Endpoint -like '*/deployments?environment=TEST*') {
                return @([pscustomobject]@{ id = 5; sha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'; ref = 'main'; created_at = '2026-01-03T00:00:00Z' })
            }
            if ($Endpoint -like '*/deployments/*/statuses') { return @([pscustomobject]@{ state = 'success' }) }
            if ($Endpoint -like '*/git/ref/tags/deployed*') {
                return [pscustomobject]@{ object = [pscustomobject]@{ type = 'tag'; sha = 'cccccccccccccccccccccccccccccccccccccccc' } }
            }
            if ($Endpoint -like '*/git/tags/cccccccccccccccccccccccccccccccccccccccc') {
                return [pscustomobject]@{ message = "ALM4Dataverse environment deployment pointer`nBUILD run: 78`nRelease tag: release-new`nSource commit: $sourceSha" }
            }
        }

        $snapshot = Get-GitHubDashboardSnapshot -Repository 'contoso/app' -DefaultBranch 'main' -Configuration @{
            branches = @{ feature = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST') } }
        }

        $branch = $snapshot.Branches[0]
        $branch.Commits[0].Build.Tag | Should -Be 'release-new'
        $branch.RunningJobs | Where-Object Name -eq 'EXPORT' | Select-Object -ExpandProperty Environment | Should -Be 'DEV'
        $branch.RunningJobs | Where-Object Name -eq 'IMPORT' | Select-Object -ExpandProperty Environment | Should -Be 'DEV'
        $branch.Environments.Where({ $_.Name -eq 'TEST' }).LatestDeployment.Tag | Should -Be 'release-new'
        $branch.Environments.Where({ $_.Name -eq 'TEST' }).LatestDeployment.DisplayName | Should -Be 'release-new'
        $branch.RunningJobs.Where({ $_.Name -eq 'DEPLOY' }).Count | Should -Be 1
    }

    It 'combines GitHub checks with the combined commit status for the pull request head' {
        $script:dashboardGithubRequests = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-GhApi {
            param($Endpoint)
            [void]$script:dashboardGithubRequests.Add($Endpoint)
            if ($Endpoint -like '*/compare/*') { return [pscustomobject]@{ ahead_by = 1; behind_by = 0 } }
            if ($Endpoint -like '*/pulls?*') {
                return @([pscustomobject]@{
                        number = 9
                        title = 'Current change'
                        html_url = 'https://github.com/contoso/app/pull/9'
                        head = [pscustomobject]@{ sha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' }
                    })
            }
            if ($Endpoint -like '*/check-runs?*') {
                return [pscustomobject]@{
                    check_runs = @([pscustomobject]@{ status = 'completed'; conclusion = 'success' })
                }
            }
            if ($Endpoint -like '*/commits/*/status') {
                return [pscustomobject]@{ state = 'failure' }
            }
            if ($Endpoint -like '*/commits?*') {
                return @([pscustomobject]@{
                        sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
                        commit = [pscustomobject]@{ message = 'Current branch commit' }
                    })
            }
            if ($Endpoint -like '*/actions/runs?*') {
                return [pscustomobject]@{
                    workflow_runs = @([pscustomobject]@{
                            name = 'DEPLOY'
                            path = '.github/workflows/DEPLOY-main.yml'
                            head_sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
                            status = 'completed'
                            conclusion = 'failure'
                        })
                }
            }
            if ($Endpoint -like '*/deployments?*') { return @() }
        }

        $snapshot = Get-GitHubDashboardSnapshot -Repository 'contoso/app' -DefaultBranch 'main' -Configuration @{
            branches = @{ feature = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @() } }
        }

        $snapshot.Branches[0].Commits.Count | Should -Be 1
        $snapshot.Branches[0].Commits[0].Id | Should -Be 'aaaaaaaa'
        $snapshot.Branches[0].PullRequest.CheckStatus | Should -Be 'failed'
        $script:dashboardGithubRequests | Should -Contain 'repos/contoso/app/commits/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/check-runs?filter=latest&per_page=100'
        $script:dashboardGithubRequests | Should -Contain 'repos/contoso/app/commits/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/status'
    }

    It 'ignores an empty combined GitHub status reported as pending' {
        $checkRuns = @([pscustomobject]@{ status = 'completed'; conclusion = 'success' })
        $emptyCombinedStatus = [pscustomobject]@{ state = 'pending'; total_count = 0 }

        Get-GitHubDashboardCheckStatus -CheckRuns $checkRuns -CombinedStatus $emptyCombinedStatus |
            Should -Be 'success'
        Get-GitHubDashboardCheckStatus -CheckRuns $checkRuns -CombinedStatus @{
            state = 'pending'
            total_count = 1
        } | Should -Be 'pending'
    }

    It 'caches shared GitHub environment history and scopes pending deployments to the returned environment' {
        $script:dashboardGithubRequests = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-GhApi {
            param($Endpoint)
            [void]$script:dashboardGithubRequests.Add($Endpoint)
            if ($Endpoint -like '*/compare/*') { return [pscustomobject]@{ ahead_by = 0; behind_by = 0 } }
            if ($Endpoint -like '*/pending_deployments') {
                return @([pscustomobject]@{ environment = [pscustomobject]@{ id = 30; name = 'PROD' } })
            }
            if ($Endpoint -like '*/actions/runs?*') {
                $runId = if ($Endpoint -like '*branch=main*') { 10 } else { 11 }
                return [pscustomobject]@{
                    workflow_runs = @([pscustomobject]@{
                            id = $runId
                            name = 'DEPLOY'
                            status = 'waiting'
                            head_sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
                            html_url = "https://github.com/contoso/app/actions/runs/$runId"
                        })
                }
            }
            if ($Endpoint -like '*/commits?*') { return @() }
            if ($Endpoint -like '*/pulls?*') { return @() }
            if ($Endpoint -like '*/deployments?*') { return @() }
        }

        $snapshot = Get-GitHubDashboardSnapshot -Repository 'contoso/app' -DefaultBranch 'main' -Configuration @{
            branches = @{
                main    = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST', 'PROD') }
                develop = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST', 'PROD') }
            }
        }

        foreach ($branch in $snapshot.Branches) {
            $branch.Environments.Where({ $_.Name -eq 'PROD' }).PendingApproval | Should -BeTrue
            $branch.Environments.Where({ $_.Name -eq 'TEST' }).PendingApproval | Should -BeFalse
            $branch.Environments.Where({ $_.Name -eq 'DEV' }).PendingApproval | Should -BeFalse
        }
        @($script:dashboardGithubRequests | Where-Object { $_ -like 'repos/contoso/app/deployments?environment=DEV*' }).Count | Should -Be 1
        @($script:dashboardGithubRequests | Where-Object { $_ -like 'repos/contoso/app/deployments?environment=TEST*' }).Count | Should -Be 1
        @($script:dashboardGithubRequests | Where-Object { $_ -like 'repos/contoso/app/deployments?environment=PROD*' }).Count | Should -Be 1
        @($script:dashboardGithubRequests | Where-Object { $_ -like 'repos/contoso/app/actions/runs/*/pending_deployments' }).Count | Should -Be 2
    }

    It 'retries a rate-limited GitHub request using its retry-after delay' {
        $script:dashboardGithubApiCalls = 0
        Mock Invoke-GhApi {
            if ($script:dashboardGithubApiCalls -eq 0) {
                $script:dashboardGithubApiCalls++
                throw 'GitHub API rate limit exceeded; retry after 1 seconds'
            }
            [pscustomobject]@{ ok = $true }
        }
        Mock Start-Sleep

        $response = Invoke-GitHubDashboardApi -Endpoint 'repos/contoso/app'

        $response.ok | Should -BeTrue
        Should -Invoke Start-Sleep -Times 1 -ParameterFilter { $Seconds -eq 1 }
        Should -Invoke Invoke-GhApi -Times 2
    }

    It 'keeps Azure DevOps approvals unassociated when the API response has no environment context' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*_apis/pipelines/approvals*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 'approval-42'; status = 'pending'; instructions = 'Review deployment' }) }
            }
            return [pscustomobject]@{ value = @() }
        }

        $snapshot = Get-AzDoDashboardSnapshot `
            -Organization 'contoso' `
            -Project 'app' `
            -Repository @{ id = 'repo-id'; name = 'app' } `
            -AccessToken 'token' `
            -Configuration @{ branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST') } } }

        $snapshot.PendingApprovals[0].Id | Should -Be 'approval-42'
        $snapshot.PendingApprovals[0].Status | Should -Be 'Pending approval'
        $snapshot.Branches[0].Environments[0].PendingApproval | Should -BeFalse
        $snapshot.Branches[0].Environments[1].PendingApproval | Should -BeFalse
    }

    It 'maps one Azure DevOps approval to its unique pending deployment stage' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*_apis/pipelines/approvals*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 'approval-42'; status = 'pending'; pipeline = [pscustomobject]@{ id = 42 }; createdOn = '2026-01-03T00:00:00Z' }) }
            }
            if ($Uri -like '*_apis/build/definitions?name=app-BUILD*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 41; name = 'app-BUILD' }) }
            }
            if ($Uri -like '*_apis/build/definitions?name=app-DEPLOY-main*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 42; name = 'app-DEPLOY-main' }) }
            }
            if ($Uri -like '*_apis/pipelines/42/runs*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 99; state = 'inProgress'; createdDate = '2026-01-03T00:00:00Z' }) }
            }
            if ($Uri -like '*_apis/build/builds/99?api-version=7.1') {
                return [pscustomobject]@{
                    id = 99
                    sourceBranch = 'refs/heads/main'
                    repository = [pscustomobject]@{ id = 'repo-id' }
                    definition = [pscustomobject]@{ id = 42 }
                    _links = [pscustomobject]@{ web = [pscustomobject]@{ href = 'https://dev.azure.com/contoso/app/_build/results?buildId=99' } }
                }
            }
            if ($Uri -like '*_apis/build/builds/99/timeline*') {
                return [pscustomobject]@{ records = @([pscustomobject]@{ type = 'Stage'; state = 'pending'; name = 'Deploy TEST'; identifier = 'Deploy_TEST' }) }
            }
            if ($Uri -like '*_apis/distributedtask/environments?name=DEV*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 1; name = 'DEV' }) }
            }
            if ($Uri -like '*_apis/distributedtask/environments?name=TEST*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 2; name = 'TEST' }) }
            }
            if ($Uri -like '*environmentdeploymentrecords*') {
                return [pscustomobject]@{ value = @() }
            }
            [pscustomobject]@{ value = @() }
        }

        $snapshot = Get-AzDoDashboardSnapshot `
            -Organization 'contoso' `
            -Project 'app' `
            -Repository ([pscustomobject]@{ id = 'repo-id'; name = 'app' }) `
            -AccessToken 'token' `
            -DefaultBranch 'main' `
            -Configuration @{ branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST') } } }

        $environment = $snapshot.Branches[0].Environments | Where-Object Name -eq 'TEST'
        Should -Invoke Invoke-AzDoDashboardApi -ParameterFilter { $Uri -like '*_apis/pipelines/42/runs*' } -Times 1
        Should -Invoke Invoke-AzDoDashboardApi -ParameterFilter { $Uri -like '*_apis/build/builds/99?api-version=7.1' } -Times 1
        Should -Invoke Invoke-AzDoDashboardApi -ParameterFilter { $Uri -like '*_apis/build/builds/99/timeline*' } -Times 1
        $environment.PendingApproval | Should -BeTrue
        $environment.ApprovalId | Should -Be 'approval-42'
        $environment.PendingDeployments[0].Url | Should -Be 'https://dev.azure.com/contoso/app/_build/results?buildId=99'
        $snapshot.PendingApprovals[0].MappingStatus | Should -Be 'mapped'
        $snapshot.PendingApprovals[0].Branch | Should -Be 'main'
        $snapshot.PendingApprovals[0].Environment | Should -Be 'TEST'
    }

    It 'leaves an Azure DevOps approval unmapped when multiple run stages match' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*_apis/build/builds?definitions=42*') {
                return [pscustomobject]@{ value = @() }
            }
            if ($Uri -like '*_apis/pipelines/42/runs*') {
                return [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ id = 99; state = 'inProgress' }
                        [pscustomobject]@{ id = 100; state = 'inProgress' }
                    )
                }
            }
            if ($Uri -like '*_apis/build/builds/99/timeline*' -or $Uri -like '*_apis/build/builds/100/timeline*') {
                return [pscustomobject]@{ records = @([pscustomobject]@{ type = 'Stage'; state = 'pending'; identifier = 'Deploy_TEST' }) }
            }
            if ($Uri -like '*_apis/build/builds/99?api-version=7.1' -or $Uri -like '*_apis/build/builds/100?api-version=7.1') {
                $buildId = if ($Uri -like '*_apis/build/builds/99?api-version=7.1') { 99 } else { 100 }
                return [pscustomobject]@{
                    id = $buildId
                    sourceBranch = 'refs/heads/main'
                    repository = [pscustomobject]@{ id = 'repo-id' }
                    definition = [pscustomobject]@{ id = 42 }
                }
            }
            [pscustomobject]@{ value = @() }
        }

        $jobs = Get-AzDoDashboardRunningDeploymentJob `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryId 'repo-id' `
            -BranchName 'main' `
            -DeploymentDefinitionId '42' `
            -BranchConfiguration @{ deploymentEnvironments = @('TEST') } `
            -AccessToken 'token' `
            -PendingApprovals @([pscustomobject]@{ id = 'approval-42'; pipeline = [pscustomobject]@{ id = 42 } })

        $jobs | Should -BeNullOrEmpty
    }

    It 'rejects stale Azure DevOps approval identifiers instead of substituting a new run' {
        $snapshot = Get-SetupDashboardSnapshotModel -Provider azDO -Repository app -Branches @(
            [pscustomobject]@{
                Name = 'main'
                Environments = @(
                    [pscustomobject]@{
                        Name = 'TEST'
                        ApprovalId = 'approval-42'
                        PendingDeployments = @([pscustomobject]@{ RunId = '99' })
                    }
                )
            }
        )

        { Assert-AzDoDashboardApprovalIdentity -Snapshot $snapshot -Branch main -Environment TEST -ApprovalId approval-42 -RunId 99 } | Should -Not -Throw
        { Assert-AzDoDashboardApprovalIdentity -Snapshot $snapshot -Branch main -Environment TEST -ApprovalId approval-43 -RunId 100 } |
            Should -Throw '*has changed or is no longer pending*'
    }

    It 'shows running Azure DevOps EXPORT and IMPORT jobs in the configured DEV environment' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*_apis/build/definitions?name=app-BUILD*') { return [pscustomobject]@{ value = @([pscustomobject]@{ id = 41; name = 'app-BUILD' }) } }
            if ($Uri -like '*_apis/build/definitions?name=app-DEPLOY-feature*') { return [pscustomobject]@{ value = @([pscustomobject]@{ id = 42; name = 'app-DEPLOY-feature' }) } }
            if ($Uri -like '*_apis/build/definitions?name=app-EXPORT*') { return [pscustomobject]@{ value = @([pscustomobject]@{ id = 43; name = 'app-EXPORT' }) } }
            if ($Uri -like '*_apis/build/definitions?name=app-IMPORT*') { return [pscustomobject]@{ value = @([pscustomobject]@{ id = 44; name = 'app-IMPORT' }) } }
            if ($Uri -like '*_apis/build/builds?definitions=43*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 301; status = 'inProgress'; sourceBranch = 'refs/heads/feature'; buildNumber = 'export-1' }) }
            }
            if ($Uri -like '*_apis/build/builds?definitions=44*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 302; status = 'notStarted'; sourceBranch = 'refs/heads/feature'; buildNumber = 'import-1' }) }
            }
            if ($Uri -like '*_apis/distributedtask/environments?name=DEV*') { return [pscustomobject]@{ value = @([pscustomobject]@{ id = 1; name = 'DEV' }) } }
            if ($Uri -like '*_apis/git/repositories/repo-id/pullrequests?*') { return [pscustomobject]@{ value = @() } }
            if ($Uri -like '*_apis/git/repositories/repo-id/diffs/commits*') { return [pscustomobject]@{ aheadCount = 1; behindCount = 0 } }
            [pscustomobject]@{ value = @() }
        }

        $snapshot = Get-AzDoDashboardSnapshot `
            -Organization contoso `
            -Project app `
            -Repository ([pscustomobject]@{ id = 'repo-id'; name = 'app' }) `
            -AccessToken token `
            -DefaultBranch main `
            -Configuration @{ branches = @{ feature = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @() } } }

        $devJobs = @($snapshot.Branches[0].RunningJobs | Where-Object Environment -eq 'DEV')
        $devJobs.Name | Should -Contain 'EXPORT'
        $devJobs.Name | Should -Contain 'IMPORT'
        ($devJobs | Where-Object Name -eq 'EXPORT').Url | Should -Be 'https://dev.azure.com/contoso/app/_build/results?buildId=301'
        ($devJobs | Where-Object Name -eq 'IMPORT').Url | Should -Be 'https://dev.azure.com/contoso/app/_build/results?buildId=302'
    }

    It 'builds Azure DevOps branch commits from Git history and matches the latest BUILD by full SHA' {
        $commitOne = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
        $commitTwo = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*_apis/build/definitions?name=app-BUILD*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 41; name = 'app-BUILD' }) }
            }
            if ($Uri -like '*_apis/build/definitions?name=app-DEPLOY-feature*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 42; name = 'app-DEPLOY-feature' }) }
            }
            if ($Uri -like '*_apis/build/builds?definitions=41*') {
                return [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ sourceVersion = $commitOne; status = 'completed'; result = 'failed'; buildNumber = 'latest-build' }
                        [pscustomobject]@{ sourceVersion = $commitOne; status = 'completed'; result = 'succeeded'; buildNumber = 'older-build' }
                    )
                }
            }
            if ($Uri -like '*_apis/git/repositories/repo-id/commits?*') {
                return [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ commitId = $commitTwo; comment = 'Unbuilt commit'; author = [pscustomobject]@{ date = '2026-01-02T00:00:00Z' } }
                        [pscustomobject]@{ commitId = $commitOne; comment = 'Built commit'; author = [pscustomobject]@{ date = '2026-01-01T00:00:00Z' } }
                    )
                }
            }
            if ($Uri -like '*_apis/git/repositories/repo-id/pullrequests?*') {
                return [pscustomobject]@{
                    value = @([pscustomobject]@{
                            pullRequestId = 42
                            title = 'Feature pull request'
                            url = 'https://dev.azure.com/contoso/app/_apis/git/repositories/repo-id/pullRequests/42'
                            isDraft = $false
                        })
                }
            }
            if ($Uri -like '*_apis/git/repositories/repo-id/diffs/commits?*') {
                return [pscustomobject]@{ aheadCount = 2; behindCount = 1 }
            }
            if ($Uri -like '*_apis/distributedtask/environments?name=DEV*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 1; name = 'DEV' }) }
            }
            if ($Uri -like '*_apis/distributedtask/environments?name=TEST*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 2; name = 'TEST' }) }
            }
            if ($Uri -like '*environmentdeploymentrecords*') {
                return [pscustomobject]@{
                    value = @([pscustomobject]@{
                            definition = [pscustomobject]@{ id = 42 }
                            result = 'succeeded'
                            finishTime = '2026-01-03T00:00:00Z'
                            owner = [pscustomobject]@{ name = 'deploy-42' }
                        })
                }
            }
            [pscustomobject]@{ value = @() }
        }

        $snapshot = Get-AzDoDashboardSnapshot `
            -Organization 'contoso' `
            -Project 'app' `
            -Repository ([pscustomobject]@{ id = 'repo-id'; name = 'app' }) `
            -AccessToken 'token' `
            -DefaultBranch 'main' `
            -Configuration @{ branches = @{ feature = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST') } } }

        $branch = $snapshot.Branches[0]
        $branch.Commits.Count | Should -Be 2
        $branch.Commits[0].Id | Should -Be $commitTwo
        $branch.Commits[0].Message | Should -Be 'Unbuilt commit'
        $branch.Commits[0].Build | Should -BeNullOrEmpty
        $branch.Commits[1].Id | Should -Be $commitOne
        $branch.Commits[1].Build.Name | Should -Be 'latest-build'
        $branch.Commits[1].Build.Status | Should -Be 'failed'
        $branch.AheadBy | Should -Be 2
        $branch.BehindBy | Should -Be 1
        $branch.PullRequest.Url | Should -Be 'https://dev.azure.com/contoso/app/_git/app/pullrequest/42'
        $branch.Environments[1].LatestDeployment.DisplayName | Should -Be 'deploy-42'
    }

    It 'filters Azure DevOps deployment history to the DEPLOY pipeline and later failures' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*_apis/distributedtask/environments?name=TEST*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 7; name = 'TEST' }) }
            }
            if ($Uri -like '*environmentdeploymentrecords*') {
                return [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ definition = [pscustomobject]@{ id = 42 }; result = 'failed'; finishTime = '2026-01-04T00:00:00Z'; owner = [pscustomobject]@{ name = 'unrelated-pipeline-failure' } }
                        [pscustomobject]@{ definition = [pscustomobject]@{ id = 41 }; result = 'failed'; finishTime = '2026-01-03T00:00:00Z'; owner = [pscustomobject]@{ name = 'old-failure' } }
                        [pscustomobject]@{ definition = [pscustomobject]@{ id = 41 }; result = 'succeeded'; finishTime = '2026-01-05T00:00:00Z'; owner = [pscustomobject]@{ name = 'latest-success' } }
                        [pscustomobject]@{ definition = [pscustomobject]@{ id = 41 }; result = 'failed'; finishTime = '2026-01-06T00:00:00Z'; owner = [pscustomobject]@{ name = 'subsequent-failure' } }
                    )
                }
            }
        }

        $environment = Get-AzDoDashboardEnvironment `
            -Organization 'contoso' `
            -Project 'app' `
            -BranchName 'main' `
            -BranchConfiguration @{ deploymentEnvironments = @('TEST') } `
            -DeploymentDefinitionId '41' `
            -AccessToken 'token'

        $environment.LatestDeployment.DisplayName | Should -Be 'latest-success'
        $environment.SubsequentFailures.Count | Should -Be 1
        $environment.SubsequentFailures[0].DisplayName | Should -Be 'subsequent-failure'
        $environment.PendingApproval | Should -BeFalse
    }

    It 'keeps Azure DevOps deployment history with build identity' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*_apis/distributedtask/environments?name=TEST*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 7; name = 'TEST' }) }
            }
            if ($Uri -like '*environmentdeploymentrecords*') {
                return [pscustomobject]@{
                    value = @(
                        [pscustomobject]@{ definition = [pscustomobject]@{ id = 41 }; result = 'succeeded'; finishTime = '2026-01-05T00:00:00Z'; buildNumber = '2026.1'; sourceVersion = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'; owner = [pscustomobject]@{ name = 'deployer' } }
                        [pscustomobject]@{ definition = [pscustomobject]@{ id = 41 }; result = 'succeeded'; finishTime = '2026-01-03T00:00:00Z'; buildNumber = '2026.0'; sourceVersion = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'; owner = [pscustomobject]@{ name = 'deployer' } }
                    )
                }
            }
        }

        $environment = Get-AzDoDashboardEnvironment `
            -Organization 'contoso' `
            -Project 'app' `
            -BranchName 'main' `
            -BranchConfiguration @{ deploymentEnvironments = @('TEST') } `
            -DeploymentDefinitionId '41' `
            -AccessToken 'token'

        $environment.LatestDeployment.DisplayName | Should -Be '2026.1'
        $environment.LatestDeployment.Tag | Should -Be '2026.1'
        $environment.LatestDeployment.SourceCommit | Should -Be 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
        $environment.DeploymentHistory.Count | Should -Be 2
        $environment.DeploymentHistory[1].Tag | Should -Be '2026.0'
    }

    It 'shows failed deployments after the latest successful deployment' {
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/compare/*') { return [pscustomobject]@{ ahead_by = 0; behind_by = 0; commits = @() } }
            if ($Endpoint -like '*/pending_deployments') {
                return @([pscustomobject]@{ environment = [pscustomobject]@{ id = 91; name = 'DEV' } })
            }
            if ($Endpoint -like '*/actions/runs*') {
                return [pscustomobject]@{
                    workflow_runs = @(
                        [pscustomobject]@{ id = 10; status = 'waiting'; head_sha = 'pending-one'; html_url = 'https://github.com/contoso/app/actions/runs/10' }
                        [pscustomobject]@{ id = 11; status = 'pending'; head_sha = 'pending-two'; html_url = 'https://github.com/contoso/app/actions/runs/11' }
                    )
                }
            }
            if ($Endpoint -like '*/deployments/*/statuses') {
                if ($Endpoint -like '*/4/*') { return @([pscustomobject]@{ state = 'success' }) }
                return @([pscustomobject]@{ state = 'failure' })
            }
            if ($Endpoint -like '*/deployments?*') {
                return @(
                    [pscustomobject]@{ id = 4; sha = 'success'; ref = 'main'; created_at = '2026-01-01' }
                    [pscustomobject]@{ id = 5; sha = 'failure'; ref = 'main'; created_at = '2026-01-02' }
                )
            }
        }

        $snapshot = Get-GitHubDashboardSnapshot -Repository 'contoso/app' -DefaultBranch 'main' -Configuration @{
            branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @() } }
        }

        $snapshot.Branches[0].Environments[0].PendingApproval | Should -BeTrue
        $snapshot.Branches[0].Environments[0].SubsequentFailures.Count | Should -Be 1
        $snapshot.Branches[0].Environments[0].PendingDeployments.Count | Should -Be 2
        $snapshot.Branches[0].Environments[0].PendingDeployments[1].Url | Should -Be 'https://github.com/contoso/app/actions/runs/11'
        $snapshot.Branches[0].Environments[0].PendingDeployments[1].EnvironmentId | Should -Be '91'
        $snapshot.Branches[0].Environments[0].PendingDeployments[1].RunId | Should -Be '11'
    }

    It 'renders deployment, failure and approval details' {
        Mock Clear-Host
        Mock Write-Host
        $snapshot = Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'contoso/app' -Branches @(
            [pscustomobject]@{
                Name = 'main'
                Commits = @()
                Environments = @(
                    [pscustomobject]@{
                        Name = 'TEST'
                        LatestDeployment = [pscustomobject]@{ Status = 'success'; DisplayName = '42' }
                        SubsequentFailures = @([pscustomobject]@{ Status = 'failure'; DisplayName = '43' })
                        PendingApproval = $true
                    }
                )
            }
        ) -PendingApprovals @([pscustomobject]@{ Environment = 'TEST'; Status = 'Pending approval' })

        { Show-SetupDashboardConsole -Snapshot $snapshot } | Should -Not -Throw
    }

    It 'shows configuration warnings and an action in the console dashboard' {
        $script:dashboardConsoleLines = [System.Collections.Generic.List[string]]::new()
        $script:dashboardMenuItems = [System.Collections.Generic.List[string]]::new()
        $script:dashboardMenuActions = [System.Collections.Generic.List[object]]::new()
        $script:dashboardMenuAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:dashboardMenuAnswers.Enqueue(0)
        $script:dashboardMenuAnswers.Enqueue(2)
        Mock Clear-Host
        Mock Write-Host { [void]$script:dashboardConsoleLines.Add([string]$Object) }
        Mock Select-FromMenu {
            param($Items)
            $script:dashboardMenuItems = @($Items)
            $script:dashboardMenuAnswers.Dequeue()
        }
        Mock Read-YesNo { throw 'Reviewing warnings must not ask for confirmation.' }
        $snapshot = Get-SetupDashboardDemoSnapshot
        $snapshot.Branches = @()
        $refresh = { $snapshot }

        Show-SetupDashboardConsole -Snapshot $snapshot
        Invoke-SetupDashboardConsole -Title 'Test warnings' -Refresh $refresh -ActionHandler {
            param($Action)
            [void]$script:dashboardMenuActions.Add($Action)
        }

        ($script:dashboardConsoleLines -join "`n") | Should -Match 'Configuration warnings and errors: 1 error and 2 warnings'
        ($script:dashboardConsoleLines -join "`n") | Should -Match 'Error ALM-007'
        $script:dashboardMenuItems[0] | Should -Contain 'Review warnings and errors'
        $script:dashboardMenuActions.Count | Should -Be 1
        $script:dashboardMenuActions[0].operation | Should -Be 'warnings'
    }

    It 'returns from the dashboard menu after loading its snapshot' {
        Mock Show-SetupDashboardConsole
        Mock Select-FromMenu { 1 }
        Invoke-SetupDashboardConsole -Title 'Test' -Refresh {
            Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'contoso/app' -Branches @()
        }

        Should -Invoke Show-SetupDashboardConsole -Times 1
    }

    It 'keeps the console dashboard open and reports a failed action' {
        $script:dashboardMenuAnswers = [System.Collections.Generic.Queue[int]]::new()
        foreach ($answer in @(0, 3)) { $script:dashboardMenuAnswers.Enqueue($answer) }
        $script:dashboardRefreshCount = 0
        $script:dashboardConsoleEvents = [System.Collections.Generic.List[string]]::new()
        Mock Show-SetupDashboardConsole { [void]$script:dashboardConsoleEvents.Add('screen') }
        Mock Read-YesNo { $true }
        Mock Select-FromMenu { $script:dashboardMenuAnswers.Dequeue() }
        Mock Write-Warning { [void]$script:dashboardConsoleEvents.Add([string]$Message) }

        $snapshot = Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'contoso/app' -Branches @(
            [pscustomobject]@{
                Name = 'main'
                Commits = @()
                RunningJobs = @()
                Environments = @([pscustomobject]@{ Name = 'DEV'; IsDevelopment = $true; PendingApproval = $false })
            }
        )

        Invoke-SetupDashboardConsole -Title 'Test' -Refresh {
            $script:dashboardRefreshCount++
            $snapshot
        } -ActionHandler { throw 'Export could not be started.' }

        $script:dashboardRefreshCount | Should -Be 2
        $script:dashboardConsoleEvents.Count | Should -Be 3
        $script:dashboardConsoleEvents[0] | Should -Be 'screen'
        $script:dashboardConsoleEvents[1] | Should -Be 'screen'
        $script:dashboardConsoleEvents[2] | Should -Be 'Dashboard action failed: Export could not be started.'
    }

    It 'offers DEV and approval actions, refreshes, and returns to setup' {
        $script:dashboardMenuAnswers = [System.Collections.Generic.Queue[int]]::new()
        foreach ($answer in @(0, 1, 0, 2, 3, 4)) { $script:dashboardMenuAnswers.Enqueue($answer) }
        $script:dashboardActions = [System.Collections.Generic.List[object]]::new()
        Mock Show-SetupDashboardConsole
        Mock Read-YesNo { $true }
        Mock Select-FromMenu {
            if ($script:dashboardMenuAnswers.Count -eq 0) {
                throw 'Unexpected dashboard menu.'
            }
            $script:dashboardMenuAnswers.Dequeue()
        }

        $snapshot = Get-SetupDashboardSnapshotModel -Provider azDO -Repository 'contoso/app' -Branches @(
            [pscustomobject]@{
                Name = 'main'
                Commits = @([pscustomobject]@{ Id = '0123456789abcdef0123456789abcdef01234567'; Message = 'Selected commit' })
                RunningJobs = @()
                Environments = @(
                    [pscustomobject]@{ Name = 'DEV'; IsDevelopment = $true; PendingApproval = $false }
                    [pscustomobject]@{
                        Name = 'PROD/BLUE'
                        IsDevelopment = $false
                        PendingApproval = $true
                        ApprovalId = 'approval-42'
                        PendingDeployments = @([pscustomobject]@{ RunId = '99' })
                    }
                )
            }
        )
        $refresh = { $snapshot }.GetNewClosure()
        $actionHandler = { param($action) [void]$script:dashboardActions.Add($action) }

        Invoke-SetupDashboardConsole -Title 'Test' -Refresh $refresh -ActionHandler $actionHandler

        @($script:dashboardActions | ForEach-Object { $_.operation }) | Should -Be @('export', 'import', 'approve')
        $script:dashboardActions[2].branch | Should -Be 'main'
        $script:dashboardActions[2].environment | Should -Be 'PROD/BLUE'
        $script:dashboardActions[2].approvalId | Should -Be 'approval-42'
        $script:dashboardActions[2].runId | Should -Be '99'
        $script:dashboardActions[1].parameter | Should -Be '0123456789abcdef0123456789abcdef01234567'
        $script:dashboardMenuAnswers.Count | Should -Be 0
        Should -Invoke Show-SetupDashboardConsole -Times 5
        Should -Invoke Read-YesNo -Times 3 -ParameterFilter { $DefaultNo }
    }

    It 'offers GitHub approval for a uniquely identified pending deployment and honors default no' {
        $script:dashboardItems = @()
        $script:dashboardActions = [System.Collections.Generic.List[object]]::new()
        $script:dashboardMenuAnswers = [System.Collections.Generic.Queue[int]]::new()
        foreach ($answer in @(0, 2, 4)) { $script:dashboardMenuAnswers.Enqueue($answer) }
        Mock Show-SetupDashboardConsole
        Mock Read-YesNo { $false }
        Mock Select-FromMenu {
            param($Items)
            $script:dashboardItems = @($Items)
            $script:dashboardMenuAnswers.Dequeue()
        }

        $snapshot = Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'contoso/app' -Branches @(
            [pscustomobject]@{
                Name = 'main'
                Commits = @()
                RunningJobs = @()
                Environments = @(
                    [pscustomobject]@{ Name = 'DEV'; IsDevelopment = $true; PendingApproval = $false }
                    [pscustomobject]@{
                        Name = 'PROD'
                        IsDevelopment = $false
                        PendingApproval = $true
                        PendingDeployments = @([pscustomobject]@{ RunId = '42'; EnvironmentId = '99' })
                    }
                )
            }
        )

        Invoke-SetupDashboardConsole -Title 'Test' -Refresh { $snapshot }.GetNewClosure() -ActionHandler {
            param($action)
            [void]$script:dashboardActions.Add($action)
        }

        $script:dashboardItems | Should -Contain 'APPROVE main/PROD'
        $script:dashboardActions.Count | Should -Be 0
        Should -Invoke Read-YesNo -Times 2 -ParameterFilter { $DefaultNo }
    }

    It 'calls the Azure DevOps dashboard API with bearer authentication' {
        Mock Invoke-RestMethod { [pscustomobject]@{ value = @() } }

        $result = Invoke-AzDoDashboardApi -Uri 'https://dev.azure.com/contoso/app/_apis/test' -AccessToken 'token'

        $result.value.Count | Should -Be 0
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Headers.Authorization -eq 'Bearer token' -and $Method -eq 'Get'
        } -Times 1
    }

    It 'keeps Azure DevOps pull request checks unknown when a status source is unavailable' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*/iterations?*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 3 }) }
            }
            if ($Uri -like '*/statuses?*') {
                throw 'Status endpoint unavailable.'
            }
            if ($Uri -like '*/policy/evaluations?*') {
                return [pscustomobject]@{
                    value = @([pscustomobject]@{
                            status = 'approved'
                            configuration = [pscustomobject]@{ isEnabled = $true; isBlocking = $true; isDeleted = $false }
                        })
                }
            }
        }

        $checkStatus = Get-AzDoDashboardPullRequestCheckStatus `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryId 'repo-id' `
            -PullRequestId '42' `
            -ProjectId 'project-id' `
            -AccessToken 'token'

        $checkStatus | Should -Be 'unknown'
    }

    It 'keeps Azure DevOps pull request checks unknown when policy evaluation is unavailable' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*/iterations?*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 3 }) }
            }
            if ($Uri -like '*/statuses?*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ state = 'succeeded'; iterationId = 3 }) }
            }
            if ($Uri -like '*/policy/evaluations?*') {
                throw 'Policy endpoint unavailable.'
            }
        }

        $checkStatus = Get-AzDoDashboardPullRequestCheckStatus `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryId 'repo-id' `
            -PullRequestId '42' `
            -ProjectId 'project-id' `
            -AccessToken 'token'

        $checkStatus | Should -Be 'unknown'
    }

    It 'dispatches GitHub EXPORT without contacting a real repository' {
        Mock Invoke-GhApi

        Invoke-GitHubDashboardAction -Repository 'contoso/app' -Branch 'main' -Operation export

        Should -Invoke Invoke-GhApi -ParameterFilter {
            $Endpoint -eq 'repos/contoso/app/actions/workflows/EXPORT.yml/dispatches' -and
            $Method -eq 'POST' -and
            $Body.ref -eq 'main' -and
            $Body.inputs.'commit-message' -eq 'Dashboard export for main'
        } -Times 1
    }

    It 'passes the supplied GitHub EXPORT commit message to the workflow' {
        Mock Invoke-GhApi

        Invoke-GitHubDashboardAction `
            -Repository 'contoso/app' `
            -Branch 'main' `
            -Operation export `
            -ExportCommitMessage 'Export selected solutions'

        Should -Invoke Invoke-GhApi -ParameterFilter {
            $Body.inputs.'commit-message' -eq 'Export selected solutions'
        } -Times 1
    }

    It 'dispatches GitHub IMPORT against the selected commit' {
        Mock Invoke-GhApi

        Invoke-GitHubDashboardAction `
            -Repository 'contoso/app' `
            -Branch 'main' `
            -Operation import `
            -SelectedCommit '0123456789abcdef0123456789abcdef01234567'

        Should -Invoke Invoke-GhApi -ParameterFilter {
            $Body.ref -eq 'main' -and $Body.inputs.'source-commit' -eq '0123456789abcdef0123456789abcdef01234567'
        } -Times 1
    }

    It 'resolves a short GitHub IMPORT selection to a full commit SHA before dispatch' {
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/commits/01234567') {
                return [pscustomobject]@{ sha = '0123456789abcdef0123456789abcdef01234567' }
            }
        }

        Invoke-GitHubDashboardAction `
            -Repository 'contoso/app' `
            -Branch 'main' `
            -Operation import `
            -SelectedCommit '01234567'

        Should -Invoke Invoke-GhApi -ParameterFilter {
            $Endpoint -eq 'repos/contoso/app/actions/workflows/IMPORT.yml/dispatches' -and
            $Body.ref -eq 'main' -and
            $Body.inputs.'source-commit' -eq '0123456789abcdef0123456789abcdef01234567'
        } -Times 1
    }

    It 'dispatches GitHub COMPARE for one branch and environment pair' {
        Mock Invoke-GhApi

        Invoke-GitHubDashboardAction `
            -Repository 'contoso/app' `
            -Branch 'develop' `
            -Environment 'TEST' `
            -Operation compare

        Should -Invoke Invoke-GhApi -ParameterFilter {
            $Endpoint -eq 'repos/contoso/app/actions/workflows/COMPARE.yml/dispatches' -and
            $Method -eq 'POST' -and
            $Body.ref -eq 'develop' -and
            $Body.inputs.target -eq 'develop / TEST'
        } -Times 1
    }

    It 'dispatches GitHub DEPLOY for a selected build and environment' {
        Mock Invoke-GhApi

        Invoke-GitHubDashboardAction `
            -Repository 'contoso/app' `
            -Branch 'develop' `
            -Environment 'TEST' `
            -Build '12345' `
            -Ref 'main' `
            -Operation deploy

        Should -Invoke Invoke-GhApi -ParameterFilter {
            $Endpoint -eq 'repos/contoso/app/actions/workflows/DEPLOY-develop.yml/dispatches' -and
            $Method -eq 'POST' -and
            $Body.ref -eq 'main' -and
            $Body.inputs.'build-run-name' -eq '12345' -and
            $Body.inputs.'target-environment' -eq 'TEST'
        } -Times 1
    }

    It 'maps the latest GitHub COMPARE job to its target' {
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/actions/workflows/COMPARE.yml/runs*') {
                return [pscustomobject]@{ workflow_runs = @([pscustomobject]@{ id = 77 }) }
            }
            if ($Endpoint -like '*/actions/runs/77/jobs*') {
                return [pscustomobject]@{
                    jobs = @([pscustomobject]@{
                            name         = 'Compare main / TEST'
                            status       = 'completed'
                            conclusion   = 'success'
                            started_at   = '2026-01-01T10:00:00Z'
                            completed_at = '2026-01-01T10:05:00Z'
                            html_url     = 'https://github.com/contoso/app/actions/runs/77'
                        })
                }
            }
        }

        $map = Get-GitHubDashboardAnalysisStatusMap -Repository 'contoso/app' -Targets @('main / TEST')

        $map['main / TEST'].Status | Should -Be 'succeeded'
        $map['main / TEST'].Url | Should -Be 'https://github.com/contoso/app/actions/runs/77'
    }

    It 'rejects GitHub COMPARE without a deployment environment' {
        Mock Invoke-GhApi

        {
            Invoke-GitHubDashboardAction -Repository 'contoso/app' -Branch 'develop' -Operation compare
        } | Should -Throw '*deployment environment*'

        Should -Invoke Invoke-GhApi -Times 0
    }

    It 'approves a specific GitHub pending deployment by run and environment ID' {
        $script:dashboardGithubApprovalEndpoint = ''
        $script:dashboardGithubApprovalMethod = ''
        $script:dashboardGithubApprovalBody = $null
        Mock Invoke-GhApi {
            param($Endpoint, $Method, $Body)
            $script:dashboardGithubApprovalEndpoint = $Endpoint
            $script:dashboardGithubApprovalMethod = $Method
            $script:dashboardGithubApprovalBody = $Body
            [pscustomobject]@{ ok = $true }
        }

        Invoke-GitHubDashboardAction `
            -Repository 'contoso/app' `
            -Branch 'main' `
            -Operation approve `
            -RunId '123' `
            -EnvironmentId '456'

        $script:dashboardGithubApprovalEndpoint | Should -Be 'repos/contoso/app/actions/runs/123/pending_deployments'
        $script:dashboardGithubApprovalMethod | Should -Be 'POST'
        $script:dashboardGithubApprovalBody.environment_ids | Should -Be @(456)
        $script:dashboardGithubApprovalBody.state | Should -Be 'approved'
        $script:dashboardGithubApprovalBody.comment | Should -Be 'Approved from the ALM4Dataverse dashboard.'
    }

    It 'rejects invalid GitHub approval identifiers without calling the API' {
        Mock Invoke-GhApi

        {
            Invoke-GitHubDashboardAction `
                -Repository 'contoso/app' `
                -Branch 'main' `
                -Operation approve `
                -RunId 'run-123' `
                -EnvironmentId '456'
        } | Should -Throw '*valid run and environment IDs*'

        Should -Invoke Invoke-GhApi -Times 0
    }

    It 'builds an Azure DevOps IMPORT queue request without sending it to the service' {
        Mock Invoke-RestMethod {
            param($Uri)
            if ($Uri -like '*_apis/build/definitions*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 42; name = 'repo-IMPORT' }) }
            }
            [pscustomobject]@{ id = 99 }
        }

        Invoke-AzDoDashboardAction `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryName 'repo' `
            -Branch 'main' `
            -AccessToken 'token' `
            -Operation import `
            -SelectedCommit '0123456789abcdef0123456789abcdef01234567'

        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Method -eq 'Get' -and $Uri -like '*_apis/build/definitions*'
        } -Times 1
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Method -eq 'Post' -and $Uri -like '*_apis/build/builds*' -and
            $Body -like '*"id":42*' -and
            $Body -like '*"sourceVersion":"0123456789abcdef0123456789abcdef01234567"*'
        } -Times 1
    }

    It 'queues Azure DevOps EXPORT with the caller-supplied commit message' {
        Mock Invoke-RestMethod {
            param($Uri)
            if ($Uri -like '*_apis/build/definitions*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 43; name = 'repo-EXPORT' }) }
            }
            [pscustomobject]@{ id = 99 }
        }

        Invoke-AzDoDashboardAction `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryName 'repo' `
            -Branch 'main' `
            -AccessToken 'token' `
            -Operation export `
            -CommitMessage 'Export selected solutions'

        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Method -eq 'Post' -and $Uri -like '*_apis/build/builds*' -and
            $Body -like '*"templateParameters":{"commitMessage":"Export selected solutions"}*'
        } -Times 1
    }

    It 'queues Azure DevOps COMPARE for one branch and environment pair' {
        Mock Invoke-RestMethod {
            param($Uri)
            if ($Uri -like '*_apis/build/definitions*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 44; name = 'repo-COMPARE' }) }
            }
            [pscustomobject]@{ id = 99 }
        }

        Invoke-AzDoDashboardAction `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryName 'repo' `
            -Branch 'develop' `
            -AccessToken 'token' `
            -Operation compare `
            -Environment 'TEST'

        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Method -eq 'Post' -and $Uri -like '*_apis/build/builds*' -and
            $Body -like '*"id":44*' -and
            $Body -like '*"analysisTarget":"develop|TEST"*'
        } -Times 1
    }

    It 'queues Azure DevOps DEPLOY for a selected build and only the target stage' {
        Mock Invoke-RestMethod {
            param($Uri)
            if ($Uri -like '*_apis/build/definitions*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 45; name = 'repo-DEPLOY-main' }) }
            }
            [pscustomobject]@{ id = 99 }
        }

        Invoke-AzDoDashboardAction `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryName 'repo' `
            -Branch 'main' `
            -AccessToken 'token' `
            -Operation deploy `
            -Environment 'TEST' `
            -BuildRunId '123' `
            -StagesToSkip @('Deploy_PROD')

        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Method -eq 'Post' -and $Uri -like '*_apis/pipelines/45/runs*' -and
            $Body -like '*"runId":123*' -and
            $Body -like '*stagesToSkip*Deploy_PROD*'
        } -Times 1
    }

    It 'maps the latest Azure DevOps COMPARE stage to its target' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*_apis/build/definitions*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 55; name = 'repo-COMPARE' }) }
            }
            if ($Uri -like '*_apis/build/builds?definitions=55*') {
                return [pscustomobject]@{
                    value = @([pscustomobject]@{
                            id    = 88
                            status = 'completed'
                            result = 'failed'
                            finishTime = '2026-01-01T10:00:00Z'
                        })
                }
            }
            if ($Uri -like '*_apis/build/builds/88/timeline*') {
                return [pscustomobject]@{
                    records = @([pscustomobject]@{
                            type        = 'Stage'
                            name        = 'Analyze main / TEST'
                            state       = 'completed'
                            result      = 'failed'
                            finishTime  = '2026-01-01T10:05:00Z'
                            startTime   = '2026-01-01T10:00:00Z'
                        })
                }
            }
        }

        $map = Get-AzDoDashboardAnalysisStatusMap `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryName 'repo' `
            -AccessToken 'token' `
            -Targets @('main / TEST')

        $map['main / TEST'].Status | Should -Be 'failed'
        $map['main / TEST'].Url | Should -Be 'https://dev.azure.com/contoso/app/_build/results?buildId=88'
    }

    It 'fails Azure DevOps COMPARE when the analysis pipeline is missing' {
        Mock Invoke-RestMethod {
            [pscustomobject]@{ value = @() }
        }

        {
            Invoke-AzDoDashboardAction `
                -Organization 'contoso' `
                -Project 'app' `
                -RepositoryName 'repo' `
                -Branch 'develop' `
                -AccessToken 'token' `
                -Operation compare `
                -Environment 'TEST'
        } | Should -Throw "*repo-COMPARE*"

        Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Post' } -Times 0
    }

    It 'updates Azure DevOps approvals through the documented collection endpoint with an array body' {
        $script:dashboardApprovalPatchUri = ''
        $script:dashboardApprovalPatchMethod = ''
        $script:dashboardApprovalPatchBody = ''
        Mock Invoke-RestMethod {
            param($Uri, $Method, $Body)
            $script:dashboardApprovalPatchUri = $Uri
            $script:dashboardApprovalPatchMethod = $Method
            $script:dashboardApprovalPatchBody = $Body
            [pscustomobject]@{ value = @() }
        }

        Invoke-AzDoDashboardAction `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryName 'repo' `
            -Branch 'main' `
            -AccessToken 'token' `
            -Operation approve `
            -ApprovalId '00000000-0000-0000-0000-000000000042'

        $script:dashboardApprovalPatchUri | Should -Be 'https://dev.azure.com/contoso/app/_apis/pipelines/approvals?api-version=7.1'
        $script:dashboardApprovalPatchMethod | Should -Be 'Patch'
        $script:dashboardApprovalPatchBody.TrimStart().StartsWith('[') | Should -BeTrue
        $approvalBody = ConvertFrom-Json -InputObject $script:dashboardApprovalPatchBody
        $approvalBody | Should -HaveCount 1
        $approvalBody[0].approvalId | Should -Be '00000000-0000-0000-0000-000000000042'
        $approvalBody[0].status | Should -Be 'approved'
    }
}
