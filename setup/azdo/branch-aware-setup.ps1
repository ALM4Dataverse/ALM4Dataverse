function Get-AzDoBranchAwareSetupContext {
    <#
    .SYNOPSIS
        Loads committed setup configuration and creates the mutable branch-aware wizard state.
    .DESCRIPTION
        Resolves the committed and cache-selected cloud, initializes the setup cloud cache,
        seeds editable configuration sections from the repository config and creates the
        Azure DevOps wizard state shared by step closures. Returns the cloud name and
        D365 app editor scriptblock callers keep using when they build wizard steps.
        Does not write files, inspect provider state or provision resources.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter()][AllowEmptyCollection()][object[]]$BranchStates = @()
    )

    $existingConfiguration = Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')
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
    $initialSolutionData = if ($existingConfiguration.Contains('solutions')) {
        [pscustomobject]@{
            Solutions = @($existingConfiguration['solutions'])
        }
    }
    else {
        $null
    }

    $d365AppConfigurationEditorScript = (Get-Command -Name Invoke-SetupD365AppConfigurationEditor -CommandType Function).ScriptBlock
    $wizardState = [pscustomobject]@{
        RepositoryRoot       = $MainRepoWorkingRoot
        RepositoryBranch     = [string]$DefaultBranch
        BranchStates         = @($branchStates)
        SolutionData         = $initialSolutionData
        LegacyConfigurationConversion = (Get-OptionalObjectPropertyValue -InputObject $existingSetupState -PropertyName 'LegacyConfigurationConversion')
        SolutionSourceBranch = $null
        BuildValidationEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $existingSetupState -PropertyName 'BuildValidationEnabled')
        BuildValidationBaselineRelease = ''
        BuildValidationEnvironmentConfiguration = (Get-OptionalObjectPropertyValue -InputObject $existingSetupState -PropertyName 'ExistingBuildValidationEnvironment')
        DataEntries = @(Get-SetupDataEntriesFromConfig -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        DataEntriesChanged = $false
        SecurityAssignments = Get-SetupSecurityAssignmentConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        SecurityAssignmentsChanged = $false
        D365Apps = @(Get-SetupD365AppConfiguration -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')))
        D365AppsChanged = $false
        D365AppSourceBranch = $null
        DataJobSettings = Get-SetupDataJobSettingsFromConfig -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')
        DataJobSettingsChanged = $false
        AssetsAndHooks = Get-SetupDeploymentAssetAndHookConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        AssetsAndHooksChanged = $false
        Playwright = Get-SetupPlaywrightTestConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        PlaywrightChanged = $false
        SharePointPnp = Get-SetupSharePointPnpConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        SharePointPnpChanged = $false
        ClassicPowerPagesSites = @(Get-SetupClassicPowerPagesSiteConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')))
        ClassicPowerPagesSitesChanged = $false
        BuildExportTuning = Get-SetupBuildExportTuningSettings -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        BuildExportTuningChanged = $false
        RunnerConfiguration = if ($ProviderOptions -and $ProviderOptions.Contains('runner')) { $ProviderOptions['runner'] } else { [ordered]@{} }
        ConfigurationSettings = Get-SetupConfigurationSettingMaps -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        DataverseRequirement = Get-SetupDataverseRequirementConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        DataverseRequirementChanged = $false
        Cmr = Get-SetupCmrConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        CmrChanged = $false
        DeploymentOrderChanged = $false
        Fabric = Get-SetupFabricConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        FabricChanged = $false
        Assurance = Get-SetupDeploymentAssuranceConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        AssuranceChanged = $false
        RuntimeDependencies = Get-SetupRuntimeDependencyConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        RuntimeDependenciesChanged = $false
        Modules = Get-SetupModuleConfiguration -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
        ModulesChanged = $false
        # Checker rows are explicit global overrides read from the same config as the
        # other editors. The configured flag keeps the BUILD-validation default in
        # charge of solutionCheck.enabled until the user deliberately reviews it.
        SolutionCheckerSettings = Get-SolutionCheckerExplicitSettings -SolutionCheck (Get-OptionalObjectPropertyValue -InputObject (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')) -PropertyName 'solutionCheck')
        SolutionCheckerSettingsConfigured = $false
        ComponentCandidates = @()
        ComponentMappingsChanged = $false
        PublishPlan = $null
        PreviewFileChanges = @()
        PreviewResourceChanges = @()
        PreviewEnvironments = @()
        PreviewPublicationTarget = $null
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

    return [pscustomobject]@{
        ExistingCloudName                = $existingCloudName
        WizardState                      = $wizardState
        D365AppConfigurationEditorScript = $d365AppConfigurationEditorScript
    }
}

function Get-AzDoBranchAwareSetupAdvancedStepSet {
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
        New-SetupBuildExportTuningWizardStep -Scope Version -Name 'Version base and branch overrides' -WizardState $WizardState -HelpRef $DocumentationRef -Provider 'azDO'
        New-SetupBuildExportTuningWizardStep -Scope Export -Name 'Export concurrency' -WizardState $WizardState -HelpRef $DocumentationRef -Provider 'azDO'
        New-SetupBuildExportTuningWizardStep -Scope Build -Name 'Build concurrency, workarounds and version collision guard' -WizardState $WizardState -HelpRef $DocumentationRef -Provider 'azDO'
        New-SetupBuildExportTuningWizardStep -Scope Import -Name 'Import timeout' -WizardState $WizardState -HelpRef $DocumentationRef -Provider 'azDO'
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
        RuntimeDependencySteps = @($runtimeDependencySteps)
        BuildExportTuningSteps = @($buildExportTuningSteps)
        ModuleStep             = $moduleStep
    }
}

function Invoke-AzDoBranchEnvironmentSelection {
    <#
    .SYNOPSIS
        Edits branch environment mappings and updates the shared Azure DevOps wizard state.
    .DESCRIPTION
        Builds editable branch mappings from WizardState, runs the branch environment
        selector with DEV, deployment, BUILD validation and runtime-value callbacks, then
        validates empty results and duplicate environment assignments before updating
        WizardState branch and BUILD summaries. Credential and service-account selections
        are cached for this edit session only. Invalid selections throw as before.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'allMappings', Justification = 'Required first positional argument in the nested branch-editor callback contracts.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'environmentNameToEdit', Justification = 'Focused editor target retained in the nested branch-editor callback contracts.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'OrganizationName', Justification = 'Captured by the nested branch-editor callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'SelectedProject', Justification = 'Captured by the nested branch-editor callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Captured by the nested branch-editor callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UseAlm4DataverseExtension', Justification = 'Captured by the nested branch-editor callbacks.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ALM4DataverseRef,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter()][switch]$IsNewRepository,
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter()][AllowNull()][object]$MenuTarget,
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter()][AllowNull()][object]$PullRequestsRequired,
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][AllowEmptyString()][string]$TenantId,
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter(Mandatory)][object]$WizardState
    )

    $credentialsCache = @()
    $serviceAccountsCache = @()

    $initialEditTarget = $MenuTarget

    $existingEnvironmentConfigurations = @($existingSetupState.BranchStates | ForEach-Object { @($_.DeploymentEnvironments) } | Where-Object { $null -ne $_ })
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
    $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionData -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $MainRepoWorkingRoot)

    Write-AlmLegacyConfigurationConversionNotice -Conversion $wizardState.LegacyConfigurationConversion
    $selectedBranchMappings = @(Select-BranchEnvironmentMapping `
        -EnvironmentConfigurations $existingEnvironmentConfigurations `
        -InitialBranchMappings $currentBranchMappings `
        -Title 'Manage deployment branches' `
        -DocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
        -Ref $ALM4DataverseRef `
        -InitialEditTarget $initialEditTarget `
        -DataverseRuntimeValueRequirements $runtimeValueRequirements `
        -IsNewRepository:$IsNewRepository `
        -PullRequestsRequired $pullRequestsRequired `
        -DefaultBranch $DefaultBranch `
        -EditDevEnvironmentScriptBlock {
            param($allMappings, $mappingToEdit, $environmentNameToEdit)

            Write-Section `
                -Message "DEV environment for branch '$($mappingToEdit.BranchName)'"
            $existingDevEnvironment = $mappingToEdit.ExistingDevEnvironment
            $currentDevConfiguration = $mappingToEdit.DevEnvironmentConfiguration
            $initialConfiguration = if ($currentDevConfiguration) { $currentDevConfiguration } else { $existingDevEnvironment }

            $requiresDataverse = [bool]$wizardState.DataverseRequirement.RequiresDataverse
            if ($initialConfiguration) {
                $existingDevEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $initialConfiguration -PropertyName 'Url')
                $existingDevEnvironmentId = [string](Get-OptionalObjectPropertyValue -InputObject $initialConfiguration -PropertyName 'PowerPlatformEnvironmentId')
                $existingDevEnvironmentFriendlyName = [string](Get-OptionalObjectPropertyValue -InputObject $initialConfiguration -PropertyName 'FriendlyName')
                if (-not [string]::IsNullOrWhiteSpace($existingDevEnvironmentUrl)) {
                    Write-Host "Existing DEV environment: $existingDevEnvironmentFriendlyName ($existingDevEnvironmentUrl)" -ForegroundColor DarkGray
                }
                elseif (-not [string]::IsNullOrWhiteSpace($existingDevEnvironmentId)) {
                    Write-Host "Existing DEV environment: $existingDevEnvironmentFriendlyName ($existingDevEnvironmentId)" -ForegroundColor DarkGray
                }
            }

            $updatedDevConfiguration = Invoke-WithErrorHandling -OperationName "Configuring DEV environment for branch '$($mappingToEdit.BranchName)'" -ScriptBlock {
                Invoke-AzDoEnvironmentConfigurationWizard `
                    -Title "Configure DEV environment for branch '$($mappingToEdit.BranchName)'" `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                    -RequiresDataverse $requiresDataverse `
                    -DataverseEnvironmentPrompt "Select the DEV environment for branch '$($mappingToEdit.BranchName)'" `
                    -PowerPlatformEnvironmentPrompt "Select the DEV Power Platform environment for branch '$($mappingToEdit.BranchName)'" `
                    -InitialConfiguration $initialConfiguration `
                    -InitialTargetName "Dev-$($mappingToEdit.BranchName)" `
                    -TargetNameStepName 'Target name' `
                    -TargetNameIsFixed `
                    -OptionalConfiguration:(-not $currentDevConfiguration) `
                    -ExistingCredentials $credentialsCache `
                    -ExistingServiceAccounts $serviceAccountsCache `
                    -TenantId $TenantId `
                    -ProjectName $SelectedProject.Name `
                    -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
                    -IsDevelopmentEnvironment $true `
                    -PromptGuidanceLines @(
                        $(if ($requiresDataverse) { 'Choose the branch-specific Dataverse environment used for development and solution discovery.' } else { 'Choose the branch-specific Power Platform environment used for development and CMR app export.' }),
                        $(if ($requiresDataverse) { 'Credentials and service-account ownership are configured in separate steps.' } else { 'The environment ID is stored as POWER_PLATFORM_ENVIRONMENT_ID. Credentials are configured in the next step.' })
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                    -PromptGuidanceRef $ALM4DataverseRef `
                    -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                    -HelpRef $ALM4DataverseRef
            }

            if ($updatedDevConfiguration -and $initialConfiguration) {
                $updatedDevConfiguration = Copy-SetupDataverseRuntimeValueState `
                    -Source $initialConfiguration `
                    -Destination $updatedDevConfiguration
            }
            if ($null -eq $updatedDevConfiguration) {
                return $mappingToEdit.DevEnvironmentConfiguration
            }
            if ($updatedDevConfiguration.Credentials -and -not ($credentialsCache | Where-Object { $_.ApplicationId -eq $updatedDevConfiguration.Credentials.ApplicationId -and $_.TenantId -eq $updatedDevConfiguration.Credentials.TenantId })) {
                $credentialsCache += $updatedDevConfiguration.Credentials
            }
            if (-not [string]::IsNullOrWhiteSpace($updatedDevConfiguration.ServiceAccountUPN) -and $serviceAccountsCache -notcontains $updatedDevConfiguration.ServiceAccountUPN) {
                $serviceAccountsCache += $updatedDevConfiguration.ServiceAccountUPN
            }

            return $updatedDevConfiguration
        } `
        -EditDeploymentEnvironmentsScriptBlock {
            param($allMappings, $mappingToEdit, $environmentNameToEdit, $deploymentMode)
            $initialEditEnvironmentName = $environmentNameToEdit
            $initialAddEnvironment = $deploymentMode -eq 'Add'

            Write-Section `
                -Message "Deployment environments for branch '$($mappingToEdit.BranchName)'"

            $requiresDataverse = [bool]$wizardState.DataverseRequirement.RequiresDataverse
            $excludedUrl = $null
            $excludedEnvironmentId = ''
            if ($mappingToEdit.DevEnvironmentConfiguration) {
                $excludedUrl = $mappingToEdit.DevEnvironmentConfiguration.Url
                $excludedEnvironmentId = [string](Get-OptionalObjectPropertyValue -InputObject $mappingToEdit.DevEnvironmentConfiguration -PropertyName 'PowerPlatformEnvironmentId')
            }
            elseif ($mappingToEdit.ExistingDevEnvironment) {
                $excludedUrl = [string](Get-OptionalObjectPropertyValue -InputObject $mappingToEdit.ExistingDevEnvironment -PropertyName 'Url')
                $excludedEnvironmentId = [string](Get-OptionalObjectPropertyValue -InputObject $mappingToEdit.ExistingDevEnvironment -PropertyName 'PowerPlatformEnvironmentId')
            }

            $updatedDeploymentEnvironments = @(Invoke-WithErrorHandling -OperationName "Selecting deployment environments for branch '$($mappingToEdit.BranchName)'" -ScriptBlock {
                Get-DataverseEnvironmentsSelection `
                    -ExcludedUrl $excludedUrl `
                    -ExcludedPowerPlatformEnvironmentId $excludedEnvironmentId `
                    -RequiresDataverse $requiresDataverse `
                    -Branch $mappingToEdit.BranchName `
                    -ProjectName $SelectedProject.Name `
                    -InitialEnvironments @($mappingToEdit.Environments) `
                    -InitialEditEnvironmentName $initialEditEnvironmentName `
                    -InitialAddEnvironment:$initialAddEnvironment `
                    -ExistingCredentials $credentialsCache `
                    -ExistingServiceAccounts $serviceAccountsCache `
                    -TenantId $TenantId `
                    -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
            })

            for ($updatedEnvironmentIndex = 0; $updatedEnvironmentIndex -lt $updatedDeploymentEnvironments.Count; $updatedEnvironmentIndex++) {
                $updatedEnvironment = $updatedDeploymentEnvironments[$updatedEnvironmentIndex]
                $previousEnvironment = @($mappingToEdit.Environments | Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') -ieq
                        [string](Get-OptionalObjectPropertyValue -InputObject $updatedEnvironment -PropertyName 'ShortName')
                    } | Select-Object -First 1)
                if ($previousEnvironment.Count -gt 0) {
                    $updatedDeploymentEnvironments[$updatedEnvironmentIndex] = Copy-SetupDataverseRuntimeValueState `
                        -Source $previousEnvironment[0] `
                        -Destination $updatedEnvironment
                }
            }

            foreach ($deploymentEnvironment in @($updatedDeploymentEnvironments)) {
                if ($deploymentEnvironment.Credentials -and -not ($credentialsCache | Where-Object { $_.ApplicationId -eq $deploymentEnvironment.Credentials.ApplicationId -and $_.TenantId -eq $deploymentEnvironment.Credentials.TenantId })) {
                    $credentialsCache += $deploymentEnvironment.Credentials
                }
                if (-not [string]::IsNullOrWhiteSpace($deploymentEnvironment.ServiceAccountUPN) -and $serviceAccountsCache -notcontains $deploymentEnvironment.ServiceAccountUPN) {
                    $serviceAccountsCache += $deploymentEnvironment.ServiceAccountUPN
                }
            }

            return @($updatedDeploymentEnvironments)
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
                    -PromptGuidanceRef $ALM4DataverseRef `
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

            $selectTargetName = {
                param($environmentState)
                $environmentName = & $readTextWithDefaultCommand `
                    -Prompt "Enter the Azure DevOps service connection name for BUILD validation on branch '$branchName'" `
                    -DefaultValue $environmentState.ShortName `
                    -PromptGuidanceLines @(
                        'This service connection supplies credentials for BUILD-time deployment validation.',
                        'Use a stable name; the suggested default is branch-specific.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/config/azdo-environment-service-connection.md' `
                    -PromptGuidanceRef $ALM4DataverseRef
                if ([string]::IsNullOrWhiteSpace($environmentName)) {
                    Write-Host 'A service connection name is required for BUILD validation.' -ForegroundColor Red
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
            $buildValidationConfiguration = Invoke-WithErrorHandling -OperationName "Configuring BUILD validation for branch '$branchName'" -ScriptBlock {
                Invoke-AzDoEnvironmentConfigurationWizard `
                    -Title "Configure BUILD validation for branch '$branchName'" `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                    -RequiresDataverse $requiresDataverse `
                    -DataverseEnvironmentPrompt "Select the Dataverse environment for BUILD validation on branch '$branchName'" `
                    -PowerPlatformEnvironmentPrompt "Select the Power Platform environment for BUILD validation on branch '$branchName'" `
                    -InitialConfiguration $existingBuildValidationEnvironment `
                    -InitialTargetName $(if ([string]::IsNullOrWhiteSpace($existingBuildValidationEnvironmentName)) { "Build-$branchName" } else { $existingBuildValidationEnvironmentName }) `
                    -TargetNameStepName 'Service connection name' `
                    -SelectTargetNameAction $selectTargetName `
                    -SelectBaselineAction $selectBaseline `
                    -InitialBaselineRelease ([string]$mappingToEdit.BuildValidationBaselineRelease) `
                    -BaselineConfigured:([bool]$mappingToEdit.BuildValidationEnabled) `
                    -ExistingCredentials $credentialsCache `
                    -ExistingServiceAccounts $serviceAccountsCache `
                    -TenantId $TenantId `
                    -ProjectName $SelectedProject.Name `
                    -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
                    -IsDevelopmentEnvironment $false `
                    -IsBuildValidationEnvironment $true `
                    -PromptGuidanceLines @(
                        $(if ($requiresDataverse) { 'Choose the Dataverse environment that BUILD should validate deployments against.' } else { 'Choose the Power Platform environment that BUILD should validate deployments against.' }),
                        'A separate deployment environment can be selected as the baseline source.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/building-releases.md' `
                    -PromptGuidanceRef $ALM4DataverseRef `
                    -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                    -HelpRef $ALM4DataverseRef
            }
            if ($buildValidationConfiguration -and $existingBuildValidationEnvironment) {
                $buildValidationConfiguration = Copy-SetupDataverseRuntimeValueState `
                    -Source $existingBuildValidationEnvironment `
                    -Destination $buildValidationConfiguration
            }
            if ($null -eq $buildValidationConfiguration) {
                if ([bool]$mappingToEdit.BuildValidationEnabled) {
                    return [pscustomobject]@{
                        BuildValidationEnabled = $true
                        BuildValidationEnvironmentName = [string]$mappingToEdit.BuildValidationEnvironmentName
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

            if ($buildValidationConfiguration.Credentials -and -not ($credentialsCache | Where-Object { $_.ApplicationId -eq $buildValidationConfiguration.Credentials.ApplicationId -and $_.TenantId -eq $buildValidationConfiguration.Credentials.TenantId })) {
                $credentialsCache += $buildValidationConfiguration.Credentials
            }
            if (-not [string]::IsNullOrWhiteSpace($buildValidationConfiguration.ServiceAccountUPN) -and $serviceAccountsCache -notcontains $buildValidationConfiguration.ServiceAccountUPN) {
                $serviceAccountsCache += $buildValidationConfiguration.ServiceAccountUPN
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

            $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionData -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $MainRepoWorkingRoot)
            Initialize-AzDoDataverseRuntimeValueState `
                -EnvironmentConfiguration $environmentConfiguration `
                -Requirements $runtimeValueRequirements `
                -ProjectName $SelectedProject.Name
            Invoke-SetupDataverseRuntimeValueEditor `
                -EnvironmentConfiguration $environmentConfiguration `
                -Requirements $runtimeValueRequirements `
                -HelpDocRelativePath 'docs/setup/dataverse-runtime-values.md' `
                -HelpRef $ALM4DataverseRef
        })

    if ($selectedBranchMappings.Count -eq 0) {
        throw 'At least one branch must be configured for Azure DevOps setup.'
    }

    $existingStateByBranch = @{}
    foreach ($branchState in @($wizardState.BranchStates)) {
        $existingStateByBranch[$branchState.BranchName.ToLowerInvariant()] = $branchState
    }

    $updatedBranchStates = @()
    foreach ($selectedBranchMapping in $selectedBranchMappings) {
        $branchName = [string]$selectedBranchMapping.BranchName
        $branchKey = $branchName.ToLowerInvariant()

        $existingBranchState = $null
        if ($existingStateByBranch.ContainsKey($branchKey)) {
            $existingBranchState = $existingStateByBranch[$branchKey]
            $existingBranchState.DevEnvironmentConfiguration = $selectedBranchMapping.DevEnvironmentConfiguration
            $existingBranchState.DeploymentEnvironments = @($selectedBranchMapping.Environments)
        }
        if (-not $existingBranchState) {
            $existingBranchState = $existingSetupState.BranchStates | Where-Object { $_.BranchName -ieq $branchName } | Select-Object -First 1
        }

        $updatedBranchStates += New-AzDoBranchSetupState `
            -BranchName $branchName `
            -ExistingDevEnvironment $(if ($existingBranchState) { $existingBranchState.ExistingDevEnvironment } else { $null }) `
            -DeploymentEnvironments @($(if ($existingBranchState) { $existingBranchState.DeploymentEnvironments } else { @() })) `
            -PublishPlan (Get-OptionalObjectPropertyValue -InputObject $selectedBranchMapping -PropertyName 'PublishPlan') `
            -ExistingBuildValidationEnvironment $selectedBranchMapping.ExistingBuildValidationEnvironment `
            -BuildValidationEnvironmentName ([string]$selectedBranchMapping.BuildValidationEnvironmentName) `
            -BuildValidationBaselineRelease ([string]$selectedBranchMapping.BuildValidationBaselineRelease)
        $updatedBranchStates[-1].BuildValidationEnabled = [bool]$selectedBranchMapping.BuildValidationEnabled
        $updatedBranchStates[-1].BuildValidationEnvironmentConfiguration = $selectedBranchMapping.BuildValidationEnvironmentConfiguration
    }

    $wizardState.BranchStates = @($updatedBranchStates | Sort-Object BranchName)

    $branchMappingsForValidation = @($selectedBranchMappings | ForEach-Object {
        [pscustomobject]@{
            BranchName   = [string]$_.BranchName
            Environments = @($_.Environments)
        }
    })
    if (Test-BranchEnvironmentMappingDuplicate -BranchMappings $branchMappingsForValidation) {
        throw 'Each deployment environment can only be assigned to one branch. Resolve duplicate environment assignments before continuing.'
    }

    $wizardState.BranchStates = @($selectedBranchMappings | ForEach-Object {
        $mappedBranch = $_
        $existingBranchState = $updatedBranchStates | Where-Object { $_.BranchName -ieq $mappedBranch.BranchName } | Select-Object -First 1
        if (-not $existingBranchState) {
            $existingBranchState = New-AzDoBranchSetupState -BranchName ([string]$mappedBranch.BranchName) -ExistingDevEnvironment $null -DeploymentEnvironments @() -PublishPlan $null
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
    $wizardState.BuildValidationEnvironmentConfiguration = if ($enabledBuildBranches.Count -eq 1) { $enabledBuildBranches[0].BuildValidationEnvironmentConfiguration } else { $null }
    $wizardState.BuildValidationBaselineRelease = if ($enabledBuildBranches.Count -eq 1) { [string]$enabledBuildBranches[0].BuildValidationBaselineRelease } else { '' }
}

function Invoke-AzDoBranchAwareSetupSolutionsStep {
    <#
    .SYNOPSIS
        Runs the Configure solutions step action for the Azure DevOps branch-aware wizard.
    .DESCRIPTION
        Handles solution sub-item actions, discovers an eligible DEV branch, reads the
        branch configuration when available, selects solutions and refreshes component
        mapping candidates. Updates WizardState solution properties; discovery failures
        remain non-fatal so existing solution configuration can be preserved.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ALM4DataverseRef,
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter()][AllowNull()][object]$MenuTarget,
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
                -SolutionData $wizardState.SolutionData `
                -SolutionName $initialSolutionName `
                -RepositoryRoot $MainRepoWorkingRoot `
                -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                -HelpRef $ALM4DataverseRef)) {
        return
    }
    $solutionCandidateBranches = @($wizardState.BranchStates | Where-Object { $_.DevEnvironmentConfiguration })
    if ($solutionCandidateBranches.Count -eq 0) {
        Write-Host 'No branch has a DEV environment configured, so solution selection will be skipped for now.' -ForegroundColor Yellow
        $wizardState.SolutionSourceBranch = $null
        return
    }

    $solutionSourceBranchState = $null
    $solutionDiscovery = $null
    foreach ($candidateBranchState in $solutionCandidateBranches) {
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

        $solutionSourceBranchState = $candidateBranchState
        $solutionDiscovery = $candidateDiscovery
        break
    }

    if (-not $solutionSourceBranchState) {
        Write-Host 'No user-created unmanaged solutions were found in any configured DEV environment. Existing solution configuration will be preserved.' -ForegroundColor Yellow
        $wizardState.SolutionSourceBranch = $null
        $wizardState.ComponentCandidates = @()
        return
    }

    $existingConfigTempPath = $null
    try {
        $existingConfigContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $MainRepoWorkingRoot -Branch $solutionSourceBranchState.BranchName -RelativePath 'alm-config.psd1'
        if (-not [string]::IsNullOrWhiteSpace($existingConfigContent)) {
            $existingConfigTempPath = Join-Path ([System.IO.Path]::GetTempPath()) ("alm-config-" + [guid]::NewGuid().ToString('n') + '.psd1')
            Set-Content -LiteralPath $existingConfigTempPath -Value $existingConfigContent -NoNewline
        }

        $wizardState.SolutionData = Invoke-WithErrorHandling -OperationName 'Selecting Dataverse solutions' -ScriptBlock {
            Get-DataverseSolutionsSelection `
                -ExistingConfigPath $existingConfigTempPath `
                -ExistingEnvironmentUrl $solutionSourceBranchState.DevEnvironmentConfiguration.Url `
                -ExistingEnvironmentConfiguration $solutionSourceBranchState.DevEnvironmentConfiguration `
                -UseConfiguredEnvironment `
                -AvailableSolutions $solutionDiscovery.AvailableSolutions `
                -DiscoveredConnection $solutionDiscovery.Connection `
                -InitialAction $initialSolutionAction `
                -InitialSolutionName $initialSolutionName `
                -RepositoryRoot $MainRepoWorkingRoot `
                -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
        }
        $wizardState.ComponentCandidates = @()
        $solutionRecords = @((Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'SolutionRecords'))
        $solutionEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'EnvironmentUrl')
        if ($solutionRecords.Count -gt 0) {
            $wizardState.ComponentCandidates = @(Get-SetupSolutionComponentCandidateForRepository `
                    -RepositoryRoot $MainRepoWorkingRoot `
                    -EnvironmentUrl $solutionEnvironmentUrl `
                    -SolutionRecords $solutionRecords)
        }
    }
    finally {
        if ($existingConfigTempPath -and (Test-Path -LiteralPath $existingConfigTempPath)) {
            Remove-Item -LiteralPath $existingConfigTempPath -Force -ErrorAction SilentlyContinue
        }
    }

    $wizardState.SolutionSourceBranch = $solutionSourceBranchState.BranchName
}

function Invoke-AzDoBranchAwareSetupAdvancedStep {
    <#
    .SYNOPSIS
        Runs the Advanced submenu action for the Azure DevOps branch-aware wizard.
    .DESCRIPTION
        Binds the nested advanced editors, creates the security-assignment, configuration
        ownership, runner and environment value source steps, then opens the nested wizard
        with the shared dependency, tuning and module steps. Updated runner configuration
        is copied back into ProviderOptions.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DefaultBranch', Justification = 'Captured by the nested environment value source action.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'MainRepoWorkingRoot', Justification = 'Captured by nested advanced editor actions.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Captured by nested advanced editor actions.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ALM4DataverseRef,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][object]$EnvironmentValueSourceGate,
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter(Mandatory)][object]$RunnerGate,
        [Parameter()][AllowEmptyCollection()][object[]]$RuntimeDependencySteps = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$BuildExportTuningSteps = @(),
        [Parameter(Mandatory)][object]$ModuleStep,
        [Parameter(Mandatory)][AllowEmptyString()][string]$TenantId,
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter()][object]$WarningSuppressionsGate = $null,
        [Parameter()][object]$StaticAnalysisGate = $null,
        [Parameter()][object]$DeploymentOrderGate = $null
    )

    $runnerConfigurationSummaryCommand = Get-SetupCommandBinding -Name Get-SetupRunnerConfigurationSummary
    $packageDeployerWarningCommand = Get-SetupCommandBinding -Name Get-SetupWizardPackageDeployerWarning
    $securityAssignmentEditorCommand = Get-SetupCommandBinding -Name Invoke-SetupSecurityAssignmentEditor
    $securityAssignmentWarningCommand = Get-SetupCommandBinding -Name Get-SetupSecurityAssignmentWarning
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
                -HelpRef $ALM4DataverseRef
            if ($null -eq $result) { return }
            $wizardState.SecurityAssignments = $result.Configuration
            $wizardState.SecurityAssignmentsChanged = [bool]$wizardState.SecurityAssignmentsChanged -or [bool]$result.Changed
        }.GetNewClosure()
    }
    $ownershipStep = [pscustomobject]@{
        Name = 'Configuration ownership'
        IsComplete = $true
        IsOptional = $true
        Summary = {
            Get-SetupConfigurationOwnershipSummary -Ownership @(
                Get-SetupConfigurationOwnership -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
            )
        }
        Action = {
            Show-SetupConfigurationOwnershipForPath -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')
        }
    }
    $runnerStep = [pscustomobject]@{
        Name = 'Configure job runners'
        IsComplete = $true
        IsOptional = $true
        UnavailableReason = $runnerGate.Reason
        UnavailableWarning = $runnerGate.Warning
        Summary = {
            & $runnerConfigurationSummaryCommand -Configuration $wizardState.RunnerConfiguration
        }.GetNewClosure()
        Warning = {
            & $packageDeployerWarningCommand -WizardState $wizardState -Provider 'azDO' -Code 'ALM-118'
        }.GetNewClosure()
        Action = {
            $wizardState.RunnerConfiguration = Invoke-SetupRunnerConfigurationEditor `
                -Provider azDO `
                -InitialConfiguration $wizardState.RunnerConfiguration `
                -HelpDocRelativePath 'docs/setup/advanced-settings.md#job-runners' `
                -HelpRef $ALM4DataverseRef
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
                    Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'RuntimeValueRequirements'
                ))
            $updatedSources = Invoke-SetupEnvironmentValueSourceEditor `
                -InitialSources $initialSources `
                -EnvironmentNames $environmentNames `
                -SecretVariableNames $secretVariableNames `
                -DefaultBranch $DefaultBranch `
                -TenantId $TenantId `
                -HelpDocRelativePath 'docs/usage/environment-value-sources.md' `
                -HelpRef $ALM4DataverseRef
            if ($updatedSources.Count -gt 0 -or $wizardState.ConfigurationSettings.Contains('environmentValueSources')) {
                Assert-SetupEnvironmentValueSources -Sources $updatedSources -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                $wizardState.ConfigurationSettings['environmentValueSources'] = $updatedSources
            }
        }
    }
    $staticAnalysisStep = Get-SetupStaticAnalysisWizardStep -WizardState $wizardState -HelpRef $ALM4DataverseRef
    if ($null -ne $StaticAnalysisGate) {
        $staticAnalysisStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $StaticAnalysisGate.Reason -Force
        $staticAnalysisStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $StaticAnalysisGate.Warning -Force
    }
    $warningSuppressionStep = Get-SetupWarningSuppressionWizardStep -WizardState $wizardState -HelpRef $ALM4DataverseRef
    if ($null -ne $WarningSuppressionsGate) {
        $warningSuppressionStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $WarningSuppressionsGate.Reason -Force
        $warningSuppressionStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $WarningSuppressionsGate.Warning -Force
    }
    $deploymentOrderStep = New-SetupDeploymentOrderWizardStep -WizardState $wizardState -HelpRef $ALM4DataverseRef
    if ($null -ne $DeploymentOrderGate) {
        $deploymentOrderStep | Add-Member -NotePropertyName 'UnavailableReason' -NotePropertyValue $DeploymentOrderGate.Reason -Force
        $deploymentOrderStep | Add-Member -NotePropertyName 'UnavailableWarning' -NotePropertyValue $DeploymentOrderGate.Warning -Force
    }
    $null = Invoke-SetupWizard `
        -Title 'Advanced Azure DevOps settings' `
        -Steps (@($runnerStep) + @($securityAssignmentStep) + @($ownershipStep) + @($staticAnalysisStep) + @($warningSuppressionStep) + @($environmentValueSourcesStep) + @($runtimeDependencySteps) + @($buildExportTuningSteps) + @($moduleStep) + @($deploymentOrderStep)) `
        -ApplyAction { return $true } `
        -ApplyActionName 'Back to setup' `
        -ReturnToCaller `
        -HelpDocRelativePath 'docs/setup/advanced-settings.md' `
        -HelpRef $ALM4DataverseRef
    if ($null -ne $ProviderOptions) {
        $ProviderOptions['runner'] = $wizardState.RunnerConfiguration
    }
}

function Test-AzDoBranchAwareSetupPreviewConfiguration {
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
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter(Mandatory)][object]$SetupVersionProfile
    )

    $setupVersionProfile = $SetupVersionProfile

    # Preview cannot report a thrown validation error the way Apply does,
    # so an invalid hand-edited dependency or tuning value returns to the
    # menu instead.
    $deploymentOrderDataPaths = @($wizardState.DataEntries | Where-Object { $null -ne $_ } | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
    $deploymentOrderErrors = @(Get-SetupDeploymentOrderIssue `
            -WizardState $wizardState `
            -RepositoryRoot $MainRepoWorkingRoot `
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
    $fabricErrors = @(Test-SetupFabricConfiguration -Configuration $wizardState.Fabric -RepositoryRoot $MainRepoWorkingRoot | Where-Object Severity -eq 'Error')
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
            -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')) `
            -VersionProfile $setupVersionProfile)
    if ($unsupportedSetupKeys.Count -gt 0) {
        Write-Host "The configuration contains settings unsupported by ALM4Dataverse $($setupVersionProfile.Label): $(@($unsupportedSetupKeys | ForEach-Object { $_.Key }) -join ', '). Upgrade the ALM4Dataverse version or remove those settings before previewing." -ForegroundColor Yellow
        return $false
    }

    return $true
}

function Invoke-AzDoBranchAwareSetupPreview {
    <#
    .SYNOPSIS
        Validates branch-aware Azure DevOps selections and produces the setup preview.
    .DESCRIPTION
        Rejects invalid Advanced, data, security, CMR, Fabric, deployment-assurance,
        unsupported configuration or invalid dependency values with a displayed reason
        and returns false. Otherwise syncs cloud configuration, builds file and resource
        change previews, stores preview data in WizardState, displays the change review
        and returns true. Preview-only runs do not provision provider resources.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'IsNewRepository', Justification = 'Captured by the nested resource-change action.')]
    [CmdletBinding()]
    param(
        [Parameter()][switch]$ApplyConfig,
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter()][switch]$IsNewRepository,
        [Parameter()][switch]$PreviewOnly,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ProviderOptions,
        [Parameter(Mandatory)][object]$SharedRepositoryState,
        [Parameter(Mandatory)][object]$SetupVersionProfile,
        [Parameter()][switch]$SkipChangeReview,
        [Parameter(Mandatory)][scriptblock]$SyncCloudConfigurationSetting,
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter(Mandatory)][object]$WizardState
    )

    $syncCloudConfigurationSetting = $SyncCloudConfigurationSetting

    if (-not (Test-AzDoBranchAwareSetupPreviewConfiguration `
                -WizardState $wizardState `
                -MainRepoWorkingRoot $MainRepoWorkingRoot `
                -SetupVersionProfile $SetupVersionProfile)) {
        return $false
    }

    Show-SetupConfigurationOwnershipForPath `
        -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1') `
        -Heading 'Configuration ownership'

    & $syncCloudConfigurationSetting
    $artifactPreview = Get-AzDoSetupArtifactsPreview `
        -RepoRoot $MainRepoWorkingRoot `
        -CopyRoot $SharedRepositoryState.CopyRoot `
        -MainRepo $MainRepo `
        -SharedRepositoryName $SharedRepositoryState.Name `
        -SharedRepositoryRef $SharedRepositoryState.Ref `
        -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
        -BranchStates @($wizardState.BranchStates) `
        -ProviderOptions $ProviderOptions `
        -ConfigurationSettings (Get-SetupConfigurationWriteSetting `
            -Settings $wizardState.ConfigurationSettings `
            -D365Apps @($wizardState.D365Apps) `
            -PersistD365Apps:$wizardState.D365AppsChanged `
            -SecurityAssignments $(if ($wizardState.SecurityAssignmentsChanged) { $wizardState.SecurityAssignments } else { $null }) `
            -PersistSecurityAssignments:$wizardState.SecurityAssignmentsChanged `
            -Playwright $(if ($wizardState.PlaywrightChanged) { ConvertTo-SetupPlaywrightConfigurationData -Configuration $wizardState.Playwright } else { $null })) `
        -SolutionData $wizardState.SolutionData `
        -Data $(if ($wizardState.DataEntriesChanged) { @($wizardState.DataEntries) } else { $null }) `
        -DataJobSettings $(if ($wizardState.DataJobSettingsChanged) { $wizardState.DataJobSettings } else { $null }) `
        -SolutionCheckerSettings $(if ($wizardState.SolutionCheckerSettingsConfigured) { $wizardState.SolutionCheckerSettings } else { $null }) `
        -AssetsAndHooks $(if ($wizardState.AssetsAndHooksChanged) { $wizardState.AssetsAndHooks } else { $null }) `
        -ClassicPowerPagesSites $(if ($wizardState.ClassicPowerPagesSitesChanged) { ,@($wizardState.ClassicPowerPagesSites) } else { $null }) `
        -CmrConfiguration $wizardState.Cmr `
        -DataverseRequirement $wizardState.DataverseRequirement `
        -FabricConfiguration $wizardState.Fabric `
        -RuntimeDependencies $(if ($wizardState.RuntimeDependenciesChanged) { $wizardState.RuntimeDependencies } else { $null }) `
        -RuntimeDependencyDefaults $wizardState.RuntimeDependencyDefaults `
        -BuildExportTuning $(if ($wizardState.BuildExportTuningChanged) { $wizardState.BuildExportTuning } else { $null }) `
        -Modules $(if ($wizardState.ModulesChanged) { $wizardState.Modules } else { $null }) `
        -Playwright $wizardState.Playwright `
        -ApplyConfig:$ApplyConfig

    $resourceChanges = @()
    $resourceChangeNote = if ($ApplyConfig) {
        'ApplyConfig only modifies repository files; it does not provision Azure DevOps, Entra ID, or Dataverse resources.'
    }
    else {
        $resourceChanges = @(Get-AzDoSetupResourceChange `
                -BranchStates @($wizardState.BranchStates) `
                -OrganizationName $OrganizationName `
                -SelectedProject $SelectedProject `
                -MainRepo $MainRepo `
                -SharedRepositoryName $SharedRepositoryState.Name `
                -SharedRepositoryState $SharedRepositoryState `
                -InstalledExtensionsDuringSetup @($ProviderOptions['InstalledExtensionsDuringSetup']) `
                -RuntimeValueRequirements @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionData -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $MainRepoWorkingRoot) `
                -RequiresDataverse ([bool]$wizardState.DataverseRequirement.RequiresDataverse) `
                -PlaywrightConfiguration $wizardState.Playwright `
                -PlaywrightAccounts @($wizardState.Playwright.accounts) `
                -IsNewRepository:([bool](Get-OptionalObjectPropertyValue -InputObject $MainRepo -PropertyName 'CreatedDuringSetup')))
        'The list shows only changes that remain to be made.'
    }

    $wizardState.PreviewFileChanges = @($artifactPreview.FileChanges)
    $wizardState.PreviewResourceChanges = @($resourceChanges)
    $wizardState.PreviewEnvironments = @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates))
    $wizardState.PreviewPublicationTarget = Get-SetupReviewPublicationTarget `
        -RepositoryName "$OrganizationName/$($SelectedProject.Name)/$($MainRepo.Name)" `
        -RepositoryUrl "https://dev.azure.com/$([Uri]::EscapeDataString($OrganizationName))/$([Uri]::EscapeDataString($SelectedProject.Name))/_git/$([Uri]::EscapeDataString($MainRepo.Name))" `
        -ProjectUrl "https://dev.azure.com/$([Uri]::EscapeDataString($OrganizationName))/$([Uri]::EscapeDataString($SelectedProject.Name))" `
        -PublishPlan $wizardState.PublishPlan

    $summaryAction = {
        Write-Section -Message 'Review Dataverse environment configuration'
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

        $buildValidationSummaries = @($wizardState.BranchStates | Where-Object { $_.BuildValidationEnabled } | ForEach-Object {
            "$($_.BranchName): $($_.BuildValidationEnvironmentName)"
        })
        $buildBaselineSummaries = @($wizardState.BranchStates | Where-Object { $_.BuildValidationEnabled -and -not [string]::IsNullOrWhiteSpace([string]$_.BuildValidationBaselineRelease) } | ForEach-Object {
            "$($_.BranchName): $($_.BuildValidationBaselineRelease)"
        })
        $fileChanges = @($artifactPreview.FileChanges)
        Show-KeyValueSummaryTable -Heading 'Setup summary' -Values ([ordered]@{
            'Setup type'                = $(if ($IsNewRepository) { 'Complete setup for a new repository' } else { 'Changes to existing repository setup' })
            'Azure DevOps project'      = $SelectedProject.Name
            'Main repository'           = $MainRepo.Name
            'Shared repository'         = $SharedRepositoryState.Name
            'Configured branches'       = [string]$wizardState.BranchStates.Count
            'BUILD validation'          = $(if ($buildValidationSummaries.Count -gt 0) { $buildValidationSummaries -join '; ' } else { 'Disabled' })
            'BUILD validation baseline' = $(if ($buildBaselineSummaries.Count -gt 0) { $buildBaselineSummaries -join '; ' } else { '<none>' })
            'Solution source branch'    = $(if ([string]::IsNullOrWhiteSpace($wizardState.SolutionSourceBranch)) { '<none>' } else { $wizardState.SolutionSourceBranch })
            'Solutions selected'        = [string]$(if ($wizardState.SolutionData) { @($wizardState.SolutionData.Solutions).Count } else { 0 })
            'Solution checker'          = (Get-SolutionCheckerSettingsSummary -Settings $wizardState.SolutionCheckerSettings)
            'Dataverse requirement'     = "$(Get-SetupDataverseRequirementSummary -Configuration $wizardState.DataverseRequirement)$(if ($wizardState.DataverseRequirementChanged) { ' (changed)' } else { ' (unchanged)' })"
            'CMR apps'                  = "$(Get-SetupCmrSummary -Configuration $wizardState.Cmr -Defaults $wizardState.RuntimeDependencyDefaults)$(if ($wizardState.CmrChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Power BI and Fabric workspaces' = "$(Get-SetupFabricSummary -Configuration $wizardState.Fabric -Defaults $wizardState.RuntimeDependencyDefaults)$(if ($wizardState.FabricChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Deployment assurance'      = "$(Get-SetupDeploymentAssuranceSummary -Configuration $wizardState.Assurance)$(if ($wizardState.AssuranceChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Data configuration'        = "$([string]@($wizardState.DataEntries).Count) entries; $(Get-SetupDataJobSettingsSummary -Settings $wizardState.DataJobSettings)$(if ($wizardState.DataJobSettingsChanged) { ' (changed)' } else { '' })"
            'Assets and hooks'          = $(if ($wizardState.AssetsAndHooksChanged) { "$(@($wizardState.AssetsAndHooks.Assets).Count) assets; $(@($wizardState.AssetsAndHooks.Hooks.Keys).Count) hook stages" } else { 'Unchanged' })
            'Classic Power Pages sites' = $(if ($wizardState.ClassicPowerPagesSitesChanged) { "$(@($wizardState.ClassicPowerPagesSites).Count) sites" } else { 'Unchanged' })
            'Runtime dependencies'      = "$(Get-SetupRuntimeDependencySummary -Configuration $wizardState.RuntimeDependencies -Defaults $wizardState.RuntimeDependencyDefaults)$(if ($wizardState.RuntimeDependenciesChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Infrastructure modules'    = "$(@($wizardState.Modules.Modules).Count) module(s)$(if ($wizardState.ModulesChanged) { ' (changed)' } else { '' })"
            'Build and export tuning'   = "$(Get-SetupBuildExportTuningSummary -Settings $wizardState.BuildExportTuning)$(if ($wizardState.BuildExportTuningChanged) { ' (changed)' } else { ' (unchanged)' })"
            'Deployment order'          = "$(Get-SetupDeploymentOrderSummary -WizardState $wizardState -AssetsAndHooks $wizardState.AssetsAndHooks)$(if ($wizardState.DeploymentOrderChanged) { ' (changed)' } else { '' })"
            'Extension mode'            = $(if ($UseAlm4DataverseExtension) { 'ALM4Dataverse extension enabled' } else { 'ALM4Dataverse extension disabled' })
            'Files to add'              = [string]@($fileChanges | Where-Object { $_.Status -eq 'Added' }).Count
            'Files to modify'           = [string]@($fileChanges | Where-Object { $_.Status -eq 'Modified' }).Count
            'Files to delete'           = [string]@($fileChanges | Where-Object { $_.Status -eq 'Deleted' }).Count
            'Deferred resource changes' = [string]$resourceChanges.Count
        })

        Show-BranchEnvironmentMappingTable -BranchMappings @($wizardState.BranchStates | ForEach-Object {
            [pscustomobject]@{
                BranchName                     = $_.BranchName
                DevEnvironmentConfiguration    = $_.DevEnvironmentConfiguration
                Environments                   = @($_.DeploymentEnvironments)
                BuildValidationEnabled         = $_.BuildValidationEnabled
                BuildValidationEnvironmentName = $_.BuildValidationEnvironmentName
                BuildValidationBaselineRelease = $_.BuildValidationBaselineRelease
            }
        })
        foreach ($branchState in @($wizardState.BranchStates)) {
            Show-KeyValueSummaryTable -Heading "Branch '$($branchState.BranchName)'" -Values ([ordered]@{
                'DEV environment'          = $(if ($branchState.DevEnvironmentConfiguration) { $branchState.DevEnvironmentConfiguration.ShortName } else { '<none>' })
                'BUILD validation'         = $(if ($branchState.BuildValidationEnabled) { [string]$branchState.BuildValidationEnvironmentName } else { 'Disabled' })
                'BUILD validation baseline' = $(if ([string]::IsNullOrWhiteSpace([string]$branchState.BuildValidationBaselineRelease)) { '<none>' } else { [string]$branchState.BuildValidationBaselineRelease })
                'Deployment environments'  = [string]@($branchState.DeploymentEnvironments).Count
            })
        }
        Show-EnvironmentConfigurationTable -EnvironmentConfigurations $allConfiguredEnvironments -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
        Show-SetupSolutionCheckerSettings `
            -GlobalSettings $wizardState.SolutionCheckerSettings `
            -SolutionEntries @(if ($wizardState.SolutionData) { @($wizardState.SolutionData.Solutions) } else { @() })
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

function Invoke-AzDoBranchAwareSetupPublication {
    <#
    .SYNOPSIS
        Applies the reviewed Azure DevOps branch-aware setup configuration and runs post-apply.
    .DESCRIPTION
        Synchronizes cloud configuration, builds the configuration write settings and
        calls Invoke-AzDoBranchAwareSetupApply for the main and shared repositories and
        branch states. When PostApplyAction is supplied it runs after publication with
        the apply result; publication is not transactional.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][object]$SharedRepositoryState,
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter()][switch]$ApplyConfig,
        [Parameter(Mandatory)][scriptblock]$SyncCloudConfigurationSetting,
        [Parameter()][scriptblock]$PostApplyAction
    )

    & $SyncCloudConfigurationSetting
    $applyResult = Invoke-AzDoBranchAwareSetupApply `
        -MainRepoWorkingRoot $MainRepoWorkingRoot `
        -MainRepo $MainRepo `
        -DefaultBranch $DefaultBranch `
        -AccessToken $AccessToken `
        -CopyRoot ([string]$SharedRepositoryState.CopyRoot) `
        -SharedRepositoryName ([string]$SharedRepositoryState.Name) `
        -SharedRepositoryRef ([string]$SharedRepositoryState.Ref) `
        -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
        -WizardState $WizardState `
        -ProviderOptions $ProviderOptions `
        -ConfigurationSettings (Get-SetupConfigurationWriteSetting `
            -Settings $WizardState.ConfigurationSettings `
            -D365Apps @($WizardState.D365Apps) `
            -PersistD365Apps:$WizardState.D365AppsChanged `
            -SecurityAssignments $(if ($WizardState.SecurityAssignmentsChanged) { $WizardState.SecurityAssignments } else { $null }) `
            -PersistSecurityAssignments:$WizardState.SecurityAssignmentsChanged `
            -Playwright $(if ($WizardState.PlaywrightChanged) { ConvertTo-SetupPlaywrightConfigurationData -Configuration $WizardState.Playwright } else { $null })) `
        -ApplyConfig:$ApplyConfig
    if ($PostApplyAction) {
        & $PostApplyAction $applyResult
    }
    return $applyResult
}

function Invoke-AzDoBranchAwareSetupCommit {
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
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][object]$SharedRepositoryState,
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter(Mandatory)][scriptblock]$SyncCloudConfigurationSetting,
        [Parameter()][scriptblock]$PostApplyAction
    )

    if (-not $ApplyConfig) {
        throw 'Commit requires ApplyConfig.'
    }

    # Unattended publication opens a pull request from a timestamped branch. If the
    # pull request cannot be created, the apply-config run artifact carries the files.
    $applyConfigTitle = 'Apply alm-config.psd1 settings for all configured branches'
    $WizardState.PublishPlan = [pscustomobject]@{
        Mode                   = 'PullRequest'
        TargetBranch           = $DefaultBranch
        BranchName             = Get-DefaultSetupBranchName -BaseBranch $DefaultBranch -Context 'apply-config'
        CommitMessage          = $applyConfigTitle
        PullRequestTitle       = $applyConfigTitle
        PullRequestDescription = 'This pull request regenerates the Azure DevOps pipelines and configuration from the committed alm-config.psd1 settings for all configured branches.'
    }

    return Invoke-AzDoBranchAwareSetupPublication `
        -MainRepoWorkingRoot $MainRepoWorkingRoot `
        -MainRepo $MainRepo `
        -DefaultBranch $DefaultBranch `
        -AccessToken $AccessToken `
        -SharedRepositoryState $SharedRepositoryState `
        -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
        -ProviderOptions $ProviderOptions `
        -WizardState $WizardState `
        -ApplyConfig:$ApplyConfig `
        -SyncCloudConfigurationSetting $SyncCloudConfigurationSetting `
        -PostApplyAction $PostApplyAction
}

