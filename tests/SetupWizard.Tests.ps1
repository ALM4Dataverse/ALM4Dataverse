BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'setup/common/runner-configuration.ps1')
    . (Join-Path $repoRoot 'tests/helpers/SetupTestHelpers.ps1')
    function Get-VSTeamServiceEndpoint {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester mock command signature.')]
        [CmdletBinding()]
        param($ProjectName)
    }

    $runnerTokens = $null
    $runnerParseErrors = $null
    $runnerAst = [System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $repoRoot 'setup/common/runner-configuration.ps1'),
        [ref]$runnerTokens,
        [ref]$runnerParseErrors)
    foreach ($definition in $runnerAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
    }
    # Every setup suite installs the same fake Spectre types, so a suite cannot change
    # which members another suite sees when both run in one process.
    . (Join-Path $PSScriptRoot 'helpers/SpectreTestTypes.ps1')
    Add-TestSpectreType
}

Describe '<Provider> branch-aware setup orchestration' -ForEach @(
    @{ Provider = 'GitHub'; Source = 'setup-github.ps1'; Wizard = 'Invoke-GitHubBranchAwareSetup' }
    @{ Provider = 'Azure DevOps'; Source = 'setup-azdo.ps1'; Wizard = 'Invoke-AzDoBranchAwareSetup' }
) {
    BeforeAll {
        $runnerTokens = $null
        $runnerParseErrors = $null
        $runnerAst = [System.Management.Automation.Language.Parser]::ParseFile(
            (Join-Path $repoRoot 'setup/common/runner-configuration.ps1'),
            [ref]$runnerTokens,
            [ref]$runnerParseErrors)
        foreach ($definition in $runnerAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
        $ast = Get-SetupProviderAst -RepositoryRoot $repoRoot -EntryPoint $Source
        # Exercise orchestration functions without running installer startup and authentication.
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    BeforeEach {
        $script:credential = [pscustomobject]@{ ApplicationId = 'app'; TenantId = 'example.com'; AuthType = 'WIF' }
        $script:dev = [pscustomobject]@{ ShortName = 'Dev-main'; FriendlyName = 'Development'; Url = 'https://dev.example.com'; Credentials = $script:credential; ServiceAccountUPN = 'service@example.com' }
        $script:target = [pscustomobject]@{ ShortName = 'TEST'; FriendlyName = 'Test'; Url = 'https://test.example.com'; Credentials = $script:credential; ServiceAccountUPN = 'service@example.com' }
        $script:mappings = @([pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = $script:dev
            ExistingDevEnvironment = $script:dev
            Environments = @($script:target)
            BuildValidationEnabled = $false
            BuildValidationEnvironmentName = ''
            BuildValidationBaselineRelease = ''
            BuildValidationEnvironmentConfiguration = $null
            ExistingBuildValidationEnvironment = $null
        })
        $script:existingState = [pscustomobject]@{
            DevEnvironment = $script:dev
            DeploymentEnvironments = @($script:target)
            DeploymentBranchMappings = @([pscustomobject]@{ BranchName = 'main'; Environments = @($script:target); ExistingDevEnvironment = $script:dev })
            BranchStates = @([pscustomobject]@{
                BranchName = 'main'
                ExistingDevEnvironment = $script:dev
                DeploymentEnvironments = @($script:target)
                ExistingBuildValidationEnvironment = $null
                BuildValidationEnabled = $false
                BuildValidationEnvironmentName = ''
                BuildValidationBaselineRelease = ''
            })
            BuildValidationEnabled = $false
            BuildValidationEnvironmentName = ''
            ExistingBuildValidationEnvironment = $null
            RepositoryHasCommittedHead = $true
        }
        $script:validationEnabled = $false
        $script:capturePackageDeployerWarnings = $false
        $script:advancedPackageDeployerWarning = ''
        $script:nestedPackageDeployerRunnerWarning = ''
        $script:nestedPackageDeployerBuildWarning = ''
        Mock Write-Section {}
        # Branch protection lookups would call the provider; the orchestration tests do not need them.
        if (Get-Command -Name Test-GitHubBranchRequiresPullRequest -ErrorAction SilentlyContinue) { Mock Test-GitHubBranchRequiresPullRequest { $null } }
        if (Get-Command -Name Test-AzDoBranchRequiresPullRequest -ErrorAction SilentlyContinue) { Mock Test-AzDoBranchRequiresPullRequest { $null } }
        Mock Write-SetupGuidance {}
        Mock Show-KeyValueSummaryTable {
            if ($Heading -eq "Branch 'main'") {
                $script:previewBranchSummary = $Values
            }
        }
        Mock Show-BranchEnvironmentMappingTable {
            $script:previewBranchMappings = @($BranchMappings)
        }
        $script:previewEnvironments = @()
        Mock Show-EnvironmentConfigurationTable {
            $script:previewEnvironments = @($EnvironmentConfigurations)
        }
        Mock Show-SetupSolutionCheckerSettings {}
        Mock Show-SetupRuntimeDependencyTable {}
        Mock Show-SetupBuildExportTuningTable {}
        Mock Confirm-SetupReviewAction {}
        # The setup menu executes every step action; keep the checker editor from
        # waiting for terminal input while still exercising its wizard state updates.
        Mock Invoke-SetupSolutionCheckerSettingsEditor { $InitialSettings }
        Mock Invoke-SetupClassicPowerPagesSiteEditor {
            if ($script:classicSitesRemoved) { return [pscustomobject]@{ Site = @(); Changed = $true; Issues = @() } }
            [pscustomobject]@{ Site = @($Site); Changed = $false; Issues = @() }
        }
        Mock Invoke-SetupSharePointPnpEditor {
            [pscustomobject]@{ Configuration = $Configuration; Changed = $false; Issues = @() }
        }
        Mock Invoke-SetupDataverseRequirementEditor {
            if ($script:dataverseRequirementChanged) {
                return [pscustomobject]@{
                    Configuration = [pscustomobject]@{ RequiresDataverse = -not [bool]$Configuration.RequiresDataverse }
                    Changed       = $true
                    Issues        = @()
                }
            }
            [pscustomobject]@{ Configuration = $Configuration; Changed = $false; Issues = @() }
        }
        Mock Invoke-SetupCmrEditor {
            [pscustomobject]@{ Configuration = $Configuration; Changed = $false; Issues = @() }
        }
        Mock Invoke-SetupFabricEditor {
            [pscustomobject]@{ Configuration = $Configuration; Changed = $false; Issues = @() }
        }
        Mock Invoke-SetupPlaywrightTestEditor {
            [pscustomobject]@{ Configuration = $Configuration; Changed = $false }
        }
        Mock Invoke-SetupDeploymentAssuranceEditor {
            [pscustomobject]@{ Configuration = $Configuration; Changed = $false; Issues = @() }
        }
        Mock Show-SetupChangeReview {
            $script:reviewResourceChanges = @($ResourceChanges)
            $script:reviewResourceChangeNote = $ResourceChangeNote
            if ($SummaryAction) {
                & $SummaryAction
            }
        }
        Mock Invoke-WithErrorHandling { & $ScriptBlock }
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        # Pester 6.3 resolves the mocked command to the real command inside a mock
        # body, so this recursive test double is a local function rather than a Mock.
        function Invoke-SetupWizard {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Test double mirrors the wizard delegates and returns their pipeline output.')]
            [CmdletBinding()]
            param(
                [string]$Title,
                [array]$Steps,
                [scriptblock]$PreviewAction,
                [string]$PreviewActionName = 'Preview changes',
                [scriptblock]$ApplyAction,
                [string]$ApplyActionName = 'Apply changes',
                [string]$CancelActionName,
                [switch]$RequirePreview,
                [scriptblock]$ConfirmApplyAction,
                [scriptblock]$PreApplyAction,
                [switch]$IsNewRepository,
                [switch]$RequireSequentialSteps,
                [switch]$ReturnToCaller,
                [string]$HelpDocRelativePath,
                [string]$HelpRef
            )
            $null = @($Title, $PreviewActionName, $ApplyActionName, $CancelActionName, $RequirePreview,
                $ConfirmApplyAction, $PreApplyAction, $IsNewRepository, $RequireSequentialSteps,
                $HelpDocRelativePath, $HelpRef)
            $script:setupWizardCallCount++
            if ($ReturnToCaller) {
                $script:nestedWizardSteps = @($Steps)
                if ($script:capturePackageDeployerWarnings) {
                    $nestedRunnerStep = @($Steps | Where-Object { $_.Name -eq 'Configure job runners' })[0]
                    if ($null -ne $nestedRunnerStep -and @($nestedRunnerStep.PSObject.Properties.Name) -contains 'Warning') {
                        $script:nestedPackageDeployerRunnerWarning = @(& $nestedRunnerStep.Warning) -join ' '
                    }
                    $nestedBuildStep = @($Steps | Where-Object { $_.Name -eq 'Build concurrency, workarounds and version collision guard' })[0]
                    if ($null -ne $nestedBuildStep -and @($nestedBuildStep.PSObject.Properties.Name) -contains 'Warning') {
                        $script:nestedPackageDeployerBuildWarning = @(& $nestedBuildStep.Warning) -join ' '
                    }
                }
            }
            if ($ReturnToCaller -and $script:captureRunnerConfigurationSummary) {
                $runnerStep = $Steps | Where-Object Name -eq 'Configure job runners' | Select-Object -First 1
                if ($runnerStep) {
                    $script:runnerConfigurationSummary = & $runnerStep.Summary
                }
            }
            if ($null -eq $script:allSetupWizardSteps) {
                $script:allSetupWizardSteps = @($Steps | ForEach-Object { $_.Name })
            }
            else {
                $script:allSetupWizardSteps += @($Steps | ForEach-Object { $_.Name })
            }
            if (-not $ReturnToCaller) {
                $script:setupWizardSteps = @($Steps | ForEach-Object { $_.Name })
                $script:setupWizardPreviewAction = $PreviewAction
                $script:setupWizardStepByName = @{}
                $script:setupWizardStepSubItems = @{}
                $script:setupWizardStepSummary = @{}
                foreach ($setupStep in $Steps) {
                    $script:setupWizardStepByName[[string]$setupStep.Name] = $setupStep
                    $stepProperties = @($setupStep.PSObject.Properties.Name)
                    if ($stepProperties -contains 'SubItems') {
                        $script:setupWizardStepSubItems[[string]$setupStep.Name] = @(& $setupStep.SubItems)
                    }
                    if ($script:captureRuntimeRequirementWarning -and $setupStep.Name -eq 'Choose branches and environments') {
                        $script:runtimeRequirementWarning = @(& $setupStep.Warning) -join ' '
                    }
                    if ($script:capturePackageDeployerWarnings -and $setupStep.Name -eq 'Advanced') {
                        $script:advancedPackageDeployerWarning = @(& $setupStep.Warning) -join ' '
                    }
                    if ($stepProperties -contains 'Summary') {
                        $summaryValue = $setupStep.Summary
                        if ($summaryValue -is [scriptblock]) { $summaryValue = & $summaryValue }
                        $script:setupWizardStepSummary[[string]$setupStep.Name] = [string]$summaryValue
                    }
                }
            }
            foreach ($step in $Steps) {
                if ($step.Name -in @('Configure job runners', 'Configure Dynamics 365 apps', 'Security assignments')) {
                    continue
                }
                try {
                    & $step.Action | Out-Null
                }
                catch {
                    if ($ReturnToCaller -and (Test-IsSetupWizardBackException -Exception $_.Exception)) {
                        return $null
                    }
                    throw
                }
            }
            if ($PreviewAction) {
                & $PreviewAction | Out-Null
            }
            & $ApplyAction
        }
        Mock Select-BranchEnvironmentMapping {
            $branchMappings = @($script:mappings)
            $script:branchEditorCallbacks = [ordered]@{
                DevEnvironment = [bool]$EditDevEnvironmentScriptBlock
                DeploymentEnvironments = [bool]$EditDeploymentEnvironmentsScriptBlock
                BuildValidation = [bool]$EditBuildValidationScriptBlock
            }
            foreach ($mapping in $branchMappings) {
                $defaultBuildValidationProperties = [ordered]@{
                    BuildValidationEnabled = $false
                    BuildValidationEnvironmentName = ''
                    BuildValidationBaselineRelease = ''
                    BuildValidationEnvironmentConfiguration = $null
                    ExistingBuildValidationEnvironment = $null
                }
                foreach ($property in $defaultBuildValidationProperties.GetEnumerator()) {
                    if ($mapping.PSObject.Properties.Name -notcontains $property.Key) {
                        $mapping | Add-Member -NotePropertyName $property.Key -NotePropertyValue $property.Value
                    }
                }

                if ($EditBuildValidationScriptBlock) {
                    $buildValidationSettings = & $EditBuildValidationScriptBlock @($branchMappings) $mapping
                    [void](Set-BranchBuildValidationMapping -BranchMapping $mapping -BuildValidationSettings $buildValidationSettings)
                }
            }
            return $branchMappings
        }
        Mock Read-YesNo { $script:validationEnabled }
        Mock Read-TextWithDefault { $DefaultValue }
        Mock Select-FromMenu { 0 }
        Mock Invoke-SetupConfigurationSettingsEditor { $InitialSettings }
        $script:environmentValueSourceEditorDefaultBranch = $null
        Mock Invoke-SetupEnvironmentValueSourceEditor {
            $script:environmentValueSourceEditorDefaultBranch = $DefaultBranch
            $InitialSources
        }
        # Advanced dependency and tuning steps bind their editors before creating
        # closures. Return the current values so the setup menu never waits for
        # terminal input.
        $script:runtimeDependencyEdit = $false
        $script:buildExportTuningEdit = $false
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
            # SharedRuntimeDefaults.Tests.ps1 covers reading the selected shared repository.
            'Get-AzDoSharedRuntimeDependencyDefaults' = {
                param($RepositoryState, $OrganizationName, $ProjectName, $AccessToken)
                $null = @($OrganizationName, $ProjectName, $AccessToken)
                $script:sharedDefaultsReads += [string]$RepositoryState['Name']
                Get-SetupRuntimeDependencyDefaults
            }
            'Get-GitHubSharedRuntimeDependencyDefaults' = {
                param($RepositoryState, $TemplateRoot)
                $null = $TemplateRoot
                $script:sharedDefaultsReads += [string]$RepositoryState['Repository']
                Get-SetupRuntimeDependencyDefaults
            }
            'Invoke-SetupModuleEditor' = {
                [CmdletBinding()]
                param($Configuration, $RepositoryRoot, $RepositoryBranch, $InitialEditTarget, $HelpDocRelativePath, $HelpRef)
                $null = @($Configuration, $RepositoryRoot, $RepositoryBranch, $InitialEditTarget, $HelpDocRelativePath, $HelpRef)
                $false
            }
            'Invoke-SetupDeploymentOrderEditor' = {
                [CmdletBinding()]
                param($WizardState, $RepositoryRoot, $DataPath, $HelpDocRelativePath, $HelpRef)
                $null = @($RepositoryRoot, $DataPath, $HelpDocRelativePath, $HelpRef)
                [pscustomobject]@{ AssetsAndHooks = $WizardState.AssetsAndHooks; Changed = $false; AssetsAndHooksChanged = $false; Issues = @() }
            }
            'Invoke-SetupRuntimeDependencyEditor' = {
                [CmdletBinding()]
                param($Item, $Configuration, $Defaults, $HelpDocRelativePath, $HelpRef)
                $null = @($Item, $Defaults, $HelpDocRelativePath, $HelpRef)
                if ($script:runtimeDependencyEdit) {
                    $Configuration.NodeVersion = '22'
                }
                $Configuration
            }
            'Invoke-SetupBuildExportTuningEditor' = {
                [CmdletBinding()]
                param($Settings, $Scope, $HelpDocRelativePath, $HelpRef)
                $null = @($Scope, $HelpDocRelativePath, $HelpRef)
                $edited = [ordered]@{}
                foreach ($key in $Settings.Keys) {
                    $edited[$key] = $Settings[$key]
                }
                if ($script:buildExportTuningEdit) {
                    $edited['export.maxParallel'] = 6
                    $edited['build.versionCollisionGuard'] = $false
                }
                return $edited
            }
            'Invoke-SetupStaticAnalysisEditor' = {
                [CmdletBinding()]
                param($InitialConfiguration, $HelpDocRelativePath, $HelpRef)
                $null = @($HelpDocRelativePath, $HelpRef)
                return [pscustomobject]@{
                    Configuration = $InitialConfiguration
                    Changed       = $false
                    Issues        = @()
                }
            }
        }
        Mock Get-SetupDataverseTableList { @([pscustomobject]@{ LogicalName = 'contact'; DisplayName = 'Contact' }) }
        Mock Invoke-SetupDataConfigurationEditor {
            param($AvailableTables, $JobSettings)
            $script:dataAvailableTables = @($AvailableTables)
            $entries = if ($script:dataEditorChanged) { @(@{ tableName = 'contact' }) } else { @() }
            $editedJobSettings = if ($script:dataJobSettingsChanged) {
                Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 5 } }
            }
            else {
                $JobSettings
            }
            [pscustomobject]@{
                Entries            = @($entries)
                JobSettings        = $editedJobSettings
                EntriesChanged     = [bool]$script:dataEditorChanged
                JobSettingsChanged = [bool]$script:dataJobSettingsChanged
                Changed            = ([bool]$script:dataEditorChanged -or [bool]$script:dataJobSettingsChanged)
            }
        }
        Mock Invoke-SetupDeploymentAssetAndHookEditor {
            param($Configuration, $DataPath, $InitialEditTarget)
            $script:assetHookEditorCalls++
            $script:assetHookEditorDataPath = @($DataPath)
            $script:assetHookEditorTarget = $InitialEditTarget
            if ($script:assetsAndHooksEditorChanged) {
                $editedConfiguration = [pscustomobject]@{
                    Assets = @('scripts')
                    Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1') }
                }
                return [pscustomobject]@{ Configuration = $editedConfiguration; Changed = $true; Issues = @() }
            }
            return [pscustomobject]@{ Configuration = $Configuration; Changed = $false; Issues = @() }
        }
        Mock Select-BuildValidationBaselineEnvironment { '@TEST' }
        Mock Select-DataverseEnvironment { [pscustomobject]@{ FriendlyName = 'Validation'; Endpoints = @{ WebApplication = 'https://build.example.com/' } } }
        Mock Invoke-SetupEnvironmentConfigurationWizard {
            $shortName = [string]$InitialTargetName
            $friendlyName = 'Test'
            $url = 'https://test.example.com'
            if ($Title -like '*BUILD validation*') {
                $friendlyName = 'Build validation'
                $url = 'https://build.example.com'
            }
            elseif ($Title -like '*DEV*') {
                $friendlyName = 'Development'
                $url = 'https://dev.example.com'
            }
            if ($InitialConfiguration) {
                if (-not [string]::IsNullOrWhiteSpace($InitialConfiguration.ShortName)) {
                    $shortName = [string]$InitialConfiguration.ShortName
                }
                if (-not [string]::IsNullOrWhiteSpace($InitialConfiguration.FriendlyName)) {
                    $friendlyName = [string]$InitialConfiguration.FriendlyName
                }
                if (-not [string]::IsNullOrWhiteSpace($InitialConfiguration.Url)) {
                    $url = [string]$InitialConfiguration.Url
                }
            }
            if ([string]::IsNullOrWhiteSpace($shortName)) {
                $shortName = if ($Title -like '*BUILD validation*') { 'Build-main' } else { 'TEST' }
            }
            $baselineRelease = [string]$InitialBaselineRelease
            if ($SelectBaselineAction) {
                $script:environmentWizardBaselineCalls++
                $baselineRelease = '@TEST'
            }

            return [pscustomobject]@{
                ShortName = $shortName
                FriendlyName = $friendlyName
                Url = $url
                Credentials = $script:credential
                ServiceAccountUPN = 'service@example.com'
                BaselineRelease = $baselineRelease
            }
        }
        Mock Get-BranchTargetedRepoChangePublishPlan { [pscustomobject]@{ Mode = 'Direct'; BranchName = $TargetBranch; TargetBranch = $TargetBranch } }
        Mock Get-DataverseSolutionsSelection {
            if ($DiscoveryOnly) {
                return [pscustomobject]@{
                    HasEligibleSolutions = $true
                    AvailableSolutions = @([pscustomobject]@{ uniquename = 'Example'; friendlyname = 'Example'; solutionid = 'example-id' })
                    Connection = [pscustomobject]@{ ConnectedOrgFriendlyName = 'Development' }
                    EnvironmentUrl = $ExistingEnvironmentUrl
                }
            }

            [pscustomobject]@{
                HasEligibleSolutions = $true
                Solutions = @([pscustomobject]@{ name = 'Example' })
                SolutionRecords = @([pscustomobject]@{ uniquename = 'Example' })
                EnvironmentUrl = $ExistingEnvironmentUrl
            }
        }
        $workingRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $workingRoot 'scripts') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $workingRoot 'scripts/post.ps1') -Value 'param($Context)'
        $script:setupWizardCallCount = 0
        $script:setupWizardSteps = @()
        $script:setupWizardStepByName = @{}
        $script:setupWizardStepSubItems = @{}
        $script:setupWizardStepSummary = @{}
        $script:captureRuntimeRequirementWarning = $false
        $script:allSetupWizardSteps = $null
        $script:captureRunnerConfigurationSummary = $false
        $script:runnerConfigurationSummary = $null
        $script:nestedWizardSteps = @()
        $script:dataEditorChanged = $false
        $script:dataJobSettingsChanged = $false
        $script:dataverseRequirementChanged = $false
        $script:assetsAndHooksEditorChanged = $false
        $script:assetHookEditorCalls = 0
        $script:assetHookEditorDataPath = @()
        $script:assetHookEditorTarget = $null
        $script:previewAssetsAndHooks = '<not called>'
        $script:publishedAssetsAndHooks = '<not called>'
        $script:previewClassicSites = '<not called>'
        $script:publishedClassicSites = '<not called>'
        $script:classicSitesRemoved = $false
        $script:previewRuntimeDependencies = '<not called>'
        $script:previewRuntimeDependencyDefaults = '<not called>'
        $script:sharedDefaultsReads = @()
        $script:publishedRuntimeDependencies = '<not called>'
        $script:publishedRuntimeDependencyDefaults = '<not called>'
        $script:previewBuildExportTuning = '<not called>'
        $script:publishedBuildExportTuning = '<not called>'
        $script:previewConfigurationSettings = $null
        $script:publishedSetupSettings = $null
        $script:dataAvailableTables = @()
        $script:previewData = '<not called>'
        $script:publishedData = '<not called>'
        $script:previewDataJobSettings = '<not called>'
        $script:publishedDataJobSettings = '<not called>'
        $script:branchEditorCallbacks = $null
        $script:reviewResourceChanges = @()
        $script:reviewResourceChangeNote = $null
        $script:sharedRepositoryPreview = $null
        $script:sharedRepositoryApply = $null
        $script:environmentWizardBaselineCalls = 0
        if ($Provider -eq 'GitHub') {
            Mock Get-GitHubSetupArtifactsPreview {
                param($Data, $DataJobSettings, $AssetsAndHooks, $ClassicPowerPagesSites, $RuntimeDependencies, $RuntimeDependencyDefaults, $BuildExportTuning, $ConfigurationSettings)
                $script:previewData = $Data
                $script:previewDataJobSettings = $DataJobSettings
                $script:previewAssetsAndHooks = $AssetsAndHooks
                $script:previewClassicSites = $ClassicPowerPagesSites
                $script:previewRuntimeDependencies = $RuntimeDependencies
                $script:previewRuntimeDependencyDefaults = $RuntimeDependencyDefaults
                $script:previewBuildExportTuning = $BuildExportTuning
                $script:previewConfigurationSettings = $ConfigurationSettings
                $script:sharedRepositoryPreview = [pscustomobject]@{
                    Repository = $Repository
                    Ref = $Ref
                    CopyRoot = $CopyRoot
                }
                [pscustomobject]@{ FileChanges = @() }
            }
            Mock Get-GitHubExistingEnvironmentState { $script:dev }
            Mock Get-GitHubEnvironmentConfiguration { [pscustomobject]@{ ShortName = $EnvironmentName; FriendlyName = $FriendlyName; Url = $EnvironmentUrl; Credentials = $script:credential; ServiceAccountUPN = 'service@example.com' } }
            Mock Get-GitHubCredentialsForEnvironment { $script:credential }
            Mock Get-DataverseServiceAccountUPN { 'service@example.com' }
            Mock Get-SetupDataversePrincipalChanges { return @() }
            Mock Get-GitHubEnvironmentState { [pscustomobject]@{ protection_rules = @() } }
            Mock Get-GitHubActionsVariableValue {
                param($VariableName, $EnvironmentName)
                switch ($VariableName) {
                    'AZURE_CLIENT_ID' { 'app' }
                    'AZURE_TENANT_ID' { 'example.com' }
                    'DATAVERSE_URL' { if ($EnvironmentName -eq 'Dev-main') { 'https://dev.example.com' } else { 'https://test.example.com' } }
                    'DATAVERSESERVICEACCOUNTUPN' { 'service@example.com' }
                    'DATAVERSE_SERVICE_ACCOUNT_UPN' { 'service@example.com' }
                    default { $null }
                }
            }
            Mock Test-GitHubActionSecretExistence { return $false }
            Mock Publish-GitHubBranchSetupChange {
                param($Data, $DataJobSettings, $AssetsAndHooks, $ClassicPowerPagesSites, $RuntimeDependencies, $RuntimeDependencyDefaults, $BuildExportTuning, $SetupSettings)
                $script:publishedData = $Data
                $script:publishedDataJobSettings = $DataJobSettings
                $script:publishedAssetsAndHooks = $AssetsAndHooks
                $script:publishedClassicSites = $ClassicPowerPagesSites
                $script:publishedRuntimeDependencies = $RuntimeDependencies
                $script:publishedRuntimeDependencyDefaults = $RuntimeDependencyDefaults
                $script:publishedBuildExportTuning = $BuildExportTuning
                $script:publishedSetupSettings = $SetupSettings
                [pscustomobject]@{ BranchName = $ConfiguredBranch; TargetBranch = $ConfiguredBranch; PullRequestUrl = $null; Mode = 'Direct'; HasChanges = $true }
            }
            $script:wizardParameters = @{
                CloneRoot = $workingRoot
                RepoOwner = 'owner'
                RepoName = 'repo'
                RepoFullName = 'owner/repo'
                RepoIdentity = [pscustomobject]@{ UseImmutableSubject = $true }
                DefaultBranch = 'main'
                TenantId = 'example.com'
                ExistingSetupState = $script:existingState
                SharedWorkflowRepository = 'owner/shared'
                SharedWorkflowReference = 'stable'
                UpstreamGitSource = $repoRoot
                ALM4DataverseRef = 'stable'
                RequiredReviewerIds = @()
                ProviderOptions = [ordered]@{
                    GitHubUseEnvironments = $true
                    GitHubDeploymentPromotionMode = 'manual-gate-tag'
                    GitHubUseRepositoryVariablePrefix = $true
                    GitHubUseImmutableWifSubject = $true
                }
            }
        }
        else {
            $script:azdoServiceEndpoints = @()
            Mock Get-VSTeamServiceEndpoint { return @($script:azdoServiceEndpoints) }
            Mock Test-AzDoPipelinePermissionAuthorized { return $true }
            Mock Get-AzDoSetupArtifactsPreview {
                param($Data, $DataJobSettings, $AssetsAndHooks, $ClassicPowerPagesSites, $RuntimeDependencies, $RuntimeDependencyDefaults, $BuildExportTuning, $ConfigurationSettings)
                $script:previewData = $Data
                $script:previewDataJobSettings = $DataJobSettings
                $script:previewAssetsAndHooks = $AssetsAndHooks
                $script:previewClassicSites = $ClassicPowerPagesSites
                $script:previewRuntimeDependencies = $RuntimeDependencies
                $script:previewRuntimeDependencyDefaults = $RuntimeDependencyDefaults
                $script:previewBuildExportTuning = $BuildExportTuning
                $script:previewConfigurationSettings = $ConfigurationSettings
                $script:sharedRepositoryPreview = [pscustomobject]@{
                    Repository = $SharedRepositoryName
                    Ref = $SharedRepositoryRef
                    CopyRoot = $CopyRoot
                }
                [pscustomobject]@{ FileChanges = @() }
            }
            Mock Get-AzDoRepositoryExistingSetupState { $script:existingState }
            Mock Get-AzDoEnvironmentConfiguration { [pscustomobject]@{ ShortName = $EnvironmentName; FriendlyName = $FriendlyName; Url = $EnvironmentUrl; Credentials = $script:credential; ServiceAccountUPN = 'service@example.com' } }
            Mock Get-PowerPlatformSCCredential { $script:credential }
            Mock Get-DataverseServiceAccountUPN { 'service@example.com' }
            Mock Get-GitRepoFileContentFromRemoteBranch { '@{ solutions = @() }' }
            Mock Get-SetupDataversePrincipalChanges { return @() }
            Mock Get-AzDoSetupPipelineDefinitionPlan {
                $definitions = @(
                    foreach ($yamlFile in $YamlFiles) {
                        $legacyName = [System.IO.Path]::GetFileNameWithoutExtension($yamlFile)
                        [pscustomobject]@{
                            Name = Get-AzDoPipelineDefinitionName -RepositoryName $Repository.Name -PipelineName $legacyName
                            Id = 100
                            YamlPath = $yamlFile
                        }
                    }
                )
                [pscustomobject]@{ Definitions = $definitions; Changes = @() }
            }
            Mock Get-AzDoBuildServiceIdentity { 'build-descriptor' }
            Mock Get-AzDoSecurityNamespaceByName { [pscustomobject]@{ Id = 'git-repositories' } }
            Mock Get-AzDoSecurityNamespaceActionBit {
                switch ($ActionName) {
                    'Contribute' { 1 }
                    'CreateBranch' { 2 }
                    'PullRequestContribute' { 4 }
                }
            }
            Mock Get-AzDoAccessControlEntry { [pscustomobject]@{ allow = 7; deny = 0 } }
            Mock Test-AzDoPipelinePermissionAuthorized { return $true }
            Mock Get-AzDoVariableGroupByName {
                [pscustomobject]@{
                    id = '7'
                    variables = [pscustomobject]@{
                        DATAVERSECONNREF_example_uniquename = [pscustomobject]@{ value = 'connectionid'; isSecret = $false }
                        DATAVERSEENVVAR_example_uniquename = [pscustomobject]@{ value = 'value'; isSecret = $false }
                        DataverseServiceAccountUPN = [pscustomobject]@{ value = 'service@example.com'; isSecret = $false }
                    }
                }
            }
            Mock Get-AzDoVariableGroupChecks {
                @(
                    [pscustomobject]@{ type = [pscustomobject]@{ name = 'ExclusiveLock' } }
                    [pscustomobject]@{ type = [pscustomobject]@{ name = 'Approval' } }
                )
            }
            Mock Get-AzDoEnvironmentByName {
                [pscustomobject]@{ name = $EnvironmentName; id = 7 }
            }
            Mock Publish-AzDoBranchSetupChange {
                param($Data, $DataJobSettings, $AssetsAndHooks, $ClassicPowerPagesSites, $RuntimeDependencies, $RuntimeDependencyDefaults, $BuildExportTuning, $SetupSettings)
                $script:publishedData = $Data
                $script:publishedDataJobSettings = $DataJobSettings
                $script:publishedAssetsAndHooks = $AssetsAndHooks
                $script:publishedClassicSites = $ClassicPowerPagesSites
                $script:publishedRuntimeDependencies = $RuntimeDependencies
                $script:publishedRuntimeDependencyDefaults = $RuntimeDependencyDefaults
                $script:publishedBuildExportTuning = $BuildExportTuning
                $script:publishedSetupSettings = $SetupSettings
                [pscustomobject]@{ BranchName = $ConfiguredBranch; TargetBranch = $ConfiguredBranch; PullRequestUrl = $null; Mode = 'Direct'; HasChanges = $true }
            }
            $script:wizardParameters = @{
                MainRepoWorkingRoot = $workingRoot
                MainRepo = [pscustomobject]@{ Name = 'repo'; Id = '10'; defaultBranch = 'refs/heads/main' }
                SelectedProject = [pscustomobject]@{ Name = 'project'; Id = '1' }
                OrganizationName = 'org'
                TenantId = 'example.com'
                DefaultBranch = 'main'
                AccessToken = 'test-token'
                CopyRoot = (Join-Path $repoRoot 'copy-to-your-repo')
                SharedRepositoryName = 'shared'
                SharedRepositoryRef = 'main'
                SharedRepositoryState = [ordered]@{
                    Name = 'shared'
                    Id = '20'
                    Repository = [pscustomobject]@{ Name = 'shared'; Id = '20' }
                }
                UseAlm4DataverseExtension = $true
                ALM4DataverseRef = 'stable'
                ProviderOptions = [ordered]@{ azDOUseAlm4DataverseExtension = $true }
            }
        }
    }

    AfterAll {
        Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
    }

    It 'retains configured branches and uses their DEV environment for solutions' {
        $result = & $Wizard @script:wizardParameters
        $result.BranchStates.Count | Should -Be 1
        $result.BranchStates[0].DevEnvironmentConfiguration.Url | Should -Be $script:dev.Url
        $result.SolutionSourceBranch | Should -Be main
        $result.BuildValidationEnabled | Should -BeFalse
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter {
            $Prompt -eq "Enable Dataverse deployment validation during BUILD for branch 'main'?" -and $DefaultNo
        }
        Should -Invoke Get-DataverseSolutionsSelection -Times 2 -Exactly -ParameterFilter { $ExistingEnvironmentUrl -eq 'https://dev.example.com' }
        Should -Invoke Confirm-SetupReviewAction -Times 0 -Exactly
    }

    It 'blocks applying an invalid Dataverse requirement before publication' {
        $wizardState = [pscustomobject]@{
            DataverseRequirement        = [pscustomobject]@{ RequiresDataverse = 'no' }
            DataverseRequirementChanged = $true
        }

        if ($Provider -eq 'GitHub') {
            {
                Invoke-GitHubBranchAwareSetupApply `
                    -CloneRoot $TestDrive `
                    -CopyRoot $TestDrive `
                    -DefaultBranch 'main' `
                    -ExistingSetupState $script:existingState `
                    -SharedWorkflowRepository 'owner/shared' `
                    -SharedWorkflowReference 'stable' `
                    -PromotionMode 'manual-gate-tag' `
                    -WizardState $wizardState
            } | Should -Throw '*Dataverse requirement configuration is invalid*requiresDataverse must be*'
            Should -Invoke Publish-GitHubBranchSetupChange -Times 0 -Exactly
        }
        else {
            {
                Invoke-AzDoBranchAwareSetupApply `
                    -MainRepoWorkingRoot $TestDrive `
                    -MainRepo ([pscustomobject]@{ Name = 'repo' }) `
                    -DefaultBranch 'main' `
                    -AccessToken 'test-token' `
                    -CopyRoot $TestDrive `
                    -SharedRepositoryName 'shared' `
                    -SharedRepositoryRef 'main' `
                    -UseAlm4DataverseExtension $true `
                    -WizardState $wizardState
            } | Should -Throw '*Dataverse requirement configuration is invalid*requiresDataverse must be*'
            Should -Invoke Publish-AzDoBranchSetupChange -Times 0 -Exactly
        }
    }

    It 'blocks applying invalid SharePoint PnP paths before publication' {
        $wizardState = [pscustomobject]@{
            SharePointPnp = [pscustomobject]@{
                SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
                Sets = @([pscustomobject]@{
                    name = 'core'
                    path = [System.IO.Path]::GetFullPath('outside')
                    siteUrlEnvironmentVariable = ''
                    export = $true
                })
            }
        }

        if ($Provider -eq 'GitHub') {
            {
                Invoke-GitHubBranchAwareSetupApply `
                    -CloneRoot $TestDrive `
                    -CopyRoot $TestDrive `
                    -DefaultBranch 'main' `
                    -ExistingSetupState $script:existingState `
                    -SharedWorkflowRepository 'owner/shared' `
                    -SharedWorkflowReference 'stable' `
                    -PromotionMode 'manual-gate-tag' `
                    -WizardState $wizardState
            } | Should -Throw '*SharePoint PnP configuration is invalid*'
            Should -Invoke Publish-GitHubBranchSetupChange -Times 0 -Exactly
        }
        else {
            {
                Invoke-AzDoBranchAwareSetupApply `
                    -MainRepoWorkingRoot $TestDrive `
                    -MainRepo ([pscustomobject]@{ Name = 'repo' }) `
                    -DefaultBranch 'main' `
                    -AccessToken 'test-token' `
                    -CopyRoot $TestDrive `
                    -SharedRepositoryName 'shared' `
                    -SharedRepositoryRef 'main' `
                    -UseAlm4DataverseExtension $true `
                    -WizardState $wizardState
            } | Should -Throw '*SharePoint PnP configuration is invalid*'
            Should -Invoke Publish-AzDoBranchSetupChange -Times 0 -Exactly
        }
    }

    It 'blocks applying invalid deployment dependencies before publication' {
        Mock Get-AlmSetupConfiguration { [ordered]@{} }
        if ($Provider -eq 'GitHub') {
            Mock Assert-SetupGitHubDeploymentStrategy {}
            Mock Get-GitHubSetupRemovedBranchName { @() }
            Mock Get-GitHubSetupDeployWorkflowDefinition { @() }
        }
        $wizardState = [pscustomobject]@{
            BranchStates = @([pscustomobject]@{
                    BranchName = 'main'
                    BuildValidationEnabled = $false
                    BuildValidationEnvironmentConfiguration = $null
                    BuildValidationBaselineRelease = ''
                    DeploymentEnvironments = @()
                })
            UseImmutableWifSubject = $true
            SolutionData = $null
            SolutionResult = $null
            SolutionSourceBranch = $null
            SolutionCheckerSettingsConfigured = $false
            DataEntries = @([ordered]@{ name = 'items'; tableName = 'items'; path = 'data/items'; dependsOn = @('module:missing') })
            DataEntriesChanged = $false
            AssetsAndHooks = [pscustomobject]@{ Hooks = [ordered]@{} }
            AssetsAndHooksChanged = $false
            RuntimeDependenciesChanged = $false
            BuildExportTuningChanged = $false
            BuildExportTuning = $null
            PublishPlan = [pscustomobject]@{ TargetBranch = 'main' }
        }

        if ($Provider -eq 'GitHub') {
            {
                Invoke-GitHubBranchAwareSetupApply `
                    -CloneRoot $TestDrive `
                    -CopyRoot $TestDrive `
                    -DefaultBranch 'main' `
                    -ExistingSetupState $script:existingState `
                    -SharedWorkflowRepository 'owner/shared' `
                    -SharedWorkflowReference 'stable' `
                    -PromotionMode 'manual-gate-tag' `
                    -WizardState $wizardState `
                    -ProviderOptions ([ordered]@{ GitHubDeploymentPromotionMode = 'manual-gate-tag'; GitHubUseEnvironments = $true })
            } | Should -Throw '*Deployment order has 1 error*unknown deployment step*'
            Should -Invoke Publish-GitHubBranchSetupChange -Times 0 -Exactly
        }
        else {
            {
                Invoke-AzDoBranchAwareSetupApply `
                    -MainRepoWorkingRoot $TestDrive `
                    -MainRepo ([pscustomobject]@{ Name = 'repo' }) `
                    -DefaultBranch 'main' `
                    -AccessToken 'test-token' `
                    -CopyRoot $TestDrive `
                    -SharedRepositoryName 'shared' `
                    -SharedRepositoryRef 'main' `
                    -UseAlm4DataverseExtension $true `
                    -WizardState $wizardState
            } | Should -Throw '*Deployment order has 1 error*unknown deployment step*'
            Should -Invoke Publish-AzDoBranchSetupChange -Times 0 -Exactly
        }
    }

    It 'includes DEV environment details without a separate publication section in the Azure preview' -Skip:($Provider -ne 'Azure DevOps') {
        $null = & $Wizard @script:wizardParameters

        $script:previewBranchMappings[0].DevEnvironmentConfiguration.ShortName | Should -Be 'Dev-main'
        $script:previewBranchSummary.Keys | Should -Not -Contain 'Publish mode'
    }

    It 'shows BUILD validation in preview branch mappings and lists a shared environment once' {
        $script:existingState.BuildValidationEnabled = $true
        $script:existingState.BranchStates[0].BuildValidationEnabled = $true
        $script:existingState.BranchStates[0].BuildValidationEnvironmentName = 'TEST'
        $script:existingState.BranchStates[0].BuildValidationBaselineRelease = '@TEST'
        $script:existingState.BranchStates[0].ExistingBuildValidationEnvironment = $script:target
        $script:mappings[0].BuildValidationEnabled = $true
        $script:mappings[0].BuildValidationEnvironmentName = 'TEST'
        $script:mappings[0].BuildValidationBaselineRelease = '@TEST'
        $script:mappings[0].ExistingBuildValidationEnvironment = $script:target
        $script:validationEnabled = $true

        $null = & $Wizard @script:wizardParameters

        $previewMapping = $script:previewBranchMappings[0]
        $previewMapping.BranchName | Should -Be 'main'
        $previewMapping.BuildValidationEnabled | Should -BeTrue
        $previewMapping.BuildValidationEnvironmentName | Should -Be 'TEST'
        $previewMapping.BuildValidationBaselineRelease | Should -Be '@TEST'
        $previewEnvironmentNames = @($script:previewEnvironments | ForEach-Object { [string]$_.ShortName })
        $previewEnvironmentNames.Count | Should -Be 2
        @($previewEnvironmentNames | Where-Object { $_ -ieq 'TEST' }).Count | Should -Be 1
    }

    It 'skips Azure branch-policy lookup for a repository with no commits' -Skip:($Provider -ne 'Azure DevOps') {
        $script:existingState.RepositoryHasCommittedHead = $false

        $null = & $Wizard @script:wizardParameters

        Should -Invoke Test-AzDoBranchRequiresPullRequest -Times 0 -Exactly
    }

    It 'starts the branch and environment step complete for a complete saved configuration' {
        Mock Invoke-SetupWizard {
            $branchStep = @($Steps | Where-Object { $_.Name -eq 'Choose branches and environments' })[0]
            $branchStepIsComplete = $branchStep.IsComplete
            if ($branchStepIsComplete -is [scriptblock]) { $branchStepIsComplete = & $branchStepIsComplete }
            $script:branchStepIsComplete = [bool]$branchStepIsComplete
            [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
        }

        $null = & $Wizard @script:wizardParameters

        $script:branchStepIsComplete | Should -BeTrue
    }

    It 'places the Dataverse requirement step above environments and edits it there' {
        Mock Invoke-SetupWizard {
            $steps = @($Steps)
            $script:dataverseStepIndex = [Array]::IndexOf(@($steps.Name), 'Configure Dataverse requirement')
            $script:branchStepIndex = [Array]::IndexOf(@($steps.Name), 'Choose branches and environments')
            $dataverseStep = $steps[$script:dataverseStepIndex]
            $script:dataverseStepSummaryBefore = & $dataverseStep.Summary
            $script:dataverseRequirementChanged = $true
            & $dataverseStep.Action | Out-Null
            $script:dataverseStepSummaryAfter = & $dataverseStep.Summary
            [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
        }

        $null = & $Wizard @script:wizardParameters

        $script:dataverseStepIndex | Should -BeGreaterOrEqual 0
        $script:dataverseStepIndex | Should -BeLessThan $script:branchStepIndex
        $script:dataverseStepSummaryBefore | Should -Be 'Requires Dataverse: Yes'
        $script:dataverseStepSummaryAfter | Should -Be 'Requires Dataverse: No'
    }

    It 'shows the ALM-044 warning when Dataverse is disabled with dependent settings configured' {
        $configRoot = if ($Provider -eq 'GitHub') { $script:wizardParameters.CloneRoot } else { $script:wizardParameters.MainRepoWorkingRoot }
        Set-Content -LiteralPath (Join-Path $configRoot 'alm-config.psd1') -Value @'
@{
    requiresDataverse = $false
    solutions = @(@{ name = 'Example' })
    d365Apps = @(@{ uniqueName = 'msdyn_SalesApp' })
    hooks = @{}
}
'@
        Mock Invoke-SetupWizard {
            $step = @($Steps | Where-Object { $_.Name -eq 'Configure Dataverse requirement' })[0]
            $script:dataverseStepWarning = @(& $step.Warning) -join ' '
            [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
        }

        $null = & $Wizard @script:wizardParameters

        $script:dataverseStepWarning | Should -Match '^\[ALM-044\]'
        $script:dataverseStepWarning | Should -Match 'solutions, d365Apps'
    }

    It 'blocks preview when the Dataverse requirement is not Boolean' {
        Mock Get-SetupDataverseRequirementConfiguration { [pscustomobject]@{ RequiresDataverse = 'no' } }
        Mock Write-Host { $script:previewValidationMessage = [string]$Object }
        $script:previewValidationMessage = ''
        $script:previewResult = $null
        Mock Invoke-SetupWizard {
            $script:previewResult = & $PreviewAction
            [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
        }

        $null = & $Wizard @script:wizardParameters

        $script:previewResult | Should -BeFalse
        $script:previewValidationMessage | Should -Match 'Dataverse requirement.*requiresDataverse must be \$true or \$false'
        if ($Provider -eq 'GitHub') {
            Should -Invoke Get-GitHubSetupArtifactsPreview -Times 0 -Exactly
        }
        else {
            Should -Invoke Get-AzDoSetupArtifactsPreview -Times 0 -Exactly
        }
    }

    It 'writes a changed Dataverse requirement through preview and apply' {
        $configRoot = if ($Provider -eq 'GitHub') { $script:wizardParameters.CloneRoot } else { $script:wizardParameters.MainRepoWorkingRoot }
        Set-Content -LiteralPath (Join-Path $configRoot 'alm-config.psd1') -Value '@{ requiresDataverse = $false }'
        $script:dataverseRequirementChanged = $true
        $result = & $Wizard @script:wizardParameters

        $script:previewConfigurationSettings.Contains('requiresDataverse') | Should -BeTrue
        $script:previewConfigurationSettings['requiresDataverse'] | Should -BeTrue
        $script:publishedSetupSettings.Contains('requiresDataverse') | Should -BeTrue
        $script:publishedSetupSettings['requiresDataverse'] | Should -BeTrue
        $result.RequiresDataverse | Should -BeTrue
    }

    It 'does not write an unchanged Dataverse requirement' {
        $script:dataverseRequirementChanged = $false
        $result = & $Wizard @script:wizardParameters

        $script:previewConfigurationSettings.Contains('requiresDataverse') | Should -BeFalse
        $script:publishedSetupSettings.Contains('requiresDataverse') | Should -BeFalse
        $result.RequiresDataverse | Should -BeTrue
    }

    It 'keeps branch environment peers available from the warning callback' {
        $script:peerIdentityConfirmation = $null
        Mock Get-EnvironmentIdentityReuseWarning {
            if (@($EnvironmentConfigurations).Count -gt 1) {
                @('The service principal is shared by environments Dev-main and TEST.')
            }
        }
        Mock Invoke-SetupWizard {
            $branchStep = @($Steps | Where-Object { $_.Name -eq 'Choose branches and environments' })[0]
            $null = & $branchStep.Warning
            $script:peerIdentityConfirmation = Confirm-EnvironmentIdentityReuse -EnvironmentState $script:dev
            [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
        }

        try {
            $null = & $Wizard @script:wizardParameters
            $script:peerIdentityConfirmation | Should -BeFalse
        }
        finally {
            Set-SetupEnvironmentPeerProvider -Provider $null
        }
    }

    It 'starts the branch and environment step incomplete for <Scenario>' -ForEach @(
        @{ Scenario = 'a saved environment without credentials'; Prepare = { $script:target.Credentials = $null } }
        @{ Scenario = 'a new repository'; Prepare = { $script:wizardParameters.IsNewRepository = $true } }
    ) {
        & $Prepare
        Mock Invoke-SetupWizard {
            $branchStep = @($Steps | Where-Object { $_.Name -eq 'Choose branches and environments' })[0]
            $branchStepIsComplete = $branchStep.IsComplete
            if ($branchStepIsComplete -is [scriptblock]) { $branchStepIsComplete = & $branchStepIsComplete }
            $script:branchStepIsComplete = [bool]$branchStepIsComplete
            [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
        }

        $null = & $Wizard @script:wizardParameters

        $script:branchStepIsComplete | Should -BeFalse
    }

    It 'does not rediscover a DEV environment for saved branches without one' -Skip:($Provider -ne 'GitHub') {
        $script:existingState.DevEnvironment = $null
        $script:existingState.DeploymentBranchMappings = @(
            [pscustomobject]@{ BranchName = 'main'; Environments = @(); ExistingDevEnvironment = $null }
            [pscustomobject]@{ BranchName = 'release'; Environments = @($script:target); ExistingDevEnvironment = $null }
        )
        Mock Invoke-SetupWizard {
            $branchStep = @($Steps | Where-Object { $_.Name -eq 'Choose branches and environments' })[0]
            $script:branchMenuItems = @(& $branchStep.SubItems)
            [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
        }

        $null = & $Wizard @script:wizardParameters

        $devMenuItems = @($script:branchMenuItems | Where-Object { $_.Target.Kind -eq 'DevEnvironment' })
        $devMenuItems.Count | Should -Be 2
        $devMenuItems.Label | Should -Be @('DEV: Not configured', 'DEV: Not configured')
        $devMenuItems.Target.EnvironmentName | Should -Be @('', '')
        Should -Invoke Get-GitHubExistingEnvironmentState -Times 0 -Exactly
    }

    It 'keeps optional preview separate from required provider setup choices' {
        $null = & $Wizard @script:wizardParameters

        $script:setupWizardSteps | Should -Not -Contain 'Review setup changes'
        $script:setupWizardSteps | Should -Not -Contain 'Preview changes'
        $script:setupWizardSteps | Should -Not -Contain 'Review choices'
        $script:setupWizardSteps | Should -Not -Contain 'Preview alm-config.psd1'
        $script:setupWizardSteps | Should -Not -Contain 'Preview generated workflows'
        $script:setupWizardSteps | Should -Not -Contain 'Preview generated pipelines'
        $script:setupWizardPreviewAction | Should -BeOfType [scriptblock]
        [System.Array]::IndexOf($script:setupWizardSteps, 'Configure data') |
            Should -BeLessThan $script:setupWizardSteps.Count
        if ($Provider -eq 'GitHub') {
            $script:setupWizardSteps | Should -Not -Contain 'Configure GitHub OIDC identity'
            [System.Array]::IndexOf($script:setupWizardSteps, 'Advanced') |
                Should -BeLessThan $script:setupWizardSteps.Count
        }
    }

    It 'passes the removal of every classic Power Pages site through preview and apply' {
        $script:classicSitesRemoved = $true

        $null = & $Wizard @script:wizardParameters

        foreach ($sites in @(,$script:previewClassicSites; ,$script:publishedClassicSites)) {
            $sites | Should -Not -Be '<not called>'
            $null -eq $sites | Should -BeFalse
            @($sites).Count | Should -Be 0
        }
    }

    It 'leaves classic Power Pages sites unwritten when they were not edited' {
        $null = & $Wizard @script:wizardParameters

        $script:previewClassicSites | Should -BeNullOrEmpty
        $script:publishedClassicSites | Should -BeNullOrEmpty
    }

    It 'preserves committed data and scheduling when the Configure data step is unchanged' {
        $null = & $Wizard @script:wizardParameters

        $script:previewData | Should -BeNullOrEmpty
        $script:publishedData | Should -BeNullOrEmpty
        $script:previewDataJobSettings | Should -BeNullOrEmpty
        $script:publishedDataJobSettings | Should -BeNullOrEmpty
    }

    It 'passes edited data through preview and apply' {
        $script:dataEditorChanged = $true

        $null = & $Wizard @script:wizardParameters

        $script:dataAvailableTables[0].LogicalName | Should -Be 'contact'
        @($script:previewData).Count | Should -Be 1
        $script:previewData[0].tableName | Should -Be 'contact'
        @($script:publishedData).Count | Should -Be 1
        $script:publishedData[0].tableName | Should -Be 'contact'
        $script:publishedDataJobSettings | Should -BeNullOrEmpty
    }

    It 'passes edited scheduling settings through preview and apply' {
        $script:dataJobSettingsChanged = $true

        $null = & $Wizard @script:wizardParameters

        $script:previewData | Should -BeNullOrEmpty
        $script:previewDataJobSettings.MaxParallel | Should -Be 5
        $script:publishedData | Should -BeNullOrEmpty
        $script:publishedDataJobSettings.MaxParallel | Should -Be 5
    }

    It 'rejects an invalid committed scheduler limit before preview' {
        $configPath = Join-Path $workingRoot 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value "@{`n    dataJobs = @{ maxParallel = 12 }`n}"
        Mock Write-Host { $script:dataSchedulerWarning = [string]$Object }
        $script:dataSchedulerWarning = ''

        $null = & $Wizard @script:wizardParameters

        $script:dataSchedulerWarning | Should -Match 'Fix the data scheduling setting before previewing'
        if ($Provider -eq 'GitHub') {
            Should -Invoke Get-GitHubSetupArtifactsPreview -Times 0 -Exactly
        }
        else {
            Should -Invoke Get-AzDoSetupArtifactsPreview -Times 0 -Exactly
        }
    }

    It 'keeps assets and hooks as an optional step with a direct add subitem' {
        $null = & $Wizard @script:wizardParameters

        $step = $script:setupWizardStepByName['Configure assets and hooks']
        $step | Should -Not -BeNullOrEmpty
        $step.IsOptional | Should -BeTrue
        $script:setupWizardStepSummary['Configure assets and hooks'] | Should -Be 'Not configured'
        $subItems = @($script:setupWizardStepSubItems['Configure assets and hooks'])
        $subItems.Count | Should -Be 1
        $subItems[0].Label | Should -Be 'Add assets or hooks'
        $subItems[0].Icon | Should -Be 'plus'
        $subItems[0].Target.Kind | Should -Be 'Editor'
    }

    It 'passes configured data folders to the assets and hooks editor' {
        $script:dataEditorChanged = $true

        $null = & $Wizard @script:wizardParameters

        $script:assetHookEditorDataPath | Should -Contain 'data/contact'
    }

    It 'preserves committed assets and hooks when the step is unchanged' {
        $null = & $Wizard @script:wizardParameters

        $script:previewAssetsAndHooks | Should -BeNullOrEmpty
        $script:publishedAssetsAndHooks | Should -BeNullOrEmpty
    }

    It 'passes edited assets and hooks through preview and apply' {
        $script:assetsAndHooksEditorChanged = $true

        $null = & $Wizard @script:wizardParameters

        $script:previewAssetsAndHooks.Assets | Should -Be @('scripts')
        $script:previewAssetsAndHooks.Hooks['postDeploy'] | Should -Be @('scripts/post.ps1')
        $script:publishedAssetsAndHooks.Assets | Should -Be @('scripts')
        $script:publishedAssetsAndHooks.Hooks['postDeploy'] | Should -Be @('scripts/post.ps1')
    }

    It 'edits the GitHub deployment strategy and falls back when environments are disabled' -Skip:($Provider -ne 'GitHub') {
        $options = [ordered]@{
            GitHubUseEnvironments             = $true
            GitHubDeploymentPromotionMode     = 'environment-approval'
            GitHubUseRepositoryVariablePrefix = $true
            GitHubUseImmutableWifSubject      = $false
        }
        $script:strategyAnswers = [System.Collections.Generic.Queue[object]]::new()
        foreach ($answer in @(
                'Credential storage: GitHub environments'
                'Repository variables'
                'Done'
            )) {
            $script:strategyAnswers.Enqueue($answer)
        }
        Mock Select-FromMenu {
            $answer = $script:strategyAnswers.Dequeue()
            $indices = @(
                for ($index = 0; $index -lt @($Items).Count; $index++) {
                    if ([string]$Items[$index] -like "$answer*") { $index }
                }
            )
            if ($indices.Count -ne 1) { throw "Menu option '$answer' matched $($indices.Count) items in '$Title'." }
            return $indices[0]
        }

        Invoke-SetupGitHubDeploymentStrategyEditor -ProviderOptions $options -ApprovalsAvailable $true | Should -BeTrue
        $options['GitHubUseEnvironments'] | Should -BeFalse
        $options['GitHubDeploymentPromotionMode'] | Should -Be 'manual-gate-tag'

        $locked = [ordered]@{
            GitHubUseEnvironments             = $true
            GitHubDeploymentPromotionMode     = 'manual-gate-tag'
            GitHubUseRepositoryVariablePrefix = $false
            GitHubUseImmutableWifSubject      = $false
        }
        Invoke-SetupGitHubDeploymentStrategyEditor -ProviderOptions $locked -ApplyConfig | Should -BeFalse
        $locked['GitHubUseEnvironments'] | Should -BeTrue
        $locked['GitHubUseRepositoryVariablePrefix'] | Should -BeFalse
    }

    It 'summarizes and validates GitHub deployment strategy options' -Skip:($Provider -ne 'GitHub') {
        Get-SetupGitHubDeploymentStrategySummary -ProviderOptions ([ordered]@{
                GitHubUseEnvironments = $true
                GitHubDeploymentPromotionMode = 'environment-approval'
                GitHubUseRepositoryVariablePrefix = $true
            }) | Should -Be 'GitHub environments; environment-approval'
        Get-SetupGitHubDeploymentStrategySummary -ProviderOptions ([ordered]@{
                GitHubUseEnvironments = $false
                GitHubDeploymentPromotionMode = 'manual-gate-tag'
                GitHubUseRepositoryVariablePrefix = $true
            }) | Should -Be 'Repository variables, prefixed; manual-gate-tag'
        Get-SetupGitHubDeploymentStrategySummary -ProviderOptions ([ordered]@{
                GitHubUseEnvironments = $false
                GitHubDeploymentPromotionMode = 'manual-gate-tag'
                GitHubUseRepositoryVariablePrefix = $false
            }) | Should -Be 'Repository variables, unprefixed; manual-gate-tag'

        Assert-SetupGitHubDeploymentStrategy -ProviderOptions ([ordered]@{
                GitHubUseEnvironments = $true
                GitHubDeploymentPromotionMode = 'environment-approval'
                GitHubUseRepositoryVariablePrefix = $true
            }) | Should -BeNullOrEmpty
        { Assert-SetupGitHubDeploymentStrategy -ProviderOptions ([ordered]@{
                    GitHubUseEnvironments = $true
                    GitHubDeploymentPromotionMode = 'unsupported-mode'
                    GitHubUseRepositoryVariablePrefix = $true
                }) } | Should -Throw '*Unsupported GitHubDeploymentPromotionMode*'
        { Assert-SetupGitHubDeploymentStrategy -ProviderOptions ([ordered]@{
                    GitHubUseEnvironments = $false
                    GitHubDeploymentPromotionMode = 'environment-approval'
                    GitHubUseRepositoryVariablePrefix = $true
                }) } | Should -Throw '*GitHubUseEnvironments is false*'
    }

    It 'edits promotion mode and repository variable prefix' -Skip:($Provider -ne 'GitHub') {
        $options = [ordered]@{
            GitHubUseEnvironments             = $true
            GitHubDeploymentPromotionMode     = 'manual-gate-tag'
            GitHubUseRepositoryVariablePrefix = $true
            GitHubUseImmutableWifSubject      = $false
        }
        $script:strategyModeAnswers = [System.Collections.Generic.Queue[object]]::new()
        foreach ($answer in @(
                'DEPLOY promotion mode: manual-gate-tag'
                'environment-approval'
                'Repository variable prefix: Enabled'
                'Use one unprefixed set'
                'Done'
            )) {
            $script:strategyModeAnswers.Enqueue($answer)
        }
        Mock Select-FromMenu {
            $answer = $script:strategyModeAnswers.Dequeue()
            $indices = @(
                for ($index = 0; $index -lt @($Items).Count; $index++) {
                    if ([string]$Items[$index] -like "$answer*") { $index }
                }
            )
            if ($indices.Count -ne 1) { throw "Menu option '$answer' matched $($indices.Count) items in '$Title'." }
            return $indices[0]
        }

        Invoke-SetupGitHubDeploymentStrategyEditor -ProviderOptions $options -ApprovalsAvailable $true | Should -BeTrue
        $options['GitHubDeploymentPromotionMode'] | Should -Be 'environment-approval'
        $options['GitHubUseRepositoryVariablePrefix'] | Should -BeFalse
    }

    It 'handles unavailable reviewers and unchanged choices' -Skip:($Provider -ne 'GitHub') {
        $options = [ordered]@{
            GitHubUseEnvironments             = $false
            GitHubDeploymentPromotionMode     = 'manual-gate-tag'
            GitHubUseRepositoryVariablePrefix = $false
            GitHubUseImmutableWifSubject      = $false
        }
        $script:reviewerUnavailableAnswers = [System.Collections.Generic.Queue[object]]::new()
        foreach ($answer in @(
                'Credential storage: Repository variables'
                'GitHub environments'
                'DEPLOY promotion mode: manual-gate-tag'
                'manual-gate-tag'
                'Repository variable prefix: Disabled'
                'Prefix variable names'
                'Done'
            )) {
            $script:reviewerUnavailableAnswers.Enqueue($answer)
        }
        Mock Select-FromMenu {
            $answer = $script:reviewerUnavailableAnswers.Dequeue()
            $indices = @(
                for ($index = 0; $index -lt @($Items).Count; $index++) {
                    if ([string]$Items[$index] -like "$answer*") { $index }
                }
            )
            if ($indices.Count -ne 1) { throw "Menu option '$answer' matched $($indices.Count) items in '$Title'." }
            return $indices[0]
        }

        Invoke-SetupGitHubDeploymentStrategyEditor -ProviderOptions $options -ApprovalsAvailable $false -BranchCredentialsConfigured $true | Should -BeTrue
        $options['GitHubUseEnvironments'] | Should -BeTrue
        $options['GitHubDeploymentPromotionMode'] | Should -Be 'manual-gate-tag'
        $options['GitHubUseRepositoryVariablePrefix'] | Should -BeTrue
    }

    It 'returns the accumulated change state when a submenu is cancelled' -Skip:($Provider -ne 'GitHub') {
        $options = [ordered]@{
            GitHubUseEnvironments             = $true
            GitHubDeploymentPromotionMode     = 'manual-gate-tag'
            GitHubUseRepositoryVariablePrefix = $true
            GitHubUseImmutableWifSubject      = $false
        }
        $script:cancelledSubmenuAnswers = [System.Collections.Generic.Queue[object]]::new()
        $script:cancelledSubmenuAnswers.Enqueue('Credential storage: GitHub environments')
        $script:cancelledSubmenuAnswers.Enqueue($null)
        $script:cancelledSubmenuAnswers.Enqueue('Done')
        Mock Select-FromMenu {
            $answer = $script:cancelledSubmenuAnswers.Dequeue()
            if ($null -eq $answer) { return $null }
            $indices = @(
                for ($index = 0; $index -lt @($Items).Count; $index++) {
                    if ([string]$Items[$index] -like "$answer*") { $index }
                }
            )
            return $indices[0]
        }

        Invoke-SetupGitHubDeploymentStrategyEditor -ProviderOptions $options -ApprovalsAvailable $true | Should -BeFalse
    }

    It 'leaves the strategy unchanged when the editor closes' -Skip:($Provider -ne 'GitHub') {
        $options = [ordered]@{
            GitHubUseEnvironments             = $false
            GitHubDeploymentPromotionMode     = 'manual-gate-tag'
            GitHubUseRepositoryVariablePrefix = $true
            GitHubUseImmutableWifSubject      = $false
        }
        Mock Select-FromMenu { 3 } # Done
        Invoke-SetupGitHubDeploymentStrategyEditor -ProviderOptions $options -ApprovalsAvailable $false | Should -BeFalse
        $options['GitHubDeploymentPromotionMode'] | Should -Be 'manual-gate-tag'
    }

    It 'moves the GitHub OIDC subject setting into the Advanced submenu' -Skip:($Provider -ne 'GitHub') {
        $null = & $Wizard @script:wizardParameters

        $script:setupWizardSteps | Should -Contain 'Advanced'
        $script:setupWizardSteps | Should -Not -Contain 'Configure GitHub OIDC identity'
        $script:allSetupWizardSteps | Should -Contain 'GitHub OIDC subject format'
    }

    It 'moves environment value source configuration into the Advanced submenu' {
        $null = & $Wizard @script:wizardParameters

        $script:setupWizardSteps | Should -Not -Contain 'Configure environment value sources'
        $script:setupWizardSteps | Should -Contain 'Advanced'
        $script:allSetupWizardSteps | Should -Contain 'Configure environment value sources'
        $script:setupWizardStepSummary['Advanced'] | Should -Match 'environment value sources'
        $environmentValueSourcesStep = @($script:nestedWizardSteps | Where-Object { $_.Name -eq 'Configure environment value sources' })[0]
        $environmentValueSourcesStep | Should -Not -BeNullOrEmpty
        $environmentValueSourcesStep.IsOptional | Should -BeTrue
        $script:environmentValueSourceEditorDefaultBranch | Should -Be 'main'
    }

    It 'exposes runtime dependency editors in the Advanced submenu' {
        $null = & $Wizard @script:wizardParameters

        foreach ($stepName in @('PAC CLI version', 'Node.js version', 'PowerShell module dependencies', 'NuGet dependencies')) {
            $script:allSetupWizardSteps | Should -Contain $stepName
        }
        $script:setupWizardSteps | Should -Contain 'Advanced'
        $script:setupWizardStepSummary['Advanced'] | Should -Match 'runtime dependencies'
        $script:setupWizardStepSummary['Advanced'] | Should -Match 'Bicep/Terraform modules'
        $script:setupWizardStepByName['Advanced'].IsOptional | Should -BeTrue
    }

    It 'evaluates the runner configuration summary inside the Advanced submenu' {
        $script:captureRunnerConfigurationSummary = $true

        $null = & $Wizard @script:wizardParameters

        $script:runnerConfigurationSummary | Should -Not -BeNullOrEmpty
    }

    It 'preserves committed runtime dependencies when the editor is unchanged' {
        $null = & $Wizard @script:wizardParameters

        $script:previewRuntimeDependencies | Should -BeNullOrEmpty
        $script:publishedRuntimeDependencies | Should -BeNullOrEmpty
        $script:previewRuntimeDependencyDefaults.IsAvailable | Should -BeTrue
        $script:publishedRuntimeDependencyDefaults.IsAvailable | Should -BeTrue
        $expectedRepository = if ($Provider -eq 'GitHub') { 'owner/shared' } else { 'shared' }
        $script:sharedDefaultsReads | Should -Contain $expectedRepository
    }

    It 'passes edited runtime dependencies through preview and apply' {
        $script:runtimeDependencyEdit = $true

        $null = & $Wizard @script:wizardParameters

        $script:previewRuntimeDependencies.NodeVersion | Should -Be '22'
        $script:publishedRuntimeDependencies.NodeVersion | Should -Be '22'
        $script:publishedRuntimeDependencyDefaults.NodeVersion | Should -Be '26'
    }

    It 'exposes build, export and deployment tuning in the Advanced submenu' {
        $null = & $Wizard @script:wizardParameters

        $script:setupWizardSteps | Should -Contain 'Advanced'
        foreach ($stepName in @(
                'Version base and branch overrides'
                'Export concurrency'
                'Build concurrency, workarounds and version collision guard'
                'Import timeout'
            )) {
            $script:allSetupWizardSteps | Should -Contain $stepName
        }
        $advancedStep = $script:setupWizardStepByName['Advanced']
        $advancedStep | Should -Not -BeNullOrEmpty
        $script:setupWizardStepSummary['Advanced'] | Should -Match 'build, export and deployment tuning'
    }

    It 'preserves committed tuning when the Advanced step is unchanged' {
        $null = & $Wizard @script:wizardParameters

        $script:previewBuildExportTuning | Should -BeNullOrEmpty
        $script:publishedBuildExportTuning | Should -BeNullOrEmpty
    }

    It 'passes edited tuning through preview and apply' {
        $script:buildExportTuningEdit = $true

        $null = & $Wizard @script:wizardParameters

        $script:previewBuildExportTuning['export.maxParallel'] | Should -Be 6
        $script:publishedBuildExportTuning['export.maxParallel'] | Should -Be 6
        $script:publishedBuildExportTuning['build.versionCollisionGuard'] | Should -BeFalse
    }

    It 'uses the editable shared repository selection for artifact previews' {
        if ($Provider -eq 'GitHub') {
            $script:sharedRepositoryStateForTest = [ordered]@{
                Repository = ''
                Reference = ''
                ValidationError = 'No shared workflow repository is configured.'
            }
            $script:wizardParameters.SharedWorkflowRepository = ''
            $script:wizardParameters.SharedWorkflowReference = ''
            $script:wizardParameters.SharedWorkflowRepositoryState = $script:sharedRepositoryStateForTest
            $sharedRepositoryStep = [pscustomobject]@{
                Name = 'Select shared workflow repository'
                Action = {
                    $script:sharedRepositoryStateForTest.Repository = 'owner/selected'
                    $script:sharedRepositoryStateForTest.Reference = 'stable'
                }
            }
            $sharedRepositoryVersionStep = [pscustomobject]@{
                Name = 'Define shared repository update strategy'
                Action = {}
            }
            Mock Invoke-GitHubBranchAwareSetupApply {
                $script:sharedRepositoryApply = [pscustomobject]@{
                    Repository = $SharedWorkflowRepository
                    Ref = $SharedWorkflowReference
                }
                [pscustomobject]@{ BranchStates = @(); UseImmutableWifSubject = $false; PublishResults = @() }
            }
        }
        else {
            $script:sharedRepositoryStateForTest = [ordered]@{
                Name = 'initial'
                Id = '20'
                Repository = [pscustomobject]@{ Name = 'initial'; Id = '20' }
                Ref = 'main'
                CopyRoot = (Join-Path $repoRoot 'copy-to-your-repo')
            }
            $script:wizardParameters.SharedRepositoryState = $script:sharedRepositoryStateForTest
            $sharedRepositoryStep = [pscustomobject]@{
                Name = 'Select shared repository'
                Action = {
                    $script:sharedRepositoryStateForTest.Name = 'selected'
                    $script:sharedRepositoryStateForTest.Id = '20'
                    $script:sharedRepositoryStateForTest.Repository = [pscustomobject]@{ Name = 'selected'; Id = '20' }
                    $script:sharedRepositoryStateForTest.Ref = 'stable'
                    $script:sharedRepositoryStateForTest.CopyRoot = $script:wizardParameters.MainRepoWorkingRoot
                }
            }
            $sharedRepositoryVersionStep = [pscustomobject]@{
                Name = 'Define shared repository update strategy'
                Action = {}
            }
            Mock Invoke-AzDoBranchAwareSetupApply {
                $script:sharedRepositoryApply = [pscustomobject]@{
                    Repository = $SharedRepositoryName
                    Ref = $SharedRepositoryRef
                    CopyRoot = $CopyRoot
                }
                [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
            }
        }
        $script:wizardParameters.PrerequisiteSteps = @($sharedRepositoryStep, $sharedRepositoryVersionStep)

        $null = & $Wizard @script:wizardParameters

        if ($Provider -eq 'GitHub') {
            $script:setupWizardSteps[0] | Should -Be 'Select shared workflow repository'
            $script:sharedRepositoryPreview.Repository | Should -Be 'owner/selected'
            $script:sharedRepositoryPreview.Ref | Should -Be stable
            $script:sharedRepositoryApply.Repository | Should -Be 'owner/selected'
            $script:sharedRepositoryApply.Ref | Should -Be stable
            $script:setupWizardSteps | Should -Contain 'Select shared workflow repository'
            $script:setupWizardSteps | Should -Contain 'Define shared repository update strategy'
            [System.Array]::IndexOf($script:setupWizardSteps, 'Select shared workflow repository') |
                Should -BeLessThan ([System.Array]::IndexOf($script:setupWizardSteps, 'Define shared repository update strategy'))
        }
        else {
            $script:setupWizardSteps[0] | Should -Be 'Select shared repository'
            $script:sharedRepositoryPreview.Repository | Should -Be selected
            $script:sharedRepositoryPreview.Ref | Should -Be stable
            $script:sharedRepositoryApply.Repository | Should -Be selected
            $script:sharedRepositoryApply.Ref | Should -Be stable
            $script:sharedRepositoryPreview.CopyRoot | Should -Be $script:wizardParameters.MainRepoWorkingRoot
            $script:sharedRepositoryApply.CopyRoot | Should -Be $script:wizardParameters.MainRepoWorkingRoot
            $script:setupWizardSteps | Should -Contain 'Select shared repository'
            $script:setupWizardSteps | Should -Contain 'Define shared repository update strategy'
            [System.Array]::IndexOf($script:setupWizardSteps, 'Select shared repository') |
                Should -BeLessThan ([System.Array]::IndexOf($script:setupWizardSteps, 'Define shared repository update strategy'))
        }

        $script:setupWizardSteps | Should -Contain 'Choose publication method'
        [System.Array]::IndexOf($script:setupWizardSteps, 'Choose publication method') |
            Should -BeGreaterThan ([System.Array]::IndexOf($script:setupWizardSteps, 'Define shared repository update strategy'))
        [System.Array]::IndexOf($script:setupWizardSteps, 'Choose publication method') |
            Should -BeGreaterThan ([System.Array]::IndexOf($script:setupWizardSteps, 'Choose branches and environments'))
    }

    It 'requires mutable state when GitHub shared workflow configuration is empty' -Skip:($Provider -ne 'GitHub') {
        $script:wizardParameters.SharedWorkflowRepository = ''
        $script:wizardParameters.SharedWorkflowReference = ''

        { & $Wizard @script:wizardParameters } |
            Should -Throw '*SharedWorkflowRepositoryState is required when the shared workflow repository or reference is empty*'
    }

    It 'omits unchanged provider resources and never exposes credential values' {
        $script:credential.AuthType = 'Secret'
        $script:credential | Add-Member -NotePropertyName ClientSecret -NotePropertyValue 'must-not-be-shown' -Force
        if ($Provider -eq 'GitHub') {
            $script:wizardParameters.ProviderOptions['GitHubDeploymentPromotionMode'] = 'environment-approval'
            $script:wizardParameters.RequiredReviewerIds = @(42)
            $script:wizardParameters.SharedWorkflowRepositoryState = [ordered]@{
                Repository = 'owner/shared'
                Reference = 'stable'
                ActionsAccessPolicyCheckedDuringSetup = $true
            }
            Mock Get-GitHubEnvironmentState {
                [pscustomobject]@{
                    protection_rules = @(
                        [pscustomobject]@{
                            type = 'required_reviewers'
                            reviewers = @([pscustomobject]@{ type = 'User'; id = 42 })
                        }
                    )
                }
            }
            Mock Test-GitHubActionSecretExistence { return $true }
        }
        else {
            $script:credential.AuthType = 'WIF'
            $script:credential.PSObject.Properties.Remove('ClientSecret')
            Mock Get-VSTeamServiceEndpoint {
                @(
                    [pscustomobject]@{
                        id = '50'
                        name = 'Dev-main'
                        url = 'https://dev.example.com'
                        authorization = [pscustomobject]@{
                            scheme = 'WorkloadIdentityFederation'
                            parameters = [pscustomobject]@{ applicationId = 'app' }
                        }
                    }
                    [pscustomobject]@{
                        id = '51'
                        name = 'TEST'
                        url = 'https://test.example.com'
                        authorization = [pscustomobject]@{
                            scheme = 'WorkloadIdentityFederation'
                            parameters = [pscustomobject]@{ applicationId = 'app' }
                        }
                    }
                )
            }
            $script:wizardParameters.ProviderOptions['InstalledExtensionsDuringSetup'] = @()
        }

        $null = & $Wizard @script:wizardParameters
        $plannedChangeSummary = ($script:reviewResourceChanges | ForEach-Object {
                "$($_.Action) $($_.Resource) $($_.Target): $($_.Details)"
            }) -join '; '
        $resourceNames = @($script:reviewResourceChanges | ForEach-Object { $_.Resource })
        $resourceSummary = ($script:reviewResourceChanges | ForEach-Object {
                "$($_.Action) $($_.Resource) $($_.Target) $($_.Details)"
            }) -join ' '
        $resourceSummary | Should -Not -Match 'must-not-be-shown'
        $script:reviewResourceChangeNote | Should -Be 'The list shows only changes that remain to be made.'

        if ($Provider -eq 'GitHub') {
            $secretChanges = @($script:reviewResourceChanges | Where-Object { $_.Resource -eq 'GitHub environment secret' })
            $secretChanges | Should -HaveCount 2
            $secretChanges.Action | Should -Be @('Update', 'Update')
            $script:reviewResourceChanges.Count | Should -Be 2 -Because "the plan contained: $plannedChangeSummary"
            $resourceNames | Should -Not -Contain 'Dataverse application user'
            $resourceNames | Should -Not -Contain 'Dataverse System Administrator role'
            $resourceNames | Should -Not -Contain 'GitHub environment'
        }
        else {
            $script:reviewResourceChanges.Count | Should -Be 0 -Because "the plan contained: $plannedChangeSummary"
            $resourceNames | Should -Not -Contain 'Azure DevOps YAML pipelines'
            $resourceNames | Should -Not -Contain 'Azure DevOps Build Service permission'
            $resourceNames | Should -Not -Contain 'Azure DevOps service connection'
            $resourceNames | Should -Not -Contain 'Azure DevOps variable group and checks'
        }
    }

    It 'previews committed configuration without invoking publication or provider setup' {
        $script:wizardParameters.ApplyConfig = $true
        $script:wizardParameters.PreviewOnly = $true
        $script:postApplyCalled = $false
        $script:wizardParameters.PostApplyAction = {
            $script:postApplyCalled = $true
        }

        $result = & $Wizard @script:wizardParameters

        $result.PublishResults | Should -BeNullOrEmpty
        $script:postApplyCalled | Should -BeFalse
        $script:reviewResourceChanges | Should -BeNullOrEmpty
        $script:reviewResourceChangeNote | Should -Match 'only modifies repository files'
        Should -Invoke Show-SetupChangeReview -Times 1 -Exactly -ParameterFilter { $PreviewOnly }
        Should -Invoke Confirm-SetupReviewAction -Times 0 -Exactly
        $script:setupWizardCallCount | Should -Be 0
        if ($Provider -eq 'GitHub') {
            Should -Invoke Publish-GitHubBranchSetupChange -Times 0 -Exactly
        }
        else {
            Should -Invoke Publish-AzDoBranchSetupChange -Times 0 -Exactly
        }
    }

    It 'publishes generated changes as a pull request without prompts or the wizard when Commit is used' {
        $script:wizardParameters.ApplyConfig = $true
        $script:wizardParameters.Commit = $true
        $script:postApplyCalled = $false
        $script:wizardParameters.PostApplyAction = {
            $script:postApplyCalled = $true
        }
        Mock Get-BranchTargetedRepoChangePublishPlan { throw 'Publication prompts must not run in Commit mode.' }
        Mock Select-FromMenu { throw 'Menus must not run in Commit mode.' }

        $result = & $Wizard @script:wizardParameters

        $result.PublishResults.ConfiguredBranch | Should -Be 'main'
        $script:postApplyCalled | Should -BeTrue
        if ($Provider -eq 'GitHub') {
            Should -Invoke Publish-GitHubBranchSetupChange -Times 1 -Exactly -ParameterFilter {
                $PublishPlan.Mode -eq 'PullRequest' -and $ConfiguredBranch -eq 'main'
            }
        }
        else {
            Should -Invoke Publish-AzDoBranchSetupChange -Times 1 -Exactly -ParameterFilter {
                $PublishPlan.Mode -eq 'PullRequest' -and $ConfiguredBranch -eq 'main'
            }
        }
        Should -Invoke Get-BranchTargetedRepoChangePublishPlan -Times 0 -Exactly
    }

    It 'runs provider-specific setup as part of the final Apply action' {
        $script:postApplyCalled = $false
        $script:wizardParameters.PostApplyAction = {
            param($setupResult)
            $script:postApplyCalled = $setupResult.BranchStates.Count -gt 0
        }

        $null = & $Wizard @script:wizardParameters
        $script:postApplyCalled | Should -BeTrue
    }

    It 'applies GitHub environment settings in the retryable Apply callback' -Skip:($Provider -ne 'GitHub') {
        Mock Set-GitHubEnvironmentConfiguration {}
        $setupResult = [pscustomobject]@{
            BranchStates = @([pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = $script:dev
                DeploymentEnvironments = @($script:target)
                BuildValidationEnabled = $false
                BuildValidationEnvironmentConfiguration = $null
            })
            UseImmutableWifSubject = $false
        }

        Invoke-GitHubSetupPostApply `
            -SetupResult $setupResult `
            -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $false }) `
            -TenantId 'example.com' `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseGitHubEnvironments $true `
            -UseRepositoryVariablePrefix $true `
            -EnableEnvironmentApprovals $false

        Should -Invoke Set-GitHubEnvironmentConfiguration -Times 2 -Exactly
    }

    It 'leaves the GitHub OIDC setting untouched when the token cannot read it' -Skip:($Provider -ne 'GitHub') {
        Mock Set-GitHubRepositoryImmutableSubject { throw 'An admin-only setting must not be written with a limited token.' }
        Mock Set-GitHubEnvironmentConfiguration {}
        $setupResult = [pscustomobject]@{
            BranchStates = @([pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = $script:dev
                DeploymentEnvironments = @($script:target)
                BuildValidationEnabled = $false
                BuildValidationEnvironmentConfiguration = $null
            })
            UseImmutableWifSubject = $true
        }

        Invoke-GitHubSetupPostApply `
            -SetupResult $setupResult `
            -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $null; OidcSettingsAvailable = $false }) `
            -TenantId 'example.com' `
            -RepoOwner owner `
            -RepoName repo `
            -RepoFullName owner/repo `
            -RepoOwnerId 1 `
            -RepoId 2 `
            -UseGitHubEnvironments $true `
            -UseRepositoryVariablePrefix $true `
            -EnableEnvironmentApprovals $false

        Should -Invoke Set-GitHubRepositoryImmutableSubject -Times 0 -Exactly
        Should -Invoke Set-GitHubEnvironmentConfiguration -Times 2 -Exactly
    }

    It 'registers Azure DevOps resources in the retryable Apply callback' -Skip:($Provider -ne 'Azure DevOps') {
        Mock Initialize-AzDoBuildServiceRepositoryPermission {}
        Mock Initialize-AzDoMainRepositoryPipeline {}
        Set-Item -Path Function:Get-VSTeamBuildDefinition -Value { @() }
        Mock Get-VSTeamBuildDefinition {
            @(
                [pscustomobject]@{ name = 'repo-BUILD'; path = '\repo'; id = 1 }
                [pscustomobject]@{ name = 'repo-EXPORT'; path = '\repo'; id = 2 }
                [pscustomobject]@{ name = 'repo-IMPORT'; path = '\repo'; id = 5 }
                [pscustomobject]@{ name = 'repo-DEPLOY-main'; path = '\repo'; id = 3 }
                [pscustomobject]@{ name = 'repo-COMPARE'; path = '\repo'; id = 4 }
            )
        }
        Mock Initialize-AzDoPipelinePermission {}
        Mock Set-AzDoEnvironmentConfiguration {}
        $setupResult = [pscustomobject]@{
            BranchStates = @([pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = $script:dev
                DeploymentEnvironments = @($script:target)
                BuildValidationEnabled = $false
                BuildValidationEnvironmentConfiguration = $null
            })
        }

        Invoke-AzDoSetupPostApply `
            -SetupResult $setupResult `
            -SelectedProject ([pscustomobject]@{ Name = 'project'; Id = 'project-id' }) `
            -MainRepo ([pscustomobject]@{ Name = 'repo'; Id = 'main-id' }) `
            -SharedRepository ([pscustomobject]@{ Id = 'shared-id' }) `
            -OrganizationName org

        Should -Invoke Initialize-AzDoMainRepositoryPipeline -Times 1 -Exactly -ParameterFilter {
            $YamlFiles -contains 'pipelines/DEPLOY-main.yml' -and $YamlFiles -contains 'pipelines/COMPARE.yml'
        }
        Should -Invoke Initialize-AzDoPipelinePermission -Times 2 -Exactly -ParameterFilter {
            $ResourceType -eq 'repository' -and $PipelineId -eq 4
        }
        Should -Invoke Set-AzDoEnvironmentConfiguration -Times 2 -Exactly
        Should -Invoke Set-AzDoEnvironmentConfiguration -Times 2 -Exactly -ParameterFilter {
            $AnalysisPipeline.id -eq 4
        }
        Should -Invoke Set-AzDoEnvironmentConfiguration -Times 1 -Exactly -ParameterFilter {
            $ImportPipeline.id -eq 5
        }
    }

    It 'configures a branch BUILD environment and a separate baseline' {
        $buildValidationEnvironment = [pscustomobject]@{
            ShortName = 'Build-main'
            FriendlyName = 'Build validation'
            Url = 'https://build.example.com'
            Credentials = $script:credential
            ServiceAccountUPN = 'service@example.com'
        }
        $script:existingState.BuildValidationEnabled = $true
        $script:existingState.BranchStates[0].BuildValidationEnabled = $true
        $script:existingState.BranchStates[0].BuildValidationEnvironmentName = 'Build-main'
        $script:existingState.BranchStates[0].ExistingBuildValidationEnvironment = $buildValidationEnvironment
        $script:mappings[0].BuildValidationEnabled = $true
        $script:mappings[0].BuildValidationEnvironmentName = 'Build-main'
        $script:mappings[0].ExistingBuildValidationEnvironment = $buildValidationEnvironment
        $script:validationEnabled = $true
        $result = & $Wizard @script:wizardParameters
        $result.BuildValidationEnabled | Should -BeTrue
        $result.BuildValidationEnvironmentConfiguration.ShortName | Should -Be 'Build-main'
        $result.BuildValidationBaselineRelease | Should -Be '@TEST'
        Should -Invoke Read-YesNo -Times 0 -Exactly
        $script:environmentWizardBaselineCalls | Should -Be 1
    }

    It 'rejects duplicate deployment targets before review or publishing' {
        $script:mappings += [pscustomobject]@{ BranchName = 'release'; DevEnvironmentConfiguration = $null; ExistingDevEnvironment = $null; Environments = @($script:target) }
        { & $Wizard @script:wizardParameters } | Should -Throw '*only be assigned to one branch*'
        Should -Invoke Show-SetupChangeReview -Times 0 -Exactly
        if ($Provider -eq 'GitHub') { Should -Invoke Publish-GitHubBranchSetupChange -Times 0 -Exactly }
    }

    It 'rejects configured branches without any environment' -Skip:($Provider -ne 'GitHub') {
        $script:mappings = @([pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = $null; ExistingDevEnvironment = $null; Environments = @() })
        { & $Wizard @script:wizardParameters } | Should -Throw '*at least one mapped environment*'
        Should -Invoke Show-SetupChangeReview -Times 0 -Exactly
    }

    It 'skips solution discovery when only deployment targets are configured' {
        $script:mappings[0].DevEnvironmentConfiguration = $null
        $result = & $Wizard @script:wizardParameters
        $result.SolutionSourceBranch | Should -BeNullOrEmpty
        Should -Invoke Get-DataverseSolutionsSelection -Times 0 -Exactly
    }

    It 'does not apply when optional preview fails' {
        Mock Show-SetupChangeReview { throw 'Preview display failed.' }
        { & $Wizard @script:wizardParameters } | Should -Throw '*Preview display failed*'
        if ($Provider -eq 'GitHub') { Should -Invoke Publish-GitHubBranchSetupChange -Times 0 -Exactly }
    }

    It 'runs the DEV and deployment editor callbacks with positional contracts intact' {
        Mock Read-YesNo { $Prompt -like 'Configure a DEV*' }
        Mock Select-BranchEnvironmentMapping {
            $script:branchEditorBuildValidationCalls = 0
            foreach ($mapping in $script:mappings) {
                $mapping.DevEnvironmentConfiguration = & $EditDevEnvironmentScriptBlock @($script:mappings) $mapping
                $mapping.Environments = @(& $EditDeploymentEnvironmentsScriptBlock @($script:mappings) $mapping)
                $buildValidationSettings = & $EditBuildValidationScriptBlock @($script:mappings) $mapping
                [void](Set-BranchBuildValidationMapping -BranchMapping $mapping -BuildValidationSettings $buildValidationSettings)
                $script:branchEditorBuildValidationCalls++
                $mapping
            }
        }
        if ($Provider -eq 'GitHub') {
            Mock Select-ConfiguredDeploymentEnvironment {
                $added = & $AddEnvironmentScriptBlock @()
                $edited = & $EditEnvironmentScriptBlock @($added) $added 0
                $edited
            }
            Mock Read-TextWithDefault { if ($DefaultValue) { $DefaultValue } else { 'TEST' } }
        }
        else {
            Mock Get-DataverseEnvironmentsSelection { $script:target }
        }
        $result = & $Wizard @script:wizardParameters
        $result.BranchStates[0].DevEnvironmentConfiguration.ShortName | Should -Be 'Dev-main'
        $result.BranchStates[0].DeploymentEnvironments[0].ShortName | Should -Be TEST
        $result.SolutionSourceBranch | Should -Be main
        $script:branchEditorBuildValidationCalls | Should -Be 1
    }

    It 'opens the DEV detail menu with the enable step when the saved branch has no DEV environment' {
        $script:existingState.DevEnvironment = $null
        if ($Provider -eq 'GitHub') {
            $script:existingState.DeploymentBranchMappings[0].ExistingDevEnvironment = $null
        }
        else {
            $script:existingState.BranchStates[0].ExistingDevEnvironment = $null
        }
        $script:mappings[0].DevEnvironmentConfiguration = $null
        $script:mappings[0].ExistingDevEnvironment = $script:dev
        Mock Select-BranchEnvironmentMapping {
            $mapping = $script:mappings[0]
            $null = & $EditDevEnvironmentScriptBlock @($script:mappings) $mapping
            return @($mapping)
        }

        $null = & $Wizard @script:wizardParameters

        Should -Invoke Invoke-SetupEnvironmentConfigurationWizard -Times 1 -Exactly -ParameterFilter {
            $OptionalConfiguration -and $InitialTargetName -like 'Dev-*'
        }
        Should -Invoke Read-YesNo -Times 0 -Exactly -ParameterFilter {
            $Prompt -like 'Configure a DEV*'
        }
    }

    It 'applies target-name callbacks when adding and editing deployment environments' -Skip:($Provider -ne 'GitHub') {
        $script:environmentTargetNames = @()
        Mock Invoke-SetupEnvironmentConfigurationWizard {
            $targetName = if ([string]::IsNullOrWhiteSpace([string]$InitialTargetName)) { 'UAT' } else { [string]$InitialTargetName }
            if ($SelectTargetNameAction) {
                $targetName = & $SelectTargetNameAction ([pscustomobject]@{
                    ShortName = $targetName
                    Url = 'https://uat.example.com'
                })
                $script:environmentTargetNames += $targetName
            }

            return [pscustomobject]@{
                ShortName = $targetName
                FriendlyName = 'User Acceptance Testing'
                Url = 'https://uat.example.com'
                Credentials = $script:credential
                ServiceAccountUPN = 'service@example.com'
            }
        }
        Mock Select-BranchEnvironmentMapping {
            $mapping = $script:mappings[0]
            $mapping.Environments = @(& $EditDeploymentEnvironmentsScriptBlock @($script:mappings) $mapping)
            return @($mapping)
        }
        Mock Select-ConfiguredDeploymentEnvironment {
            $added = & $AddEnvironmentScriptBlock @()
            $edited = & $EditEnvironmentScriptBlock @($added, $script:target) $added 0
            return @($edited)
        }
        $bindingOverrides = Get-Variable -Name SetupCommandBindingOverrides -Scope Global -ValueOnly
        $bindingOverrides['Read-TextWithDefault'] = {
                [CmdletBinding()]
                param($Prompt, $DefaultValue, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
                $null = @($Prompt, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
                if ($DefaultValue) { return $DefaultValue }
                return 'UAT'
        }

        try {
            $result = & $Wizard @script:wizardParameters
        }
        finally {
            Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
        }

        $result.BranchStates[0].DeploymentEnvironments.Count | Should -Be 1
        $result.BranchStates[0].DeploymentEnvironments[0].ShortName | Should -Be 'UAT'
        $script:environmentTargetNames | Should -Be @('UAT', 'UAT')
    }

    It 'keeps Apply unavailable when an existing GitHub deployment environment is missing <MissingPart>' -ForEach @(
        @{ MissingPart = 'target name'; MissingField = 'ShortName' }
        @{ MissingPart = 'Dataverse environment'; MissingField = 'Url' }
        @{ MissingPart = 'credentials'; MissingField = 'Credentials' }
        @{ MissingPart = 'service account'; MissingField = 'ServiceAccountUPN' }
        @{ MissingPart = 'provider configuration'; MissingField = 'ConfigurationPending' }
    ) -Skip:($Provider -ne 'GitHub') {
        switch ($MissingField) {
            'ShortName' { $script:target.ShortName = '' }
            'Url' { $script:target.Url = '' }
            'Credentials' { $script:target.Credentials = $null }
            'ServiceAccountUPN' { $script:target.ServiceAccountUPN = '' }
            'ConfigurationPending' { $script:target | Add-Member -NotePropertyName ConfigurationPending -NotePropertyValue $true -Force }
        }
        $script:branchStepReturnedToMenu = $false
        $script:applyActionCalled = $false
        $script:branchMenuItems = @()
        $script:incompleteWarning = @()
        Mock Write-Host { $script:incompleteWarning += [string]$Object }
        Mock Invoke-SetupWizard {
            $branchStep = @($Steps | Where-Object { $_.Name -eq 'Choose branches and environments' })[0]
            $script:branchMenuItems = @(& $branchStep.SubItems)
            try {
                & $branchStep.Action | Out-Null
            }
            catch {
                if (Test-IsSetupWizardBackException -Exception $_.Exception) {
                    $script:branchStepReturnedToMenu = $true
                    return $null
                }
                throw
            }

            $script:applyActionCalled = $true
            & $ApplyAction
        }

        $null = & $Wizard @script:wizardParameters

        $deploymentMenuItem = @($script:branchMenuItems | Where-Object { $_.Target.Kind -eq 'DeploymentEnvironment' })
        $deploymentMenuItem.Count | Should -Be 1
        ($script:incompleteWarning -join ' ') | Should -Match ([regex]::Escape($MissingPart))
        $script:branchStepReturnedToMenu | Should -BeTrue
        $script:applyActionCalled | Should -BeFalse
        Should -Invoke Get-BranchTargetedRepoChangePublishPlan -Times 0 -Exactly
    }

    It 'leaves BUILD validation disabled when environment detail editing is cancelled' {
        $script:validationEnabled = $true
        Mock Invoke-SetupEnvironmentConfigurationWizard { $null }
        $result = & $Wizard @script:wizardParameters
        $result.BranchStates[0].BuildValidationEnabled | Should -BeFalse
        $result.BranchStates[0].BuildValidationEnvironmentConfiguration | Should -BeNullOrEmpty
    }

    It 'tries DEV environments in branch order and stops at the first with user solutions' {
        $releaseDev = [pscustomobject]@{
            ShortName = 'Dev-release'
            FriendlyName = 'Release development'
            Url = 'https://release-dev.example.com'
            Credentials = $script:credential
            ServiceAccountUPN = 'service@example.com'
        }
        $script:mappings += [pscustomobject]@{ BranchName = 'release'; DevEnvironmentConfiguration = $releaseDev; ExistingDevEnvironment = $releaseDev; Environments = @() }
        $script:solutionDiscoveryUrls = @()
        Mock Get-DataverseSolutionsSelection {
            if ($DiscoveryOnly) {
                $script:solutionDiscoveryUrls += $ExistingEnvironmentUrl
                return [pscustomobject]@{
                    HasEligibleSolutions = ($ExistingEnvironmentUrl -eq $releaseDev.Url)
                    AvailableSolutions = if ($ExistingEnvironmentUrl -eq $releaseDev.Url) { @([pscustomobject]@{ uniquename = 'Example'; friendlyname = 'Example' }) } else { @() }
                    Connection = [pscustomobject]@{ ConnectedOrgFriendlyName = 'Development' }
                }
            }

            [pscustomobject]@{
                HasEligibleSolutions = $true
                Solutions = @([pscustomobject]@{ name = 'Example' })
                SolutionRecords = @([pscustomobject]@{ uniquename = 'Example' })
            }
        }
        $result = & $Wizard @script:wizardParameters
        $result.BranchStates.Count | Should -Be 2
        $result.SolutionSourceBranch | Should -Be release
        $script:solutionDiscoveryUrls | Should -Be @($script:dev.Url, $releaseDev.Url)
        Should -Invoke Get-DataverseSolutionsSelection -Times 1 -Exactly -ParameterFilter { -not $DiscoveryOnly -and $ExistingEnvironmentUrl -eq 'https://release-dev.example.com' }
    }

    It 'preserves existing solution configuration when no branch DEV environment has user solutions' {
        $releaseDev = [pscustomobject]@{
            ShortName = 'Dev-release'
            FriendlyName = 'Release development'
            Url = 'https://release-dev.example.com'
            Credentials = $script:credential
            ServiceAccountUPN = 'service@example.com'
        }
        $script:mappings += [pscustomobject]@{ BranchName = 'release'; DevEnvironmentConfiguration = $releaseDev; ExistingDevEnvironment = $releaseDev; Environments = @() }
        Mock Get-DataverseSolutionsSelection {
            [pscustomobject]@{
                HasEligibleSolutions = $false
                AvailableSolutions = @()
                Connection = [pscustomobject]@{ ConnectedOrgFriendlyName = 'Development' }
            }
        } -ParameterFilter { $DiscoveryOnly }

        $result = & $Wizard @script:wizardParameters

        $result.SolutionSourceBranch | Should -BeNullOrEmpty
        Should -Invoke Get-DataverseSolutionsSelection -Times 2 -Exactly -ParameterFilter { $DiscoveryOnly }
        Should -Invoke Get-DataverseSolutionsSelection -Times 0 -Exactly -ParameterFilter { -not $DiscoveryOnly }
    }

    It 'makes settings, solutions, Dynamics 365 apps and data optional with direct add subitems' {
        Mock Invoke-SetupWizard {
            $steps = @($Steps)
            $script:optionalStepNames = @($steps.Name)
            $script:optionalBranchStep = @($steps | Where-Object { $_.Name -eq 'Choose branches and environments' })[0]
            $script:optionalSettingsStep = @($steps | Where-Object { $_.Name -eq 'Configure environment settings' })[0]
            $script:optionalSolutionsStep = @($steps | Where-Object { $_.Name -eq 'Configure solutions' })[0]
            $script:optionalD365AppsStep = @($steps | Where-Object { $_.Name -eq 'Configure Dynamics 365 apps' })[0]
            $script:optionalCheckerStep = @($steps | Where-Object { $_.Name -eq 'Configure Solution Checker' })[0]
            $script:optionalComponentStep = @($steps | Where-Object { $_.Name -eq 'Configure plug-ins, Code Apps and web resources' })[0]
            $script:optionalDataStep = @($steps | Where-Object { $_.Name -eq 'Configure data' })[0]
            $script:optionalSubItemLabels = [ordered]@{
                Branch    = @(& $script:optionalBranchStep.SubItems | ForEach-Object { $_.Label })
                Settings  = @(& $script:optionalSettingsStep.SubItems | ForEach-Object { $_.Label })
                Solutions = @(& $script:optionalSolutionsStep.SubItems | ForEach-Object { $_.Label })
                D365Apps  = @(& $script:optionalD365AppsStep.SubItems | ForEach-Object { $_.Label })
                Component = @(& $script:optionalComponentStep.SubItems | ForEach-Object { $_.Label })
                Data      = @(& $script:optionalDataStep.SubItems | ForEach-Object { $_.Label })
            }
            $script:optionalSolutionWarning = @(& $script:optionalSolutionsStep.Warning) -join ' '
            [pscustomobject]@{ BranchStates = @(); PublishResults = @() }
        }

        $null = & $Wizard @script:wizardParameters

        $script:optionalSettingsStep.IsOptional | Should -BeTrue
        $script:optionalSolutionsStep.IsOptional | Should -BeTrue
        $script:optionalD365AppsStep.IsOptional | Should -BeTrue
        $script:optionalCheckerStep.IsOptional | Should -BeTrue
        $script:optionalComponentStep.IsOptional | Should -BeTrue
        $script:optionalDataStep.IsOptional | Should -BeTrue
        $script:optionalSubItemLabels.Branch | Should -Contain 'Add a branch mapping'
        $script:optionalSubItemLabels.Branch | Should -Contain 'Add a deployment environment'
        $script:optionalSubItemLabels.Settings | Should -Contain 'Add setting'
        $script:optionalSubItemLabels.Solutions | Should -Contain 'Add solution'
        $script:optionalSubItemLabels.D365Apps | Should -Contain 'Add an app'
        $script:optionalSubItemLabels.Component | Should -Contain 'Add a mapping'
        $script:optionalSubItemLabels.Component | Should -Contain 'Add a Code App'
        $script:optionalSubItemLabels.Data | Should -Contain 'Add a data entry'
        $script:optionalSolutionWarning | Should -Match '^\[ALM-004\] No solution is selected'
        [Array]::IndexOf($script:optionalStepNames, 'Configure solutions') |
            Should -BeLessThan ([Array]::IndexOf($script:optionalStepNames, 'Configure Dynamics 365 apps'))
        [Array]::IndexOf($script:optionalStepNames, 'Configure Dynamics 365 apps') |
            Should -BeLessThan ([Array]::IndexOf($script:optionalStepNames, 'Configure Solution Checker'))
        [Array]::IndexOf($script:optionalStepNames, 'Configure Solution Checker') |
            Should -BeLessThan ([Array]::IndexOf($script:optionalStepNames, 'Configure environment settings'))
    }

    It 'gates feature steps from the target version profile and explains the upgrade' {
        if ($Provider -eq 'GitHub') {
            $script:wizardParameters.SharedWorkflowRepositoryState = [ordered]@{ Repository = 'owner/shared'; Reference = 'v1.26.1' }
            $script:wizardParameters.SharedWorkflowReference = 'v1.26.1'
        }
        else {
            $script:wizardParameters.SharedRepositoryState.Ref = 'v1.26.1'
            $script:wizardParameters.SharedRepositoryRef = 'v1.26.1'
        }

        $null = & $Wizard @script:wizardParameters

        # The first release that has each feature, not the first one the catalog happens to name.
        $firstReleases = [ordered]@{
            'Configure Dataverse requirement' = 'v1.54.0'
            'Configure Dynamics 365 apps' = 'v1.37.1'
            'Configure Solution Checker' = 'v1.37.1'
            'Configure SharePoint PnP templates' = 'v1.27.0'
            'Configure classic Power Pages sites' = 'v1.27.0'
        }
        foreach ($stepName in $firstReleases.Keys) {
            $step = $script:setupWizardStepByName[$stepName]
            $reason = Get-SetupWizardStepUnavailableReason -Step $step
            $reason | Should -Match 'not supported by ALM4Dataverse v1\.26\.1'
            $reason | Should -Match "Upgrade the ALM4Dataverse version to $([regex]::Escape($firstReleases[$stepName])) or later"
            (Get-SetupWizardStepUnavailableWarning -Step $step) | Should -Be ''
        }
        $supportedStep = $script:setupWizardStepByName['Configure data']
        (Get-SetupWizardStepUnavailableReason -Step $supportedStep) | Should -Be ''
        $runnerStep = @($script:nestedWizardSteps | Where-Object { $_.Name -eq 'Configure job runners' })[0]
        $runnerStep | Should -Not -BeNullOrEmpty
        (Get-SetupWizardStepUnavailableReason -Step $runnerStep) | Should -Match 'job runner configuration.*v1\.37\.1'
        $runtimeStep = @($script:nestedWizardSteps | Where-Object { $_.Name -eq 'PAC CLI version' })[0]
        (Get-SetupWizardStepUnavailableReason -Step $runtimeStep) | Should -Be ''
    }

    It 'warns for an unavailable feature only when its configuration has custom values' {
        $configRoot = if ($Provider -eq 'GitHub') { $script:wizardParameters.CloneRoot } else { $script:wizardParameters.MainRepoWorkingRoot }
        Set-Content -LiteralPath (Join-Path $configRoot 'alm-config.psd1') -Value "@{ d365Apps = @(@{ uniqueName = 'CustomerService'; minimumVersion = '9.2.0' }) }"
        if ($Provider -eq 'GitHub') {
            $script:wizardParameters.SharedWorkflowRepositoryState = [ordered]@{ Repository = 'owner/shared'; Reference = 'v1.26.1' }
            $script:wizardParameters.SharedWorkflowReference = 'v1.26.1'
        }
        else {
            $script:wizardParameters.SharedRepositoryState.Ref = 'v1.26.1'
            $script:wizardParameters.SharedRepositoryRef = 'v1.26.1'
        }

        $null = & $Wizard @script:wizardParameters

        $configuredStep = $script:setupWizardStepByName['Configure Dynamics 365 apps']
        (Get-SetupWizardStepUnavailableReason -Step $configuredStep) | Should -Match 'not supported by ALM4Dataverse v1\.26\.1'
        (Get-SetupWizardStepUnavailableWarning -Step $configuredStep) | Should -Match 'custom configuration in alm-config\.psd1'
        $plainStep = $script:setupWizardStepByName['Configure Solution Checker']
        (Get-SetupWizardStepUnavailableReason -Step $plainStep) | Should -Match 'not supported by ALM4Dataverse v1\.26\.1'
        (Get-SetupWizardStepUnavailableWarning -Step $plainStep) | Should -Be ''
    }

    It 'shows Package Deployer runner and feature warnings in setup steps' {
        $configRoot = if ($Provider -eq 'GitHub') { $script:wizardParameters.CloneRoot } else { $script:wizardParameters.MainRepoWorkingRoot }
        $runnerBlock = if ($Provider -eq 'GitHub') {
            "runner = @{ GitHub = @{ default = @{ runsOn = @('ubuntu-latest') } } }"
        }
        else {
            "runner = @{ azDO = @{ default = @{ pool = @{ vmImage = 'ubuntu-latest' } } } }"
        }
        Set-Content -LiteralPath (Join-Path $configRoot 'alm-config.psd1') -Value @"
@{
    usePackageDeployer = `$true
    pacCliVersion = 'prerelease'
    solutions = @(@{ name = 'Core'; deployUnmanaged = `$true })
    $runnerBlock
}
"@
        $script:wizardParameters.ProviderOptions['runner'] = Get-SetupRunnerConfiguration -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $configRoot 'alm-config.psd1'))

        $script:capturePackageDeployerWarnings = $true
        try {
            $null = & $Wizard @script:wizardParameters
        }
        finally {
            $script:capturePackageDeployerWarnings = $false
        }

        $script:advancedPackageDeployerWarning | Should -Match 'Review 4 Package Deployer warning\(s\): \[ALM-118\]'
        $script:advancedPackageDeployerWarning | Should -Match '\(\+3 more\)'
        $script:advancedPackageDeployerWarning | Should -Match 'Windows'
        $script:nestedPackageDeployerRunnerWarning | Should -Match 'ALM-118'
        $script:nestedPackageDeployerRunnerWarning | Should -Not -Match 'ALM-119'
        $script:nestedPackageDeployerBuildWarning | Should -Match 'ALM-119'
        $script:nestedPackageDeployerBuildWarning | Should -Not -Match 'ALM-118'
    }

    It 'preloads configured solutions before the optional step is opened' {
        $configRoot = if ($Provider -eq 'GitHub') { $script:wizardParameters.CloneRoot } else { $script:wizardParameters.MainRepoWorkingRoot }
        Set-Content -LiteralPath (Join-Path $configRoot 'alm-config.psd1') -Value "@{ solutions = @(@{ name = 'SavedSolution' }) }"
        $script:solutionDiscoveryCalls = @()
        $bindingOverrides = Get-Variable -Name SetupCommandBindingOverrides -Scope Global -ValueOnly
        $bindingOverrides['Get-DataverseSolutionsSelection'] = {
            param($ExistingEnvironmentUrl, $ExistingEnvironmentConfiguration, [switch]$UseConfiguredEnvironment, [switch]$DiscoveryOnly)
            $null = @($ExistingEnvironmentConfiguration, $UseConfiguredEnvironment)
            $script:solutionDiscoveryCalls += $ExistingEnvironmentUrl
            if (-not $DiscoveryOnly) {
                throw 'Expected discovery-only solution loading.'
            }
            [pscustomobject]@{
                HasEligibleSolutions = $true
                AvailableSolutions = @([pscustomobject]@{ uniquename = 'SavedSolution' })
                Connection = [pscustomobject]@{ ConnectedOrgFriendlyName = 'Development' }
                EnvironmentUrl = $ExistingEnvironmentUrl
                EnvironmentFriendlyName = 'Development'
            }
        }
        if ($Provider -eq 'GitHub') {
            Mock Initialize-GitHubDataverseRuntimeValueState {}
        }
        else {
            Mock Initialize-AzDoDataverseRuntimeValueState {}
        }
        $script:runtimeValueRequirementCalls = @()
        $script:captureRuntimeRequirementWarning = $true
        $bindingOverrides['Get-SetupDataverseRuntimeValueRequirement'] = {
            param($Connection, $SolutionRecords)
            $null = $Connection
            $script:runtimeValueRequirementCalls += @($SolutionRecords)
            @($SolutionRecords | ForEach-Object {
                [pscustomobject]@{
                    RuntimeName = "DataverseEnvVar_$($_.uniquename)"
                    HasDefaultValue = $false
                }
            })
        }
        try {
            $null = & $Wizard @script:wizardParameters
        }
        finally {
            $script:captureRuntimeRequirementWarning = $false
        }
        $branchMenuItems = $script:setupWizardStepSubItems['Choose branches and environments']

        $script:solutionDiscoveryCalls | Should -Be @('https://dev.example.com')
        $script:runtimeRequirementWarning | Should -Not -Match 'Environment values for solution\(s\) .* could not be checked'
        $script:runtimeValueRequirementCalls.Count | Should -Be 1
        ($branchMenuItems | Where-Object {
                $_.Target.Kind -eq 'DevEnvironment'
            }).Target.EnvironmentName | Should -Be 'Dev-main'
        ($branchMenuItems | Where-Object {
                $_.Target.Kind -eq 'DataverseRuntimeValues'
                }).Label | Should -Contain 'Environment values: action needed (1 missing: DataverseEnvVar_SavedSolution)'
        $script:setupWizardStepSummary['Configure solutions'] | Should -Match 'SavedSolution'
        ($script:setupWizardStepSubItems['Configure solutions'] | ForEach-Object { $_.Label }) |
            Should -Contain 'SavedSolution'
    }

    It 'keeps per-branch environment settings inside the branch and environment step' {
        $null = & $Wizard @script:wizardParameters

        $script:setupWizardSteps | Should -Contain 'Choose branches and environments'
        $script:setupWizardSteps | Should -Not -Contain 'Continue DEV access'
        $script:setupWizardSteps | Should -Not -Contain 'Configure DEV environments'
        $script:setupWizardSteps | Should -Not -Contain 'Configure deployment environments'
        $script:setupWizardSteps | Should -Not -Contain 'Configure BUILD validation'
        $script:branchEditorCallbacks.DevEnvironment | Should -BeTrue
        $script:branchEditorCallbacks.DeploymentEnvironments | Should -BeTrue
        $script:branchEditorCallbacks.BuildValidation | Should -BeTrue
    }

    It 'keeps default-branch workflow availability and retires removed branch deployment workflows' -Skip:($Provider -ne 'GitHub') {
        $script:existingState.DeploymentBranchMappings += [pscustomobject]@{ BranchName = 'retired'; Environments = @(); ExistingDevEnvironment = $null }
        $script:mappings = @([pscustomobject]@{ BranchName = 'release'; DevEnvironmentConfiguration = $script:dev; ExistingDevEnvironment = $script:dev; Environments = @($script:target) })
        $script:wizardParameters.ProviderOptions['GitHubUseEnvironments'] = $false
        $result = & $Wizard @script:wizardParameters
        $result.BranchStates[0].BranchName | Should -Be release
        $result.PublishResults.ConfiguredBranch | Should -Be 'main'
        Should -Invoke Publish-GitHubBranchSetupChange -Times 1 -Exactly -ParameterFilter {
            $ConfiguredBranch -eq 'main' -and @($DeployWorkflowBranchDefinitions).Count -eq 2
        }
    }
}

Describe 'GitHub branch-aware setup apply' {
    BeforeAll {
        $repositoryRoot = Split-Path $PSScriptRoot -Parent
        $ast = Get-SetupProviderAst -RepositoryRoot $repositoryRoot -EntryPoint 'setup-github.ps1'
        foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
            Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
        }
    }

    It 'loads existing configuration from the selected repository clone' {
        $cloneRoot = Join-Path $TestDrive 'github-apply'
        $script:existingConfigurationPath = $null
        Mock Assert-SetupGitHubDeploymentStrategy {}
        Mock Get-GitHubSetupRemovedBranchName { @() }
        Mock Get-AlmSetupBuildValidationEnvironmentMap { [ordered]@{} }
        Mock Get-OptionalAlmConfigForSetup {
            param($ConfigPath)
            $script:existingConfigurationPath = $ConfigPath
            [ordered]@{}
        }
        Mock Get-AlmSetupConfiguration { [ordered]@{} }
        Mock Get-GitHubSetupDeployWorkflowDefinition { @() }
        Mock Invoke-WithErrorHandling {
            [pscustomobject]@{
                BranchName = 'main'
                TargetBranch = 'main'
                PullRequestUrl = $null
                Mode = 'Direct'
                HasChanges = $true
            }
        }

        $wizardState = [pscustomobject]@{
            BranchStates = @([pscustomobject]@{
                BranchName = 'main'
                BuildValidationEnabled = $false
                BuildValidationEnvironmentConfiguration = $null
                BuildValidationBaselineRelease = ''
            })
            UseImmutableWifSubject = $true
            SolutionResult = $null
            SolutionSourceBranch = $null
            DataEntriesChanged = $false
            SolutionCheckerSettingsConfigured = $false
            AssetsAndHooksChanged = $false
            BuildExportTuningChanged = $false
            BuildExportTuning = $null
            PublishPlan = [pscustomobject]@{ TargetBranch = 'main' }
        }

        Invoke-GitHubBranchAwareSetupApply `
            -CloneRoot $cloneRoot `
            -CopyRoot (Join-Path $repositoryRoot 'copy-to-your-repo') `
            -DefaultBranch 'main' `
            -ExistingSetupState ([pscustomobject]@{}) `
            -SharedWorkflowRepository 'owner/shared' `
            -SharedWorkflowReference 'stable' `
            -PromotionMode 'manual-gate-tag' `
            -WizardState $wizardState `
            -ProviderOptions ([ordered]@{}) | Out-Null

        $script:existingConfigurationPath | Should -Be (Join-Path $cloneRoot 'alm-config.psd1')
    }
}

Describe 'Provider setup artifact preview scopes' {
    BeforeAll {
        $repositoryRoot = Split-Path $PSScriptRoot -Parent
        foreach ($scriptName in @('setup-github.ps1', 'setup-azdo.ps1')) {
            $ast = Get-SetupProviderAst -RepositoryRoot $repositoryRoot -EntryPoint $scriptName
            foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
                Set-Item -Path "Function:$($definition.Name)" -Value $definition.Body.GetScriptBlock()
            }
        }

    }

    It 'compares the complete GitHub scaffold scope without changing the source repository' {
        $repositoryRoot = Join-Path $TestDrive 'github-preview/repository'
        $copyRoot = Join-Path $TestDrive 'github-preview/scaffold'
        foreach ($relativeDirectory in @('.github/workflows', 'pipelines', 'data')) {
            New-Item -ItemType Directory -Path (Join-Path $repositoryRoot $relativeDirectory) -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $copyRoot $relativeDirectory) -Force | Out-Null
        }
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot '.github/workflows/BUILD.yml'), 'old workflow')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'pipelines/removed.yml'), 'obsolete pipeline')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'data/existing.txt'), 'preserved data')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'AGENTS.md'), 'old instructions')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'alm-config.psd1'), 'old config')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'README.md'), 'outside comparison scope')
        [System.IO.File]::WriteAllText((Join-Path $copyRoot 'AGENTS.md'), 'scaffold instructions')
        $fixture = [pscustomobject]@{
            RepositoryRoot = $repositoryRoot
            CopyRoot = $copyRoot
        }
        Mock Get-AlmSetupConfiguration { [ordered]@{} }
        Mock Get-AlmSetupBuildValidationEnvironmentMap { [ordered]@{} }
        Mock Get-GitHubSetupRemovedBranchName { @() }
        Mock Get-GitHubSetupDeployWorkflowDefinition { @() }
        Mock Invoke-GitHubSetupArtifactGeneration {
            $script:previewGeneratorSawAllRoots = @(
                (Test-Path -LiteralPath (Join-Path $RepoRoot '.github/workflows/BUILD.yml'))
                (Test-Path -LiteralPath (Join-Path $RepoRoot 'pipelines/removed.yml'))
                (Test-Path -LiteralPath (Join-Path $RepoRoot 'data/existing.txt'))
                (Test-Path -LiteralPath (Join-Path $RepoRoot 'AGENTS.md'))
                (Test-Path -LiteralPath (Join-Path $RepoRoot 'alm-config.psd1'))
            ) -notcontains $false
            [System.IO.File]::WriteAllText((Join-Path $RepoRoot '.github/workflows/BUILD.yml'), 'new workflow')
            [System.IO.File]::WriteAllText((Join-Path $RepoRoot 'data/added.txt'), 'new data')
            [System.IO.File]::WriteAllText((Join-Path $RepoRoot 'AGENTS.md'), 'new instructions')
            [System.IO.File]::WriteAllText((Join-Path $RepoRoot 'alm-config.psd1'), 'new config')
            Remove-Item -LiteralPath (Join-Path $RepoRoot 'pipelines/removed.yml') -Force
        }

        $preview = Get-GitHubSetupArtifactsPreview `
            -RepoRoot $fixture.RepositoryRoot `
            -CopyRoot $fixture.CopyRoot `
            -DefaultBranch main `
            -Repository owner/shared `
            -Ref stable `
            -PromotionMode manual-gate-tag `
            -ExistingSetupState ([pscustomobject]@{}) `
            -BranchStates @([pscustomobject]@{ BranchName = 'main'; DeploymentEnvironments = @() }) `
            -ProviderOptions ([ordered]@{}) `
            -SolutionResult $null

        $script:previewGeneratorSawAllRoots | Should -BeTrue
        ($preview.FileChanges | Where-Object Path -eq '.github/workflows/BUILD.yml').Status | Should -Be Modified
        ($preview.FileChanges | Where-Object Path -eq 'data/added.txt').Status | Should -Be Added
        ($preview.FileChanges | Where-Object Path -eq 'pipelines/removed.yml').Status | Should -Be Deleted
        ($preview.FileChanges | Where-Object Path -eq 'AGENTS.md').Status | Should -Be Modified
        ($preview.FileChanges | Where-Object Path -eq 'alm-config.psd1').Status | Should -Be Modified
        [System.IO.File]::ReadAllText((Join-Path $fixture.RepositoryRoot '.github/workflows/BUILD.yml')) | Should -Be 'old workflow'
        [System.IO.File]::ReadAllText((Join-Path $fixture.RepositoryRoot 'README.md')) | Should -Be 'outside comparison scope'
    }

    It 'keeps existing scaffold bytes when content only differs by line endings' {
        $sourceRoot = Join-Path $TestDrive 'scaffold-line-ending/source'
        $targetRoot = Join-Path $TestDrive 'scaffold-line-ending/target'
        foreach ($root in @($sourceRoot, $targetRoot, (Join-Path $sourceRoot '.github/workflows'), (Join-Path $targetRoot '.github/workflows'))) {
            New-Item -ItemType Directory -Path $root -Force | Out-Null
        }
        [System.IO.File]::WriteAllText((Join-Path $sourceRoot '.github/workflows/SCAFFOLD.yml'), "name: SCAFFOLD`non: push`n")
        $workflowPath = Join-Path $targetRoot '.github/workflows/SCAFFOLD.yml'
        [System.IO.File]::WriteAllText($workflowPath, "name: SCAFFOLD`r`non: push`r`n")
        $originalWorkflowContent = [System.IO.File]::ReadAllText($workflowPath)
        [System.IO.File]::WriteAllText((Join-Path $sourceRoot 'edit-alm-config.ps1'), "param()`nWrite-Host 'setup'`n")
        $scriptPath = Join-Path $targetRoot 'edit-alm-config.ps1'
        [System.IO.File]::WriteAllText($scriptPath, "param()`r`nWrite-Host 'setup'`r`n")
        $originalScriptContent = [System.IO.File]::ReadAllText($scriptPath)

        Copy-WorkflowTemplatesToRepo `
            -SourceRoot $sourceRoot `
            -TargetRoot $targetRoot `
            -SharedWorkflowRepository 'owner/shared' `
            -SharedWorkflowRef 'stable'

        [System.IO.File]::ReadAllText($workflowPath) | Should -BeExactly $originalWorkflowContent
        [System.IO.File]::ReadAllText($scriptPath) | Should -BeExactly $originalScriptContent
    }

    It 'compares the complete Azure DevOps scaffold scope without changing the source repository' {
        $repositoryRoot = Join-Path $TestDrive 'azdo-preview/repository'
        $copyRoot = Join-Path $TestDrive 'azdo-preview/scaffold'
        foreach ($relativeDirectory in @('.github/workflows', 'pipelines', 'data')) {
            New-Item -ItemType Directory -Path (Join-Path $repositoryRoot $relativeDirectory) -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $copyRoot $relativeDirectory) -Force | Out-Null
        }
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot '.github/workflows/BUILD.yml'), 'old workflow')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'pipelines/removed.yml'), 'obsolete pipeline')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'data/existing.txt'), 'preserved data')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'AGENTS.md'), 'old instructions')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'alm-config.psd1'), 'old config')
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'README.md'), 'outside comparison scope')
        [System.IO.File]::WriteAllText((Join-Path $copyRoot 'AGENTS.md'), 'scaffold instructions')
        $fixture = [pscustomobject]@{
            RepositoryRoot = $repositoryRoot
            CopyRoot = $copyRoot
        }
        Mock Get-AlmSetupConfiguration { [ordered]@{} }
        Mock Get-AlmSetupBuildValidationEnvironmentMap { [ordered]@{} }
        Mock Invoke-AzDoSetupArtifactGeneration {
            $script:previewGeneratorSawAllRoots = @(
                (Test-Path -LiteralPath (Join-Path $RepoRoot '.github/workflows/BUILD.yml'))
                (Test-Path -LiteralPath (Join-Path $RepoRoot 'pipelines/removed.yml'))
                (Test-Path -LiteralPath (Join-Path $RepoRoot 'data/existing.txt'))
                (Test-Path -LiteralPath (Join-Path $RepoRoot 'AGENTS.md'))
                (Test-Path -LiteralPath (Join-Path $RepoRoot 'alm-config.psd1'))
            ) -notcontains $false
            [System.IO.File]::WriteAllText((Join-Path $RepoRoot '.github/workflows/BUILD.yml'), 'new workflow')
            [System.IO.File]::WriteAllText((Join-Path $RepoRoot 'data/added.txt'), 'new data')
            [System.IO.File]::WriteAllText((Join-Path $RepoRoot 'AGENTS.md'), 'new instructions')
            [System.IO.File]::WriteAllText((Join-Path $RepoRoot 'alm-config.psd1'), 'new config')
            Remove-Item -LiteralPath (Join-Path $RepoRoot 'pipelines/removed.yml') -Force
            New-Item -ItemType Directory -Path (Join-Path $RepoRoot 'pipelines') -Force | Out-Null
        }

        $preview = Get-AzDoSetupArtifactsPreview `
            -RepoRoot $fixture.RepositoryRoot `
            -CopyRoot $fixture.CopyRoot `
            -MainRepo ([pscustomobject]@{ Name = 'sample-app' }) `
            -SharedRepositoryName ALM4Dataverse `
            -SharedRepositoryRef stable `
            -UseAlm4DataverseExtension $true `
            -BranchStates @([pscustomobject]@{ BranchName = 'main'; DeploymentEnvironments = @() }) `
            -ProviderOptions ([ordered]@{}) `
            -SolutionData $null

        $script:previewGeneratorSawAllRoots | Should -BeTrue
        ($preview.FileChanges | Where-Object Path -eq '.github/workflows/BUILD.yml').Status | Should -Be Modified
        ($preview.FileChanges | Where-Object Path -eq 'data/added.txt').Status | Should -Be Added
        ($preview.FileChanges | Where-Object Path -eq 'pipelines/removed.yml').Status | Should -Be Deleted
        ($preview.FileChanges | Where-Object Path -eq 'AGENTS.md').Status | Should -Be Modified
        ($preview.FileChanges | Where-Object Path -eq 'alm-config.psd1').Status | Should -Be Modified
        [System.IO.File]::ReadAllText((Join-Path $fixture.RepositoryRoot '.github/workflows/BUILD.yml')) | Should -Be 'old workflow'
        [System.IO.File]::ReadAllText((Join-Path $fixture.RepositoryRoot 'README.md')) | Should -Be 'outside comparison scope'
    }

    It 'plans GitHub repository, environment, identity, and Dataverse changes without secrets' {
        $script:githubEnvironmentState = $null
        $script:githubVariableValues = @{}
        Mock Get-GitHubEnvironmentState { return $script:githubEnvironmentState }
        Mock Get-GitHubActionsVariableValue {
            if (-not [string]::IsNullOrWhiteSpace($EnvironmentName)) {
                return $script:githubVariableValues[$VariableName]
            }
            return $null
        }
        Mock Test-GitHubActionSecretExistence { return $false }
        $script:previewServiceAccountBusinessUnits = @()
        Mock Get-SetupDataversePrincipalChanges {
            $script:previewServiceAccountBusinessUnits += [pscustomobject]@{
                Environment  = $EnvironmentName
                BusinessUnit = $ServiceAccountBusinessUnit
            }
            return @(
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse application user'
                    Target = "$EnvironmentName ($EnvironmentUrl)"
                    Details = 'Create the missing application user.'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = "$EnvironmentName ($EnvironmentUrl)"
                    Details = 'Assign the missing role.'
                }
            )
        }

        $wifCredentials = [pscustomobject]@{
            AuthType = 'WIF'
            ApplicationId = 'example-client'
            ApplicationObjectId = 'example-object'
            TenantId = 'example.invalid'
            ClientSecret = $null
        }
        $secretCredentials = [pscustomobject]@{
            AuthType = 'Secret'
            ApplicationId = 'example-client'
            ApplicationObjectId = $null
            TenantId = 'example.invalid'
            ClientSecret = 'github-preview-secret'
        }
        $branchStates = @([pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'Dev-main'
                    Url = 'https://dev.example.invalid'
                    Credentials = $wifCredentials
                    ServiceAccountUPN = 'automation@example.invalid'
                }
                BuildValidationEnabled = $true
                BuildValidationEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'Build-main'
                    Url = 'https://build.example.invalid'
                    Credentials = $wifCredentials
                    ServiceAccountUPN = 'automation@example.invalid'
                }
                DeploymentEnvironments = @([pscustomobject]@{
                        ShortName = 'PROD'
                        Url = 'https://prod.example.invalid'
                        Credentials = $secretCredentials
                        ServiceAccountUPN = 'automation@example.invalid'
                        ServiceAccountBusinessUnit = 'Contoso'
                    })
            })

        $environmentChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $false }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $true `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $true `
                -RequiredReviewerIds @(42))

        $environmentChanges.Resource | Should -Contain 'GitHub repository OIDC setting'
        ($environmentChanges | Where-Object {
                $_.Resource -eq 'Entra federated identity credential' -and $_.Target -eq 'owner/repo/Dev-main'
            }).Action | Should -Be 'Create'
        $environmentChanges.Resource | Should -Contain 'GitHub environment'
        $environmentChanges.Resource | Should -Contain 'Dataverse application user'
        $environmentChanges.Resource | Should -Contain 'Dataverse System Administrator role'
        ($environmentChanges | Where-Object { $_.Target -eq 'owner/repo/PROD' -and $_.Resource -eq 'GitHub environment' }).Details | Should -Match 'reviewer ID'
        ($environmentChanges | Where-Object { $_.Target -eq 'owner/repo/PROD' -and $_.Resource -eq 'GitHub environment secret' }).Action | Should -Be 'Create'
        ($environmentChanges | Where-Object {
                $_.Target -eq 'owner/repo/PROD' -and
                $_.Resource -eq 'GitHub environment variable' -and
                $_.Details -like '*DATAVERSESERVICEACCOUNTBUSINESSUNIT*'
            }).Details | Should -Be 'Set variable ''DATAVERSESERVICEACCOUNTBUSINESSUNIT'' to "Contoso".'
        ($script:previewServiceAccountBusinessUnits | Where-Object { $_.Environment -eq 'PROD' -and $_.BusinessUnit -eq 'Contoso' }).Count |
            Should -BeGreaterThan 0

        $repositoryVariableChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false)
        $repositoryVariableChanges.Resource | Should -Contain 'GitHub repository variable'
        $repositoryVariableChanges.Resource | Should -Contain 'GitHub environment secret'
        (($environmentChanges + $repositoryVariableChanges | ConvertTo-Json -Depth 5 -Compress) -join '') |
            Should -Not -Match 'github-preview-secret'

        $unknownOidcChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $null; OidcSettingsAvailable = $false }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false)
        ($unknownOidcChanges | Where-Object { $_.Resource -eq 'GitHub repository OIDC setting' }).Action | Should -Be 'Review'

        $unchangedEnvironment = [pscustomobject]@{
            ShortName = 'Dev-main'
            Url = 'https://example.invalid'
            Credentials = $wifCredentials
            ServiceAccountUPN = 'automation@example.invalid'
        }
        $unchangedBranchStates = @([pscustomobject]@{
                BranchName = 'main'
                ExistingDevEnvironment = $unchangedEnvironment
                DevEnvironmentConfiguration = $unchangedEnvironment
                BuildValidationEnabled = $false
                ExistingBuildValidationEnvironment = $null
                BuildValidationEnvironmentConfiguration = $null
                ExistingDeploymentEnvironments = @($unchangedEnvironment)
                DeploymentEnvironments = @($unchangedEnvironment)
            })
        $script:githubEnvironmentState = [pscustomobject]@{ protection_rules = @() }
        $unchangedEnvironmentChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $unchangedBranchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $true `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false)
        $unchangedEnvironmentResources = @($unchangedEnvironmentChanges | ForEach-Object { $_.Resource })
        $unchangedEnvironmentResources | Should -Not -Contain 'GitHub environment'
        $unchangedEnvironmentResources | Should -Not -Contain 'Entra federated identity credential'
        $unchangedEnvironmentResources | Should -Not -Contain 'Dataverse application and service-account users'

        $script:githubEnvironmentState = $null
        $changedEnvironment = [pscustomobject]@{
            ShortName = 'Dev-main'
            Url = 'https://changed.example.invalid'
            Credentials = $wifCredentials
            ServiceAccountUPN = 'automation@example.invalid'
        }
        $changedEnvironmentChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates @([pscustomobject]@{
                    BranchName = 'main'
                    ExistingDevEnvironment = $unchangedEnvironment
                    DevEnvironmentConfiguration = $changedEnvironment
                    BuildValidationEnabled = $false
                    DeploymentEnvironments = @()
                }) `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $true `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false)
        $changedEnvironmentChanges.Resource | Should -Contain 'GitHub environment'

        $changedFederationEnvironment = [pscustomobject]@{
            ShortName = 'Dev-main'
            Url = 'https://example.invalid'
            Credentials = [pscustomobject]@{
                AuthType = 'WIF'
                ApplicationId = 'changed-client'
                ApplicationObjectId = 'changed-object'
                TenantId = 'example.invalid'
            }
            ServiceAccountUPN = 'automation@example.invalid'
        }
        $changedFederationChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates @([pscustomobject]@{
                    BranchName = 'main'
                    ExistingDevEnvironment = $unchangedEnvironment
                    DevEnvironmentConfiguration = $changedFederationEnvironment
                    BuildValidationEnabled = $false
                    DeploymentEnvironments = @()
                }) `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $true `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false)
        ($changedFederationChanges | Where-Object { $_.Resource -eq 'Entra federated identity credential' }).Action |
            Should -Be 'Update'

        $script:githubEnvironmentState = [pscustomobject]@{ protection_rules = @() }
        $script:githubVariableValues = @{
            AZURE_CLIENT_ID = 'example-client'
            AZURE_TENANT_ID = 'example.invalid'
            DATAVERSE_URL = 'https://previous.example.invalid'
            DATAVERSESERVICEACCOUNTUPN = 'automation@example.invalid'
            DATAVERSESERVICEACCOUNTBUSINESSUNIT = ''
        }
        $singleVariableChange = @(Get-GitHubSetupResourceChange `
                -BranchStates @([pscustomobject]@{
                    BranchName = 'main'
                    ExistingDevEnvironment = $unchangedEnvironment
                    DevEnvironmentConfiguration = $changedEnvironment
                    BuildValidationEnabled = $false
                    DeploymentEnvironments = @()
                }) `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $true `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false)
        $singleVariableChanges = @($singleVariableChange | Where-Object { $_.Resource -eq 'GitHub environment variable' })
        $singleVariableChanges | Should -HaveCount 2
        $singleVariableUpdate = @($singleVariableChanges | Where-Object { $_.Action -eq 'Update' })
        $singleVariableUpdate | Should -HaveCount 1
        $singleVariableUpdate[0].Details |
            Should -Be 'Set variable ''DATAVERSE_URL'' to "https://changed.example.invalid".'
        $singleBusinessUnitRemoval = @($singleVariableChanges | Where-Object { $_.Action -eq 'Remove' })
        $singleBusinessUnitRemoval | Should -HaveCount 1
        $singleBusinessUnitRemoval[0].Details |
            Should -Be 'Remove variable ''DATAVERSESERVICEACCOUNTBUSINESSUNIT'' so the service account uses the root business unit.'
        $singleVariablePlan = Get-SetupReviewActionPlan -ResourceChanges @($singleVariableUpdate)
        $singleVariablePlan.Items[0].OperationName | Should -Be 'Update variable DATAVERSE_URL'
        $singleVariablePlan.Items[0].Summary | Should -Be $singleVariableUpdate[0].Details

        $sharedRepositoryChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false `
                -PullRequestCreationPolicyUpdatedDuringSetup $true `
                -SharedWorkflowRepositoryState ([ordered]@{
                    Repository = 'owner/shared'
                    Reference = 'stable'
                    UpdateKind = 'FastForward'
                    PendingUpdate = $true
                    UpdateStatus = "Fast-forward from 'stable' is available."
                    UpdateStrategy = 'FastForward'
                }))
        $sharedRepositoryChange = $sharedRepositoryChanges | Where-Object { $_.Resource -eq 'Shared workflow repository history' }
        $sharedRepositoryChange.Action | Should -Be 'Fast-forward'
        $sharedRepositoryChange.Details | Should -Match 'Fast-forward'
        $sharedRepositoryChanges.Resource | Should -Contain 'GitHub shared-workflow Actions access policy'
        ($sharedRepositoryChanges | Where-Object { $_.Resource -eq 'GitHub Actions pull-request creation permission' }).Action | Should -Be 'Already applied'

        $upstreamTargetChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false `
                -SharedWorkflowTargetReference 'v1.53.0' `
                -SharedWorkflowRepositoryState ([ordered]@{
                    Repository = 'owner/shared'
                    Reference = 'main'
                    TargetReference = 'v1.53.0'
                    UpdateKind = 'FastForward'
                    PendingUpdate = $true
                    UpdateStatus = "Fast-forward from 'v1.53.0' is available."
                    UpdateStrategy = 'FastForward'
                }))
        $upstreamTargetChange = $upstreamTargetChanges | Where-Object { $_.Resource -eq 'Shared workflow repository history' }
        $upstreamTargetChange.Target | Should -Be 'owner/shared@v1.53.0'
        $upstreamTargetChange.Details | Should -Match 'v1\.53\.0'
        $upstreamTargetChange.Details | Should -Not -Match "'main'"

        # The application preview must pass the selected upstream target, not the shared
        # copy's branch, which is what the state's Reference field holds.
        $branchAwareTokens = $null
        $branchAwareParseErrors = $null
        $branchAwareAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot 'setup/github/branch-aware-setup.ps1'), [ref]$branchAwareTokens, [ref]$branchAwareParseErrors)
        $branchAwareParseErrors | Should -BeNullOrEmpty
        $branchAwareAst.Extent.Text | Should -Match 'SharedWorkflowTargetReference\s+\(\[string\]\$ALM4DataverseRef\)'

        $backupPlanChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates @() `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false `
                -SharedWorkflowRepositoryState ([ordered]@{
                    Repository = 'owner/shared'
                    Reference = 'stable'
                    UpdateKind = 'Diverged'
                    PendingUpdate = $true
                    UpdateStatus = "Diverged from 'stable'."
                    UpdateStrategy = 'Reset'
                    CreateBackupBeforeUpdate = $true
                }))
        $backupPlan = $backupPlanChanges | Where-Object { $_.Resource -eq 'Shared workflow repository backup branch' }
        $backupPlan.Action | Should -Be 'Create'
        $backupPlan.Details | Should -Match 'During Apply'
        $backupPlan.Details | Should -Not -Match 'ask'

        $accessPolicyState = [ordered]@{
            Repository = 'owner/shared'
            IsUpstreamRepository = $false
            ActionsAccessPolicyCheckedDuringSetup = $true
            ActionsAccessPolicyChangedDuringSetup = $false
            ActionsAccessPolicyChangeRequired = $true
            ActionsAccessLevel = 'organization'
        }
        $accessPolicyChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates @() `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false `
                -SharedWorkflowRepositoryState $accessPolicyState)
        $accessPolicyChange = $accessPolicyChanges | Where-Object { $_.Resource -eq 'GitHub shared-workflow Actions access policy' }
        $accessPolicyChange.Action | Should -Be 'Update'
        $accessPolicyChange.Details | Should -Match "'organization'"

        $accessPolicyState.ActionsAccessPolicyChangeRequired = $false
        $noOpAccessPolicyChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates @() `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false `
                -SharedWorkflowRepositoryState $accessPolicyState)
        @($noOpAccessPolicyChanges | ForEach-Object { $_.Resource }) |
            Should -Not -Contain 'GitHub shared-workflow Actions access policy'

        $upstreamRepositoryChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates @() `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false `
                -SharedWorkflowRepositoryState ([ordered]@{
                    Repository = 'ALM4Dataverse/ALM4Dataverse'
                    Reference = 'stable'
                    IsUpstreamRepository = $true
                }))
        @($upstreamRepositoryChanges | ForEach-Object { $_.Resource }) |
            Should -Not -Contain 'GitHub shared-workflow Actions access policy'
    }

    It 'plans removal of stale GitHub business-unit variables instead of writing empty values' {
        $script:githubEnvironmentState = [pscustomobject]@{ protection_rules = @() }
        $script:githubPreviewVariables = @{
            'env|Dev-main|DATAVERSESERVICEACCOUNTBUSINESSUNIT'  = 'Contoso'
            'repo|DEV_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' = 'Contoso'
            'repo|DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT'       = 'Fabrikam'
            'repo|DATAVERSESERVICEACCOUNTBUSINESSUNIT'           = 'Legacy'
        }
        Mock Get-GitHubEnvironmentState { return $script:githubEnvironmentState }
        Mock Get-GitHubActionsVariableValue {
            if (-not [string]::IsNullOrWhiteSpace($EnvironmentName)) {
                return $script:githubPreviewVariables["env|$EnvironmentName|$VariableName"]
            }
            return $script:githubPreviewVariables["repo|$VariableName"]
        }
        Mock Test-GitHubActionSecretExistence { return $false }
        Mock Get-SetupDataversePrincipalChanges { return @() }
        $credentials = [pscustomobject]@{
            AuthType            = 'WIF'
            ApplicationId       = 'example-client'
            ApplicationObjectId = 'example-object'
            TenantId            = 'example.invalid'
        }
        $branchStates = @([pscustomobject]@{
                BranchName               = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName                  = 'Dev-main'
                    Url                        = 'https://dev.example.invalid'
                    Credentials                = $credentials
                    ServiceAccountUPN          = 'automation@example.invalid'
                    ServiceAccountBusinessUnit = ''
                }
                BuildValidationEnabled   = $false
                DeploymentEnvironments   = @()
            })

        foreach ($useEnvironments in @($true, $false)) {
            $changes = @(Get-GitHubSetupResourceChange `
                    -BranchStates $branchStates `
                    -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                    -RepoFullName owner/repo `
                    -UseImmutableWifSubject $true `
                    -UseGitHubEnvironments $useEnvironments `
                    -UseRepositoryVariablePrefix $true `
                    -EnableEnvironmentApprovals $false)
            $removals = @($changes | Where-Object {
                    $_.Action -eq 'Remove' -and $_.Details -like 'Remove variable ''*'' so the service account uses the root business unit.'
                })
            $removalKeys = @($removals | ForEach-Object { "$($_.Resource)|$($_.Target)|$($_.Details)" })
            $removalKeys | Should -Contain "GitHub environment variable|owner/repo/Dev-main|Remove variable 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' so the service account uses the root business unit."
            $removalKeys | Should -Contain "GitHub repository variable|owner/repo|Remove variable 'DEV_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' so the service account uses the root business unit."
            $removalKeys | Should -Contain "GitHub repository variable|owner/repo|Remove variable 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' so the service account uses the root business unit."
            $removalKeys | Should -Contain "GitHub repository variable|owner/repo|Remove variable 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' so the service account uses the root business unit."
            ($changes | Where-Object { $_.Details -like '*Set variable ''DATAVERSESERVICEACCOUNTBUSINESSUNIT''*' }) | Should -BeNullOrEmpty
            ($changes | Where-Object { $_.Details -like '*Set variable ''DEV_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT''*' }) | Should -BeNullOrEmpty
        }
    }

    It 'plans cleanup of inactive GitHub business-unit scopes for a named unit' {
        $script:githubEnvironmentState = [pscustomobject]@{ protection_rules = @() }
        $script:githubPreviewVariables = @{
            'env|Dev-main|DATAVERSESERVICEACCOUNTBUSINESSUNIT'      = 'OldEnv'
            'repo|DEV_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' = 'OldPrefixed'
            'repo|DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT'          = 'OldUnprefixed'
            'repo|DATAVERSESERVICEACCOUNTBUSINESSUNIT'              = 'OldLegacy'
        }
        Mock Get-GitHubEnvironmentState { return $script:githubEnvironmentState }
        Mock Get-GitHubActionsVariableValue {
            if (-not [string]::IsNullOrWhiteSpace($EnvironmentName)) {
                return $script:githubPreviewVariables["env|$EnvironmentName|$VariableName"]
            }
            return $script:githubPreviewVariables["repo|$VariableName"]
        }
        Mock Test-GitHubActionSecretExistence { return $false }
        Mock Get-SetupDataversePrincipalChanges { return @() }
        $credentials = [pscustomobject]@{
            AuthType            = 'WIF'
            ApplicationId       = 'example-client'
            ApplicationObjectId = 'example-object'
            TenantId            = 'example.invalid'
        }
        $branchStates = @([pscustomobject]@{
                BranchName                  = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName                  = 'Dev-main'
                    Url                        = 'https://dev.example.invalid'
                    Credentials                = $credentials
                    ServiceAccountUPN          = 'automation@example.invalid'
                    ServiceAccountBusinessUnit = 'Contoso'
                }
                BuildValidationEnabled      = $false
                DeploymentEnvironments      = @()
            })

        $environmentChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $true `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false)
        ($environmentChanges | Where-Object { $_.Resource -eq 'GitHub environment variable' -and $_.Details -like '*Set variable ''DATAVERSESERVICEACCOUNTBUSINESSUNIT'' to "Contoso"*' }) | Should -HaveCount 1
        $environmentRemovals = @($environmentChanges | Where-Object { $_.Action -eq 'Remove' -and $_.Details -like '*root business unit*' })
        $environmentRemovals | Should -HaveCount 3
        @($environmentRemovals | Where-Object { $_.Resource -eq 'GitHub repository variable' }) | Should -HaveCount 3
        @($environmentRemovals | Where-Object { $_.Details -like '*OldEnv*' }) | Should -BeNullOrEmpty

        $repositoryChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $true }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $true `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false)
        ($repositoryChanges | Where-Object { $_.Resource -eq 'GitHub repository variable' -and $_.Details -like '*Set variable ''DEV_MAIN_DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT'' to "Contoso"*' }) | Should -HaveCount 1
        $repositoryRemovals = @($repositoryChanges | Where-Object { $_.Action -eq 'Remove' -and $_.Details -like '*root business unit*' })
        $repositoryRemovals | Should -HaveCount 3
        @($repositoryRemovals | Where-Object { $_.Resource -eq 'GitHub environment variable' }) | Should -HaveCount 1
        @($repositoryRemovals | Where-Object { $_.Resource -eq 'GitHub repository variable' }) | Should -HaveCount 2
        @($repositoryRemovals | Where-Object { $_.Details -like '*DEV_MAIN_*' }) | Should -BeNullOrEmpty
    }

    It 'omits empty business-unit variables from Azure DevOps variable-group previews and plans stale removal' {
        $script:azdoVariableGroup = [pscustomobject]@{
            id        = '7'
            variables = [pscustomobject]@{
                DataverseServiceAccountBusinessUnit = [pscustomobject]@{ value = 'Contoso'; isSecret = $false }
            }
        }
        $script:azdoVariableGroupChecks = @(
            [pscustomobject]@{ type = [pscustomobject]@{ name = 'ExclusiveLock' } }
        )
        $script:azdoPipelineEnvironments = @()
        $script:azdoServiceEndpoints = @()
        Mock Get-VSTeamServiceEndpoint { return @($script:azdoServiceEndpoints) }
        Mock Get-AzDoVariableGroupByName { return $script:azdoVariableGroup }
        Mock Get-AzDoVariableGroupChecks { return @($script:azdoVariableGroupChecks) }
        Mock Get-AzDoEnvironmentByName { return @() }
        Mock Get-AzDoBuildServiceIdentity { 'build-descriptor' }
        Mock Get-AzDoSecurityNamespaceByName { [pscustomobject]@{ Id = 'git-repositories' } }
        Mock Get-AzDoSecurityNamespaceActionBit { 1 }
        Mock Get-AzDoAccessControlEntry { $null }
        Mock Test-AzDoPipelinePermissionAuthorized { $true }
        Mock Get-AzDoSetupPipelineDefinitionPlan {
            $definitions = @(foreach ($yamlFile in $YamlFiles) {
                    [pscustomobject]@{
                        Name     = Get-AzDoPipelineDefinitionName -RepositoryName $Repository.Name -PipelineName ([System.IO.Path]::GetFileNameWithoutExtension($yamlFile))
                        Id       = 10
                        YamlPath = $yamlFile
                    }
                })
            [pscustomobject]@{ Definitions = $definitions; Changes = @() }
        }
        Mock Get-SetupDataversePrincipalChanges { return @() }
        $credentials = [pscustomobject]@{
            AuthType                    = 'WIF'
            ApplicationId               = 'example-client'
            ApplicationObjectId         = 'example-object'
            TenantId                    = 'example.invalid'
            IsExistingServiceConnection = $true
        }
        $branchStates = @([pscustomobject]@{
                BranchName               = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName                  = 'DEV'
                    Url                        = 'https://dev.example.invalid'
                    Credentials                = $credentials
                    ServiceAccountUPN          = 'automation@example.invalid'
                    ServiceAccountBusinessUnit = ''
                }
                BuildValidationEnabled   = $false
                DeploymentEnvironments   = @()
            })
        $changes = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject ([pscustomobject]@{ Name = 'example-project'; Id = '1' }) `
                -MainRepo ([pscustomobject]@{ Name = 'sample-app'; Id = '10'; defaultBranch = 'refs/heads/main' }) `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name = 'ALM4Dataverse'
                    Id = '20'
                    Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                }))
        $removal = @($changes | Where-Object {
                $_.Action -eq 'Remove' -and $_.Details -like '*DataverseServiceAccountBusinessUnit*'
            })
        $removal | Should -HaveCount 1
        $removal[0].Details | Should -Be 'Remove variable ''DataverseServiceAccountBusinessUnit'' so the service account uses the root business unit.'

        $script:azdoVariableGroup = $null
        $seedChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject ([pscustomobject]@{ Name = 'example-project'; Id = '1' }) `
                -MainRepo ([pscustomobject]@{ Name = 'sample-app'; Id = '10'; defaultBranch = 'refs/heads/main' }) `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name = 'ALM4Dataverse'
                    Id = '20'
                    Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                }))
        $seedChange = @($seedChanges | Where-Object { $_.Resource -eq 'Azure DevOps variable group' })
        $seedChange | Should -HaveCount 1
        $seedChange[0].Details | Should -Not -Match 'DataverseServiceAccountBusinessUnit'
    }

    It 'plans Azure DevOps pipelines, permissions, service connections, checks, and Dataverse roles' {
        $script:azdoVariableGroup = $null
        $script:azdoVariableGroupChecks = @()
        $script:azdoPipelineEnvironments = @()
        $script:azdoServiceEndpoints = @()
        Mock Get-VSTeamServiceEndpoint { return @($script:azdoServiceEndpoints) }
        Mock Get-AzDoVariableGroupByName { return $script:azdoVariableGroup }
        Mock Get-AzDoVariableGroupChecks { return @($script:azdoVariableGroupChecks) }
        Mock Get-AzDoEnvironmentByName {
            return @($script:azdoPipelineEnvironments | Where-Object { $_.name -eq $EnvironmentName })
        }
        $script:azdoBuildServiceAce = $null
        $script:azdoPipelinePermissionsAuthorized = $false
        Mock Get-AzDoBuildServiceIdentity { 'build-descriptor' }
        Mock Get-AzDoSecurityNamespaceByName { [pscustomobject]@{ Id = 'git-repositories' } }
        Mock Get-AzDoSecurityNamespaceActionBit {
            switch ($ActionName) {
                'Contribute' { 1 }
                'CreateBranch' { 2 }
                'PullRequestContribute' { 4 }
            }
        }
        Mock Get-AzDoAccessControlEntry { return $script:azdoBuildServiceAce }
        Mock Test-AzDoPipelinePermissionAuthorized { return $script:azdoPipelinePermissionsAuthorized }
        Mock Get-AzDoSetupPipelineDefinitionPlan {
            $definitions = @(
                foreach ($yamlFile in $YamlFiles) {
                    $legacyName = [System.IO.Path]::GetFileNameWithoutExtension($yamlFile)
                    [pscustomobject]@{
                        Name = Get-AzDoPipelineDefinitionName -RepositoryName $Repository.Name -PipelineName $legacyName
                        Id = $null
                        YamlPath = $yamlFile
                    }
                }
            )
            $pipelineChanges = @(
                foreach ($definition in $definitions) {
                    [pscustomobject]@{
                        Action = 'Create'
                        Resource = 'Azure DevOps YAML pipeline'
                        Target = "$ProjectName/$($definition.Name)"
                        Details = "Register $($definition.YamlPath)."
                    }
                }
            )
            [pscustomobject]@{ Definitions = $definitions; Changes = $pipelineChanges }
        }
        $selectedProject = [pscustomobject]@{ Name = 'example-project'; Id = '1' }
        $mainRepository = [pscustomobject]@{ Name = 'sample-app'; Id = '10'; defaultBranch = 'refs/heads/main' }
        $sharedRepositoryState = [ordered]@{
            Name = 'ALM4Dataverse'
            Id = '20'
            Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
        }
        $script:previewServiceAccountBusinessUnits = @()
        Mock Get-SetupDataversePrincipalChanges {
            $script:previewServiceAccountBusinessUnits += [pscustomobject]@{
                Environment  = $EnvironmentName
                BusinessUnit = $ServiceAccountBusinessUnit
            }
            return @(
                [pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Dataverse application user'
                    Target = "$EnvironmentName ($EnvironmentUrl)"
                    Details = 'Create the missing application user.'
                }
                [pscustomobject]@{
                    Action = 'Grant'
                    Resource = 'Dataverse System Administrator role'
                    Target = "$EnvironmentName ($EnvironmentUrl)"
                    Details = 'Assign the missing role.'
                }
            )
        }

        $wifCredentials = [pscustomobject]@{
            AuthType = 'WIF'
            ApplicationId = 'example-client'
            ApplicationObjectId = 'example-object'
            TenantId = 'example.invalid'
            IsExistingServiceConnection = $false
        }
        $existingCredentials = [pscustomobject]@{
            AuthType = 'Secret'
            ApplicationId = 'example-client'
            TenantId = 'example.invalid'
            ClientSecret = 'azure-existing-secret'
            IsExistingServiceConnection = $true
        }
        $secretCredentials = [pscustomobject]@{
            AuthType = 'Secret'
            ApplicationId = 'example-client'
            TenantId = 'example.invalid'
            ClientSecret = 'azure-preview-secret'
            IsExistingServiceConnection = $false
        }
        $branchStates = @([pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'Dev-main'
                    Url = 'https://dev.example.invalid'
                    Credentials = $wifCredentials
                    ServiceAccountUPN = 'automation@example.invalid'
                }
                BuildValidationEnabled = $true
                BuildValidationEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'Build-main'
                    Url = 'https://build.example.invalid'
                    Credentials = $existingCredentials
                    ServiceAccountUPN = 'automation@example.invalid'
                }
                DeploymentEnvironments = @([pscustomobject]@{
                        ShortName = 'PROD'
                        Url = 'https://prod.example.invalid'
                        Credentials = $secretCredentials
                        ServiceAccountUPN = 'automation@example.invalid'
                        ServiceAccountBusinessUnit = 'Contoso'
                    })
            })

        $changes = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState $sharedRepositoryState)

        $emptyRepository = [pscustomobject]@{ Name = 'sample-app'; Id = '10'; defaultBranch = '' }
        $emptyRepositoryChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $emptyRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState $sharedRepositoryState)
        $emptyRepositoryChanges | Should -Not -BeNullOrEmpty
        Should -Invoke Get-AzDoSetupPipelineDefinitionPlan -Times 1 -Exactly -ParameterFilter {
            $DefaultBranch -eq 'main' -and [string]::IsNullOrWhiteSpace([string]$Repository.defaultBranch)
        }

        $changes.Resource | Should -Contain 'Azure DevOps YAML pipeline'
        $changes.Resource | Should -Contain 'Azure DevOps Build Service permission'
        $changes.Resource | Should -Contain 'Azure DevOps pipeline repository permission'
        $changes.Resource | Should -Contain 'Entra federated identity credential'
        $changes.Resource | Should -Contain 'Azure DevOps environment'
        $changes.Resource | Should -Contain 'Azure DevOps variable group'
        $changes.Resource | Should -Contain 'Azure DevOps ExclusiveLock check'
        $changes.Resource | Should -Contain 'Azure DevOps approval check'
        $changes.Resource | Should -Contain 'Dataverse application user'
        $changes.Resource | Should -Contain 'Dataverse System Administrator role'

        $unchangedWifDeployment = [pscustomobject]@{
            ShortName = 'PROD'
            Url = 'https://prod.example.invalid'
            Credentials = $wifCredentials
            ServiceAccountUPN = 'automation@example.invalid'
        }
        $unchangedWifChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates @([pscustomobject]@{
                    BranchName = 'main'
                    ExistingDevEnvironment = $branchStates[0].DevEnvironmentConfiguration
                    DevEnvironmentConfiguration = $branchStates[0].DevEnvironmentConfiguration
                    BuildValidationEnabled = $false
                    ExistingBuildValidationEnvironment = $null
                    BuildValidationEnvironmentConfiguration = $null
                    ExistingDeploymentEnvironments = @($unchangedWifDeployment)
                    DeploymentEnvironments = @($unchangedWifDeployment)
                }) `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState $sharedRepositoryState)
        @($unchangedWifChanges | Where-Object {
                $_.Resource -eq 'Entra federated identity credential' -and $_.Target -eq 'example-project/PROD'
            }).Action | Should -Be 'Create'

        $productionVariableGroupChange = $changes |
            Where-Object { $_.Resource -eq 'Azure DevOps variable group' -and $_.Target -like '*/Environment-PROD' } |
            Select-Object -First 1
        $productionVariableGroupChange.Details |
            Should -Match 'DATAVERSECONNREF_example_uniquename.*connectionid'
        $productionVariableGroupChange.Details |
            Should -Match 'DataverseServiceAccountUPN.*automation@example\.invalid'
        $productionVariableGroupChange.Details |
            Should -Match 'DataverseServiceAccountBusinessUnit.*Contoso'
        ($script:previewServiceAccountBusinessUnits | Where-Object { $_.Environment -eq 'PROD' -and $_.BusinessUnit -eq 'Contoso' }).Count |
            Should -BeGreaterThan 0
        ($changes | Where-Object { $_.Resource -eq 'Azure DevOps YAML pipeline' -and $_.Target -like '*DEPLOY-main' }).Details |
            Should -Match 'pipelines/DEPLOY-main.yml'
        ($changes | Where-Object { $_.Target -eq 'example-project/Build-main' -and $_.Resource -eq 'Azure DevOps service connection' }).Action |
            Should -Be 'Review'
        ($changes | Where-Object { $_.Target -eq 'example-project/Environment-Build-main' -and $_.Resource -eq 'Azure DevOps approval check' }) |
            Should -BeNullOrEmpty
        ($changes | Where-Object { $_.Target -eq 'example-project/Environment-PROD' -and $_.Resource -eq 'Azure DevOps ExclusiveLock check' }).Action |
            Should -Be 'Create'
        ($changes | Where-Object { $_.Target -eq 'example-project/Environment-PROD' -and $_.Resource -eq 'Azure DevOps approval check' }).Details |
            Should -Match 'Approval check.*pipeline'
        ($changes | ConvertTo-Json -Depth 5 -Compress) | Should -Not -Match 'azure-preview-secret|azure-existing-secret'

        $script:azdoVariableGroup = [pscustomobject]@{
            id = '7'
            variables = [pscustomobject]@{}
        }
        $script:azdoVariableGroupChecks = @(
            [pscustomobject]@{ type = [pscustomobject]@{ name = 'ExclusiveLock' } }
            [pscustomobject]@{ type = [pscustomobject]@{ name = 'Approval' } }
        )
        $existingGroupChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState $sharedRepositoryState)
        $existingGroupChanges.Resource | Should -Not -Contain 'Azure DevOps variable group'
        $existingGroupChanges.Resource | Should -Not -Contain 'Azure DevOps ExclusiveLock check'
        $existingGroupChanges.Resource | Should -Not -Contain 'Azure DevOps approval check'
        ($existingGroupChanges | Where-Object {
                $_.Target -eq 'example-project/Environment-PROD' -and
                $_.Resource -eq 'Azure DevOps variable group variable' -and
                $_.Details -like '*DataverseServiceAccountBusinessUnit*'
            }).Details | Should -Be 'Set variable ''DataverseServiceAccountBusinessUnit'' to "Contoso".'

        $sharedRepositoryChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name = 'ALM4Dataverse'
                    Id = '20'
                    Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                    VersionUpdatedDuringSetup = $false
                    UpdateStatus = "Already up to date with 'stable'."
                    UpdateStrategy = 'None'
                }))
        $sharedRepositoryChange = $sharedRepositoryChanges | Where-Object { $_.Resource -eq 'Shared repository history' }
        $sharedRepositoryChange | Should -BeNullOrEmpty

        $seededSharedRepositoryChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name = 'ALM4Dataverse'
                    Id = '20'
                    VersionUpdatedDuringSetup = $true
                    UpdateStatus = "Seeded from 'stable'."
                    UpdateStrategy = 'Seed'
                }))
        $seededSharedRepositoryChange = $seededSharedRepositoryChanges |
            Where-Object { $_.Resource -eq 'Shared repository history' }
        $seededSharedRepositoryChange.Action | Should -Be 'Already applied'
        $seededSharedRepositoryChange.Details | Should -Match "strategy 'Seed' \(Seeded from 'stable'\.\)"

        foreach ($plannedUpdate in @(
                @{ UpdateKind = 'Seed'; Strategy = 'Seed'; ExpectedAction = 'Seed'; ExpectedDetails = "During Apply, seed the empty shared repository from 'stable'." }
                @{ UpdateKind = 'FastForward'; Strategy = 'FastForward'; ExpectedAction = 'Fast-forward'; ExpectedDetails = "During Apply, fast-forward the shared repository to 'stable'." }
                @{ UpdateKind = 'Diverged'; Strategy = 'Rebase'; ExpectedAction = 'Rebase'; ExpectedDetails = "During Apply, rebase the shared repository onto 'stable'." }
                @{ UpdateKind = 'Diverged'; Strategy = 'Reset'; ExpectedAction = 'Reset'; ExpectedDetails = "During Apply, reset the shared repository to 'stable' (force push)." }
            )) {
            $plannedChanges = @(Get-AzDoSetupResourceChange `
                    -BranchStates $branchStates `
                    -OrganizationName example-organization `
                    -SelectedProject $selectedProject `
                    -MainRepo $mainRepository `
                    -SharedRepositoryName ALM4Dataverse `
                    -SharedRepositoryState ([ordered]@{
                            Name = 'ALM4Dataverse'
                            Id = '20'
                            Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                            Ref = 'main'
                            Reference = 'stable'
                            UpdateKind = $plannedUpdate.UpdateKind
                            PendingUpdate = $true
                            UpdateStatus = "Update required against 'stable'."
                            UpdateStrategy = $plannedUpdate.Strategy
                            VersionUpdatedDuringSetup = $false
                            CreateBackupBeforeUpdate = $false
                        }))
            $plannedHistory = @($plannedChanges | Where-Object { $_.Resource -eq 'Shared repository history' })
            $plannedHistory | Should -HaveCount 1
            $plannedHistory[0].Action | Should -Be $plannedUpdate.ExpectedAction
            $plannedHistory[0].Target | Should -Be 'ALM4Dataverse@stable'
            $plannedHistory[0].Details | Should -Be $plannedUpdate.ExpectedDetails
            @($plannedChanges | Where-Object { $_.Resource -eq 'Shared repository backup branch' }) | Should -BeNullOrEmpty
        }

        $plannedBackupChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name = 'ALM4Dataverse'
                    Id = '20'
                    Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                    Ref = 'main'
                    Reference = 'stable'
                    UpdateKind = 'Diverged'
                    PendingUpdate = $true
                    UpdateStatus = "Diverged from 'stable'; define an update strategy."
                    UpdateStrategy = 'Reset'
                    VersionUpdatedDuringSetup = $false
                    CreateBackupBeforeUpdate = $true
                }))
        $plannedBackup = @($plannedBackupChanges | Where-Object { $_.Resource -eq 'Shared repository backup branch' })
        $plannedBackup | Should -HaveCount 1
        $plannedBackup[0].Action | Should -Be 'Create'
        $plannedBackup[0].Target | Should -Be 'ALM4Dataverse'
        $plannedBackup[0].Details | Should -Match 'During Apply, create a backup branch from the current default branch immediately before the Reset rewrite\.'
        ($plannedBackupChanges | Where-Object { $_.Resource -eq 'Shared repository history' }).Action | Should -Be 'Reset'

        $plannedNoChange = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name = 'ALM4Dataverse'
                    Id = '20'
                    Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                    Ref = 'main'
                    Reference = 'stable'
                    UpdateKind = 'Diverged'
                    PendingUpdate = $true
                    UpdateStatus = "Diverged from 'stable'; define an update strategy."
                    UpdateStrategy = 'LeaveUnchanged'
                    VersionUpdatedDuringSetup = $false
                    CreateBackupBeforeUpdate = $false
                }))
        @($plannedNoChange | Where-Object { $_.Resource -in @('Shared repository history', 'Shared repository backup branch') }) | Should -BeNullOrEmpty

        $plannedReview = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name = 'ALM4Dataverse'
                    Id = '20'
                    Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                    Ref = 'main'
                    Reference = 'stable'
                    UpdateKind = 'FastForward'
                    PendingUpdate = $true
                    UpdateStatus = "Fast-forward from 'stable' is available."
                    UpdateStrategy = ''
                    VersionUpdatedDuringSetup = $false
                }))
        $plannedReviewChange = @($plannedReview | Where-Object { $_.Resource -eq 'Shared repository history' })
        $plannedReviewChange | Should -HaveCount 1
        $plannedReviewChange[0].Action | Should -Be 'Review'
        $plannedReviewChange[0].Details | Should -Match 'Choose the update strategy in the guided menu\.'

        $appliedBackupChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name = 'ALM4Dataverse'
                    Id = '20'
                    Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                    Ref = 'main'
                    Reference = 'stable'
                    UpdateKind = 'Diverged'
                    PendingUpdate = $false
                    UpdateStatus = "Updated to 'stable'."
                    UpdateStrategy = 'Reset'
                    VersionUpdatedDuringSetup = $true
                    BackupBranchCreatedDuringSetup = $true
                    BackupBranchName = 'alm4dataverse-setup-backup/main/test'
                    BackupSourceBranch = 'main'
                }))
        $appliedBackup = @($appliedBackupChanges | Where-Object { $_.Resource -eq 'Shared repository backup branch' })
        $appliedBackup | Should -HaveCount 1
        $appliedBackup[0].Action | Should -Be 'Already applied'
        $appliedBackup[0].Target | Should -Be 'ALM4Dataverse/alm4dataverse-setup-backup/main/test'
        $appliedBackup[0].Details | Should -Match 'Created during Apply from shared repository branch ''main'' before the history rewrite\.'
        ($appliedBackupChanges | Where-Object { $_.Resource -eq 'Shared repository history' }).Action | Should -Be 'Already applied'

        $unchangedEnvironment = [pscustomobject]@{
            ShortName = 'Dev-main'
            Url = 'https://example.invalid'
            Credentials = $existingCredentials
            ServiceAccountUPN = 'automation@example.invalid'
        }
        $unchangedBranchStates = @([pscustomobject]@{
                BranchName = 'main'
                ExistingDevEnvironment = $unchangedEnvironment
                DevEnvironmentConfiguration = $unchangedEnvironment
                BuildValidationEnabled = $false
                ExistingBuildValidationEnvironment = $null
                BuildValidationEnvironmentConfiguration = $null
                ExistingDeploymentEnvironments = @($unchangedEnvironment)
                DeploymentEnvironments = @($unchangedEnvironment)
            })
        $script:azdoBuildServiceAce = [pscustomobject]@{ allow = 7; deny = 0 }
        $script:azdoPipelinePermissionsAuthorized = $true
        $script:azdoPipelineEnvironments = @([pscustomobject]@{ name = 'Dev-main'; id = '70' })
        $script:azdoServiceEndpoints = @([pscustomobject]@{
                id = '50'
                name = 'Dev-main'
                url = 'https://example.invalid'
                authorization = [pscustomobject]@{
                    scheme = 'ServicePrincipal'
                    parameters = [pscustomobject]@{ applicationId = 'example-client' }
                }
            })
        Mock Get-AzDoSetupPipelineDefinitionPlan {
            $definitions = @(
                foreach ($yamlFile in $YamlFiles) {
                    $legacyName = [System.IO.Path]::GetFileNameWithoutExtension($yamlFile)
                    [pscustomobject]@{
                        Name = Get-AzDoPipelineDefinitionName -RepositoryName $Repository.Name -PipelineName $legacyName
                        Id = 101
                        YamlPath = $yamlFile
                    }
                }
            )
            [pscustomobject]@{ Definitions = $definitions; Changes = @() }
        }
        Mock Get-SetupDataversePrincipalChanges { return @() }
        $unchangedChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates $unchangedBranchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState $sharedRepositoryState)
        $unchangedChanges | Should -BeNullOrEmpty
    }

    It 'plans GitHub Dataverse-independent environments using environment IDs without Dataverse identities' {
        $script:githubEnvironmentState = $null
        $script:githubVariableValues = @{}
        Mock Get-GitHubEnvironmentState { return $script:githubEnvironmentState }
        Mock Get-GitHubActionsVariableValue { return $script:githubVariableValues[$VariableName] }
        Mock Test-GitHubActionSecretExistence { return $false }
        Mock Get-SetupDataversePrincipalChanges { throw 'Dataverse identities must not be planned.' }
        $secretCredentials = [pscustomobject]@{
            AuthType = 'Secret'
            ApplicationId = 'example-client'
            ApplicationObjectId = 'example-object'
            TenantId = 'example.invalid'
            ClientSecret = 'github-non-dataverse-secret'
        }
        $branchStates = @([pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName                  = 'Dev-main'
                    FriendlyName               = 'Contoso Portal'
                    Url                        = ''
                    PowerPlatformEnvironmentId = '22222222-2222-2222-2222-222222222222'
                    Credentials                = $secretCredentials
                }
                BuildValidationEnabled = $false
                DeploymentEnvironments = @([pscustomobject]@{
                        ShortName                  = 'PROD'
                        FriendlyName               = 'Contoso Portal PROD'
                        Url                        = ''
                        PowerPlatformEnvironmentId = '33333333-3333-3333-3333-333333333333'
                        Credentials                = $secretCredentials
                    })
            })

        $changes = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $false }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $false `
                -UseGitHubEnvironments $true `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false `
                -RequiresDataverse $false)

        $devVariable = $changes | Where-Object {
            $_.Target -eq 'owner/repo/Dev-main' -and
            $_.Resource -eq 'GitHub environment variable' -and
            $_.Details -like 'Set variable ''POWER_PLATFORM_ENVIRONMENT_ID''*'
        }
        $devVariable.Details | Should -Be 'Set variable ''POWER_PLATFORM_ENVIRONMENT_ID'' to "22222222-2222-2222-2222-222222222222".'
        ($changes | Where-Object { $_.Resource -eq 'GitHub environment variable' -and $_.Details -like 'Set variable ''DATAVERSE_URL''*' }) |
            Should -BeNullOrEmpty
        ($changes | Where-Object { $_.Resource -eq 'Entra federated identity credential' }) |
            Should -BeNullOrEmpty
        ($changes | Where-Object { $_.Resource -like 'Dataverse *' }) |
            Should -BeNullOrEmpty
        ($changes | Where-Object { $_.Resource -eq 'GitHub environment secret' -and $_.Target -eq 'owner/repo/Dev-main' -and $_.Details -like '*AZURE_CLIENT_SECRET*' }) |
            Should -Not -BeNullOrEmpty
        ($changes | ConvertTo-Json -Depth 5 -Compress) | Should -Not -Match 'github-non-dataverse-secret'

        $repositoryChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates $branchStates `
                -RepoIdentity ([pscustomobject]@{ UseImmutableSubject = $false }) `
                -RepoFullName owner/repo `
                -UseImmutableWifSubject $false `
                -UseGitHubEnvironments $false `
                -UseRepositoryVariablePrefix $true `
                -EnableEnvironmentApprovals $false `
                -RequiresDataverse $false)
        $repositoryChanges | Where-Object {
            $_.Resource -eq 'GitHub repository variable' -and
            $_.Details -like '*DEV_MAIN_POWER_PLATFORM_ENVIRONMENT_ID*'
        } | Should -Not -BeNullOrEmpty
        ($repositoryChanges | Where-Object { $_.Resource -eq 'GitHub repository variable' -and $_.Details -like '*DEV_MAIN_DATAVERSE_URL*' }) |
            Should -BeNullOrEmpty
    }

    It 'plans Azure DevOps Dataverse-independent environments with variable-group credentials and no service connections' {
        $script:azdoVariableGroup = $null
        $script:azdoVariableGroupChecks = @()
        $script:azdoPipelineEnvironments = @()
        $script:azdoServiceEndpoints = @()
        Mock Get-VSTeamServiceEndpoint { return @($script:azdoServiceEndpoints) }
        Mock Get-AzDoVariableGroupByName { return $script:azdoVariableGroup }
        Mock Get-AzDoVariableGroupChecks { return @($script:azdoVariableGroupChecks) }
        Mock Get-AzDoEnvironmentByName {
            return @($script:azdoPipelineEnvironments | Where-Object { $_.name -eq $EnvironmentName })
        }
        Mock Get-AzDoBuildServiceIdentity { 'build-descriptor' }
        Mock Get-AzDoSecurityNamespaceByName { [pscustomobject]@{ Id = 'git-repositories' } }
        Mock Get-AzDoSecurityNamespaceActionBit { 1 }
        Mock Get-AzDoAccessControlEntry { $null }
        Mock Test-AzDoPipelinePermissionAuthorized { $true }
        Mock Get-AzDoSetupPipelineDefinitionPlan {
            $definitions = @(foreach ($yamlFile in $YamlFiles) {
                    [pscustomobject]@{
                        Name = Get-AzDoPipelineDefinitionName -RepositoryName $Repository.Name -PipelineName ([System.IO.Path]::GetFileNameWithoutExtension($yamlFile))
                        Id          = 10
                        YamlPath    = $yamlFile
                    }
                })
            [pscustomobject]@{ Definitions = $definitions; Changes = @() }
        }
        Mock Get-SetupDataversePrincipalChanges { throw 'Dataverse identities must not be planned.' }
        Mock Get-AzDoSetupServiceEndpointPlan { throw 'Service connections must not be planned.' }

        $secretCredentials = [pscustomobject]@{
            AuthType                    = 'Secret'
            ApplicationId               = 'example-client'
            ApplicationObjectId         = 'example-object'
            TenantId                    = 'example.invalid'
            ClientSecret                = 'azure-non-dataverse-secret'
            IsExistingServiceConnection = $false
        }
        $selectedProject = [pscustomobject]@{ Name = 'example-project'; Id = '1' }
        $mainRepository = [pscustomobject]@{ Name = 'sample-app'; Id = '10'; defaultBranch = 'refs/heads/main' }
        $branchStates = @([pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName                  = 'Dev-main'
                    FriendlyName               = 'Contoso Portal'
                    Url                        = ''
                    PowerPlatformEnvironmentId = '22222222-2222-2222-2222-222222222222'
                    Credentials                = $secretCredentials
                }
                BuildValidationEnabled = $false
                DeploymentEnvironments = @([pscustomobject]@{
                        ShortName                  = 'PROD'
                        FriendlyName               = 'Contoso Portal PROD'
                        Url                        = ''
                        PowerPlatformEnvironmentId = '33333333-3333-3333-3333-333333333333'
                        Credentials                = $secretCredentials
                    })
            })

        $changes = @(Get-AzDoSetupResourceChange `
                -BranchStates $branchStates `
                -OrganizationName example-organization `
                -SelectedProject $selectedProject `
                -MainRepo $mainRepository `
                -SharedRepositoryName ALM4Dataverse `
                -SharedRepositoryState ([ordered]@{
                    Name       = 'ALM4Dataverse'
                    Id         = '20'
                    Repository = [pscustomobject]@{ Name = 'ALM4Dataverse'; Id = '20' }
                }) `
                -RequiresDataverse $false)

        ($changes | Where-Object { $_.Resource -eq 'Azure DevOps service connection' }) |
            Should -BeNullOrEmpty
        ($changes | Where-Object { $_.Resource -eq 'Entra federated identity credential' }) |
            Should -BeNullOrEmpty
        ($changes | Where-Object { $_.Resource -like 'Dataverse *' }) |
            Should -BeNullOrEmpty
        $variableGroupChange = $changes | Where-Object {
            $_.Resource -eq 'Azure DevOps variable group' -and $_.Target -eq 'example-project/Environment-PROD'
        } | Select-Object -First 1
        $variableGroupChange.Details | Should -Match 'POWER_PLATFORM_ENVIRONMENT_ID.*33333333-3333-3333-3333-333333333333'
        $variableGroupChange.Details | Should -Match 'AZURE_CLIENT_ID.*example-client'
        $variableGroupChange.Details | Should -Match 'AZURE_TENANT_ID.*example\.invalid'
        $variableGroupChange.Details | Should -Not -Match 'DataverseServiceAccount'
        ($changes | Where-Object { $_.Resource -eq 'Azure DevOps variable group secret' -and $_.Target -eq 'example-project/Environment-PROD' }) |
            Should -Not -BeNullOrEmpty
        ($changes | ConvertTo-Json -Depth 5 -Compress) | Should -Not -Match 'azure-non-dataverse-secret'
    }
}
