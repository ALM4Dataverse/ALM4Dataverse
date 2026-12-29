class SetupScreenshotFakePtyOptions {
    [string]$Command
    [object]$Arguments
    [string]$WorkingDirectory
    [object]$Environment
    [int]$Columns
    [int]$Rows
    [string]$ConPtyLibraryPath
}

class SetupScreenshotFakeTerminalControl {
    [SetupScreenshotFakePtyOptions]$Options
    [object]$StartupInput

    [void]Start([SetupScreenshotFakePtyOptions]$Options, [object]$StartupInput) {
        $this.Options = $Options
        $this.StartupInput = $StartupInput
    }
}

BeforeAll {
    $repositoryRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repositoryRoot 'tools/SetupScreenshotCapture/Capture-SetupScreenshots.ps1')
}

Describe 'Setup browser screenshot capture' {
    It 'starts the browser setup for web scenes and exposes the URL' {
        $harness = Get-CaptureHarness -RepositoryRoot '/repo' -Provider 'github' -SceneName 'github-authentication' -Mode 'Web' -Section 'GitHub setup prerequisites'

        $harness | Should -Match 'Initialize-SetupWebHost'
        $harness | Should -Match 'CAPTURE-WEB-URL:'
        $harness | Should -Match '\$captureMode = ''Web'''
        $harness | Should -Match '\$captureSection = ''GitHub setup prerequisites'''
        $harness | Should -Match 'Publish-SetupWebIdentity'
    }

    It 'leaves the console harness unchanged when web mode is not requested' {
        $harness = Get-CaptureHarness -RepositoryRoot '/repo' -Provider 'azdo' -SceneName 'azdo-authentication'

        $harness | Should -Match '\$captureMode -eq ''Web'''
        $harness | Should -Match '\$captureMode -eq ''Console'''
        $harness | Should -Match '\$captureMode = ''Console'''
    }

    It 'waits for the prompt before a still frame and reports missing wait text' {
        $scene = [pscustomobject]@{ Name = 'example'; ExpectedText = 'ignored' }
        $steps = @(ConvertTo-CaptureWebJobStep -Scene $scene -FramePath '/tmp/example.png')

        $steps[0].waitForPrompt | Should -BeTrue
        $steps[-1].screenshot | Should -Be '/tmp/example.png'
    }

    It 'runs declared scene navigation before the frame' {
        $scene = [pscustomobject]@{
            Name = 'example'
            ExpectedText = 'ignored'
            WebActions = @([ordered]@{ clickText = 'Edit a branch mapping' })
            WebWaitText = 'Enable DEV environment'
        }

        $steps = @(ConvertTo-CaptureWebJobStep -Scene $scene -FramePath '/tmp/example.png')

        $actions = @($steps | Where-Object { $_ -is [System.Collections.IDictionary] })
        @($actions | Where-Object { $_.Contains('clickText') -and $_['clickText'] -eq 'Edit a branch mapping' }).Count | Should -Be 1
        @($actions | Where-Object { $_.Contains('waitText') -and $_['waitText'] -eq 'Enable DEV environment' }).Count | Should -Be 1
    }

    It 'points the browser driver at the cached Playwright module' {
        $source = Get-Content -LiteralPath (Join-Path $repositoryRoot 'tools/SetupScreenshotCapture/SetupCaptureWebDriver.cjs') -Raw

        $source | Should -Match 'SETUP_CAPTURE_PLAYWRIGHT_MODULE'
        $source | Should -Match 'waitForPrompt'
        $source | Should -Match 'capture-failure'
        $source | Should -Match 'fullPage: true'
    }
}

