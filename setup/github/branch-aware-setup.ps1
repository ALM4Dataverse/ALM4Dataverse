function Get-GitHubBranchAwareSetupContext {
    <#
    .SYNOPSIS
        Loads committed setup configuration and creates the mutable branch-aware wizard state.
    .DESCRIPTION
        Resolves the committed and cache-selected cloud, initializes the setup cloud cache,
        seeds editable configuration sections from the repository config and creates the
        GitHub wizard state shared by step closures. Copies the committed immutable-subject
        default into ProviderOptions for previews, and returns the cloud name and editor
        scriptblock callers keep using when they build the wizard steps. Does not write
        files or provision provider resources.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][object]$RepoIdentity,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @(),
        [Parameter()][switch]$ApplyConfig
    )

    $existingConfiguration = Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')
    $existingCloudName = if ($existingConfiguration.Contains('cloud')) {
        Resolve-AlmCloudName -Cloud ([string]$existingConfiguration['cloud'])
    }
    else {
        'public'
    }
    # The committed setting wins, then ALM_CLOUD/public from the setup cache. The
    # committed value is kept separately so Preview and Apply can write only an
    # actual change.
    $initialCloudName = if ($existingConfiguration.Contains('cloud')) {
        $existingCloudName
    }
    else {
        (Get-SetupCloudConfiguration).Name
    }
    $null = Initialize-SetupCloudConfiguration -Config @{ cloud = $initialCloudName }
    $initialSolutionResult = if ($existingConfiguration.Contains('solutions')) {
        [pscustomobject]@{
            Solutions = @($existingConfiguration['solutions'])
        }
    }
    else {
        $null
    }

    # Keep editable choices separate from reconstructed remote state. One BUILD
    # validation environment is shared by every branch; DEV/deploy selections are not.
    $d365AppConfigurationEditorScript = (Get-Command -Name Invoke-SetupD365AppConfigurationEditor -CommandType Function).ScriptBlock
    $wizardState = [pscustomobject]@{
        RepositoryRoot      = $CloneRoot
        RepositoryBranch    = [string]$DefaultBranch
        BranchStates        = @($branchStates)
        SolutionResult      = $initialSolutionResult
        LegacyConfigurationConversion = (Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'LegacyConfigurationConversion')
        SolutionSourceBranch = $null
        BuildValidationEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'BuildValidationEnabled')
        BuildValidationEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'BuildValidationEnvironmentName')
        BuildValidationBaselineRelease = ''
        BuildValidationEnvironmentConfiguration = (Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'ExistingBuildValidationEnvironment')
        UseImmutableWifSubject = $(if ($ApplyConfig) { [bool]$ProviderOptions['GitHubUseImmutableWifSubject'] } else { [bool](Get-OptionalObjectPropertyValue -InputObject $RepoIdentity -PropertyName 'UseImmutableSubject') })
        UseImmutableWifSubjectChosen = [bool]$ApplyConfig
        DataEntries = @(Get-SetupDataEntriesFromConfig -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        DataEntriesChanged = $false
        SecurityAssignments = Get-SetupSecurityAssignmentConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        SecurityAssignmentsChanged = $false
        D365Apps = @(Get-SetupD365AppConfiguration -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')))
        D365AppsChanged = $false
        D365AppSourceBranch = $null
        DataJobSettings = Get-SetupDataJobSettingsFromConfig -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')
        DataJobSettingsChanged = $false
        AssetsAndHooks = Get-SetupDeploymentAssetAndHookConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        AssetsAndHooksChanged = $false
        Playwright = Get-SetupPlaywrightTestConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        PlaywrightChanged = $false
        SharePointPnp = Get-SetupSharePointPnpConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        SharePointPnpChanged = $false
        ClassicPowerPagesSites = @(Get-SetupClassicPowerPagesSiteConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')))
        ClassicPowerPagesSitesChanged = $false
        BuildExportTuning = Get-SetupBuildExportTuningSettings -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        BuildExportTuningChanged = $false
        RunnerConfiguration = if ($ProviderOptions -and $ProviderOptions.Contains('runner')) { $ProviderOptions['runner'] } else { [ordered]@{} }
        ConfigurationSettings = Get-SetupConfigurationSettingMaps -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        DataverseRequirement = Get-SetupDataverseRequirementConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        DataverseRequirementChanged = $false
        Cmr = Get-SetupCmrConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        CmrChanged = $false
        DeploymentOrderChanged = $false
        Fabric = Get-SetupFabricConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        FabricChanged = $false
        Assurance = Get-SetupDeploymentAssuranceConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        AssuranceChanged = $false
        RuntimeDependencies = Get-SetupRuntimeDependencyConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        RuntimeDependenciesChanged = $false
        Modules = Get-SetupModuleConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
        ModulesChanged = $false
        # Checker rows are explicit global overrides read from the same config as
        # the other editors. The configured flag keeps the BUILD-validation default
        # in charge of solutionCheck.enabled until the user deliberately reviews it.
        SolutionCheckerSettings = Get-SolutionCheckerExplicitSettings -SolutionCheck (Get-OptionalObjectPropertyValue -InputObject (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')) -PropertyName 'solutionCheck')
        SolutionCheckerSettingsConfigured = $false
        ComponentCandidates = @()
        ComponentMappingsChanged = $false
        PublishPlan = $null
        PreviewFileChanges = @()
        PreviewResourceChanges = @()
        PreviewEnvironments = @()
        PreviewPublicationTarget = $null
        PullRequestCreationPolicyUpdatedDuringSetup = $false
    }
    $initialWarningSuppressions = @(Get-SetupWarningSuppressionConfiguration -Config $existingConfiguration)
    if ($initialWarningSuppressions.Count -gt 0) {
        $wizardState.ConfigurationSettings['warningSuppressions'] = $initialWarningSuppressions
    }
    $initialWarningErrors = @(Get-SetupWarningErrorConfiguration -Config $existingConfiguration)
    if ($initialWarningErrors.Count -gt 0) {
        $wizardState.ConfigurationSettings['warningErrors'] = $initialWarningErrors
    }
    if ($existingConfiguration.Contains('staticAnalysis') -and $null -ne $existingConfiguration['staticAnalysis']) {
        try {
            $wizardState.ConfigurationSettings['staticAnalysis'] = Get-SetupStaticAnalysisConfiguration -Config $existingConfiguration
        }
        catch {
            # Keep the malformed value so the summary and preview validation report it,
            # and let the editor replace it with a valid configuration.
            $wizardState.ConfigurationSettings['staticAnalysis'] = $existingConfiguration['staticAnalysis']
        }
    }
    if ($existingConfiguration.Contains('sharepointpnp')) {
        $wizardState.ConfigurationSettings['sharepointpnp'] = ConvertTo-SetupSharePointPnpData -Configuration $wizardState.SharePointPnp
    }
    if ($existingConfiguration.Contains('fabric') -or $existingConfiguration.Contains('fabricCliVersion')) {
        Set-SetupFabricConfigurationSetting -Settings $wizardState.ConfigurationSettings -Configuration $wizardState.Fabric
    }
    if ($existingConfiguration.Contains('deploymentAssurance')) {
        Set-SetupDeploymentAssuranceConfigurationSetting -Settings $wizardState.ConfigurationSettings -Configuration $wizardState.Assurance
    }
    # Preview must see the committed or default subject format even when the
    # Advanced step has not been opened in this run.
    $ProviderOptions['GitHubUseImmutableWifSubject'] = [bool]$wizardState.UseImmutableWifSubject

    return [pscustomobject]@{
        ExistingCloudName                 = $existingCloudName
        WizardState                       = $wizardState
        D365AppConfigurationEditorScript  = $d365AppConfigurationEditorScript
    }
}

function Get-GitHubBranchAwareSetupAdvancedStepSet {
    <#
    .SYNOPSIS
        Creates the Advanced submenu dependency, tuning and module wizard steps.
    .DESCRIPTION
        Builds the runtime dependency and build/export tuning step sets plus the module
        step and annotates them with version-gate reasons and warnings. The steps mutate
        the shared WizardState when opened and are returned to the branch-aware menu.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter(Mandatory)][string]$DocumentationRef,
        [Parameter(Mandatory)][object]$RuntimeDependenciesGate,
        [Parameter(Mandatory)][object]$BuildExportTuningGate,
        [Parameter(Mandatory)][object]$ModulesGate
    )

    $runtimeDependencySteps = @(
        foreach ($dependencyItem in @(
                [pscustomobject]@{ Name = 'PAC CLI version'; Item = 'PacCliVersion' }
                [pscustomobject]@{ Name = 'Node.js version'; Item = 'NodeVersion' }
                [pscustomobject]@{ Name = 'Azure CLI version'; Item = 'AzureCliVersion' }
                [pscustomobject]@{ Name = 'Bicep CLI version'; Item = 'BicepCliVersion' }
                [pscustomobject]@{ Name = 'Terraform CLI version'; Item = 'TerraformCliVersion' }
                [pscustomobject]@{ Name = 'PowerShell module dependencies'; Item = 'ScriptDependencies' }
                [pscustomobject]@{ Name = 'NuGet dependencies'; Item = 'NuGetDependencies' }
            )) {
            New-SetupRuntimeDependencyWizardStep `
                -Item $dependencyItem.Item `
                -Name $dependencyItem.Name `
                -WizardState $WizardState `
                -HelpRef $DocumentationRef
        }
    )
    $buildExportTuningSteps = @(
        New-SetupBuildExportTuningWizardStep -Scope Version -Name 'Version base and branch overrides' -WizardState $WizardState -HelpRef $DocumentationRef -Provider 'GitHub'
        New-SetupBuildExportTuningWizardStep -Scope Export -Name 'Export concurrency' -WizardState $WizardState -HelpRef $DocumentationRef -Provider 'GitHub'
        New-SetupBuildExportTuningWizardStep -Scope Build -Name 'Build concurrency, workarounds and version collision guard' -WizardState $WizardState -HelpRef $DocumentationRef -Provider 'GitHub'
        New-SetupBuildExportTuningWizardStep -Scope Import -Name 'Import timeout' -WizardState $WizardState -HelpRef $DocumentationRef -Provider 'GitHub'
    )
    $moduleStep = New-SetupModuleWizardStep -WizardState $WizardState -HelpRef $DocumentationRef

    foreach ($runtimeDependencyStep in @($runtimeDependencySteps)) {
        $runtimeDependencyStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $RuntimeDependenciesGate.Reason -Force
        $runtimeDependencyStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $RuntimeDependenciesGate.Warning -Force
    }
    foreach ($buildExportTuningStep in @($buildExportTuningSteps)) {
        $buildExportTuningStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $BuildExportTuningGate.Reason -Force
        $buildExportTuningStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $BuildExportTuningGate.Warning -Force
    }
    $moduleStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $ModulesGate.Reason -Force
    $moduleStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $ModulesGate.Warning -Force

    return [pscustomobject]@{
        RuntimeDependencySteps  = @($runtimeDependencySteps)
        BuildExportTuningSteps  = @($buildExportTuningSteps)
        ModuleStep              = $moduleStep
    }
}

function Invoke-GitHubBranchEnvironmentSelection {
    <#
    .SYNOPSIS
        Edits branch environment mappings and updates the shared GitHub wizard state.
    .DESCRIPTION
        Builds editable branch mappings from WizardState, runs the branch environment
        selector with DEV, deployment, BUILD validation and runtime-value callbacks, then
        validates duplicate environment assignments, empty branches and incomplete
        deployment environments before updating WizardState branch and BUILD summaries.
        Credential and service-account selections are cached for this edit session only.
        Invalid or incomplete selections throw or return to the wizard menu as before.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'allMappings', Justification = 'Required first positional argument in the nested branch-editor callback contracts.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'environmentNameToEdit', Justification = 'Focused editor target retained in the nested branch-editor callback contracts.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DocumentationRef', Justification = 'Captured by the nested branch-editor callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'IsNewRepository', Justification = 'Captured by the nested branch-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProviderOptions', Justification = 'Captured by the nested branch-editor callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PullRequestsRequired', Justification = 'Captured by the nested branch-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoFullName', Justification = 'Captured by the nested branch-editor callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoId', Justification = 'Captured by the nested branch-editor callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoOwnerId', Justification = 'Captured by the nested branch-editor callbacks.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$DocumentationRef,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter()][switch]$IsNewRepository,
        [Parameter()][AllowNull()][object]$MenuTarget,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter()][AllowNull()][object]$PullRequestsRequired,
        [Parameter(Mandatory)][string]$RepoFullName,
        [Parameter(Mandatory)][long]$RepoId,
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$RepoOwner,
        [Parameter(Mandatory)][long]$RepoOwnerId,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter(Mandatory)][object]$RequestSetupWizardBackCommand
    )

    $requestSetupWizardBackCommand = $RequestSetupWizardBackCommand
    $cachedCredentials = @()
    $cachedServiceAccounts = @()

    $initialEditTarget = $MenuTarget

    $currentBranchMappings = @($wizardState.BranchStates | ForEach-Object {
        [pscustomobject]@{
            BranchName                  = [string]$_.BranchName
            DevEnvironmentConfiguration = $_.DevEnvironmentConfiguration
            ExistingDevEnvironment      = $_.ExistingDevEnvironment
            Environments                = @($_.DeploymentEnvironments)
            BuildValidationEnabled = [bool]$_.BuildValidationEnabled
            BuildValidationEnvironmentName = [string]$_.BuildValidationEnvironmentName
            BuildValidationBaselineRelease = [string]$_.BuildValidationBaselineRelease
            BuildValidationEnvironmentConfiguration = $_.BuildValidationEnvironmentConfiguration
            ExistingBuildValidationEnvironment = $_.ExistingBuildValidationEnvironment
            PublishPlan                 = (Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'PublishPlan')
        }
    })
    $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionResult -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $CloneRoot)

    Write-AlmLegacyConfigurationConversionNotice -Conversion $wizardState.LegacyConfigurationConversion
    $selectedBranchMappings = @(Invoke-WithErrorHandling -OperationName 'Selecting deployment branches' -ScriptBlock {
        Select-BranchEnvironmentMapping `
            -InitialBranchMappings $currentBranchMappings `
            -Title 'Manage deployment branches' `
            -DocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
            -Ref $documentationRef `
            -InitialEditTarget $initialEditTarget `
            -DataverseRuntimeValueRequirements $runtimeValueRequirements `
            -IsNewRepository:$IsNewRepository `
            -PullRequestsRequired $pullRequestsRequired `
            -DefaultBranch $DefaultBranch `
            -EditDevEnvironmentScriptBlock {
                param($allMappings, $mappingToEdit, $environmentNameToEdit)

                $branchName = [string]$mappingToEdit.BranchName
                $existingDevEnvironment = $mappingToEdit.ExistingDevEnvironment
                $currentDevConfiguration = $mappingToEdit.DevEnvironmentConfiguration
                $initialConfiguration = if ($currentDevConfiguration) { $currentDevConfiguration } else { $existingDevEnvironment }

                $requiresDataverse = [bool]$wizardState.DataverseRequirement.RequiresDataverse
                if ([bool]$ProviderOptions['GitHubUseEnvironments']) {
                    Write-Host "Preparing GitHub environment 'Dev-$branchName' for the DEV environment." -ForegroundColor Green
                }
                else {
                    Write-Host "Preparing repo-level credentials for DEV environment 'Dev-$branchName'." -ForegroundColor Green
                }
                Write-Host ''

                $existingDevEnvironmentSummary = if ($currentDevConfiguration) {
                    Get-GitHubExistingEnvironmentSelectionSummary -ExistingEnvironment $currentDevConfiguration
                }
                else {
                    Get-GitHubExistingEnvironmentSelectionSummary -ExistingEnvironment $existingDevEnvironment
                }

                $updatedDevConfiguration = Invoke-GitHubEnvironmentConfigurationWizard `
                    -Title "Configure DEV environment for branch '$branchName'" `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                    -RequiresDataverse $requiresDataverse `
                    -DataverseEnvironmentPrompt "Select the DEV Dataverse environment for branch '$branchName'" `
                    -PowerPlatformEnvironmentPrompt "Select the DEV Power Platform environment for branch '$branchName'" `
                    -InitialConfiguration $initialConfiguration `
                    -InitialTargetName "Dev-$branchName" `
                    -TargetNameStepName 'Target name' `
                    -TargetNameIsFixed `
                    -OptionalConfiguration:(-not $currentDevConfiguration) `
                    -PreferredSelectionSummary $existingDevEnvironmentSummary `
                    -ExistingCredentials $cachedCredentials `
                    -ExistingServiceAccounts $cachedServiceAccounts `
                    -TenantId $TenantId `
                    -RepoName $RepoName `
                    -RepoOwner $RepoOwner `
                    -RepoFullName $RepoFullName `
                    -RepoOwnerId $repoOwnerId `
                    -RepoId $repoId `
                    -UseImmutableWifSubject $wizardState.UseImmutableWifSubject `
                    -PromptGuidanceLines @(
                        $(if ($requiresDataverse) { 'Choose the branch-specific Dataverse environment used for development and solution discovery.' } else { 'Choose the branch-specific Power Platform environment used for development and CMR app export.' }),
                        $(if ($requiresDataverse) { 'Credentials and service-account ownership are configured in separate steps.' } else { 'The environment ID is stored as POWER_PLATFORM_ENVIRONMENT_ID. Credentials are configured in the next step.' })
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                    -PromptGuidanceRef $documentationRef `
                    -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                    -HelpRef $documentationRef
                if ($updatedDevConfiguration -and $initialConfiguration) {
                    $updatedDevConfiguration = Copy-SetupDataverseRuntimeValueState `
                        -Source $initialConfiguration `
                        -Destination $updatedDevConfiguration
                }
                if ($null -eq $updatedDevConfiguration) {
                    return $currentDevConfiguration
                }

                if ($updatedDevConfiguration.Credentials -and -not ($cachedCredentials | Where-Object { $_.ApplicationId -eq $updatedDevConfiguration.Credentials.ApplicationId -and $_.TenantId -eq $updatedDevConfiguration.Credentials.TenantId })) {
                    $cachedCredentials += $updatedDevConfiguration.Credentials
                }
                if (-not [string]::IsNullOrWhiteSpace($updatedDevConfiguration.ServiceAccountUPN) -and $cachedServiceAccounts -notcontains $updatedDevConfiguration.ServiceAccountUPN) {
                    $cachedServiceAccounts += $updatedDevConfiguration.ServiceAccountUPN
                }

                return $updatedDevConfiguration
            } `
            -EditDeploymentEnvironmentsScriptBlock {
                param($allMappings, $mappingToEdit, $environmentNameToEdit, $deploymentMode)

                $initialAddEnvironment = $deploymentMode -eq 'Add'
                $branchName = [string]$mappingToEdit.BranchName
                $requiresDataverse = [bool]$wizardState.DataverseRequirement.RequiresDataverse
                $excludedDevEnvironment = if ($mappingToEdit.DevEnvironmentConfiguration) {
                    $mappingToEdit.DevEnvironmentConfiguration
                }
                elseif ($mappingToEdit.ExistingDevEnvironment) {
                    $mappingToEdit.ExistingDevEnvironment
                }
                else {
                    $null
                }
                $excludedDevUrl = if ($excludedDevEnvironment) { [string](Get-OptionalObjectPropertyValue -InputObject $excludedDevEnvironment -PropertyName 'Url') } else { $null }
                $excludedDevEnvironmentId = if ($excludedDevEnvironment) { [string](Get-OptionalObjectPropertyValue -InputObject $excludedDevEnvironment -PropertyName 'PowerPlatformEnvironmentId') } else { '' }
                $selectedDeploymentEnvironments = @(Select-ConfiguredDeploymentEnvironment `
                    -InitialEnvironments @($mappingToEdit.Environments) `
                    -InitialEditEnvironmentName $environmentNameToEdit `
                    -InitialAddEnvironment:$initialAddEnvironment `
                    -Heading "Target deployment environments for branch '$branchName'" `
                    -Title "Manage deployment environments for branch '$branchName'" `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                    -GuidanceLines @(
                        $(if ($requiresDataverse) { "Select the Dataverse targets branch '$branchName' should promote through." } else { "Select the Power Platform targets branch '$branchName' should promote through." }),
                        'Order defines promotion flow: first environment is the first stage, and each later stage depends on the previous one.'
                    ) `
                    -DocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                    -Ref $documentationRef `
                    -AddEnvironmentScriptBlock {
                        param($currentSelections)

                        $readTextWithDefaultCommand = Get-SetupCommandBinding -Name Read-TextWithDefault
                        $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack
                        $requiresDataverse = [bool]$wizardState.DataverseRequirement.RequiresDataverse

                        $currentCredentials = @($cachedCredentials)
                        $currentCredentials += @($currentSelections | ForEach-Object { $_.Credentials } | Where-Object { $null -ne $_ })
                        $currentServiceAccounts = @($cachedServiceAccounts)
                        $currentServiceAccounts += @($currentSelections | ForEach-Object { $_.ServiceAccountUPN } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                        $selectTargetName = {
                            param($environmentState)
                            $duplicate = if ($requiresDataverse) {
                                $currentSelections | Where-Object { $_.Url -ieq $environmentState.Url }
                            }
                            else {
                                $currentSelections | Where-Object {
                                    [string]$_.PowerPlatformEnvironmentId -ieq [string]$environmentState.PowerPlatformEnvironmentId
                                }
                            }
                            if ($duplicate) {
                                Write-Host 'An environment with that target is already selected for this branch.' -ForegroundColor Red
                                & $requestSetupWizardBackCommand
                            }
                            $shortName = & $readTextWithDefaultCommand `
                                -Prompt 'Enter a short name for this environment' `
                                -DefaultValue $environmentState.ShortName `
                                -PromptGuidanceLines @(
                                    'Use a concise name such as TEST, UAT, or PROD.',
                                    'This label appears in setup summaries and must be unique within the branch.'
                                ) `
                                -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md#branch-and-environment-names' `
                                -PromptGuidanceRef $documentationRef
                            if ([string]::IsNullOrWhiteSpace($shortName)) {
                                Write-Host 'An environment short name is required.' -ForegroundColor Red
                                & $requestSetupWizardBackCommand
                            }
                            if ($currentSelections | Where-Object { $_.ShortName -ieq $shortName }) {
                                Write-Host 'An environment with that short name is already selected for this branch.' -ForegroundColor Red
                                & $requestSetupWizardBackCommand
                            }
                            return $shortName.Trim()
                        }.GetNewClosure()

                        $environmentConfiguration = Invoke-GitHubEnvironmentConfigurationWizard `
                            -Title "Configure deployment environment for branch '$branchName'" `
                            -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                            -RequiresDataverse $requiresDataverse `
                            -DataverseEnvironmentPrompt "Select a Dataverse environment for branch '$branchName'" `
                            -PowerPlatformEnvironmentPrompt "Select a Power Platform environment for branch '$branchName'" `
                            -InitialTargetName '' `
                            -TargetNameStepName 'Short name' `
                            -SelectTargetNameAction $selectTargetName `
                            -ExcludedUrl $excludedDevUrl `
                            -ExcludedPowerPlatformEnvironmentId $excludedDevEnvironmentId `
                            -ExistingCredentials $currentCredentials `
                            -ExistingServiceAccounts $currentServiceAccounts `
                            -TenantId $TenantId `
                            -RepoName $RepoName `
                            -RepoOwner $RepoOwner `
                            -RepoFullName $RepoFullName `
                            -RepoOwnerId $repoOwnerId `
                            -RepoId $repoId `
                            -UseImmutableWifSubject $wizardState.UseImmutableWifSubject `
                            -PromptGuidanceLines @(
                                $(if ($requiresDataverse) { "Select the Dataverse target that branch '$branchName' should promote through." } else { "Select the Power Platform target that branch '$branchName' should promote through." }),
                                'The branch DEV environment cannot be selected as a deployment target.'
                            ) `
                            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                            -PromptGuidanceRef $documentationRef `
                            -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                            -HelpRef $documentationRef
                        if ($environmentConfiguration -and $environmentConfiguration.Credentials -and -not ($cachedCredentials | Where-Object { $_.ApplicationId -eq $environmentConfiguration.Credentials.ApplicationId -and $_.TenantId -eq $environmentConfiguration.Credentials.TenantId })) {
                            $cachedCredentials += $environmentConfiguration.Credentials
                        }
                        if ($environmentConfiguration -and -not [string]::IsNullOrWhiteSpace($environmentConfiguration.ServiceAccountUPN) -and $cachedServiceAccounts -notcontains $environmentConfiguration.ServiceAccountUPN) {
                            $cachedServiceAccounts += $environmentConfiguration.ServiceAccountUPN
                        }

                        return $environmentConfiguration
                    } `
                    -EditEnvironmentScriptBlock {
                        param($currentSelections, $environmentToEdit, $environmentIndex)

                        $readTextWithDefaultCommand = Get-SetupCommandBinding -Name Read-TextWithDefault
                        $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack
                        $requiresDataverse = [bool]$wizardState.DataverseRequirement.RequiresDataverse

                        $otherSelections = @()
                        for ($selectionIndex = 0; $selectionIndex -lt $currentSelections.Count; $selectionIndex++) {
                            if ($selectionIndex -ne $environmentIndex) {
                                $otherSelections += $currentSelections[$selectionIndex]
                            }
                        }

                        $currentCredentials = @($cachedCredentials)
                        $currentCredentials += @($otherSelections | ForEach-Object { $_.Credentials } | Where-Object { $null -ne $_ })
                        $currentServiceAccounts = @($cachedServiceAccounts)
                        $currentServiceAccounts += @($otherSelections | ForEach-Object { $_.ServiceAccountUPN } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                        $selectTargetName = {
                            param($environmentState)
                            $duplicate = if ($requiresDataverse) {
                                $otherSelections | Where-Object { $_.Url -ieq $environmentState.Url }
                            }
                            else {
                                $otherSelections | Where-Object {
                                    [string]$_.PowerPlatformEnvironmentId -ieq [string]$environmentState.PowerPlatformEnvironmentId
                                }
                            }
                            if ($duplicate) {
                                Write-Host 'An environment with that target is already selected for this branch.' -ForegroundColor Red
                                & $requestSetupWizardBackCommand
                            }
                            $shortName = & $readTextWithDefaultCommand `
                                -Prompt 'Enter a short name for this environment' `
                                -DefaultValue $environmentState.ShortName `
                                -PromptGuidanceLines @(
                                    'Use a concise name such as TEST, UAT, or PROD.',
                                    'This label appears in setup summaries and must be unique within the branch.'
                                ) `
                                -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md#branch-and-environment-names' `
                                -PromptGuidanceRef $documentationRef
                            if ([string]::IsNullOrWhiteSpace($shortName)) {
                                Write-Host 'An environment short name is required.' -ForegroundColor Red
                                & $requestSetupWizardBackCommand
                            }
                            if ($otherSelections | Where-Object { $_.ShortName -ieq $shortName }) {
                                Write-Host 'An environment with that short name is already selected for this branch.' -ForegroundColor Red
                                & $requestSetupWizardBackCommand
                            }
                            return $shortName.Trim()
                        }.GetNewClosure()
                        $environmentConfiguration = Invoke-GitHubEnvironmentConfigurationWizard `
                            -Title "Configure deployment environment '$($environmentToEdit.ShortName)' in branch '$branchName'" `
                            -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                            -RequiresDataverse $requiresDataverse `
                            -DataverseEnvironmentPrompt "Select the Dataverse environment for '$($environmentToEdit.ShortName)' in branch '$branchName'" `
                            -PowerPlatformEnvironmentPrompt "Select the Power Platform environment for '$($environmentToEdit.ShortName)' in branch '$branchName'" `
                            -InitialConfiguration $environmentToEdit `
                            -TargetNameStepName 'Short name' `
                            -SelectTargetNameAction $selectTargetName `
                            -ExcludedUrl $excludedDevUrl `
                            -ExcludedPowerPlatformEnvironmentId $excludedDevEnvironmentId `
                            -ExistingCredentials $currentCredentials `
                            -ExistingServiceAccounts $currentServiceAccounts `
                            -TenantId $TenantId `
                            -RepoName $RepoName `
                            -RepoOwner $RepoOwner `
                            -RepoFullName $RepoFullName `
                            -RepoOwnerId $repoOwnerId `
                            -RepoId $repoId `
                            -UseImmutableWifSubject $wizardState.UseImmutableWifSubject `
                            -PromptGuidanceLines @(
                                $(if ($requiresDataverse) { 'Choose the Dataverse target for this deployment stage.' } else { 'Choose the Power Platform target for this deployment stage.' }),
                                'Changing the target invalidates credentials and service-account ownership selected for the previous environment.'
                            ) `
                            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                            -PromptGuidanceRef $documentationRef `
                            -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                            -HelpRef $documentationRef
                        if ($environmentConfiguration) {
                            $environmentConfiguration = Copy-SetupDataverseRuntimeValueState `
                                -Source $environmentToEdit `
                                -Destination $environmentConfiguration
                        }
                        if ($environmentConfiguration -and $environmentConfiguration.Credentials -and -not ($cachedCredentials | Where-Object { $_.ApplicationId -eq $environmentConfiguration.Credentials.ApplicationId -and $_.TenantId -eq $environmentConfiguration.Credentials.TenantId })) {
                            $cachedCredentials += $environmentConfiguration.Credentials
                        }
                        if ($environmentConfiguration -and -not [string]::IsNullOrWhiteSpace($environmentConfiguration.ServiceAccountUPN) -and $cachedServiceAccounts -notcontains $environmentConfiguration.ServiceAccountUPN) {
                            $cachedServiceAccounts += $environmentConfiguration.ServiceAccountUPN
                        }
                        return $environmentConfiguration
                    })

                return @($selectedDeploymentEnvironments)
            } `
            -EditBuildValidationScriptBlock {
                param($allMappings, $mappingToEdit, $environmentNameToEdit)

                $readTextWithDefaultCommand = Get-SetupCommandBinding -Name Read-TextWithDefault
                $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack
                $selectBuildValidationBaselineEnvironmentCommand = Get-SetupCommandBinding -Name Select-BuildValidationBaselineEnvironment

                $branchName = [string]$mappingToEdit.BranchName
                Write-Section -Message "BUILD validation for branch '$branchName'"
                $buildValidationGuidanceLines = @(
                    'BUILD validation is configured independently for each branch.',
                    'A branch can deploy its generated artifacts to a validation environment and optionally use a separate deployment environment as its baseline source.'
                )

                $existingBuildValidationEnvironment = if ($mappingToEdit.BuildValidationEnvironmentConfiguration) {
                    $mappingToEdit.BuildValidationEnvironmentConfiguration
                }
                else {
                    $mappingToEdit.ExistingBuildValidationEnvironment
                }
                $existingBuildValidationEnvironmentName = [string](Get-OptionalObjectPropertyValue -InputObject $existingBuildValidationEnvironment -PropertyName 'ShortName')
                if ([string]::IsNullOrWhiteSpace($existingBuildValidationEnvironmentName)) {
                    $existingBuildValidationEnvironmentName = [string]$mappingToEdit.BuildValidationEnvironmentName
                }

                if (
                    [string]::IsNullOrWhiteSpace($environmentNameToEdit) -and
                    -not [bool]$mappingToEdit.BuildValidationEnabled
                ) {
                    # Already-enabled validation opens the detail editor directly;
                    # disabling is the branch menu's separate explicit action.
                    $enableBuildValidation = Read-YesNo `
                        -Prompt "Enable Dataverse deployment validation during BUILD for branch '$branchName'?" `
                        -PromptGuidanceLines $buildValidationGuidanceLines `
                        -PromptGuidanceDocRelativePath 'docs/usage/building-releases.md' `
                        -PromptGuidanceRef $documentationRef `
                        -DefaultNo
                    if (-not $enableBuildValidation) {
                        return [pscustomobject]@{
                            BuildValidationEnabled = $false
                            BuildValidationEnvironmentName = ''
                            BuildValidationBaselineRelease = ''
                            BuildValidationEnvironmentConfiguration = $null
                            ExistingBuildValidationEnvironment = $mappingToEdit.ExistingBuildValidationEnvironment
                        }
                    }
                }

                if ([bool]$ProviderOptions['GitHubUseEnvironments']) {
                    Write-Host "Preparing GitHub environment credentials for BUILD validation on '$branchName'." -ForegroundColor Green
                }
                else {
                    Write-Host "Preparing repo-level credentials for BUILD validation on '$branchName'." -ForegroundColor Green
                }

                $selectTargetName = {
                    param($environmentState)
                    $environmentName = & $readTextWithDefaultCommand `
                        -Prompt "Enter the GitHub environment name for BUILD validation on branch '$branchName'" `
                        -DefaultValue $environmentState.ShortName `
                        -PromptGuidanceLines @(
                            'This GitHub environment stores the credentials used for BUILD-time deployment validation.',
                            'Use a stable name; the suggested default is branch-specific.'
                        ) `
                        -PromptGuidanceDocRelativePath 'docs/usage/building-releases.md#build-validation' `
                        -PromptGuidanceRef $documentationRef
                    if ([string]::IsNullOrWhiteSpace($environmentName)) {
                        Write-Host 'A GitHub environment name is required for BUILD validation.' -ForegroundColor Red
                        & $requestSetupWizardBackCommand
                    }
                    return $environmentName.Trim()
                }.GetNewClosure()
                $selectBaseline = {
                    param($environmentState)
                    $baselineEnvironments = @($allMappings | ForEach-Object { @($_.Environments) })
                    $baselineParameters = @{
                        DeploymentEnvironments = $baselineEnvironments
                        ExcludedEnvironmentName = [string]$environmentState.ShortName
                        ExcludedEnvironmentUrl = [string]$environmentState.Url
                    }
                    if ([bool]$environmentState.BaselineConfigured) {
                        $baselineParameters['CurrentBaselineRelease'] = [string]$environmentState.BaselineRelease
                    }
                    & $selectBuildValidationBaselineEnvironmentCommand @baselineParameters
                }.GetNewClosure()
                $requiresDataverse = [bool]$wizardState.DataverseRequirement.RequiresDataverse
                $buildValidationConfiguration = Invoke-GitHubEnvironmentConfigurationWizard `
                    -Title "Configure BUILD validation for branch '$branchName'" `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                    -RequiresDataverse $requiresDataverse `
                    -DataverseEnvironmentPrompt "Select the Dataverse environment for BUILD validation on branch '$branchName'" `
                    -PowerPlatformEnvironmentPrompt "Select the Power Platform environment for BUILD validation on branch '$branchName'" `
                    -InitialConfiguration $existingBuildValidationEnvironment `
                    -InitialTargetName $(if ([string]::IsNullOrWhiteSpace($existingBuildValidationEnvironmentName)) { "Build-$branchName" } else { $existingBuildValidationEnvironmentName }) `
                    -TargetNameStepName 'GitHub environment name' `
                    -SelectTargetNameAction $selectTargetName `
                    -SelectBaselineAction $selectBaseline `
                    -InitialBaselineRelease ([string]$mappingToEdit.BuildValidationBaselineRelease) `
                    -BaselineConfigured:([bool]$mappingToEdit.BuildValidationEnabled) `
                    -ExistingCredentials $cachedCredentials `
                    -ExistingServiceAccounts $cachedServiceAccounts `
                    -TenantId $TenantId `
                    -RepoName $RepoName `
                    -RepoOwner $RepoOwner `
                    -RepoFullName $RepoFullName `
                    -RepoOwnerId $repoOwnerId `
                    -RepoId $repoId `
                    -UseImmutableWifSubject $wizardState.UseImmutableWifSubject `
                    -PromptGuidanceLines @(
                        $(if ($requiresDataverse) { 'Choose the Dataverse environment that BUILD should validate deployments against.' } else { 'Choose the Power Platform environment that BUILD should validate deployments against.' }),
                        'A separate deployment environment can be selected as the baseline source.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/building-releases.md' `
                    -PromptGuidanceRef $documentationRef `
                    -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                    -HelpRef $documentationRef
                if ($buildValidationConfiguration -and $existingBuildValidationEnvironment) {
                    $buildValidationConfiguration = Copy-SetupDataverseRuntimeValueState `
                        -Source $existingBuildValidationEnvironment `
                        -Destination $buildValidationConfiguration
                }
                if ($null -eq $buildValidationConfiguration) {
                    if ([bool]$mappingToEdit.BuildValidationEnabled) {
                        return [pscustomobject]@{
                            BuildValidationEnabled = $true
                            BuildValidationEnvironmentName = $(if ([string]::IsNullOrWhiteSpace($existingBuildValidationEnvironmentName)) { [string]$mappingToEdit.BuildValidationEnvironmentName } else { $existingBuildValidationEnvironmentName })
                            BuildValidationBaselineRelease = [string]$mappingToEdit.BuildValidationBaselineRelease
                            BuildValidationEnvironmentConfiguration = $mappingToEdit.BuildValidationEnvironmentConfiguration
                            ExistingBuildValidationEnvironment = $mappingToEdit.ExistingBuildValidationEnvironment
                        }
                    }
                    return [pscustomobject]@{
                        BuildValidationEnabled = $false
                        BuildValidationEnvironmentName = ''
                        BuildValidationBaselineRelease = ''
                        BuildValidationEnvironmentConfiguration = $null
                        ExistingBuildValidationEnvironment = $mappingToEdit.ExistingBuildValidationEnvironment
                    }
                }

                if ($buildValidationConfiguration.Credentials -and -not ($cachedCredentials | Where-Object { $_.ApplicationId -eq $buildValidationConfiguration.Credentials.ApplicationId -and $_.TenantId -eq $buildValidationConfiguration.Credentials.TenantId })) {
                    $cachedCredentials += $buildValidationConfiguration.Credentials
                }
                if (-not [string]::IsNullOrWhiteSpace($buildValidationConfiguration.ServiceAccountUPN) -and $cachedServiceAccounts -notcontains $buildValidationConfiguration.ServiceAccountUPN) {
                    $cachedServiceAccounts += $buildValidationConfiguration.ServiceAccountUPN
                }

                return [pscustomobject]@{
                    BuildValidationEnabled = $true
                    BuildValidationEnvironmentName = [string]$buildValidationConfiguration.ShortName
                    BuildValidationBaselineRelease = [string]$buildValidationConfiguration.BaselineRelease
                    BuildValidationEnvironmentConfiguration = $buildValidationConfiguration
                    ExistingBuildValidationEnvironment = $mappingToEdit.ExistingBuildValidationEnvironment
                }
            } `
            -EditDataverseRuntimeValuesScriptBlock {
                param($allMappings, $mappingToEdit, $environmentKind, $environmentName)

                $environmentConfiguration = switch ($environmentKind) {
                    'Dev' { $mappingToEdit.DevEnvironmentConfiguration }
                    'BuildValidation' {
                        if ($mappingToEdit.BuildValidationEnvironmentConfiguration) {
                            $mappingToEdit.BuildValidationEnvironmentConfiguration
                        }
                        else {
                            $mappingToEdit.ExistingBuildValidationEnvironment
                        }
                    }
                    'Deployment' {
                        @($mappingToEdit.Environments | Where-Object { [string]$_.ShortName -ieq $environmentName } | Select-Object -First 1)
                    }
                    default { $null }
                }
                if ($environmentConfiguration -is [array]) {
                    $environmentConfiguration = $environmentConfiguration | Select-Object -First 1
                }
                if ($null -eq $environmentConfiguration) {
                    throw "Could not find the '$environmentKind' environment '$environmentName' for branch '$($mappingToEdit.BranchName)'."
                }

                $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionResult -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $CloneRoot)
                Initialize-GitHubDataverseRuntimeValueState `
                    -EnvironmentConfiguration $environmentConfiguration `
                    -Requirements $runtimeValueRequirements `
                    -Owner $RepoOwner `
                    -Repo $RepoName `
                    -UseGitHubEnvironments ([bool]$ProviderOptions['GitHubUseEnvironments']) `
                    -UseRepositoryVariablePrefix ([bool]$ProviderOptions['GitHubUseRepositoryVariablePrefix'])
                Invoke-SetupDataverseRuntimeValueEditor `
                    -EnvironmentConfiguration $environmentConfiguration `
                    -Requirements $runtimeValueRequirements `
                    -HelpDocRelativePath 'docs/setup/dataverse-runtime-values.md' `
                    -HelpRef $documentationRef
            }
    })

    $existingStateByBranch = @{}
    foreach ($branchState in @($wizardState.BranchStates)) {
        $existingStateByBranch[$branchState.BranchName.ToLowerInvariant()] = $branchState
    }

    $updatedBranchStates = @()
    foreach ($selectedBranchMapping in $selectedBranchMappings) {
        $branchName = [string]$selectedBranchMapping.BranchName
        $branchKey = $branchName.ToLowerInvariant()
        if ($existingStateByBranch.ContainsKey($branchKey)) {
            $existingBranchState = $existingStateByBranch[$branchKey]
            $existingBranchState.DevEnvironmentConfiguration = $selectedBranchMapping.DevEnvironmentConfiguration
            $existingBranchState.DeploymentEnvironments = @($selectedBranchMapping.Environments)
            $existingBranchState.ExistingBuildValidationEnvironment = $selectedBranchMapping.ExistingBuildValidationEnvironment
            $existingBranchState.BuildValidationEnabled = [bool]$selectedBranchMapping.BuildValidationEnabled
            $existingBranchState.BuildValidationEnvironmentName = [string]$selectedBranchMapping.BuildValidationEnvironmentName
            $existingBranchState.BuildValidationBaselineRelease = [string]$selectedBranchMapping.BuildValidationBaselineRelease
            $existingBranchState.BuildValidationEnvironmentConfiguration = $selectedBranchMapping.BuildValidationEnvironmentConfiguration
            $existingBranchState.PublishPlan = Get-OptionalObjectPropertyValue -InputObject $selectedBranchMapping -PropertyName 'PublishPlan'
            $updatedBranchStates += $existingBranchState
            continue
        }

        $existingDevEnvironment = if ($branchName -ieq $DefaultBranch) {
            $ExistingSetupState.DevEnvironment
        }
        else {
            Get-GitHubExistingEnvironmentState -Owner $RepoOwner -Repo $RepoName -EnvironmentName "Dev-$branchName" -TenantId $TenantId
        }

        $existingBranchState = $wizardState.BranchStates | Where-Object { $_.BranchName -ieq $branchName } | Select-Object -First 1
        $newBranchState = New-GitHubBranchSetupState `
            -BranchName $branchName `
            -ExistingDevEnvironment $existingDevEnvironment `
            -DeploymentEnvironments @() `
            -ExistingBuildValidationEnvironment (Get-OptionalObjectPropertyValue -InputObject $existingBranchState -PropertyName 'ExistingBuildValidationEnvironment') `
            -BuildValidationEnvironmentName ([string](Get-OptionalObjectPropertyValue -InputObject $existingBranchState -PropertyName 'BuildValidationEnvironmentName')) `
            -BuildValidationBaselineRelease ([string](Get-OptionalObjectPropertyValue -InputObject $existingBranchState -PropertyName 'BuildValidationBaselineRelease'))
        $newBranchState.DevEnvironmentConfiguration = $selectedBranchMapping.DevEnvironmentConfiguration
        $newBranchState.DeploymentEnvironments = @($selectedBranchMapping.Environments)
        $newBranchState.ExistingBuildValidationEnvironment = $selectedBranchMapping.ExistingBuildValidationEnvironment
        $newBranchState.BuildValidationEnabled = [bool]$selectedBranchMapping.BuildValidationEnabled
        $newBranchState.BuildValidationEnvironmentName = [string]$selectedBranchMapping.BuildValidationEnvironmentName
        $newBranchState.BuildValidationBaselineRelease = [string]$selectedBranchMapping.BuildValidationBaselineRelease
        $newBranchState.BuildValidationEnvironmentConfiguration = $selectedBranchMapping.BuildValidationEnvironmentConfiguration
        $newBranchState.PublishPlan = Get-OptionalObjectPropertyValue -InputObject $selectedBranchMapping -PropertyName 'PublishPlan'
        $updatedBranchStates += $newBranchState
    }

    $wizardState.BranchStates = @($updatedBranchStates | Sort-Object BranchName)

    $branchMappingsForValidation = @($wizardState.BranchStates | ForEach-Object {
        [pscustomobject]@{
            BranchName   = [string]$_.BranchName
            Environments = @($_.DeploymentEnvironments)
        }
    })
    if (Test-BranchEnvironmentMappingDuplicate -BranchMappings $branchMappingsForValidation) {
        throw 'Each deployment environment can only be assigned to one branch. Resolve duplicate environment assignments before continuing.'
    }

    $branchesWithNoEnvironments = @($selectedBranchMappings | Where-Object {
        ($null -eq $_.DevEnvironmentConfiguration) -and (@($_.Environments).Count -eq 0)
    } | ForEach-Object { $_.BranchName })
    if ($branchesWithNoEnvironments.Count -gt 0) {
        $branchList = ($branchesWithNoEnvironments -join ', ')
        throw "Each configured branch must have at least one mapped environment (DEV or deployment). Remove unused branches or configure environments for: $branchList"
    }

    $wizardState.BranchStates = @($selectedBranchMappings | ForEach-Object {
        $mappedBranch = $_
        $existingBranchState = $updatedBranchStates | Where-Object { $_.BranchName -ieq $mappedBranch.BranchName } | Select-Object -First 1
        if (-not $existingBranchState) {
            $existingBranchState = New-GitHubBranchSetupState -BranchName ([string]$mappedBranch.BranchName) -ExistingDevEnvironment $null -DeploymentEnvironments @()
        }

        $existingBranchState.DevEnvironmentConfiguration = $mappedBranch.DevEnvironmentConfiguration
        $existingBranchState.DeploymentEnvironments = @($mappedBranch.Environments)
        $existingBranchState.ExistingBuildValidationEnvironment = $mappedBranch.ExistingBuildValidationEnvironment
        $existingBranchState.BuildValidationEnabled = [bool]$mappedBranch.BuildValidationEnabled
        $existingBranchState.BuildValidationEnvironmentName = [string]$mappedBranch.BuildValidationEnvironmentName
        $existingBranchState.BuildValidationBaselineRelease = [string]$mappedBranch.BuildValidationBaselineRelease
        $existingBranchState.BuildValidationEnvironmentConfiguration = $mappedBranch.BuildValidationEnvironmentConfiguration
        $existingBranchState.PublishPlan = Get-OptionalObjectPropertyValue -InputObject $mappedBranch -PropertyName 'PublishPlan'
        $existingBranchState
    })

    $enabledBuildBranches = @($wizardState.BranchStates | Where-Object { $_.BuildValidationEnabled })
    $wizardState.BuildValidationEnabled = ($enabledBuildBranches.Count -gt 0)
    $wizardState.BuildValidationEnvironmentName = if ($enabledBuildBranches.Count -eq 1) { [string]$enabledBuildBranches[0].BuildValidationEnvironmentName } else { '' }
    $wizardState.BuildValidationBaselineRelease = if ($enabledBuildBranches.Count -eq 1) { [string]$enabledBuildBranches[0].BuildValidationBaselineRelease } else { '' }
    $wizardState.BuildValidationEnvironmentConfiguration = if ($enabledBuildBranches.Count -eq 1) { $enabledBuildBranches[0].BuildValidationEnvironmentConfiguration } else { $null }

    $incompleteDeploymentEnvironments = @(
        foreach ($branchState in @($wizardState.BranchStates)) {
            foreach ($environmentConfiguration in @($branchState.DeploymentEnvironments)) {
                if ($null -eq $environmentConfiguration) {
                    continue
                }

                $missingParts = @()
                if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'ShortName'))) {
                    $missingParts += 'target name'
                }
                if ([bool]$wizardState.DataverseRequirement.RequiresDataverse) {
                    if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'Url'))) {
                        $missingParts += 'Dataverse environment'
                    }
                }
                elseif (-not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'PowerPlatformEnvironmentId')))) {
                    $missingParts += 'Power Platform environment'
                }
                if ($null -eq (Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'Credentials')) {
                    $missingParts += 'credentials'
                }
                if ([bool]$wizardState.DataverseRequirement.RequiresDataverse -and [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'ServiceAccountUPN'))) {
                    $missingParts += 'service account'
                }
                if (
                    [bool](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'ConfigurationPending') -and
                    $missingParts.Count -eq 0
                ) {
                    $missingParts += 'provider configuration'
                }

                if ($missingParts.Count -gt 0) {
                    $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'ShortName')
                    if ([string]::IsNullOrWhiteSpace($environmentName)) {
                        $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'FriendlyName')
                    }
                    if ([string]::IsNullOrWhiteSpace($environmentName)) {
                        $environmentName = 'unnamed environment'
                    }
                    [pscustomobject]@{
                        BranchName    = [string]$branchState.BranchName
                        EnvironmentName = $environmentName
                        MissingParts  = @($missingParts)
                    }
                }
            }
        }
    )

    if ($incompleteDeploymentEnvironments.Count -gt 0) {
        $incompleteEnvironmentSummary = @($incompleteDeploymentEnvironments | ForEach-Object {
            "$($_.BranchName)/$($_.EnvironmentName): $($_.MissingParts -join ', ')"
        }) -join '; '
        Write-Host "Complete these GitHub deployment environment settings before applying changes: $incompleteEnvironmentSummary. Select each listed environment under 'Choose branches and environments'." -ForegroundColor Yellow
        # Return to the navigation menu without completing this step; each environment remains directly selectable.
        & $requestSetupWizardBackCommand
    }
}

