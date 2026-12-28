BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $script:repoRoot 'setup/setup-common.ps1')
    . (Join-Path $script:repoRoot 'setup/setup-gitlab.ps1')
}

Describe 'GitLab guided setup wizard' {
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
        $copyRoot = Join-Path $script:repoRoot 'copy-to-your-repo'

        $script:menus = @{
            'GitLab setup for acme/app' = [System.Collections.Generic.Queue[int]]::new()
            'Branches and environments' = [System.Collections.Generic.Queue[int]]::new()
            'Remove branch' = [System.Collections.Generic.Queue[int]]::new()
            'GitLab deployment promotion' = [System.Collections.Generic.Queue[int]]::new()
            'Advanced settings' = [System.Collections.Generic.Queue[int]]::new()
            'Runtime dependency' = [System.Collections.Generic.Queue[int]]::new()
            'Build and export tuning scope' = [System.Collections.Generic.Queue[int]]::new()
        }
        foreach ($value in @(0, 1, 2, 3) + @(4) * 15 + @(5, 6, 7)) { $script:menus['GitLab setup for acme/app'].Enqueue($value) }
        foreach ($value in @(0, 0, 2, 0, 3)) { $script:menus['Branches and environments'].Enqueue($value) }
        $script:menus['Remove branch'].Enqueue(0)
        $script:menus['GitLab deployment promotion'].Enqueue(1)
        foreach ($value in @(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14)) { $script:menus['Advanced settings'].Enqueue($value) }
        $script:menus['Runtime dependency'].Enqueue(0)
        $script:menus['Build and export tuning scope'].Enqueue(1)

        Mock Select-FromMenu {
            $queue = $script:menus[$Title]
            if ($null -eq $queue -or $queue.Count -eq 0) { throw "Unexpected menu selection for '$Title'." }
            return $queue.Dequeue()
        }
        Mock Read-TextWithDefault {
            switch -Wildcard ($Prompt) {
                'Branch name' { return 'main' }
                'Deployment environments in promotion order*' { return 'TEST, PROD' }
                'BUILD validation environment name*' { return 'Build-main' }
                'Scheduled analysis environments*' { return 'TEST' }
                'Solution unique names*' { return 'Core, New' }
                default { throw "Unexpected text prompt '$Prompt'." }
            }
        }
        $script:yesNoQueue = [System.Collections.Generic.Queue[bool]]::new()
        foreach ($value in @($true, $false, $false)) { $script:yesNoQueue.Enqueue($value) }
        $script:credentialCalls = [System.Collections.Generic.List[object]]::new()
        Mock Read-YesNo {
            if ($Prompt -like 'Configure GitLab environment variables*') { return $script:yesNoQueue.Dequeue() }
            if ($Prompt -like 'Protect GitLab deployment environments*') { return $false }
            throw "Unexpected yes/no prompt '$Prompt'."
        }
        Mock Set-GitLabEnvironmentCredentials {
            $script:credentialCalls.Add([pscustomobject]@{ EnvironmentName = $EnvironmentName; BranchName = $BranchName; Protect = [bool]$ProtectEnvironment; RequiresDataverse = [bool]$RequiresDataverse })
        }
        Mock Invoke-SetupRunnerConfigurationEditor {
            Get-SetupRunnerConfiguration -Configuration @{ runner = @{ GitLab = @{ default = @{ tags = @('windows') } } } }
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
        Mock Invoke-SetupDataverseRequirementEditor {
            [pscustomobject]@{ Changed = $true; Configuration = [pscustomobject]@{ RequiresDataverse = $false } }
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
        Mock Publish-GitLabRepoChange {
            [pscustomobject]@{ Published = $true; Mode = $Mode; Branch = 'main'; Commit = 'abc'; PullRequestUrl = ''; Message = 'Published setup changes.' }
        }
        Mock Write-Host { }

        Invoke-GitLabGuidedSetup -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot $copyRoot -DefaultBranch 'main' -TenantId 'tenant-id' -PreviewOnly

        $script:credentialCalls.Count | Should -Be 4
        $script:credentialCalls[0].EnvironmentName | Should -Be 'Dev-main'
        $script:credentialCalls[0].BranchName | Should -Be 'main'
        $script:credentialCalls[0].Protect | Should -BeTrue
        $script:credentialCalls[0].RequiresDataverse | Should -BeTrue
        $script:generationCalls.Count | Should -Be 1
        $generation = $script:generationCalls[0]
        $generation.SharedRepository | Should -Be 'acme/shared'
        $generation.PromotionMode | Should -Be 'environment-approval'
        $generation.UseProtectedEnvironments | Should -BeFalse
        $generation.RequiresDataverse | Should -BeFalse
        $generation.DefaultBranch | Should -Be 'main'
        $generation.BranchCount | Should -Be 1
        $generation.SolutionCount | Should -Be 2
        Should -Invoke Invoke-SetupModuleEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupStaticAnalysisEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupWarningSuppressionEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupPlaywrightTestEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDeploymentAssuranceEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupEnvironmentValueSourceEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupConfigurationSettingsEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDeploymentOrderEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDataverseRequirementEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDataConfigurationEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupDeploymentAssetAndHookEditor -Times 1 -Exactly
        Should -Invoke Invoke-SetupClassicPowerPagesSiteEditor -Times 1 -Exactly
        Should -Invoke Publish-GitLabRepoChange -Times 1 -Exactly -ParameterFilter { $Mode -eq 'Direct' -and $BranchName -eq 'main' }
    }

    It 'exits when the wizard is cancelled and stops before preview with no branches' {
        $repo = Join-Path $TestDrive ("gitlab-wizard-cancel-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $repo -Force
        Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') -Value "@{ provider = 'GitLab'; repository = 'acme/shared'; ref = 'main'; branches = @{}; solutions = @() }"
        $copyRoot = Join-Path $script:repoRoot 'copy-to-your-repo'

        Mock Select-FromMenu { $null }
        Mock Write-Host { }
        Invoke-GitLabGuidedSetup -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot $copyRoot -DefaultBranch 'main'
        Should -Invoke Select-FromMenu -Times 1 -Exactly

        $script:cancelQueue = [System.Collections.Generic.Queue[int]]::new()
        $script:cancelQueue.Enqueue(5)
        $script:cancelQueue.Enqueue(7)
        Mock Select-FromMenu { $script:cancelQueue.Dequeue() }
        Invoke-GitLabGuidedSetup -ProjectPath 'acme/app' -CloneRoot $repo -CopyRoot $copyRoot -DefaultBranch 'main'
        Should -Invoke Select-FromMenu -Times 3 -Exactly
    }
}
