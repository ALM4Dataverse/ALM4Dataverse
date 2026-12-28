function Get-GitLabBranchDefinitionsFromConfig {
    <#
    .SYNOPSIS
        Converts committed branch configuration into GitLab pipeline branch definitions.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $definitions = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $Config -or -not $Config.Contains('branches') -or $Config['branches'] -isnot [System.Collections.IDictionary]) {
        return @()
    }
    foreach ($branchName in @($Config['branches'].Keys)) {
        $branch = $Config['branches'][$branchName]
        if ($branch -isnot [System.Collections.IDictionary]) { continue }
        $scheduled = @(Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'scheduledAnalysisEnvironments')
        $deployments = @(Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'deploymentEnvironments')
        $buildValidation = Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'buildValidation'
        $buildEnvironment = [string](Get-OptionalObjectPropertyValue -InputObject $buildValidation -PropertyName 'environmentName')
        $expectedDevEnvironment = "Dev-$branchName"
        $devEnvironment = [string](Get-OptionalObjectPropertyValue -InputObject $branch -PropertyName 'developmentEnvironment')
        if ([string]::IsNullOrWhiteSpace($devEnvironment)) {
            $devEnvironment = $expectedDevEnvironment
        }
        elseif ($devEnvironment -ine $expectedDevEnvironment) {
            throw "GitLab development environment for branch '$branchName' must be '$expectedDevEnvironment'. The generated pipeline attaches Dev-<branch> to the current branch."
        }
        $expectedBuildEnvironment = "Build-$branchName"
        if (-not [string]::IsNullOrWhiteSpace($buildEnvironment) -and $buildEnvironment -ine $expectedBuildEnvironment) {
            throw "GitLab BUILD validation environment for branch '$branchName' must be '$expectedBuildEnvironment'. The generated pipeline attaches Build-<branch> to the current branch."
        }
        if (-not [string]::IsNullOrWhiteSpace($buildEnvironment)) { $buildEnvironment = $expectedBuildEnvironment }
        $definitions.Add([pscustomobject]@{
                BranchName                     = [string]$branchName
                DevEnvironmentName             = $devEnvironment
                DeploymentEnvironments         = @($deployments | ForEach-Object {
                        [pscustomobject]@{ ShortName = [string]$_; ScheduledAnalysisEnabled = ($scheduled -contains [string]$_) }
                    })
                BuildValidationEnabled         = -not [string]::IsNullOrWhiteSpace($buildEnvironment)
                BuildValidationEnvironmentName = $buildEnvironment
            })
    }
    return @($definitions.ToArray())
}

