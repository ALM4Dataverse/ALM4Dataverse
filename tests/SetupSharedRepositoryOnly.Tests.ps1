param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    # Mock targets must exist on runners where the VSTeam module is not installed.
    function Get-VSTeamProject {}
    function Get-VSTeamGitRepository {}
    function Add-VSTeamGitRepository {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Pester mock target signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Name', Justification = 'Pester mock target signature.')]
        param($ProjectName, $Name)
    }
    . (Join-Path $script:repoRoot 'tests/helpers/SpectreTestTypes.ps1')
    Add-TestSpectreType
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
    . (Join-Path $script:repoRoot 'tests/helpers/SetupTestHelpers.ps1')
    foreach ($entryPoint in @('setup-github.ps1', 'setup-azdo.ps1')) {
        $providerAst = Get-SetupProviderAst -RepositoryRoot $script:repoRoot -EntryPoint $entryPoint
        foreach ($definition in $providerAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }
}

Describe 'Shared repository completion guidance' {
    It 'describes both floating and pinned consuming-repository follow-up steps' {
        $lines = @(Get-SetupSharedRepositoryConsumerGuidance)
        $lines.Count | Should -Be 2
        ($lines -join ' ') | Should -Match 'APPLY-CONFIG'
        ($lines -join ' ') | Should -Match 'floating branch'
        ($lines -join ' ') | Should -Match 'pinned'
        ($lines -join ' ') | Should -Match 'move the ref forwards'
    }

    It 'keeps the finish screen results in the order setup gives them' {
        foreach ($command in @('Show-SetupCompletionScreen', 'Show-SetupWebCompletionScreen')) {
            $type = (Get-Command $command).Parameters['SummaryValues'].ParameterType
            $names = @('Application repository', 'Configured branches', 'Solution source branch', 'Configured environments', 'Update strategy')
            $values = [ordered]@{}
            foreach ($name in $names) { $values[$name] = 'value' }

            $converted = [System.Management.Automation.LanguagePrimitives]::ConvertTo($values, $type)
            @($converted.Keys) | Should -Be $names -Because "$command must not reorder the results"
        }
    }

    It 'renders completion guidance in console and browser completion screens' {
        Show-SetupCompletionScreen -Heading Done -AccessLabel Repository -AccessUrl 'https://example.invalid/repo' -SummaryValues @{ Repository = 'repo' } -NextStepGuidance @('Run APPLY-CONFIG for floating refs', 'Run setup and move the ref forwards for pinned refs')
        ([Spectre.Console.AnsiConsole]::Output | Out-String) | Should -Match 'Run APPLY-CONFIG for floating refs'

        Mock Read-SetupWebPromptAction { }
        Mock Publish-SetupWebState { }
        Mock Add-SetupWebActivity { }
        Mock Register-SetupLauncherTerminalState { }
        Mock Get-SetupWebPromptBase { [ordered]@{ id = 'complete-1'; kind = 'complete' } }
        $script:SetupWebFinished = $false
        $script:SetupWebInteractiveVersion = 0
        Show-SetupWebCompletionScreen -Heading Done -AccessLabel Repository -AccessUrl 'https://example.invalid/repo' -SummaryValues @{ Repository = 'repo' } -NextStepGuidance @('Run APPLY-CONFIG for floating refs')
        $script:SetupWebPrompt['nextStepGuidance'][0] | Should -Be 'Run APPLY-CONFIG for floating refs'
    }
}