function Invoke-GitHubBranchAwareSetupSolutionsStep {
    <#
    .SYNOPSIS
        Runs the Configure solutions step action for the GitHub branch-aware wizard.
    .DESCRIPTION
        Handles solution sub-item actions, discovers an eligible DEV branch, selects
        solutions with the shared solution selector and refreshes component-mapping
        candidates. Updates WizardState solution and candidate properties; discovery
        failures remain non-fatal so existing solution configuration can be preserved.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$DocumentationRef,
        [Parameter()][AllowNull()][object]$MenuTarget,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter(Mandatory)][object]$WizardState
    )

    $menuTarget = $MenuTarget
    $menuTargetKind = [string](Get-OptionalObjectPropertyValue -InputObject $menuTarget -PropertyName 'Kind')
    $initialSolutionAction = if ($menuTargetKind -eq 'AddSolution') { 'Add' } else { '' }
    $initialSolutionName = if ($menuTargetKind -eq 'Solution') {
        [string](Get-OptionalObjectPropertyValue -InputObject $menuTarget -PropertyName 'SolutionName')
    }
    else { '' }
    Write-Section `
        -Message 'Configure solutions'

    if (-not [bool]$wizardState.DataverseRequirement.RequiresDataverse) {
        Write-Host 'Solutions are not available when Requires Dataverse is No. Change it in Configure Dataverse requirement, or configure CMR apps in the Copilot Managed Runtime apps step instead.' -ForegroundColor Yellow
        return
    }

    if ($menuTargetKind -eq 'Solution' -and (Invoke-SetupSolutionSubItemAction `
                -SolutionData $wizardState.SolutionResult `
                -SolutionName $initialSolutionName `
                -RepositoryRoot $CloneRoot `
                -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                -HelpRef $documentationRef)) {
        return
    }

    $candidateBranches = @($wizardState.BranchStates | Where-Object { $_.DevEnvironmentConfiguration })
    if ($candidateBranches.Count -eq 0) {
        Write-Host 'No branch currently has a DEV environment configured, so solution selection will be skipped for now.' -ForegroundColor Yellow
        $wizardState.SolutionSourceBranch = $null
        return
    }

    $sourceBranchState = $null
    $solutionDiscovery = $null
    foreach ($candidateBranchState in $candidateBranches) {
        $candidateEnvironment = $candidateBranchState.DevEnvironmentConfiguration
        $candidateEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $candidateEnvironment -PropertyName 'Url')
        if ([string]::IsNullOrWhiteSpace($candidateEnvironmentUrl)) {
            continue
        }

        try {
            $candidateDiscovery = Get-DataverseSolutionsSelection `
                -ExistingEnvironmentUrl $candidateEnvironmentUrl `
                -ExistingEnvironmentConfiguration $candidateEnvironment `
                -UseConfiguredEnvironment `
                -DiscoveryOnly
        }
        catch {
            if ((Test-IsSetupWizardBackException -Exception $_.Exception) -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                throw
            }
            Write-Host "Could not check the DEV environment for branch '$($candidateBranchState.BranchName)' ($candidateEnvironmentUrl): $($_.Exception.Message) Trying the next configured DEV environment." -ForegroundColor Yellow
            continue
        }

        if (-not (Get-OptionalObjectPropertyValue -InputObject $candidateDiscovery -PropertyName 'HasEligibleSolutions')) {
            Write-Host "No user-created unmanaged solutions were found for branch '$($candidateBranchState.BranchName)'. Checking the next configured DEV environment..." -ForegroundColor DarkGray
            continue
        }

        $sourceBranchState = $candidateBranchState
        $solutionDiscovery = $candidateDiscovery
        break
    }

    if (-not $sourceBranchState) {
        Write-Host 'No user-created unmanaged solutions were found in any configured DEV environment. Existing solution configuration will be preserved.' -ForegroundColor Yellow
        $wizardState.SolutionSourceBranch = $null
        $wizardState.ComponentCandidates = @()
        return
    }

    $wizardState.SolutionSourceBranch = $sourceBranchState.BranchName
    $existingConfigPath = Join-Path $CloneRoot 'alm-config.psd1'
    $wizardState.SolutionResult = Invoke-WithErrorHandling -OperationName 'Selecting solutions' -ScriptBlock {
        Get-DataverseSolutionsSelection `
            -ExistingConfigPath $existingConfigPath `
            -ExistingEnvironmentUrl $sourceBranchState.DevEnvironmentConfiguration.Url `
            -ExistingEnvironmentConfiguration $sourceBranchState.DevEnvironmentConfiguration `
            -UseConfiguredEnvironment `
            -AvailableSolutions $solutionDiscovery.AvailableSolutions `
            -DiscoveredConnection $solutionDiscovery.Connection `
            -InitialAction $initialSolutionAction `
            -InitialSolutionName $initialSolutionName `
            -RepositoryRoot $CloneRoot `
            -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
    }
    $wizardState.ComponentCandidates = @()
    $solutionRecords = @((Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionResult -PropertyName 'SolutionRecords'))
    $solutionEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionResult -PropertyName 'EnvironmentUrl')
    if ($solutionRecords.Count -gt 0) {
        $wizardState.ComponentCandidates = @(Get-SetupSolutionComponentCandidateForRepository `
                -RepositoryRoot $CloneRoot `
                -EnvironmentUrl $solutionEnvironmentUrl `
                -TenantId $TenantId `
                -SolutionRecords $solutionRecords)
    }
}

function Invoke-GitHubBranchAwareSetupAdvancedStep {
    <#
    .SYNOPSIS
        Runs the Advanced submenu action for the GitHub branch-aware wizard.
    .DESCRIPTION
        Binds the nested advanced editors, creates the security-assignment, environment
        value source, runner and OIDC subject steps, then opens the nested wizard with
        the shared dependency, tuning and module steps. Updated runner and immutable
        subject choices are copied back into ProviderOptions.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ApplyConfig', Justification = 'Captured by the nested CMR warning action.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'CloneRoot', Justification = 'Captured by nested advanced editor actions.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DefaultBranch', Justification = 'Captured by the nested environment value source action.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoFullName', Justification = 'Captured by the nested OIDC subject action.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Captured by nested advanced editor actions.')]
    [CmdletBinding()]
    param(
        [Parameter()][switch]$ApplyConfig,
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$DocumentationRef,
        [Parameter(Mandatory)][object]$EnvironmentValueSourceGate,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter(Mandatory)][string]$RepoFullName,
        [Parameter(Mandatory)][object]$RepoIdentity,
        [Parameter(Mandatory)][object]$RunnerGate,
        [Parameter()][AllowEmptyCollection()][object[]]$RuntimeDependencySteps = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$BuildExportTuningSteps = @(),
        [Parameter(Mandatory)][object]$ModuleStep,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter()][object]$WarningSuppressionsGate = $null,
        [Parameter()][object]$StaticAnalysisGate = $null,
        [Parameter()][object]$DeploymentOrderGate = $null
    )

    # Re-deriving from the repository identity on every revisit discarded an
    # explicit earlier choice, so only initialize until the user decides.
    if (-not $wizardState.UseImmutableWifSubjectChosen) {
        $wizardState.UseImmutableWifSubject = [bool](Get-OptionalObjectPropertyValue -InputObject $RepoIdentity -PropertyName 'UseImmutableSubject')
        $wizardState.UseImmutableWifSubjectChosen = $true
    }

    $runnerConfigurationSummaryCommand = Get-SetupCommandBinding -Name Get-SetupRunnerConfigurationSummary
    $packageDeployerWarningCommand = Get-SetupCommandBinding -Name Get-SetupWizardPackageDeployerWarning
    $securityAssignmentEditorCommand = Get-SetupCommandBinding -Name Invoke-SetupSecurityAssignmentEditor
    $securityAssignmentWarningCommand = Get-SetupCommandBinding -Name Get-SetupSecurityAssignmentWarning
    $immutableSubjectChangelogUrl = 'https://github.blog/changelog/2026-04-23-immutable-subject-claims-for-github-actions-oidc-tokens/#opt-in-for-existing-repositories'
    $securityAssignmentStep = [pscustomobject]@{
        Name = 'Security assignments'
        IsComplete = $true
        IsOptional = $true
        Summary = {
            $roleCount = @($wizardState.SecurityAssignments.securityRoles).Count
            $profileCount = @($wizardState.SecurityAssignments.columnSecurityProfiles).Count
            $membershipCount = @($wizardState.SecurityAssignments.teamMemberships).Count
            $excludeCount = @($wizardState.SecurityAssignments.excludeEnvironments).Count
            "$roleCount role rule(s), $profileCount profile rule(s), $membershipCount membership rule(s), $excludeCount exclusion(s)"
        }.GetNewClosure()
        Warning = {
            & $securityAssignmentWarningCommand -Configuration $wizardState.SecurityAssignments -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
        }.GetNewClosure()
        Action = {
            $devEnvironmentUrl = [string]($wizardState.BranchStates | ForEach-Object {
                    $state = $_
                    $devEnvironment = $state.ExistingDevEnvironment
                    if ($null -eq $devEnvironment) {
                        $devEnvironment = $state.DevEnvironmentConfiguration
                    }
                    [string]$devEnvironment.Url
                } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
            $result = & $securityAssignmentEditorCommand `
                -Configuration $wizardState.SecurityAssignments `
                -EnvironmentUrl $devEnvironmentUrl `
                -TenantId $TenantId `
                -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                -HelpDocRelativePath 'docs/usage/security-assignments.md' `
                -HelpRef $documentationRef
            if ($null -eq $result) { return }
            $wizardState.SecurityAssignments = $result.Configuration
            $wizardState.SecurityAssignmentsChanged = [bool]$wizardState.SecurityAssignmentsChanged -or [bool]$result.Changed
        }.GetNewClosure()
    }
    $environmentValueSourcesStep = [pscustomobject]@{
        Name = 'Configure environment value sources'
        Help = Get-SetupStepHelpText -Name 'Configure environment value sources'
        HelpDocRelativePath = 'docs/usage/environment-value-sources.md'
        IsComplete = $true
        IsOptional = $true
        UnavailableReason = $environmentValueSourceGate.Reason
        UnavailableWarning = $environmentValueSourceGate.Warning
        Summary = {
            Get-SetupEnvironmentValueSourcesSummary -Sources $wizardState.ConfigurationSettings['environmentValueSources']
        }
        Action = {
            $initialSources = if ($wizardState.ConfigurationSettings.Contains('environmentValueSources')) { $wizardState.ConfigurationSettings['environmentValueSources'] } else { @{} }
            $environmentNames = @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates) |
                    ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') } |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                    Sort-Object -Unique)
            $secretVariableNames = @(Get-SetupDataverseSecretVariableName -Requirements @(
                    Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionResult -PropertyName 'RuntimeValueRequirements'
                ))
            $updatedSources = Invoke-SetupEnvironmentValueSourceEditor `
                -InitialSources $initialSources `
                -EnvironmentNames $environmentNames `
                -SecretVariableNames $secretVariableNames `
                -DefaultBranch $DefaultBranch `
                -TenantId $TenantId `
                -HelpDocRelativePath 'docs/usage/environment-value-sources.md' `
                -HelpRef $documentationRef
            if ($updatedSources.Count -gt 0 -or $wizardState.ConfigurationSettings.Contains('environmentValueSources')) {
                Assert-SetupEnvironmentValueSources -Sources $updatedSources -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                $wizardState.ConfigurationSettings['environmentValueSources'] = $updatedSources
            }
        }
    }
    $advancedSteps = @(
        [pscustomobject]@{
            Name = 'Configure job runners'
            IsComplete = $true
            IsOptional = $true
            UnavailableReason = $runnerGate.Reason
            UnavailableWarning = $runnerGate.Warning
            Summary = {
                & $runnerConfigurationSummaryCommand -Configuration $wizardState.RunnerConfiguration
            }.GetNewClosure()
            Warning = {
                & $packageDeployerWarningCommand -WizardState $wizardState -Provider 'GitHub' -Code 'ALM-118'
            }.GetNewClosure()
            Action = {
                $wizardState.RunnerConfiguration = Invoke-SetupRunnerConfigurationEditor `
                    -Provider GitHub `
                    -InitialConfiguration $wizardState.RunnerConfiguration `
                    -HelpDocRelativePath 'docs/setup/advanced-settings.md#job-runners' `
                    -HelpRef $documentationRef
            }.GetNewClosure()
        }
    ) + @(
        [pscustomobject]@{
            Name = 'GitHub OIDC subject format'
            IsComplete = $true
            IsOptional = $true
            Summary = {
                if ($wizardState.UseImmutableWifSubject) { 'Immutable subjects' } else { 'Legacy subjects' }
            }.GetNewClosure()
            Action = {
                $selection = Select-FromMenu `
                    -Title "GitHub OIDC subject format for '$RepoFullName'" `
                    -Items @(
                        'Immutable subjects (recommended)'
                        'Legacy subjects'
                    ) `
                    -PromptGuidanceLines @(
                        'Applies when at least one ALM4Dataverse credential uses workload identity federation.'
                        'Immutable owner/repository IDs reduce the risk of trust being reused after a name is recycled.'
                        'Risk: other workflows or applications in this repository that trust legacy subjects may stop authenticating until their cloud credentials are updated.'
                        "Changelog: $immutableSubjectChangelogUrl"
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/config/github-secrets.md#entra-id-federated-credential-setup' `
                    -PromptGuidanceRef $documentationRef
                if ($null -eq $selection) { return }
                $wizardState.UseImmutableWifSubject = ($selection -eq 0)
                $wizardState.UseImmutableWifSubjectChosen = $true
                if (-not $wizardState.UseImmutableWifSubject) {
                    Write-Host 'Keeping legacy GitHub OIDC subjects. Federated credentials will use the existing repository format.' -ForegroundColor Yellow
                }
            }
        }
    ) + @(
        [pscustomobject]@{
            Name = 'Configuration ownership'
            IsComplete = $true
            IsOptional = $true
            Summary = {
                Get-SetupConfigurationOwnershipSummary -Ownership @(
                    Get-SetupConfigurationOwnership -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1'))
                )
            }
            Action = {
                Show-SetupConfigurationOwnershipForPath -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')
            }
        }
    ) + @($securityAssignmentStep) + @($environmentValueSourcesStep) + @($runtimeDependencySteps) + @($buildExportTuningSteps) + @($moduleStep)

    $deploymentOrderStep = New-SetupDeploymentOrderWizardStep -WizardState $wizardState -HelpRef $documentationRef
    if ($null -ne $DeploymentOrderGate) {
        $deploymentOrderStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $DeploymentOrderGate.Reason -Force
        $deploymentOrderStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $DeploymentOrderGate.Warning -Force
    }
    $staticAnalysisStep = Get-SetupStaticAnalysisWizardStep -WizardState $wizardState -HelpRef $documentationRef
    if ($null -ne $StaticAnalysisGate) {
        $staticAnalysisStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $StaticAnalysisGate.Reason -Force
        $staticAnalysisStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $StaticAnalysisGate.Warning -Force
    }
    $warningSuppressionStep = Get-SetupWarningSuppressionWizardStep -WizardState $wizardState -HelpRef $documentationRef
    if ($null -ne $WarningSuppressionsGate) {
        $warningSuppressionStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $WarningSuppressionsGate.Reason -Force
        $warningSuppressionStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $WarningSuppressionsGate.Warning -Force
    }
    $advancedSteps = @($advancedSteps) + @($deploymentOrderStep) + @($staticAnalysisStep) + @($warningSuppressionStep)

    $null = Invoke-SetupWizard `
        -Title 'Advanced GitHub settings' `
        -Steps $advancedSteps `
        -ApplyAction { return $true } `
        -ApplyActionName 'Back to setup' `
        -ReturnToCaller `
        -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
        -HelpRef $documentationRef
    if ($null -ne $ProviderOptions) {
        $ProviderOptions['runner'] = $wizardState.RunnerConfiguration
    }
    $ProviderOptions['GitHubUseImmutableWifSubject'] = [bool]$wizardState.UseImmutableWifSubject
}