function Get-GitLabBranchStatesFromConfig {
    <#
    .SYNOPSIS
        Converts committed branch configuration into setup branch states.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Config)

    $states = [System.Collections.Generic.List[object]]::new()
    foreach ($definition in @(Get-GitLabBranchDefinitionsFromConfig -Config $Config)) {
        $states.Add([pscustomobject]@{
                BranchName                     = $definition.BranchName
                DevEnvironmentConfiguration    = if ($definition.DevEnvironmentName) { [pscustomobject]@{ ShortName = $definition.DevEnvironmentName; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' } } else { $null }
                DeploymentEnvironments         = @($definition.DeploymentEnvironments)
                BuildValidationEnabled         = [bool]$definition.BuildValidationEnabled
                BuildValidationEnvironmentName = [string]$definition.BuildValidationEnvironmentName
                BuildValidationEnvironmentConfiguration = if ($definition.BuildValidationEnabled -and $definition.BuildValidationEnvironmentName) { [pscustomobject]@{ ShortName = $definition.BuildValidationEnvironmentName; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' } } else { $null }
                BuildValidationBaselineRelease = ''
            })
    }
    return @($states.ToArray())
}

function Get-GitLabSetupState {
    <#
    .SYNOPSIS
        Loads editable setup state from a GitLab application checkout.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $configuration = if ($null -ne $Config) { $Config } else { Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1') }
    if ($null -eq $configuration) { $configuration = @{} }
    $branchStates = @(Get-GitLabBranchStatesFromConfig -Config $configuration)
    $solutionResult = if ($configuration.Contains('solutions')) { [pscustomobject]@{ Solutions = @($configuration['solutions']) } } else { $null }
    $playwright = Get-SetupPlaywrightTestConfiguration -Config $configuration
    $assetsAndHooks = Get-SetupDeploymentAssetAndHookConfiguration -Config $configuration
    $dataEntries = @(Get-SetupDataEntriesFromConfig -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1'))
    $dataJobSettings = Get-SetupDataJobSettingsFromConfig -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1')
    $classicSites = @(Get-SetupClassicPowerPagesSiteConfiguration -Config $configuration)
    $runtimeDependencies = Get-SetupRuntimeDependencyConfiguration -Config $configuration
    $runtimeDependencyDefaults = Get-SetupRuntimeDependencyDefaults
    $buildExportTuning = Get-SetupBuildExportTuningSettings -Config $configuration
    $modules = Get-SetupModuleConfiguration -Config $configuration
    $assurance = Get-SetupDeploymentAssuranceConfiguration -Config $configuration
    $dataverseRequirement = Get-SetupDataverseRequirementConfiguration -Config $configuration
    $configurationSettings = Get-SetupConfigurationSettingMaps -Configuration $configuration
    $warningSuppressions = @(Get-SetupWarningSuppressionConfiguration -Config $configuration)
    $warningErrors = @(Get-SetupWarningErrorConfiguration -Config $configuration)
    if ($warningSuppressions.Count -gt 0) { $configurationSettings['warningSuppressions'] = $warningSuppressions }
    if ($warningErrors.Count -gt 0) { $configurationSettings['warningErrors'] = $warningErrors }
    if ($configuration.Contains('staticAnalysis') -and $null -ne $configuration['staticAnalysis']) {
        try { $configurationSettings['staticAnalysis'] = Get-SetupStaticAnalysisConfiguration -Config $configuration }
        catch { $configurationSettings['staticAnalysis'] = $configuration['staticAnalysis'] }
    }
    if ($configuration.Contains('environmentValueSources') -and $null -ne $configuration['environmentValueSources']) {
        $configurationSettings['environmentValueSources'] = $configuration['environmentValueSources']
    }
    $promotionMode = [string](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'GitLabDeploymentPromotionMode')
    if ($promotionMode -notin @('manual', 'environment-approval')) { $promotionMode = 'manual' }
    $useProtected = Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'GitLabUseProtectedEnvironments'
    if ($null -eq $useProtected) { $useProtected = $true }
    return [pscustomobject]@{
        Configuration            = $configuration
        BranchStates             = $branchStates
        SolutionResult           = $solutionResult
        SolutionsChanged         = $false
        DataEntries              = $dataEntries
        DataEntriesChanged       = $false
        DataJobSettings          = $dataJobSettings
        DataJobSettingsChanged   = $false
        AssetsAndHooks           = $assetsAndHooks
        AssetsAndHooksChanged    = $false
        ClassicPowerPagesSites   = $classicSites
        ClassicPowerPagesSitesChanged = $false
        Playwright               = $playwright
        PlaywrightChanged        = $false
        RuntimeDependencies      = $runtimeDependencies
        RuntimeDependencyDefaults = $runtimeDependencyDefaults
        RuntimeDependenciesChanged = $false
        BuildExportTuning        = $buildExportTuning
        BuildExportTuningChanged = $false
        Modules                  = $modules
        ModulesChanged           = $false
        Assurance                = $assurance
        AssuranceChanged         = $false
        DataverseRequirement     = $dataverseRequirement
        DataverseRequirementChanged = $false
        ConfigurationSettings    = $configurationSettings
        RunnerConfiguration      = Get-SetupRunnerConfiguration -Configuration $configuration
        PromotionMode            = $promotionMode
        UseProtectedEnvironments = [bool]$useProtected
        SharedRepository         = [string](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'repository')
        SharedRef                = [string](Get-OptionalObjectPropertyValue -InputObject $configuration -PropertyName 'ref')
    }
}

function Set-GitLabEnvironmentCredentials {
    <#
    .SYNOPSIS
        Configures GitLab environment variables and optional Entra federation for one target.
    .DESCRIPTION
        Prompts for the Dataverse URL, Entra application and tenant IDs, service account
        UPN and authentication method. Writes environment-scoped GitLab project
        variables and, for workload identity federation, adds the branch-scoped Entra
        federated credential for BranchName when the application object ID is available.
    .PARAMETER BranchName
        Application branch that runs jobs in this environment. Required when adding a
        workload identity federation credential because GitLab ID tokens are scoped to
        the branch in their subject claim.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The guided setup caller obtains explicit confirmation before calling this environment credential helper.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Configures the complete set of environment-scoped credential and service-account variables.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][AllowEmptyString()][string]$BranchName = '',
        [Parameter()][string]$TenantId = '',
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][switch]$ProtectEnvironment
    )

    $dataverseUrl = ''
    $powerPlatformEnvironmentId = ''
    $serviceAccount = ''
    $businessUnit = ''
    if ($RequiresDataverse) {
        $dataverseUrl = Read-TextWithDefault -Prompt "Dataverse URL for '$EnvironmentName'" -DefaultValue '' -AllowEmpty
        $serviceAccount = Read-TextWithDefault -Prompt "Service account UPN for '$EnvironmentName'" -DefaultValue '' -AllowEmpty
        $businessUnit = Read-TextWithDefault -Prompt "Service account business unit for '$EnvironmentName' (optional)" -DefaultValue '' -AllowEmpty
    }
    else {
        $powerPlatformEnvironmentId = Read-TextWithDefault -Prompt "Power Platform environment ID for '$EnvironmentName'" -DefaultValue '' -AllowEmpty
    }
    $clientId = Read-TextWithDefault -Prompt "Entra application (client) ID for '$EnvironmentName'" -DefaultValue ([string]$env:AZURE_CLIENT_ID) -AllowEmpty
    $tenant = Read-TextWithDefault -Prompt "Entra tenant ID for '$EnvironmentName'" -DefaultValue $(if ($TenantId) { $TenantId } else { [string]$env:AZURE_TENANT_ID }) -AllowEmpty
    $authChoice = Select-FromMenu -Title "Authentication for '$EnvironmentName'" -Items @('Workload identity federation (recommended)', 'Client secret', 'Skip credentials')
    if ($null -eq $authChoice -or $authChoice -eq 2) { return }
    $clientSecret = ''
    if ($authChoice -eq 1) {
        $secure = Read-Host "Client secret for '$EnvironmentName'" -AsSecureString
        $credential = [pscredential]::new('secret', $secure)
        $clientSecret = $credential.GetNetworkCredential().Password
    }
    Initialize-GitLabEnvironment -ProjectPath $ProjectPath -EnvironmentName $EnvironmentName -ExternalUrl $(if ($RequiresDataverse) { $dataverseUrl } else { '' }) -Protect:$ProtectEnvironment
    if ($RequiresDataverse) {
        if ($dataverseUrl) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'DATAVERSE_URL' -Value $dataverseUrl }
        if ($serviceAccount) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'DATAVERSESERVICEACCOUNTUPN' -Value $serviceAccount }
        if ($businessUnit) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' -Value $businessUnit }
    }
    elseif ($powerPlatformEnvironmentId) {
        Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'POWER_PLATFORM_ENVIRONMENT_ID' -Value $powerPlatformEnvironmentId
    }
    if ($clientId) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'AZURE_CLIENT_ID' -Value $clientId }
    if ($tenant) { Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'AZURE_TENANT_ID' -Value $tenant }
    if ($clientSecret) {
        Set-GitLabProjectVariable -ProjectPath $ProjectPath -EnvironmentScope $EnvironmentName -Name 'AZURE_CLIENT_SECRET' -Value $clientSecret -Secret
    }
    elseif ($authChoice -eq 0 -and $clientId -and $tenant) {
        try {
            $app = Resolve-EntraIdApplicationByAppId -ApplicationId $clientId -TenantId $tenant
            if ($app -and $app.ApplicationObjectId) {
                if ([string]::IsNullOrWhiteSpace($BranchName)) {
                    throw "A branch name is required to add the GitLab federated credential for environment '$EnvironmentName'."
                }
                $subject = Get-AlmGitLabFederatedSubject -ProjectPath $ProjectPath -BranchName $BranchName
                $credentialName = "alm4d-$EnvironmentName-$BranchName".Replace('/', '-').Replace(' ', '-')
                $null = Add-EntraIdFederatedCredential -ApplicationObjectId ([string]$app.ApplicationObjectId) -TenantId $tenant -Subject $subject -CredentialName $credentialName -Issuer (Get-GitLabBaseUrl) -Provider GitLab
            }
        }
        catch {
            Write-Warning "Could not add the Entra federated credential automatically: $($_.Exception.Message)"
        }
    }
}

