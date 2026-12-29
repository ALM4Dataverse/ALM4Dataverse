function ConvertTo-AzDoRepositoryResourceRef {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Ref
    )

    $refValue = $Ref.Trim()
    if ([string]::IsNullOrWhiteSpace($refValue)) {
        throw 'The Azure DevOps shared repository ref cannot be empty.'
    }
    if ($refValue -match '^refs/(heads|tags)/') {
        return $refValue
    }
    if ($refValue -match '^refs/') {
        throw 'The Azure DevOps shared repository ref must be a branch, tag or commit.'
    }
    if ($refValue -match '^[0-9a-f]{40}$') {
        return $refValue
    }

    return "refs/heads/$refValue"
}

function ConvertTo-AzDoRepositoryCheckoutRef {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Ref
    )

    $resourceRef = ConvertTo-AzDoRepositoryResourceRef -Ref $Ref
    if ($resourceRef -match '^refs/heads/(.+)$') {
        return "refs/remotes/origin/$($Matches[1])"
    }

    return $resourceRef
}

function Get-AzDoSharedRuntimeDependencyDefaults {
    <#
    .SYNOPSIS
        Reads shared runtime defaults from the selected Azure Repos repository and reference.
    .DESCRIPTION
        Uses the Git Items API because the template source can be a local setup checkout at
        another version. An empty repository uses the source that Apply will seed it from.
        A GitHub shared source has no Azure Repos copy, so its checked-out clone is read.
    .PARAMETER RepositoryState
        Selected shared repository state, including its current Ref and template CopyRoot.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete shared defaults set as one value.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Used by the nested content reader.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Used by the nested content reader.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$AccessToken
    )

    $repositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState['Repository'] -PropertyName 'Id')
    $ref = [string]$RepositoryState['Ref']
    $isGitHubSource = [string]$RepositoryState['SourceProvider'] -eq 'GitHub'
    if ([string]::IsNullOrWhiteSpace($ref) -or (-not $isGitHubSource -and [string]::IsNullOrWhiteSpace($repositoryId))) {
        return Get-SetupSharedRuntimeDependencyDefaults
    }

    $updateKind = [string]$RepositoryState['UpdateKind']
    $copyRoot = [string]$RepositoryState['CopyRoot']
    $cacheKey = @('azdo', $OrganizationName, $repositoryId, $ref, $updateKind, $RepositoryState['PendingUpdate'], $RepositoryState['Reference'], $copyRoot) -join '|'
    return Get-SetupSharedRuntimeDependencyDefaults -Source "'$($RepositoryState['Name'])' at '$ref'" -CacheKey $cacheKey -ReadContent {
        if ($isGitHubSource) {
            return Get-SetupTemplateSourceDefaultsContent -TemplateRoot (Split-Path -Parent $copyRoot)
        }
        if ($updateKind -eq 'Seed') {
            return Get-SetupTemplateSourceDefaultsContent -TemplateRoot (Split-Path -Parent $copyRoot) -Reference ([string]$RepositoryState['Reference'])
        }

        $resourceRef = ConvertTo-AzDoRepositoryResourceRef -Ref $ref
        $versionType = if ($resourceRef -like 'refs/heads/*') { 'branch' } elseif ($resourceRef -like 'refs/tags/*') { 'tag' } else { 'commit' }
        $version = $resourceRef -replace '^refs/(heads|tags)/', ''
        $uri = "https://dev.azure.com/$([uri]::EscapeDataString($OrganizationName))/$([uri]::EscapeDataString($ProjectName))/_apis/git/repositories/$([uri]::EscapeDataString($repositoryId))/items" +
            "?path=/alm-config-defaults.psd1&includeContent=true&`$format=json&versionDescriptor.versionType=$versionType&versionDescriptor.version=$([uri]::EscapeDataString($version))&api-version=7.1"
        $item = Invoke-RestMethod -Uri $uri -Headers @{ Authorization = "Bearer $AccessToken" }
        return [string](Get-OptionalObjectPropertyValue -InputObject $item -PropertyName 'content')
    }
}

function Get-DataverseSolutionsSelection {
    <#
    .SYNOPSIS
    Selects a DEV environment and an ordered list of its visible unmanaged user solutions.
    .OUTPUTS
    System.Management.Automation.PSCustomObject. Solutions (name/deployUnmanaged entries)
    and EnvironmentUrl; EnvironmentFriendlyName is present on selection-completion paths.
    .NOTES
    Existing config seeds only solutions still discoverable. UseConfiguredEnvironment
    bypasses interactive discovery for a branch DEV URL. DiscoveryOnly returns the
    eligible list and connection without opening the picker; AvailableSolutions and
    DiscoveredConnection reuse that discovery for selection. An empty selection is a
    valid empty Solutions list; environment cancellation and connection failures throw.
    InitialSolutionName opens one selected solution's move, remove and advanced settings
    actions; RepositoryRoot enables Code App validation in those settings.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][string]$ExistingConfigPath,
        [Parameter()][string]$ExistingEnvironmentUrl,
        [Parameter()][AllowNull()][object]$ExistingEnvironmentConfiguration,
        [Parameter()][switch]$UseConfiguredEnvironment,
        [Parameter()][switch]$DiscoveryOnly,
        [Parameter()][AllowEmptyCollection()][object[]]$AvailableSolutions,
        [Parameter()][AllowNull()][object]$DiscoveredConnection,
        [Parameter()][ValidateSet('', 'Add')][string]$InitialAction = '',
        [Parameter()][string]$InitialSolutionName,
        [Parameter()][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    if ([string]::IsNullOrWhiteSpace($ExistingEnvironmentUrl) -and $null -ne $ExistingEnvironmentConfiguration) {
        $ExistingEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingEnvironmentConfiguration -PropertyName 'Url')
    }

    try {
        if ($UseConfiguredEnvironment) {
            $configuredEnvironmentUrl = $ExistingEnvironmentUrl
            if ([string]::IsNullOrWhiteSpace($configuredEnvironmentUrl)) {
                $configuredEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingEnvironmentConfiguration -PropertyName 'Url')
            }
            if ([string]::IsNullOrWhiteSpace($configuredEnvironmentUrl)) {
                $endpoints = Get-OptionalObjectPropertyValue -InputObject $ExistingEnvironmentConfiguration -PropertyName 'Endpoints'
                $configuredEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $endpoints -PropertyName 'WebApplication')
            }
            if ([string]::IsNullOrWhiteSpace($configuredEnvironmentUrl)) {
                throw 'The configured DEV environment has no URL.'
            }

            $devEnvUrl = ConvertTo-NormalizedEnvironmentUrl -Url $configuredEnvironmentUrl
            $friendlyName = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingEnvironmentConfiguration -PropertyName 'FriendlyName')
            if ([string]::IsNullOrWhiteSpace($friendlyName)) {
                $friendlyName = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingEnvironmentConfiguration -PropertyName 'ShortName')
            }
            if ([string]::IsNullOrWhiteSpace($friendlyName)) {
                $friendlyName = $devEnvUrl
            }
            $selectedEnv = [pscustomobject]@{
                FriendlyName = $friendlyName
                Endpoints = @{ WebApplication = $devEnvUrl }
                UseExistingConfiguration = $true
            }
        }
        else {
            $selectedEnv = Select-DataverseEnvironment `
                -Prompt "Select your DEV environment" `
                -PreferredUrl $ExistingEnvironmentUrl `
                -PromptGuidanceLines @(
                    'Choose the DEV Dataverse environment used to discover unmanaged solutions for alm-config.psd1.',
                    'Pick the environment that represents the source-controlled customization baseline.',
                    'This environment supplies the solution list used by the selected branch.',
                    'Solutions are stored in dependency order in alm-config.psd1.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#3-choose-solutions' `
                -PromptGuidanceRef $ALM4DataverseRef
            if (-not $selectedEnv) {
                throw "No environment selected."
            }

            $devEnvUrl = ConvertTo-NormalizedEnvironmentUrl -Url $selectedEnv.Endpoints["WebApplication"]
        }
        Write-Host "Selected environment: $($selectedEnv.FriendlyName) ($devEnvUrl)" -ForegroundColor Cyan

        Write-Host 'Authenticating to the selected DEV environment...' -ForegroundColor DarkGray
        $connection = $DiscoveredConnection
        if ($null -eq $connection) {
            $devAccessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $devEnvUrl
            $connection = Invoke-WithSpectreStatus -Status 'Connecting to the selected DEV environment...' -ScriptBlock {
                Get-DataverseConnection -Url $devEnvUrl -AccessToken $devAccessTokenCallback
            }
        }

        if (-not $connection) {
            throw "Failed to connect to Dataverse environment."
        }

        Write-Host "Connected to environment: $($connection.ConnectedOrgFriendlyName)"

        if ($PSBoundParameters.ContainsKey('AvailableSolutions')) {
            $userSolutions = @($AvailableSolutions)
        }
        else {
            $allSolutions = Invoke-WithSpectreStatus -Status 'Retrieving unmanaged solutions from Dataverse...' -ScriptBlock {
                Get-DataverseRecord -Connection $connection -TableName 'solution' -Columns @('solutionid', 'uniquename', 'friendlyname', 'version', 'ismanaged', 'description') -FilterValues @{
                    'isvisible' = $true
                    'ismanaged' = $false
                }
            }

            $userSolutions = @($allSolutions | Where-Object {
                $_.uniquename -notmatch '^(Default|Active|Basic|msdyn_|ms|MicrosoftFlow|PowerPlatform)' -and
                $_.uniquename -ne 'System'
            } | Sort-Object friendlyname)
        }

        if ($DiscoveryOnly) {
            return [pscustomobject]@{
                HasEligibleSolutions = ($userSolutions.Count -gt 0)
                AvailableSolutions = @($userSolutions)
                Connection = $connection
                EnvironmentUrl = $devEnvUrl
                EnvironmentFriendlyName = $selectedEnv.FriendlyName
            }
        }

        if ($userSolutions.Count -eq 0) {
            Write-Host "No user-created solutions found in the environment." -ForegroundColor Yellow
            return [pscustomobject]@{
                HasEligibleSolutions = $false
                Solutions = @()
                SolutionRecords = @()
                EnvironmentUrl = $devEnvUrl
                EnvironmentFriendlyName = $selectedEnv.FriendlyName
            }
        }

        $selectedSolutions = @()
        $solutionSettings = @{}

        if ($ExistingConfigPath -and (Test-Path -LiteralPath $ExistingConfigPath)) {
            try {
                $existingConfig = Import-PowerShellDataFile -Path $ExistingConfigPath
                foreach ($existing in @($existingConfig.solutions)) {
                    if ($null -eq $existing) { continue }
                    $existingName = [string](Get-OptionalObjectPropertyValue -InputObject $existing -PropertyName 'name')
                    if (-not [string]::IsNullOrWhiteSpace($existingName) -and -not $solutionSettings.Contains($existingName)) {
                        $solutionSettings[$existingName] = Copy-SetupDataValue -Value $existing
                    }
                    $match = $userSolutions | Where-Object { $_.uniquename -eq $existingName } | Select-Object -First 1
                    if ($match) {
                        $selectedSolutions += $match
                    }
                }
            }
            catch {
                Write-Warning "Failed to read existing alm-config.psd1 defaults: $($_.Exception.Message)"
            }
        }

        if ($selectedSolutions.Count -gt 0) {
            Write-Host "Pre-selected $($selectedSolutions.Count) solution(s) from existing configuration." -ForegroundColor Green
            Start-Sleep -Seconds 2
        }


        $selectedSolutions = @(Select-OrderedSolution `
                -AvailableSolutions $userSolutions `
                -InitiallySelectedSolutions $selectedSolutions `
                -InitialAction $InitialAction `
                -InitialSolutionName $InitialSolutionName `
                -SolutionSettings $solutionSettings `
                -RepositoryRoot $RepositoryRoot `
                -Suppressions $Suppressions `
                -HelpRef $ALM4DataverseRef)

        if ($selectedSolutions.Count -eq 0) {
            Write-Host "No solutions selected." -ForegroundColor Yellow
            return [pscustomobject]@{
                HasEligibleSolutions = $true
                Solutions = @()
                SolutionRecords = @()
                RuntimeValueRequirements = @()
                EnvironmentUrl = $devEnvUrl
                EnvironmentFriendlyName = $selectedEnv.FriendlyName
            }
        }

        Write-Host "Final selection:"
        foreach ($sol in $selectedSolutions) {
            Write-Host "  - $(Get-SetupSolutionLabel -Solution $sol)"
        }

        $runtimeValueRequirements = @(Get-SetupDataverseRuntimeValueRequirement `
                -Connection $connection `
                -SolutionRecords $selectedSolutions)

        # Convert to the format needed for alm-config.psd1, retaining settings the
        # action menu edited and the transient IDs used by component discovery.
        $configSolutions = @(ConvertTo-SetupSolutionConfigEntry `
                -SelectedSolutions $selectedSolutions `
                -ExistingSolutions @($solutionSettings.Values))

        return [pscustomobject]@{
            HasEligibleSolutions = $true
            Solutions = $configSolutions
            SolutionRecords = @($selectedSolutions)
            RuntimeValueRequirements = $runtimeValueRequirements
            EnvironmentUrl = $devEnvUrl
            EnvironmentFriendlyName = $selectedEnv.FriendlyName
        }

    }
    catch {
        Write-Host "Error retrieving solutions from Dataverse: $($_.Exception.Message)" -ForegroundColor Red
        throw
    }
}