function Test-GitHubBranchAwareSetupPreviewConfiguration {
    <#
    .SYNOPSIS
        Validates branch-aware selections before building the setup preview.
    .DESCRIPTION
        Checks Advanced dependency, module, data scheduling, build/export tuning,
        Dataverse requirement, security assignment, CMR, Fabric, deployment-assurance
        and unsupported configuration values. Displays the first error reason and returns false
        for invalid selections; returns true when preview may continue. Does not
        write files, sync cloud configuration or provision provider resources.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][object]$SetupVersionProfile
    )

    $setupVersionProfile = $SetupVersionProfile

    # Preview cannot report a thrown validation error the way Apply does,
    # so an invalid hand-edited dependency or tuning value returns to the
    # menu instead.
    $deploymentOrderDataPaths = @($wizardState.DataEntries | Where-Object { $null -ne $_ } | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
    $deploymentOrderErrors = @(Get-SetupDeploymentOrderIssue `
            -WizardState $wizardState `
            -RepositoryRoot $CloneRoot `
            -Assets @($wizardState.AssetsAndHooks.Assets) `
            -DataPath $deploymentOrderDataPaths `
            -AssetsAndHooks $wizardState.AssetsAndHooks |
            Where-Object { $_.Severity -eq 'Error' })
    if ($deploymentOrderErrors.Count -gt 0) {
        Write-Host "Fix the deployment order before previewing: $($deploymentOrderErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $runtimeDependencyErrors = @(Get-SetupRuntimeDependencyIssue `
            -Configuration $wizardState.RuntimeDependencies `
            -Defaults $wizardState.RuntimeDependencyDefaults |
            Where-Object { $_.Severity -eq 'Error' })
    if ($runtimeDependencyErrors.Count -gt 0) {
        Write-Host "Fix the Advanced runtime dependencies before previewing: $($runtimeDependencyErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $moduleErrors = @(Get-SetupModuleConfigurationIssue -Configuration $wizardState.Modules | Where-Object Severity -eq 'Error')
    if ($moduleErrors.Count -gt 0) {
        Write-Host "Fix the Bicep and Terraform modules before previewing: $($moduleErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $dataJobSettingError = Get-SetupDataJobSettingError -Settings $wizardState.DataJobSettings
    if (-not [string]::IsNullOrWhiteSpace($dataJobSettingError)) {
        Write-Host "Fix the data scheduling setting before previewing: $dataJobSettingError" -ForegroundColor Yellow
        return $false
    }
    $tuningErrors = @(Get-SetupBuildExportTuningIssue -Settings $wizardState.BuildExportTuning | Where-Object { $_.Severity -eq 'Error' })
    if ($tuningErrors.Count -gt 0) {
        Write-Host "Fix the Advanced build, export and deployment settings before previewing: $($tuningErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $wizardTuning = Get-OptionalObjectPropertyValue -InputObject $wizardState -PropertyName 'BuildExportTuning'
    $wizardDataverseRequirement = Get-OptionalObjectPropertyValue -InputObject $wizardState -PropertyName 'DataverseRequirement'
    $packageDeployerIssue = Get-SetupPackageDeployerConfigurationIssue -BuildExportTuning $wizardTuning -DataverseRequirement $wizardDataverseRequirement
    if (-not [string]::IsNullOrWhiteSpace($packageDeployerIssue)) {
        Write-Host "Fix the Package Deployer configuration before previewing: $packageDeployerIssue" -ForegroundColor Yellow
        return $false
    }
    $staticAnalysisErrors = @(Get-SetupStaticAnalysisIssue -Configuration $wizardState.ConfigurationSettings['staticAnalysis'] | Where-Object { $_.Severity -eq 'Error' })
    if ($staticAnalysisErrors.Count -gt 0) {
        Write-Host "Fix the static analysis settings before previewing: $($staticAnalysisErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $dataverseRequirementErrors = @(Test-SetupDataverseRequirementConfiguration -Configuration $wizardState.DataverseRequirement | Where-Object { $_.Severity -eq 'Error' })
    if ($dataverseRequirementErrors.Count -gt 0) {
        Write-Host "Fix the Dataverse requirement before previewing: $($dataverseRequirementErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $securityAssignmentErrors = @(Get-SetupSecurityAssignmentIssue -Configuration $wizardState.SecurityAssignments | Where-Object { $_.Severity -eq 'Error' })
    if ($securityAssignmentErrors.Count -gt 0) {
        Write-Host "Fix the security assignments before previewing: $($securityAssignmentErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $cmrErrors = @(Test-SetupCmrConfiguration -Configuration $wizardState.Cmr | Where-Object Severity -eq 'Error')
    if ($cmrErrors.Count -gt 0) {
        Write-Host "Fix the CMR configuration before previewing: $($cmrErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $fabricErrors = @(Test-SetupFabricConfiguration -Configuration $wizardState.Fabric -RepositoryRoot $CloneRoot | Where-Object Severity -eq 'Error')
    if ($fabricErrors.Count -gt 0) {
        Write-Host "Fix the Power BI and Fabric configuration before previewing: $($fabricErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }
    $assuranceErrors = @(Test-SetupDeploymentAssuranceConfiguration -Configuration $wizardState.Assurance -KnownEnvironments @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($wizardState.BranchStates)) | Where-Object Severity -eq 'Error')
    if ($assuranceErrors.Count -gt 0) {
        Write-Host "Fix the deployment assurance configuration before previewing: $($assuranceErrors[0].Message)" -ForegroundColor Yellow
        return $false
    }

    $unsupportedSetupKeys = @(Get-AlmUnsupportedConfigKey `
            -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')) `
            -VersionProfile $setupVersionProfile)
    if ($unsupportedSetupKeys.Count -gt 0) {
        Write-Host "The configuration contains settings unsupported by ALM4Dataverse $($setupVersionProfile.Label): $(@($unsupportedSetupKeys | ForEach-Object { $_.Key }) -join ', '). Upgrade the ALM4Dataverse version or remove those settings before previewing." -ForegroundColor Yellow
        return $false
    }

    return $true
}

