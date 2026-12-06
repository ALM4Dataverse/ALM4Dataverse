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
                        body = "Build: 1.0.42-main`nSource commit: abcdef0123456789abcdef0123456789abcdef01"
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
    }

    It 'uses Azure DevOps pending approvals as read-only dashboard state' {
        Mock Invoke-AzDoDashboardApi {
            param($Uri)
            if ($Uri -like '*build/builds*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ result = 'succeeded'; buildNumber = '42'; sourceVersion = '1234567890'; finishTime = '2026-01-01T00:00:00Z' }) }
            }
            return [pscustomobject]@{ value = @([pscustomobject]@{ environment = [pscustomobject]@{ name = 'TEST' }; pipeline = [pscustomobject]@{ name = 'deploy' } }) }
        }

        $snapshot = Get-AzDoDashboardSnapshot `
            -Organization 'contoso' `
            -Project 'app' `
            -Repository @{ id = 'repo-id'; name = 'app' } `
            -AccessToken 'token' `
            -Configuration @{ branches = @{ main = @{ developmentEnvironment = 'DEV'; deploymentEnvironments = @('TEST') } } }

        $snapshot.PendingApprovals[0].Status | Should -Be 'Pending approval'
        $snapshot.Branches[0].Environments[0].LatestDeployment.DisplayName | Should -Be '42'
    }

    It 'shows failed deployments after the latest successful deployment' {
        Mock Invoke-GhApi {
            param($Endpoint)
            if ($Endpoint -like '*/compare/*') { return [pscustomobject]@{ ahead_by = 0; behind_by = 0; commits = @() } }
            if ($Endpoint -like '*/actions/runs*') {
                return [pscustomobject]@{
                    workflow_runs = @(
                        [pscustomobject]@{ status = 'waiting'; head_sha = 'pending-one'; html_url = 'https://github.com/contoso/app/actions/runs/10' }
                        [pscustomobject]@{ status = 'pending'; head_sha = 'pending-two'; html_url = 'https://github.com/contoso/app/actions/runs/11' }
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

    It 'returns from the dashboard menu after loading its snapshot' {
        Mock Show-SetupDashboardConsole
        Mock Select-FromMenu { 1 }
        Invoke-SetupDashboardConsole -Title 'Test' -Refresh {
            Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'contoso/app' -Branches @()
        }

        Should -Invoke Show-SetupDashboardConsole -Times 1
    }

    It 'offers DEV and approval actions, refreshes, and returns to setup' {
        $script:dashboardMenuAnswers = [System.Collections.Generic.Queue[int]]::new()
        foreach ($answer in @(0, 1, 2, 3, 4)) { $script:dashboardMenuAnswers.Enqueue($answer) }
        $script:dashboardActions = [System.Collections.Generic.List[object]]::new()
        Mock Show-SetupDashboardConsole
        Mock Select-FromMenu {
            if ($script:dashboardMenuAnswers.Count -eq 0) {
                throw 'Unexpected dashboard menu.'
            }
            $script:dashboardMenuAnswers.Dequeue()
        }

        $snapshot = Get-SetupDashboardSnapshotModel -Provider GitHub -Repository 'contoso/app' -Branches @(
            [pscustomobject]@{
                Name = 'main'
                Commits = @()
                RunningJobs = @()
                Environments = @(
                    [pscustomobject]@{ Name = 'DEV'; IsDevelopment = $true; PendingApproval = $false }
                    [pscustomobject]@{ Name = 'PROD'; IsDevelopment = $false; PendingApproval = $true }
                )
            }
        )
        $refresh = { $snapshot }.GetNewClosure()
        $actionHandler = { param($action) [void]$script:dashboardActions.Add($action) }

        Invoke-SetupDashboardConsole -Title 'Test' -Refresh $refresh -ActionHandler $actionHandler

        @($script:dashboardActions | ForEach-Object { $_.operation }) | Should -Be @('export', 'import', 'approve')
        $script:dashboardActions[2].branch | Should -Be 'main'
        $script:dashboardActions[2].environment | Should -Be 'PROD'
        $script:dashboardMenuAnswers.Count | Should -Be 0
        Should -Invoke Show-SetupDashboardConsole -Times 5
    }

    It 'calls the Azure DevOps dashboard API with bearer authentication' {
        Mock Invoke-RestMethod { [pscustomobject]@{ value = @() } }

        $result = Invoke-AzDoDashboardApi -Uri 'https://dev.azure.com/contoso/app/_apis/test' -AccessToken 'token'

        $result.value.Count | Should -Be 0
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Headers.Authorization -eq 'Bearer token' -and $Method -eq 'Get'
        } -Times 1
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
            $Body.ref -eq '0123456789abcdef0123456789abcdef01234567'
        } -Times 1
    }

    It 'builds an Azure DevOps IMPORT queue request without sending it to the service' {
        Mock Invoke-RestMethod {
            param($Uri)
            if ($Uri -like '*_apis/build/definitions*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 42 }) }
            }
            [pscustomobject]@{ id = 99 }
        }

        Invoke-AzDoDashboardAction `
            -Organization 'contoso' `
            -Project 'app' `
            -RepositoryName 'repo' `
            -Branch 'main' `
            -AccessToken 'token' `
            -Operation import

        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Method -eq 'Get' -and $Uri -like '*_apis/build/definitions*'
        } -Times 1
        Should -Invoke Invoke-RestMethod -ParameterFilter {
            $Method -eq 'Post' -and $Uri -like '*_apis/build/builds*' -and $Body -like '*"id":42*'
        } -Times 1
    }
}