function Get-GitLabSetupArtifactsPreview {
    <#
    .SYNOPSIS
        Generates setup files in a temporary copy and returns changed file paths.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][object]$State
    )

    $previewRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4dataverse-gitlab-preview-" + [guid]::NewGuid().ToString('n'))
    $null = New-Item -ItemType Directory -Path $previewRoot -Force
    try {
        foreach ($item in @(Get-ChildItem -LiteralPath $RepoRoot -Force | Where-Object { $_.Name -ne '.git' })) {
            Copy-Item -LiteralPath $item.FullName -Destination (Join-Path $previewRoot $item.Name) -Recurse -Force
        }
        $branchDefinitions = @(Get-GitLabBranchDefinitionsFromConfig -Config (Get-AlmConfigForSetup -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1')))
        Invoke-GitLabSetupArtifactGeneration -RepoRoot $previewRoot -CopyRoot $CopyRoot -SharedRepository $State.SharedRepository -SharedRef $State.SharedRef -BranchDefinitions $branchDefinitions -PromotionMode $State.PromotionMode -UseProtectedEnvironments $State.UseProtectedEnvironments -RequiresDataverse ([bool]$State.DataverseRequirement.RequiresDataverse) -Playwright $State.Playwright -DefaultBranch 'main' -RunnerConfiguration $State.RunnerConfiguration -Solutions $(if ($State.SolutionsChanged -and $State.SolutionResult) { @($State.SolutionResult.Solutions) } else { $null }) -Data $(if ($State.DataEntriesChanged) { @($State.DataEntries) } else { $null }) -DataJobSettings $(if ($State.DataJobSettingsChanged) { $State.DataJobSettings } else { $null }) -AssetsAndHooks $(if ($State.AssetsAndHooksChanged) { $State.AssetsAndHooks } else { $null }) -ClassicPowerPagesSites $(if ($State.ClassicPowerPagesSitesChanged) { @($State.ClassicPowerPagesSites) } else { $null }) -BuildValidationEnabled (@($State.BranchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0) -SolutionCheckerSettings $null -RuntimeDependencies $(if ($State.RuntimeDependenciesChanged) { $State.RuntimeDependencies } else { $null }) -RuntimeDependencyDefaults $State.RuntimeDependencyDefaults -BuildExportTuning $(if ($State.BuildExportTuningChanged) { $State.BuildExportTuning } else { $null }) -Modules $(if ($State.ModulesChanged) { $State.Modules } else { $null }) -ProviderOptions @{ GitLabDeploymentPromotionMode = $State.PromotionMode; GitLabUseProtectedEnvironments = $State.UseProtectedEnvironments } -ConfigurationSettings $State.ConfigurationSettings
        $changes = [System.Collections.Generic.List[object]]::new()
        foreach ($file in @(Get-ChildItem -LiteralPath $previewRoot -Recurse -File -Force)) {
            $relative = [System.IO.Path]::GetRelativePath($previewRoot, $file.FullName).Replace('\', '/')
            $original = Join-Path $RepoRoot ($relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
            $before = if (Test-Path -LiteralPath $original -PathType Leaf) { [System.IO.File]::ReadAllText($original) } else { '' }
            $after = [System.IO.File]::ReadAllText($file.FullName)
            if ($before -cne $after) {
                $changes.Add([pscustomobject]@{ Path = $relative; Status = if (Test-Path -LiteralPath $original) { 'Modified' } else { 'Added' } })
            }
        }
        return @($changes.ToArray())
    }
    finally {
        Remove-Item -LiteralPath $previewRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-GitLabApplyConfig {
    <#
    .SYNOPSIS
        Regenerates GitLab pipeline files from committed alm-config.psd1.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter()][string]$DefaultBranch = 'main',
        [Parameter()][switch]$PreviewOnly,
        [Parameter()][switch]$Commit
    )

    $configPath = Join-Path $CloneRoot 'alm-config.psd1'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        throw "alm-config.psd1 was not found in '$ProjectPath'."
    }
    $config = Get-AlmConfigForSetup -ConfigPath $configPath
    [void](Assert-AlmSetupConfigurationForApply -Configuration $config -Provider GitLab)
    $sharedRepository = [string](Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'repository')
    $sharedRef = [string](Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'ref')
    $branchDefinitions = @(Get-GitLabBranchDefinitionsFromConfig -Config $config)
    $promotionMode = [string](Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'GitLabDeploymentPromotionMode')
    if ($promotionMode -notin @('manual', 'environment-approval')) { $promotionMode = 'manual' }
    $useProtected = Get-OptionalObjectPropertyValue -InputObject $config -PropertyName 'GitLabUseProtectedEnvironments'
    if ($null -eq $useProtected) { $useProtected = $true }
    $runnerConfiguration = Get-SetupRunnerConfiguration -Configuration $config
    $playwright = Get-SetupPlaywrightTestConfiguration -Config $config
    $requiresDataverse = [bool](Get-SetupDataverseRequirementConfiguration -Config $config).RequiresDataverse
    $providerOptions = @{ GitLabDeploymentPromotionMode = $promotionMode; GitLabUseProtectedEnvironments = [bool]$useProtected }
    $configurationSettings = [ordered]@{}
    if ($config.Contains('environmentValueSources') -and $null -ne $config['environmentValueSources']) { $configurationSettings['environmentValueSources'] = $config['environmentValueSources'] }
    if ($config.Contains('staticAnalysis') -and $null -ne $config['staticAnalysis']) { $configurationSettings['staticAnalysis'] = $config['staticAnalysis'] }
    if ($config.Contains('warningSuppressions')) { $configurationSettings['warningSuppressions'] = @(Get-SetupWarningSuppressionConfiguration -Config $config) }
    if ($config.Contains('warningErrors')) { $configurationSettings['warningErrors'] = @(Get-SetupWarningErrorConfiguration -Config $config) }
    if ($config.Contains('deploymentAssurance')) { $configurationSettings['deploymentAssurance'] = $config['deploymentAssurance'] }
    if ($config.Contains('requiresDataverse')) { $configurationSettings['requiresDataverse'] = [bool]$config['requiresDataverse'] }
    if ($config.Contains('playwright')) { $configurationSettings['playwright'] = ConvertTo-SetupPlaywrightConfigurationData -Configuration $playwright }
    if ($config.Contains('sharepointpnp')) { $configurationSettings['sharepointpnp'] = $config['sharepointpnp'] }
    if ($config.Contains('fabric') -or $config.Contains('fabricCliVersion')) {
        $fabric = Get-SetupFabricConfiguration -Config $config
        $configurationSettings['fabric'] = @{ workspaces = @($fabric.Workspaces) }
    }
    if ($config.Contains('runner')) { $configurationSettings['runner'] = $runnerConfiguration }
    Invoke-GitLabSetupArtifactGeneration -RepoRoot $CloneRoot -CopyRoot $CopyRoot -SharedRepository $sharedRepository -SharedRef $sharedRef -BranchDefinitions $branchDefinitions -PromotionMode $promotionMode -UseProtectedEnvironments ([bool]$useProtected) -RequiresDataverse $requiresDataverse -Playwright $playwright -DefaultBranch $DefaultBranch -RunnerConfiguration $runnerConfiguration -ProviderOptions $providerOptions -ConfigurationSettings $configurationSettings
    if ($PreviewOnly) {
        $status = @(& git -C $CloneRoot status --porcelain 2>&1)
        $changed = @($status | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        if ($changed.Count -eq 0) { Write-Host 'No generated file changes are needed.' -ForegroundColor Green }
        else { Write-Host 'Generated file changes:' -ForegroundColor Yellow; foreach ($line in $changed) { Write-Host "  $line" } }
        return [pscustomobject]@{
            Published = $false
            Mode      = 'Preview'
            Changes   = @($changed)
            Message   = if ($changed.Count -eq 0) { 'No generated file changes are needed.' } else { 'Generated file changes are shown for review; nothing was published.' }
        }
    }
    $publishPlan = if ($Commit) {
        [pscustomobject]@{
            Mode = 'Direct'; BranchName = $DefaultBranch; TargetBranch = $DefaultBranch
            CommitMessage = 'Apply alm-config.psd1 settings for all configured branches'; PullRequestTitle = ''; PullRequestDescription = ''
        }
    }
    else {
        [pscustomobject]@{
            Mode = 'Direct'; BranchName = $DefaultBranch; TargetBranch = $DefaultBranch
            CommitMessage = 'Apply alm-config.psd1 settings for all configured branches'; PullRequestTitle = ''; PullRequestDescription = ''
        }
    }
    return Publish-GitLabRepoChange -RepositoryPath $CloneRoot -ProjectPath $ProjectPath -BranchName $publishPlan.BranchName -TargetBranch $publishPlan.TargetBranch -CommitMessage $publishPlan.CommitMessage -PullRequestTitle ([string]$publishPlan.PullRequestTitle) -PullRequestDescription ([string]$publishPlan.PullRequestDescription) -Mode $publishPlan.Mode
}

function Invoke-GitLabGuidedSetup {
    <#
    .SYNOPSIS
        Runs the interactive GitLab setup wizard for one application project.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$CloneRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][string]$TenantId = '',
        [Parameter()][string]$SharedRepository = '',
        [Parameter()][string]$SharedRef = '',
        [Parameter()][switch]$PreviewOnly,
        [Parameter()][switch]$Commit
    )

    $state = Get-GitLabSetupState -RepoRoot $CloneRoot
    if ([string]::IsNullOrWhiteSpace($state.SharedRepository)) { $state.SharedRepository = $SharedRepository }
    if ([string]::IsNullOrWhiteSpace($state.SharedRef)) { $state.SharedRef = $SharedRef }
    if ([string]::IsNullOrWhiteSpace($state.SharedRepository)) { $state.SharedRepository = 'ALM4Dataverse/ALM4Dataverse' }
    if ([string]::IsNullOrWhiteSpace($state.SharedRef)) { $state.SharedRef = 'main' }
    $helpRef = $state.SharedRef

    while ($true) {
        $branchSummary = if (@($state.BranchStates).Count -eq 0) { 'none' } else { @($state.BranchStates | ForEach-Object { $_.BranchName }) -join ', ' }
        $solutionCount = if ($state.SolutionResult) { @($state.SolutionResult.Solutions).Count } else { 0 }
        $items = @(
            "Configure branches and environments (branches: $branchSummary)"
            "Configure solutions ($solutionCount selected)"
            "Configure GitLab deployment strategy (promotion: $($state.PromotionMode); protected environments: $($state.UseProtectedEnvironments))"
            'Configure job runners'
            'Configure advanced settings'
            'Preview changes'
            'Apply changes'
            'Exit'
        )
        $selection = Select-FromMenu -Title "GitLab setup for $ProjectPath" -Items $items -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' -PromptGuidanceRef $helpRef
        if ($null -eq $selection -or $selection -eq 7) { return }
        switch ($selection) {
            0 {
                while ($true) {
                    $branchItems = @(@($state.BranchStates | ForEach-Object { "Edit branch '$($_.BranchName)'" })) + @('Add branch', 'Remove branch', 'Done')
                    $branchSelection = Select-FromMenu -Title 'Branches and environments' -Items $branchItems
                    if ($null -eq $branchSelection -or $branchSelection -eq $branchItems.Count - 1) { break }
                    if ($branchSelection -eq $branchItems.Count - 2) {
                        if (@($state.BranchStates).Count -eq 0) { continue }
                        $removeNames = @($state.BranchStates | ForEach-Object { $_.BranchName })
                        $removeIndex = Select-FromMenu -Title 'Remove branch' -Items $removeNames
                        if ($null -ne $removeIndex) {
                            $state.BranchStates = @($state.BranchStates | Where-Object { $_.BranchName -ne $removeNames[$removeIndex] })
                        }
                        continue
                    }
                    $existing = if ($branchSelection -lt @($state.BranchStates).Count) { $state.BranchStates[$branchSelection] } else { $null }
                    $branchName = Read-TextWithDefault -Prompt 'Branch name' -DefaultValue $(if ($existing) { $existing.BranchName } else { $DefaultBranch })
                    $devName = "Dev-$branchName"
                    $deployDefault = if ($existing) { @($existing.DeploymentEnvironments | ForEach-Object { $_.ShortName }) -join ', ' } else { 'TEST' }
                    $deployText = Read-TextWithDefault -Prompt 'Deployment environments in promotion order (comma-separated)' -DefaultValue $deployDefault -AllowEmpty
                    $deployNames = @($deployText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    $buildDefault = if ($existing -and $existing.BuildValidationEnabled) { "Build-$branchName" } else { '' }
                    $buildText = Read-TextWithDefault -Prompt 'BUILD validation environment name (blank for none)' -DefaultValue $buildDefault -AllowEmpty
                    $buildName = if ([string]::IsNullOrWhiteSpace($buildText)) { '' } else { "Build-$branchName" }
                    $scheduledDefault = if ($existing) { @($existing.DeploymentEnvironments | Where-Object { $_.ScheduledAnalysisEnabled } | ForEach-Object { $_.ShortName }) -join ', ' } else { '' }
                    $scheduledText = Read-TextWithDefault -Prompt 'Scheduled analysis environments (comma-separated subset; blank for none)' -DefaultValue $scheduledDefault -AllowEmpty
                    $scheduledNames = @($scheduledText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    $newState = [pscustomobject]@{
                        BranchName = $branchName
                        DevEnvironmentConfiguration = if ($devName) { [pscustomobject]@{ ShortName = $devName; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' } } else { $null }
                        DeploymentEnvironments = @($deployNames | ForEach-Object { [pscustomobject]@{ ShortName = $_; ScheduledAnalysisEnabled = ($scheduledNames -contains $_) } })
                        BuildValidationEnabled = -not [string]::IsNullOrWhiteSpace($buildName)
                        BuildValidationEnvironmentName = $buildName
                        BuildValidationEnvironmentConfiguration = if ($buildName) { [pscustomobject]@{ ShortName = $buildName; Url = ''; Credentials = $null; ServiceAccountUPN = ''; ServiceAccountBusinessUnit = '' } } else { $null }
                        BuildValidationBaselineRelease = ''
                    }
                    if ($existing) {
                        $index = [array]::IndexOf(@($state.BranchStates), $existing)
                        $state.BranchStates[$index] = $newState
                    }
                    else { $state.BranchStates = @($state.BranchStates) + @($newState) }
                    $configureCredentials = Read-YesNo -Prompt "Configure GitLab environment variables and credentials for branch '$branchName' now?" -DefaultNo
                    if ($configureCredentials) {
                        $environmentNames = @()
                        if ($devName) { $environmentNames += $devName }
                        $environmentNames += $deployNames
                        if ($buildName) { $environmentNames += $buildName }
                        foreach ($environmentName in @($environmentNames | Select-Object -Unique)) {
                            Set-GitLabEnvironmentCredentials -ProjectPath $ProjectPath -EnvironmentName $environmentName -BranchName $branchName -TenantId $TenantId -RequiresDataverse ([bool]$state.DataverseRequirement.RequiresDataverse) -ProtectEnvironment:($state.UseProtectedEnvironments)
                        }
                    }
                }
            }
            1 {
                $existingSolutions = if ($state.SolutionResult) { @($state.SolutionResult.Solutions) } else { @() }
                $defaultNames = @($existingSolutions | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') } | Where-Object { $_ }) -join ', '
                $namesText = Read-TextWithDefault -Prompt 'Solution unique names in dependency order (comma-separated)' -DefaultValue $defaultNames -AllowEmpty
                $names = @($namesText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                $solutions = [System.Collections.Generic.List[object]]::new()
                foreach ($name in $names) {
                    $existingSolution = @($existingSolutions | Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -ieq $name }) | Select-Object -First 1
                    if ($existingSolution) { $solutions.Add($existingSolution) }
                    else { $solutions.Add([ordered]@{ name = $name; deployUnmanaged = $false }) }
                }
                $state.SolutionResult = [pscustomobject]@{ Solutions = @($solutions.ToArray()) }
                $state.SolutionsChanged = $true
            }
            2 {
                $promotionIndex = Select-FromMenu -Title 'GitLab deployment promotion' -Items @('Manual jobs (when: manual)', 'Protected environment approval rules')
                $state.PromotionMode = if ($promotionIndex -eq 1) { 'environment-approval' } else { 'manual' }
                $state.UseProtectedEnvironments = Read-YesNo -Prompt 'Protect GitLab deployment environments?' -DefaultNo:(-not $state.UseProtectedEnvironments)
            }
            3 {
                $state.RunnerConfiguration = Invoke-SetupRunnerConfigurationEditor -Provider GitLab -InitialConfiguration $state.RunnerConfiguration -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef $helpRef
            }
            4 {
                $advancedItems = @(
                    'Runtime dependencies'
                    'Build and export tuning'
                    'Infrastructure modules'
                    'Static analysis'
                    'Warning suppressions and error-level warnings'
                    'Playwright UI tests'
                    'Deployment assurance'
                    'Environment value sources'
                    'Configuration settings'
                    'Deployment order'
                    'Dataverse requirement'
                    'Data configuration'
                    'Assets and hooks'
                    'Classic Power Pages sites'
                    'Back'
                )
                $advancedSelection = Select-FromMenu -Title 'Advanced settings' -Items $advancedItems
                if ($null -eq $advancedSelection -or $advancedSelection -eq $advancedItems.Count - 1) { continue }
                switch ($advancedSelection) {
                    0 {
                        $dependencyItems = @('PacCliVersion', 'NodeVersion', 'AzureCliVersion', 'BicepCliVersion', 'TerraformCliVersion', 'ScriptDependencies', 'NuGetDependencies')
                        $dependencyIndex = Select-FromMenu -Title 'Runtime dependency' -Items $dependencyItems
                        if ($null -ne $dependencyIndex) {
                            $state.RuntimeDependencies = Invoke-SetupRuntimeDependencyEditor -Item $dependencyItems[$dependencyIndex] -Configuration $state.RuntimeDependencies -Defaults $state.RuntimeDependencyDefaults -HelpRef $helpRef
                            $state.RuntimeDependenciesChanged = $true
                        }
                    }
                    1 {
                        $scopeItems = @('Version', 'Export', 'Build', 'Import')
                        $scopeIndex = Select-FromMenu -Title 'Build and export tuning scope' -Items $scopeItems
                        if ($null -ne $scopeIndex) {
                            $state.BuildExportTuning = Invoke-SetupBuildExportTuningEditor -Settings $state.BuildExportTuning -Scope $scopeItems[$scopeIndex] -HelpDocRelativePath 'docs/setup/build-export-tuning.md' -HelpRef $helpRef
                            $state.BuildExportTuningChanged = $true
                        }
                    }
                    2 {
                        $null = Invoke-SetupModuleEditor -Configuration $state.Modules -RepositoryRoot $CloneRoot -RepositoryBranch $DefaultBranch -HelpDocRelativePath 'docs/usage/adding-azure-resources.md' -HelpRef $helpRef
                        $state.ModulesChanged = $true
                    }
                    3 {
                        $result = Invoke-SetupStaticAnalysisEditor -InitialConfiguration $state.ConfigurationSettings['staticAnalysis'] -HelpRef $helpRef
                        if ($null -ne $result) {
                            $state.ConfigurationSettings['staticAnalysis'] = $result.Configuration
                        }
                    }
                    4 {
                        $suppressions = @(Get-SetupWarningSuppressionConfiguration -Config $state.Configuration)
                        $errors = @(Get-SetupWarningErrorConfiguration -Config $state.Configuration)
                        $result = Invoke-SetupWarningSuppressionEditor -InitialSuppressions $suppressions -InitialErrors $errors -HelpDocRelativePath 'docs/config/configuration-warnings.md' -HelpRef $helpRef
                        if ($result.Changed) {
                            $state.ConfigurationSettings['warningSuppressions'] = @($result.Suppressions)
                            $state.ConfigurationSettings['warningErrors'] = @($result.Errors)
                        }
                    }
                    5 {
                        $result = Invoke-SetupPlaywrightTestEditor -Configuration (ConvertTo-SetupPlaywrightConfigurationData -Configuration $state.Playwright) -RepositoryRoot $CloneRoot -BranchStates @($state.BranchStates) -HelpRef $helpRef
                        if ($result.Changed) { $state.Playwright = $result.Configuration; $state.PlaywrightChanged = $true }
                    }
                    6 {
                        $result = Invoke-SetupDeploymentAssuranceEditor -Configuration $state.Assurance -KnownEnvironments @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($state.BranchStates)) -HelpDocRelativePath 'docs/usage/deployment-assurance.md' -HelpRef $helpRef
                        if ($null -ne $result -and $result.Changed) { $state.Assurance = $result.Configuration; $state.AssuranceChanged = $true }
                    }
                    7 {
                        $state.ConfigurationSettings['environmentValueSources'] = Invoke-SetupEnvironmentValueSourceEditor -InitialSources $state.ConfigurationSettings['environmentValueSources'] -EnvironmentNames @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates @($state.BranchStates) | ForEach-Object { $_.ShortName }) -TenantId $TenantId -DefaultBranch $DefaultBranch -HelpRef $helpRef
                    }
                    8 {
                        $state.ConfigurationSettings = Invoke-SetupConfigurationSettingsEditor -InitialSettings $state.ConfigurationSettings -TenantId $TenantId -HelpDocRelativePath 'docs/setup/configuration-settings.md' -HelpRef $helpRef
                    }
                    9 {
                        $wizardState = [pscustomobject]@{
                            DataEntries = @($state.DataEntries); Modules = $state.Modules; SharePointPnp = [pscustomobject]@{ Sets = @() }
                            ClassicPowerPagesSites = @($state.ClassicPowerPagesSites); SolutionResult = $state.SolutionResult; Cmr = [pscustomobject]@{ Apps = @() }
                            AssetsAndHooks = $state.AssetsAndHooks
                        }
                        $result = Invoke-SetupDeploymentOrderEditor -WizardState $wizardState -RepositoryRoot $CloneRoot -HelpDocRelativePath 'docs/setup/deployment-ordering.md' -HelpRef $helpRef
                        if ($null -ne $result -and $result.AssetsAndHooksChanged) { $state.AssetsAndHooks = $result.AssetsAndHooks; $state.AssetsAndHooksChanged = $true }
                    }
                    10 {
                        $result = Invoke-SetupDataverseRequirementEditor -Configuration $state.DataverseRequirement -HelpDocRelativePath 'docs/setup/dataverse-requirement.md' -HelpRef $helpRef
                        if ($result.Changed) { $state.DataverseRequirement = $result.Configuration; $state.DataverseRequirementChanged = $true }
                    }
                    11 {
                        $result = Invoke-SetupDataConfigurationEditor -Entries @($state.DataEntries) -JobSettings $state.DataJobSettings -RepositoryRoot $CloneRoot -RepositoryBranch $DefaultBranch -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef $helpRef
                        if ($null -ne $result) {
                            if ($result.EntriesChanged) { $state.DataEntries = @($result.Entries); $state.DataEntriesChanged = $true }
                            if ($result.JobSettingsChanged) { $state.DataJobSettings = $result.JobSettings; $state.DataJobSettingsChanged = $true }
                        }
                    }
                    12 {
                        $result = Invoke-SetupDeploymentAssetAndHookEditor -RepositoryRoot $CloneRoot -Configuration $state.AssetsAndHooks -DataPath @($state.DataEntries | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'path') }) -RepositoryBranch $DefaultBranch -HelpDocRelativePath 'docs/usage/writing-hooks.md' -HelpRef $helpRef
                        if ($null -ne $result -and $result.Changed) { $state.AssetsAndHooks = $result.Configuration; $state.AssetsAndHooksChanged = $true }
                    }
                    13 {
                        $result = Invoke-SetupClassicPowerPagesSiteEditor -Site @($state.ClassicPowerPagesSites) -RepositoryRoot $CloneRoot -RepositoryBranch $DefaultBranch -HelpDocRelativePath 'docs/setup/classic-power-pages.md' -HelpRef $helpRef
                        if ($null -ne $result -and $result.Changed) { $state.ClassicPowerPagesSites = @($result.Site); $state.ClassicPowerPagesSitesChanged = $true }
                    }
                }
            }
            5 {
                if (@($state.BranchStates).Count -eq 0) { Write-Host 'Configure at least one branch before previewing.' -ForegroundColor Yellow; continue }
                $changes = @(Get-GitLabSetupArtifactsPreview -RepoRoot $CloneRoot -CopyRoot $CopyRoot -State $state)
                Write-Host "Preview: $($changes.Count) file(s) would change." -ForegroundColor Cyan
                foreach ($change in $changes) { Write-Host "  $($change.Status): $($change.Path)" }
            }
            6 {
                if (@($state.BranchStates).Count -eq 0) { Write-Host 'Configure at least one branch before applying.' -ForegroundColor Yellow; continue }
                $branchDefinitions = @(foreach ($branchState in @($state.BranchStates)) {
                        [pscustomobject]@{
                            BranchName = $branchState.BranchName
                            DevEnvironmentName = if ($branchState.DevEnvironmentConfiguration) { $branchState.DevEnvironmentConfiguration.ShortName } else { '' }
                            DeploymentEnvironments = @($branchState.DeploymentEnvironments)
                            BuildValidationEnabled = [bool]$branchState.BuildValidationEnabled
                            BuildValidationEnvironmentName = [string]$branchState.BuildValidationEnvironmentName
                        }
                    })
                $providerOptions = @{ GitLabDeploymentPromotionMode = $state.PromotionMode; GitLabUseProtectedEnvironments = $state.UseProtectedEnvironments }
                $configurationSettings = [ordered]@{}
                foreach ($key in $state.ConfigurationSettings.Keys) { $configurationSettings[[string]$key] = $state.ConfigurationSettings[$key] }
                if ($state.DataverseRequirementChanged) { $configurationSettings['requiresDataverse'] = [bool]$state.DataverseRequirement.RequiresDataverse }
                if ($state.PlaywrightChanged) { $configurationSettings['playwright'] = ConvertTo-SetupPlaywrightConfigurationData -Configuration $state.Playwright }
                if ($state.AssuranceChanged) { $configurationSettings['deploymentAssurance'] = @{ preflight = [bool]$state.Assurance.Preflight; verification = [bool]$state.Assurance.Verification; backup = @{ environments = @($state.Assurance.BackupEnvironments) } } }
                Invoke-GitLabSetupArtifactGeneration -RepoRoot $CloneRoot -CopyRoot $CopyRoot -SharedRepository $state.SharedRepository -SharedRef $state.SharedRef -BranchDefinitions $branchDefinitions -PromotionMode $state.PromotionMode -UseProtectedEnvironments $state.UseProtectedEnvironments -RequiresDataverse ([bool]$state.DataverseRequirement.RequiresDataverse) -Playwright $state.Playwright -DefaultBranch $DefaultBranch -RunnerConfiguration $state.RunnerConfiguration -Solutions $(if ($state.SolutionsChanged -and $state.SolutionResult) { @($state.SolutionResult.Solutions) } else { $null }) -Data $(if ($state.DataEntriesChanged) { @($state.DataEntries) } else { $null }) -DataJobSettings $(if ($state.DataJobSettingsChanged) { $state.DataJobSettings } else { $null }) -AssetsAndHooks $(if ($state.AssetsAndHooksChanged) { $state.AssetsAndHooks } else { $null }) -ClassicPowerPagesSites $(if ($state.ClassicPowerPagesSitesChanged) { @($state.ClassicPowerPagesSites) } else { $null }) -BuildValidationEnabled (@($state.BranchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0) -RuntimeDependencies $(if ($state.RuntimeDependenciesChanged) { $state.RuntimeDependencies } else { $null }) -RuntimeDependencyDefaults $state.RuntimeDependencyDefaults -BuildExportTuning $(if ($state.BuildExportTuningChanged) { $state.BuildExportTuning } else { $null }) -Modules $(if ($state.ModulesChanged) { $state.Modules } else { $null }) -ProviderOptions $providerOptions -ConfigurationSettings $configurationSettings
                $publishPlan = Get-SetupSingleBranchPublishPlan -ProviderName 'GitLab' -RepositoryName $ProjectPath -DefaultBranch $DefaultBranch -BranchStates @($state.BranchStates) -DefaultCommitMessage 'Configure ALM4Dataverse for GitLab CI' -DefaultPullRequestDescription 'Generated by ALM4Dataverse setup.' -DocRelativePath 'docs/setup/automated-setup.md' -Ref $state.SharedRef
                if ($Commit) {
                    $publishPlan = [pscustomobject]@{ Mode = 'Direct'; BranchName = $DefaultBranch; TargetBranch = $DefaultBranch; CommitMessage = 'Configure ALM4Dataverse for GitLab CI'; PullRequestTitle = ''; PullRequestDescription = '' }
                }
                $result = Publish-GitLabRepoChange -RepositoryPath $CloneRoot -ProjectPath $ProjectPath -BranchName $publishPlan.BranchName -TargetBranch $publishPlan.TargetBranch -CommitMessage $publishPlan.CommitMessage -PullRequestTitle ([string]$publishPlan.PullRequestTitle) -PullRequestDescription ([string]$publishPlan.PullRequestDescription) -Mode $publishPlan.Mode -NoPush:$PreviewOnly
                Write-Host $result.Message -ForegroundColor Green
                if (-not $PreviewOnly) { return }
            }
        }
    }
}