function Update-AlmConfigInWorkingTree {
    # Null Solutions preserves the list (discovery skipped); an empty array clears it.
    # An empty array for Data clears it, while null preserves it. A non-null
    # DataJobSettings writes dataJobs.maxParallel and removes a reset key while
    # preserving other scheduler settings. solutionCheck.enabled tracks BUILD validation
    # unless SolutionCheckerSettings is supplied, in which case the reviewed global
    # checker settings, including enabled, win. A non-null RuntimeDependencies writes
    # explicit versions and removes reset keys. BuildExportTuning writes changed build,
    # export and deployment overrides and removes reset keys. When the generated data is
    # equivalent, the original text is restored so a no-op run stays byte-identical.
    # Returns whether any helper changed the file, or false under WhatIf; shared helpers
    # preserve unrelated configuration.
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][array]$Solutions,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][AllowNull()][AllowEmptyCollection()][array]$ClassicPowerPagesSites,
        [Parameter(Mandatory)][bool]$BuildValidationEnabled,
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter()][System.Collections.IDictionary]$SetupSettings,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionCheckerSettings,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencies,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencyDefaults,
        [Parameter()][AllowNull()]$DataJobSettings,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][pscustomobject]$Modules
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update ALM configuration')) { return $false }

    $configPath = Join-Path $RepoRoot 'alm-config.psd1'
    $templatePath = if ($script:SetupRepositoryRoot) { Join-Path $script:SetupRepositoryRoot 'copy-to-your-repo\alm-config.psd1' } else { $null }
    $originalConfigContent = if (Test-Path -LiteralPath $configPath -PathType Leaf) {
        [System.IO.File]::ReadAllText($configPath)
    }
    else {
        $null
    }
    $originalConfigBytes = if (Test-Path -LiteralPath $configPath -PathType Leaf) {
        [System.IO.File]::ReadAllBytes($configPath)
    }
    else {
        $null
    }
    $solutionsChanged = $false
    $dataJobsChanged = $false
    if ($null -ne $Solutions) {
        $solutionsChanged = Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @($Solutions) -CreateIfMissing -TemplatePath $templatePath
    }
    else {
        Write-Host 'Skipping solution list updates in alm-config.psd1 because solution selection was not run.' -ForegroundColor Yellow
    }
    if ($null -ne $Data) {
        [void](Set-AlmConfigDataInFile -ConfigPath $configPath -Data @($Data) -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $DataJobSettings) {
        $dataJobsChanged = Set-AlmConfigDataJobSettingsInFile -ConfigPath $configPath -Settings $DataJobSettings -CreateIfMissing -TemplatePath $templatePath
    }
    if ($null -ne $AssetsAndHooks) {
        [void](Set-AlmDeploymentAssetsAndHooksInFile -ConfigPath $configPath -Configuration $AssetsAndHooks -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $ClassicPowerPagesSites) {
        [void](Set-AlmClassicPowerPagesSitesInFile -ConfigPath $configPath -Site @($ClassicPowerPagesSites) -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($SetupSettings) {
        [void](Set-AlmConfigSetupSettingsInFile -ConfigPath $configPath -Settings $SetupSettings -CreateIfMissing -TemplatePath $templatePath)
    }
    if ($null -ne $RuntimeDependencies) {
        [void](Set-AlmConfigRuntimeDependenciesInFile `
                -ConfigPath $configPath `
                -Configuration $RuntimeDependencies `
                -Defaults $RuntimeDependencyDefaults `
                -CreateIfMissing `
                -TemplatePath $templatePath)
    }
    $tuningChanged = $false
    if ($null -ne $BuildExportTuning) {
        $tuningChanged = Set-AlmConfigBuildExportTuningInFile -ConfigPath $configPath -Settings $BuildExportTuning -CreateIfMissing -TemplatePath $templatePath
    }
    if ($null -ne $Modules) {
        [void](Set-AlmConfigModulesInFile -ConfigPath $configPath -Configuration $Modules -CreateIfMissing -TemplatePath $templatePath)
    }
    # Apply the BUILD-validation default first, then let an explicitly reviewed
    # checker configuration replace the whole global block so its enabled value wins.
    $solutionCheckChanged = Set-AlmConfigSolutionCheckEnabledInFile -ConfigPath $configPath -Enabled $BuildValidationEnabled -CreateIfMissing -TemplatePath $templatePath
    if ($null -ne $SolutionCheckerSettings) {
        $solutionCheckChanged = (Set-AlmConfigSolutionCheckerInFile -ConfigPath $configPath -Settings $SolutionCheckerSettings -CreateIfMissing -TemplatePath $templatePath) -or $solutionCheckChanged
    }
    $changed = ($solutionsChanged -or $solutionCheckChanged -or $dataJobsChanged -or $tuningChanged)
    if (Restore-SetupAlmConfigIfUnchanged -ConfigPath $configPath -OriginalContent $originalConfigContent -OriginalBytes $originalConfigBytes) {
        $changed = $false
        Write-Host 'alm-config.psd1 already describes the selected settings; its existing text was retained.' -ForegroundColor Green
    }
    elseif ($changed) {
        Write-Host 'Updated alm-config.psd1 in the working tree.' -ForegroundColor Green
    }
    else {
        Write-Host 'No changes to alm-config.psd1; solutions already configured.' -ForegroundColor Green
    }

    return $changed
}

function Update-AzDoBuildPipelineInWorkingTree {
    <#
    .SYNOPSIS
    Writes the shared build-template invocation as pipelines/BUILD.yml.
    .NOTES
    Creates the file when the repository has no existing BUILD caller. The generated
    CI trigger includes every branch. BuildValidationEnvironments maps each source
    branch to its validation environment; BuildEnvironmentName remains a compatibility
    input when no map is supplied. This is a whole-file replacement, not a merge of
    custom YAML, except that an existing template-level secretVariables parameter block
    is preserved and merged with selected solutions' sensitive runtime-value names.
    The generated file starts with a notice that direct edits are unsupported, points
    at alm-config.psd1 plus setup, and passes the current shared template version.
    WhatIf skips the write.
    #>
        [CmdletBinding(SupportsShouldProcess = $true)]
        [OutputType([bool])]
        param(
                [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
                [Parameter()][string]$SharedRepositoryRef = 'main',
                [Parameter(Mandatory)][AllowEmptyString()][string]$BuildEnvironmentName,
                [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
                [Parameter()][bool]$RequiresDataverse = $true,
                [Parameter()][System.Collections.IDictionary]$BuildValidationEnvironments = @{},
                [Parameter()][AllowEmptyCollection()][string[]]$DataverseRuntimeSecretNames = @()
        )

        if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update Azure DevOps BUILD pipeline')) { return $false }

        $buildPipelinePath = Join-Path $RepoRoot 'pipelines/BUILD.yml'

        $extensionLiteral = if ($UseAlm4DataverseExtension) { 'true' } else { 'false' }
        $requiresDataverseLiteral = if ($RequiresDataverse) { 'true' } else { 'false' }
        $escapedBuildEnvironmentName = ([string]$BuildEnvironmentName).Replace("'", "''")
        $escapedSharedRepositoryRef = (ConvertTo-AzDoRepositoryResourceRef -Ref $SharedRepositoryRef).Replace("'", "''")
        $templateVersion = Get-AlmSharedTemplateVersion
        $validationEnvironmentsJson = ConvertTo-Json -InputObject $BuildValidationEnvironments -Depth 5 -Compress
        $runnerJson = ConvertTo-Json -InputObject (Get-SetupEffectiveRunner -Provider azDO -Scope build -Configuration (Get-SetupActiveRunnerConfiguration)) -Depth 10 -Compress

        $secretVariableBlock = Get-AzDoCallerSecretVariableBlock `
            -Path $buildPipelinePath `
            -RequiredSecretVariableNames $DataverseRuntimeSecretNames
        if ($secretVariableBlock) { $secretVariableBlock = [Environment]::NewLine + $secretVariableBlock }

        $newContent = @"
# Setup generates this file from alm-config.psd1: direct edits are not supported.
# Change alm-config.psd1, commit it, and apply it again (the APPLY-CONFIG pipeline
# or setup-azdo.ps1 -ApplyConfig) to regenerate this pipeline.

trigger:
  branches:
    include:
    - '*'  # Support any branch name

resources:
  repositories:
  - repository: ALM4Dataverse
    type: git
    name: $SharedRepositoryName
    ref: '$escapedSharedRepositoryRef'

stages:
- template: pipelines/templates/build.yml@ALM4Dataverse
  parameters:
    useAlm4DataverseExtension: $extensionLiteral
    requiresDataverse: $requiresDataverseLiteral
    buildEnvironmentName: '$escapedBuildEnvironmentName'
    buildValidationEnvironments: $validationEnvironmentsJson
    runner: $runnerJson
    sharedTemplateVersion: '$templateVersion'$secretVariableBlock
"@

        $buildPipelineDirectory = Split-Path -Parent $buildPipelinePath
        if (-not (Test-Path -LiteralPath $buildPipelineDirectory)) {
            New-Item -ItemType Directory -Path $buildPipelineDirectory -Force | Out-Null
        }
        return Set-SetupGeneratedTextFile -Path $buildPipelinePath -Content $newContent.TrimStart("`r", "`n")
}

function Update-AzDoExportPipelineInWorkingTree {
    <#
    .SYNOPSIS
    Writes the shared export-template invocation as pipelines/EXPORT.yml.
    .NOTES
    Creates the file when the repository has no existing EXPORT caller. This is a
    whole-file replacement, not a merge of custom YAML, except that an existing
    template-level secretVariables parameter block is preserved and merged with
    selected solutions' sensitive runtime-value names. The generated file starts with
    a notice that direct edits are unsupported, points at alm-config.psd1 plus setup,
    and passes the current shared template version.
    WhatIf skips the write.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter()][string]$SharedRepositoryRef = 'main',
        [Parameter()][bool]$UseAlm4DataverseExtension = $true,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowEmptyCollection()][string[]]$DataverseRuntimeSecretNames = @()
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update Azure DevOps EXPORT pipeline')) { return $false }

    $exportPipelinePath = Join-Path $RepoRoot 'pipelines/EXPORT.yml'

    $extensionLiteral = if ($UseAlm4DataverseExtension) { 'true' } else { 'false' }
    $requiresDataverseLiteral = if ($RequiresDataverse) { 'true' } else { 'false' }
    $escapedSharedRepositoryRef = (ConvertTo-AzDoRepositoryResourceRef -Ref $SharedRepositoryRef).Replace("'", "''")
    $templateVersion = Get-AlmSharedTemplateVersion
    $runnerJson = ConvertTo-Json -InputObject (Get-SetupEffectiveRunner -Provider azDO -Scope export -Configuration (Get-SetupActiveRunnerConfiguration)) -Depth 10 -Compress

    $secretVariableBlock = Get-AzDoCallerSecretVariableBlock `
        -Path $exportPipelinePath `
        -RequiredSecretVariableNames $DataverseRuntimeSecretNames
    if ($secretVariableBlock) { $secretVariableBlock = [Environment]::NewLine + $secretVariableBlock }

    $newContent = @"
# Setup generates this file from alm-config.psd1: direct edits are not supported.
# Change alm-config.psd1, commit it, and apply it again (the APPLY-CONFIG pipeline
# or setup-azdo.ps1 -ApplyConfig) to regenerate this pipeline.

trigger: none # Run manually when you want to capture changes from dev
name: Export from Dev-`${{ variables['Build.SourceBranchName'] }}
appendCommitMessageToRunName: false

resources:
  repositories:
    - repository: ALM4Dataverse
      type: git
      name: $SharedRepositoryName
      ref: '$escapedSharedRepositoryRef'

parameters:
- name: commitMessage
  type: string
  displayName: 'Commit message for exported changes'

variables:
# Keep the variable group and Dev service connection named for the selected branch.
# This convention uses Build.SourceBranchName, not the complete refs/heads/... ref.
- group: Environment-Dev-`${{ variables['Build.SourceBranchName'] }}

stages:
- template: pipelines/templates/export.yml@ALM4Dataverse
  parameters:
    commitMessage: `${{ parameters.commitMessage }}
    useAlm4DataverseExtension: $extensionLiteral
    requiresDataverse: $requiresDataverseLiteral
    runner: $runnerJson
    sharedTemplateVersion: '$templateVersion'$secretVariableBlock
"@

    $exportPipelineDirectory = Split-Path -Parent $exportPipelinePath
    if (-not (Test-Path -LiteralPath $exportPipelineDirectory)) {
        New-Item -ItemType Directory -Path $exportPipelineDirectory -Force | Out-Null
    }
    return Set-SetupGeneratedTextFile -Path $exportPipelinePath -Content $newContent.TrimStart("`r", "`n")
}

function Update-AzDoImportPipelineInWorkingTree {
    <#
    .SYNOPSIS
    Writes the shared import-template invocation as pipelines/IMPORT.yml.
    .NOTES
    Creates the file when the repository has no existing IMPORT caller. This is a
    whole-file replacement, not a merge of custom YAML, except that an existing
    template-level secretVariables parameter block is preserved and merged with
    selected solutions' sensitive runtime-value names. The generated file starts with
    a notice that direct edits are unsupported, points at alm-config.psd1 plus setup,
    and passes the current shared template version.
    WhatIf skips the write.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter()][string]$SharedRepositoryRef = 'main',
        [Parameter()][bool]$UseAlm4DataverseExtension = $true,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowEmptyCollection()][string[]]$DataverseRuntimeSecretNames = @()
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update Azure DevOps IMPORT pipeline')) { return $false }

    $importPipelinePath = Join-Path $RepoRoot 'pipelines/IMPORT.yml'

    $extensionLiteral = if ($UseAlm4DataverseExtension) { 'true' } else { 'false' }
    $requiresDataverseLiteral = if ($RequiresDataverse) { 'true' } else { 'false' }
    $escapedSharedRepositoryRef = (ConvertTo-AzDoRepositoryResourceRef -Ref $SharedRepositoryRef).Replace("'", "''")
    $templateVersion = Get-AlmSharedTemplateVersion
    $runnerJson = ConvertTo-Json -InputObject (Get-SetupEffectiveRunner -Provider azDO -Scope import -Configuration (Get-SetupActiveRunnerConfiguration)) -Depth 10 -Compress

    $secretVariableBlock = Get-AzDoCallerSecretVariableBlock `
        -Path $importPipelinePath `
        -RequiredSecretVariableNames $DataverseRuntimeSecretNames
    if ($secretVariableBlock) { $secretVariableBlock = [Environment]::NewLine + $secretVariableBlock }

    $newContent = @"
# Setup generates this file from alm-config.psd1: direct edits are not supported.
# Change alm-config.psd1, commit it, and apply it again (the APPLY-CONFIG pipeline
# or setup-azdo.ps1 -ApplyConfig) to regenerate this pipeline.

trigger: none # Run manually when you want to import changes from source control

name: Import to Dev-`${{ variables['Build.SourceBranchName'] }}

resources:
  repositories:
    - repository: ALM4Dataverse
      type: git
      name: $SharedRepositoryName
      ref: '$escapedSharedRepositoryRef'

variables:
# Supplies branch-specific hook/settings values; the shared template chooses the
# matching Dev service connection and imports freshly built unmanaged packages.
- group: Environment-Dev-`${{ variables['Build.SourceBranchName'] }}

stages:
- template: pipelines/templates/import.yml@ALM4Dataverse
  parameters:
    useAlm4DataverseExtension: $extensionLiteral
    requiresDataverse: $requiresDataverseLiteral
    runner: $runnerJson
    sharedTemplateVersion: '$templateVersion'$secretVariableBlock
"@

    $importPipelineDirectory = Split-Path -Parent $importPipelinePath
    if (-not (Test-Path -LiteralPath $importPipelineDirectory)) {
        New-Item -ItemType Directory -Path $importPipelineDirectory -Force | Out-Null
    }
    return Set-SetupGeneratedTextFile -Path $importPipelinePath -Content $newContent.TrimStart("`r", "`n")
}

function Update-AzDoTestPipelineInWorkingTree {
    <#
    .SYNOPSIS
    Writes the manual DEV Playwright test pipeline as pipelines/TEST.yml.
    .DESCRIPTION
    Creates the pipeline only when UI tests are enabled, the DEV workflow is
    selected and account slots exist. The caller accepts a branch and optional
    Playwright grep expression, attaches Environment-Dev-<branch>, and passes only
    the configured test-account secret names to the shared template. Disabling the
    feature removes a file only when it carries the generated notice.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter()][string]$SharedRepositoryRef = 'main',
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright,
        [Parameter()][AllowEmptyString()][string]$DefaultBranch = 'main'
    )

    if (-not $PSCmdlet.ShouldProcess($RepoRoot, 'Update Azure DevOps TEST pipeline')) { return $false }

    $pipelinePath = Join-Path $RepoRoot 'pipelines/TEST.yml'
    $enabled = $null -ne $Playwright -and [bool](Get-OptionalObjectPropertyValue -InputObject $Playwright -PropertyName 'enabled') -and
        [bool](Get-OptionalObjectPropertyValue -InputObject $Playwright -PropertyName 'devWorkflow') -and
        @(Get-OptionalObjectPropertyValue -InputObject $Playwright -PropertyName 'accounts').Count -gt 0
    if (-not $enabled) {
        if (Test-Path -LiteralPath $pipelinePath -PathType Leaf) {
            $existing = [System.IO.File]::ReadAllText($pipelinePath)
            if ($existing -match 'Setup generates this file from alm-config\.psd1') {
                Remove-Item -LiteralPath $pipelinePath -Force
                Write-Host "Removed generated TEST pipeline '$pipelinePath' because Playwright UI tests are not enabled." -ForegroundColor Yellow
            }
        }
        return $true
    }

    $escapedSharedRepositoryRef = (ConvertTo-AzDoRepositoryResourceRef -Ref $SharedRepositoryRef).Replace("'", "''")
    $templateVersion = Get-AlmSharedTemplateVersion
    $runnerJson = ConvertTo-Json -InputObject (Get-SetupEffectiveRunner -Provider azDO -Scope export -Configuration (Get-SetupActiveRunnerConfiguration)) -Depth 10 -Compress
    $defaultBranchValue = if ([string]::IsNullOrWhiteSpace($DefaultBranch)) { 'main' } else { $DefaultBranch.Replace("'", "''") }
    $secretLines = @(
        foreach ($secretName in @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration $Playwright)) {
            "    - $secretName"
        }
    )
    $secretBlock = if ($secretLines.Count -gt 0) {
        "`n    testSecretVariables:`n" + ($secretLines -join "`n")
    }
    else {
        ''
    }

    $newContent = @"
# Setup generates this file from alm-config.psd1: direct edits are not supported.
# Change the playwright settings, commit them, and apply again to regenerate this pipeline.

trigger: none # Run manually against a development environment without exporting

parameters:
- name: branch
  type: string
  default: '$defaultBranchValue'
- name: testFilter
  type: string
  default: ''

resources:
  repositories:
    - repository: ALM4Dataverse
      type: git
      name: $SharedRepositoryName
      ref: '$escapedSharedRepositoryRef'

variables:
- group: Environment-Dev-`${{ parameters.branch }}

stages:
- template: pipelines/templates/test.yml@ALM4Dataverse
  parameters:
    branch: `${{ parameters.branch }}
    testFilter: `${{ parameters.testFilter }}
    runner: $runnerJson
    sharedTemplateVersion: '$templateVersion'$secretBlock
"@

    $pipelineDirectory = Split-Path -Parent $pipelinePath
    if (-not (Test-Path -LiteralPath $pipelineDirectory)) {
        New-Item -ItemType Directory -Path $pipelineDirectory -Force | Out-Null
    }
    Set-Content -LiteralPath $pipelinePath -Value $newContent.TrimStart("`r", "`n") -NoNewline
    Write-Host "Updated TEST pipeline '$pipelinePath'." -ForegroundColor Green
    return $true
}

function Initialize-DataverseApplicationUser {
    # Ensure an app-ID systemuser and its root-business-unit administrator/customizer roles.
    # Uses interactive tenant-scoped tokens, not the app's credentials; missing root BU,
    # roles or connection throws. Existing user/role associations are retained.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter(Mandatory)][string]$ApplicationId,
        [Parameter(Mandatory)][string]$TenantId
    )

    Write-Host "Ensuring application user '$ApplicationId' exists in '$EnvironmentUrl'..." -ForegroundColor DarkGray

    $accessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $EnvironmentUrl -TenantId $TenantId
    $conn = Get-DataverseConnection -Url $EnvironmentUrl -AccessToken $accessTokenCallback

    if (-not $conn) {
        throw "Failed to connect to Dataverse."
    }

    # 1. Get Root Business Unit
    $rootBu = Get-DataverseRecord -Connection $conn -TableName "businessunit" -FilterValues @{ parentbusinessunitid = $null } -Columns "businessunitid" | Select-Object -First 1
    if (-not $rootBu) { throw "Could not find root business unit." }
    $rootBuId = $rootBu.businessunitid

    # Role IDs are business-unit-specific, so resolve both roles from the root BU.
    $roles = @(
        foreach ($roleName in @('System Administrator', 'System Customizer')) {
            $role = Get-DataverseRecord -Connection $conn -TableName "role" -FilterValues @{ name = $roleName; businessunitid = $rootBuId } -Columns "roleid" | Select-Object -First 1
            if (-not $role) { throw "Could not find '$roleName' role in root business unit." }
            [pscustomobject]@{ Name = $roleName; Id = $role.roleid }
        }
    )

    # 3. Check/Create System User
    $user = Get-DataverseRecord -Connection $conn -TableName "systemuser" -FilterValues @{ applicationid = $ApplicationId } -Columns "systemuserid" | Select-Object -First 1
    $userId = $null

    if ($user) {
        Write-Host "User already exists. ID: $($user.systemuserid)"
        $userId = $user.systemuserid
    }
    else {
        Write-Host "Creating application user..."
        $userAttributes = @{
            "applicationid" = $ApplicationId
            "businessunitid" = $rootBuId
        }
        $createdUser = $userAttributes | Set-DataverseRecord -Connection $conn -TableName "systemuser" -CreateOnly -PassThru
        $userId = $createdUser.Id
        Write-Host "User created. ID: $userId"
    }

    # 4. Associate User with each role.
    foreach ($role in $roles) {
        $existingAssociation = Get-DataverseRecord -Connection $conn -TableName "systemuserroles" -FilterValues @{ systemuserid = $userId; roleid = $role.Id } -Top 1
        if (-not $existingAssociation) {
            Write-Host "Associating user with '$($role.Name)' role..."
            @{
                systemuserid = $userId
                roleid = $role.Id
            } | Set-DataverseRecord -Connection $conn -TableName "systemuserroles" -CreateOnly
            Write-Host "Association successful."
        }
        else {
            Write-Host "User is already associated with '$($role.Name)' role."
        }
    }
}

function Initialize-DataverseServiceAccountUser {
    # Resolve the service account's target business unit (empty means root), find or
    # create the UPN systemuser there, move an existing user to it when needed, and add
    # that business unit's System Administrator role when absent. This provisions
    # Dataverse records and roles, not an Entra account or license; missing or ambiguous
    # business units, roles, connection or write failures throw.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter(Mandatory)][string]$ServiceAccountUPN,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter()][AllowEmptyString()][string]$BusinessUnitName = ''
    )

    Write-Host "Ensuring service account '$ServiceAccountUPN' has System Administrator role in '$EnvironmentUrl'..." -ForegroundColor DarkGray

    $accessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $EnvironmentUrl -TenantId $TenantId
    $conn = Get-DataverseConnection -Url $EnvironmentUrl -AccessToken $accessTokenCallback

    if (-not $conn) {
        throw "Failed to connect to Dataverse."
    }

    $targetBusinessUnit = Resolve-SetupDataverseBusinessUnit -Connection $conn -BusinessUnitName $BusinessUnitName
    $targetBusinessUnitId = $targetBusinessUnit.Id

    # Role IDs are business-unit-specific, so resolve the role from the target BU.
    $roleName = "System Administrator"
    $role = Get-DataverseRecord -Connection $conn -TableName "role" -FilterValues @{ name = $roleName; businessunitid = $targetBusinessUnitId } -Columns "roleid" | Select-Object -First 1
    if (-not $role) { throw "Could not find '$roleName' role in $($targetBusinessUnit.DisplayName)." }
    $roleId = $role.roleid

    $user = Get-DataverseRecord -Connection $conn -TableName "systemuser" -FilterValues @{
        domainname = $ServiceAccountUPN
    } -Columns "systemuserid","fullname","businessunitid" | Select-Object -First 1

    $userId = $null
    if ($user) {
        $userId = $user.systemuserid
        Write-Host "Found service account user: $($user.fullname) (ID: $userId)"
        if (-not [string]::Equals((Get-SetupSecurityLookupId $user.businessunitid), [string]$targetBusinessUnitId, [System.StringComparison]::OrdinalIgnoreCase)) {
            Write-Host "Moving service account '$ServiceAccountUPN' to $($targetBusinessUnit.DisplayName)..."
            Move-SetupDataverseSystemUser -Connection $conn -UserId $userId -BusinessUnitId $targetBusinessUnitId
        }
    }
    else {
        Write-Host "Service account user '$ServiceAccountUPN' not found. Creating..."
        $userAttributes = @{
            "domainname" = $ServiceAccountUPN
            "businessunitid" = $targetBusinessUnitId
            "internalemailaddress" = $ServiceAccountUPN
            "firstname" = "Service"
            "lastname" = "Account"
        }
        $createdUser = $userAttributes | Set-DataverseRecord -Connection $conn -TableName "systemuser" -CreateOnly -PassThru
        $userId = $createdUser.Id
        Write-Host "Service account user created. ID: $userId"
    }

    $existingAssociation = Get-DataverseRecord -Connection $conn -TableName "systemuserroles" -FilterValues @{ systemuserid = $userId; roleid = $roleId } -Top 1
    if (-not $existingAssociation) {
        Write-Host "Associating service account with '$roleName' role..."
        @{
            systemuserid = $userId
            roleid = $roleId
        } | Set-DataverseRecord -Connection $conn -TableName "systemuserroles" -CreateOnly
        Write-Host "Association successful."
    }
    else {
        Write-Host "Service account is already associated with '$roleName' role."
    }
}

function Get-ExistingEnvironmentsFromWorkingTree {
    [CmdletBinding()]
    [OutputType([string], [object[]])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$Branch
    )

    return @(Get-AzDoDeploymentEnvironmentNamesFromWorkingTree -RepoRoot $RepoRoot -Branch $Branch)
}

function Get-AzDoExistingEnvironmentServiceAccountUPN {
    # Best-effort discovery: missing groups/variables and lookup failures all yield null.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    try {
        $existingVarGroup = Get-AzDoVariableGroupByName -ProjectName $ProjectName -GroupName "Environment-$EnvironmentName" -ErrorAction SilentlyContinue
        if ($existingVarGroup -and $existingVarGroup.variables -and $existingVarGroup.variables.PSObject.Properties.Name -contains 'DataverseServiceAccountUPN') {
            return $existingVarGroup.variables.DataverseServiceAccountUPN.value
        }
    }
    catch {
        return $null
    }

    return $null
}

function Get-AzDoExistingEnvironmentPowerPlatformEnvironmentId {
    # Returns the stored Power Platform environment ID for Dataverse-independent
    # environments, or null when the variable group or variable is absent.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    try {
        $existingVarGroup = Get-AzDoVariableGroupByName -ProjectName $ProjectName -GroupName "Environment-$EnvironmentName" -ErrorAction SilentlyContinue
        if (
            $existingVarGroup -and
            $existingVarGroup.variables -and
            $existingVarGroup.variables.PSObject.Properties.Name -contains 'POWER_PLATFORM_ENVIRONMENT_ID'
        ) {
            return ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string]$existingVarGroup.variables.POWER_PLATFORM_ENVIRONMENT_ID.value)
        }
    }
    catch {
        return $null
    }

    return $null
}

function Get-AzDoExistingEnvironmentServiceAccountBusinessUnit {
    # A missing group or variable yields null, which callers treat as the root default.
    # Permission or transient lookup failures propagate so discovery never silently
    # replaces a configured named unit with root.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $existingVarGroup = Get-AzDoVariableGroupByName -ProjectName $ProjectName -GroupName "Environment-$EnvironmentName" -ErrorAction Stop
    if (
        $existingVarGroup -and
        $existingVarGroup.variables -and
        $existingVarGroup.variables.PSObject.Properties.Name -contains 'DataverseServiceAccountBusinessUnit'
    ) {
        return $existingVarGroup.variables.DataverseServiceAccountBusinessUnit.value
    }

    return $null
}

function Get-AzDoExistingEnvironmentState {
    <#
    .SYNOPSIS
    Reconstructs environment URL, ownership and credential metadata from existing Azure DevOps resources.
    .NOTES
    Returns null only when URL, credentials and service-account UPN are all unavailable;
    otherwise fields can be partial. Endpoint tenant overrides the supplied hint.
    Secret values are not read: HasExistingSecret marks the configured authentication
    scheme, while ClientSecret remains null for subsequent keep-or-rotate selection.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][string]$TenantId
    )

    $serviceAccountUPN = Get-AzDoExistingEnvironmentServiceAccountUPN -ProjectName $ProjectName -EnvironmentName $EnvironmentName
    $serviceAccountBusinessUnit = Get-AzDoExistingEnvironmentServiceAccountBusinessUnit -ProjectName $ProjectName -EnvironmentName $EnvironmentName
    $powerPlatformEnvironmentId = Get-AzDoExistingEnvironmentPowerPlatformEnvironmentId -ProjectName $ProjectName -EnvironmentName $EnvironmentName
    $endpoint = $null
    try {
        $endpoints = @(Get-VSTeamServiceEndpoint -ProjectName $ProjectName -ErrorAction Stop)
        $endpoint = $endpoints |
            Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -eq $EnvironmentName } |
            Select-Object -First 1
    }
    catch {
        if (Test-SetupResourceNotFound -ErrorRecord $_) {
            Write-Verbose "No service connection was found for '$EnvironmentName'."
        }
        elseif (Test-SetupPermissionDenied -ErrorRecord $_) {
            Write-Warning "Could not inspect service connection '$EnvironmentName' with the current Azure DevOps permissions. Existing connection credentials cannot be preselected; request service-connection read access or enter credentials manually."
        }
        else {
            throw
        }
    }

    $credentials = $null
    $environmentUrl = $null
    $friendlyName = $EnvironmentName
    if ($endpoint) {
        $environmentUrl = ConvertTo-NormalizedEnvironmentUrl -Url $endpoint.url
        $friendlyName = Resolve-DataverseEnvironmentFriendlyName -EnvironmentUrl $environmentUrl -FallbackName $EnvironmentName

        $applicationId = $null
        $resolvedTenantId = $TenantId
        if ($endpoint.authorization -and $endpoint.authorization.parameters) {
            if ($endpoint.authorization.parameters.PSObject.Properties.Name -contains 'applicationId') {
                $applicationId = $endpoint.authorization.parameters.applicationId
            }
            elseif ($endpoint.authorization.parameters.PSObject.Properties.Name -contains 'serviceprincipalid') {
                $applicationId = $endpoint.authorization.parameters.serviceprincipalid
            }

            if ($endpoint.authorization.parameters.PSObject.Properties.Name -contains 'tenantId' -and -not [string]::IsNullOrWhiteSpace($endpoint.authorization.parameters.tenantId)) {
                $resolvedTenantId = $endpoint.authorization.parameters.tenantId
            }
            elseif ($endpoint.authorization.parameters.PSObject.Properties.Name -contains 'tenantid' -and -not [string]::IsNullOrWhiteSpace($endpoint.authorization.parameters.tenantid)) {
                $resolvedTenantId = $endpoint.authorization.parameters.tenantid
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($applicationId)) {
            $application = Resolve-EntraIdApplicationByAppId -ApplicationId $applicationId -TenantId $resolvedTenantId
            $authType = if ($endpoint.authorization -and $endpoint.authorization.scheme -eq 'WorkloadIdentityFederation') { 'WIF' } else { 'Secret' }

            $credentials = [pscustomobject]@{
                Name                        = $(if ($application -and -not [string]::IsNullOrWhiteSpace($application.displayName)) { $application.displayName } else { "Existing-$EnvironmentName" })
                ApplicationId               = $applicationId
                ApplicationObjectId         = $(if ($application) { $application.id } else { $null })
                ClientSecret                = $null
                TenantId                    = $resolvedTenantId
                AuthType                    = $authType
                IsExistingServiceConnection = $true
                HasExistingSecret           = ($authType -eq 'Secret')
            }
        }
    }

    if (-not $credentials -and -not [string]::IsNullOrWhiteSpace($powerPlatformEnvironmentId)) {
        $varGroup = Get-AzDoVariableGroupByName -ProjectName $ProjectName -GroupName "Environment-$EnvironmentName" -ErrorAction SilentlyContinue
        $variableNames = if ($varGroup -and $varGroup.variables) { @($varGroup.variables.PSObject.Properties.Name) } else { @() }
        $applicationId = if ($variableNames -contains 'AZURE_CLIENT_ID') { [string]$varGroup.variables.AZURE_CLIENT_ID.value } else { '' }
        $resolvedTenantId = if ($variableNames -contains 'AZURE_TENANT_ID') { [string]$varGroup.variables.AZURE_TENANT_ID.value } elseif (-not [string]::IsNullOrWhiteSpace($TenantId)) { $TenantId } else { '' }
        if (-not [string]::IsNullOrWhiteSpace($applicationId)) {
            $application = Resolve-EntraIdApplicationByAppId -ApplicationId $applicationId -TenantId $resolvedTenantId
            $hasSecretVariable = $variableNames -contains 'AZURE_CLIENT_SECRET'
            $credentials = [pscustomobject]@{
                Name                 = $(if ($application -and -not [string]::IsNullOrWhiteSpace($application.displayName)) { $application.displayName } else { "Existing-$EnvironmentName" })
                ApplicationId        = $applicationId
                ApplicationObjectId  = $(if ($application) { $application.id } else { $null })
                ClientSecret         = $null
                TenantId             = $resolvedTenantId
                AuthType             = 'Secret'
                HasExistingSecret    = $hasSecretVariable
                IsExistingCredential = $true
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($environmentUrl) -and -not $credentials -and [string]::IsNullOrWhiteSpace($serviceAccountUPN) -and [string]::IsNullOrWhiteSpace($powerPlatformEnvironmentId)) {
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($environmentUrl) -and -not [string]::IsNullOrWhiteSpace($powerPlatformEnvironmentId)) {
        $friendlyName = $EnvironmentName
    }

    return [pscustomobject]@{
        ShortName                  = $EnvironmentName
        FriendlyName               = $friendlyName
        Url                        = $environmentUrl
        PowerPlatformEnvironmentId = $powerPlatformEnvironmentId
        Credentials                = $credentials
        ServiceAccountUPN          = $serviceAccountUPN
        ServiceAccountBusinessUnit = $serviceAccountBusinessUnit
    }
}

function Get-GitRepoFileContentFromRemoteBranch {
    # Inspect fetched origin first, then local branch without checkout or network fetch.
    # Missing refs/files and whitespace-only content share the null sentinel.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$RelativePath
    )

    $normalizedPath = $RelativePath.Replace('\\', '/')
    $normalizedBranch = ConvertTo-NormalizedGitBranchName -Branch $Branch
    $candidateRefs = @("origin/$normalizedBranch", $normalizedBranch) | Select-Object -Unique
    foreach ($candidateRef in $candidateRefs) {
        & git -C $RepoRoot rev-parse --verify --quiet "${candidateRef}^{commit}" 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) {
            continue
        }

        $content = (& git -C $RepoRoot show "${candidateRef}:${normalizedPath}" 2>$null | Out-String)
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($content)) {
            return $content
        }
    }

    return $null
}

function ConvertTo-NormalizedGitBranchName {
    # Strip repeated origin/ tracking prefixes only; refs/heads is not normalized here.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Branch
    )

    $normalizedBranch = [string]$Branch
    while ($normalizedBranch -match '^origin/(.+)$') {
        $normalizedBranch = [string]$Matches[1]
    }

    return $normalizedBranch.Trim()
}

function Resolve-GitExistingBranchRef {
    # Return the first commit-resolving origin/local ref, or null; does not fetch.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$Branch
    )

    $normalizedBranch = ConvertTo-NormalizedGitBranchName -Branch $Branch
    if ([string]::IsNullOrWhiteSpace($normalizedBranch)) {
        return $null
    }

    $candidateRefs = @("origin/$normalizedBranch", $normalizedBranch)
    foreach ($candidateRef in $candidateRefs) {
        & git -C $RepoRoot rev-parse --verify --quiet "${candidateRef}^{commit}" 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            return $candidateRef
        }
    }

    return $null
}

function Get-AzDoDeploymentEnvironmentNamesFromPipelineContent {
    # Scaffold-only line parsing: distinct literal environmentName values in encounter
    # order, or no output for empty content. YAML expressions/structure are not evaluated.
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][string]$PipelineContent
    )

    if ([string]::IsNullOrWhiteSpace($PipelineContent)) {
        return @()
    }

    $envMatches = [regex]::Matches($PipelineContent, '(?mi)^\s*environmentName:\s*([^\s\r\n]+)\s*$')
    $environmentNames = @()
    foreach ($envMatch in $envMatches) {
        $environmentName = $envMatch.Groups[1].Value.Trim().Trim('"', "'")
        if (-not [string]::IsNullOrWhiteSpace($environmentName) -and $environmentNames -notcontains $environmentName) {
            $environmentNames += $environmentName
        }
    }

    return @($environmentNames)
}

function Get-AzDoBuildEnvironmentNameFromPipelineContent {
    # Return the first buildEnvironmentName scalar, trimming optional quotes/whitespace;
    # missing or empty association is null, not a default BUILD environment.
    [CmdletBinding()]
    param(
        [Parameter()][string]$PipelineContent
    )

    if ([string]::IsNullOrWhiteSpace($PipelineContent)) {
        return $null
    }

    $match = [regex]::Match($PipelineContent, '(?mi)^\s*buildEnvironmentName\s*:\s*[''\"]?(?<name>[^''\"\r\n]*)[''\"]?\s*$')
    if (-not $match.Success) {
        return $null
    }

    $value = [string]$match.Groups['name'].Value
    if ([string]::IsNullOrWhiteSpace($value)) {
        return $null
    }

    return $value.Trim()
}

function Get-AzDoDeployPipelineBranchMappingsFromRepoClone {
    # Inspects fetched origin branches for DEPLOY YAML. BranchName comes from the filename;
    # SourceBranch is where that file was found. Duplicate copies collapse by BranchName.
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot
    )

    $branchRefs = @(& git -C $RepoRoot for-each-ref --format='%(refname:short)' refs/remotes/origin 2>$null)
    $branches = @($branchRefs | ForEach-Object {
        ConvertTo-NormalizedGitBranchName -Branch ([string]$_)
    } | Where-Object {
        -not [string]::IsNullOrWhiteSpace($_) -and $_ -ne 'HEAD' -and $_ -ne 'origin'
    } | Select-Object -Unique)

    $mappings = @()
    foreach ($branch in $branches) {
        $branchRef = Resolve-GitExistingBranchRef -RepoRoot $RepoRoot -Branch $branch
        if ([string]::IsNullOrWhiteSpace($branchRef)) {
            continue
        }

        $pipelineFiles = @(& git -C $RepoRoot ls-tree -r --name-only $branchRef 'pipelines' 2>$null)
        foreach ($pipelineFile in $pipelineFiles) {
            if ($pipelineFile -notmatch '^pipelines/DEPLOY-(.+)\.yml$') {
                continue
            }

            $pipelineContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $branch -RelativePath $pipelineFile
            $mappings += [pscustomobject]@{
                BranchName       = [string]$Matches[1]
                SourceBranch     = $branch
                PipelinePath     = $pipelineFile
                EnvironmentNames = @(Get-AzDoDeploymentEnvironmentNamesFromPipelineContent -PipelineContent $pipelineContent)
            }
        }
    }

    return @($mappings | Sort-Object BranchName -Unique)
}

function Get-AzDoRegisteredDeployPipelineBranch {
    # Include branches named by project build definitions even if clone discovery misses
    # their YAML; DEPLOY definition names take precedence over their YAML filename.
    [CmdletBinding()]
    [OutputType([string], [object[]])]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter()][string]$RepositoryId = ''
    )

    $branches = @()
    $definitions = @(Get-VSTeamBuildDefinition -ProjectName $ProjectName)
    if (-not [string]::IsNullOrWhiteSpace($RepositoryId)) {
        # The project can host several application repositories. Legacy state for
        # this repository must not be inferred from another repository's pipelines.
        $definitions = @($definitions | Where-Object {
                $_.repository -and [string]$_.repository.id -eq $RepositoryId
            })
    }
    foreach ($definition in @($definitions)) {
        if ($definition.name -match 'DEPLOY-(.+)$') {
            $branchName = [string]$Matches[1]
            if (-not [string]::IsNullOrWhiteSpace($branchName) -and $branches -notcontains $branchName) {
                $branches += $branchName
            }
        }
        elseif ($definition.process -and $definition.process.PSObject.Properties.Name -contains 'yamlFilename' -and $definition.process.yamlFilename -match '^pipelines/DEPLOY-(.+)\.yml$') {
            $branchName = [string]$Matches[1]
            if (-not [string]::IsNullOrWhiteSpace($branchName) -and $branches -notcontains $branchName) {
                $branches += $branchName
            }
        }
    }

    return @($branches | Sort-Object -Unique)
}

function Get-AzDoLegacyConfigurationConversion {
    # Derives branches from committed pipelines and registered DEPLOY definitions for
    # projects whose alm-config.psd1 has no branches map. Without legacy evidence the
    # repository is treated as new. Failures return Status Failed so setup can continue.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$RepositoryId = '',
        [Parameter()][string]$LegacyBaselineRelease = ''
    )

    try {
        $deployMappings = @(Get-AzDoDeployPipelineBranchMappingsFromRepoClone -RepoRoot $RepoRoot)
        $registeredBranches = @(Get-AzDoRegisteredDeployPipelineBranch -ProjectName $ProjectName -RepositoryId $RepositoryId)
        $defaultBuildContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $DefaultBranch -RelativePath 'pipelines/BUILD.yml'
        $defaultBuildEnvironmentName = Get-AzDoBuildEnvironmentNameFromPipelineContent -PipelineContent $defaultBuildContent

        if ($deployMappings.Count -eq 0 -and $registeredBranches.Count -eq 0 -and [string]::IsNullOrWhiteSpace($defaultBuildEnvironmentName)) {
            return [pscustomobject]@{ Status = 'NotRequired'; BranchNames = @(); ErrorMessage = ''; Branches = @{} }
        }

        $branchNames = @($DefaultBranch) + @($deployMappings | ForEach-Object { $_.BranchName }) + $registeredBranches | Select-Object -Unique
        $branchFacts = @()
        foreach ($branchName in $branchNames) {
            $deployMapping = $deployMappings | Where-Object { $_.BranchName -ieq $branchName } | Select-Object -First 1

            $buildEnvironmentName = $defaultBuildEnvironmentName
            if ($branchName -ine $DefaultBranch) {
                $buildContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $branchName -RelativePath 'pipelines/BUILD.yml'
                $buildEnvironmentName = Get-AzDoBuildEnvironmentNameFromPipelineContent -PipelineContent $buildContent
            }

            # The default branch always receives Dev-<default>; other branches only count if
            # that environment exists, so an unused name is not reintroduced.
            $devEnvironmentName = "Dev-$DefaultBranch"
            if ($branchName -ine $DefaultBranch) {
                $devEnvironmentName = ''
                if (Get-AzDoExistingEnvironmentState -ProjectName $ProjectName -EnvironmentName "Dev-$branchName" -TenantId $TenantId) {
                    $devEnvironmentName = "Dev-$branchName"
                }
            }

            $branchFacts += [pscustomobject]@{
                BranchName                 = $branchName
                DevEnvironmentName         = $devEnvironmentName
                DeploymentEnvironmentNames = @(if ($deployMapping) { $deployMapping.EnvironmentNames } else { @() })
                BuildEnvironmentName       = $(if ($null -eq $buildEnvironmentName) { '' } else { [string]$buildEnvironmentName })
            }
        }

        $branches = ConvertTo-AlmLegacyBranchConfiguration -BranchFacts $branchFacts -LegacyBaselineRelease $LegacyBaselineRelease
        return [pscustomobject]@{
            Status       = 'Converted'
            BranchNames  = @($branches.Keys | Sort-Object)
            ErrorMessage = ''
            Branches     = $branches
        }
    }
    catch {
        return [pscustomobject]@{ Status = 'Failed'; BranchNames = @(); ErrorMessage = $_.Exception.Message; Branches = @{} }
    }
}

function Test-AzDoBranchRequiresPullRequest {
    <#
    .SYNOPSIS
        Detects whether an Azure DevOps branch requires pull requests.
    .DESCRIPTION
        Looks for an enabled, blocking "Minimum number of reviewers" branch policy whose
        scope covers the repository and branch. Returns $true when one exists, $false
        when none does, and $null when the policies cannot be read.
    #>
    [CmdletBinding()]
    [OutputType([bool], [object])]
    param(
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][AllowEmptyString()][string]$RepositoryId,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$AccessToken
    )

    if ([string]::IsNullOrWhiteSpace($RepositoryId)) { return $null }

    $refName = "refs/heads/$(ConvertTo-NormalizedGitBranchName -Branch $Branch)"
    $minimumReviewersPolicyType = 'fa4e907d-c16b-4a4c-9dfa-4906e5d171dd'
    $uri = "https://dev.azure.com/$([Uri]::EscapeDataString($OrganizationName))/$([Uri]::EscapeDataString($ProjectName))/_apis/policy/configurations?repositoryId=$([Uri]::EscapeDataString($RepositoryId))&refName=$([Uri]::EscapeDataString($refName))&api-version=7.1"
    try {
        $response = Invoke-RestMethod -Uri $uri -Method Get -Headers @{ Authorization = "Bearer $AccessToken" }
        foreach ($policy in @(Get-OptionalObjectPropertyValue -InputObject $response -PropertyName 'value')) {
            $policyType = Get-OptionalObjectPropertyValue -InputObject $policy -PropertyName 'type'
            if ([string](Get-OptionalObjectPropertyValue -InputObject $policyType -PropertyName 'id') -ne $minimumReviewersPolicyType) { continue }
            if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $policy -PropertyName 'isEnabled')) { continue }
            if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $policy -PropertyName 'isBlocking')) { continue }
            return $true
        }
        return $false
    }
    catch {
        Write-SetupDebug -Message "Could not read branch policies for '$ProjectName' branch '$Branch': $($_.Exception.Message)"
        return $null
    }
}

function Get-AzDoRepositoryExistingSetupState {
    <#
    .SYNOPSIS
    Builds branch/environment setup defaults from alm-config.psd1 and optional remote state.
    .OUTPUTS
    System.Management.Automation.PSCustomObject. BranchStates plus default-branch BUILD
    validation flag, environment name and provider environment metadata.
    .NOTES
    Pipeline YAML and registered pipeline definitions are not configuration sources once
    alm-config.psd1 has a branches map. Legacy repositories without one are converted once
    from those sources in interactive setup; ApplyConfig skips the conversion and remote lookups.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$RepositoryId = '',
        [Parameter()][switch]$SkipProviderState
    )

    $committedConfigContent = Get-GitRepoFileContentFromRemoteBranch -RepoRoot $RepoRoot -Branch $DefaultBranch -RelativePath 'alm-config.psd1'
    $existingConfiguration = ConvertFrom-AlmConfigContentForSetup -ConfigContent ([string]$committedConfigContent)
    $configuredProvider = [string](Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'provider')
    if (-not [string]::IsNullOrWhiteSpace($configuredProvider) -and $configuredProvider -ine 'azDO') {
        throw "alm-config.psd1 specifies provider '$configuredProvider'; use the matching setup script."
    }

    $legacyConfigurationConversion = [pscustomobject]@{ Status = 'NotRequired'; BranchNames = @(); ErrorMessage = '' }
    $repositoryHasCommittedHead = $true
    $needsLegacyConversion = -not $SkipProviderState -and (-not $existingConfiguration.Contains('branches') -or ($existingConfiguration.branches -is [System.Collections.IDictionary] -and $existingConfiguration.branches.Count -eq 0))
    if ($needsLegacyConversion) {
        $isGitWorkingTree = @(& git -C $RepoRoot rev-parse --is-inside-work-tree 2>$null)
        if ($LASTEXITCODE -ne 0 -or $isGitWorkingTree -notcontains 'true') {
            throw 'Could not verify the Git working tree before reading legacy Azure DevOps setup state.'
        }

        # An empty repository has no legacy pipelines to convert; avoid a project-wide
        # pipeline scan until the application repository has its first commit.
        $null = & git -C $RepoRoot rev-parse --verify HEAD 2>$null
        $repositoryHasCommittedHead = $LASTEXITCODE -eq 0
        $needsLegacyConversion = $repositoryHasCommittedHead
    }

    if ($needsLegacyConversion) {
        $legacyBaselineRelease = [string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'buildValidation') -PropertyName 'baselineRelease')
        $legacyConfigurationConversion = Get-AzDoLegacyConfigurationConversion -RepoRoot $RepoRoot -ProjectName $ProjectName -DefaultBranch $DefaultBranch -TenantId $TenantId -RepositoryId $RepositoryId -LegacyBaselineRelease $legacyBaselineRelease
        if ($legacyConfigurationConversion.Status -eq 'Converted') {
            $existingConfiguration['branches'] = $legacyConfigurationConversion.Branches
        }
    }

    $hasConfiguredBranches = $existingConfiguration.Contains('branches')
    if ($hasConfiguredBranches) {
        if ($existingConfiguration.branches -isnot [System.Collections.IDictionary]) {
            throw 'The branches setting in alm-config.psd1 must be a hashtable keyed by branch name.'
        }
    }

    if ($hasConfiguredBranches -and $existingConfiguration.branches.Count -gt 0) {
        $branchStates = @()
        $defaultBranchState = $null
        foreach ($branchName in @($existingConfiguration.branches.Keys | Sort-Object)) {
            $branchConfiguration = Get-AlmSetupBranchConfiguration -Config $existingConfiguration -BranchName ([string]$branchName)
            $devEnvironmentName = ''
            if ($branchConfiguration.Contains('developmentEnvironment')) {
                if ($branchConfiguration.developmentEnvironment -isnot [string]) {
                    throw "The developmentEnvironment setting for branch '$branchName' must be a string."
                }
                $devEnvironmentName = [string]$branchConfiguration.developmentEnvironment
            }

            $existingDevEnvironment = $null
            if (-not [string]::IsNullOrWhiteSpace($devEnvironmentName)) {
                if (-not $SkipProviderState) {
                    $existingDevEnvironment = Get-AzDoExistingEnvironmentState -ProjectName $ProjectName -EnvironmentName $devEnvironmentName -TenantId $TenantId
                }
                if (-not $existingDevEnvironment) {
                    $existingDevEnvironment = [pscustomobject]@{
                        ShortName                  = $devEnvironmentName
                        FriendlyName               = $devEnvironmentName
                        Url                        = $null
                        Credentials                = $null
                        ServiceAccountUPN          = $null
                        ServiceAccountBusinessUnit = $null
                    }
                }
            }

            $deploymentEnvironmentNames = @()
            if ($branchConfiguration.Contains('deploymentEnvironments') -and $null -ne $branchConfiguration.deploymentEnvironments) {
                if ($branchConfiguration.deploymentEnvironments -isnot [array]) {
                    throw "The deploymentEnvironments setting for branch '$branchName' must be an array of environment names."
                }
                $deploymentEnvironmentNames = @($branchConfiguration.deploymentEnvironments)
            }
            $scheduledAnalysisNames = @(Get-AlmSetupScheduledAnalysisEnvironmentName `
                    -BranchConfiguration $branchConfiguration `
                    -BranchName ([string]$branchName) `
                    -DeploymentEnvironmentNames @($deploymentEnvironmentNames))
            $scheduledAnalysisNameSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($scheduledName in $scheduledAnalysisNames) {
                [void]$scheduledAnalysisNameSet.Add($scheduledName)
            }
            $deploymentEnvironments = @()
            foreach ($environmentName in $deploymentEnvironmentNames) {
                if ($environmentName -isnot [string] -or [string]::IsNullOrWhiteSpace($environmentName)) {
                    throw "The deploymentEnvironments setting for branch '$branchName' must contain non-empty environment names."
                }
                $environmentState = $null
                if (-not $SkipProviderState) {
                    $environmentState = Get-AzDoExistingEnvironmentState -ProjectName $ProjectName -EnvironmentName $environmentName -TenantId $TenantId
                }
                if (-not $environmentState) {
                    $environmentState = [pscustomobject]@{
                        ShortName                  = $environmentName
                        FriendlyName               = $environmentName
                        Url                        = $null
                        Credentials                = $null
                        ServiceAccountUPN          = $null
                        ServiceAccountBusinessUnit = $null
                    }
                }
                $deploymentEnvironments += (Copy-DeploymentEnvironmentWithScheduledAnalysis `
                        -Environment $environmentState `
                        -ScheduledAnalysisEnabled $scheduledAnalysisNameSet.Contains($environmentName))
            }

            $buildValidationConfiguration = @{}
            if ($branchConfiguration.Contains('buildValidation') -and $null -ne $branchConfiguration.buildValidation) {
                if ($branchConfiguration.buildValidation -isnot [System.Collections.IDictionary]) {
                    throw "The buildValidation setting for branch '$branchName' must be a hashtable."
                }
                $buildValidationConfiguration = $branchConfiguration.buildValidation
            }

            $buildEnvironmentName = ''
            if ($buildValidationConfiguration.Contains('environmentName')) {
                if ($buildValidationConfiguration.environmentName -isnot [string]) {
                    throw "The buildValidation.environmentName setting for branch '$branchName' must be a string."
                }
                $buildEnvironmentName = [string]$buildValidationConfiguration.environmentName
            }
            $buildValidationBaselineRelease = ''
            if ($buildValidationConfiguration.Contains('baselineRelease')) {
                $buildValidationBaselineRelease = [string]$buildValidationConfiguration.baselineRelease
            }
            $existingBuildValidationEnvironment = $null
            if (-not [string]::IsNullOrWhiteSpace($buildEnvironmentName)) {
                if (-not $SkipProviderState) {
                    $existingBuildValidationEnvironment = Get-AzDoExistingEnvironmentState -ProjectName $ProjectName -EnvironmentName $buildEnvironmentName -TenantId $TenantId
                }
                if (-not $existingBuildValidationEnvironment) {
                    $existingBuildValidationEnvironment = [pscustomobject]@{
                        ShortName                  = $buildEnvironmentName
                        FriendlyName               = $buildEnvironmentName
                        Url                        = $null
                        Credentials                = $null
                        ServiceAccountUPN          = $null
                        ServiceAccountBusinessUnit = $null
                    }
                }
            }

            $branchState = [pscustomobject]@{
                BranchName                         = [string]$branchName
                ExistingDevEnvironment             = $existingDevEnvironment
                DeploymentEnvironments             = @($deploymentEnvironments)
                ExistingBuildValidationEnvironment = $existingBuildValidationEnvironment
                BuildValidationEnvironmentName     = $buildEnvironmentName
                BuildValidationBaselineRelease     = $buildValidationBaselineRelease
            }
            $branchStates += $branchState
            if ($branchName -ieq $DefaultBranch) {
                $defaultBranchState = $branchState
            }
        }

        return [pscustomobject]@{
            BranchStates = @($branchStates)
            BuildValidationEnabled = [bool](@($branchStates | Where-Object { -not [string]::IsNullOrWhiteSpace($_.BuildValidationEnvironmentName) }).Count -gt 0)
            BuildValidationEnvironmentName = $(if ($defaultBranchState) { [string]$defaultBranchState.BuildValidationEnvironmentName } else { '' })
            ExistingBuildValidationEnvironment = $(if ($defaultBranchState) { $defaultBranchState.ExistingBuildValidationEnvironment } else { $null })
            ExistingConfiguration = $existingConfiguration
            LegacyConfigurationConversion = $legacyConfigurationConversion
            RepositoryHasCommittedHead = [bool]$repositoryHasCommittedHead
        }
    }

    return [pscustomobject]@{
        BranchStates = @()
        BuildValidationEnabled = $false
        BuildValidationEnvironmentName = ''
        ExistingBuildValidationEnvironment = $null
        ExistingConfiguration = $existingConfiguration
        LegacyConfigurationConversion = $legacyConfigurationConversion
        RepositoryHasCommittedHead = [bool]$repositoryHasCommittedHead
    }
}