function Invoke-GitHubBranchAwareSetupPreview {
    <#
    .SYNOPSIS
        Validates branch-aware GitHub selections and produces the setup preview.
    .DESCRIPTION
        Rejects invalid Advanced, data, security, CMR, Fabric, deployment-assurance,
        unsupported configuration or invalid dependency values with a displayed reason
        and returns false. Otherwise syncs cloud configuration, builds file and resource
        change previews, stores preview data in WizardState, displays the change review
        and returns true. Preview-only runs do not provision provider resources.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][switch]$ApplyConfig,
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter()][switch]$IsNewRepository,
        [Parameter()][switch]$PreviewOnly,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter(Mandatory)][string]$RepoFullName,
        [Parameter(Mandatory)][object]$RepoIdentity,
        [Parameter()][AllowEmptyCollection()][int[]]$RequiredReviewerIds = @(),
        [Parameter(Mandatory)][System.Collections.IDictionary]$SharedWorkflowRepositoryState,
        [Parameter(Mandatory)][object]$SetupVersionProfile,
        [Parameter()][switch]$SkipChangeReview,
        [Parameter(Mandatory)][scriptblock]$SyncCloudConfigurationSetting,
        [Parameter(Mandatory)][object]$WizardState
    )

    $syncCloudConfigurationSetting = $SyncCloudConfigurationSetting

    if (-not (Test-GitHubBranchAwareSetupPreviewConfiguration `
                -WizardState $wizardState `
                -CloneRoot $CloneRoot `
                -SetupVersionProfile $SetupVersionProfile)) {
        return $false
    }

    Show-SetupConfigurationOwnershipForPath `
        -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1') `
        -Heading 'Configuration ownership'

    & $syncCloudConfigurationSetting
    $artifactPreview = Get-GitHubSetupArtifactsPreview `
        -RepoRoot $CloneRoot `
        -CopyRoot $copyRoot `
        -DefaultBranch $DefaultBranch `
        -Repository $SharedWorkflowRepositoryState.Repository `
        -Ref $SharedWorkflowRepositoryState.Reference `
        -PromotionMode ([string]$ProviderOptions['GitHubDeploymentPromotionMode']) `
        -ExistingSetupState $ExistingSetupState `
        -BranchStates @($wizardState.BranchStates) `
        -ProviderOptions $ProviderOptions `
        -ConfigurationSettings (Get-SetupConfigurationWriteSetting `
            -Settings $wizardState.ConfigurationSettings `
            -D365Apps @($wizardState.D365Apps) `
            -PersistD365Apps:$wizardState.D365AppsChanged `
            -SecurityAssignments $(if ($wizardState.SecurityAssignmentsChanged) { $wizardState.SecurityAssignments } else { $null }) `
            -PersistSecurityAssignments:$wizardState.SecurityAssignmentsChanged `
            -Playwright $(if ($wizardState.PlaywrightChanged) { ConvertTo-SetupPlaywrightConfigurationData -Configuration $wizardState.Playwright } else { $null })) `
        -DataverseRuntimeSecretNames @(@(Get-SetupDataverseSecretVariableName -Requirements @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionResult -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $CloneRoot)) + @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration $wizardState.Playwright) | Select-Object -Unique) `
        -SolutionResult $wizardState.SolutionResult `
        -Data $(if ($wizardState.DataEntriesChanged) { @($wizardState.DataEntries) } else { $null }) `
        -DataJobSettings $(if ($wizardState.DataJobSettingsChanged) { $wizardState.DataJobSettings } else { $null }) `
        -SolutionCheckerSettings $(if ($wizardState.SolutionCheckerSettingsConfigured) { $wizardState.SolutionCheckerSettings } else { $null }) `
        -AssetsAndHooks $(if ($wizardState.AssetsAndHooksChanged) { $wizardState.AssetsAndHooks } else { $null }) `
        -ClassicPowerPagesSites $(if ($wizardState.ClassicPowerPagesSitesChanged) { ,@($wizardState.ClassicPowerPagesSites) } else { $null }) `
        -RuntimeDependencies $(if ($wizardState.RuntimeDependenciesChanged) { $wizardState.RuntimeDependencies } else { $null }) `
        -RuntimeDependencyDefaults $wizardState.RuntimeDependencyDefaults `
        -BuildExportTuning $(if ($wizardState.BuildExportTuningChanged) { $wizardState.BuildExportTuning } else { $null }) `
        -Modules $(if ($wizardState.ModulesChanged) { $wizardState.Modules } else { $null }) `
        -Playwright $wizardState.Playwright

    $resourceChanges = @()
    $resourceChangeNote = if ($ApplyConfig) {
        'ApplyConfig only modifies repository files; it does not provision GitHub, Entra ID, or Dataverse resources.'
    }
    else {
        $resourceChanges = @(Get-GitHubSetupResourceChange `
                -BranchStates @($wizardState.BranchStates) `
                -RepoIdentity $RepoIdentity `
                -RepoFullName $RepoFullName `
                -UseImmutableWifSubject $wizardState.UseImmutableWifSubject `
                -UseGitHubEnvironments ([bool]$ProviderOptions['GitHubUseEnvironments']) `
                -UseRepositoryVariablePrefix ([bool]$ProviderOptions['GitHubUseRepositoryVariablePrefix']) `
                -EnableEnvironmentApprovals ([string]$ProviderOptions['GitHubDeploymentPromotionMode'] -eq 'environment-approval') `
                -PullRequestCreationPolicyUpdatedDuringSetup:$wizardState.PullRequestCreationPolicyUpdatedDuringSetup `
                -RequiredReviewerIds $(if ([string]$ProviderOptions['GitHubDeploymentPromotionMode'] -eq 'environment-approval') { @($RequiredReviewerIds) } else { @() }) `
                -RuntimeValueRequirements @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionResult -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $CloneRoot) `
                -RequiresDataverse ([bool]$wizardState.DataverseRequirement.RequiresDataverse) `
                -PlaywrightConfiguration $wizardState.Playwright `
                -PlaywrightAccounts @($wizardState.Playwright.accounts) `
                -IsNewRepository:$IsNewRepository `
                -SharedWorkflowRepositoryState $SharedWorkflowRepositoryState `
                -SharedWorkflowTargetReference ([string]$ALM4DataverseRef))
        'The list shows only changes that remain to be made.'
    }

    $wizardState.PreviewFileChanges = @($artifactPreview.FileChanges)
    $wizardState.PreviewResourceChanges = @($resourceChanges)
    $wizardState.PreviewEnvironments = @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates))
    $wizardState.PreviewPublicationTarget = Get-SetupReviewPublicationTarget `
        -RepositoryName $RepoFullName `
        -RepositoryUrl "https://github.com/$RepoFullName" `
        -PublishPlan $wizardState.PublishPlan

    $summaryAction = {
        Write-Section -Message 'Review setup changes'
        # The same environment can serve as a deployment target and the
        # BUILD validation target, so show each short name once.
        $allConfiguredEnvironments = @()
        $seenEnvironmentNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($branchState in @($wizardState.BranchStates)) {
            $environmentCandidates = @()
            if ($branchState.DevEnvironmentConfiguration) {
                $environmentCandidates += $branchState.DevEnvironmentConfiguration
            }
            $environmentCandidates += @($branchState.DeploymentEnvironments)
            if ($branchState.BuildValidationEnabled -and $branchState.BuildValidationEnvironmentConfiguration) {
                $environmentCandidates += $branchState.BuildValidationEnvironmentConfiguration
            }
            foreach ($environmentCandidate in $environmentCandidates) {
                if ($null -eq $environmentCandidate) { continue }
                $candidateName = [string]$environmentCandidate.ShortName
                if ([string]::IsNullOrWhiteSpace($candidateName) -or $seenEnvironmentNames.Add($candidateName)) {
                    $allConfiguredEnvironments += $environmentCandidate
                }
            }
        }

        $branchMappingsForReview = @($wizardState.BranchStates | ForEach-Object {
            [pscustomobject]@{
                BranchName                     = [string]$_.BranchName
                DevEnvironmentConfiguration    = $_.DevEnvironmentConfiguration
                Environments                   = @($_.DeploymentEnvironments)
                BuildValidationEnabled         = [bool]$_.BuildValidationEnabled
                BuildValidationEnvironmentName = [string]$_.BuildValidationEnvironmentName
                BuildValidationBaselineRelease = [string]$_.BuildValidationBaselineRelease
            }
        })
        $buildValidationSummaries = @($wizardState.BranchStates | Where-Object { $_.BuildValidationEnabled } | ForEach-Object {
            "$($_.BranchName): $($_.BuildValidationEnvironmentName)"
        })
        $buildBaselineSummaries = @($wizardState.BranchStates | Where-Object { $_.BuildValidationEnabled -and -not [string]::IsNullOrWhiteSpace([string]$_.BuildValidationBaselineRelease) } | ForEach-Object {
            "$($_.BranchName): $($_.BuildValidationBaselineRelease)"
        })
        $fileChanges = @($artifactPreview.FileChanges)
        Show-KeyValueSummaryTable -Heading 'Setup summary' -Values ([ordered]@{
            'Setup type'              = $(if ($IsNewRepository) { 'Complete setup for a new repository' } else { 'Changes to existing repository setup' })
            'Repository'              = $RepoFullName
            'Shared workflow source'  = $SharedWorkflowRepositoryState.Repository
            'Shared workflow ref'     = $SharedWorkflowRepositoryState.Reference
            'Credential storage'      = $(if ([bool]$ProviderOptions['GitHubUseEnvironments']) { 'GitHub environments' } else { 'Repository variables + environment secrets' })
            'Immutable OIDC subject'  = $(if ($wizardState.UseImmutableWifSubject) { 'Enabled' } else { 'Disabled' })
            'Promotion mode'          = [string]$ProviderOptions['GitHubDeploymentPromotionMode']
            'Configured branches'     = [string]$wizardState.BranchStates.Count
            'BUILD validation'        = $(if ($buildValidationSummaries.Count -gt 0) { $buildValidationSummaries -join '; ' } else { 'Disabled' })
            'BUILD validation baseline' = $(if ($buildBaselineSummaries.Count -gt 0) { $buildBaselineSummaries -join '; ' } else { '<none>' })
            'Solution source branch'  = $(if ([string]::IsNullOrWhiteSpace($wizardState.SolutionSourceBranch)) { '<none>' } else { $wizardState.SolutionSourceBranch })
            'Solutions selected'      = [string]$(if ($wizardState.SolutionResult) { @($wizardState.SolutionResult.Solutions).Count } else { 0 })
            'Solution checker'        = (Get-SolutionCheckerSettingsSummary -Settings $wizardState.SolutionCheckerSettings)
            'Dataverse requirement'   = "$(Get-SetupDataverseRequirementSummary -Configuration $wizardState.DataverseRequirement)$(if ($wizardState.DataverseRequirementChanged) { ' (changed)' } else { ' (unchanged)' })"
            'CMR apps'                = "$(Get-SetupCmrSummary -Configuration $wizardState.Cmr -Defaults $wizardState.RuntimeDependencyDefaults)$(if ($wizardState.CmrChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Power BI and Fabric workspaces' = "$(Get-SetupFabricSummary -Configuration $wizardState.Fabric -Defaults $wizardState.RuntimeDependencyDefaults)$(if ($wizardState.FabricChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Deployment assurance'    = "$(Get-SetupDeploymentAssuranceSummary -Configuration $wizardState.Assurance)$(if ($wizardState.AssuranceChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Data configuration'      = "$([string]@($wizardState.DataEntries).Count) entries; $(Get-SetupDataJobSettingsSummary -Settings $wizardState.DataJobSettings)$(if ($wizardState.DataJobSettingsChanged) { ' (changed)' } else { '' })"
            'Assets and hooks'        = $(if ($wizardState.AssetsAndHooksChanged) { "$(@($wizardState.AssetsAndHooks.Assets).Count) assets; $(@($wizardState.AssetsAndHooks.Hooks.Keys).Count) hook stages" } else { 'Unchanged' })
            'Classic Power Pages sites' = $(if ($wizardState.ClassicPowerPagesSitesChanged) { "$(@($wizardState.ClassicPowerPagesSites).Count) sites" } else { 'Unchanged' })
            'Runtime dependencies'    = "$(Get-SetupRuntimeDependencySummary -Configuration $wizardState.RuntimeDependencies -Defaults $wizardState.RuntimeDependencyDefaults)$(if ($wizardState.RuntimeDependenciesChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Infrastructure modules'  = "$(@($wizardState.Modules.Modules).Count) module(s)$(if ($wizardState.ModulesChanged) { ' (changed)' } else { '' })"
            'Build and export tuning' = "$(Get-SetupBuildExportTuningSummary -Settings $wizardState.BuildExportTuning)$(if ($wizardState.BuildExportTuningChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Deployment order'        = "$(Get-SetupDeploymentOrderSummary -WizardState $wizardState -AssetsAndHooks $wizardState.AssetsAndHooks)$(if ($wizardState.DeploymentOrderChanged) { ' (changed)' } else { '' })"
            'Files to add'            = [string]@($fileChanges | Where-Object { $_.Status -eq 'Added' }).Count
            'Files to modify'         = [string]@($fileChanges | Where-Object { $_.Status -eq 'Modified' }).Count
            'Files to delete'         = [string]@($fileChanges | Where-Object { $_.Status -eq 'Deleted' }).Count
            'Deferred resource changes' = [string]$resourceChanges.Count
        })

        Show-BranchEnvironmentMappingTable -BranchMappings $branchMappingsForReview
        Write-Host ''
        foreach ($branchState in @($wizardState.BranchStates)) {
            Show-KeyValueSummaryTable -Heading "Branch '$($branchState.BranchName)'" -Values ([ordered]@{
                'DEV environment'          = $(if ($branchState.DevEnvironmentConfiguration) { $branchState.DevEnvironmentConfiguration.ShortName } else { '<none>' })
                'Deployment environments'  = [string]@($branchState.DeploymentEnvironments).Count
                'BUILD validation'         = $(if ($branchState.BuildValidationEnabled) { [string]$branchState.BuildValidationEnvironmentName } else { 'Disabled' })
                'BUILD validation baseline' = $(if ([string]::IsNullOrWhiteSpace([string]$branchState.BuildValidationBaselineRelease)) { '<none>' } else { [string]$branchState.BuildValidationBaselineRelease })
            })
        }

        if ($allConfiguredEnvironments.Count -gt 0) {
            Show-EnvironmentConfigurationTable -EnvironmentConfigurations $allConfiguredEnvironments -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
        }
        Show-SetupSolutionCheckerSettings `
            -GlobalSettings $wizardState.SolutionCheckerSettings `
            -SolutionEntries @(if ($wizardState.SolutionResult) { @($wizardState.SolutionResult.Solutions) } else { @() })
        Show-SetupRuntimeDependencyTable `
            -Configuration $wizardState.RuntimeDependencies `
            -Defaults $wizardState.RuntimeDependencyDefaults
        Show-SetupBuildExportTuningTable -Settings $wizardState.BuildExportTuning
        Show-SetupCmrConfigurationTable -Configuration $wizardState.Cmr -Defaults $wizardState.RuntimeDependencyDefaults
    }
    Show-SetupChangeReview `
        -FileChanges @($artifactPreview.FileChanges) `
        -ResourceChanges $resourceChanges `
        -ResourceChangeNote $resourceChangeNote `
        -PublicationTarget $wizardState.PreviewPublicationTarget `
        -SummaryAction $summaryAction `
        -PreviewOnly:$PreviewOnly `
        -SkipReview:$SkipChangeReview
    return $true
}

