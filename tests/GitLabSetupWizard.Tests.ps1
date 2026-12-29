BeforeAll {
    # setup-gitlab.ps1 runs in strict mode, so these helpers must too.
    Set-StrictMode -Version Latest
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
    . (Join-Path $script:repoRoot 'setup/setup-gitlab.ps1')
}

Describe 'GitLab guided setup wizard' {
    BeforeEach {
        # Setup reads the shared versions from the selected shared project.
        Mock Get-GitLabProjectFile { Get-Content -LiteralPath (Join-Path $script:repoRoot 'alm-config-defaults.psd1') -Raw }
    }

    It 'walks branches, solutions, deployment strategy, runners, advanced editors, preview and apply' {
        $repo = Join-Path $TestDrive ("gitlab-wizard-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $repo -Force
        $configText = @"
@{
    provider = 'GitLab'
    repository = 'acme/shared'
    ref = 'main'
    branches = @{}
    solutions = @(
        @{ name = 'Core'; deployUnmanaged = `$false }
    )
}
"@
        [System.IO.File]::WriteAllText((Join-Path $repo 'alm-config.psd1'), $configText)
        & git -C $repo init --quiet
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo config user.name 'Fixture'
        & git -C $repo add alm-config.psd1
        & git -C $repo commit --quiet -m 'Base'
        $copyRoot = Join-Path $script:repoRoot 'copy-to-your-repo'

        $script:mainMenuQueue = [System.Collections.Generic.Queue[hashtable]]::new()
        foreach ($selection in @(
                @{ Kind = 'AddBranch' }
                @{ Kind = 'AddSolution' }
                @{ Kind = 'Option'; Name = 'Promotion' }
                @{ Kind = 'Option'; Name = 'ProtectedEnvironments' }
                @{ Kind = 'Option'; Name = 'DataverseRequirement' }
                @{ Kind = 'Option'; Name = 'Runners' }
                @{ Kind = 'Advanced' }
                @{ Kind = 'Preview' }
                @{ Kind = 'Apply' }
            )) { $script:mainMenuQueue.Enqueue($selection) }
        Mock Read-GitLabSetupMainMenu { $script:mainMenuQueue.Dequeue() }

        Mock Read-GitLabBranchForm {
            [pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main'; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' }
                DeploymentEnvironments = @(
                    [pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $true }
                    [pscustomobject]@{ ShortName = 'PROD'; ScheduledAnalysisEnabled = $false }
                )
                BuildValidationEnabled = $true
                BuildValidationEnvironmentName = 'Build-main'
                BuildValidationEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Build-main'; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' }
                BuildValidationBaselineRelease = '@TEST'
            }
        }
        Mock Read-GitLabSolutionForm { [ordered]@{ name = 'New'; deployUnmanaged = $false } }
        Mock Select-GitLabPromotionMode { 'environment-approval' }
        Mock Read-YesNo { $false }
        Mock Invoke-SetupDataverseRequirementEditor {
            [pscustomobject]@{ Changed = $true; Configuration = [pscustomobject]@{ RequiresDataverse = $false } }
        }
        Mock Invoke-SetupRunnerConfigurationEditor {
            Get-SetupRunnerConfiguration -Configuration @{ runner = @{ GitLab = @{ default = @{ tags = @('windows') } } } }
        }

        $script:advancedMenus = [System.Collections.Generic.Queue[int]]::new()
        foreach ($value in 0..14) { $script:advancedMenus.Enqueue($value) }
        $script:dependencyMenus = [System.Collections.Generic.Queue[int]]::new()
        $script:dependencyMenus.Enqueue(0)
        $script:scopeMenus = [System.Collections.Generic.Queue[int]]::new()
        $script:scopeMenus.Enqueue(1)
        Mock Select-FromMenu {
            param($Title)
            switch ($Title) {
                'Advanced settings' { return $script:advancedMenus.Dequeue() }
                'Runtime dependency' { return $script:dependencyMenus.Dequeue() }
                'Build and export tuning scope' { return $script:scopeMenus.Dequeue() }
                default { throw "Unexpected menu selection for '$Title'." }
            }
        }
        Mock Invoke-SetupRuntimeDependencyEditor { $Configuration }
        Mock Invoke-SetupBuildExportTuningEditor { $Settings }
        Mock Invoke-SetupModuleEditor { }
        Mock Invoke-SetupStaticAnalysisEditor { [pscustomobject]@{ Configuration = [ordered]@{ enabled = $true } } }
        Mock Invoke-SetupWarningSuppressionEditor { [pscustomobject]@{ Changed = $true; Suppressions = @(); Errors = @() } }
        Mock Invoke-SetupPlaywrightTestEditor {
            [pscustomobject]@{
                Changed = $true
                Configuration = Get-SetupPlaywrightTestConfiguration -Config @{ playwright = @{ enabled = $true; devWorkflow = $true } }
            }
        }
        Mock Invoke-SetupDeploymentAssuranceEditor {
            [pscustomobject]@{
                Changed = $true
                Configuration = Get-SetupDeploymentAssuranceConfiguration -Config @{}
            }
        }
        Mock Invoke-SetupEnvironmentValueSourceEditor { [ordered]@{} }
        Mock Invoke-SetupConfigurationSettingsEditor { $InitialSettings }
        Mock Invoke-SetupDeploymentOrderEditor {
            [pscustomobject]@{ AssetsAndHooksChanged = $true; AssetsAndHooks = $WizardState.AssetsAndHooks }
        }
        Mock Invoke-SetupDataConfigurationEditor {
            [pscustomobject]@{ EntriesChanged = $true; Entries = @(); JobSettingsChanged = $true; JobSettings = $JobSettings }
        }
        Mock Invoke-SetupDeploymentAssetAndHookEditor {
            [pscustomobject]@{ Changed = $true; Configuration = $Configuration }
        }
        Mock Invoke-SetupClassicPowerPagesSiteEditor {
            [pscustomobject]@{ Changed = $true; Site = @($Site) }
        }
        Mock Get-GitLabSetupArtifactsPreview {
            @(
                [pscustomobject]@{ Path = '.gitlab-ci.yml'; Status = 'Added' }
                [pscustomobject]@{ Path = 'alm-config.psd1'; Status = 'Modified' }
            )
        }
        $script:generationCalls = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-GitLabSetupArtifactGeneration {
            $script:generationCalls.Add([pscustomobject]@{
                    SharedRepository = $SharedRepository
                    SharedRef = $SharedRef
                    PromotionMode = $PromotionMode
                    UseProtectedEnvironments = [bool]$UseProtectedEnvironments
                    RequiresDataverse = [bool]$RequiresDataverse
                    DefaultBranch = $DefaultBranch
                    BranchCount = @($BranchDefinitions).Count
                    SolutionCount = @($Solutions).Count
                    Modules = $Modules
                    BuildExportTuning = $BuildExportTuning
                    RuntimeDependencies = $RuntimeDependencies
                })
        }
        Mock Get-SetupSingleBranchPublishPlan {
            [pscustomobject]@{ Mode = 'Direct'; BranchName = 'main'; TargetBranch = 'main'; CommitMessage = 'Configure'; PullRequestTitle = ''; PullRequestDescription = '' }
        }
        Mock Show-SetupChangeReview { }
        Mock Confirm-SetupApplyPlan { [pscustomobject]@{ Confirmed = $true; ActionCount = 2 } }
        Mock Publish-GitLabRepoChange {
            [pscustomobject]@{ Published = $true; Mode = $Mode; Branch = 'main'; Commit = 'abc'; PullRequestUrl = ''; Message = 'Published setup changes.' }
        }
        Mock Write-Host { }

        Invoke-GitLabGuidedSetup -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot $copyRoot -DefaultBranch 'main' -TenantId 'tenant-id'

        $script:generationCalls.Count | Should -Be 1
        $generation = $script:generationCalls[0]
        $generation.SharedRepository | Should -Be 'acme/shared'
        $generation.PromotionMode | Should -Be 'environment-approval'
        $generation.UseProtectedEnvironments | Should -BeFalse
        $generation.RequiresDataverse | Should -BeFalse
        $generation.DefaultBranch | Should -Be 'main'
        $generation.BranchCount | Should -Be 1
        $generation.SolutionCount | Should -Be 2
        Should -Invoke Read-GitLabBranchForm -Times 1 -Exactly -ParameterFilter { $IsNew }
        Should -Invoke Invoke-SetupModuleEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupStaticAnalysisEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupWarningSuppressionEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupPlaywrightTestEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDeploymentAssuranceEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupEnvironmentValueSourceEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupConfigurationSettingsEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDeploymentOrderEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDataConfigurationEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDeploymentAssetAndHookEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupClassicPowerPagesSiteEditor -Times 1 -Exactly
        Should -Invoke Confirm-SetupApplyPlan -Times 1 -Exactly
        Should -Invoke Publish-GitLabRepoChange -Times 1 -Exactly -ParameterFilter { $Mode -eq 'Direct' -and $BranchName -eq 'main' }
    }

    It 'exits when the wizard is cancelled and stops before preview with no branches' {
        $repo = Join-Path $TestDrive ("gitlab-wizard-cancel-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $repo -Force
        Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') -Value "@{ provider = 'GitLab'; repository = 'acme/shared'; ref = 'main'; branches = @{}; solutions = @() }"
        $copyRoot = Join-Path $script:repoRoot 'copy-to-your-repo'

        Mock Read-GitLabSetupMainMenu { @{ Kind = 'Exit' } }
        Mock Write-Host { }
        Invoke-GitLabGuidedSetup -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot $copyRoot -DefaultBranch 'main'
        Should -Invoke Read-GitLabSetupMainMenu -Times 1 -Exactly

        $script:cancelQueue = [System.Collections.Generic.Queue[hashtable]]::new()
        $script:cancelQueue.Enqueue(@{ Kind = 'Preview' })
        $script:cancelQueue.Enqueue(@{ Kind = 'Exit' })
        Mock Read-GitLabSetupMainMenu { $script:cancelQueue.Dequeue() }
        Mock Get-GitLabSetupArtifactsPreview { throw 'Preview should not run without branches.' }
        Invoke-GitLabGuidedSetup -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot $copyRoot -DefaultBranch 'main'
        Should -Invoke Read-GitLabSetupMainMenu -Times 3 -Exactly
        Should -Invoke Get-GitLabSetupArtifactsPreview -Times 0 -Exactly
    }

    It 'renders the GitLab overview with table and form sections and handles row actions' {
        $state = [pscustomobject]@{
            BranchStates = @(
                [pscustomobject]@{
                    BranchName = 'main'
                    DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false })
                    BuildValidationEnabled = $false
                }
            )
            SolutionResult = [pscustomobject]@{ Solutions = @([ordered]@{ name = 'Core'; deployUnmanaged = $false }, [ordered]@{ name = 'Sales'; deployUnmanaged = $true }) }
            PromotionMode = 'manual'
            UseProtectedEnvironments = $true
            SharedRepository = 'acme/shared'
            SharedRef = 'main'
            DataverseRequirement = [pscustomobject]@{ RequiresDataverse = $true }
            RunnerConfiguration = @{}
        }
        $script:capturedMenu = $null
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            $script:capturedMenu = [pscustomobject]@{ Title = $Title; Items = @($Items); MenuSections = @($MenuSections) }
            return [pscustomobject]@{ Kind = 'RowAction'; Index = 2; Action = 'MoveDown' }
        }
        $selection = Read-GitLabSetupMainMenu -ProjectPath 'acme/app' -State $state -HelpRef 'main'
        $selection.Kind | Should -Be 'SolutionRowAction'
        $selection.Index | Should -Be 1
        $selection.Action | Should -Be 'MoveDown'
        $script:capturedMenu.Title | Should -Be 'GitLab setup for acme/app'
        $tableSections = @($script:capturedMenu.MenuSections | Where-Object { $_.PSObject.Properties['Layout'] -and $_.Layout -eq 'Table' })
        $tableSections.Count | Should -Be 2
        $tableSections[0].Columns | Should -Be @('Branch', 'Development', 'Deployment environments', 'BUILD validation')
        $tableSections[1].Columns | Should -Be @('Order', 'Solution', 'Deploy unmanaged')
        $tableSections[1].Rows[0].Actions.Name | Should -Contain 'MoveDown'
        $formSection = @($script:capturedMenu.MenuSections | Where-Object { $_.PSObject.Properties['Layout'] -and $_.Layout -eq 'Form' })[0]
        $formSection.Columns | Should -Be @('Setting', 'Value')
        $formSection.Rows[0].Cells[0] | Should -Be 'Shared repository'
        @($script:capturedMenu.MenuSections | Where-Object { $_.PSObject.Properties['IsAction'] -and $_.IsAction }).Count | Should -Be 1
    }

    It 'builds branch-scoped GitLab federated subjects' {
        Get-AlmGitLabFederatedSubject -ProjectPath '/acme/app/' -BranchName 'main' | Should -Be 'project_path:acme/app:ref_type:branch:ref:main'
        Get-AlmGitLabFederatedSubject -ProjectPath 'acme/app' -BranchName 'feature/x' | Should -Be 'project_path:acme/app:ref_type:branch:ref:feature/x'
        { Get-AlmGitLabFederatedSubject -ProjectPath '' -BranchName 'main' } | Should -Throw '*project path is required*'
        { Get-AlmGitLabFederatedSubject -ProjectPath 'acme/app' -BranchName '' } | Should -Throw '*branch name is required*'
    }

    It 'opens the overview for a project with <Count> solutions and returns the selected action' -ForEach @(
        @{ Count = 0; SolutionResult = $null }
        @{ Count = 1; SolutionResult = [pscustomobject]@{ Solutions = @(@{ name = 'Core'; deployUnmanaged = $false }) } }
    ) {
        $state = Get-GitLabSetupState -RepoRoot (Join-Path $TestDrive 'project-without-config')
        $state.SolutionResult = $SolutionResult
        $script:capturedMenu = $null
        Mock Select-FromMenu {
            param($Items, $MenuSections)
            $script:capturedMenu = [pscustomobject]@{ Items = @($Items); MenuSections = @($MenuSections) }
            return [array]::IndexOf(@($Items), 'Add solution')
        }
        $selection = Read-GitLabSetupMainMenu -ProjectPath 'acme/app' -State $state -HelpRef 'main'
        $selection.Kind | Should -Be 'AddSolution'
        $selection.Index | Should -Be 0
        $selection.Name | Should -Be ''
        $solutionRows = @($script:capturedMenu.MenuSections | Where-Object { $_.Title -eq 'Solutions in deployment order' } | ForEach-Object { $_.Rows })
        $solutionRows.Count | Should -Be $Count
        if ($Count -eq 1) { $solutionRows[0].Cells[1] | Should -Be 'Core' }
    }

    It 'edits deployment environments and solutions with table row actions' {
        $script:environmentMenus = [System.Collections.Generic.Queue[object]]::new()
        $script:environmentMenus.Enqueue([pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'MoveDown' })
        $script:environmentMenus.Enqueue(3)
        Mock Select-FromMenu {
            param($Title)
            if ($Title -eq 'Deployment environments') { return $script:environmentMenus.Dequeue() }
            throw "Unexpected menu '$Title'."
        }
        $environments = @(
            [pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false }
            [pscustomobject]@{ ShortName = 'PROD'; ScheduledAnalysisEnabled = $true }
        )
        $updated = @(Invoke-GitLabDeploymentEnvironmentEditor -Environments $environments -HelpRef 'main')
        $updated.Count | Should -Be 2
        $updated[0].ShortName | Should -Be 'PROD'
        $updated[1].ShortName | Should -Be 'TEST'

        $script:solutionMenus = [System.Collections.Generic.Queue[object]]::new()
        $script:solutionMenus.Enqueue([pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'MoveDown' })
        $script:solutionMenus.Enqueue(3)
        Mock Select-FromMenu {
            param($Title)
            if ($Title -eq 'Solutions') { return $script:solutionMenus.Dequeue() }
            throw "Unexpected menu '$Title'."
        }
        $solutions = @(
            [ordered]@{ name = 'Core'; deployUnmanaged = $false }
            [ordered]@{ name = 'Sales'; deployUnmanaged = $true }
        )
        $updatedSolutions = @(Invoke-GitLabSolutionEditor -Solutions $solutions -HelpRef 'main')
        $updatedSolutions[0]['name'] | Should -Be 'Sales'
        $updatedSolutions[1]['name'] | Should -Be 'Core'
    }

    It 'edits branch and deployment strategy forms' {
        $script:branchMenus = [System.Collections.Generic.Queue[int]]::new()
        $script:branchMenus.Enqueue(0)
        $script:branchMenus.Enqueue(6)
        Mock Select-FromMenu {
            param($Title)
            if ($Title -like "Branch '*'") { return $script:branchMenus.Dequeue() }
            throw "Unexpected menu '$Title'."
        }
        Mock Read-TextWithDefault { 'develop' }
        $branchState = [pscustomobject]@{
            BranchName = 'main'
            DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false })
            BuildValidationEnabled = $false
            BuildValidationBaselineRelease = ''
        }
        $updatedBranch = Read-GitLabBranchForm -BranchState $branchState -DefaultBranch 'main' -HelpRef 'main'
        $updatedBranch.BranchName | Should -Be 'develop'
        $updatedBranch.DevEnvironmentConfiguration.ShortName | Should -Be 'Dev-develop'
        $updatedBranch.DeploymentEnvironments[0].ShortName | Should -Be 'TEST'

        $script:strategyMenus = [System.Collections.Generic.Queue[int]]::new()
        $script:strategyMenus.Enqueue(0)
        $script:strategyMenus.Enqueue(2)
        Mock Select-FromMenu {
            param($Title)
            if ($Title -eq 'Configure GitLab deployment strategy') { return $script:strategyMenus.Dequeue() }
            throw "Unexpected menu '$Title'."
        }
        Mock Select-GitLabPromotionMode { 'environment-approval' }
        $strategy = Invoke-GitLabDeploymentStrategyEditor -PromotionMode 'manual' -UseProtectedEnvironments $true -HelpRef 'main'
        $strategy.PromotionMode | Should -Be 'environment-approval'
        $strategy.UseProtectedEnvironments | Should -BeTrue
    }

    It 'edits branch fields and configures credentials from the branch form' {
        $script:branchMenus = [System.Collections.Generic.Queue[int]]::new()
        foreach ($value in @(0, 3, 5, 6)) { $script:branchMenus.Enqueue($value) }
        Mock Select-FromMenu {
            param($Title)
            if ($Title -like "Branch '*'") { return $script:branchMenus.Dequeue() }
            throw "Unexpected menu '$Title'."
        }
        Mock Read-TextWithDefault {
            param($Prompt)
            switch -Wildcard ($Prompt) {
                'Branch name' { return 'release' }
                'BUILD validation environment name*' { return 'Build-release' }
                default { throw "Unexpected prompt '$Prompt'." }
            }
        }
        Mock Read-YesNo { $true }
        $script:credentialCalls = [System.Collections.Generic.List[object]]::new()
        Mock Read-GitLabEnvironmentCredential {
            $script:credentialCalls.Add([pscustomobject]@{ EnvironmentName = $EnvironmentName; InitialClientId = $InitialValues['ClientId'] })
            [pscustomobject]@{ EnvironmentName = $EnvironmentName; Authentication = 'wif'; ClientId = "app-$EnvironmentName" }
        }
        Mock Set-GitLabEnvironmentCredentials { throw 'Credentials must not be written before Apply.' }
        $branchState = [pscustomobject]@{
            BranchName = 'main'
            DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false })
            BuildValidationEnabled = $false
            BuildValidationBaselineRelease = '@TEST'
        }
        $updated = Read-GitLabBranchForm -BranchState $branchState -DefaultBranch 'main' -HelpRef 'main'
        $updated.BranchName | Should -Be 'release'
        $updated.BuildValidationEnabled | Should -BeTrue
        $updated.BuildValidationEnvironmentName | Should -Be 'Build-release'
        $updated.BuildValidationBaselineRelease | Should -Be '@TEST'
        @($script:credentialCalls | ForEach-Object { $_.EnvironmentName }) | Should -Be @('Dev-release', 'TEST', 'Build-release')
        @($updated.PendingCredentials.EnvironmentName) | Should -Be @('Dev-release', 'TEST', 'Build-release')
        (Convert-GitLabBranchStateToDefinition -BranchState $updated).PSObject.Properties.Name | Should -Not -Contain 'PendingCredentials'
        Should -Invoke Set-GitLabEnvironmentCredentials -Times 0 -Exactly

        # Reopening prefills the saved values, and renaming the branch renames its
        # convention environments. A removed deployment environment drops its credentials.
        foreach ($value in @(0, 5, 6)) { $script:branchMenus.Enqueue($value) }
        Mock Read-TextWithDefault { 'hotfix' }
        $script:credentialCalls.Clear()
        $updated.DeploymentEnvironments = @()
        $renamed = Read-GitLabBranchForm -BranchState $updated -DefaultBranch 'main' -HelpRef 'main'
        @($script:credentialCalls.InitialClientId) | Should -Be @('app-Dev-release', 'app-Build-release')
        @($renamed.PendingCredentials.EnvironmentName) | Should -Be @('Dev-hotfix', 'Build-hotfix')

        # Choosing to skip credentials discards the earlier plan.
        foreach ($value in @(5, 6)) { $script:branchMenus.Enqueue($value) }
        Mock Read-GitLabEnvironmentCredential { [pscustomobject]@{ EnvironmentName = $EnvironmentName; Authentication = 'skip' } }
        @((Read-GitLabBranchForm -BranchState $renamed -DefaultBranch 'main' -HelpRef 'main').PendingCredentials).Count | Should -Be 0
    }

    It 'writes saved credentials only after confirmation and before publishing' {
        $repo = Join-Path $TestDrive ("gitlab-deferred-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $repo -Force
        Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') -Value "@{ provider = 'GitLab'; repository = 'acme/shared'; ref = 'main'; branches = @{}; solutions = @() }"
        $script:deferredQueue = [System.Collections.Generic.Queue[hashtable]]::new()
        foreach ($kind in @('AddBranch', 'Preview', 'Apply', 'Exit')) { $script:deferredQueue.Enqueue(@{ Kind = $kind }) }
        Mock Read-GitLabSetupMainMenu { $script:deferredQueue.Dequeue() }
        Mock Read-GitLabBranchForm {
            [pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main' }
                DeploymentEnvironments = @()
                BuildValidationEnabled = $false
                PendingCredentials = @([pscustomobject]@{
                        EnvironmentName = 'Dev-main'; Authentication = 'wif'; DataverseUrl = 'https://dev.example.invalid'; PowerPlatformEnvironmentId = ''
                        ServiceAccountUPN = ''; ServiceAccountBusinessUnit = ''; ClientId = 'app-id'; TenantId = 'tenant-id'; ClientSecret = $null
                    })
            }
        }
        Mock Get-GitLabSetupArtifactsPreview { @([pscustomobject]@{ Path = '.gitlab-ci.yml'; Status = 'Added'; BeforeContent = $null; AfterContent = 'after' }) }
        Mock Show-SetupChangeReview { & $SummaryAction }
        Mock Invoke-GitLabSetupArtifactGeneration { }
        Mock Get-GitLabApplyConfigFileChange { @() }
        Mock Get-SetupSingleBranchPublishPlan {
            [pscustomobject]@{ Mode = 'Direct'; BranchName = 'main'; TargetBranch = 'main'; CommitMessage = 'Configure'; PullRequestTitle = ''; PullRequestDescription = '' }
        }
        $script:applyOrder = [System.Collections.Generic.List[string]]::new()
        Mock Set-GitLabEnvironmentCredentials { $script:applyOrder.Add("credentials $BranchName/$($EnvironmentPlan.EnvironmentName)"); $false }
        Mock Publish-GitLabRepoChange { $script:applyOrder.Add('publish'); [pscustomobject]@{ Message = 'Published.' } }
        $script:output = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $script:output.Add([string]$Object) }

        Mock Confirm-SetupApplyPlan { [pscustomobject]@{ Confirmed = $false } }
        Invoke-GitLabGuidedSetup -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot $repo -DefaultBranch 'main'
        $script:applyOrder.Count | Should -Be 0
        Should -Invoke Show-SetupChangeReview -Times 1 -Exactly -ParameterFilter {
            $FileChanges[0].AfterContent -eq 'after' -and $PublicationTarget.TargetBranch -eq 'main' -and $PublicationTarget.Mode -eq 'Direct' -and ($ResourceChanges.Details -join "`n") -match "Set variable 'DATAVERSE_URL'"
        }
        # Apply reuses the answer given for Preview.
        Should -Invoke Get-SetupSingleBranchPublishPlan -Times 1 -Exactly
        Should -Invoke Confirm-SetupApplyPlan -Times 1 -Exactly -ParameterFilter { @($ResourceChanges | Where-Object Resource -EQ 'Entra federated identity credential').Count -eq 1 }

        foreach ($kind in @('AddBranch', 'Apply')) { $script:deferredQueue.Enqueue(@{ Kind = $kind }) }
        Mock Confirm-SetupApplyPlan { [pscustomobject]@{ Confirmed = $true } }
        Invoke-GitLabGuidedSetup -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot $repo -DefaultBranch 'main'
        @($script:applyOrder) | Should -Be @('credentials main/Dev-main', 'publish')
        ($script:output -join "`n") | Should -Match "Setup isn't finished: add the federated credential for Dev-main"
    }

    It 'asks how to publish again only when Apply cannot reuse the previewed choice' {
        $previous = [pscustomobject]@{ Mode = 'Direct'; BranchName = 'release'; TargetBranch = 'release' }
        $state = [pscustomobject]@{ PublishPlan = $previous; SharedRef = 'main'; BranchStates = @([pscustomobject]@{ BranchName = 'main' }, [pscustomobject]@{ BranchName = 'release' }) }
        $arguments = @{ ProjectPath = 'acme/app'; DefaultBranch = 'main'; State = $state }
        Mock Get-SetupSingleBranchPublishPlan { [pscustomobject]@{ Mode = 'PullRequest'; TargetBranch = 'main' } }

        (Read-GitLabPublishPlan @arguments -ReuseExisting).TargetBranch | Should -Be 'release'
        Should -Invoke Get-SetupSingleBranchPublishPlan -Times 0 -Exactly
        (Read-GitLabPublishPlan @arguments).Mode | Should -Be 'PullRequest'
        Should -Invoke Get-SetupSingleBranchPublishPlan -Times 1 -Exactly -ParameterFilter { $ExistingPlan.TargetBranch -eq 'release' }

        $state.BranchStates = @([pscustomobject]@{ BranchName = 'main' })
        (Read-GitLabPublishPlan @arguments -ReuseExisting).TargetBranch | Should -Be 'main'

        # Prompts offer Back only while a wizard context is set.
        Mock Get-SetupSingleBranchPublishPlan { if ($null -eq (Get-SetupWizardContext)) { throw 'no context' }; Request-SetupWizardBack }
        Read-GitLabPublishPlan @arguments | Should -BeNullOrEmpty
        Get-SetupWizardContext | Should -BeNullOrEmpty
        Mock Get-SetupSingleBranchPublishPlan { throw 'other failure' }
        { Read-GitLabPublishPlan @arguments } | Should -Throw '*other failure*'
    }

    It 'adds and removes branches and edits, adds and removes solutions' {
        $script:branchMenus = [System.Collections.Generic.Queue[object]]::new()
        $script:branchMenus.Enqueue([pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'Remove' })
        $script:branchMenus.Enqueue(1)
        Mock Select-FromMenu {
            param($Title)
            if ($Title -eq 'Branches and environments') { return $script:branchMenus.Dequeue() }
            throw "Unexpected menu '$Title'."
        }
        Mock Read-YesNo { $true }
        $branch = [pscustomobject]@{ BranchName = 'main'; DeploymentEnvironments = @(); BuildValidationEnabled = $false }
        @(Invoke-GitLabBranchCollectionEditor -BranchStates @($branch) -DefaultBranch 'main' -HelpRef 'main').Count | Should -Be 0

        $script:branchMenus = [System.Collections.Generic.Queue[object]]::new()
        $script:branchMenus.Enqueue(1)
        $script:branchMenus.Enqueue(3)
        Mock Read-GitLabBranchForm {
            [pscustomobject]@{ BranchName = 'develop'; DeploymentEnvironments = @(); BuildValidationEnabled = $false; BuildValidationBaselineRelease = '' }
        }
        $addedBranches = @(Invoke-GitLabBranchCollectionEditor -BranchStates @($branch) -DefaultBranch 'main' -HelpRef 'main')
        $addedBranches.Count | Should -Be 2
        $addedBranches[1].BranchName | Should -Be 'develop'

        $script:solutionMenus = [System.Collections.Generic.Queue[object]]::new()
        $script:solutionMenus.Enqueue(0)
        $script:solutionMenus.Enqueue([pscustomobject]@{ Kind = 'RowAction'; Index = 0; Action = 'Remove' })
        $script:solutionMenus.Enqueue(1)
        $script:solutionMenus.Enqueue(3)
        Mock Select-FromMenu {
            param($Title)
            if ($Title -eq 'Solutions') { return $script:solutionMenus.Dequeue() }
            throw "Unexpected menu '$Title'."
        }
        $script:solutionFormCalls = 0
        Mock Read-GitLabSolutionForm {
            $script:solutionFormCalls++
            if ($script:solutionFormCalls -eq 1) { return [ordered]@{ name = 'Core2'; deployUnmanaged = $true } }
            return [ordered]@{ name = 'New'; deployUnmanaged = $false }
        }
        $solutions = @(
            [ordered]@{ name = 'Core'; deployUnmanaged = $false }
            [ordered]@{ name = 'Sales'; deployUnmanaged = $true }
        )
        $updatedSolutions = @(Invoke-GitLabSolutionEditor -Solutions $solutions -HelpRef 'main')
        $updatedSolutions.Count | Should -Be 2
        $updatedSolutions[0]['name'] | Should -Be 'Sales'
        $updatedSolutions[1]['name'] | Should -Be 'New'
    }

    It 'edits deployment environment fields and selects authentication, projects and visibility' {
        $script:environmentFormMenus = [System.Collections.Generic.Queue[int]]::new()
        foreach ($value in @(0, 1, 2)) { $script:environmentFormMenus.Enqueue($value) }
        Mock Select-FromMenu {
            param($Title)
            if ($Title -like "Edit environment '*'") { return $script:environmentFormMenus.Dequeue() }
            throw "Unexpected menu '$Title'."
        }
        Mock Read-TextWithDefault { 'PROD' }
        Mock Read-YesNo { $true }
        $updatedEnvironment = Read-GitLabDeploymentEnvironmentForm -Environment ([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $false }) -Title "Edit environment 'TEST'" -HelpRef 'main'
        $updatedEnvironment.ShortName | Should -Be 'PROD'
        $updatedEnvironment.ScheduledAnalysisEnabled | Should -BeTrue

        $script:capturedMenu = $null
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            $script:capturedMenu = [pscustomobject]@{ Title = $Title; Items = @($Items); MenuSections = @($MenuSections) }
            if ($Title -like "Authentication for '*'") { return 1 }
            if ($Title -like 'Select the GitLab project*') { return 1 }
            if ($Title -eq 'Project visibility') { return 2 }
            return $null
        }
        Select-GitLabAuthenticationMethod -CurrentChoice 'wif' -EnvironmentName 'TEST' -HelpRef 'main' | Should -Be 'secret'
        $script:capturedMenu.MenuSections[0].Columns | Should -Be @('Method', 'Behavior', 'Selected')
        $projects = @(
            [pscustomobject]@{ pathWithNamespace = 'acme/one'; defaultBranch = 'main'; visibility = 'private' }
            [pscustomobject]@{ pathWithNamespace = 'acme/two'; defaultBranch = 'develop'; visibility = 'internal' }
        )
        Read-GitLabProjectSelection -Projects $projects -Title 'Select the GitLab project for this application' -IncludeCreateNew -HelpRef 'main' | Should -Be 1
        $script:capturedMenu.MenuSections[0].Columns | Should -Be @('Project', 'Default branch', 'Visibility')
        $script:capturedMenu.MenuSections[0].Rows[1].Cells | Should -Be @('acme/two', 'develop', 'internal')
        Read-GitLabVisibilitySelection -HelpRef 'main' | Should -Be 2
        $script:capturedMenu.MenuSections[0].Columns | Should -Be @('Visibility', 'Access')
    }
}