function Invoke-AzDoBranchAwareSetup {
    <#
    .SYNOPSIS
    Runs guided branch configuration with mandatory preview and repository publication.
    .PARAMETER PostApplyAction
    Runs provider-specific pipeline and environment setup after repository publication.
    Failures return to the guided menu with selections retained.
    .PARAMETER PreApplyAction
    Runs after the user chooses Apply and before repository publication. Use it to
    reconcile the shared repository, which setup must not change while the preview is
    still being reviewed.
    .PARAMETER PrerequisiteSteps
    Initial guided steps displayed before branch configuration, including shared-repository
    selection and version reconciliation. Authentication and project/application-repository
    selection are completed before the menu and are not listed as rows.
    .PARAMETER SharedRepositoryState
    Mutable shared-repository name, ref, and template root used by preview and apply.
    .NOTES
    Returns BranchStates, SolutionData, SolutionSourceBranch, per-branch BUILD settings
    and publication results. Credential selection can provision Entra resources before
    preview. Requires authenticated setup context and shared UI helpers.
    Branch callbacks take allMappings then mappingToEdit positionally. Completed
    branch editing suppresses the separate DEV/deployment steps. Only DEV-configured
    branches can supply solution discovery; otherwise SolutionData stays null so
    publication preserves existing solution lists. Preview is available after all
    setup steps are complete and must succeed before Apply. Apply requires explicit
    confirmation of the reviewed repository, tenant, affected environments, files and
    provider operations. ApplyConfig limits the menu to publication planning and
    preview, using committed config. Publication is not transactional.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Captured by the nested wizard actions.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'SkipChangeReview', Justification = 'Captured by the nested change-review action.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter(Mandatory)][AllowEmptyString()][string]$TenantId,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter(Mandatory)][string]$SharedRepositoryRef,
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter(Mandatory)][string]$ALM4DataverseRef,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter()][array]$PrerequisiteSteps = @(),
        [Parameter()][scriptblock]$PostApplyAction,
        [Parameter()][scriptblock]$PreApplyAction,
        [Parameter()][switch]$ApplyConfig,
        [Parameter()][switch]$IsNewRepository,
        [Parameter()][switch]$PreviewOnly,
        [Parameter()][switch]$SkipChangeReview,
        [Parameter()][switch]$Commit,
        [Parameter()][System.Collections.IDictionary]$SharedRepositoryState
    )

    # Bind commands now: closures created below cannot resolve sibling setup functions at invocation time.
    $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack
    $setSetupCloudConfigurationSettingCommand = Get-SetupCommandBinding -Name Set-SetupCloudConfigurationSetting

    if ($null -eq $SharedRepositoryState) {
        $SharedRepositoryState = [ordered]@{
            Name = $SharedRepositoryName
            Ref = $SharedRepositoryRef
            CopyRoot = $CopyRoot
        }
    }
    if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Name'))) {
        $SharedRepositoryState['Name'] = $SharedRepositoryName
    }
    if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Ref'))) {
        $SharedRepositoryState['Ref'] = $SharedRepositoryRef
    }
    if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'CopyRoot'))) {
        $SharedRepositoryState['CopyRoot'] = $CopyRoot
    }

    $setupVersionRef = [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Ref')
    if ([string]::IsNullOrWhiteSpace($setupVersionRef)) { $setupVersionRef = $SharedRepositoryRef }
    if ([string]::IsNullOrWhiteSpace($setupVersionRef)) { $setupVersionRef = $ALM4DataverseRef }
    $setupCallerTemplateVersion = Get-AlmSetupTemplateVersionForRef -RepositoryRoot $MainRepoWorkingRoot -Ref $setupVersionRef
    $setupVersionProfile = Resolve-AlmVersionProfile -Ref $setupVersionRef -CallerTemplateVersion $setupCallerTemplateVersion
    $script:SetupVersionProfile = $setupVersionProfile
    $setupVersionConfiguration = Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')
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


    $existingSetupState = Invoke-WithSpectreStatus -Status 'Inspecting existing Azure DevOps branch setup state...' -ScriptBlock {
        Get-AzDoRepositoryExistingSetupState `
            -RepoRoot $MainRepoWorkingRoot `
            -ProjectName $SelectedProject.Name `
            -DefaultBranch $DefaultBranch `
            -TenantId $TenantId `
            -RepositoryId ([string](Get-OptionalObjectPropertyValue -InputObject $MainRepo -PropertyName 'Id')) `
            -SkipProviderState:$ApplyConfig
    }

    $initialBranchMappings = @(Get-AzDoInitialBranchMapping -ExistingSetupState $existingSetupState -DefaultBranch $DefaultBranch -NewRepository:$IsNewRepository)
    # Offline apply-config runs skip provider reads, so the requirement stays unknown there.
    $repositoryHasCommittedHead = Get-OptionalObjectPropertyValue -InputObject $existingSetupState -PropertyName 'RepositoryHasCommittedHead'
    $pullRequestsRequired = if ($ApplyConfig -or ($null -ne $repositoryHasCommittedHead -and -not [bool]$repositoryHasCommittedHead)) { $null } else {
        Test-AzDoBranchRequiresPullRequest `
            -OrganizationName $OrganizationName `
            -ProjectName ([string]$SelectedProject.Name) `
            -RepositoryId ([string](Get-OptionalObjectPropertyValue -InputObject $MainRepo -PropertyName 'Id')) `
            -Branch $DefaultBranch `
            -AccessToken $AccessToken
    }
    $branchStates = @()
    foreach ($selectedBranchMapping in $initialBranchMappings) {
        $branchName = [string]$selectedBranchMapping.BranchName
        $existingBranchState = $existingSetupState.BranchStates | Where-Object { $_.BranchName -ieq $branchName } | Select-Object -First 1
        $existingDevEnvironment = Get-OptionalObjectPropertyValue -InputObject $selectedBranchMapping -PropertyName 'ExistingDevEnvironment'
        if ($null -eq $existingDevEnvironment) {
            $existingDevEnvironment = Get-OptionalObjectPropertyValue -InputObject $existingBranchState -PropertyName 'ExistingDevEnvironment'
        }
        $deploymentEnvironments = if ($existingBranchState) {
            @($existingBranchState.DeploymentEnvironments)
        }
        else {
            @($selectedBranchMapping.Environments)
        }

        $branchState = New-AzDoBranchSetupState `
            -BranchName $branchName `
            -ExistingDevEnvironment $existingDevEnvironment `
            -DeploymentEnvironments $deploymentEnvironments `
            -PublishPlan $null `
            -ExistingBuildValidationEnvironment (Get-OptionalObjectPropertyValue -InputObject $selectedBranchMapping -PropertyName 'ExistingBuildValidationEnvironment') `
            -BuildValidationEnvironmentName ([string](Get-OptionalObjectPropertyValue -InputObject $selectedBranchMapping -PropertyName 'BuildValidationEnvironmentName')) `
            -BuildValidationBaselineRelease ([string](Get-OptionalObjectPropertyValue -InputObject $selectedBranchMapping -PropertyName 'BuildValidationBaselineRelease'))
        if ($ApplyConfig) {
            $branchState.DevEnvironmentConfiguration = $existingDevEnvironment
        }
        $branchStates += $branchState
    }

    $setupContext = Get-AzDoBranchAwareSetupContext `
        -MainRepoWorkingRoot $MainRepoWorkingRoot `
        -DefaultBranch $DefaultBranch `
        -ExistingSetupState $existingSetupState `
        -ProviderOptions $ProviderOptions `
        -BranchStates @($branchStates)
    $existingCloudName = $setupContext.ExistingCloudName
    $wizardState = $setupContext.WizardState
    $getSharedDefaultsCommand = Get-SetupCommandBinding -Name 'Get-AzDoSharedRuntimeDependencyDefaults'
    $sharedDefaultsParameters = @{
        RepositoryState  = $SharedRepositoryState
        OrganizationName = $OrganizationName
        ProjectName      = [string]$SelectedProject.Name
        AccessToken      = $AccessToken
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

    $ProviderOptions['azDOUseAlm4DataverseExtension'] = $UseAlm4DataverseExtension
    $advancedSubSteps = Get-AzDoBranchAwareSetupAdvancedStepSet `
        -WizardState $wizardState `
        -DocumentationRef $ALM4DataverseRef `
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
                $baseConfiguration = Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')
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
                    -HelpRef $ALM4DataverseRef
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
                    -SolutionData $wizardState.SolutionData `
                    -BranchStates @($wizardState.BranchStates) `
                    -DiscoverSolutionsScriptBlock $discoverConfiguredSolutionRuntimeRequirements `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionData -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $MainRepoWorkingRoot)
                foreach ($environmentConfiguration in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates))) {
                    Initialize-AzDoDataverseRuntimeValueState `
                        -EnvironmentConfiguration $environmentConfiguration `
                        -Requirements $runtimeValueRequirements `
                        -ProjectName $SelectedProject.Name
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
                    -SolutionData $wizardState.SolutionData `
                    -BranchStates @($wizardState.BranchStates) `
                    -DiscoverSolutionsScriptBlock $discoverConfiguredSolutionRuntimeRequirements `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionData -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $MainRepoWorkingRoot)
                foreach ($environmentConfiguration in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates))) {
                    Initialize-AzDoDataverseRuntimeValueState `
                        -EnvironmentConfiguration $environmentConfiguration `
                        -Requirements $runtimeValueRequirements `
                        -ProjectName $SelectedProject.Name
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
                Invoke-AzDoBranchEnvironmentSelection `
                    -ALM4DataverseRef $ALM4DataverseRef `
                    -DefaultBranch $DefaultBranch `
                    -ExistingSetupState $existingSetupState `
                    -IsNewRepository:$IsNewRepository `
                    -MainRepoWorkingRoot $MainRepoWorkingRoot `
                    -MenuTarget $menuTarget `
                    -OrganizationName $OrganizationName `
                    -PullRequestsRequired $pullRequestsRequired `
                    -SelectedProject $SelectedProject `
                    -TenantId $TenantId `
                    -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
                    -WizardState $wizardState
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
                    -SolutionData $wizardState.SolutionData `
                    -SourceBranch $wizardState.SolutionSourceBranch
            }
            SubItems = {
                Get-SetupSolutionMenuItems -SolutionData $wizardState.SolutionData
            }
            Warning = {
                $warnings = @()
                $solutionRecommendation = Get-SetupSolutionRecommendationWarning `
                    -RequiresDataverse ([bool]$wizardState.DataverseRequirement.RequiresDataverse) `
                    -Solutions @(if ($null -ne $wizardState.SolutionData) { $wizardState.SolutionData.Solutions } else { @() }) `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions'])
                if (-not [string]::IsNullOrWhiteSpace($solutionRecommendation)) {
                    $warnings += $solutionRecommendation
                }
                if ([bool]$wizardState.DataverseRequirement.RequiresDataverse -and $null -ne $wizardState.SolutionData -and @($wizardState.SolutionData.Solutions).Count -gt 0) {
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
                        -Solutions @($wizardState.SolutionData.Solutions) `
                        -RepositoryRoot $MainRepoWorkingRoot `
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
                Invoke-AzDoBranchAwareSetupSolutionsStep `
                    -ALM4DataverseRef $ALM4DataverseRef `
                    -MainRepoWorkingRoot $MainRepoWorkingRoot `
                    -MenuTarget $menuTarget `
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
                    -HelpRef $ALM4DataverseRef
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
                    -HelpRef $ALM4DataverseRef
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
                    -HelpRef $ALM4DataverseRef `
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
                $metadataWarning = Get-SetupCmrConfigurationWarning -Configuration $wizardState.Cmr -RepositoryRoot $MainRepoWorkingRoot -Suppressions $warningSuppressions
                if (-not [string]::IsNullOrWhiteSpace($metadataWarning)) { $warnings.Add($metadataWarning) }
                if (-not $ApplyConfig) {
                    try {
                        $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $wizardState.SolutionData -CmrConfiguration $wizardState.Cmr -FabricConfiguration $wizardState.Fabric -RepositoryRoot $MainRepoWorkingRoot)
                        foreach ($environmentConfiguration in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($wizardState.BranchStates))) {
                            Initialize-AzDoDataverseRuntimeValueState `
                                -EnvironmentConfiguration $environmentConfiguration `
                                -Requirements $runtimeValueRequirements `
                                -ProjectName $SelectedProject.Name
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
                $result = Invoke-SetupCmrEditor -Configuration $wizardState.Cmr -InitialEditTarget $menuTarget -Defaults $wizardState.RuntimeDependencyDefaults -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef $ALM4DataverseRef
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
                Get-SetupComponentMappingInputSignature -SolutionData $wizardState.SolutionData
            }
            Summary = {
                $solutionEntries = @(Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'Solutions')
                Get-SetupComponentMappingSummary `
                    -SolutionData $wizardState.SolutionData `
                    -Candidates @($wizardState.ComponentCandidates) `
                    -SolutionEntries $solutionEntries `
                    -RepositoryRoot $MainRepoWorkingRoot
            }
            Warning = {
                $solutionEntries = @(Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'Solutions')
                Get-SetupComponentMappingWarning `
                    -SolutionData $wizardState.SolutionData `
                    -Candidates @($wizardState.ComponentCandidates) `
                    -SolutionEntries $solutionEntries `
                    -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']) `
                    -RepositoryRoot $MainRepoWorkingRoot
            }
            SubItems = {
                $solutionEntries = @(Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'Solutions')
                Get-SetupComponentMappingMenuItems -SolutionEntries $solutionEntries
            }
            Action = {
                param($menuTarget)
                if ($null -eq $wizardState.SolutionData) {
                    Write-Host 'Configure solutions first so setup can identify components to map.' -ForegroundColor Yellow
                    return
                }
                $configuredMappingItems = @(Get-SetupComponentMappingItem -SolutionEntries @((Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'Solutions')))
                if (@($wizardState.ComponentCandidates).Count -eq 0 -and $configuredMappingItems.Count -eq 0) {
                    Write-Host 'No suitable solution components were discovered. Refresh after adding or exporting the files, or review the selected solutions first.' -ForegroundColor Yellow
                    return
                }
                $refreshDiscovery = {
                    $solutionRecords = @((Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'SolutionRecords'))
                    if ($solutionRecords.Count -eq 0) {
                        return [pscustomobject]@{ Candidates = @() }
                    }
                    $solutionEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'EnvironmentUrl')
                    return [pscustomobject]@{
                        Candidates = @(Get-SetupSolutionComponentCandidateForRepository `
                                -RepositoryRoot $MainRepoWorkingRoot `
                                -EnvironmentUrl $solutionEnvironmentUrl `
                                -SolutionRecords $solutionRecords)
                    }
                }.GetNewClosure()
                $mappingResult = Invoke-SetupComponentMappingEditor `
                    -SolutionEntries @((Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'Solutions')) `
                    -Candidates @($wizardState.ComponentCandidates) `
                    -RepositoryRoot $MainRepoWorkingRoot `
                    -RepositoryBranch $DefaultBranch `
                    -RefreshDiscovery $refreshDiscovery `
                    -HelpDocRelativePath 'docs/setup/component-mappings.md' `
                    -HelpRef $ALM4DataverseRef `
                    -InitialEditTarget $menuTarget
                if ($null -eq $mappingResult) { return }
                $wizardState.SolutionData.Solutions = @($mappingResult.SolutionEntries)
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
                $dataEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $wizardState.SolutionData -PropertyName 'EnvironmentUrl')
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
                    -HelpRef $ALM4DataverseRef `
                    -RepositoryRoot $MainRepoWorkingRoot `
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
                    -RepositoryRoot $MainRepoWorkingRoot `
                    -DataPath $dataPaths
            }
            SubItems = {
                Get-SetupDeploymentAssetAndHookMenuItems -Configuration $wizardState.AssetsAndHooks
            }
            Action = {
                param($menuTarget)
                $dataPaths = @($wizardState.DataEntries | Where-Object { $null -ne $_ } | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
                $editResult = Invoke-SetupDeploymentAssetAndHookEditor `
                    -RepositoryRoot $MainRepoWorkingRoot `
                    -Configuration $wizardState.AssetsAndHooks `
                    -DataPath $dataPaths `
                    -RepositoryBranch $DefaultBranch `
                    -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
                    -HelpRef $ALM4DataverseRef `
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
                $warnings = @(Get-SetupPlaywrightTestWarning -Configuration $wizardState.Playwright -RepositoryRoot $MainRepoWorkingRoot -BranchStates @($wizardState.BranchStates) -Suppressions @($wizardState.ConfigurationSettings['warningSuppressions']))
                if ($warnings.Count -gt 0) { "Fix $($warnings.Count) UI test warning(s): $($warnings[0])" }
            }
            Action = {
                $result = Invoke-SetupPlaywrightTestEditor `
                    -Configuration $wizardState.Playwright `
                    -RepositoryRoot $MainRepoWorkingRoot `
                    -BranchStates @($wizardState.BranchStates) `
                    -HelpRef $ALM4DataverseRef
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
                $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $wizardState.SharePointPnp -RepositoryRoot $MainRepoWorkingRoot | Where-Object Severity -eq Error)
                if ($issues.Count -gt 0) { "Fix $($issues.Count) SharePoint PnP issue(s) before applying: $($issues[0].Message)" }
            }
            SubItems = { Get-SetupSharePointPnpMenuItems -Configuration $wizardState.SharePointPnp }
            Action = {
                param($menuTarget)
                $result = Invoke-SetupSharePointPnpEditor -Configuration $wizardState.SharePointPnp -InitialEditTarget $menuTarget -RepositoryRoot $MainRepoWorkingRoot -HelpDocRelativePath 'docs/usage/sharepoint-pnp-templates.md' -HelpRef $ALM4DataverseRef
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
                $issues = @(Test-SetupFabricConfiguration -Configuration $wizardState.Fabric -RepositoryRoot $MainRepoWorkingRoot | Where-Object Severity -eq Error)
                if ($issues.Count -gt 0) { "Fix $($issues.Count) Power BI and Fabric issue(s) before applying: $($issues[0].Message)" }
            }
            SubItems = { Get-SetupFabricMenuItems -Configuration $wizardState.Fabric }
            Action = {
                param($menuTarget)
                $result = Invoke-SetupFabricEditor -Configuration $wizardState.Fabric -InitialEditTarget $menuTarget -Defaults $wizardState.RuntimeDependencyDefaults -RepositoryRoot $MainRepoWorkingRoot -HelpDocRelativePath 'docs/usage/powerbi-fabric.md' -HelpRef $ALM4DataverseRef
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
                $issues = @(Test-SetupDeploymentAssuranceConfiguration -Configuration $wizardState.Assurance -KnownEnvironments @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($wizardState.BranchStates)) | Where-Object Severity -eq Error)
                if ($issues.Count -gt 0) { "Fix $($issues.Count) deployment assurance issue(s) before applying: $($issues[0].Message)" }
            }
            Action = {
                param($menuTarget)
                $knownEnvironments = @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($wizardState.BranchStates))
                $result = Invoke-SetupDeploymentAssuranceEditor -Configuration $wizardState.Assurance -KnownEnvironments $knownEnvironments -InitialEditTarget $menuTarget -HelpDocRelativePath 'docs/usage/deployment-assurance.md' -HelpRef $ALM4DataverseRef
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
                Get-SetupClassicPowerPagesSiteWarning -RepositoryRoot $MainRepoWorkingRoot -Site @($wizardState.ClassicPowerPagesSites)
            }
            SubItems = {
                Get-SetupClassicPowerPagesSiteMenuItems -Site @($wizardState.ClassicPowerPagesSites)
            }
            Action = {
                param($menuTarget)
                $editResult = Invoke-SetupClassicPowerPagesSiteEditor `
                    -RepositoryRoot $MainRepoWorkingRoot `
                    -Site @($wizardState.ClassicPowerPagesSites) `
                    -EnvironmentName @(Get-SetupClassicPowerPagesEnvironmentName -BranchState @($wizardState.BranchStates)) `
                    -EnvironmentUrl (Get-SetupClassicPowerPagesSiteDevEnvironmentUrl -SolutionData $wizardState.SolutionData -BranchState @($wizardState.BranchStates)) `
                    -TenantId $TenantId `
                    -RepositoryBranch $DefaultBranch `
                    -HelpDocRelativePath 'docs/setup/classic-power-pages.md' `
                    -HelpRef $ALM4DataverseRef `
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
            Summary = {
                'Security assignments; configuration ownership; environment value sources; runtime dependencies; deployment order and hooks; build, export and deployment tuning; Bicep/Terraform modules; static analysis; warning suppressions'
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
                    Get-SetupWizardPackageDeployerWarning -WizardState $wizardState -Provider 'azDO'
                    Get-SetupStaticAnalysisWarning -Configuration $wizardState.ConfigurationSettings['staticAnalysis']
                    Get-SetupSecurityAssignmentWarning -Configuration $wizardState.SecurityAssignments -Suppressions $suppressions
                    Get-SetupDeploymentOrderWarning `
                        -WizardState $wizardState `
                        -RepositoryRoot $MainRepoWorkingRoot `
                        -Assets @($wizardState.AssetsAndHooks.Assets) `
                        -DataPath $dataPaths `
                        -AssetsAndHooks $wizardState.AssetsAndHooks
                    Get-SetupConfigurationOwnershipWarning `
                        -Configuration (Get-AlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')) `
                        -Suppressions $suppressions `
                        -UseExplicitSuppressions
                ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                $warnings -join ' '
            }
            Action = {
                Invoke-AzDoBranchAwareSetupAdvancedStep `
                    -ALM4DataverseRef $ALM4DataverseRef `
                    -DefaultBranch $DefaultBranch `
                    -EnvironmentValueSourceGate $environmentValueSourceGate `
                    -MainRepoWorkingRoot $MainRepoWorkingRoot `
                    -ProviderOptions $ProviderOptions `
                    -RunnerGate $runnerGate `
                    -RuntimeDependencySteps @($runtimeDependencySteps) `
                    -BuildExportTuningSteps @($buildExportTuningSteps) `
                    -ModuleStep $moduleStep `
                    -TenantId $TenantId `
                    -WizardState $wizardState `
                    -WarningSuppressionsGate $warningSuppressionsGate `
                    -StaticAnalysisGate $staticAnalysisGate `
                    -DeploymentOrderGate $deploymentOrderGate
            }
        },
        [pscustomobject]@{
            Name = 'Preview changes'
            Help = Get-SetupStepHelpText -Name 'Preview changes'
            HelpDocRelativePath = 'docs/setup/automated-setup.md#5-preview-and-apply'
            Action = {
                Invoke-AzDoBranchAwareSetupPreview `
                    -ApplyConfig:$ApplyConfig `
                    -MainRepoWorkingRoot $MainRepoWorkingRoot `
                    -MainRepo $MainRepo `
                    -SelectedProject $SelectedProject `
                    -OrganizationName $OrganizationName `
                    -IsNewRepository:$IsNewRepository `
                    -PreviewOnly:$PreviewOnly `
                    -ProviderOptions $ProviderOptions `
                    -SharedRepositoryState $SharedRepositoryState `
                    -SetupVersionProfile $setupVersionProfile `
                    -SkipChangeReview:$SkipChangeReview `
                    -SyncCloudConfigurationSetting $syncCloudConfigurationSetting `
                    -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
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
                'Add ALM4Dataverse Azure DevOps pipelines for all configured branches'
            }
            $defaultPullRequestDescription = if ($ApplyConfig) {
                'This pull request regenerates the Azure DevOps pipeline files from the committed alm-config.psd1 settings for all configured branches.'
            }
            else {
                'This pull request adds or updates the ALM4Dataverse Azure DevOps pipeline YAML and repository configuration generated by setup-azdo.ps1 for all configured branches.'
            }
            $wizardState.PublishPlan = Get-SetupSingleBranchPublishPlan `
                -ProviderName 'Azure DevOps' `
                -RepositoryName $MainRepo.Name `
                -DefaultBranch $DefaultBranch `
                -BranchStates @($wizardState.BranchStates) `
                -DefaultCommitMessage $defaultCommitMessage `
                -DefaultPullRequestDescription $defaultPullRequestDescription `
                -ExistingPlan $wizardState.PublishPlan `
                -DocRelativePath 'docs/setup/automated-setup.md#5-preview-and-apply' `
                -Ref $ALM4DataverseRef
        }
    }
    $setupSteps = @($PrerequisiteSteps) +
        @($branchSetupSteps | Where-Object { $_.Name -ne 'Preview changes' }) +
        @($publicationPlanStep)
    if ($ApplyConfig) {
        $setupSteps = @($PrerequisiteSteps) + @($publicationPlanStep)
    }

    # The dashboard's settings actions reuse the branch editor so they update the same
    # wizard state as the normal "Choose branches and environments" step.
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
        $warningConfiguration = & $dashboardWarningConfigurationCommand -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1')
        & $dashboardWarningMergeCommand -Configuration $warningConfiguration -ConfigurationSettings $wizardState.ConfigurationSettings
    }.GetNewClosure()
    $script:SetupDashboardGetWarningConfiguration = $dashboardWarningConfiguration
    $dashboardWarningRefresh = {
        $warningConfiguration = & $dashboardWarningConfiguration
        @(& $dashboardWarningIssueCommand -Configuration $warningConfiguration -RepositoryRoot $MainRepoWorkingRoot)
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
        HelpRef             = $ALM4DataverseRef
    }
    if (Test-SetupWarningSuppressionAvailable -Gate $warningSuppressionsGate) {
        $dashboardWarningReviewParameters['Suppress'] = $dashboardWarningSuppress
    }
    $script:SetupDashboardOpenWarnings = {
        & $dashboardWarningReviewCommand @dashboardWarningReviewParameters
    }.GetNewClosure()

    if ($PreviewOnly) {
        $previewResult = & $previewStep.Action
        if ($previewResult -is [bool] -and -not $previewResult) {
            throw 'The preview did not complete successfully.'
        }
        Write-Host 'Preview-only complete; no changes were published.' -ForegroundColor Cyan
        return [pscustomobject]@{
            BranchStates            = @($wizardState.BranchStates)
            SolutionData            = $wizardState.SolutionData
            SolutionSourceBranch   = $wizardState.SolutionSourceBranch
            BuildValidationEnabled = [bool](@($wizardState.BranchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0)
            PublishResults          = @()
        }
    }

    if ($Commit) {
        return Invoke-AzDoBranchAwareSetupCommit `
            -ApplyConfig:$ApplyConfig `
            -MainRepoWorkingRoot $MainRepoWorkingRoot `
            -MainRepo $MainRepo `
            -DefaultBranch $DefaultBranch `
            -AccessToken $AccessToken `
            -SharedRepositoryState $SharedRepositoryState `
            -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
            -ProviderOptions $ProviderOptions `
            -WizardState $wizardState `
            -SyncCloudConfigurationSetting $syncCloudConfigurationSetting `
            -PostApplyAction $PostApplyAction
    }

    $setupResult = Invoke-SetupWizard `
        -Title 'Azure DevOps ALM4Dataverse setup' `
        -Steps $setupSteps `
        -PreviewAction $previewStep.Action `
        -PreviewActionName $previewStep.Name `
        -RequirePreview `
        -ConfirmApplyAction {
            $confirmation = Confirm-SetupApplyPlan `
                -ProviderName 'Azure DevOps' `
                -TargetName "$OrganizationName/$($SelectedProject.Name)/$($MainRepo.Name)" `
                -TenantId $TenantId `
                -EnvironmentConfigurations @($wizardState.PreviewEnvironments) `
                -FileChanges @($wizardState.PreviewFileChanges) `
                -ResourceChanges @($wizardState.PreviewResourceChanges) `
                -PublicationTarget $wizardState.PreviewPublicationTarget
            return [bool]$confirmation.Confirmed
        } `
        -HelpDocRelativePath (Get-SetupMainHelpDocPath -Platform 'azdo') `
        -HelpRef $ALM4DataverseRef `
        -PreApplyAction $PreApplyAction `
        -ApplyAction {
        return Invoke-AzDoBranchAwareSetupPublication `
            -MainRepoWorkingRoot $MainRepoWorkingRoot `
            -MainRepo $MainRepo `
            -DefaultBranch $DefaultBranch `
            -AccessToken $AccessToken `
            -SharedRepositoryState $SharedRepositoryState `
            -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
            -ProviderOptions $ProviderOptions `
            -WizardState $wizardState `
            -ApplyConfig:$ApplyConfig `
            -SyncCloudConfigurationSetting $syncCloudConfigurationSetting `
            -PostApplyAction $PostApplyAction
    } -IsNewRepository:$IsNewRepository
    Remove-Variable -Name 'SetupDashboardOpenSettings' -Scope Script -ErrorAction SilentlyContinue
    Remove-Variable -Name 'SetupDashboardOpenWarnings' -Scope Script -ErrorAction SilentlyContinue
    Remove-Variable -Name 'SetupDashboardGetWarningConfiguration' -Scope Script -ErrorAction SilentlyContinue
    return $setupResult
}