Describe 'GitHub shared-repository-only guided setup' {
    BeforeEach {
        $script:githubUpdateCalls = [System.Collections.Generic.List[object]]::new()
        $script:githubSelectionCalls = [System.Collections.Generic.List[object]]::new()
        $script:completion = $null
        $script:previewResult = $null
        $script:ALM4DataverseRef = 'v1.2.3'
        $script:githubUpdateKind = 'FastForward'
        $script:githubBackupConfirmed = $false
        $script:githubStrategyIndex = 0
        $script:githubApplyResult = $null
        $script:githubAccessPolicyChecked = $true
        $script:githubAccessPolicyChangeRequired = $true
        $script:githubSummaryTables = [System.Collections.Generic.List[object]]::new()

        Mock Initialize-GitHubSetupAuthentication { [pscustomobject]@{ TenantId = ''; GitHubUser = 'fixture'; GitHubUserId = 1 } }
        Mock Publish-SetupWebIdentity { }
        Mock Get-GitHubSharedRepositoryUpstreamMetadata {
            [ordered]@{
                StateFileUpstreamRepository = 'ALM4Dataverse/ALM4Dataverse'
                StateFileTag                = 'v1.2.3'
                RepositoryVariableUpstream  = ''
                LocalUpstreamRepository     = ''
                LocalTag                    = ''
            }
        }
        Mock Resolve-SharedRepositoryUpstreamTarget {
            param(
                $DetectedRepository, $PreferredRepository, $FallbackRepository, $PreferredRef,
                $FallbackCurrentTag, $StateFileUpstreamRepository, $StateFileTag, $FindHistoryTag,
                $ExistingToken, [switch]$AllowLoginToken, [switch]$IncludeAllReleases,
                $SelectionTitle, $PromptGuidanceDocRelativePath, $PromptGuidanceRef
            )
            $null = @($DetectedRepository, $PreferredRepository, $FallbackRepository, $PreferredRef, $FallbackCurrentTag, $StateFileUpstreamRepository, $StateFileTag, $FindHistoryTag, $ExistingToken, $AllowLoginToken, $IncludeAllReleases, $SelectionTitle, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
            [pscustomobject]@{
                UpstreamRepository   = 'ALM4Dataverse/ALM4Dataverse'
                UpstreamGitSource    = 'https://github.com/ALM4Dataverse/ALM4Dataverse.git'
                TargetReference      = 'v1.2.3'
                CurrentRelease       = 'v1.2.3'
                CurrentReleaseSource = 'StateFile'
                Releases             = @()
                AvailableReleases    = @()
                UpstreamAccessToken  = ''
            }
        }
        Mock Initialize-GitHubSharedWorkflowFork {
            param(
                $UpstreamFullName, $DefaultOwner, $UpstreamGitSource, $Reference,
                $PreferredRepositoryFullName, [switch]$SelectOnly, [switch]$UsePreferredRepository,
                [switch]$ExistingOnly
            )
            $null = @($UpstreamFullName, $DefaultOwner, $UpstreamGitSource, $Reference, $PreferredRepositoryFullName, $UsePreferredRepository)
            $script:githubSelectionCalls.Add([pscustomobject]@{ SelectOnly = [bool]$SelectOnly; ExistingOnly = [bool]$ExistingOnly })
            [pscustomobject]@{
                nameWithOwner    = 'example-org/shared'
                defaultBranchRef = @{ name = 'main' }
                NewlyCreated     = $false
            }
        }
        Mock Set-Alm4DataverseDocumentationSource { }
        Mock Show-KeyValueSummaryTable {
            param($Heading, $Values)
            $script:githubSummaryTables.Add([pscustomobject]@{ Heading = $Heading; Values = $Values })
        }
        Mock Get-Alm4DataverseDocUrl { param($RelativePath) "https://example.invalid/$RelativePath" }
        Mock Confirm-GitHubSharedWorkflowBackup { $script:githubBackupConfirmed }
        Mock Select-FromMenu { $script:githubStrategyIndex }
        Mock Show-SetupCompletionScreen {
            param($Heading, $AccessLabel, $AccessUrl, $SummaryValues, $NextStepGuidance, $NextStepLinks)
            $script:completion = @{
                Heading          = $Heading
                AccessLabel      = $AccessLabel
                AccessUrl        = $AccessUrl
                SummaryValues    = $SummaryValues
                NextStepGuidance = @($NextStepGuidance)
                NextStepLinks    = @($NextStepLinks)
            }
        }
        Mock Update-GitHubSharedWorkflowRepositoryState {
            param($RepositoryState, $UpstreamFullName, $DefaultOwner, $UpstreamGitSource, $Reference, $CheckOnly, $ContinueOnCheckError, $UpdateStrategy, $CreateBackup, $AccessPolicyCheckOnly, $UpstreamAccessToken)
            $null = @($DefaultOwner, $ContinueOnCheckError, $AccessPolicyCheckOnly)
                $script:githubUpdateCalls.Add([pscustomobject]@{
                    RepositoryState    = $RepositoryState
                    UpstreamFullName   = $UpstreamFullName
                    UpstreamGitSource  = $UpstreamGitSource
                    UpstreamAccessToken = $UpstreamAccessToken
                    Reference          = $Reference
                    CheckOnly          = [bool]$CheckOnly
                    UpdateStrategy     = [string]$UpdateStrategy
                    CreateBackup       = [bool]$CreateBackup
                })
            if ($CheckOnly) {
                $RepositoryState.UpdateKind = $script:githubUpdateKind
                $RepositoryState.PendingUpdate = $script:githubUpdateKind -ne 'UpToDate'
                $RepositoryState.UpdateStatus = if ($script:githubUpdateKind -eq 'Diverged') { "Diverged from '$Reference'; define an update strategy." } else { "Fast-forward from '$Reference' is available." }
                $RepositoryState.CanFastForward = $script:githubUpdateKind -eq 'FastForward'
                $RepositoryState.IsAhead = $false
                $RepositoryState.UpdateStrategy = ''
                $RepositoryState.ActionsAccessPolicyCheckedDuringSetup = $script:githubAccessPolicyChecked
                $RepositoryState.ActionsAccessPolicyChangedDuringSetup = $false
                $RepositoryState.ActionsAccessPolicyChangeRequired = $script:githubAccessPolicyChangeRequired
                $RepositoryState.ActionsAccessLevel = 'organization'
            }
            else {
                $RepositoryState.Changed = $true
                $RepositoryState.UpdateStatus = "Updated to '$Reference'."
                $RepositoryState.BackupBranchCreatedDuringSetup = [bool]$CreateBackup
                $RepositoryState.BackupBranchName = if ($CreateBackup) { 'alm4dataverse-setup-backup/main/20260101T000000000Z' } else { '' }
            }
        }
        Mock Invoke-SetupWizard {
            param($Title, $Steps, $PreviewAction, $PreviewActionName, $RequirePreview, $ApplyAction, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            $null = @($Title, $PreviewActionName, $RequirePreview, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            foreach ($step in @($Steps)) { & $step.Action }
            $script:previewResult = & $PreviewAction
            return & $ApplyAction
        }
    }

    It 'assesses, previews and applies a fast-forward update and shows consumer guidance' {
        $result = Invoke-GitHubSharedRepositoryOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.Changed | Should -BeTrue
        $result.Strategy | Should -Be 'FastForward'
        $result.Repository | Should -Be 'example-org/shared'
        $result.Branch | Should -Be 'main'
        $script:previewResult | Should -BeTrue
        $applyCalls = @($script:githubUpdateCalls | Where-Object { -not $_.CheckOnly })
        $applyCalls.Count | Should -Be 1
        $applyCalls[0].UpdateStrategy | Should -Be 'FastForward'
        $applyCalls[0].CreateBackup | Should -BeFalse
        $script:completion.Heading | Should -Be 'Shared repository setup completed successfully!'
        $script:completion.AccessUrl | Should -Be 'https://github.com/example-org/shared'
        $script:completion.SummaryValues['Shared repository'] | Should -Be 'example-org/shared'
        $script:completion.SummaryValues['Shared branch'] | Should -Be 'main'
        $script:completion.SummaryValues['Update strategy'] | Should -Be 'FastForward'
        $script:completion.NextStepGuidance.Count | Should -BeGreaterThan 0
        ($script:completion.NextStepGuidance -join ' ') | Should -Match 'APPLY-CONFIG'
        $script:githubSelectionCalls.Count | Should -Be 1
        $script:githubSelectionCalls[0].SelectOnly | Should -BeTrue
        $script:githubSelectionCalls[0].ExistingOnly | Should -BeTrue
    }

    It 'lists the Actions access-policy write in the shared-repository-only assessment and preview' {
        $result = Invoke-GitHubSharedRepositoryOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.Changed | Should -BeTrue
        $assessmentTable = $script:githubSummaryTables | Where-Object { $_.Heading -eq 'Shared repository assessment' } | Select-Object -Last 1
        $previewTable = $script:githubSummaryTables | Where-Object { $_.Heading -eq 'Shared repository update plan' } | Select-Object -Last 1
        $assessmentTable | Should -Not -BeNullOrEmpty
        $previewTable | Should -Not -BeNullOrEmpty
        $assessmentTable.Values['Actions access policy'] | Should -Match '^Update:'
        $assessmentTable.Values['Actions access policy'] | Should -Match "'organization'"
        $previewTable.Values['Actions access policy'] | Should -Match '^Update:'
        $previewTable.Values['Actions access policy'] | Should -Match "'organization'"
    }

    It 'reports an unverified Actions access policy as a review item' {
        $script:githubAccessPolicyChecked = $false
        $result = Invoke-GitHubSharedRepositoryOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.Changed | Should -BeTrue
        $previewTable = $script:githubSummaryTables | Where-Object { $_.Heading -eq 'Shared repository update plan' } | Select-Object -Last 1
        $previewTable.Values['Actions access policy'] | Should -Match '^Review:'
        $previewTable.Values['Actions access policy'] | Should -Match 'could not verify'
    }

    It 'uses the selected upstream repository, release and read token for the update' {
        Mock Resolve-SharedRepositoryUpstreamTarget {
            [pscustomobject]@{
                UpstreamRepository   = 'contoso/private-upstream'
                UpstreamGitSource    = 'https://github.com/contoso/private-upstream.git'
                TargetReference      = 'v1.9.0'
                CurrentRelease       = 'v1.2.3'
                CurrentReleaseSource = 'StateFile'
                Releases             = @()
                AvailableReleases    = @()
                UpstreamAccessToken  = 'fixture-upstream-token'
            }
        }
        $result = Invoke-GitHubSharedRepositoryOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3' -PreferredUpstreamRepository 'contoso/private-upstream'
        $result.UpstreamRepository | Should -Be 'contoso/private-upstream'
        $result.TargetVersion | Should -Be 'v1.9.0'
        $applyCalls = @($script:githubUpdateCalls | Where-Object { -not $_.CheckOnly })
        $applyCalls.Count | Should -Be 1
        $applyCalls[0].UpstreamFullName | Should -Be 'contoso/private-upstream'
        $applyCalls[0].UpstreamGitSource | Should -Be 'https://github.com/contoso/private-upstream.git'
        $applyCalls[0].Reference | Should -Be 'v1.9.0'
        $applyCalls[0].UpstreamAccessToken | Should -Be 'fixture-upstream-token'
        $script:completion.SummaryValues['Current upstream release'] | Should -Be 'v1.2.3'
        Should -Invoke Get-GitHubSharedRepositoryUpstreamMetadata -Times 1 -Exactly
    }

    It 'reports leaving a repository unchanged separately from having no update' {
        $script:githubStrategyIndex = 1
        $result = Invoke-GitHubSharedRepositoryOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.Strategy | Should -Be 'LeaveUnchanged'
        $result.Changed | Should -BeFalse
        @($script:githubUpdateCalls | Where-Object { -not $_.CheckOnly }).Count | Should -Be 0
        $script:completion.SummaryValues['Shared repository state'] | Should -Be 'Left unchanged by request'
    }

    It 'confirms and defers a rebase backup to apply' {
        $script:githubUpdateKind = 'Diverged'
        $script:githubBackupConfirmed = $true
        $result = Invoke-GitHubSharedRepositoryOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.Strategy | Should -Be 'Rebase'
        $applyCalls = @($script:githubUpdateCalls | Where-Object { -not $_.CheckOnly })
        $applyCalls[0].UpdateStrategy | Should -Be 'Rebase'
        $applyCalls[0].CreateBackup | Should -BeTrue
        $result.BackupBranchCreated | Should -BeTrue
        $script:completion.SummaryValues['Backup branch'] | Should -Be 'alm4dataverse-setup-backup/main/20260101T000000000Z'
    }

    It 'returns after an exited wizard without showing completion' {
        Mock Show-SetupWebStopScreen { }
        Mock Invoke-SetupWizard { throw 'Setup exited without applying changes.' }
        $result = Invoke-GitHubSharedRepositoryOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3' -WebMode
        $result | Should -BeNullOrEmpty
        $script:completion | Should -BeNullOrEmpty
        Should -Invoke Show-SetupWebStopScreen -Times 1 -Exactly
    }
}

Describe 'Azure DevOps shared-repository-only guided setup' {
    BeforeEach {
        $script:azdoUpdateCalls = [System.Collections.Generic.List[object]]::new()
        $script:azdoSelectionCalls = [System.Collections.Generic.List[object]]::new()
        $script:azdoCompletion = $null
        $script:azdoPreviewResult = $null
        $script:azdoUpdateKind = 'FastForward'
        $script:azdoBackupConfirmed = $true
        $script:azdoStrategyIndex = 0
        $script:azdoBackupPromptCalls = [System.Collections.Generic.List[object]]::new()
        $script:azdoUpdateCallsAtBackupPrompt = -1

        Mock Initialize-AzDoAuthentication { [pscustomobject]@{ AuthResult = [pscustomobject]@{ TenantId = 'tenant-1' }; AccessToken = [pscustomobject]@{ Token = 'fixture-azdo-token' }; SecureToken = 'secure' } }
        Mock Initialize-AzDoOrganization { [pscustomobject]@{ Name = 'ExampleOrg'; Uri = 'https://dev.azure.com/ExampleOrg' } }
        Mock Get-VSTeamProject { @([pscustomobject]@{ Name = 'ExampleProject'; Id = 'project-1' }) }
        Mock Get-AzDoSharedRepositoryUpstreamMetadata {
            [ordered]@{
                StateFileUpstreamRepository = 'ALM4Dataverse/ALM4Dataverse'
                StateFileTag                = 'v1.2.3'
                LocalUpstreamRepository     = ''
                LocalTag                    = ''
            }
        }
        Mock Resolve-SharedRepositoryUpstreamTarget {
            param(
                $DetectedRepository, $PreferredRepository, $FallbackRepository, $PreferredRef,
                $FallbackCurrentTag, $StateFileUpstreamRepository, $StateFileTag, $FindHistoryTag,
                $ExistingToken, [switch]$AllowLoginToken, [switch]$IncludeAllReleases,
                $SelectionTitle, $PromptGuidanceDocRelativePath, $PromptGuidanceRef
            )
            $null = @($DetectedRepository, $PreferredRepository, $FallbackRepository, $PreferredRef, $FallbackCurrentTag, $StateFileUpstreamRepository, $StateFileTag, $FindHistoryTag, $ExistingToken, $AllowLoginToken, $IncludeAllReleases, $SelectionTitle, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
            [pscustomobject]@{
                UpstreamRepository   = 'ALM4Dataverse/ALM4Dataverse'
                UpstreamGitSource    = 'https://github.com/ALM4Dataverse/ALM4Dataverse.git'
                TargetReference      = 'v1.2.3'
                CurrentRelease       = 'v1.2.3'
                CurrentReleaseSource = 'StateFile'
                Releases             = @()
                AvailableReleases    = @()
                UpstreamAccessToken  = ''
            }
        }
        Mock Select-AzDoSharedRepository {
            param($ProjectName, $PreferredRepositoryName, $ExcludeRepositoryName, [switch]$UsePreferredIfAvailable, [switch]$RequirePreferred, [switch]$ValidatePreferredOnly, [switch]$ExistingOnly)
            $null = @($ProjectName, $PreferredRepositoryName, $ExcludeRepositoryName, $UsePreferredIfAvailable, $RequirePreferred, $ValidatePreferredOnly)
            $script:azdoSelectionCalls.Add([pscustomobject]@{ ExistingOnly = [bool]$ExistingOnly })
            [pscustomobject]@{
                Id            = 'repo-1'
                Name          = 'shared'
                remoteUrl     = 'https://dev.azure.com/ExampleOrg/ExampleProject/_git/shared'
                defaultBranch = 'refs/heads/main'
            }
        }
        Mock Set-Alm4DataverseDocumentationSource { }
        Mock Show-KeyValueSummaryTable { param($Heading, $Values) $null = @($Heading, $Values) }
        Mock Get-Alm4DataverseDocUrl { param($RelativePath) "https://example.invalid/$RelativePath" }
        Mock Read-YesNo {
            $script:azdoBackupPromptCalls.Add([pscustomobject]@{
                    Prompt    = [string]$Prompt
                    DefaultNo = [bool]$DefaultNo
                })
            $script:azdoUpdateCallsAtBackupPrompt = $script:azdoUpdateCalls.Count
            $script:azdoBackupConfirmed
        }
        Mock Select-FromMenu {
            if ($Title -like 'Select the Azure DevOps project*') { 0 } else { $script:azdoStrategyIndex }
        }
        Mock Show-SetupCompletionScreen {
            param($Heading, $AccessLabel, $AccessUrl, $SummaryValues, $NextStepGuidance, $NextStepLinks)
            $script:azdoCompletion = @{
                Heading          = $Heading
                AccessLabel      = $AccessLabel
                AccessUrl        = $AccessUrl
                SummaryValues    = $SummaryValues
                NextStepGuidance = @($NextStepGuidance)
                NextStepLinks    = @($NextStepLinks)
            }
        }
        Mock Get-AzDoSharedRepositoryUpdateState {
            param($ProjectName, $RepositoryId, $RepositoryName, $RepositoryRemoteUrl, $UpstreamGitSource, $Reference, $AccessToken, $ContinueOnError, $UpstreamAccessToken)
            $null = @($ProjectName, $RepositoryId, $RepositoryName, $RepositoryRemoteUrl, $UpstreamGitSource, $AccessToken, $ContinueOnError, $UpstreamAccessToken)
            [pscustomobject]@{
                UpdateKind    = $script:azdoUpdateKind
                UpdateStatus  = if ($script:azdoUpdateKind -eq 'Diverged') { "Diverged from '$Reference'; define an update strategy." } else { "Fast-forward from '$Reference' is available." }
                PendingUpdate = $script:azdoUpdateKind -ne 'UpToDate'
                CanFastForward = $script:azdoUpdateKind -eq 'FastForward'
                IsAhead       = $false
            }
        }
        Mock Invoke-AzDoSharedRepositorySync {
            param($ProjectName, $RepositoryId, $RepositoryName, $RepositoryRemoteUrl, $UpstreamGitSource, $Reference, $AccessToken, $UpdateStrategy, $PromptForStrategy, $CreateBackup, $UpstreamAccessToken)
            $null = @($RepositoryId, $RepositoryRemoteUrl, $UpstreamGitSource, $AccessToken, $PromptForStrategy, $UpstreamAccessToken)
            $script:azdoUpdateCalls.Add([pscustomobject]@{
                    ProjectName = $ProjectName; RepositoryName = $RepositoryName; UpdateStrategy = [string]$UpdateStrategy; CreateBackup = [bool]$CreateBackup
                })
            [pscustomobject]@{
                UpdateKind = $script:azdoUpdateKind
                UpdateStatus = "Updated to '$Reference'."
                PendingUpdate = $false
                Changed = $true
                BackupBranchCreated = [bool]$CreateBackup
                BackupBranchName = if ($CreateBackup) { 'alm4dataverse-setup-backup/main/20260101T000000000Z' } else { '' }
                BackupSourceBranch = if ($CreateBackup) { 'main' } else { '' }
            }
        }
        Mock Invoke-SetupWizard {
            param($Title, $Steps, $PreviewAction, $PreviewActionName, $RequirePreview, $ApplyAction, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            $null = @($Title, $PreviewActionName, $RequirePreview, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            foreach ($step in @($Steps)) { & $step.Action }
            $script:azdoPreviewResult = & $PreviewAction
            return & $ApplyAction
        }
    }

    It 'assesses, previews and applies a fast-forward update without an application repository' {
        $result = Invoke-AzDoSharedRepositoryOnlySetup -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.Changed | Should -BeTrue
        $result.Strategy | Should -Be 'FastForward'
        $result.ProjectName | Should -Be 'ExampleProject'
        $result.SharedRepository | Should -Be 'shared'
        $result.SharedBranch | Should -Be 'main'
        $script:azdoPreviewResult | Should -BeTrue
        $script:azdoUpdateCalls.Count | Should -Be 1
        $script:azdoUpdateCalls[0].UpdateStrategy | Should -Be 'FastForward'
        $script:azdoUpdateCalls[0].CreateBackup | Should -BeFalse
        $script:azdoCompletion.SummaryValues['Azure DevOps project'] | Should -Be 'ExampleProject'
        $script:azdoCompletion.SummaryValues['Shared repository'] | Should -Be 'shared'
        ($script:azdoCompletion.NextStepGuidance -join ' ') | Should -Match 'APPLY-CONFIG'
        ($script:azdoCompletion.NextStepGuidance -join ' ') | Should -Match 'pinned'
        $script:azdoSelectionCalls.Count | Should -Be 1
        $script:azdoSelectionCalls[0].ExistingOnly | Should -BeTrue
    }

    It 'reports leaving a repository unchanged separately from having no update' {
        $script:azdoStrategyIndex = 1
        $result = Invoke-AzDoSharedRepositoryOnlySetup -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.Strategy | Should -Be 'LeaveUnchanged'
        $result.Changed | Should -BeFalse
        $script:azdoUpdateCalls.Count | Should -Be 0
        $script:azdoCompletion.SummaryValues['Shared repository state'] | Should -Be 'Left unchanged by request'
    }

    It 'records the backup choice for a diverged reset and creates it during apply' {
        $script:azdoUpdateKind = 'Diverged'
        $script:azdoStrategyIndex = 1
        $result = Invoke-AzDoSharedRepositoryOnlySetup -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.Strategy | Should -Be 'Reset'
        $script:azdoUpdateCalls[0].UpdateStrategy | Should -Be 'Reset'
        $script:azdoUpdateCalls[0].CreateBackup | Should -BeTrue
        $script:azdoCompletion.SummaryValues['Backup branch'] | Should -Be 'alm4dataverse-setup-backup/main/20260101T000000000Z'
    }

    It 'asks the backup question with default No before preview and defers <Strategy> to apply' -ForEach @(
        @{ Strategy = 'Rebase'; StrategyIndex = 0 }
        @{ Strategy = 'Reset'; StrategyIndex = 1 }
    ) {
        $script:azdoUpdateKind = 'Diverged'
        $script:azdoStrategyIndex = $StrategyIndex
        $script:azdoBackupConfirmed = $false

        $result = Invoke-AzDoSharedRepositoryOnlySetup -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'

        $result.Strategy | Should -Be $Strategy
        $script:azdoBackupPromptCalls.Count | Should -Be 1
        $script:azdoBackupPromptCalls[0].Prompt | Should -Be "Create a backup branch before rewriting shared repository 'shared'?"
        $script:azdoBackupPromptCalls[0].DefaultNo | Should -BeTrue
        $script:azdoUpdateCallsAtBackupPrompt | Should -Be 0
        $script:azdoUpdateCalls.Count | Should -Be 1
        $script:azdoUpdateCalls[0].UpdateStrategy | Should -Be $Strategy
        $script:azdoUpdateCalls[0].CreateBackup | Should -BeFalse
    }
}

Describe 'Azure DevOps shared repository deferred backup' {
    BeforeEach {
        $script:backupCalls = [System.Collections.Generic.List[object]]::new()
        $script:gitCalls = [System.Collections.Generic.List[object]]::new()
        function script:git {
            $script:gitCalls.Add(@($args))
            if ($args -contains '--show-current') { return 'main' }
            $global:LASTEXITCODE = 0
        }
        Mock Test-AzDoGitRepositoryCommit { $true }
        Mock Invoke-WithSpectreStatus { param($Status, $ScriptBlock, [switch]$CaptureOutputInPanel) $null = @($Status, $CaptureOutputInPanel); & $ScriptBlock }
        Mock Invoke-WithErrorHandling { param($OperationName, $StatusMessage, $ScriptBlock, [switch]$CaptureOutputInPanel) $null = @($OperationName, $StatusMessage, $CaptureOutputInPanel); & $ScriptBlock }
        Mock Get-AzDoSharedRepositorySyncState { [pscustomobject]@{ UpstreamRef = 'upstream/main'; LocalHash = 'local-sha'; UpstreamHash = 'upstream-sha'; CanFastForward = $false; IsAhead = $false } }
        Mock New-SetupRepositoryBackupBranch {
            param($RepositoryRoot, $TargetBranch, $AccessToken)
            $script:backupCalls.Add([pscustomobject]@{ RepositoryRoot = $RepositoryRoot; TargetBranch = $TargetBranch; AccessToken = $AccessToken })
            [pscustomobject]@{ TargetBranch = $TargetBranch; BackupBranch = 'alm4dataverse-setup-backup/main/test'; Commit = 'local-sha' }
        }
        Mock Write-Host { }
        Mock Select-FromMenu { 0 }
    }

    AfterEach {
        Remove-Item Function:\script:git -ErrorAction SilentlyContinue
    }

    It 'creates the requested backup branch before resetting shared repository history' {
        $result = Invoke-AzDoSharedRepositorySync `
            -ProjectName 'ExampleProject' `
            -RepositoryId 'repo-1' `
            -RepositoryName 'shared' `
            -RepositoryRemoteUrl 'https://dev.azure.com/ExampleOrg/ExampleProject/_git/shared' `
            -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' `
            -Reference 'v1.2.3' `
            -AccessToken 'fixture-azdo-token' `
            -UpdateStrategy 'Reset' `
            -CreateBackup $true
        $result.Changed | Should -BeTrue
        $result.BackupBranchCreated | Should -BeTrue
        $result.BackupBranchName | Should -Be 'alm4dataverse-setup-backup/main/test'
        $script:backupCalls.Count | Should -Be 1
        $script:backupCalls[0].TargetBranch | Should -Be 'main'
        @($script:gitCalls | Where-Object { $_ -contains 'reset' -and $_ -contains '--hard' }).Count | Should -Be 1
    }
}

Describe 'Shared repository creation guidance' {
    It 'explains how consuming repositories adopt a newly created shared repository' {
        $lines = @(Get-SetupSharedRepositoryCreatedGuidance)
        $lines.Count | Should -Be 3
        ($lines -join ' ') | Should -Match 'choose Configure an existing repository'
        ($lines -join ' ') | Should -Match 'Set up a new application repository'
        ($lines -join ' ') | Should -Match 'select this shared repository'
        ($lines -join ' ') | Should -Match 'Preview and Apply'
        ($lines -join ' ') | Should -Match 'saves the choice in alm-config.psd1'
        ($lines -join ' ') | Should -Match 'APPLY-CONFIG'
        ($lines -join ' ') | Should -Match 'pinned'
        ($lines -join ' ') | Should -Match 'move the ref forwards'
    }
}

Describe 'GitHub shared-repository-only creation guided setup' {
    BeforeEach {
        $script:githubCreateCalls = [System.Collections.Generic.List[object]]::new()
        $script:githubCreateSyncCalls = [System.Collections.Generic.List[object]]::new()
        $script:githubCreatePolicyCalls = [System.Collections.Generic.List[object]]::new()
        $script:githubCreateCompletion = $null
        $script:githubCreatePreviewResult = $false
        $script:githubCreationModeIndex = 0
        $script:githubDefaultBranch = 'main'

        Mock Initialize-GitHubSetupAuthentication { [pscustomobject]@{ TenantId = ''; GitHubUser = 'fixture'; GitHubUserId = 1 } }
        Mock Publish-SetupWebIdentity { }
        Mock Resolve-SharedRepositoryUpstreamTarget {
            param(
                $DetectedRepository, $PreferredRepository, $FallbackRepository, $PreferredRef,
                $FallbackCurrentTag, $StateFileUpstreamRepository, $StateFileTag, $FindHistoryTag,
                $ExistingToken, [switch]$AllowLoginToken, [switch]$IncludeAllReleases,
                $SelectionTitle, $PromptGuidanceDocRelativePath, $PromptGuidanceRef
            )
            $null = @($DetectedRepository, $PreferredRepository, $FallbackRepository, $PreferredRef, $FallbackCurrentTag, $StateFileUpstreamRepository, $StateFileTag, $FindHistoryTag, $ExistingToken, $AllowLoginToken, $IncludeAllReleases, $SelectionTitle, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
            [pscustomobject]@{
                UpstreamRepository   = 'ALM4Dataverse/ALM4Dataverse'
                UpstreamGitSource    = 'https://github.com/ALM4Dataverse/ALM4Dataverse.git'
                TargetReference      = 'v1.2.3'
                CurrentRelease       = ''
                CurrentReleaseSource = 'None'
                Releases             = @()
                AvailableReleases    = @()
                UpstreamAccessToken  = ''
            }
        }
        Mock Set-Alm4DataverseDocumentationSource { }
        Mock Show-KeyValueSummaryTable { param($Heading, $Values) $null = @($Heading, $Values) }
        Mock Get-Alm4DataverseDocUrl { param($RelativePath) "https://example.invalid/$RelativePath" }
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue)
            if ($Prompt -like 'Shared workflow repository owner*') { 'example-org' }
            elseif ($Prompt -like 'Shared workflow repository name*') { 'shared' }
            else { $DefaultValue }
        }
        Mock Select-FromMenu { $script:githubCreationModeIndex }
        Mock New-GitHubSharedWorkflowRepository {
            param($UpstreamFullName, $RepositoryFullName, $CreationMode, $CurrentUser, [switch]$FailIfExists)
            $null = $CurrentUser
            $script:githubCreateCalls.Add([pscustomobject]@{ UpstreamFullName = $UpstreamFullName; RepositoryFullName = $RepositoryFullName; CreationMode = $CreationMode; FailIfExists = [bool]$FailIfExists })
            [pscustomobject]@{ RepositoryFullName = $RepositoryFullName; CreationMode = $CreationMode; Created = $true; AlreadyExisted = $false }
        }
        Mock Get-GitHubRepo {
            param($Owner, $Repo)
            [pscustomobject]@{ nameWithOwner = "$Owner/$Repo"; defaultBranchRef = [pscustomobject]@{ name = $script:githubDefaultBranch } }
        }
        Mock Invoke-GitHubSharedWorkflowRepositorySync {
            param($RepositoryFullName, $DefaultBranch, $WorkRoot, $UpstreamFullName, $UpstreamGitSource, $Reference, $UpdateStrategy, $AlignNewRepository, $CheckOnly, $CreateBackup, $UpstreamAccessToken)
            $null = @($WorkRoot, $CheckOnly, $CreateBackup, $UpstreamAccessToken)
            $script:githubCreateSyncCalls.Add([pscustomobject]@{ RepositoryFullName = $RepositoryFullName; DefaultBranch = $DefaultBranch; UpstreamFullName = $UpstreamFullName; UpstreamGitSource = $UpstreamGitSource; Reference = $Reference; UpdateStrategy = $UpdateStrategy; AlignNewRepository = [bool]$AlignNewRepository })
            [pscustomobject]@{ UpdateKind = 'Seed'; UpdateStatus = "Seeded from '$Reference'."; PendingUpdate = $false; Changed = $true; CanFastForward = $false; IsAhead = $false }
        }
        Mock Initialize-GitHubSharedWorkflowAccessPolicy {
            param($Owner, $Repo)
            $script:githubCreatePolicyCalls.Add([pscustomobject]@{ Owner = $Owner; Repo = $Repo })
            [pscustomobject]@{ Verified = $true; Changed = $true; AccessLevel = 'organization' }
        }
        Mock Show-SetupCompletionScreen {
            param($Heading, $AccessLabel, $AccessUrl, $SummaryValues, $NextStepGuidance, $NextStepLinks)
            $script:githubCreateCompletion = @{
                Heading          = $Heading
                AccessLabel      = $AccessLabel
                AccessUrl        = $AccessUrl
                SummaryValues    = $SummaryValues
                NextStepGuidance = @($NextStepGuidance)
                NextStepLinks    = @($NextStepLinks)
            }
        }
        Mock Show-SetupWebStopScreen { }
        Mock Invoke-SetupWizard {
            param($Title, $Steps, $PreviewAction, $PreviewActionName, $RequirePreview, $ApplyAction, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            $null = @($Title, $PreviewActionName, $RequirePreview, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            foreach ($step in @($Steps)) { & $step.Action }
            $script:githubCreatePreviewResult = & $PreviewAction
            return & $ApplyAction
        }
    }

    It 'previews then creates and aligns a public fork with completion guidance' {
        $script:githubCreationModeIndex = 0
        $result = Invoke-GitHubSharedRepositoryCreateOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3' -PreferredRepositoryFullName 'example-org/shared'
        $result.Created | Should -BeTrue
        $result.CreationMode | Should -Be 'Fork'
        $result.Repository | Should -Be 'example-org/shared'
        $script:githubCreatePreviewResult | Should -BeTrue
        $script:githubCreateCalls.Count | Should -Be 1
        $script:githubCreateCalls[0].CreationMode | Should -Be 'Fork'
        $script:githubCreateCalls[0].FailIfExists | Should -BeTrue
        $script:githubCreateSyncCalls.Count | Should -Be 1
        $script:githubCreateSyncCalls[0].UpdateStrategy | Should -Be 'Reset'
        $script:githubCreateSyncCalls[0].AlignNewRepository | Should -BeTrue
        $script:githubCreateSyncCalls[0].DefaultBranch | Should -Be 'main'
        $script:githubCreatePolicyCalls.Count | Should -Be 1
        $script:githubCreateCompletion.Heading | Should -Be 'Shared repository created successfully!'
        $script:githubCreateCompletion.AccessUrl | Should -Be 'https://github.com/example-org/shared'
        $script:githubCreateCompletion.SummaryValues['Repository type'] | Should -Be 'Public fork'
        $script:githubCreateCompletion.SummaryValues['Shared branch'] | Should -Be 'main'
        $script:githubCreateCompletion.SummaryValues['Actions access policy'] | Should -Be "Updated to 'organization'"
        ($script:githubCreateCompletion.NextStepGuidance -join ' ') | Should -Match 'choose Configure an existing repository'
        ($script:githubCreateCompletion.NextStepGuidance -join ' ') | Should -Match 'preview and apply'
        ($script:githubCreateCompletion.NextStepGuidance -join ' ') | Should -Match 'APPLY-CONFIG'
    }

    It 'creates and seeds a private repository' {
        $script:githubCreationModeIndex = 1
        $script:githubDefaultBranch = 'trunk'
        $result = Invoke-GitHubSharedRepositoryCreateOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3' -PreferredRepositoryFullName 'example-org/private-shared' -WebMode
        $result.CreationMode | Should -Be 'Private'
        $script:githubCreateCalls[0].CreationMode | Should -Be 'Private'
        $script:githubCreateSyncCalls[0].UpdateStrategy | Should -Be 'Seed'
        $script:githubCreateSyncCalls[0].AlignNewRepository | Should -BeFalse
        $script:githubCreateSyncCalls[0].DefaultBranch | Should -Be 'trunk'
        $script:githubCreateCompletion.SummaryValues['Repository type'] | Should -Be 'Private repository'
        $script:githubCreateCompletion.SummaryValues['Shared branch'] | Should -Be 'trunk'
    }

    It 'waits for a newly created repository to become visible before syncing' {
        $script:githubRepoLookupAttempts = 0
        Mock Get-GitHubRepo {
            param($Owner, $Repo)
            $script:githubRepoLookupAttempts++
            if ($script:githubRepoLookupAttempts -lt 3) { throw "repository '$Owner/$Repo' is not visible yet" }
            [pscustomobject]@{ nameWithOwner = "$Owner/$Repo"; defaultBranchRef = [pscustomobject]@{ name = 'main' } }
        }
        Mock Start-Sleep { }

        $result = Invoke-GitHubSharedRepositoryCreateOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3' -PreferredRepositoryFullName 'example-org/shared'

        $result.Created | Should -BeTrue
        $script:githubRepoLookupAttempts | Should -Be 3
        Should -Invoke Start-Sleep -Times 2 -Exactly
        $script:githubCreateSyncCalls.Count | Should -Be 1
    }

    It 'returns after an exited wizard without showing completion' {
        Mock Invoke-SetupWizard { throw 'Setup exited without applying changes.' }
        $result = Invoke-GitHubSharedRepositoryCreateOnlySetup -UpstreamFullName 'ALM4Dataverse/ALM4Dataverse' -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3' -WebMode
        $result | Should -BeNullOrEmpty
        $script:githubCreateCompletion | Should -BeNullOrEmpty
        Should -Invoke Show-SetupWebStopScreen -Times 1 -Exactly
    }
}

Describe 'Azure DevOps shared-repository-only creation guided setup' {
    BeforeEach {
        $script:azdoCreateProjectCalls = [System.Collections.Generic.List[object]]::new()
        $script:azdoCreateRepositoryCalls = [System.Collections.Generic.List[object]]::new()
        $script:azdoCreateSyncCalls = [System.Collections.Generic.List[object]]::new()
        $script:azdoCreateCompletion = $null
        $script:azdoCreatePreviewResult = $false
        $script:azdoCreateProjects = @([pscustomobject]@{ Name = 'ExampleProject'; Id = 'project-1' })
        $script:azdoCreateRepositories = @()
        $script:azdoCreateMenuIndex = 0
        $script:azdoCreateRepositoryName = 'shared'

        Mock Initialize-AzDoAuthentication { [pscustomobject]@{ AuthResult = [pscustomobject]@{ TenantId = 'tenant-1' }; AccessToken = [pscustomobject]@{ Token = 'fixture-azdo-token' }; SecureToken = 'secure' } }
        Mock Initialize-AzDoOrganization { [pscustomobject]@{ Name = 'ExampleOrg'; Uri = 'https://dev.azure.com/ExampleOrg' } }
        Mock Resolve-SharedRepositoryUpstreamTarget {
            param(
                $DetectedRepository, $PreferredRepository, $FallbackRepository, $PreferredRef,
                $FallbackCurrentTag, $StateFileUpstreamRepository, $StateFileTag, $FindHistoryTag,
                $ExistingToken, [switch]$AllowLoginToken, [switch]$IncludeAllReleases,
                $SelectionTitle, $PromptGuidanceDocRelativePath, $PromptGuidanceRef
            )
            $null = @($DetectedRepository, $PreferredRepository, $FallbackRepository, $PreferredRef, $FallbackCurrentTag, $StateFileUpstreamRepository, $StateFileTag, $FindHistoryTag, $ExistingToken, $AllowLoginToken, $IncludeAllReleases, $SelectionTitle, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
            [pscustomobject]@{
                UpstreamRepository   = 'ALM4Dataverse/ALM4Dataverse'
                UpstreamGitSource    = 'https://github.com/ALM4Dataverse/ALM4Dataverse.git'
                TargetReference      = 'v1.2.3'
                CurrentRelease       = ''
                CurrentReleaseSource = 'None'
                Releases             = @()
                AvailableReleases    = @()
                UpstreamAccessToken  = ''
            }
        }
        Mock Get-VSTeamProject { $script:azdoCreateProjects }
        Mock Get-VSTeamGitRepository { $script:azdoCreateRepositories }
        Mock New-AzDoProject {
            param($Organization, $ProjectName, $Visibility)
            $script:azdoCreateProjectCalls.Add([pscustomobject]@{ Organization = $Organization; ProjectName = $ProjectName; Visibility = $Visibility })
            [pscustomobject]@{ name = $ProjectName; id = 'new-project-id' }
        }
        Mock Add-VSTeamGitRepository {
            param($ProjectName, $Name)
            $script:azdoCreateRepositoryCalls.Add([pscustomobject]@{ ProjectName = $ProjectName; Name = $Name })
            [pscustomobject]@{ Id = 'repo-created'; Name = $Name; remoteUrl = "https://dev.azure.com/ExampleOrg/$ProjectName/_git/$Name"; defaultBranch = '' }
        }
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue)
            if ($Prompt -like '*name for the new shared repository*') { $script:azdoCreateRepositoryName }
            elseif ($Prompt -like '*new Azure DevOps project*') { 'CreatedProject' }
            else { $DefaultValue }
        }
        Mock Select-FromMenu { $script:azdoCreateMenuIndex }
        Mock Set-Alm4DataverseDocumentationSource { }
        Mock Show-KeyValueSummaryTable { param($Heading, $Values) $null = @($Heading, $Values) }
        Mock Get-Alm4DataverseDocUrl { param($RelativePath) "https://example.invalid/$RelativePath" }
        Mock Invoke-AzDoSharedRepositorySync {
            param($ProjectName, $RepositoryId, $RepositoryName, $RepositoryRemoteUrl, $UpstreamGitSource, $Reference, $AccessToken, $UpdateStrategy, $PromptForStrategy, $CreateBackup, $UpstreamAccessToken)
            $null = @($AccessToken, $PromptForStrategy, $CreateBackup, $UpstreamAccessToken)
            $script:azdoCreateSyncCalls.Add([pscustomobject]@{ ProjectName = $ProjectName; RepositoryId = $RepositoryId; RepositoryName = $RepositoryName; RepositoryRemoteUrl = $RepositoryRemoteUrl; UpstreamGitSource = $UpstreamGitSource; Reference = $Reference; UpdateStrategy = $UpdateStrategy })
            [pscustomobject]@{ UpdateKind = 'Seed'; UpdateStatus = "Seeded from '$Reference'."; PendingUpdate = $false; Changed = $true; CanFastForward = $false; IsAhead = $false }
        }
        Mock Show-SetupCompletionScreen {
            param($Heading, $AccessLabel, $AccessUrl, $SummaryValues, $NextStepGuidance, $NextStepLinks)
            $script:azdoCreateCompletion = @{
                Heading          = $Heading
                AccessLabel      = $AccessLabel
                AccessUrl        = $AccessUrl
                SummaryValues    = $SummaryValues
                NextStepGuidance = @($NextStepGuidance)
                NextStepLinks    = @($NextStepLinks)
            }
        }
        Mock Show-SetupWebStopScreen { }
        Mock Invoke-SetupWizard {
            param($Title, $Steps, $PreviewAction, $PreviewActionName, $RequirePreview, $ApplyAction, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            $null = @($Title, $PreviewActionName, $RequirePreview, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            foreach ($step in @($Steps)) { & $step.Action }
            $script:azdoCreatePreviewResult = & $PreviewAction
            return & $ApplyAction
        }
    }

    It 'previews then creates and seeds a shared repository in an existing project' {
        $result = Invoke-AzDoSharedRepositoryCreateOnlySetup -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3' -ProjectName 'ExampleProject'
        $result.Created | Should -BeTrue
        $result.ProjectName | Should -Be 'ExampleProject'
        $result.SharedRepository | Should -Be 'shared'
        $result.SharedBranch | Should -Be 'main'
        $script:azdoCreatePreviewResult | Should -BeTrue
        $script:azdoCreateRepositoryCalls.Count | Should -Be 1
        $script:azdoCreateRepositoryCalls[0].ProjectName | Should -Be 'ExampleProject'
        $script:azdoCreateRepositoryCalls[0].Name | Should -Be 'shared'
        $script:azdoCreateSyncCalls.Count | Should -Be 1
        $script:azdoCreateSyncCalls[0].RepositoryId | Should -Be 'repo-created'
        $script:azdoCreateSyncCalls[0].UpdateStrategy | Should -Be 'Seed'
        $script:azdoCreateCompletion.Heading | Should -Be 'Shared repository created successfully!'
        $script:azdoCreateCompletion.AccessUrl | Should -Be 'https://dev.azure.com/ExampleOrg/ExampleProject/_git/shared'
        $script:azdoCreateCompletion.SummaryValues['Azure DevOps project'] | Should -Be 'ExampleProject'
        $script:azdoCreateCompletion.SummaryValues['Shared repository'] | Should -Be 'shared'
        ($script:azdoCreateCompletion.NextStepGuidance -join ' ') | Should -Match 'select this shared repository'
        ($script:azdoCreateCompletion.NextStepGuidance -join ' ') | Should -Match 'pinned'
    }

    It 'creates a new project during selection when requested' {
        $script:azdoCreateMenuIndex = 1
        $result = Invoke-AzDoSharedRepositoryCreateOnlySetup -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'
        $result.ProjectName | Should -Be 'CreatedProject'
        $script:azdoCreateProjectCalls.Count | Should -Be 1
        $script:azdoCreateProjectCalls[0].ProjectName | Should -Be 'CreatedProject'
        $script:azdoCreateRepositoryCalls[0].ProjectName | Should -Be 'CreatedProject'
        $script:azdoCreateCompletion.SummaryValues['Azure DevOps project'] | Should -Be 'CreatedProject'
    }

    It 'clears the created-project marker when the user reselects an existing project' {
        Mock Invoke-SetupWizard {
            param($Title, $Steps, $PreviewAction, $PreviewActionName, $RequirePreview, $ApplyAction, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            $null = @($Title, $PreviewAction, $PreviewActionName, $RequirePreview, $ApplyActionName, $HelpDocRelativePath, $HelpRef, $RequireSequentialSteps)
            $configureStep = @($Steps | Where-Object { $_.Name -eq 'Configure new shared repository' })[0]
            $script:azdoCreateMenuIndex = 1
            & $configureStep.Action
            $script:azdoCreateProjects = @(
                [pscustomobject]@{ Name = 'ExampleProject'; Id = 'project-1' }
                [pscustomobject]@{ Name = 'CreatedProject'; Id = 'new-project-id' }
            )
            $script:azdoCreateMenuIndex = 1
            & $configureStep.Action
            return & $ApplyAction
        }

        $result = Invoke-AzDoSharedRepositoryCreateOnlySetup -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3'

        $result.ProjectName | Should -Be 'CreatedProject'
        $script:AzDoSharedRepositoryCreateSetup.State.ProjectCreatedDuringSetup | Should -BeFalse
        $script:azdoCreateProjectCalls.Count | Should -Be 1
        $script:azdoCreateRepositoryCalls.Count | Should -Be 1
    }

    It 'rejects a repository name that already exists in the project' {
        $script:azdoCreateRepositories = @([pscustomobject]@{ Name = 'shared' })
        { Invoke-AzDoSharedRepositoryCreateOnlySetup -UpstreamGitSource 'https://github.com/ALM4Dataverse/ALM4Dataverse.git' -Reference 'v1.2.3' -ProjectName 'ExampleProject' } | Should -Throw '*already exists*'
        $script:azdoCreateRepositoryCalls.Count | Should -Be 0
    }
}