Describe 'Setup screenshot capture infrastructure' {
    It 'defines all documented setup scenes and waits for visible content' {
        $scenes = @(Get-CaptureScene)

        @($scenes.Name | Sort-Object -Unique).Count | Should -Be $scenes.Count
        $scenes.Name | Should -Contain 'azdo-setup-mode-choice'
        $scenes.Name | Should -Contain 'azdo-branch-strategy'
        $scenes.Name | Should -Contain 'azdo-validation-missing-credentials'
        ($scenes | Where-Object { $_.Name -eq 'azdo-branch-strategy' }).Provider | Should -Be 'azdo'
        foreach ($scene in $scenes) {
            $scene.Name | Should -Not -BeNullOrEmpty
            $scene.Provider | Should -BeIn @('common', 'github', 'azdo', 'gitlab')
            $scene.ExpectedText | Should -Not -BeNullOrEmpty
            $scene.Rows | Should -BeGreaterThan 0
        }
        $scenes.Name | Should -Contain 'branch-strategy'
        $scenes.Name | Should -Contain 'branch-mapping'
        $scenes.Name | Should -Contain 'azdo-deployment-environment-plan'
        $scenes.Name | Should -Contain 'scheduled-analysis-opt-in'
        $scenes.Name | Should -Contain 'environment-detail-menu'
        $scenes.Name | Should -Contain 'power-platform-environment-selection'
        $scenes.Name | Should -Contain 'dataverse-runtime-values-menu'
        $scenes.Name | Should -Contain 'dataverse-runtime-values-editor'
        $scenes.Name | Should -Contain 'setup-version-upgrade-choice'
        $scenes.Name | Should -Contain 'setup-version-floating-choice'
        $scenes.Name | Should -Contain 'github-menu-version-gated'
        $scenes.Name | Should -Contain 'azdo-menu-version-gated'
        $captureSource = Get-Content -LiteralPath (Join-Path $repositoryRoot 'tools/SetupScreenshotCapture/Capture-SetupScreenshots.ps1') -Raw
        $captureSource | Should -Match "(?s)Summary = 'Requires Dataverse: Yes'.*?UnavailableReason = \(& \`$gatedStepReason 'Configure Dataverse requirement' @\('dataverse-requirement'\)\)"
        $scenes.Name | Should -Contain 'gitlab-setup-overview'
        $scenes.Name | Should -Contain 'gitlab-branch-editor'
        $scenes.Name | Should -Contain 'gitlab-environment-credentials'
        $scenes.Name | Should -Contain 'gitlab-deployment-strategy'
        $scenes.Name | Should -Contain 'gitlab-solutions-editor'
        $scenes.Name | Should -Contain 'gitlab-deployment-environment-editor'
        $scenes.Name | Should -Contain 'gitlab-deployment-environment-form'
        $scenes.Name | Should -Contain 'gitlab-solution-form'
        $scenes.Name | Should -Contain 'gitlab-authentication-picker'
        $scenes.Name | Should -Contain 'gitlab-promotion-picker'
        $scenes.Name | Should -Contain 'gitlab-project-selection'
        $scenes.Name | Should -Contain 'gitlab-branch-remove-confirmation'
        $scenes.Name | Should -Contain 'gitlab-project-create-confirmation'
        $scenes.Name | Should -Contain 'gitlab-setup-change-review'
        $scenes.Name | Should -Contain 'github-menu-new-repository'
        $scenes.Name | Should -Contain 'github-menu-existing-repository'
        $scenes.Name | Should -Contain 'github-menu-unavailable-shared-repository'
        $scenes.Name | Should -Contain 'azdo-menu-new-repository'
        $scenes.Name | Should -Contain 'azdo-menu-existing-repository'
        $scenes.Name | Should -Contain 'azdo-menu-unavailable-shared-repository'
        $scenes.Name | Should -Contain 'setup-mode-choice'
        $scenes.Name | Should -Contain 'shared-repository-only-create-menu'
        $scenes.Name | Should -Contain 'shared-repository-only-create-completion'
        $scenes.Name | Should -Contain 'shared-repository-only-menu'
        $scenes.Name | Should -Contain 'shared-repository-only-completion'
        $scenes.Name | Should -Contain 'shared-upstream-repository-prompt'
        $scenes.Name | Should -Contain 'shared-upstream-release-picker'
        $scenes.Name | Should -Contain 'shared-upstream-authentication'
        $scenes.Name | Should -Contain 'azdo-shared-upstream-release-picker'
        $scenes.Name | Should -Contain 'cloud-selection'
        $scenes.Name | Should -Contain 'github-dashboard'
        $scenes.Name | Should -Contain 'github-dashboard-builds'
        $scenes.Name | Should -Contain 'github-dashboard-builds-expanded'
        $scenes.Name | Should -Contain 'dashboard-warning-review'
        $scenes.Name | Should -Contain 'dashboard-warning-suppress'
        $releaseScene = $scenes | Where-Object Name -eq 'github-dashboard-builds'
        $releaseScene.WebActions[0].typeText | Should -Be 'hotfix'
        $releaseScene.WebActions[0].selector | Should -Be '#dashboard-branch-filter'
        $releaseScene.WebActions[1].clickText | Should -Be 'Release'
        $expandedScene = $scenes | Where-Object Name -eq 'github-dashboard-builds-expanded'
        $expandedScene.WebActions[2].clickSelector | Should -Be '[data-dashboard-omitted-group]'
        $expandedScene.WebActions[3].clickText | Should -Be '2 older releases hidden'
        $scenes.Name | Should -Contain 'azdo-authentication'
        $scenes.Name | Should -Contain 'azdo-project-selection'
        $scenes.Name | Should -Contain 'azdo-main-repository-selection'
        $scenes.Name | Should -Contain 'azdo-shared-repository-selection'
        $scenes.Name | Should -Contain 'azdo-extension-mode'
        $scenes.Name | Should -Contain 'azdo-shared-repository-update'
        $scenes.Name | Should -Contain 'github-shared-repository-update'
        $scenes.Name | Should -Contain 'github-authentication'
        $scenes.Name | Should -Contain 'github-application-repository'
        $scenes.Name | Should -Contain 'github-shared-workflow-repository'
        $scenes.Name | Should -Contain 'github-shared-workflow-repository-existing'
        $scenes.Name | Should -Contain 'solutions-configuration'
        $scenes.Name | Should -Contain 'd365-apps-source-branch'
        $scenes.Name | Should -Contain 'azdo-d365-apps-source-branch'
        $scenes.Name | Should -Contain 'd365-apps-configuration'
        $scenes.Name | Should -Contain 'azdo-d365-apps-configuration'
        $scenes.Name | Should -Contain 'd365-apps-add-app'
        $scenes.Name | Should -Contain 'd365-apps-app-actions'
        $scenes.Name | Should -Contain 'github-oidc-identity'
        $scenes.Name | Should -Contain 'github-advanced-settings'
        $scenes.Name | Should -Contain 'azdo-advanced-settings'
        $scenes.Name | Should -Contain 'runtime-dependency-pac-cli'
        $scenes.Name | Should -Contain 'runtime-dependency-node'
        $scenes.Name | Should -Contain 'runtime-dependency-modules'
        $scenes.Name | Should -Contain 'runtime-dependency-nuget'
        $scenes.Name | Should -Contain 'build-export-tuning-editor'
        $scenes.Name | Should -Contain 'build-export-tuning-build-editor'
        $scenes.Name | Should -Contain 'data-configuration'
        $scenes.Name | Should -Contain 'data-advanced-settings'
        $scenes.Name | Should -Contain 'data-advanced-max-parallel'
        $scenes.Name | Should -Contain 'component-mapping-scaffold-plugin'
        $scenes.Name | Should -Contain 'component-mapping-scaffold-web-resource'
        $scenes.Name | Should -Contain 'component-mapping-scaffold-web-resource-type'
        $scenes.Name | Should -Contain 'component-mapping-scaffold-code-app'
        $scenes.Name | Should -Contain 'component-mapping-scaffold-code-site'
        $scenes.Name | Should -Contain 'module-scaffold-folder'
        $scenes.Name | Should -Contain 'module-scaffold-scope'
        $scenes.Name | Should -Contain 'sharepoint-pnp-scaffold-folder'
        $scenes.Name | Should -Contain 'fabric-scaffold-path'
        $scenes.Name | Should -Contain 'assets-and-hooks-scaffold-script'
        $scenes.Name | Should -Contain 'assets-and-hooks-step'
        $scenes.Name | Should -Contain 'playwright-tests-step'
        $scenes.Name | Should -Contain 'playwright-tests-editor'
        $scenes.Name | Should -Contain 'playwright-tests-account-values'
        $scenes.Name | Should -Contain 'playwright-tests-account-test'
        $scenes.Name | Should -Contain 'playwright-tests-account-slot'
        $scenes.Name | Should -Contain 'assets-and-hooks-menu'
        $scenes.Name | Should -Contain 'assets-and-hooks-editor'
        $scenes.Name | Should -Contain 'assets-and-hooks-asset-source'
        $scenes.Name | Should -Contain 'assets-and-hooks-hook-stage'
        $scenes.Name | Should -Contain 'deployment-assurance-step'
        $scenes.Name | Should -Contain 'deployment-assurance-editor'
        $scenes.Name | Should -Contain 'dataverse-requirement-step'
        $scenes.Name | Should -Contain 'dataverse-requirement-editor'
        $scenes.Name | Should -Contain 'dataverse-requirement-prompt'
        $scenes.Name | Should -Contain 'deployment-order-plan'
        $scenes.Name | Should -Contain 'deployment-order-default-plan'
        $scenes.Name | Should -Contain 'deployment-order-item-dependency'
        $scenes.Name | Should -Contain 'deployment-order-add-step'
        $scenes.Name | Should -Contain 'configuration-settings-item-menu'
        $scenes.Name | Should -Contain 'data-entry-add'
        $scenes.Name | Should -Contain 'data-entry-edit'
        $scenes.Name | Should -Contain 'data-entry-deletion'
        $scenes.Name | Should -Contain 'data-entry-fetchxml'
        $scenes.Name | Should -Contain 'data-entry-fetchxml-error'
        $scenes.Name | Should -Contain 'data-entry-text'
        $scenes.Name | Should -Contain 'data-entry-menu'
        $scenes.Name | Should -Contain 'azdo-apply-changes'
        $scenes.Name | Should -Contain 'github-apply-changes'
        $scenes.Name | Should -Contain 'azdo-apply-confirmation'
        $scenes.Name | Should -Contain 'github-apply-confirmation'
        $scenes.Name | Should -Contain 'github-shared-history-backup-confirmation'
        $scenes.Name | Should -Contain 'azdo-shared-history-backup-confirmation'
        $scenes.Name | Should -Contain 'github-setup-change-action-detail'
        $scenes.Name | Should -Contain 'azdo-setup-change-action-detail'
        $scenes.Name | Should -Contain 'azdo-variable-group-seed-action-detail'
        $scenes.Name | Should -Contain 'github-setup-action-results'
        $scenes.Name | Should -Contain 'azdo-setup-action-results'
        $scenes.Name | Should -Contain 'setup-action-results-stopped'
        $scenes.Name | Should -Not -Contain 'setup-backup-confirmation'
        $scenes.Name | Should -Contain 'entra-app-creation-confirmation'
        $scenes.Name | Should -Contain 'entra-service-principal-confirmation'
        $scenes.Name | Should -Contain 'entra-secret-creation-confirmation'
        $scenes.Name | Should -Contain 'github-pull-request-permission-confirmation'
        $scenes.Name | Should -Contain 'azdo-extension-install-confirmation'
        $scenes.Name | Should -Contain 'github-repository-creation-confirmation'
        $scenes.Name | Should -Contain 'github-shared-workflow-repository-creation-confirmation'
        $scenes.Name | Should -Contain 'github-shared-history-confirmation'
        $scenes.Name | Should -Contain 'azdo-project-creation-confirmation'
        $scenes.Name | Should -Contain 'azdo-repository-creation-confirmation'
        $scenes.Name | Should -Contain 'azdo-shared-repository-creation-confirmation'
        $scenes.Name | Should -Contain 'azdo-shared-history-confirmation'
        $scenes.Name | Should -Contain 'github-manual-instructions'
        $scenes.Name | Should -Contain 'azdo-manual-instructions'
        $scenes.Name | Should -Contain 'azdo-validation-wrong-federated-credential'
        $scenes.Name | Should -Contain 'validation-application-not-found'
        $scenes.Name | Should -Contain 'validation-missing-enterprise-app'
        $scenes.Name | Should -Contain 'validation-missing-credentials'
        $scenes.Name | Should -Contain 'validation-expired-secret'
        $scenes.Name | Should -Contain 'validation-wrong-federated-credential'
        $scenes.Name | Should -Contain 'validation-check-failed'
        $scenes.Name | Should -Contain 'validation-missing-dataverse-permission'
        $scenes.Name | Should -Contain 'validation-wrong-federated-subject'
        $scenes.Name | Should -Contain 'azdo-validation-wrong-federated-subject'
        $scenes.Name | Should -Contain 'github-build-validation'
        $scenes.Name | Should -Contain 'azdo-build-validation'
        $scenes.Name | Should -Contain 'github-dev-menu'
        $scenes.Name | Should -Contain 'azdo-dev-menu'
        ($scenes | Where-Object Name -eq 'github-menu-new-repository').ExpectedText |
            Should -Be 'Add a branch mapping'
        ($scenes | Where-Object Name -eq 'azdo-menu-new-repository').ExpectedText |
            Should -Be 'Add a branch mapping'
        ($scenes | Where-Object Name -eq 'github-menu-existing-repository').ExpectedText |
            Should -Be 'msdyn_SalesApp'
        ($scenes | Where-Object Name -eq 'azdo-menu-existing-repository').ExpectedText |
            Should -Be 'msdyn_SalesApp'
        ($scenes | Where-Object Name -eq 'github-menu-unavailable-shared-repository').ExpectedText |
            Should -Be 'Unavailable:'
        ($scenes | Where-Object Name -eq 'azdo-menu-unavailable-shared-repository').ExpectedText |
            Should -Be 'Unavailable:'
        ($scenes | Where-Object Name -eq 'github-shared-workflow-repository').ExpectedText |
            Should -Be 'Use the shared ALM4Dataverse repository directly: ALM4Dataverse/ALM4Dataverse'
        ($scenes | Where-Object Name -eq 'github-shared-workflow-repository-existing').ExpectedText |
            Should -Be 'Use current shared workflow repository: example-org/ALM4Dataverse'
        ($scenes | Where-Object Name -eq 'setup-mode-choice').ExpectedText |
            Should -Be 'Update a shared repository only'
        ($scenes | Where-Object Name -eq 'shared-repository-only-create-menu').ExpectedText |
            Should -Be 'Configure new shared repository'
        ($scenes | Where-Object Name -eq 'shared-repository-only-create-completion').ExpectedText |
            Should -Be 'No application repository was changed'
        ($scenes | Where-Object Name -eq 'shared-repository-only-menu').ExpectedText |
            Should -Be 'Assess shared repository update'
        ($scenes | Where-Object Name -eq 'shared-repository-only-completion').ExpectedText |
            Should -Be 'run APPLY-CONFIG'
        ($scenes | Where-Object Name -eq 'azdo-project-selection').ExpectedText |
            Should -Be 'Example project'
        ($scenes | Where-Object Name -eq 'assets-and-hooks-step').ExpectedText |
            Should -Be 'Configure assets and hooks'
        ($scenes | Where-Object Name -eq 'assets-and-hooks-menu').ExpectedText |
            Should -Be 'Configure deployment assets and hooks'
        ($scenes | Where-Object Name -eq 'assets-and-hooks-editor').ExpectedText |
            Should -Be 'Configured assets'
        ($scenes | Where-Object Name -eq 'deployment-short-name').ExpectedText |
            Should -Be 'Enter a short name for this environment >'
        ($scenes | Where-Object Name -eq 'azdo-deployment-short-name').ExpectedText |
            Should -Be 'Enter a short name for this environment >'
        ($scenes | Where-Object Name -eq 'github-setup-change-review').ExpectedText |
            Should -Be 'Create variable AZURE_CLIENT_ID'
        ($scenes | Where-Object Name -eq 'azdo-setup-change-review').ExpectedText |
            Should -Be 'Update variable DATAVERSEENVVAR_contoso_apiurl'
        ($scenes | Where-Object Name -eq 'github-setup-change-action-detail').WebActions[0].clickText |
            Should -Be 'Create variable AZURE_CLIENT_ID'
        ($scenes | Where-Object Name -eq 'github-setup-change-action-detail').Interactions[0].WaitForText |
            Should -Be 'Create variable AZURE_CLIENT_ID'
        ($scenes | Where-Object Name -eq 'github-setup-change-action-detail').ExpectedText |
            Should -Be 'Target: example-org/sample-app/PROD'
        ($scenes | Where-Object Name -eq 'azdo-setup-change-action-detail').Interactions[0].WaitForText |
            Should -Be 'Update variable DATAVERSEENVVAR_contoso_apiurl'
        ($scenes | Where-Object Name -eq 'azdo-setup-change-action-detail').ExpectedText |
            Should -Be 'Target: Example project/Environment-PROD'
        ($scenes | Where-Object Name -eq 'azdo-variable-group-seed-action-detail').Interactions[0].WaitForText |
            Should -Be 'Create variable group'
        ($scenes | Where-Object Name -eq 'azdo-variable-group-seed-action-detail').ExpectedText |
            Should -Be 'Target: Example project/Environment-PROD'
        ($scenes | Where-Object Name -eq 'github-build-validation').WebActions[0].clickText |
            Should -Be 'main'
        ($scenes | Where-Object Name -eq 'azdo-build-validation').WebActions[0].clickText |
            Should -Be 'main'
        ($scenes | Where-Object Name -eq 'github-dev-menu').WebActions[0].clickText |
            Should -Be 'main'
        ($scenes | Where-Object Name -eq 'github-dev-environment-selection').WebActions[0].clickText |
            Should -Be 'main'
        ($scenes | Where-Object Name -eq 'azdo-dev-menu').WebActions[0].clickText |
            Should -Be 'main'
        ($scenes | Where-Object Name -eq 'azdo-dev-environment-selection').WebActions[0].clickText |
            Should -Be 'main'
        ($scenes | Where-Object Name -eq 'azdo-setup-change-action-detail').WebActions[0].clickText |
            Should -Be 'Update variable DATAVERSEENVVAR_contoso_apiurl'
        ($scenes | Where-Object Name -eq 'azdo-variable-group-seed-action-detail').WebActions[0].clickText |
            Should -Be 'Create variable group'
        ($scenes | Where-Object Name -eq 'github-setup-action-results').WebWaitText |
            Should -Be 'Setup action results'
        ($scenes | Where-Object Name -eq 'github-setup-action-results').HasPromptHelp |
            Should -BeFalse
        ($scenes | Where-Object Name -eq 'github-setup-action-results').Rows |
            Should -Be 60
        ($scenes | Where-Object Name -eq 'azdo-setup-action-results').WebWaitText |
            Should -Be 'Setup action results'
        ($scenes | Where-Object Name -eq 'azdo-setup-action-results').HasPromptHelp |
            Should -BeFalse
        ($scenes | Where-Object Name -eq 'azdo-setup-action-results').Rows |
            Should -Be 60
        ($scenes | Where-Object Name -eq 'setup-action-results-stopped').ExpectedText |
            Should -Be 'Setup stopped'
        ($scenes | Where-Object Name -eq 'setup-action-results-stopped').HasPromptHelp |
            Should -BeFalse
        ($scenes | Where-Object Name -eq 'setup-action-results-stopped').Rows |
            Should -Be 44
        ($scenes | Where-Object Name -eq 'github-apply-changes').ExpectedText |
            Should -Be 'Apply changes (preview changes first) - Not ready'
        ($scenes | Where-Object Name -eq 'azdo-apply-changes').ExpectedText |
            Should -Be 'Apply changes (preview changes first) - Not ready'
        ($scenes | Where-Object Name -eq 'github-apply-confirmation').ExpectedText |
            Should -Be 'Apply these 20 reviewed actions now?'
        ($scenes | Where-Object Name -eq 'azdo-apply-confirmation').ExpectedText |
            Should -Be 'Apply these 24 reviewed actions now?'
        ($scenes | Where-Object Name -eq 'github-repository-creation-confirmation').ExpectedText |
            Should -Be "Create GitHub repository 'example-org/sample-app' now?"
        ($scenes | Where-Object Name -eq 'github-shared-history-confirmation').ExpectedText |
            Should -Be "Reset shared workflow repository 'example-org/ALM4Dataverse' to 'v1.34.0' now?"
        ($scenes | Where-Object Name -eq 'azdo-project-creation-confirmation').ExpectedText |
            Should -Be "Create Azure DevOps project 'Contoso ALM' in 'example-org' now?"
        ($scenes | Where-Object Name -eq 'azdo-repository-creation-confirmation').ExpectedText |
            Should -Be "Create Azure Repos repository 'Contoso ALM/contoso-dataverse' now?"
        ($scenes | Where-Object Name -eq 'azdo-shared-repository-creation-confirmation').ExpectedText |
            Should -Be "Create shared repository 'ALM4Dataverse' in project 'Contoso ALM' now?"
        ($scenes | Where-Object Name -eq 'azdo-shared-history-confirmation').ExpectedText |
            Should -Be "Reset Azure DevOps shared repository 'ALM4Dataverse' to 'v1.34.0' now?"
        $scenes.Name | Should -Contain 'preview-dataverse-access-warning'
        ($scenes | Where-Object Name -eq 'preview-dataverse-access-warning').ExpectedText |
            Should -Be 'Warning: could not check Dataverse access'
        ($scenes | Where-Object Name -eq 'setup-change-side-by-side-diff').ExpectedText |
            Should -Be 'Up/Down=scroll'
    }

    It 'resolves a scene case-insensitively and rejects an unknown scene' {
        (Resolve-CaptureScene -SceneName 'BRANCH-STRATEGY').Name | Should -Be 'branch-strategy'
        { Resolve-CaptureScene -SceneName 'not-a-scene' } | Should -Throw '*Unknown screenshot scene*'
    }

    It 'captures the real module location prompt rather than an unsupported source prompt' {
        $scene = Resolve-CaptureScene -SceneName 'module-location-editor'
        $scene.Interactions[0].WaitForText | Should -Be 'Module type'
        $scene.WebActions[0].clickText | Should -Be 'Bicep'
        $scene.WebWaitText | Should -Be 'Module location'
        { Resolve-CaptureScene -SceneName 'module-source-editor' } | Should -Throw '*Unknown screenshot scene*'
        $harness = Get-CaptureHarness -RepositoryRoot '/repo' -Provider 'common' -SceneName 'module-location-editor'
        $harness | Should -Match "(?s)'module-location-editor' \{\s*Read-SetupModuleEntry"
    }

    It 'keeps special input atomic and splits typed text into characters' {
        $arrowAndEnter = @(Get-CaptureInputAction -InputText "$([char]27)[B`r")
        $arrowAndEnter.Count | Should -Be 2
        $arrowAndEnter[0].InputText | Should -Be "$([char]27)[B"
        $arrowAndEnter[0].IsTypingCharacter | Should -BeFalse
        $arrowAndEnter[1].InputText | Should -Be "`r"
        $arrowAndEnter[1].IsTypingCharacter | Should -BeFalse

        $choice = @(Get-CaptureInputAction -InputText "y`r")
        $choice.Count | Should -Be 2
        $choice[0].InputText | Should -Be 'y'
        $choice[0].IsTypingCharacter | Should -BeTrue
        $choice[1].IsTypingCharacter | Should -BeFalse

        $repositoryNameInput = "contoso-dataverse`r"
        $repositoryName = @(Get-CaptureInputAction -InputText $repositoryNameInput)
        $repositoryName.Count | Should -Be $repositoryNameInput.Length
        ($repositoryName.InputText -join '') | Should -Be $repositoryNameInput
        @($repositoryName | Where-Object IsTypingCharacter).Count |
            Should -Be ($repositoryNameInput.Length - 1)
    }

    It 'uses an explicit monospaced font for each supported platform' {
        Get-CaptureFontFamily -Platform 'Windows' | Should -Be 'Consolas'
        Get-CaptureFontFamily -Platform 'Linux' | Should -Be 'Noto Sans Mono'
        Get-CaptureFontFamily -Platform 'macOS' | Should -Be 'Menlo'
    }

    It 'uses platform-specific package caches' {
        (Get-CaptureCacheRoot -Platform 'Linux') |
            Should -Be (Join-Path $HOME '.cache/alm4dataverse/setup-screenshot-capture')
        (Split-Path (Get-CaptureCacheRoot -Platform 'Windows') -Leaf) |
            Should -Be 'SetupScreenshotCapture'
    }

    It 'selects native NuGet dependencies for each supported platform' {
        $windowsPackages = @(Get-CapturePackageSpecification -Platform 'Windows')
        $linuxPackages = @(Get-CapturePackageSpecification -Platform 'Linux')
        $macPackages = @(Get-CapturePackageSpecification -Platform 'macOS')

        $windowsPackages.Id | Should -Contain 'HarfBuzzSharp.NativeAssets.Win32'
        $windowsPackages.Id | Should -Contain 'SkiaSharp.NativeAssets.Win32'
        $linuxPackages.Id | Should -Contain 'HarfBuzzSharp.NativeAssets.Linux'
        $linuxPackages.Id | Should -Contain 'SkiaSharp.NativeAssets.Linux'
        $macPackages.Id | Should -Contain 'HarfBuzzSharp.NativeAssets.macOS'
        $macPackages.Id | Should -Contain 'SkiaSharp.NativeAssets.macOS'
    }

    It 'selects one executable when PowerShell is discoverable in several PATH locations' {
        Mock Get-Command {
            @(
                [pscustomobject]@{ Source = '/first/pwsh'; Name = 'pwsh'; CommandType = 'Application' },
                [pscustomobject]@{ Source = '/second/pwsh'; Name = 'pwsh'; CommandType = 'Application' }
            )
        } -ParameterFilter { $Name -eq 'pwsh' }

        Get-CapturePowerShellExecutable | Should -Be '/first/pwsh'
    }

    It 'starts the selected PowerShell executable with the generated harness in a PTY' {
        Mock Get-CaptureType { [SetupScreenshotFakePtyOptions] } -ParameterFilter {
            $TypeName -eq 'Terminal.Pty.PtyOptions'
        }
        $terminal = [SetupScreenshotFakeTerminalControl]::new()
        $scene = (Resolve-CaptureScene -SceneName 'branch-strategy')[0]

        Connect-CaptureTerminal -Terminal $terminal -Scene $scene -RepositoryRoot $repositoryRoot

        $terminal.Options.Command | Should -Be (Get-CapturePowerShellExecutable)
        # The harness is passed by file when it exceeds the Windows command-line limit.
        $harnessText = if ($terminal.Options.Arguments -contains '-File') {
            Get-Content -LiteralPath $terminal.Options.Arguments[-1] -Raw
        }
        else {
            $terminal.Options.Arguments | Should -Contain '-Command'
            $terminal.Options.Arguments[-1]
        }
        $harnessText | Should -Match 'Select-BranchEnvironmentMapping'
        if ($terminal.Options.Arguments -contains '-File') { Remove-Item -LiteralPath $terminal.Options.Arguments[-1] -Force }
        $terminal.Options.WorkingDirectory | Should -Be $repositoryRoot
        $terminal.Options.Environment['TERM'] | Should -Be 'xterm-256color'
        $terminal.StartupInput | Should -BeNullOrEmpty
    }

    It 'escapes repository paths as PowerShell string literals' {
        ConvertTo-PowerShellLiteral -Value "C:\setup's files" | Should -Be "'C:\setup''s files'"
    }

    It 'parses the generated setup harness' {
        $harness = Get-CaptureHarness -RepositoryRoot "C:\repo\quoted's path" -Provider 'github' -SceneName 'branch-strategy'
        $tokens = $null
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseInput($harness, [ref]$tokens, [ref]$parseErrors) | Out-Null

        $parseErrors.Count | Should -Be 0
        $harness.Contains("C:\repo\quoted''s path") | Should -BeTrue
        $harness.Contains("'branch-strategy'") | Should -BeTrue
        $harness | Should -Match 'docs/setup/automated-setup.md'

        $azdoHarness = Get-CaptureHarness -RepositoryRoot 'C:\repo' -Provider 'azdo' -SceneName 'branch-strategy'
        $azdoHarness | Should -Match 'docs/setup/automated-setup.md'
    }

    It 'finds packages already available in the global NuGet cache' {
        $globalPackageRoot = Join-Path $TestDrive 'global-packages'
        $packageDirectory = Join-Path $globalPackageRoot 'sample.package/1.2.3'
        New-Item -Path $packageDirectory -ItemType Directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $packageDirectory 'Sample.Package.nuspec') -Value '<package />'

        Get-NuGetPackageDirectory `
            -Id 'Sample.Package' `
            -Version '1.2.3' `
            -PackageCacheRoot (Join-Path $TestDrive 'download-cache') `
            -GlobalPackageRoot $globalPackageRoot |
            Should -Be $packageDirectory
    }

    It 'uses and falls back from the NuGet global package override' {
        $originalPackageRoot = $env:NUGET_PACKAGES
        try {
            $env:NUGET_PACKAGES = $TestDrive
            Get-CaptureGlobalNuGetPackagesRoot | Should -Be $TestDrive

            Remove-Item Env:NUGET_PACKAGES -ErrorAction SilentlyContinue
            Get-CaptureGlobalNuGetPackagesRoot | Should -Be (Join-Path $HOME '.nuget/packages')
        }
        finally {
            if ($null -eq $originalPackageRoot) {
                Remove-Item Env:NUGET_PACKAGES -ErrorAction SilentlyContinue
            }
            else {
                $env:NUGET_PACKAGES = $originalPackageRoot
            }
        }
    }

    It 'reports NuGet download failures without hiding the package identity' {
        Mock Invoke-WebRequest { throw 'Reserved test download failure' }

        {
            Get-NuGetPackageDirectory `
                -Id 'Missing.Package' `
                -Version '1.0.0' `
                -PackageCacheRoot (Join-Path $TestDrive 'package-download-failure') `
                -GlobalPackageRoot (Join-Path $TestDrive 'missing-global-cache')
        } | Should -Throw "*Could not download NuGet package 'Missing.Package' version '1.0.0'*"
    }

    It 'prefers the newest compatible managed package asset' {
        $packageDirectory = Join-Path $TestDrive 'managed-package'
        New-Item -Path (Join-Path $packageDirectory 'lib/netstandard2.0') -ItemType Directory -Force | Out-Null
        New-Item -Path (Join-Path $packageDirectory 'lib/net8.0') -ItemType Directory -Force | Out-Null

        Get-CaptureManagedAssetDirectory -PackageDirectory $packageDirectory |
            Should -Be (Join-Path $packageDirectory 'lib/net8.0')
    }

    It 'reports packages without managed libraries' {
        {
            Get-CaptureManagedAssetDirectory -PackageDirectory (Join-Path $TestDrive 'empty-managed-package')
        } | Should -Throw '*no compatible managed library assets*'
    }

    It 'selects platform-native assets and reports missing package assets' {
        $linuxPackageDirectory = Join-Path $TestDrive 'linux-native'
        New-Item -Path (Join-Path $linuxPackageDirectory 'runtimes/linux-x64/native') -ItemType Directory -Force | Out-Null
        Get-CaptureNativeAssetDirectory -PackageDirectory $linuxPackageDirectory -Platform 'Linux' -Architecture 'x64' |
            Should -Be (Join-Path $linuxPackageDirectory 'runtimes/linux-x64/native')

        { Get-CaptureNativeAssetDirectory -PackageDirectory $linuxPackageDirectory -Platform 'Windows' -Architecture 'x64' } |
            Should -Throw '*no native assets*'
    }

    It 'enforces the PowerShell and .NET versions required by the terminal package' {
        { Assert-CaptureRuntimePrerequisite -PowerShellVersion '7.5' -FrameworkDescription '.NET 9.0.0' } |
            Should -Throw '*requires PowerShell 7.6*'
        { Assert-CaptureRuntimePrerequisite -PowerShellVersion '7.6' -FrameworkDescription '.NET 9.0.0' } |
            Should -Throw '*requires .NET 10*'
        { Assert-CaptureRuntimePrerequisite -PowerShellVersion '7.6' -FrameworkDescription '.NET 10.0.0' } |
            Should -Not -Throw
    }

    It 'copies managed and native NuGet assets into the runtime directory' {
        $managedPackageDirectory = Join-Path $TestDrive 'packages/Demo.Managed/1.0.0'
        $nativePackageDirectory = Join-Path $TestDrive 'packages/Demo.Native/1.0.0'
        New-Item -Path (Join-Path $managedPackageDirectory 'lib/net10.0') -ItemType Directory -Force | Out-Null
        New-Item -Path (Join-Path $nativePackageDirectory 'runtimes/linux-x64/native') -ItemType Directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $managedPackageDirectory 'lib/net10.0/Demo.Managed.dll') -Value 'managed'
        Set-Content -LiteralPath (Join-Path $nativePackageDirectory 'runtimes/linux-x64/native/libDemoNative.so') -Value 'native'
        $script:fixturePackageDirectories = @{
            'Demo.Managed' = $managedPackageDirectory
            'Demo.Native' = $nativePackageDirectory
        }
        Mock Get-CapturePackageSpecification {
            @(
                [pscustomobject]@{ Id = 'Demo.Managed'; Version = '1.0.0'; Kind = 'Managed' },
                [pscustomobject]@{ Id = 'Demo.Native'; Version = '1.0.0'; Kind = 'Native' }
            )
        }
        Mock Get-NuGetPackageDirectory {
            param($Id)
            return $script:fixturePackageDirectories[$Id]
        }

        $runtimeDirectory = Join-Path $TestDrive 'runtime/linux/x64'
        $runtime = Install-CaptureRuntimeAsset `
            -CacheRoot (Join-Path $TestDrive 'cache') `
            -RuntimeDirectory $runtimeDirectory `
            -Platform 'Linux' `
            -Architecture 'x64' `
            -GlobalPackageRoot (Join-Path $TestDrive 'empty-global-cache')

        $runtime.ManagedAssemblyPaths | Should -Contain (Join-Path $runtimeDirectory 'Demo.Managed.dll')
        Test-Path -LiteralPath (Join-Path $runtimeDirectory 'libDemoNative.so') | Should -BeTrue
        $runtime.ConPtyLibraryPath | Should -BeNullOrEmpty
    }

    It 'lays out the matching ConPTY host files on Windows' {
        $ptyPackageDirectory = Join-Path $TestDrive 'packages/Terminal.Pty/0.4.7'
        $nativePackageDirectory = Join-Path $TestDrive 'packages/Demo.Native/1.0.0'
        New-Item -Path (Join-Path $ptyPackageDirectory 'lib/net10.0') -ItemType Directory -Force | Out-Null
        New-Item -Path (Join-Path $ptyPackageDirectory 'buildTransitive/conpty/x64') -ItemType Directory -Force | Out-Null
        New-Item -Path (Join-Path $nativePackageDirectory 'runtimes/win-x64/native') -ItemType Directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $ptyPackageDirectory 'lib/net10.0/Terminal.Pty.dll') -Value 'managed'
        Set-Content -LiteralPath (Join-Path $ptyPackageDirectory 'buildTransitive/conpty/x64/conpty.dll') -Value 'native'
        Set-Content -LiteralPath (Join-Path $ptyPackageDirectory 'buildTransitive/conpty/x64/OpenConsole.exe') -Value 'host'
        Set-Content -LiteralPath (Join-Path $nativePackageDirectory 'runtimes/win-x64/native/libDemoNative.dll') -Value 'native'
        $script:fixturePackageDirectories = @{
            'Terminal.Pty' = $ptyPackageDirectory
            'Demo.Native' = $nativePackageDirectory
        }
        Mock Get-CapturePackageSpecification {
            @(
                [pscustomobject]@{ Id = 'Terminal.Pty'; Version = '0.4.7'; Kind = 'Managed' },
                [pscustomobject]@{ Id = 'Demo.Native'; Version = '1.0.0'; Kind = 'Native' }
            )
        }
        Mock Get-NuGetPackageDirectory {
            param($Id)
            return $script:fixturePackageDirectories[$Id]
        }

        $runtimeDirectory = Join-Path $TestDrive 'runtime/windows/x64'
        $runtime = Install-CaptureRuntimeAsset `
            -CacheRoot (Join-Path $TestDrive 'cache') `
            -RuntimeDirectory $runtimeDirectory `
            -Platform 'Windows' `
            -Architecture 'x64' `
            -GlobalPackageRoot (Join-Path $TestDrive 'empty-global-cache')

        $runtime.ConPtyLibraryPath | Should -Be (Join-Path $runtimeDirectory 'conpty/x64/conpty.dll')
        Test-Path -LiteralPath $runtime.ConPtyLibraryPath | Should -BeTrue
        Test-Path -LiteralPath (Join-Path (Split-Path $runtime.ConPtyLibraryPath) 'OpenConsole.exe') | Should -BeTrue
    }

    It 'waits for terminal output and returns the visible screen' {
        $terminal = [pscustomobject]@{}
        $terminal | Add-Member -MemberType ScriptMethod -Name ReadScreenText -Value { @('Menu', 'Choose an environment') }
        Mock Invoke-CaptureDispatcherQueue {}

        Wait-ForTerminalText -Terminal $terminal -ExpectedText 'Choose an environment' -TimeoutSeconds 1 |
            Should -Match 'Choose an environment'
    }

    It 'filters terminal environment variables and provides color support' {
        $variableName = 'ALM4DATAVERSE_CAPTURE_TEST_VALUE'
        $previousValue = [System.Environment]::GetEnvironmentVariable($variableName)
        try {
            [System.Environment]::SetEnvironmentVariable($variableName, 'reserved example')
            $environment = Get-CaptureTerminalEnvironment

            $environment['TERM'] | Should -Be 'xterm-256color'
            $environment['COLORTERM'] | Should -Be 'truecolor'
            $environment.ContainsKey($variableName) | Should -BeFalse
        }
        finally {
            [System.Environment]::SetEnvironmentVariable($variableName, $previousValue)
        }
    }

    It 'resolves types from loaded assemblies and reports missing types' {
        (Get-CaptureType -TypeName 'System.String') | Should -Be ([string])
        { Get-CaptureType -TypeName 'Missing.CaptureType' } | Should -Throw '*was not loaded*'
    }

    It 'sends scene interactions and saves one rendered frame' {
        $terminal = [pscustomobject]@{ SentText = [System.Collections.Generic.List[string]]::new(); ScreenVersion = 0 }
        $terminal | Add-Member -MemberType ScriptMethod -Name SendText -Value {
            param($Value)
            $this.SentText.Add($Value)
            return $true
        }
        $terminal | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
        $window = [pscustomobject]@{}
        $window | Add-Member -MemberType ScriptMethod -Name Close -Value {}
        $script:fakeCaptureWindow = [pscustomobject]@{ Terminal = $terminal; Window = $window }
        Mock Open-CaptureTerminalWindow { $script:fakeCaptureWindow }
        Mock Connect-CaptureTerminal {}
        Mock Wait-ForTerminalText { "$ExpectedText`nvisible terminal screen" }
        Mock Invoke-CaptureDispatcherQueue {}
        Mock Invoke-CaptureRenderTick {}
        Mock Save-CaptureFrame {}
        Mock Start-Sleep {}

        $scene = Resolve-CaptureScene -SceneName 'branch-name'
        Invoke-CaptureScene `
            -Scene $scene[0] `
            -RepositoryRoot $repositoryRoot `
            -OutputPath (Join-Path $TestDrive 'branch-name.png') `
            -FontFamilyName 'Noto Sans Mono'

        $terminal.SentText.Count | Should -Be 1
        $terminal.SentText[0] | Should -Be "`r"
        Should -Invoke Save-CaptureFrame -Times 1
        Should -Invoke Connect-CaptureTerminal -Times 1
        Should -Invoke Wait-ForTerminalText -Times 1 -Exactly -ParameterFilter {
            $ExpectedText -eq 'Branch name'
        }
        Should -Invoke Wait-ForTerminalText -Times 1 -Exactly -ParameterFilter {
            $ExpectedText -eq 'F1 for help'
        }
    }

    It 'counts console content rows above the prompt status bar' {
        Get-CaptureConsoleContentRowCount -Lines @('Title', 'content', '', 'Ctrl+C=exit') | Should -Be 2
        Get-CaptureConsoleContentRowCount -Lines @('Title', 'content', '') | Should -Be 2
        Get-CaptureConsoleContentRowCount -Lines @() | Should -Be 0
    }

    It 'captures a full-height scene once and crops it to the measured content' {
        $script:capturedHeight = 0
        $script:capturedContentRows = 0
        Mock Invoke-CaptureScene {
            $script:capturedHeight = [int]$Height
            $MeasureContentRows | Should -BeTrue
            return 12
        }
        Mock Save-CaptureConsoleFullHeightFrame {
            $script:capturedContentRows = [int]$ContentRows
        }
        $scene = [pscustomobject]@{ Name = 'example'; Rows = 32 }

        Invoke-CaptureFullHeightScene `
            -Scene $scene `
            -RepositoryRoot $repositoryRoot `
            -OutputPath (Join-Path $TestDrive 'example.png') `
            -FontFamilyName 'Noto Sans Mono' `
            -LineHeight 28

        $script:capturedHeight | Should -Be (300 * 28)
        $script:capturedContentRows | Should -Be 12
    }

    It 'rejects a full-height scene whose content fills the preflight terminal' {
        Mock Invoke-CaptureScene { return 300 }
        $scene = [pscustomobject]@{ Name = 'example'; Rows = 32 }

        {
            Invoke-CaptureFullHeightScene `
                -Scene $scene `
                -RepositoryRoot $repositoryRoot `
                -OutputPath (Join-Path $TestDrive 'example.png') `
                -FontFamilyName 'Noto Sans Mono' `
                -LineHeight 28
        } | Should -Throw '*increase the preflight height*'
    }

    It 'runs capture processes and reports non-zero exit codes' {
        $powerShellExecutable = Get-CapturePowerShellExecutable
        Invoke-CaptureProcess `
            -ExecutablePath $powerShellExecutable `
            -Arguments @('-NoLogo', '-NoProfile', '-Command', 'Write-Output capture-test') `
            -WorkingDirectory $TestDrive `
            -Operation 'process test'

        {
            Invoke-CaptureProcess `
                -ExecutablePath $powerShellExecutable `
                -Arguments @('-NoLogo', '-NoProfile', '-Command', 'Write-Error capture-test; exit 7') `
                -WorkingDirectory $TestDrive `
                -Operation 'failure test'
        } | Should -Throw '*exit code 7*'
    }

    It 'captures Azure DevOps deployment selection and target-name prompts' {
        $selectionScene = Get-CaptureScene | Where-Object Name -eq 'azdo-deployment-environment-selection'
        @($selectionScene.Interactions).Count | Should -Be 0
        $selectionScene.ExpectedText | Should -Be 'Contoso Test'

        $shortNameScene = Get-CaptureScene | Where-Object Name -eq 'azdo-deployment-short-name'
        $shortNameScene.ExpectedText | Should -Be 'Enter a short name for this environment >'
        $githubShortNameScene = Get-CaptureScene | Where-Object Name -eq 'deployment-short-name'
        $githubShortNameScene.ExpectedText | Should -Be 'Enter a short name for this environment >'
        @($shortNameScene.Interactions).Count | Should -Be 0
    }

    It 'captures the advanced solution settings surface' {
        $advancedScene = Get-CaptureScene | Where-Object Name -eq 'solution-advanced-settings'
        @($advancedScene.Interactions).Count | Should -Be 2
        @($advancedScene.WebActions).Count | Should -Be 2
        $advancedScene.ExpectedText | Should -Be 'Deploy unmanaged package'
        $advancedScene.WebWaitText | Should -Be "Advanced settings for 'Contoso Sales (contoso_sales)'"
        ($advancedScene.WebActions[1])['clickText'] | Should -Be 'Advanced settings'
    }

    It 'captures the unmanaged cleanup choices with Delete selected' {
        $cleanupScene = Get-CaptureScene | Where-Object Name -eq 'solution-unmanaged-cleanup'
        $cleanupScene.ExpectedText | Should -Be 'Remove stale components from the solution only'
        $cleanupScene.WebWaitText | Should -Be "Unmanaged cleanup mode for 'Contoso Sales (contoso_sales)'"
        $cleanupScene.WebActions[2].clickText | Should -Be 'Unmanaged cleanup'
    }

    It 'captures the shipped Solution Checker reset value from the rendered form' {
        $resetScene = Get-CaptureScene | Where-Object Name -eq 'solution-checker-reset'
        ($resetScene.WebActions[0])['clickText'] | Should -Be 'Reset to shipped defaults'
        $resetScene.WebWaitText | Should -Be 'Critical (default)'
    }

    It 'captures the SharePoint settings table and template-set form' {
        $editorScene = Get-CaptureScene | Where-Object Name -eq 'sharepoint-pnp-editor'
        $editorScene.ExpectedText | Should -Be 'Default site setting'
        $editorScene.WebWaitText | Should -Be 'Default site setting'

        $setNameScene = Get-CaptureScene | Where-Object Name -eq 'sharepoint-pnp-set-name'
        $setNameScene.ExpectedText | Should -Be 'Template set name'
        $setNameScene.Interactions[0].WaitForText | Should -Be "Edit template set 'core-site'"
        $setNameScene.WebActions[2].clickText | Should -Be 'Name'
        $setNameScene.WebWaitText | Should -Be 'Template set name'

        $setScene = Get-CaptureScene | Where-Object Name -eq 'sharepoint-pnp-set'
        $setScene.Interactions[0].WaitForText | Should -Be "Edit template set 'core-site'"
        $setScene.WebActions[2].clickText | Should -Be 'Repository path'
        $setScene.WebWaitText | Should -Be "Repository path for 'core-site'"
    }

    It 'waits for the console to stop redrawing before it saves a picture' {
        $script:capturePolls = 0
        $terminal = [pscustomobject]@{ ScreenVersion = 0 }
        Mock Start-Sleep { }
        Mock Invoke-CaptureDispatcherQueue {
            $script:capturePolls++
            if ($script:capturePolls -le 5) { $terminal.ScreenVersion++ }
        }

        Wait-ForCaptureTerminalSettled -Terminal $terminal -QuietPolls 3
        $script:capturePolls | Should -Be 8

        Test-CaptureTerminalStatusBar -Lines @('Title', 'Enter=select  -  Ctrl+C=exit') | Should -BeTrue
        Test-CaptureTerminalStatusBar -Lines @('Setup completed', '') | Should -BeFalse

        $menuHelp = 'Up/Down=move  -  Ctrl+C=exit'
        Test-CaptureTerminalPromptReady -Lines @('Guidance', $menuHelp) | Should -BeFalse
        Test-CaptureTerminalPromptReady -Lines @('Guidance', '  > First option', $menuHelp) | Should -BeTrue
        Test-CaptureTerminalPromptReady -Lines @('Guidance', 'Y/N=choose  -  Ctrl+C=exit') | Should -BeFalse
        Test-CaptureTerminalPromptReady -Lines @('Continue? > [y/n] (n):', 'Y/N=choose  -  Ctrl+C=exit') | Should -BeTrue
        Test-CaptureTerminalPromptReady -Lines @('Folder > (src):', 'Enter=confirm  -  Ctrl+C=exit') | Should -BeTrue
    }

    It 'selects a console menu item by its label after the menu has grown' {
        $terminal = [pscustomobject]@{
            Items    = @('Add a data entry', 'New item', 'Advanced settings - max parallel data jobs: 4', 'Done')
            Index    = 0
            Selected = $null
            ScreenVersion = 0
        }
        $terminal | Add-Member -MemberType ScriptMethod -Name ReadScreenText -Value {
            for ($i = 0; $i -lt $this.Items.Count; $i++) {
                "| $(if ($i -eq $this.Index) { '>' } else { ' ' }) $($this.Items[$i])"
            }
        }
        $terminal | Add-Member -MemberType ScriptMethod -Name SendText -Value {
            param($text)
            $this.ScreenVersion++
            if ($text -eq "`r") { $this.Selected = $this.Items[$this.Index] }
            elseif ($this.Index -lt ($this.Items.Count - 1)) { $this.Index++ }
            return $true
        }
        Mock Invoke-CaptureDispatcherQueue { }
        Mock Start-Sleep { }

        Select-CaptureTerminalMenuItem -Terminal $terminal -Text 'Max parallel data jobs'
        $terminal.Selected | Should -Be 'Advanced settings - max parallel data jobs: 4'

        { Select-CaptureTerminalMenuItem -Terminal $terminal -Text 'Missing item' -MaximumMoves 5 } |
            Should -Throw "*'Missing item' was not found*"
    }

    It 'opens the component mapping editor from the integrated component table' {
        $scene = Get-CaptureScene | Where-Object Name -eq 'component-mapping-edit'

        $scene.Interactions[0].WaitForText | Should -Be 'Available and configured components'
        $scene.Interactions[0].SelectText | Should -Be 'webresources/contoso'
    }

    It 'captures the warning suppression editor with a seeded entry' {
        $scene = Get-CaptureScene | Where-Object Name -eq 'warning-suppressions-editor'

        $scene.ExpectedText | Should -Be 'Add a warning suppression'
        $scene.WebActions[0].clickText | Should -Be 'Warning suppressions'
        $scene.WebWaitText | Should -Be 'Configuration warning suppressions'
        foreach ($name in @('warning-suppression-actions', 'warning-suppression-edit', 'warning-suppression-add', 'warning-error-actions', 'warning-error-add')) {
            $extra = Get-CaptureScene | Where-Object Name -eq $name
            $extra.BodyName | Should -Be 'warning-suppressions-editor'
            $extra.WebWaitText | Should -Not -BeNullOrEmpty
        }
    }

    It 'captures the static analysis editor and its npm ecosystem editor' {
        $mainScene = Get-CaptureScene | Where-Object Name -eq 'static-analysis-editor'
        $mainScene.ExpectedText | Should -Be 'Excluded project folders'
        $mainScene.WebActions[0].clickText | Should -Be 'Static analysis'
        $mainScene.WebWaitText | Should -Be 'Configure static analysis'

        $npmScene = Get-CaptureScene | Where-Object Name -eq 'static-analysis-npm-editor'
        $npmScene.ExpectedText | Should -Be 'Additional ESLint config files'
        $npmScene.WebActions[0].clickText | Should -Be 'JavaScript and TypeScript checks'
        $npmScene.WebWaitText | Should -Be 'Configure JavaScript and TypeScript (npm) checks'
    }

    It 'opens data scheduling from the integrated data-entry menu' {
        $scenes = @(Get-CaptureScene | Where-Object Name -in @('data-advanced-settings', 'data-advanced-max-parallel'))

        foreach ($scene in $scenes) {
            $scene.Interactions[0].WaitForText | Should -Be 'Add a data entry'
            $scene.Interactions[0].SelectText | Should -Be 'max parallel data jobs'
        }
        $scenes[1].Interactions[1].WaitForText | Should -Be 'Data scheduling settings'
        $scenes[1].Interactions[1].Input | Should -Be "`r"
    }

    It 'opens BUILD validation directly from the selected tree row in console scenes' {
        $scenes = @(Get-CaptureScene | Where-Object Name -in @('github-build-validation', 'azdo-build-validation'))
        $arrowDown = "$([char]27)[B"
        foreach ($scene in $scenes) {
            $scene.Interactions[0].WaitForText | Should -Be 'Add a branch mapping'
            $scene.Interactions[0].Input | Should -Be "$arrowDown$arrowDown`r"
            $scene.Interactions[1].WaitForText | Should -Be "Enable Dataverse deployment validation during BUILD for branch 'main'"
        }
    }

    It 'opens the data-entry editor by selecting its configured table row' {
        $scene = Get-CaptureScene | Where-Object Name -eq 'data-entry-edit'
        $scene.WebActions[1].waitText | Should -Be 'Configure configuration data'
        $scene.WebActions[2].clickText | Should -Be 'categories'
        $scene.WebActions[4].clickText | Should -Be 'Edit entry'
        $scene.WebWaitText | Should -Be 'Configure data entry'
    }

    It 'runs scene listing without installing or loading the capture runtime' {
        $listedScenes = @(& (Join-Path $repositoryRoot 'tools/SetupScreenshotCapture/Capture-SetupScreenshots.ps1') -ListScenes)

        $listedScenes | Should -Contain 'branch-mapping'
        $listedScenes | Should -Contain 'dataverse-runtime-values-menu'
        $listedScenes | Should -Contain 'dataverse-runtime-values-editor'
        $listedScenes | Should -Contain 'environment-detail-menu'
        $listedScenes | Should -Contain 'power-platform-environment-selection'
        $listedScenes | Should -Contain 'assets-and-hooks-step'
        $listedScenes | Should -Contain 'warning-suppressions-editor'
        $listedScenes | Should -Contain 'warning-suppression-add'
        $listedScenes | Should -Contain 'static-analysis-editor'
        $listedScenes | Should -Contain 'static-analysis-npm-editor'
        $listedScenes | Should -Contain 'deployment-assurance-step'
        $listedScenes | Should -Contain 'deployment-assurance-editor'
        $listedScenes | Should -Contain 'dataverse-requirement-step'
        $listedScenes | Should -Contain 'dataverse-requirement-editor'
        $listedScenes | Should -Contain 'dataverse-requirement-prompt'
        $listedScenes | Should -Contain 'playwright-tests-step'
        $listedScenes | Should -Contain 'playwright-tests-editor'
        $listedScenes | Should -Contain 'playwright-tests-account-values'
        $listedScenes | Should -Contain 'playwright-tests-account-test'
        $listedScenes | Should -Contain 'playwright-tests-account-slot'
        $listedScenes | Should -Contain 'assets-and-hooks-menu'
        $listedScenes | Should -Contain 'setup-mode-choice'
        $listedScenes | Should -Contain 'fabric-step'
        $listedScenes | Should -Contain 'fabric-editor'
        $listedScenes | Should -Contain 'fabric-workspace'
        $listedScenes | Should -Contain 'fabric-add-workspace'
        $listedScenes | Should -Contain 'fabric-workspace-name'
        $listedScenes | Should -Contain 'github-dashboard'
        $listedScenes | Should -Contain 'github-dashboard-builds'
        $listedScenes | Should -Contain 'github-dashboard-builds-expanded'
        $listedScenes | Should -Contain 'dashboard-warning-review'
        $listedScenes | Should -Contain 'dashboard-warning-suppress'
        $listedScenes | Should -Contain 'azdo-authentication'
        $listedScenes | Should -Contain 'azdo-project-selection'
        $listedScenes | Should -Contain 'azdo-main-repository-selection'
        $listedScenes | Should -Contain 'azdo-shared-repository-selection'
        $listedScenes | Should -Contain 'gitlab-setup-overview'
        $listedScenes | Should -Contain 'gitlab-branch-editor'
        $listedScenes | Should -Contain 'gitlab-environment-credentials'
        $listedScenes | Should -Contain 'gitlab-deployment-strategy'
        $listedScenes | Should -Contain 'gitlab-solutions-editor'
        $listedScenes | Should -Contain 'gitlab-deployment-environment-editor'
        $listedScenes | Should -Contain 'gitlab-deployment-environment-form'
        $listedScenes | Should -Contain 'gitlab-solution-form'
        $listedScenes | Should -Contain 'gitlab-authentication-picker'
        $listedScenes | Should -Contain 'gitlab-promotion-picker'
        $listedScenes | Should -Contain 'gitlab-project-selection'
        $listedScenes | Should -Contain 'gitlab-branch-remove-confirmation'
        $listedScenes | Should -Contain 'gitlab-project-create-confirmation'
        $listedScenes | Should -Contain 'gitlab-setup-change-review'
        $listedScenes | Should -Contain 'azdo-apply-changes'
        $listedScenes | Should -Contain 'github-menu-new-repository'
        $listedScenes | Should -Contain 'azdo-menu-existing-repository'
        $listedScenes | Should -Contain 'github-menu-unavailable-shared-repository'
        $listedScenes | Should -Contain 'azdo-menu-unavailable-shared-repository'
        $listedScenes | Should -Contain 'github-build-validation'
        $listedScenes | Should -Contain 'azdo-build-validation'
        $listedScenes | Should -Contain 'github-setup-change-review'
        $listedScenes | Should -Contain 'azdo-setup-change-review'
        $listedScenes | Should -Contain 'github-setup-change-action-detail'
        $listedScenes | Should -Contain 'azdo-setup-change-action-detail'
        $listedScenes | Should -Contain 'azdo-variable-group-seed-action-detail'
        $listedScenes | Should -Contain 'setup-change-side-by-side-diff'
        $listedScenes | Should -Contain 'azdo-extension-mode'
        $listedScenes | Should -Contain 'azdo-shared-repository-update'
        $listedScenes | Should -Contain 'github-shared-repository-update'
        $listedScenes | Should -Contain 'github-authentication'
        $listedScenes | Should -Contain 'github-application-repository'
        $listedScenes | Should -Contain 'github-shared-workflow-repository'
        $listedScenes | Should -Contain 'github-shared-workflow-repository-existing'
        $listedScenes | Should -Contain 'solutions-dev-environment'
        $listedScenes | Should -Contain 'solutions-add-solution'
        $listedScenes | Should -Contain 'github-solutions-discovery-branch'
        $listedScenes | Should -Contain 'azdo-solutions-discovery-branch'
        $listedScenes | Should -Contain 'solutions-configuration'
        $listedScenes | Should -Contain 'd365-apps-source-branch'
        $listedScenes | Should -Contain 'azdo-d365-apps-source-branch'
        $listedScenes | Should -Contain 'd365-apps-configuration'
        $listedScenes | Should -Contain 'azdo-d365-apps-configuration'
        $listedScenes | Should -Contain 'd365-apps-add-app'
        $listedScenes | Should -Contain 'd365-apps-app-actions'
        $listedScenes | Should -Contain 'solutions-main-menu'
        $listedScenes | Should -Contain 'solution-actions-menu'
        $listedScenes | Should -Contain 'solution-advanced-settings'
        $listedScenes | Should -Contain 'solution-deploy-mode'
        $listedScenes | Should -Contain 'solution-service-account-menu'
        $listedScenes | Should -Contain 'solution-service-account'
        $listedScenes | Should -Contain 'solution-code-app-paths-menu'
        $listedScenes | Should -Contain 'solution-code-app-paths'
        $listedScenes | Should -Contain 'solution-code-app-publish-method'
        $listedScenes | Should -Contain 'solution-check-override'
        $listedScenes | Should -Contain 'solution-checker-configuration'
        $listedScenes | Should -Contain 'solution-checker-global-menu'
        $listedScenes | Should -Contain 'solution-checker-excluded-files-prompt'
        $listedScenes | Should -Contain 'solution-checker-rule-overrides-prompt'
        $listedScenes | Should -Contain 'solution-checker-solution-menu'
        $listedScenes | Should -Contain 'github-oidc-identity'
        $listedScenes | Should -Contain 'github-advanced-settings'
        $listedScenes | Should -Contain 'module-advanced-menu'
        $listedScenes | Should -Contain 'azdo-advanced-settings'
        $listedScenes | Should -Contain 'runtime-dependency-pac-cli'
        $listedScenes | Should -Contain 'runtime-dependency-node'
        $listedScenes | Should -Contain 'runtime-dependency-modules'
        $listedScenes | Should -Contain 'runtime-dependency-nuget'
        $listedScenes | Should -Contain 'build-export-tuning-editor'
        $listedScenes | Should -Contain 'data-configuration'
        $listedScenes | Should -Contain 'data-entry-add'
        $listedScenes | Should -Contain 'data-entry-edit'
        $listedScenes | Should -Contain 'data-entry-deletion'
        $listedScenes | Should -Contain 'data-entry-fetchxml'
        $listedScenes | Should -Contain 'data-entry-fetchxml-error'
        $listedScenes | Should -Contain 'data-entry-text'
        $listedScenes | Should -Contain 'data-entry-menu'
        $listedScenes | Should -Contain 'github-apply-changes'
        $listedScenes | Should -Contain 'github-manual-instructions'
        $listedScenes | Should -Contain 'azdo-manual-instructions'
        $listedScenes | Should -Contain 'azdo-validation-wrong-federated-credential'
        $listedScenes | Should -Contain 'validation-missing-credentials'
        $listedScenes | Should -Contain 'validation-missing-dataverse-permission'
        $listedScenes | Should -Contain 'validation-wrong-federated-subject'
        $listedScenes | Should -Contain 'azdo-validation-wrong-federated-subject'
    }
}