function Invoke-GitHubBranchAwareSetupPublication {
    <#
    .SYNOPSIS
        Applies the reviewed GitHub branch-aware setup configuration and runs post-apply.
    .DESCRIPTION
        Synchronizes cloud configuration, builds the configuration write settings and
        calls Invoke-GitHubBranchAwareSetupApply for the shared workflow repository and
        branch states. When PostApplyAction is supplied it runs after publication with
        the apply result; publication is not transactional.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][System.Collections.IDictionary]$SharedWorkflowRepositoryState,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter(Mandatory)][scriptblock]$SyncCloudConfigurationSetting,
        [Parameter()][scriptblock]$PostApplyAction
    )

    & $SyncCloudConfigurationSetting
    $applyResult = Invoke-GitHubBranchAwareSetupApply `
        -CloneRoot $CloneRoot `
        -CopyRoot $CopyRoot `
        -DefaultBranch $DefaultBranch `
        -ExistingSetupState $ExistingSetupState `
        -SharedWorkflowRepository ([string]$SharedWorkflowRepositoryState.Repository) `
        -SharedWorkflowReference ([string]$SharedWorkflowRepositoryState.Reference) `
        -PromotionMode ([string]$ProviderOptions['GitHubDeploymentPromotionMode']) `
        -WizardState $WizardState `
        -ProviderOptions $ProviderOptions `
        -ConfigurationSettings (Get-SetupConfigurationWriteSetting `
            -Settings $WizardState.ConfigurationSettings `
            -D365Apps @($WizardState.D365Apps) `
            -PersistD365Apps:$WizardState.D365AppsChanged `
            -SecurityAssignments $(if ($WizardState.SecurityAssignmentsChanged) { $WizardState.SecurityAssignments } else { $null }) `
            -PersistSecurityAssignments:$WizardState.SecurityAssignmentsChanged `
            -Playwright $(if ($WizardState.PlaywrightChanged) { ConvertTo-SetupPlaywrightConfigurationData -Configuration $WizardState.Playwright } else { $null }))
    if ($PostApplyAction) {
        & $PostApplyAction $applyResult
    }
    return $applyResult
}

function Invoke-GitHubBranchAwareSetupCommit {
    <#
    .SYNOPSIS
        Publishes committed ApplyConfig settings as a pull request in unattended mode.
    .DESCRIPTION
        Requires ApplyConfig and Configured Commit mode. Creates a timestamped pull
        request publish plan, then runs the shared publication helper and optional
        post-apply action. Returns the publication result.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][switch]$ApplyConfig,
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][System.Collections.IDictionary]$SharedWorkflowRepositoryState,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter(Mandatory)][scriptblock]$SyncCloudConfigurationSetting,
        [Parameter()][scriptblock]$PostApplyAction
    )

    if (-not $ApplyConfig) {
        throw 'Commit requires ApplyConfig.'
    }

    # Unattended publication opens a pull request from a timestamped branch so
    # the default token can be used. The apply-config run artifact carries any
    # workflow files that GitHub refuses to accept from that token.
    $applyConfigTitle = 'Apply alm-config.psd1 settings for all configured branches'
    $WizardState.PublishPlan = [pscustomobject]@{
        Mode                   = 'PullRequest'
        TargetBranch           = $DefaultBranch
        BranchName             = Get-DefaultSetupBranchName -BaseBranch $DefaultBranch -Context 'apply-config'
        CommitMessage          = $applyConfigTitle
        PullRequestTitle       = $applyConfigTitle
        PullRequestDescription = 'This pull request regenerates the GitHub workflow files from the committed alm-config.psd1 settings for all configured branches.'
    }

    return Invoke-GitHubBranchAwareSetupPublication `
        -CloneRoot $CloneRoot `
        -CopyRoot $CopyRoot `
        -DefaultBranch $DefaultBranch `
        -ExistingSetupState $ExistingSetupState `
        -SharedWorkflowRepositoryState $SharedWorkflowRepositoryState `
        -ProviderOptions $ProviderOptions `
        -WizardState $WizardState `
        -SyncCloudConfigurationSetting $SyncCloudConfigurationSetting `
        -PostApplyAction $PostApplyAction
}

function Invoke-GitHubBranchAwareSetup {
    <#
    .SYNOPSIS
        Runs guided branch configuration with mandatory preview and repository publication.
    .PARAMETER PostApplyAction
        Runs provider-specific settings after repository publication. Failures return
        to the guided menu so the user can retry with the current selections.
    .PARAMETER PreApplyAction
        Runs after the user chooses Apply and before repository publication. Use it to
        reconcile the selected shared workflow repository, which setup must not change
        while the preview is still being reviewed.
    .PARAMETER PrerequisiteSteps
        Initial guided steps displayed before branch configuration, including shared workflow
        repository selection and version reconciliation. Authentication and application-repository
        selection are completed before the menu and are not listed as rows.
    .PARAMETER SharedWorkflowRepositoryState
        Mutable shared workflow repository and ref used by preview and apply. When
        supplied, the repository and reference arguments may remain empty until the
        selection step completes. Without this state, both arguments must be nonempty.
    .DESCRIPTION
        ExistingSetupState seeds editable branch records; callbacks share wizardState
        so revisiting steps retains choices. Configuration and workflow previews use
        temporary copies. Preview is available after all setup steps are complete and
        must succeed before Apply. Apply requires explicit confirmation of the reviewed
        repository, tenant, affected environments, files and provider operations. Apply
        publishes configured branches, then
        runs the optional provider-setup callback before returning per-branch BUILD
        settings. In interactive setup, incomplete GitHub deployment environments keep
        the branch step incomplete until their required details are configured.
        ApplyConfig limits the menu to publication planning and preview, using committed
        config. Publication and provider configuration are not transactional.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UpstreamGitSource', Justification = 'Used by the nested template-fetch callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoFullName', Justification = 'Captured by the nested branch publication and Apply actions.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RequiredReviewerIds', Justification = 'Captured by the nested review action.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'SkipChangeReview', Justification = 'Captured by the nested change-review action.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$RepoOwner,
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$RepoFullName,
        [Parameter(Mandatory)][object]$RepoIdentity,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][string]$TenantId,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][AllowEmptyString()][string]$SharedWorkflowRepository,
        [Parameter(Mandatory)][AllowEmptyString()][string]$SharedWorkflowReference,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter(Mandatory)][string]$ALM4DataverseRef,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter()][array]$PrerequisiteSteps = @(),
        [Parameter()][scriptblock]$PostApplyAction,
        [Parameter()][scriptblock]$PreApplyAction,
        [Parameter()][switch]$ApplyConfig,
        [Parameter()][switch]$IsNewRepository,
        [Parameter()][switch]$PreviewOnly,
        [Parameter()][switch]$SkipChangeReview,
        [Parameter()][switch]$Commit,
        [Parameter()][int[]]$RequiredReviewerIds = @(),
        [Parameter()][System.Collections.IDictionary]$SharedWorkflowRepositoryState
    )

    Assert-SetupGitHubDeploymentStrategy -ProviderOptions $ProviderOptions

    # Bind commands now: closures created below cannot resolve sibling setup functions at invocation time.
    $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack
    $setSetupCloudConfigurationSettingCommand = Get-SetupCommandBinding -Name Set-SetupCloudConfigurationSetting

    if ($null -eq $SharedWorkflowRepositoryState) {
        if (
            [string]::IsNullOrWhiteSpace($SharedWorkflowRepository) -or
            [string]::IsNullOrWhiteSpace($SharedWorkflowReference)
        ) {
            throw 'SharedWorkflowRepositoryState is required when the shared workflow repository or reference is empty.'
        }

        $SharedWorkflowRepositoryState = [ordered]@{
            Repository = $SharedWorkflowRepository
            Reference = $SharedWorkflowReference
        }
    }

    $setupVersionRef = [string]$SharedWorkflowRepositoryState.Reference
    if ([string]::IsNullOrWhiteSpace($setupVersionRef)) { $setupVersionRef = $SharedWorkflowReference }
    if ([string]::IsNullOrWhiteSpace($setupVersionRef)) { $setupVersionRef = $ALM4DataverseRef }
    $documentationRef = $setupVersionRef
    $setupCallerTemplateVersion = Get-AlmSetupTemplateVersionForRef -RepositoryRoot $CloneRoot -Ref $setupVersionRef
    $setupVersionProfile = Resolve-AlmVersionProfile -Ref $setupVersionRef -CallerTemplateVersion $setupCallerTemplateVersion
    $script:SetupVersionProfile = $setupVersionProfile
    $setupVersionConfiguration = Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')
    $d365AppsGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('d365-apps') -FeatureName 'Configure Dynamics 365 apps' -Configuration $setupVersionConfiguration
    $solutionCheckerGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('solution-check') -FeatureName 'Configure Solution Checker' -Configuration $setupVersionConfiguration
    $componentMappingGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('solution-mappings') -FeatureName 'Configure plug-ins, Code Apps and web resources' -Configuration $setupVersionConfiguration
    $configurationDataGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('configuration-data') -FeatureName 'Configure data' -Configuration $setupVersionConfiguration
    $assetsAndHooksGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('assets', 'hooks') -FeatureName 'Configure assets and hooks' -Configuration $setupVersionConfiguration
    $sharePointPnpGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('sharepoint-pnp') -FeatureName 'Configure SharePoint PnP templates' -Configuration $setupVersionConfiguration
    $fabricGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('fabric') -FeatureName 'Configure Power BI and Fabric workspaces' -Configuration $setupVersionConfiguration
    $playwrightGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('playwright') -FeatureName 'Configure UI tests' -Configuration $setupVersionConfiguration
    $classicPowerPagesGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('classic-pages') -FeatureName 'Configure classic Power Pages sites' -Configuration $setupVersionConfiguration
    $runnerGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('runner-configuration') -FeatureName 'Configure job runners' -Configuration $setupVersionConfiguration
    $runtimeDependenciesGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('runtime-dependencies') -FeatureName 'Runtime dependencies' -Configuration $setupVersionConfiguration
    $buildExportTuningGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('build-tuning') -FeatureName 'Build and export tuning' -Configuration $setupVersionConfiguration
    $modulesGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('infrastructure-modules') -FeatureName 'Bicep and Terraform modules' -Configuration $setupVersionConfiguration
    $environmentValueSourceGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('environment-value-sources') -FeatureName 'Configure environment value sources' -Configuration $setupVersionConfiguration
    $deploymentAssuranceGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('deployment-assurance') -FeatureName 'Configure deployment assurance' -Configuration $setupVersionConfiguration
    $warningSuppressionsGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('configuration-warnings') -FeatureName 'Warning suppressions' -Configuration $setupVersionConfiguration
    $staticAnalysisGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('static-analysis') -FeatureName 'Static analysis' -Configuration $setupVersionConfiguration
    $deploymentOrderGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('deployment-order') -FeatureName 'Configure deployment order' -Configuration $setupVersionConfiguration
    $dataverseRequirementGate = Get-AlmSetupVersionStepGate -VersionProfile $setupVersionProfile -Capability @('dataverse-requirement') -FeatureName 'Configure Dataverse requirement' -Configuration $setupVersionConfiguration

    $repoOwnerId = [long](Get-OptionalObjectPropertyValue -InputObject $RepoIdentity -PropertyName 'OwnerId')
    $repoId = [long](Get-OptionalObjectPropertyValue -InputObject $RepoIdentity -PropertyName 'RepositoryId')
    $copyRoot = $null
    $upstreamClone = $null

    if (-not $ApplyConfig -and [string]::IsNullOrWhiteSpace($TenantId)) {
        throw 'TenantId is required when configuring GitHub provider resources.'
    }

    $initialBranchMappings = @(Get-GitHubInitialBranchMapping -ExistingSetupState $ExistingSetupState -DefaultBranch $DefaultBranch -NewRepository:$IsNewRepository)
    # Offline apply-config runs skip provider reads, so the requirement stays unknown there.
    $pullRequestsRequired = if ($ApplyConfig) { $null } else { Test-GitHubBranchRequiresPullRequest -Owner $RepoOwner -Repo $RepoName -Branch $DefaultBranch }
    $branchStates = @()
    foreach ($mapping in $initialBranchMappings) {
        $branchName = [string]$mapping.BranchName
        # The mapping carries DEV state from the saved configuration, or from the
        # Dev-<branch> discovery used when no branch configuration exists. Probing here
        # would re-show a DEV environment that the saved configuration no longer has.
        $existingDevEnvironment = Get-OptionalObjectPropertyValue -InputObject $mapping -PropertyName 'ExistingDevEnvironment'

        $branchState = New-GitHubBranchSetupState `
            -BranchName $branchName `
            -ExistingDevEnvironment $existingDevEnvironment `
            -DeploymentEnvironments @($mapping.Environments) `
            -ExistingBuildValidationEnvironment (Get-OptionalObjectPropertyValue -InputObject $mapping -PropertyName 'ExistingBuildValidationEnvironment') `
            -BuildValidationEnvironmentName ([string](Get-OptionalObjectPropertyValue -InputObject $mapping -PropertyName 'BuildValidationEnvironmentName')) `
            -BuildValidationBaselineRelease ([string](Get-OptionalObjectPropertyValue -InputObject $mapping -PropertyName 'BuildValidationBaselineRelease'))
        if ($ApplyConfig) {
            $branchState.DevEnvironmentConfiguration = $existingDevEnvironment
        }
        $branchStates += $branchState
    }

    if ($script:SetupRepositoryRoot) {
        $copyRoot = Join-Path $script:SetupRepositoryRoot 'copy-to-your-repo'
    }

    if (-not $copyRoot -or -not (Test-Path -LiteralPath $copyRoot)) {
        $upstreamClone = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-Templates-" + [guid]::NewGuid().ToString('n'))
        New-DirectoryIfMissing -Path $upstreamClone

        Invoke-WithErrorHandling -OperationName 'Fetching workflow templates' -StatusMessage 'Fetching workflow templates from the selected ALM4Dataverse source...' -CaptureOutputInPanel -ScriptBlock {
            & git clone --depth 1 --branch $ALM4DataverseRef $UpstreamGitSource $upstreamClone 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw 'Failed to clone ALM4Dataverse templates.'
            }
        } | Out-Null

        $copyRoot = Join-Path $upstreamClone 'copy-to-your-repo'
    }

    try {
        $setupContext = Get-GitHubBranchAwareSetupContext `
            -CloneRoot $CloneRoot `
            -DefaultBranch $DefaultBranch `
            -ExistingSetupState $ExistingSetupState `
            -RepoIdentity $RepoIdentity `
            -ProviderOptions $ProviderOptions `
            -BranchStates @($branchStates) `
            -ApplyConfig:$ApplyConfig
        $existingCloudName = $setupContext.ExistingCloudName
        $wizardState = $setupContext.WizardState
        $getSharedDefaultsCommand = Get-SetupCommandBinding -Name 'Get-GitHubSharedRuntimeDependencyDefaults'
        $sharedDefaultsParameters = @{
            RepositoryState = $SharedWorkflowRepositoryState
            TemplateRoot    = Split-Path -Parent $copyRoot
        }
        Set-SetupRuntimeDependencyDefaultsReader -WizardState $wizardState -Reader {
            & $getSharedDefaultsCommand @sharedDefaultsParameters
        }.GetNewClosure()
        $d365AppConfigurationEditorScript = $setupContext.D365AppConfigurationEditorScript
        # The settings writer leaves unrelated root keys and comments untouched, so a
        # cloud change is written only when the guided selection differs from the
        # committed value. Capture it at preview/apply because the cloud step runs
        # after this function starts.
        $syncCloudConfigurationSetting = {
            [void](& $setSetupCloudConfigurationSettingCommand `
                    -Settings $wizardState.ConfigurationSettings `
                    -CommittedCloudName $existingCloudName)
        }
        $advancedSubSteps = Get-GitHubBranchAwareSetupAdvancedStepSet `
            -WizardState $wizardState `
            -DocumentationRef $documentationRef `
            -RuntimeDependenciesGate $runtimeDependenciesGate `
            -BuildExportTuningGate $buildExportTuningGate `
            -ModulesGate $modulesGate
        $runtimeDependencySteps = @($advancedSubSteps.RuntimeDependencySteps)
        $buildExportTuningSteps = @($advancedSubSteps.BuildExportTuningSteps)
        $moduleStep = $advancedSubSteps.ModuleStep

        # Existing repositories do not need to visit this step when the saved mappings
        # already contain every value it would prompt for; new repositories start empty.
        # Evaluate the requirement when the menu refreshes so changing it first can make
        # the environment step incomplete again.
        $branchStepIsComplete = {
            -not $IsNewRepository -and
            (Test-BranchEnvironmentConfigurationComplete `
                -BranchStates @($wizardState.BranchStates) `
                -LegacyConfigurationConversion $wizardState.LegacyConfigurationConversion `
                -RequiresDataverse ([bool]$wizardState.DataverseRequirement.RequiresDataverse))
        }

        $getDataverseSolutionsSelectionCommand = Get-SetupCommandBinding -Name 'Get-DataverseSolutionsSelection'
        $getOptionalObjectPropertyValueCommand = Get-SetupCommandBinding -Name 'Get-OptionalObjectPropertyValue'
        $updateDataverseRuntimeValueRequirementStateCommand = Get-SetupCommandBinding -Name 'Update-SetupDataverseRuntimeValueRequirementState'
        $discoverConfiguredSolutionRuntimeRequirements = {
            param($branchState, $environmentConfiguration)
            $null = $branchState
            $environmentUrl = [string](& $getOptionalObjectPropertyValueCommand -InputObject $environmentConfiguration -PropertyName 'Url')
            & $getDataverseSolutionsSelectionCommand `
                -ExistingEnvironmentUrl $environmentUrl `
                -ExistingEnvironmentConfiguration $environmentConfiguration `
                -UseConfiguredEnvironment `
                -DiscoveryOnly
        }.GetNewClosure()

        $branchSetupSteps = @(
            [pscustomobject]@{
                Name = 'Configure Dataverse requirement'
                Help = Get-SetupStepHelpText -Name 'Configure Dataverse requirement'
                HelpDocRelativePath = 'docs/setup/dataverse-requirement.md'
                IsComplete = $true
                UnavailableReason = $dataverseRequirementGate.Reason
                UnavailableWarning = $dataverseRequirementGate.Warning
                InputSignature = { Get-SetupDataverseRequirementSummary -Configuration $wizardState.DataverseRequirement }
                Summary = { Get-SetupDataverseRequirementSummary -Configuration $wizardState.DataverseRequirement }
                Warning = {
                    $baseConfiguration = Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')
                    $diagnosticConfiguration = Get-SetupDataverseRequirementDiagnosticConfiguration `
                        -BaseConfiguration $baseConfiguration `
                        -WizardState $wizardState
                    Get-SetupDataverseRequirementWarning `
                        -Configuration $diagnosticConfiguration `
                        -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                        -Defaults $wizardState.RuntimeDependencyDefaults
                }
                Action = {
                    $result = Invoke-SetupDataverseRequirementEditor `
                        -Configuration $wizardState.DataverseRequirement `
                        -HelpDocRelativePath 'docs/setup/dataverse-requirement.md' `
                        -HelpRef $documentationRef
                    if ($null -eq $result) { return }
                    $wizardState.DataverseRequirement = $result.Configuration
                    if ($result.Changed) {
                        $wizardState.DataverseRequirementChanged = $true
                        Set-SetupDataverseRequirementConfigurationSetting `
                            -Settings $wizardState.ConfigurationSettings `
                            -Configuration $wizardState.DataverseRequirement
                    }
                }
            },
            [pscustomobject]@{
                Name = 'Choose branches and environments'
                Help = Get-SetupStepHelpText -Name 'Choose branches and environments'
                HelpDocRelativePath = 'docs/setup/automated-setup.md#2-configure-branches-and-environments'
                IsComplete = $branchStepIsComplete
                SubItems = {
                    $null = & $updateDataverseRuntimeValueRequirementStateCommand `
                        -SolutionData $wizardState.SolutionResult `
                        -BranchStates @($wizardState.BranchStates) `
                        -DiscoverSolutionsScriptBlock $discoverConfiguredSolutionRuntimeRequirements `
                        -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                    $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionResult -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $CloneRoot)
                    foreach ($environmentConfiguration in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates))) {
                        Initialize-GitHubDataverseRuntimeValueState `
                            -EnvironmentConfiguration $environmentConfiguration `
                            -Requirements $runtimeValueRequirements `
                            -Owner $RepoOwner `
                            -Repo $RepoName `
                            -UseGitHubEnvironments ([bool]$ProviderOptions['GitHubUseEnvironments']) `
                            -UseRepositoryVariablePrefix ([bool]$ProviderOptions['GitHubUseRepositoryVariablePrefix'])
                    }
                    Get-SetupBranchMenuItem `
                        -BranchStates @($wizardState.BranchStates) `
                        -DataverseRuntimeValueRequirements $runtimeValueRequirements
                }
                Warning = {
                    # Also registers the environment list the per-environment wizard compares against.
                    $branchWizardState = $wizardState
                    $getBranchStateEnvironmentConfigurationCommand = Get-SetupCommandBinding -Name Get-SetupBranchStateEnvironmentConfiguration
                    Set-SetupEnvironmentPeerProvider -Provider { & $getBranchStateEnvironmentConfigurationCommand -BranchStates @($branchWizardState.BranchStates) }.GetNewClosure()
                    $runtimeValueRequirementsWarning = & $updateDataverseRuntimeValueRequirementStateCommand `
                        -SolutionData $wizardState.SolutionResult `
                        -BranchStates @($wizardState.BranchStates) `
                        -DiscoverSolutionsScriptBlock $discoverConfiguredSolutionRuntimeRequirements `
                        -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                    $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionResult -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $CloneRoot)
                    foreach ($environmentConfiguration in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates))) {
                        Initialize-GitHubDataverseRuntimeValueState `
                            -EnvironmentConfiguration $environmentConfiguration `
                            -Requirements $runtimeValueRequirements `
                            -Owner $RepoOwner `
                            -Repo $RepoName `
                            -UseGitHubEnvironments ([bool]$ProviderOptions['GitHubUseEnvironments']) `
                            -UseRepositoryVariablePrefix ([bool]$ProviderOptions['GitHubUseRepositoryVariablePrefix'])
                    }
                    $warningSuppressions = @($wizardState.ConfigurationSettings['warningSuppressions'])
                    @(
                        Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations (Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates)) -Suppressions $warningSuppressions
                        Get-BranchStrategyWarning -BranchStates @($wizardState.BranchStates) -DefaultBranch $DefaultBranch -PullRequestsRequired $pullRequestsRequired -Suppressions $warningSuppressions
                        Get-SetupDataverseRuntimeValueWarning `
                            -BranchStates @($wizardState.BranchStates) `
                            -Requirements $runtimeValueRequirements `
                            -Suppressions $warningSuppressions
                        $runtimeValueRequirementsWarning
                    ) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }
                }
                Action = {
                    param($menuTarget)
                    Invoke-GitHubBranchEnvironmentSelection `
                        -CloneRoot $CloneRoot `
                        -DefaultBranch $DefaultBranch `
                        -DocumentationRef $documentationRef `
                        -ExistingSetupState $ExistingSetupState `
                        -IsNewRepository:$IsNewRepository `
                        -MenuTarget $menuTarget `
                        -ProviderOptions $ProviderOptions `
                        -PullRequestsRequired $pullRequestsRequired `
                        -RepoFullName $RepoFullName `
                        -RepoId $repoId `
                        -RepoName $RepoName `
                        -RepoOwner $RepoOwner `
                        -RepoOwnerId $repoOwnerId `
                        -TenantId $TenantId `
                        -WizardState $wizardState `
                        -RequestSetupWizardBackCommand $requestSetupWizardBackCommand
                }
            },
            [pscustomobject]@{
                Name = 'Configure solutions'
                Help = Get-SetupStepHelpText -Name 'Configure solutions'
                HelpDocRelativePath = 'docs/setup/solutions-and-solution-checker.md'
                IsOptional = $true
                InputSignature = {
                    @($wizardState.BranchStates | ForEach-Object {
                        "$($_.BranchName)|$([string](Get-OptionalObjectPropertyValue -InputObject $_.DevEnvironmentConfiguration -PropertyName 'Url'))"
                    }) -join ';'
                }
                Summary = {
                    Get-SetupSolutionMenuSummary `
                        -SolutionData $wizardState.SolutionResult `
                        -SourceBranch $wizardState.SolutionSourceBranch
                }
                SubItems = {
                    Get-SetupSolutionMenuItems -SolutionData $wizardState.SolutionResult
                }
                Warning = {
                    $warnings = @()
                    $solutionRecommendation = Get-SetupSolutionRecommendationWarning `
                        -RequiresDataverse ([bool]$wizardState.DataverseRequirement.RequiresDataverse) `
                        -Solutions @(if ($null -ne $wizardState.SolutionResult) { $wizardState.SolutionResult.Solutions } else { @() }) `
                        -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                    if (-not [string]::IsNullOrWhiteSpace($solutionRecommendation)) {
                        $warnings += $solutionRecommendation
                    }
                    if ([bool]$wizardState.DataverseRequirement.RequiresDataverse -and $null -ne $wizardState.SolutionResult -and @($wizardState.SolutionResult.Solutions).Count -gt 0) {
                        $environmentNames = @(
                            @(
                                foreach ($branchState in @($wizardState.BranchStates | Where-Object { $null -ne $_ })) {
                                    if ($null -ne $branchState.DevEnvironmentConfiguration) {
                                        [string]$branchState.DevEnvironmentConfiguration.ShortName
                                    }
                                    foreach ($environment in @($branchState.DeploymentEnvironments)) {
                                        [string]$environment.ShortName
                                    }
                                }
                            ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
                        )
                        $managedIdentityWarning = Get-SetupManagedIdentityWarningSummary `
                            -Solutions @($wizardState.SolutionResult.Solutions) `
                            -RepositoryRoot $CloneRoot `
                            -EnvironmentNames $environmentNames `
                            -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                        if (-not [string]::IsNullOrWhiteSpace($managedIdentityWarning)) {
                            $warnings += $managedIdentityWarning
                        }
                    }
                    return ($warnings -join ' ')
                }
                Action = {
                    param($menuTarget)
                    Invoke-GitHubBranchAwareSetupSolutionsStep `
                        -CloneRoot $CloneRoot `
                        -DocumentationRef $documentationRef `
                        -MenuTarget $menuTarget `
                        -TenantId $TenantId `
                        -WizardState $wizardState
                }
            },
            [pscustomobject]@{
                Name = 'Configure Dynamics 365 apps'
                Help = Get-SetupStepHelpText -Name 'Configure Dynamics 365 apps'
                HelpDocRelativePath = 'docs/setup/d365-apps.md'
                IsOptional = $true
                UnavailableReason = $d365AppsGate.Reason
                UnavailableWarning = $d365AppsGate.Warning
                InputSignature = {
                    $branchInputs = @(
                        foreach ($branchState in $wizardState.BranchStates) {
                            "$($branchState.BranchName)|$(Get-SetupD365AppEnvironmentUrl -BranchState $branchState)"
                        }
                    )
                    "$($branchInputs -join ';')|$(Get-SetupD365AppConfigurationSummary -Applications @($wizardState.D365Apps) -SourceBranch $wizardState.D365AppSourceBranch)"
                }
                Summary = {
                    Get-SetupD365AppConfigurationSummary `
                        -Applications @($wizardState.D365Apps) `
                        -SourceBranch $wizardState.D365AppSourceBranch
                }
                SubItems = {
                    Get-SetupD365AppMenuItem -Applications @($wizardState.D365Apps)
                }
                Action = {
                    param($menuTarget)
                    $menuTargetKind = ''
                    $initialAppName = ''
                    if ($null -ne $menuTarget) {
                        $menuTargetKind = [string]$menuTarget.Kind
                        if ($menuTargetKind -eq 'D365App') {
                            $initialAppName = [string]$menuTarget.UniqueName
                        }
                    }
                    $initialAppAction = if ($menuTargetKind -eq 'AddD365App') { 'Add' } else { '' }

                    $result = & $d365AppConfigurationEditorScript `
                        -InitialApps @($wizardState.D365Apps) `
                        -BranchStates @($wizardState.BranchStates) `
                        -SourceBranch $wizardState.D365AppSourceBranch `
                        -InitialAction $initialAppAction `
                        -InitialAppName $initialAppName `
                        -TenantId $TenantId `
                        -HelpDocRelativePath 'docs/setup/d365-apps.md' `
                        -HelpRef $documentationRef
                    $wizardState.D365Apps = @($result.Applications)
                    $wizardState.D365AppSourceBranch = [string]$result.SourceBranch
                    if ($result.Changed) {
                        $wizardState.D365AppsChanged = $true
                    }
                }.GetNewClosure()
            },
            [pscustomobject]@{
                Name = 'Configure Solution Checker'
                Help = Get-SetupStepHelpText -Name 'Configure Solution Checker'
                HelpDocRelativePath = 'docs/setup/solutions-and-solution-checker.md#solution-checker'
                IsOptional = $true
                UnavailableReason = $solutionCheckerGate.Reason
                UnavailableWarning = $solutionCheckerGate.Warning
                InputSignature = { Get-SolutionCheckerSettingsSummary -Settings $wizardState.SolutionCheckerSettings }
                Summary = { Get-SolutionCheckerSettingsSummary -Settings $wizardState.SolutionCheckerSettings }
                Action = {
                    $wizardState.SolutionCheckerSettings = Invoke-SetupSolutionCheckerSettingsEditor `
                        -InitialSettings $wizardState.SolutionCheckerSettings `
                        -Scope Global `
                        -HelpDocRelativePath 'docs/setup/solutions-and-solution-checker.md#solution-checker' `
                        -HelpRef $documentationRef
                    $wizardState.SolutionCheckerSettingsConfigured = $true
                }
            },
            [pscustomobject]@{
                Name = 'Configure environment settings'
                Help = Get-SetupStepHelpText -Name 'Configure environment settings'
                HelpDocRelativePath = 'docs/setup/configuration-settings.md'
                IsOptional = $true
                InputSignature = { Get-SetupConfigurationSettingsSummary -Settings $wizardState.ConfigurationSettings }
                Summary = { Get-SetupConfigurationSettingsSummary -Settings $wizardState.ConfigurationSettings }
                SubItems = { Get-SetupConfigurationSettingMenuItems -Settings $wizardState.ConfigurationSettings }
                Action = {
                    param($menuTarget)
                    $devEnvironmentUrl = [string]($wizardState.BranchStates | ForEach-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject (Get-BranchSetupDevEnvironment -BranchState $_) -PropertyName 'Url')
                    } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
                    $wizardState.ConfigurationSettings = Invoke-SetupConfigurationSettingsEditor `
                        -InitialSettings $wizardState.ConfigurationSettings `
                        -DevEnvironmentUrl $devEnvironmentUrl `
                        -TenantId $TenantId `
                        -HelpDocRelativePath 'docs/setup/configuration-settings.md' `
                        -HelpRef $documentationRef `
                        -InitialEditTarget $menuTarget
                    $wizardState.ConfigurationSettings['sharepointpnp'] = ConvertTo-SetupSharePointPnpData -Configuration $wizardState.SharePointPnp
                }
            },
            [pscustomobject]@{
                Name = 'Configure Copilot Managed Runtime apps'
                Help = Get-SetupStepHelpText -Name 'Configure Copilot Managed Runtime apps'
                HelpDocRelativePath = 'docs/usage/copilot-managed-runtime-apps.md'
                IsOptional = $true
                InputSignature = { Get-SetupCmrSummary -Configuration $wizardState.Cmr -Defaults $wizardState.RuntimeDependencyDefaults }
                Summary = { Get-SetupCmrSummary -Configuration $wizardState.Cmr -Defaults $wizardState.RuntimeDependencyDefaults }
                Warning = {
                    $warnings = [System.Collections.Generic.List[string]]::new()
                    $issues = @(Test-SetupCmrConfiguration -Configuration $wizardState.Cmr | Where-Object Severity -eq Error)
                    if ($issues.Count -gt 0) {
                        $warnings.Add("Fix $($issues.Count) CMR configuration issue(s) before applying: $($issues[0].Message)")
                    }
                    $warningSuppressions = @($wizardState.ConfigurationSettings['warningSuppressions'])
                    $metadataWarning = Get-SetupCmrConfigurationWarning -Configuration $wizardState.Cmr -RepositoryRoot $CloneRoot -Suppressions $warningSuppressions
                    if (-not [string]::IsNullOrWhiteSpace($metadataWarning)) { $warnings.Add($metadataWarning) }
                    if (-not $ApplyConfig) {
                        try {
                            $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionResult -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $CloneRoot)
                            foreach ($environmentConfiguration in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates))) {
                                Initialize-GitHubDataverseRuntimeValueState `
                                    -EnvironmentConfiguration $environmentConfiguration `
                                    -Requirements $runtimeValueRequirements `
                                    -Owner $RepoOwner `
                                    -Repo $RepoName `
                                    -UseGitHubEnvironments ([bool]$ProviderOptions['GitHubUseEnvironments']) `
                                    -UseRepositoryVariablePrefix ([bool]$ProviderOptions['GitHubUseRepositoryVariablePrefix'])
                            }
                            $prerequisiteWarning = Get-SetupDataverseRuntimeValueWarning -BranchStates @($wizardState.BranchStates) -Requirements $runtimeValueRequirements -Suppressions $warningSuppressions
                            if (-not [string]::IsNullOrWhiteSpace($prerequisiteWarning)) { $warnings.Add($prerequisiteWarning) }
                        }
                        catch {
                            $warnings.Add("Could not check CMR environment prerequisites: $($_.Exception.Message)")
                        }
                    }
                    return ($warnings -join ' ')
                }
                Action = {
                    param($menuTarget)
                    $result = Invoke-SetupCmrEditor -Configuration $wizardState.Cmr -InitialEditTarget $menuTarget -Defaults $wizardState.RuntimeDependencyDefaults -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef $documentationRef
                    if ($null -eq $result) { return }
                    $wizardState.Cmr = $result.Configuration
                    if ($result.Changed) {
                        $wizardState.CmrChanged = $true
                        Set-SetupCmrConfigurationSetting -Settings $wizardState.ConfigurationSettings -Configuration $wizardState.Cmr
                    }
                }
            },
            [pscustomobject]@{
                Name = 'Configure plug-ins, Code Apps and web resources'
                Help = Get-SetupStepHelpText -Name 'Configure plug-ins, Code Apps and web resources'
                HelpDocRelativePath = 'docs/setup/component-mappings.md'
                IsOptional = $true
                UnavailableReason = $componentMappingGate.Reason
                UnavailableWarning = $componentMappingGate.Warning
                InputSignature = {
                    Get-SetupComponentMappingInputSignature -SolutionData $wizardState.SolutionResult
                }
                Summary = {
                    $solutionEntries = if ($wizardState.SolutionResult) { @($wizardState.SolutionResult.Solutions) } else { @() }
                    Get-SetupComponentMappingSummary `
                        -SolutionData $wizardState.SolutionResult `
                        -Candidates @($wizardState.ComponentCandidates) `
                        -SolutionEntries $solutionEntries `
                        -RepositoryRoot $CloneRoot
                }
                Warning = {
                    $solutionEntries = if ($wizardState.SolutionResult) { @($wizardState.SolutionResult.Solutions) } else { @() }
                    Get-SetupComponentMappingWarning `
                        -SolutionData $wizardState.SolutionResult `
                        -Candidates @($wizardState.ComponentCandidates) `
                        -SolutionEntries $solutionEntries `
                        -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                        -RepositoryRoot $CloneRoot
                }
                SubItems = {
                    $solutionEntries = if ($wizardState.SolutionResult) { @($wizardState.SolutionResult.Solutions) } else { @() }
                    Get-SetupComponentMappingMenuItems -SolutionEntries $solutionEntries
                }
                Action = {
                    param($menuTarget)
                    if ($null -eq $wizardState.SolutionResult) {
                        Write-Host 'Configure solutions first so setup can identify components to map.' -ForegroundColor Yellow
                        return
                    }
                    $configuredMappingItems = @(Get-SetupComponentMappingItem -SolutionEntries @($wizardState.SolutionResult.Solutions))
                    if (@($wizardState.ComponentCandidates).Count -eq 0 -and $configuredMappingItems.Count -eq 0) {
                        Write-Host 'No suitable solution components were discovered. Refresh after adding or exporting the files, or review the selected solutions first.' -ForegroundColor Yellow
                        return
                    }
                    $refreshDiscovery = {
                        $solutionRecords = @((Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionResult -PropertyName 'SolutionRecords'))
                        if ($solutionRecords.Count -eq 0) {
                            return [pscustomobject]@{ Candidates = @() }
                        }
                        $solutionEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionResult -PropertyName 'EnvironmentUrl')
                        return [pscustomobject]@{
                            Candidates = @(Get-SetupSolutionComponentCandidateForRepository `
                                    -RepositoryRoot $CloneRoot `
                                    -EnvironmentUrl $solutionEnvironmentUrl `
                                    -TenantId $TenantId `
                                    -SolutionRecords $solutionRecords)
                        }
                    }.GetNewClosure()
                    $mappingResult = Invoke-SetupComponentMappingEditor `
                        -SolutionEntries @($wizardState.SolutionResult.Solutions) `
                        -Candidates @($wizardState.ComponentCandidates) `
                        -RepositoryRoot $CloneRoot `
                        -RepositoryBranch $DefaultBranch `
                        -RefreshDiscovery $refreshDiscovery `
                        -HelpDocRelativePath 'docs/setup/component-mappings.md' `
                        -HelpRef $documentationRef `
                        -InitialEditTarget $menuTarget
                    if ($null -eq $mappingResult) { return }
                    $wizardState.SolutionResult.Solutions = @($mappingResult.SolutionEntries)
                    $wizardState.ComponentCandidates = @($mappingResult.Candidates)
                    $wizardState.ComponentMappingsChanged = [bool]$wizardState.ComponentMappingsChanged -or [bool]$mappingResult.Changed
                }
            },
            [pscustomobject]@{
                Name = 'Configure data'
                Help = Get-SetupStepHelpText -Name 'Configure data'
                HelpDocRelativePath = 'docs/usage/versioning-configuration-data.md'
                IsOptional = $true
                UnavailableReason = $configurationDataGate.Reason
                UnavailableWarning = $configurationDataGate.Warning
                InputSignature = {
                    @(
                        @($wizardState.DataEntries | ForEach-Object { Get-SetupDataEntryLabel -Entry $_ }) -join ';'
                        Get-SetupDataJobSettingsSummary -Settings $wizardState.DataJobSettings
                    ) -join ';'
                }
                Summary = {
                    Get-SetupDataConfigSummary `
                        -Entries @($wizardState.DataEntries) `
                        -JobSettings $wizardState.DataJobSettings
                }
                SubItems = {
                    Get-SetupDataMenuItems `
                        -Entries @($wizardState.DataEntries) `
                        -JobSettings $wizardState.DataJobSettings
                }
                Action = {
                    param($menuTarget)
                    $dataEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionResult -PropertyName 'EnvironmentUrl')
                    if ([string]::IsNullOrWhiteSpace($dataEnvironmentUrl)) {
                        foreach ($branchState in @($wizardState.BranchStates)) {
                            $devEnvironment = Get-BranchSetupDevEnvironment -BranchState $branchState
                            if ($null -ne $devEnvironment) {
                                $dataEnvironmentUrl = [string]$devEnvironment.Url
                                if (-not [string]::IsNullOrWhiteSpace($dataEnvironmentUrl)) { break }
                            }
                        }
                    }
                    $availableTables = @()
                    if ([string]::IsNullOrWhiteSpace($dataEnvironmentUrl)) {
                        Write-Host 'No DEV environment is available for table discovery. Type table logical names instead.' -ForegroundColor Yellow
                    }
                    else {
                        try {
                            $availableTables = @(Get-SetupDataverseTableList -EnvironmentUrl $dataEnvironmentUrl -TenantId $TenantId)
                        }
                        catch {
                            Write-Host "Could not list tables from '$dataEnvironmentUrl': $($_.Exception.Message) Type table logical names instead." -ForegroundColor Yellow
                        }
                    }
                    $validateFetchXml = if ([string]::IsNullOrWhiteSpace($dataEnvironmentUrl)) {
                        $null
                    }
                    else {
                        {
                            param($FetchXml)
                            Test-SetupDataverseFetchXml -EnvironmentUrl $dataEnvironmentUrl -TenantId $TenantId -FetchXml $FetchXml
                        }
                    }
                    $dataResult = Invoke-SetupDataConfigurationEditor `
                        -Entries @($wizardState.DataEntries) `
                        -JobSettings $wizardState.DataJobSettings `
                        -AvailableTables $availableTables `
                        -ValidateFetchXml $validateFetchXml `
                        -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
                        -HelpRef $documentationRef `
                        -RepositoryRoot $CloneRoot `
                        -RepositoryBranch $DefaultBranch `
                        -InitialEditTarget $menuTarget
                    if ($null -eq $dataResult) {
                        & $requestSetupWizardBackCommand
                        return
                    }
                    $wizardState.DataEntries = @($dataResult.Entries)
                    $wizardState.DataEntriesChanged = [bool]$wizardState.DataEntriesChanged -or [bool]$dataResult.EntriesChanged
                    $wizardState.DataJobSettings = $dataResult.JobSettings
                    $wizardState.DataJobSettingsChanged = [bool]$wizardState.DataJobSettingsChanged -or [bool]$dataResult.JobSettingsChanged
                }
            },
            [pscustomobject]@{
                Name = 'Configure assets and hooks'
                Help = Get-SetupStepHelpText -Name 'Configure assets and hooks'
                HelpDocRelativePath = 'docs/usage/writing-hooks.md'
                IsOptional = $true
                UnavailableReason = $assetsAndHooksGate.Reason
                UnavailableWarning = $assetsAndHooksGate.Warning
                InputSignature = {
                    $configuration = $wizardState.AssetsAndHooks
                    @(
                        @($configuration.Assets) -join ','
                        @($configuration.Hooks.Keys | Sort-Object | ForEach-Object { "$_=$(@($configuration.Hooks[$_]) -join ',')" })
                    ) -join ';'
                }
                Summary = {
                    Get-SetupDeploymentAssetAndHookSummary -Configuration $wizardState.AssetsAndHooks
                }
                Warning = {
                    $dataPaths = @($wizardState.DataEntries | Where-Object { $null -ne $_ } | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
                    Get-SetupDeploymentAssetAndHookWarning `
                        -Configuration $wizardState.AssetsAndHooks `
                        -RepositoryRoot $CloneRoot `
                        -DataPath $dataPaths
                }
                SubItems = {
                    Get-SetupDeploymentAssetAndHookMenuItems -Configuration $wizardState.AssetsAndHooks
                }
                Action = {
                    param($menuTarget)
                    $repositoryRoot = $CloneRoot
                    $dataPaths = @($wizardState.DataEntries | Where-Object { $null -ne $_ } | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
                    $editResult = Invoke-SetupDeploymentAssetAndHookEditor `
                        -RepositoryRoot $repositoryRoot `
                        -Configuration $wizardState.AssetsAndHooks `
                        -DataPath $dataPaths `
                        -RepositoryBranch $DefaultBranch `
                        -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
                        -HelpRef $documentationRef `
                        -InitialEditTarget $menuTarget
                    if ($null -eq $editResult) {
                        & $requestSetupWizardBackCommand
                        return
                    }
                    $wizardState.AssetsAndHooks = $editResult.Configuration
                    $wizardState.AssetsAndHooksChanged = [bool]$wizardState.AssetsAndHooksChanged -or [bool]$editResult.Changed
                    $assetAndHookErrors = @($editResult.Issues | Where-Object { $_.Severity -eq 'Error' })
                    if ($assetAndHookErrors.Count -gt 0) {
                        Write-Host "Fix $($assetAndHookErrors.Count) asset or hook error(s) before applying changes." -ForegroundColor Yellow
                    }
                }
            },
            [pscustomobject]@{
                Name = 'Configure UI tests'
                Help = Get-SetupStepHelpText -Name 'Configure UI tests'
                HelpDocRelativePath = 'docs/usage/adding-ui-tests.md'
                IsOptional = $true
                UnavailableReason = $playwrightGate.Reason
                UnavailableWarning = $playwrightGate.Warning
                InputSignature = {
                    ConvertTo-SetupPowerShellDataLiteral -Value (ConvertTo-SetupPlaywrightConfigurationData -Configuration $wizardState.Playwright)
                }
                Summary = {
                    Get-SetupPlaywrightTestSummary -Configuration $wizardState.Playwright
                }
                Warning = {
                    $warnings = @(Get-SetupPlaywrightTestWarning -Configuration $wizardState.Playwright -RepositoryRoot $CloneRoot -BranchStates @($wizardState.BranchStates) -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']))
                    if ($warnings.Count -gt 0) { "Fix $($warnings.Count) UI test warning(s): $($warnings[0])" }
                }
                Action = {
                    $result = Invoke-SetupPlaywrightTestEditor `
                        -Configuration $wizardState.Playwright `
                        -RepositoryRoot $CloneRoot `
                        -BranchStates @($wizardState.BranchStates) `
                        -HelpRef $documentationRef
                    if ($null -eq $result) { return }
                    $wizardState.Playwright = $result.Configuration
                    $wizardState.PlaywrightChanged = [bool]$wizardState.PlaywrightChanged -or [bool]$result.Changed
                }
            },
            [pscustomobject]@{
                Name = 'Configure SharePoint PnP templates'
                Help = Get-SetupStepHelpText -Name 'Configure SharePoint PnP templates'
                HelpDocRelativePath = 'docs/usage/sharepoint-pnp-templates.md'
                IsOptional = $true
                UnavailableReason = $sharePointPnpGate.Reason
                UnavailableWarning = $sharePointPnpGate.Warning
                InputSignature = { Get-SetupSharePointPnpSummary -Configuration $wizardState.SharePointPnp }
                Summary = { Get-SetupSharePointPnpSummary -Configuration $wizardState.SharePointPnp }
                Warning = {
                    $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $wizardState.SharePointPnp -RepositoryRoot $CloneRoot | Where-Object Severity -eq Error)
                    if ($issues.Count -gt 0) { "Fix $($issues.Count) SharePoint PnP issue(s) before applying: $($issues[0].Message)" }
                }
                SubItems = { Get-SetupSharePointPnpMenuItems -Configuration $wizardState.SharePointPnp }
                Action = {
                    param($menuTarget)
                    $result = Invoke-SetupSharePointPnpEditor -Configuration $wizardState.SharePointPnp -InitialEditTarget $menuTarget -RepositoryRoot $CloneRoot -HelpDocRelativePath 'docs/usage/sharepoint-pnp-templates.md' -HelpRef $documentationRef
                    if ($null -eq $result) {
                        & $requestSetupWizardBackCommand
                        return
                    }
                    $wizardState.SharePointPnp = $result.Configuration
                    $wizardState.ConfigurationSettings['sharepointpnp'] = ConvertTo-SetupSharePointPnpData -Configuration $wizardState.SharePointPnp
                    $wizardState.SharePointPnpChanged = [bool]$wizardState.SharePointPnpChanged -or [bool]$result.Changed
                }
            },
            [pscustomobject]@{
                Name = 'Configure Power BI and Fabric workspaces'
                Help = Get-SetupStepHelpText -Name 'Configure Power BI and Fabric workspaces'
                HelpDocRelativePath = 'docs/usage/powerbi-fabric.md'
                IsOptional = $true
                UnavailableReason = $fabricGate.Reason
                UnavailableWarning = $fabricGate.Warning
                InputSignature = { Get-SetupFabricSummary -Configuration $wizardState.Fabric -Defaults $wizardState.RuntimeDependencyDefaults }
                Summary = { Get-SetupFabricSummary -Configuration $wizardState.Fabric -Defaults $wizardState.RuntimeDependencyDefaults }
                Warning = {
                    $issues = @(Test-SetupFabricConfiguration -Configuration $wizardState.Fabric -RepositoryRoot $CloneRoot | Where-Object Severity -eq Error)
                    if ($issues.Count -gt 0) { "Fix $($issues.Count) Power BI and Fabric issue(s) before applying: $($issues[0].Message)" }
                }
                SubItems = { Get-SetupFabricMenuItems -Configuration $wizardState.Fabric }
                Action = {
                    param($menuTarget)
                    $result = Invoke-SetupFabricEditor -Configuration $wizardState.Fabric -InitialEditTarget $menuTarget -Defaults $wizardState.RuntimeDependencyDefaults -RepositoryRoot $CloneRoot -HelpDocRelativePath 'docs/usage/powerbi-fabric.md' -HelpRef $documentationRef
                    if ($null -eq $result) {
                        & $requestSetupWizardBackCommand
                        return
                    }
                    $wizardState.Fabric = $result.Configuration
                    if ($result.Changed) {
                        $wizardState.FabricChanged = $true
                        Set-SetupFabricConfigurationSetting -Settings $wizardState.ConfigurationSettings -Configuration $wizardState.Fabric
                    }
                }
            },
            [pscustomobject]@{
                Name = 'Configure deployment assurance'
                Help = Get-SetupStepHelpText -Name 'Configure deployment assurance'
                HelpDocRelativePath = 'docs/usage/deployment-assurance.md'
                IsOptional = $true
                UnavailableReason = $deploymentAssuranceGate.Reason
                UnavailableWarning = $deploymentAssuranceGate.Warning
                InputSignature = { Get-SetupDeploymentAssuranceSummary -Configuration $wizardState.Assurance }
                Summary = { Get-SetupDeploymentAssuranceSummary -Configuration $wizardState.Assurance }
                Warning = {
                    $knownEnvironments = @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($wizardState.BranchStates))
                    $issues = @(Test-SetupDeploymentAssuranceConfiguration -Configuration $wizardState.Assurance -KnownEnvironments $knownEnvironments | Where-Object Severity -eq Error)
                    if ($issues.Count -gt 0) { "Fix $($issues.Count) deployment assurance issue(s) before applying: $($issues[0].Message)" }
                }
                Action = {
                    param($menuTarget)
                    $knownEnvironments = @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($wizardState.BranchStates))
                    $result = Invoke-SetupDeploymentAssuranceEditor -Configuration $wizardState.Assurance -KnownEnvironments $knownEnvironments -InitialEditTarget $menuTarget -HelpDocRelativePath 'docs/usage/deployment-assurance.md' -HelpRef $documentationRef
                    if ($null -eq $result) { return }
                    $wizardState.Assurance = $result.Configuration
                    if ($result.Changed) {
                        $wizardState.AssuranceChanged = $true
                        Set-SetupDeploymentAssuranceConfigurationSetting -Settings $wizardState.ConfigurationSettings -Configuration $wizardState.Assurance
                    }
                }
            },
            [pscustomobject]@{
                Name = 'Configure classic Power Pages sites'
                Help = Get-SetupStepHelpText -Name 'Configure classic Power Pages sites'
                HelpDocRelativePath = 'docs/setup/classic-power-pages.md'
                IsOptional = $true
                UnavailableReason = $classicPowerPagesGate.Reason
                UnavailableWarning = $classicPowerPagesGate.Warning
                InputSignature = {
                    ConvertTo-SetupPowerShellDataLiteral -Value @($wizardState.ClassicPowerPagesSites)
                }
                Summary = {
                    Get-SetupClassicPowerPagesSiteSummary -Site @($wizardState.ClassicPowerPagesSites)
                }
                Warning = {
                    Get-SetupClassicPowerPagesSiteWarning -RepositoryRoot $CloneRoot -Site @($wizardState.ClassicPowerPagesSites)
                }
                SubItems = {
                    Get-SetupClassicPowerPagesSiteMenuItems -Site @($wizardState.ClassicPowerPagesSites)
                }
                Action = {
                    param($menuTarget)
                    $editResult = Invoke-SetupClassicPowerPagesSiteEditor `
                        -RepositoryRoot $CloneRoot `
                        -Site @($wizardState.ClassicPowerPagesSites) `
                        -EnvironmentName @(Get-SetupClassicPowerPagesEnvironmentName -BranchState @($wizardState.BranchStates)) `
                        -EnvironmentUrl (Get-SetupClassicPowerPagesSiteDevEnvironmentUrl -SolutionData $wizardState.SolutionResult -BranchState @($wizardState.BranchStates)) `
                        -TenantId $TenantId `
                        -RepositoryBranch $DefaultBranch `
                        -HelpDocRelativePath 'docs/setup/classic-power-pages.md' `
                        -HelpRef $documentationRef `
                        -InitialEditTarget $menuTarget
                    if ($null -eq $editResult) {
                        & $requestSetupWizardBackCommand
                        return
                    }
                    $wizardState.ClassicPowerPagesSites = @($editResult.Site)
                    $wizardState.ClassicPowerPagesSitesChanged = [bool]$wizardState.ClassicPowerPagesSitesChanged -or [bool]$editResult.Changed
                    if (@($editResult.Issues).Count -gt 0) {
                        Write-Host "Fix $(@($editResult.Issues).Count) classic Power Pages site error(s) before applying changes." -ForegroundColor Yellow
                    }
                }
            },
            [pscustomobject]@{
                Name = 'Advanced'
                Help = Get-SetupStepHelpText -Name 'Advanced'
                HelpDocRelativePath = 'docs/setup/advanced-settings.md'
                IsOptional = $true
                InputSignature = {
                    $credentialParts = @(
                        foreach ($branchState in @($wizardState.BranchStates)) {
                            foreach ($environmentConfiguration in @($branchState.DevEnvironmentConfiguration) +
                                @($branchState.DeploymentEnvironments) +
                                @($branchState.BuildValidationEnvironmentConfiguration)) {
                                $credentials = Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'Credentials'
                                if ($null -eq $credentials) {
                                    continue
                                }
                                "$([string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'AuthType'))|" +
                                    "$([string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ApplicationId'))|" +
                                    "$([string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'TenantId'))"
                            }
                        }
                    )
                    "$([bool]$wizardState.UseImmutableWifSubject)|$($credentialParts -join ';')"
                }
                Summary = {
                    'GitHub OIDC subjects; security assignments; configuration ownership; environment value sources; runtime dependencies; deployment order and hooks; build, export and deployment tuning; Bicep/Terraform modules; static analysis; warning suppressions'
                }
                Warning = {
                    $suppressions = @($wizardState.ConfigurationSettings['warningSuppressions'])
                    $dataPaths = @($wizardState.DataEntries | Where-Object { $null -ne $_ } | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
                    $warnings = @(
                        Get-SetupRuntimeDependencyWarning `
                            -Configuration $wizardState.RuntimeDependencies `
                            -Defaults $wizardState.RuntimeDependencyDefaults `
                            -Suppressions $suppressions
                        Get-SetupBuildExportTuningWarning -Settings $wizardState.BuildExportTuning
                        Get-SetupWizardPackageDeployerWarning -WizardState $wizardState -Provider 'GitHub'
                        Get-SetupStaticAnalysisWarning -Configuration $wizardState.ConfigurationSettings['staticAnalysis']
                        Get-SetupSecurityAssignmentWarning -Configuration $wizardState.SecurityAssignments -Suppressions $suppressions
                        Get-SetupDeploymentOrderWarning `
                            -WizardState $wizardState `
                            -RepositoryRoot $CloneRoot `
                            -Assets @($wizardState.AssetsAndHooks.Assets) `
                            -DataPath $dataPaths `
                            -AssetsAndHooks $wizardState.AssetsAndHooks
                        Get-SetupConfigurationOwnershipWarning `
                            -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')) `
                            -Suppressions $suppressions `
                            -UseExplicitSuppressions
                    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                    $warnings -join ' '
                }
                Action = {
                    Invoke-GitHubBranchAwareSetupAdvancedStep `
                        -ApplyConfig:$ApplyConfig `
                        -CloneRoot $CloneRoot `
                        -DefaultBranch $DefaultBranch `
                        -DocumentationRef $documentationRef `
                        -EnvironmentValueSourceGate $environmentValueSourceGate `
                        -WarningSuppressionsGate $warningSuppressionsGate `
                        -StaticAnalysisGate $staticAnalysisGate `
                        -DeploymentOrderGate $deploymentOrderGate `
                        -ProviderOptions $ProviderOptions `
                        -RepoFullName $RepoFullName `
                        -RepoIdentity $RepoIdentity `
                        -RunnerGate $runnerGate `
                        -RuntimeDependencySteps @($runtimeDependencySteps) `
                        -BuildExportTuningSteps @($buildExportTuningSteps) `
                        -ModuleStep $moduleStep `
                        -TenantId $TenantId `
                        -WizardState $wizardState
                }
            },
            [pscustomobject]@{
                Name = 'Preview changes'
                Help = Get-SetupStepHelpText -Name 'Preview changes'
                HelpDocRelativePath = 'docs/setup/automated-setup.md#5-preview-and-apply'
                Action = {
                    Invoke-GitHubBranchAwareSetupPreview `
                        -ApplyConfig:$ApplyConfig `
                        -CloneRoot $CloneRoot `
                        -CopyRoot $copyRoot `
                        -DefaultBranch $DefaultBranch `
                        -ExistingSetupState $ExistingSetupState `
                        -IsNewRepository:$IsNewRepository `
                        -PreviewOnly:$PreviewOnly `
                        -ProviderOptions $ProviderOptions `
                        -RepoFullName $RepoFullName `
                        -RepoIdentity $RepoIdentity `
                        -RequiredReviewerIds @($RequiredReviewerIds) `
                        -SharedWorkflowRepositoryState $SharedWorkflowRepositoryState `
                        -SetupVersionProfile $setupVersionProfile `
                        -SkipChangeReview:$SkipChangeReview `
                        -SyncCloudConfigurationSetting $syncCloudConfigurationSetting `
                        -WizardState $wizardState
                }
            }
        )
        $previewStep = $branchSetupSteps | Where-Object { $_.Name -eq 'Preview changes' } | Select-Object -First 1
        if (-not $previewStep) {
            throw 'The setup change preview action is unavailable.'
        }
        $publicationPlanStep = [pscustomobject]@{
            Name = 'Choose publication method'
            HelpDocRelativePath = 'docs/setup/automated-setup.md#5-preview-and-apply'
            InputSignature = {
                @($wizardState.BranchStates | ForEach-Object { [string]$_.BranchName }) -join ';'
            }
            Summary = {
                Get-SetupSinglePublishPlanSummary -PublishPlan $wizardState.PublishPlan
            }
            Action = {
                $defaultCommitMessage = if ($ApplyConfig) {
                    'Apply alm-config.psd1 settings for all configured branches'
                }
                else {
                    'Add ALM4Dataverse GitHub Actions workflows for all configured branches'
                }
                $defaultPullRequestDescription = if ($ApplyConfig) {
                    'This pull request regenerates the GitHub workflow files from the committed alm-config.psd1 settings for all configured branches.'
                }
                else {
                    'This pull request adds or updates the ALM4Dataverse GitHub Actions workflows and repository configuration for all configured branches.'
                }
                $wizardState.PublishPlan = Get-SetupSingleBranchPublishPlan `
                    -ProviderName 'GitHub' `
                    -RepositoryName $RepoFullName `
                    -DefaultBranch $DefaultBranch `
                    -BranchStates @($wizardState.BranchStates) `
                    -DefaultCommitMessage $defaultCommitMessage `
                    -DefaultPullRequestDescription $defaultPullRequestDescription `
                    -ExistingPlan $wizardState.PublishPlan `
                    -DocRelativePath 'docs/setup/automated-setup.md#5-preview-and-apply' `
                    -Ref $documentationRef

                if ($wizardState.PublishPlan.Mode -eq 'PullRequest') {
                    $repoParts = $RepoFullName.Split('/', 2)
                    $wizardState.PullRequestCreationPolicyUpdatedDuringSetup = Initialize-GitHubPullRequestCreationPolicy `
                        -Owner $repoParts[0] `
                        -Repo $repoParts[1]
                }
            }
        }
        # The project dashboard is one of the prerequisite steps. Its settings actions
        # reuse the branch editor so edits and setup state stay on the same path as the
        # normal "Choose branches and environments" step.
        $branchSettingsStep = @($branchSetupSteps | Where-Object { $_.Name -eq 'Choose branches and environments' }) | Select-Object -First 1
        if ($null -ne $branchSettingsStep) {
            $script:SetupDashboardOpenSettings = {
                param($Target)
                & $branchSettingsStep.Action $Target | Out-Null
            }.GetNewClosure()
        }

        # The dashboard warning bar opens the guided setup steps that own the reported
        # configuration settings, while keeping the dashboard available when they close.
        # Suppressions stay in the in-memory wizard settings until Preview publishes the file.
        $dashboardWarningConfigurationCommand = Get-SetupCommandBinding -Name Get-AlmConfigForSetup
        $dashboardWarningIssueCommand = Get-SetupCommandBinding -Name Get-SetupConfigurationWarningIssue
        $dashboardWarningSuppressionCommand = Get-SetupCommandBinding -Name Add-SetupWarningSuppression
        $dashboardWarningMergeCommand = Get-SetupCommandBinding -Name Merge-SetupWarningConfiguration
        $dashboardWarningConfiguration = {
            $warningConfiguration = & $dashboardWarningConfigurationCommand -ConfigPath (Join-Path $CloneRoot 'alm-config.psd1')
            & $dashboardWarningMergeCommand -Configuration $warningConfiguration -ConfigurationSettings $wizardState.ConfigurationSettings
        }.GetNewClosure()
        $script:SetupDashboardGetWarningConfiguration = $dashboardWarningConfiguration
        $dashboardWarningRefresh = {
            $warningConfiguration = & $dashboardWarningConfiguration
            @(& $dashboardWarningIssueCommand -Configuration $warningConfiguration -RepositoryRoot $CloneRoot)
        }.GetNewClosure()
        $dashboardWarningSuppress = {
            param($Issue, $Scope, $Reason)
            & $dashboardWarningSuppressionCommand `
                -ConfigurationSettings $wizardState.ConfigurationSettings `
                -RuleId ([string]$Issue.RuleId) `
                -Scope $Scope `
                -Reason $Reason
        }.GetNewClosure()
        $dashboardWarningOpenStep = {
            param($StepName)
            $targetStep = @($branchSetupSteps | Where-Object { $_.Name -eq $StepName }) | Select-Object -First 1
            if ($null -eq $targetStep) {
                Write-Host "Setup step '$StepName' is not available in this setup flow." -ForegroundColor Yellow
                return
            }
            & $targetStep.Action | Out-Null
        }.GetNewClosure()
        $dashboardWarningReviewCommand = Get-SetupCommandBinding -Name Invoke-SetupConfigurationWarningReview
        $dashboardWarningReviewParameters = @{
            Refresh             = $dashboardWarningRefresh
            OpenStep            = $dashboardWarningOpenStep
            HelpDocRelativePath = 'docs/config/configuration-warnings.md'
            HelpRef             = $documentationRef
        }
        if (Test-SetupWarningSuppressionAvailable -Gate $warningSuppressionsGate) {
            $dashboardWarningReviewParameters['Suppress'] = $dashboardWarningSuppress
        }
        $script:SetupDashboardOpenWarnings = {
            & $dashboardWarningReviewCommand @dashboardWarningReviewParameters
        }.GetNewClosure()

        $setupSteps = @($PrerequisiteSteps) +
            @($branchSetupSteps | Where-Object { $_.Name -ne 'Preview changes' }) +
            @($publicationPlanStep)
        if ($ApplyConfig) {
            $setupSteps = @($PrerequisiteSteps) + @($publicationPlanStep)
        }

        if ($PreviewOnly) {
            if (-not (& $previewStep.Action)) {
                throw 'The preview did not complete successfully.'
            }
            Write-Host 'Preview-only complete; no changes were published.' -ForegroundColor Cyan
            return [pscustomobject]@{
                BranchStates            = @($wizardState.BranchStates)
                SolutionSourceBranch   = $wizardState.SolutionSourceBranch
                BuildValidationEnabled = [bool](@($wizardState.BranchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0)
                UseImmutableWifSubject  = [bool]$wizardState.UseImmutableWifSubject
                PublishResults          = @()
            }
        }

        if ($Commit) {
            return Invoke-GitHubBranchAwareSetupCommit `
                -ApplyConfig:$ApplyConfig `
                -CloneRoot $CloneRoot `
                -CopyRoot $copyRoot `
                -DefaultBranch $DefaultBranch `
                -ExistingSetupState $ExistingSetupState `
                -SharedWorkflowRepositoryState $SharedWorkflowRepositoryState `
                -ProviderOptions $ProviderOptions `
                -WizardState $wizardState `
                -SyncCloudConfigurationSetting $syncCloudConfigurationSetting `
                -PostApplyAction $PostApplyAction
        }

        $setupResult = Invoke-SetupWizard `
            -Title 'GitHub Actions ALM4Dataverse setup' `
            -Steps $setupSteps `
            -PreviewAction $previewStep.Action `
            -PreviewActionName $previewStep.Name `
            -RequirePreview `
            -ConfirmApplyAction {
                $confirmation = Confirm-SetupApplyPlan `
                    -ProviderName 'GitHub Actions' `
                    -TargetName $RepoFullName `
                    -TenantId $TenantId `
                    -EnvironmentConfigurations @($wizardState.PreviewEnvironments) `
                    -FileChanges @($wizardState.PreviewFileChanges) `
                    -ResourceChanges @($wizardState.PreviewResourceChanges) `
                    -PublicationTarget $wizardState.PreviewPublicationTarget
                return [bool]$confirmation.Confirmed
            } `
            -HelpDocRelativePath (Get-SetupMainHelpDocPath -Platform 'github') `
            -HelpRef $documentationRef `
            -PreApplyAction $PreApplyAction `
            -ApplyAction {
            return Invoke-GitHubBranchAwareSetupPublication `
                -CloneRoot $CloneRoot `
                -CopyRoot $copyRoot `
                -DefaultBranch $DefaultBranch `
                -ExistingSetupState $ExistingSetupState `
                -SharedWorkflowRepositoryState $SharedWorkflowRepositoryState `
                -ProviderOptions $ProviderOptions `
                -WizardState $wizardState `
                -SyncCloudConfigurationSetting $syncCloudConfigurationSetting `
                -PostApplyAction $PostApplyAction
        } -IsNewRepository:$IsNewRepository
        return $setupResult
    }
    finally {
        Remove-Variable -Name 'SetupDashboardOpenSettings' -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name 'SetupDashboardOpenWarnings' -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name 'SetupDashboardGetWarningConfiguration' -Scope Script -ErrorAction SilentlyContinue
        if ($upstreamClone -and (Test-Path -LiteralPath $upstreamClone)) {
            try { Remove-Item -LiteralPath $upstreamClone -Recurse -Force -ErrorAction Stop } catch { Write-Verbose 'Could not remove the upstream repository clone; continuing cleanup.' }
        }
    }
}
