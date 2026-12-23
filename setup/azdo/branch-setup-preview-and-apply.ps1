function Set-AzDoEnvironmentConfiguration {
    <#
    .SYNOPSIS
    Applies selected credentials, Dataverse roles, variable-group checks and pipeline access.
    .DESCRIPTION
    Runtime values no longer required by the selected solutions are removed when
    RuntimeValueRequirements is supplied.
    .NOTES
    DEV authorizes EXPORT and IMPORT; other roles use DeployPipeline (BUILD is passed
    there for validation) and AnalysisPipeline for read-only comparisons. Existing-connection
    markers skip endpoint recreation and federation.
    WIF issuer/subject must come from Azure DevOps before adding the Entra credential;
    missing federation metadata warns for manual completion.
    All groups get locking; only non-DEV/non-BUILD targets request deployment approval.
    Example CR/EV variables are scaffolds, not discovered connection IDs or values.
    AnalysisPipeline is authorized for the target endpoint, variable group and
    environment. Honors ShouldProcess at entry; provisioning is not transactional.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter()][object]$ExportPipeline,
        [Parameter()][object]$ImportPipeline,
        [Parameter()][object]$DeployPipeline,
        [Parameter()][object]$AnalysisPipeline,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$RuntimeValueRequirements,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$EnvironmentValueSources,
        [Parameter()][AllowEmptyString()][string]$PublishBranch = '',
        [Parameter()][AllowEmptyCollection()][string[]]$PlaywrightAccounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$PlaywrightAuthentication = 'Password',
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][switch]$PreserveProviderValues
    )

    if (-not $PSCmdlet.ShouldProcess("$OrganizationName/$ProjectName", 'Configure Azure DevOps deployment environment')) { return }

    $creds = $EnvironmentConfiguration.Credentials
    $serviceAccountUPN = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'ServiceAccountUPN')
    $serviceAccountBusinessUnit = ([string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'ServiceAccountBusinessUnit')).Trim()
    $powerPlatformEnvironmentId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'PowerPlatformEnvironmentId'))
    if (-not $RequiresDataverse) {
        if (-not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId $powerPlatformEnvironmentId)) {
            throw "Environment '$($EnvironmentConfiguration.ShortName)' has no valid Power Platform environment ID. Select or enter one before applying."
        }
        if ([string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'AuthType') -ne 'Secret') {
            throw "Dataverse-independent Azure DevOps environment '$($EnvironmentConfiguration.ShortName)' requires client-secret authentication because no Dataverse URL can be stored in a Power Platform service connection."
        }
    }
    $isDevelopmentEnvironment = $false
    if ($EnvironmentConfiguration.PSObject.Properties.Name -contains 'IsDevelopmentEnvironment') {
        $isDevelopmentEnvironment = [bool]$EnvironmentConfiguration.IsDevelopmentEnvironment
    }
    $isBuildValidationEnvironment = $false
    if ($EnvironmentConfiguration.PSObject.Properties.Name -contains 'IsBuildValidationEnvironment') {
        $isBuildValidationEnvironment = [bool]$EnvironmentConfiguration.IsBuildValidationEnvironment
    }

    $pipelineForPermissions = if ($isDevelopmentEnvironment) { $ExportPipeline } else { $DeployPipeline }
    $permissionPipelines = @($pipelineForPermissions, $AnalysisPipeline)
    if ($isDevelopmentEnvironment) {
        $permissionPipelines += $ImportPipeline
    }
    $authorizedPipelines = [System.Collections.Generic.List[object]]::new()
    $authorizedPipelineIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($pipeline in $permissionPipelines) {
        $pipelineId = [string](Get-OptionalObjectPropertyValue -InputObject $pipeline -PropertyName 'id')
        if ($null -ne $pipeline -and -not [string]::IsNullOrWhiteSpace($pipelineId) -and $authorizedPipelineIds.Add($pipelineId)) {
            $authorizedPipelines.Add($pipeline)
        }
    }

    $endpoint = $null
    $endpointInspectionWarningIssued = $false
    if ($RequiresDataverse -and -not $creds.IsExistingServiceConnection) {
        $endpointParams = @{
            ProjectName         = $ProjectName
            ServiceEndpointName = $EnvironmentConfiguration.ShortName
            EnvironmentUrl      = $EnvironmentConfiguration.Url
            ApplicationId       = $creds.ApplicationId
            TenantId            = $creds.TenantId
        }

        if ($creds.AuthType -eq 'WIF') {
            $endpointParams.AuthType = 'WIF'
        }
        else {
            $clientSecret = [string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'ClientSecret')
            if (
                [string]::IsNullOrWhiteSpace($clientSecret) -and
                [bool](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'RotateSecret')
            ) {
                $rotationApplicationObjectId = [string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'ApplicationObjectId')
                $rotationTenantId = [string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'TenantId')
                if ([string]::IsNullOrWhiteSpace($rotationApplicationObjectId) -or [string]::IsNullOrWhiteSpace($rotationTenantId)) {
                    throw 'Deferred client-secret rotation requires ApplicationObjectId and TenantId.'
                }
                Write-Host 'Generating the client secret requested during setup...' -ForegroundColor Yellow
                $clientSecret = New-EntraIdApplicationSecret -ApplicationObjectId $rotationApplicationObjectId -TenantId $rotationTenantId
            }
            $endpointParams.ClientSecret = $clientSecret
            $endpointParams.AuthType = 'Secret'
        }

        $endpoint = Initialize-AzDoServiceEndpoint @endpointParams -Suppressions $Suppressions

        if ($creds.AuthType -eq 'WIF') {
            $endpointAuthorization = $null
            if ($endpoint -and $endpoint.PSObject.Properties['authorization']) {
                $endpointAuthorization = $endpoint.PSObject.Properties['authorization'].Value
            }

            $endpointParameters = $null
            if ($endpointAuthorization -and $endpointAuthorization.PSObject.Properties['parameters']) {
                $endpointParameters = $endpointAuthorization.PSObject.Properties['parameters'].Value
            }

            $issuerProperty = if ($endpointParameters) {
                $endpointParameters.PSObject.Properties['workloadIdentityFederationIssuer']
            }
            $subjectProperty = if ($endpointParameters) {
                $endpointParameters.PSObject.Properties['workloadIdentityFederationSubject']
            }
            $wifIssuer = if ($issuerProperty) { $issuerProperty.Value } else { $null }
            $wifSubject = if ($subjectProperty) { $subjectProperty.Value } else { $null }
            if ($wifIssuer -and $wifSubject) {
                $appObjectId = $creds.ApplicationObjectId
                if (-not $appObjectId) {
                    $application = Resolve-EntraIdApplicationByAppId -ApplicationId $creds.ApplicationId -TenantId $creds.TenantId
                    if ($application) { $appObjectId = $application.id }
                }
                if ($appObjectId) {
                    $safeOrgName = ConvertTo-UrlSafeName -Name $OrganizationName
                    $safeProjectName = ConvertTo-UrlSafeName -Name $ProjectName
                    $safeSCName = ConvertTo-UrlSafeName -Name $EnvironmentConfiguration.ShortName
                    [void](Add-EntraIdFederatedCredential `
                        -ApplicationObjectId $appObjectId `
                        -TenantId $creds.TenantId `
                        -Issuer $wifIssuer `
                        -Subject $wifSubject `
                        -CredentialName "AzDO-$safeOrgName-$safeProjectName-$safeSCName" `
                        -Provider AzureDevOps `
                        -Suppressions $Suppressions)
                }
                else {
                    foreach ($warning in @(Get-SetupFederatedCredentialSetupWarning -Message 'Could not determine Application Object ID. Federated credential not added - add it manually in Entra ID.' -Suppressions $Suppressions)) { Write-Warning $warning }
                }
            }
            else {
                foreach ($warning in @(Get-SetupFederatedCredentialSetupWarning -Message 'Service connection does not expose WIF issuer/subject properties. Federated credential not added - add it manually in Entra ID.' -Suppressions $Suppressions)) { Write-Warning $warning }
            }
        }
    }
    elseif ($RequiresDataverse) {
        try {
            $endpoints = @(Get-VSTeamServiceEndpoint -ProjectName $ProjectName -ErrorAction Stop)
            $endpoint = $endpoints |
                Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -eq $EnvironmentConfiguration.ShortName } |
                Select-Object -First 1
        }
        catch {
            if (Test-SetupPermissionDenied -ErrorRecord $_) {
                Write-Warning "Could not read existing service connection '$($EnvironmentConfiguration.ShortName)' with the current Azure DevOps permissions. Setup could not authorize pipelines to use it; grant service-connection read access and authorize the pipelines manually or rerun Apply with sufficient access."
                $endpointInspectionWarningIssued = $true
            }
            elseif (Test-SetupResourceNotFound -ErrorRecord $_) {
                Write-Warning "Existing service connection '$($EnvironmentConfiguration.ShortName)' was not found. Pipeline authorization for this connection was skipped."
                $endpointInspectionWarningIssued = $true
            }
            else {
                throw
            }
        }

        if (-not $endpoint -and -not $endpointInspectionWarningIssued) {
            Write-Warning "Could not find existing service connection '$($EnvironmentConfiguration.ShortName)'. Pipeline authorization for this connection was skipped."
            $endpointInspectionWarningIssued = $true
        }
    }

    if ($endpoint -and $endpoint.id) {
        foreach ($pipeline in $authorizedPipelines) {
            Initialize-AzDoPipelinePermission -Organization $OrganizationName -Project $ProjectName -ResourceType 'endpoint' -ResourceId $endpoint.id -PipelineId $pipeline.id
        }
    }
    elseif ($creds.IsExistingServiceConnection -and -not $endpointInspectionWarningIssued) {
        Write-Warning "Could not determine the ID of existing service connection '$($EnvironmentConfiguration.ShortName)'. Pipeline authorization for this connection was skipped."
    }

    if (-not $isDevelopmentEnvironment) {
        $azDoEnv = Initialize-AzDoEnvironment -Organization $OrganizationName -Project $ProjectName -EnvironmentName $EnvironmentConfiguration.ShortName -Description "Deployment environment for $($EnvironmentConfiguration.ShortName)"
        if ($azDoEnv) {
            $authorizedEnvironmentPipelineIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($pipeline in @($DeployPipeline, $AnalysisPipeline)) {
                $pipelineId = [string](Get-OptionalObjectPropertyValue -InputObject $pipeline -PropertyName 'id')
                if ($null -ne $pipeline -and -not [string]::IsNullOrWhiteSpace($pipelineId) -and $authorizedEnvironmentPipelineIds.Add($pipelineId)) {
                    Initialize-AzDoPipelinePermission -Organization $OrganizationName -Project $ProjectName -ResourceType 'environment' -ResourceId $azDoEnv.id -PipelineId $pipeline.id
                }
            }
        }
    }

    if ($RequiresDataverse) {
        Initialize-DataverseApplicationUser -EnvironmentUrl $EnvironmentConfiguration.Url -ApplicationId $creds.ApplicationId -TenantId $creds.TenantId
        Initialize-DataverseServiceAccountUser -EnvironmentUrl $EnvironmentConfiguration.Url -ServiceAccountUPN $serviceAccountUPN -TenantId $creds.TenantId -BusinessUnitName $serviceAccountBusinessUnit
    }

    $groupName = "Environment-$($EnvironmentConfiguration.ShortName)"
    $variables = if ($RequiresDataverse) {
        Get-AzDoDataverseVariableGroupSeedVariables -ServiceAccountUPN $serviceAccountUPN -ServiceAccountBusinessUnit $serviceAccountBusinessUnit
    }
    else {
        @{
            'POWER_PLATFORM_ENVIRONMENT_ID' = $powerPlatformEnvironmentId
            'AZURE_CLIENT_ID'               = [string]$creds.ApplicationId
            'AZURE_TENANT_ID'               = [string]$creds.TenantId
        }
    }

    $varGroup = Initialize-AzDoVariableGroup `
        -Organization $OrganizationName `
        -Project $ProjectName `
        -GroupName $groupName `
        -Variables $variables `
        -RequireDeploymentApproval (-not $isDevelopmentEnvironment -and -not $isBuildValidationEnvironment)

    $runtimeValueWriteSetParameters = @{ EnvironmentConfiguration = $EnvironmentConfiguration }
    if ($PSBoundParameters.ContainsKey('RuntimeValueRequirements')) {
        $runtimeValueWriteSetParameters.RuntimeValueRequirements = $RuntimeValueRequirements
    }
    if (@($PlaywrightAccounts).Count -gt 0) {
        $runtimeValueWriteSetParameters.PlaywrightAccounts = @($PlaywrightAccounts)
        $runtimeValueWriteSetParameters.PlaywrightAuthentication = $PlaywrightAuthentication
    }
    $runtimeValueWriteSet = Get-SetupDataverseRuntimeValueWriteSet @runtimeValueWriteSetParameters
    $valueSource = $null
    if ($null -ne $EnvironmentValueSources -and $EnvironmentValueSources.Count -gt 0) {
        $valueSource = Get-SetupEffectiveEnvironmentValueSource -Sources $EnvironmentValueSources -EnvironmentName ([string]$EnvironmentConfiguration.ShortName)
    }
    $variablesFileActive = $null -ne $valueSource -and $valueSource.Variables.Mode -eq 'repository'
    $variablesFileBranchMismatch = $false
    if ($variablesFileActive) {
        $fileBranch = [string](Get-OptionalObjectPropertyValue -InputObject $valueSource.Variables.File -PropertyName 'Branch')
        if (-not [string]::IsNullOrWhiteSpace($fileBranch) -and -not [string]::IsNullOrWhiteSpace($PublishBranch) -and $fileBranch -ine $PublishBranch) {
            $variablesFileBranchMismatch = $true
            $variablesFileActive = $false
        }
    }
    $keyVaultDefinition = if ($null -ne $valueSource -and $valueSource.Secrets.Mode -eq 'keyVault') { $valueSource.Secrets.KeyVault } else { $null }
    if ($variablesFileActive -and -not $PreserveProviderValues) {
        $fileBackedNames = @($runtimeValueWriteSet.Variables.Keys | Where-Object { [string]$_ -notlike 'ALM_TEST_*' })
        foreach ($fileBackedName in $fileBackedNames) { $runtimeValueWriteSet.Variables.Remove($fileBackedName) }
        $runtimeValueWriteSet.VariablesToDelete = @(@($runtimeValueWriteSet.VariablesToDelete) + $fileBackedNames | Sort-Object -Unique)
    }
    $vaultSecretCandidates = @($runtimeValueWriteSet.SecretVariables.Keys | Where-Object { [string]$_ -notlike 'ALM_TEST_*' })
    if ($null -ne $keyVaultDefinition -and $vaultSecretCandidates.Count -gt 0 -and -not $variablesFileBranchMismatch) {
        $tenantId = [string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'TenantId')
        $disabledVaultSecretNames = @(Get-SetupEnvironmentKeyVaultDisabledRuntimeName -KeyVault $keyVaultDefinition)
        $vaultSecretValues = @{}
        foreach ($vaultSecretCandidate in $vaultSecretCandidates) {
            $vaultSecretValues[[string]$vaultSecretCandidate] = $runtimeValueWriteSet.SecretVariables[$vaultSecretCandidate]
        }
        Set-SetupEnvironmentKeyVaultSecrets `
            -KeyVault $keyVaultDefinition `
            -Secrets $vaultSecretValues `
            -EnvironmentName ([string]$EnvironmentConfiguration.ShortName) `
            -TenantId $tenantId `
            -Confirm:$false
        if (-not $PreserveProviderValues) {
            $vaultSecretNames = @($vaultSecretCandidates | Where-Object { $disabledVaultSecretNames -notcontains [string]$_ })
            foreach ($vaultSecretName in $vaultSecretNames) { $runtimeValueWriteSet.SecretVariables.Remove($vaultSecretName) }
            $runtimeValueWriteSet.SecretsToDelete = @(@($runtimeValueWriteSet.SecretsToDelete) + $vaultSecretNames | Sort-Object -Unique)
        }
    }
    $variableUpdates = @{}
    if ($PreserveProviderValues -or $variablesFileBranchMismatch) {
        $runtimeValueWriteSet.VariablesToDelete = @()
        $runtimeValueWriteSet.SecretsToDelete = @()
    }
    foreach ($runtimeVariableName in $runtimeValueWriteSet.Variables.Keys) {
        $variableUpdates[[string]$runtimeVariableName] = $runtimeValueWriteSet.Variables[$runtimeVariableName]
    }
    if (-not $RequiresDataverse) {
        $variableUpdates['POWER_PLATFORM_ENVIRONMENT_ID'] = $powerPlatformEnvironmentId
        $variableUpdates['AZURE_CLIENT_ID'] = [string]$creds.ApplicationId
        $variableUpdates['AZURE_TENANT_ID'] = [string]$creds.TenantId
        $clientSecret = [string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'ClientSecret')
        if (
            [string]::IsNullOrWhiteSpace($clientSecret) -and
            [bool](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'RotateSecret')
        ) {
            $rotationApplicationObjectId = [string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'ApplicationObjectId')
            $rotationTenantId = [string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'TenantId')
            if ([string]::IsNullOrWhiteSpace($rotationApplicationObjectId) -or [string]::IsNullOrWhiteSpace($rotationTenantId)) {
                throw 'Deferred client-secret rotation requires ApplicationObjectId and TenantId.'
            }
            Write-Host 'Generating the client secret requested during setup...' -ForegroundColor Yellow
            $clientSecret = New-EntraIdApplicationSecret -ApplicationObjectId $rotationApplicationObjectId -TenantId $rotationTenantId
        }
        if (-not [string]::IsNullOrWhiteSpace($clientSecret)) {
            $runtimeValueWriteSet.SecretVariables['AZURE_CLIENT_SECRET'] = $clientSecret
        }
    }
    $businessUnitVariableToDelete = ''
    if ($RequiresDataverse -and $null -ne $varGroup -and $varGroup.PSObject.Properties.Name -contains 'variables') {
        $existingBusinessUnitVariable = Get-AzDoVariableGroupVariable -VariableGroup $varGroup -VariableName 'DataverseServiceAccountBusinessUnit'
        $existingBusinessUnitValue = Get-OptionalObjectPropertyValue -InputObject $existingBusinessUnitVariable -PropertyName 'value'
        $existingBusinessUnitIsSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $existingBusinessUnitVariable -PropertyName 'isSecret')
        if (-not [string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
            $businessUnitVariableChanged = if ($null -eq $existingBusinessUnitVariable) {
                $true
            }
            else {
                $existingBusinessUnitIsSecret -or
                -not [string]::Equals([string]$existingBusinessUnitValue, $serviceAccountBusinessUnit, [System.StringComparison]::Ordinal)
            }
            if ($businessUnitVariableChanged) {
                $variableUpdates['DataverseServiceAccountBusinessUnit'] = $serviceAccountBusinessUnit
            }
        }
        elseif (
            $null -ne $existingBusinessUnitVariable -and
            ($existingBusinessUnitIsSecret -or -not [string]::IsNullOrWhiteSpace([string]$existingBusinessUnitValue))
        ) {
            # An empty business unit means the root unit. Remove a stale non-root or
            # secret value rather than writing an empty string into the group.
            $businessUnitVariableToDelete = 'DataverseServiceAccountBusinessUnit'
        }
    }
    $businessUnitDeletions = if ([string]::IsNullOrWhiteSpace($businessUnitVariableToDelete)) { @() } else { @($businessUnitVariableToDelete) }
    $variableGroupDeletions = @(@($runtimeValueWriteSet.VariablesToDelete) + @($runtimeValueWriteSet.SecretsToDelete) + @($businessUnitDeletions) | Sort-Object -Unique)
    if (
        $variableUpdates.Count -gt 0 -or
        $runtimeValueWriteSet.SecretVariables.Count -gt 0 -or
        $variableGroupDeletions.Count -gt 0
    ) {
        $updatedVariableGroup = Update-AzDoVariableGroup `
            -ProjectName $ProjectName `
            -GroupName $groupName `
            -Variables $variableUpdates `
            -SecretVariables $runtimeValueWriteSet.SecretVariables `
            -VariablesToDelete $variableGroupDeletions `
            -Confirm:$false
        if ($null -eq $updatedVariableGroup) {
            throw "Could not save Dataverse runtime values to variable group '$groupName'."
        }
    }

    if ($varGroup -and $varGroup.id) {
        foreach ($pipeline in $authorizedPipelines) {
            Initialize-AzDoPipelinePermission -Organization $OrganizationName -Project $ProjectName -ResourceType 'variablegroup' -ResourceId $varGroup.id -PipelineId $pipeline.id
        }
    }
}

function Get-AzDoSetupArtifactsPreview {
    <#
    .SYNOPSIS
    Generates Azure DevOps setup files and returns repository changes for review.
    .DESCRIPTION
    Uses the same artifact generator as publication inside an isolated temporary tree.
    The selected repository is never modified.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter(Mandatory)][string]$SharedRepositoryRef,
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter(Mandatory)][array]$BranchStates,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter()][System.Collections.IDictionary]$ConfigurationSettings = @{},
        [Parameter()][AllowNull()][object]$SolutionData,
        [Parameter()][AllowNull()][array]$Data,
        [Parameter()][AllowNull()]$DataJobSettings,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionCheckerSettings,
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][AllowNull()][AllowEmptyCollection()][array]$ClassicPowerPagesSites,
        [Parameter()][AllowNull()][pscustomobject]$CmrConfiguration,
        [Parameter()][AllowNull()][pscustomobject]$DataverseRequirement,
        [Parameter()][AllowNull()][object]$FabricConfiguration = $null,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencies,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencyDefaults,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][pscustomobject]$Modules,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright,
        [Parameter()][switch]$ApplyConfig
    )

    $settings = Get-AlmSetupConfiguration `
        -Provider azDO `
        -Repository $SharedRepositoryName `
        -Ref $SharedRepositoryRef `
        -BranchStates $BranchStates `
        -ProviderOptions $ProviderOptions `
        -ConfigurationSettings $ConfigurationSettings `
        -ExistingConfiguration (Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $RepoRoot 'alm-config.psd1'))
    $buildValidationEnvironments = Get-AlmSetupBuildValidationEnvironmentMap -BranchStates $BranchStates
    $requiresDataverse = if ($null -ne $DataverseRequirement) {
        [bool](Get-OptionalObjectPropertyValue -InputObject $DataverseRequirement -PropertyName 'RequiresDataverse')
    }
    else {
        $true
    }
    $dataverseRuntimeSecretNames = @(@(Get-SetupDataverseSecretVariableName -Requirements @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $SolutionData -CmrConfiguration $CmrConfiguration -FabricConfiguration $FabricConfiguration -RepositoryRoot $RepoRoot)) + @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration $Playwright) | Select-Object -Unique)
    if (-not $requiresDataverse) {
        $dataverseRuntimeSecretNames = @(@($dataverseRuntimeSecretNames) + 'AZURE_CLIENT_SECRET' | Select-Object -Unique)
    }
    $solutions = if ($SolutionData) { @($SolutionData.Solutions) } else { $null }
    $previewRelativePaths = @(
        Get-ChildItem -LiteralPath $CopyRoot -Force -ErrorAction Stop |
            ForEach-Object { [string]$_.Name }
        Get-ChildItem -LiteralPath $RepoRoot -Force -ErrorAction Stop |
            Where-Object { $_.Name -notin @('.git', 'alm-config.psd1') } |
            ForEach-Object { [string]$_.Name }
    ) | Sort-Object -Unique
    if ('alm-config.psd1' -notin $previewRelativePaths) {
        $previewRelativePaths += 'alm-config.psd1'
    }
    $previewRoot = New-SetupPreviewRoot -BaseRoot $RepoRoot -RelativePaths $previewRelativePaths

    try {
        $deployWorkflowBranchDefinitions = @($BranchStates | ForEach-Object {
            [pscustomobject]@{
                BranchName             = [string]$_.BranchName
                DeploymentEnvironments = @($_.DeploymentEnvironments)
            }
        })
        Invoke-AzDoSetupArtifactGeneration `
            -RepoRoot $previewRoot `
            -CopyRoot $CopyRoot `
            -MainRepo $MainRepo `
            -SharedRepositoryName $SharedRepositoryName `
            -SharedRepositoryRef $SharedRepositoryRef `
            -Branch ([string](Get-OptionalObjectPropertyValue -InputObject $BranchStates[0] -PropertyName 'BranchName')) `
            -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
            -RequiresDataverse $requiresDataverse `
            -Solutions $solutions `
            -Data $Data `
            -DataJobSettings $DataJobSettings `
            -AssetsAndHooks $AssetsAndHooks `
            -ClassicPowerPagesSites $ClassicPowerPagesSites `
            -DeploymentEnvironments @() `
            -DeployWorkflowBranchDefinitions $deployWorkflowBranchDefinitions `
            -BuildValidationEnabled ($buildValidationEnvironments.Count -gt 0) `
            -BuildValidationEnvironments $buildValidationEnvironments `
            -DataverseRuntimeSecretNames $dataverseRuntimeSecretNames `
            -SetupSettings $settings `
            -SolutionCheckerSettings $SolutionCheckerSettings `
            -RuntimeDependencies $RuntimeDependencies `
            -RuntimeDependencyDefaults $RuntimeDependencyDefaults `
            -BuildExportTuning $BuildExportTuning `
            -Modules $Modules `
            -Playwright $Playwright `
            -BranchStates $BranchStates `
            -PreserveDeployBuildPipelineSource:$ApplyConfig

        $configPath = Join-Path $previewRoot 'alm-config.psd1'
        if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
            throw 'The generated alm-config.psd1 preview was not created.'
        }

        $pipelineRoot = Join-Path $previewRoot 'pipelines'
        if (-not (Test-Path -LiteralPath $pipelineRoot -PathType Container)) {
            throw 'The generated Azure DevOps pipeline preview directory was not created.'
        }

        return [pscustomobject]@{
            FileChanges = @(Get-SetupRepositoryFileChange -RepositoryRoot $RepoRoot -PreviewRoot $previewRoot -RelativePaths $previewRelativePaths)
        }
    }
    finally {
        Remove-Item -LiteralPath $previewRoot -Recurse -Force -ErrorAction Stop
    }
}

function Invoke-AzDoBranchAwareSetupApply {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'MainRepo', Justification = 'Captured by the nested branch publication script block.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DefaultBranch', Justification = 'Captured by the nested branch publication script block.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Captured by the nested branch publication script block.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'CopyRoot', Justification = 'Captured by the nested branch publication script block.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UseAlm4DataverseExtension', Justification = 'Captured by the nested branch publication script block.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ApplyConfig', Justification = 'Captured by the nested apply script block.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$MainRepoWorkingRoot,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][string]$CopyRoot,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter(Mandatory)][string]$SharedRepositoryRef,
        [Parameter(Mandatory)][bool]$UseAlm4DataverseExtension,
        [Parameter(Mandatory)][object]$WizardState,
        [Parameter()][System.Collections.IDictionary]$ProviderOptions = @{},
        [Parameter()][System.Collections.IDictionary]$ConfigurationSettings = @{},
        [Parameter()][switch]$ApplyConfig
    )

    $pnpConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SharePointPnp'
    if ($null -ne $pnpConfiguration) {
        Assert-SetupSharePointPnpConfiguration -Configuration $pnpConfiguration -RepositoryRoot $MainRepoWorkingRoot
    }
    $dataverseRequirement = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataverseRequirement'
    if ($null -ne $dataverseRequirement) {
        Assert-SetupDataverseRequirementConfiguration -Configuration $dataverseRequirement
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataverseRequirementChanged')) {
            Set-SetupDataverseRequirementConfigurationSetting -Settings $ConfigurationSettings -Configuration $dataverseRequirement
        }
    }
    $cmrConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Cmr'
    if ($null -ne $cmrConfiguration) {
        Assert-SetupCmrConfiguration -Configuration $cmrConfiguration
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'CmrChanged')) {
            Set-SetupCmrConfigurationSetting -Settings $ConfigurationSettings -Configuration $cmrConfiguration
        }
    }
    $fabricConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Fabric'
    if ($null -ne $fabricConfiguration) {
        Assert-SetupFabricConfiguration -Configuration $fabricConfiguration -RepositoryRoot $MainRepoWorkingRoot
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'FabricChanged')) {
            Set-SetupFabricConfigurationSetting -Settings $ConfigurationSettings -Configuration $fabricConfiguration -PersistCliVersion
        }
    }
    $playwrightConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Playwright'
    $assuranceConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Assurance'
    if ($null -ne $assuranceConfiguration) {
        Assert-SetupDeploymentAssuranceConfiguration -Configuration $assuranceConfiguration -KnownEnvironments @(Get-SetupDeploymentAssuranceKnownEnvironmentName -BranchStates @($WizardState.BranchStates))
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'AssuranceChanged')) {
            Set-SetupDeploymentAssuranceConfigurationSetting -Settings $ConfigurationSettings -Configuration $assuranceConfiguration
        }
    }
    $runtimeValueRequirements = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData $WizardState.SolutionData -CmrConfiguration $cmrConfiguration -FabricConfiguration $fabricConfiguration -RepositoryRoot $MainRepoWorkingRoot)
    $requiresDataverse = if ($null -ne $dataverseRequirement) {
        [bool](Get-OptionalObjectPropertyValue -InputObject $dataverseRequirement -PropertyName 'RequiresDataverse')
    }
    else {
        $true
    }

    $branchStates = @($WizardState.BranchStates)
    $buildValidationEnvironments = Get-AlmSetupBuildValidationEnvironmentMap -BranchStates $branchStates
    $buildValidationEnabled = $buildValidationEnvironments.Count -gt 0
    $buildValidationEnvironmentName = if ($buildValidationEnvironments.Count -eq 1) {
        [string]@($buildValidationEnvironments.Values)[0]
    }
    else {
        ''
    }
    $setupSettings = Get-AlmSetupConfiguration `
        -Provider azDO `
        -Repository $SharedRepositoryName `
        -Ref $SharedRepositoryRef `
        -BranchStates $branchStates `
        -ProviderOptions $ProviderOptions `
        -ConfigurationSettings $ConfigurationSettings `
        -ExistingConfiguration (Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $MainRepoWorkingRoot 'alm-config.psd1'))
    $solutions = if ($WizardState.SolutionData) { @($WizardState.SolutionData.Solutions) } else { $null }
    $data = if ($WizardState.DataEntriesChanged) { @($WizardState.DataEntries) } else { $null }
    $dataJobSettings = if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataJobSettingsChanged')) {
        Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataJobSettings'
    }
    else {
        $null
    }
    $solutionCheckerSettings = if ($WizardState.SolutionCheckerSettingsConfigured) { $WizardState.SolutionCheckerSettings } else { $null }
    $assetsAndHooks = if ($WizardState.AssetsAndHooksChanged) { $WizardState.AssetsAndHooks } else { $null }
    $classicPowerPagesSites = if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ClassicPowerPagesSitesChanged')) {
        ,@(Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ClassicPowerPagesSites')
    }
    else {
        $null
    }
    # Apply must not publish a site definition that EXPORT, BUILD or DEPLOY rejects.
    if ($null -ne $classicPowerPagesSites) {
        $classicSiteErrors = @(Get-SetupClassicPowerPagesSiteIssue -RepositoryRoot $MainRepoWorkingRoot -Site $classicPowerPagesSites | Where-Object { $_.Severity -eq 'Error' })
        if ($classicSiteErrors.Count -gt 0) {
            throw "Classic Power Pages sites have $($classicSiteErrors.Count) error(s); fix them before applying: $($classicSiteErrors[0].Message)"
        }
    }
    $runtimeDependencyDefaults = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependencyDefaults'
    $runtimeDependencies = if ([bool](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependenciesChanged')) {
        Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependencies'
    }
    else {
        $null
    }
    # Validate the effective selection even when the user did not edit it: apply must not
    # publish a hand-edited value that dependent jobs reject.
    $runtimeDependencyConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RuntimeDependencies'
    if ($null -ne $runtimeDependencyConfiguration) {
        [void](Assert-SetupRuntimeDependencyConfiguration -Configuration $runtimeDependencyConfiguration -Defaults $runtimeDependencyDefaults)
    }
    $moduleConfiguration = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Modules'
    if ($null -ne $moduleConfiguration) {
        $moduleIssues = @(Get-SetupModuleConfigurationIssue -Configuration $moduleConfiguration | Where-Object Severity -eq 'Error')
        if ($moduleIssues.Count -gt 0) { throw "Module configuration is invalid: $($moduleIssues[0].Message)" }
    }
    $buildExportTuning = if ($WizardState.BuildExportTuningChanged) { $WizardState.BuildExportTuning } else { $null }
    # Validate the effective selection even when the user did not edit it: apply must not
    # publish a hand-edited value that BUILD, EXPORT or DEPLOY rejects.
    if ($null -ne $WizardState.BuildExportTuning) {
        [void](Test-SetupBuildExportTuningSettings -Settings $WizardState.BuildExportTuning)
    }
    $wizardTuning = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'BuildExportTuning'
    $wizardDataverseRequirement = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataverseRequirement'
    $packageDeployerIssue = Get-SetupPackageDeployerConfigurationIssue -BuildExportTuning $wizardTuning -DataverseRequirement $wizardDataverseRequirement
    if (-not [string]::IsNullOrWhiteSpace($packageDeployerIssue)) {
        throw "Package Deployer configuration is invalid: $packageDeployerIssue"
    }
    if ($ConfigurationSettings.Contains('staticAnalysis')) {
        [void](Test-SetupStaticAnalysisConfiguration -Configuration $ConfigurationSettings['staticAnalysis'])
    }
    # Apply must not publish hand-edited dependency ordering that DEPLOY rejects.
    $deploymentOrderAssetsAndHooks = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'AssetsAndHooks'
    $deploymentOrderAssets = @(Get-OptionalObjectPropertyValue -InputObject $deploymentOrderAssetsAndHooks -PropertyName 'Assets' | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $deploymentOrderDataPaths = @(@(Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataEntries') | Where-Object { $null -ne $_ } | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
    $deploymentOrderErrors = @(Get-SetupDeploymentOrderIssue `
            -WizardState $WizardState `
            -RepositoryRoot $MainRepoWorkingRoot `
            -Assets $deploymentOrderAssets `
            -DataPath $deploymentOrderDataPaths `
            -AssetsAndHooks $deploymentOrderAssetsAndHooks |
            Where-Object { $_.Severity -eq 'Error' })
    if ($deploymentOrderErrors.Count -gt 0) {
        throw "Deployment order has $($deploymentOrderErrors.Count) error(s); fix it before applying: $($deploymentOrderErrors[0].Message)"
    }
    if ($null -ne $assetsAndHooks) {
        $dataPaths = @($WizardState.DataEntries | ForEach-Object { Get-SetupDataEntryPath -Entry $_ })
        $assetAndHookErrors = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $MainRepoWorkingRoot -Configuration $assetsAndHooks -DataPath $dataPaths | Where-Object { $_.Severity -eq 'Error' })
        if ($assetAndHookErrors.Count -gt 0) {
            throw "Assets and hooks have $($assetAndHookErrors.Count) error(s); fix them before applying: $($assetAndHookErrors[0].Message)"
        }
    }
    $publishResults = @()
    $publishPlan = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'PublishPlan'
    if ($null -eq $publishPlan) {
        throw 'No repository publication plan was recorded. Revisit the publication method step before applying.'
    }

    $targetBranch = [string](Get-OptionalObjectPropertyValue -InputObject $publishPlan -PropertyName 'TargetBranch')
    if ([string]::IsNullOrWhiteSpace($targetBranch)) {
        throw 'The repository publication plan has no target branch. Revisit the publication method step before applying.'
    }

    $deployWorkflowBranchDefinitions = @($branchStates | ForEach-Object {
        [pscustomobject]@{
            BranchName             = [string]$_.BranchName
            DeploymentEnvironments = @($_.DeploymentEnvironments)
        }
    })
    $dataverseRuntimeSecretNames = @(@(Get-SetupDataverseSecretVariableName -Requirements $runtimeValueRequirements) + @(Get-SetupPlaywrightEnabledSecretVariableNames -Configuration $playwrightConfiguration) | Select-Object -Unique)
    if (-not $requiresDataverse) {
        $dataverseRuntimeSecretNames = @(@($dataverseRuntimeSecretNames) + 'AZURE_CLIENT_SECRET' | Select-Object -Unique)
    }

    $publishResult = Invoke-WithErrorHandling `
        -OperationName "Publishing repository changes for all branches on '$targetBranch'" `
        -StatusMessage "Publishing repository changes for all branches on '$targetBranch'..." `
        -CaptureOutputInPanel `
        -ScriptBlock {
            Publish-AzDoBranchSetupChange `
                -RepoRoot $MainRepoWorkingRoot `
                -ConfiguredBranch $targetBranch `
                -PublishPlan $publishPlan `
                -DefaultBranch $DefaultBranch `
                -AccessToken $AccessToken `
                -Repository $MainRepo `
                -CopyRoot $CopyRoot `
                -SharedRepositoryName $SharedRepositoryName `
                -SharedRepositoryRef $SharedRepositoryRef `
                -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
                -RequiresDataverse $requiresDataverse `
                -Solutions $solutions `
                -Data $data `
                -DataJobSettings $dataJobSettings `
                -AssetsAndHooks $assetsAndHooks `
                -ClassicPowerPagesSites $classicPowerPagesSites `
                -DeploymentEnvironments @() `
                -DeployWorkflowBranchDefinitions $deployWorkflowBranchDefinitions `
                -BuildValidationEnabled $buildValidationEnabled `
                -BuildValidationEnvironmentName $buildValidationEnvironmentName `
                -BuildValidationEnvironments $buildValidationEnvironments `
                -DataverseRuntimeSecretNames $dataverseRuntimeSecretNames `
                -SetupSettings $setupSettings `
                -SolutionCheckerSettings $solutionCheckerSettings `
                -RuntimeDependencies $runtimeDependencies `
                -RuntimeDependencyDefaults $runtimeDependencyDefaults `
                -BuildExportTuning $buildExportTuning `
                -Modules $(if ($WizardState.ModulesChanged) { $moduleConfiguration } else { $null }) `
                -Playwright $playwrightConfiguration `
                -BranchStates $branchStates `
                -PreserveDeployBuildPipelineSource:$ApplyConfig
        }

    $publishResults += [pscustomobject]@{
        ConfiguredBranch = $targetBranch
        BranchName       = $publishResult.BranchName
        TargetBranch     = $publishResult.TargetBranch
        PullRequestUrl   = $publishResult.PullRequestUrl
        Mode             = $publishResult.Mode
        HasChanges       = $publishResult.HasChanges
    }

    $enabledBuildBranches = @($branchStates | Where-Object { $_.BuildValidationEnabled -and $_.BuildValidationEnvironmentConfiguration })
    return [pscustomobject]@{
        BranchStates                              = $branchStates
        EnvironmentValueSources                   = $(if ($ConfigurationSettings.Contains('environmentValueSources')) { $ConfigurationSettings['environmentValueSources'] } else { [ordered]@{} })
        WarningSuppressions                       = @($ConfigurationSettings['warningSuppressions'])
        SolutionData                              = $WizardState.SolutionData
        RuntimeValueRequirements                  = @($runtimeValueRequirements)
        SolutionSourceBranch                      = $WizardState.SolutionSourceBranch
        BuildValidationEnabled                    = $buildValidationEnabled
        BuildValidationEnvironmentName            = $buildValidationEnvironmentName
        BuildValidationBaselineRelease            = $(if ($enabledBuildBranches.Count -eq 1) { [string]$enabledBuildBranches[0].BuildValidationBaselineRelease } else { '' })
        BuildValidationEnvironmentConfiguration   = $(if ($enabledBuildBranches.Count -eq 1) { $enabledBuildBranches[0].BuildValidationEnvironmentConfiguration } else { $null })
        BuildValidationEnvironmentConfigurations   = @($enabledBuildBranches | ForEach-Object { $_.BuildValidationEnvironmentConfiguration })
        RequiresDataverse                         = $requiresDataverse
        Playwright                                = $playwrightConfiguration
        PublishResults                            = @($publishResults)
    }
}

function Get-AzDoSetupPipelineDefinitionPlan {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][object]$Repository,
        [Parameter(Mandatory)][string[]]$YamlFiles,
        [Parameter(Mandatory)][string]$DefaultBranch
    )

    $repositoryName = [string](Get-OptionalObjectPropertyValue -InputObject $Repository -PropertyName 'Name')
    $repositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $Repository -PropertyName 'Id')
    if ([string]::IsNullOrWhiteSpace($repositoryName) -or [string]::IsNullOrWhiteSpace($repositoryId)) {
        throw 'Azure DevOps pipeline planning requires the selected repository name and ID.'
    }

    $defaultBranchName = if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $Repository -PropertyName 'defaultBranch'))) {
        $DefaultBranch
    }
    else {
        ConvertFrom-GitRefToBranchName -Ref ([string]$Repository.defaultBranch)
    }
    if ([string]::IsNullOrWhiteSpace($defaultBranchName)) {
        $defaultBranchName = 'main'
    }

    $folderPath = "\$repositoryName"
    $allDefinitions = @(Get-VSTeamBuildDefinition -ProjectName $ProjectName -ErrorAction Stop)
    $definitions = [System.Collections.Generic.List[object]]::new()
    $changes = [System.Collections.Generic.List[object]]::new()
    foreach ($yamlFile in $YamlFiles) {
        $yamlPath = ([string]$yamlFile).TrimStart('/')
        $legacyName = [System.IO.Path]::GetFileNameWithoutExtension($yamlPath)
        $pipelineName = Get-AzDoPipelineDefinitionName -RepositoryName $repositoryName -PipelineName $legacyName
        $pipelineBranch = $defaultBranchName
        if ($yamlPath -match '^pipelines/DEPLOY-(.+)\.yml$') {
            $pipelineBranch = [string]$Matches[1]
        }
        $branchRef = "refs/heads/$pipelineBranch"

        $definition = $allDefinitions |
            Where-Object { $_.name -eq $pipelineName -and $_.path -eq $folderPath } |
            Select-Object -First 1
        $legacyDefinition = $false
        if (-not $definition -and $legacyName -ne $pipelineName) {
            $definition = $allDefinitions |
                Where-Object {
                    $_.name -eq $legacyName -and
                    $_.path -eq $folderPath -and
                    $_.repository -and
                    [string]$_.repository.id -eq $repositoryId
                } |
                Select-Object -First 1
            $legacyDefinition = $null -ne $definition
        }

        if (-not $definition) {
            $definitions.Add([pscustomobject]@{
                    Name = $pipelineName
                    Id = $null
                    YamlPath = $yamlPath
                })
            $changes.Add([pscustomobject]@{
                    Action = 'Create'
                    Resource = 'Azure DevOps YAML pipeline'
                    Target = "$ProjectName/$pipelineName"
                    Details = "Register '$yamlPath' from repository '$repositoryName' on branch '$pipelineBranch'."
                })
            continue
        }

        $definitionId = [string](Get-OptionalObjectPropertyValue -InputObject $definition -PropertyName 'id')
        if ([string]::IsNullOrWhiteSpace($definitionId)) {
            throw "Could not determine the ID of Azure DevOps pipeline '$($definition.name)' in '$ProjectName'."
        }
        $fullDefinition = Get-VSTeamBuildDefinition -ProjectName $ProjectName -Id $definitionId -ErrorAction Stop
        $process = Get-OptionalObjectPropertyValue -InputObject $fullDefinition -PropertyName 'process'
        $definitionRepository = Get-OptionalObjectPropertyValue -InputObject $fullDefinition -PropertyName 'repository'
        $needsUpdate = (
            $legacyDefinition -or
            [int](Get-OptionalObjectPropertyValue -InputObject $process -PropertyName 'type') -ne 2 -or
            [string](Get-OptionalObjectPropertyValue -InputObject $process -PropertyName 'yamlFilename') -cne $yamlPath -or
            (
                -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $definitionRepository -PropertyName 'id')) -and
                [string](Get-OptionalObjectPropertyValue -InputObject $definitionRepository -PropertyName 'id') -cne $repositoryId
            ) -or
            [string](Get-OptionalObjectPropertyValue -InputObject $definitionRepository -PropertyName 'defaultBranch') -cne $branchRef
        )
        $definitions.Add([pscustomobject]@{
                Name = $pipelineName
                Id = [int]$definitionId
                YamlPath = $yamlPath
            })
        if ($needsUpdate) {
            $renameNote = if ($legacyDefinition) { " Rename the existing '$legacyName' definition." } else { '' }
            $changes.Add([pscustomobject]@{
                    Action = 'Update'
                    Resource = 'Azure DevOps YAML pipeline'
                    Target = "$ProjectName/$pipelineName"
                    Details = "Point the definition at '$yamlPath' in repository '$repositoryName' on branch '$pipelineBranch'.$renameNote"
                })
        }
    }

    return [pscustomobject]@{
        Definitions = $definitions.ToArray()
        Changes = $changes.ToArray()
    }
}

function Get-AzDoSetupBuildServicePermissionChange {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][object]$Repository
    )

    $projectId = [string](Get-OptionalObjectPropertyValue -InputObject $SelectedProject -PropertyName 'Id')
    $repositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $Repository -PropertyName 'Id')
    if ([string]::IsNullOrWhiteSpace($projectId) -or [string]::IsNullOrWhiteSpace($repositoryId)) {
        throw 'Azure DevOps Build Service permission planning requires the selected project and repository IDs.'
    }

    $descriptor = (Get-AzDoBuildServiceIdentity -ProjectId $projectId -ProjectName $SelectedProject.Name).Trim()
    $securityNamespace = Get-AzDoSecurityNamespaceByName -Name 'Git Repositories'
    $actionNames = @('Contribute', 'CreateBranch', 'PullRequestContribute')
    $requiredMask = [long]0
    foreach ($actionName in $actionNames) {
        $requiredMask = $requiredMask -bor [long](Get-AzDoSecurityNamespaceActionBit -Namespace $securityNamespace -ActionName $actionName)
    }

    $token = "repoV2/$projectId/$repositoryId"
    $existing = Get-AzDoAccessControlEntry -NamespaceId $securityNamespace.Id -Token $token -Descriptor $descriptor
    $existingAllow = [long](Get-OptionalObjectPropertyValue -InputObject $existing -PropertyName 'allow')
    $existingDeny = [long](Get-OptionalObjectPropertyValue -InputObject $existing -PropertyName 'deny')
    $missingAllow = ($existingAllow -band $requiredMask) -ne $requiredMask
    $hasDeny = ($existingDeny -band $requiredMask) -ne 0
    if (-not $missingAllow -and -not $hasDeny) {
        return $null
    }

    return [pscustomobject]@{
        Action = if ($hasDeny) { 'Update' } else { 'Grant' }
        Resource = 'Azure DevOps Build Service permission'
        Target = "$($SelectedProject.Name)/$($Repository.Name)"
        Details = "Grant Build Service $($actionNames -join ', ') on the repository$(if ($hasDeny) { ' and clear any conflicting deny bits' })."
    }
}

function Get-AzDoSetupPipelinePermissionChanges {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns repository access changes for multiple pipeline definitions.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][object[]]$PipelineDefinitions,
        [Parameter(Mandatory)][object[]]$Repositories
    )

    $changes = [System.Collections.Generic.List[object]]::new()
    foreach ($repository in $Repositories) {
        $repositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'Id')
        $repositoryName = [string](Get-OptionalObjectPropertyValue -InputObject $repository -PropertyName 'Name')
        if ([string]::IsNullOrWhiteSpace($repositoryId) -or [string]::IsNullOrWhiteSpace($repositoryName)) {
            throw 'Azure DevOps pipeline permission planning requires repository names and IDs.'
        }

        $resourceId = "$($SelectedProject.Id).$repositoryId"
        foreach ($pipeline in $PipelineDefinitions) {
            $pipelineId = [int](Get-OptionalObjectPropertyValue -InputObject $pipeline -PropertyName 'Id')
            $authorized = $false
            if ($pipelineId -gt 0) {
                $authorized = Test-AzDoPipelinePermissionAuthorized `
                    -Organization $OrganizationName `
                    -Project $SelectedProject.Name `
                    -ResourceType 'repository' `
                    -ResourceId $resourceId `
                    -PipelineId $pipelineId
            }
            if (-not $authorized) {
                $changes.Add([pscustomobject]@{
                        Action = 'Authorize'
                        Resource = 'Azure DevOps pipeline repository permission'
                        Target = "$($SelectedProject.Name)/$repositoryName/$($pipeline.Name)"
                        Details = "Authorize pipeline '$($pipeline.Name)' to access repository '$repositoryName'."
                    })
            }
        }
    }

    return $changes.ToArray()
}

function Get-AzDoSetupServiceEndpointPlan {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][object]$EnvironmentConfiguration
    )

    $credentials = Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'Credentials'
    $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'ShortName')
    $authType = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'AuthType')
    $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ApplicationId')
    $environmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'Url')
    $clientSecret = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ClientSecret')
    $rotateSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'RotateSecret')
    $isExistingServiceConnection = [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'IsExistingServiceConnection')

    $endpoints = @()
    try {
        $endpoints = @(Get-VSTeamServiceEndpoint -ProjectName $ProjectName -ErrorAction Stop)
    }
    catch {
        if (-not (Test-SetupResourceNotFound -ErrorRecord $_)) {
            throw
        }
    }
    $existingEndpoint = $endpoints |
        Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -eq $environmentName } |
        Select-Object -First 1

    if ($isExistingServiceConnection) {
        $change = if ($existingEndpoint) {
            $null
        }
        else {
            [pscustomobject]@{
                Action = 'Review'
                Resource = 'Azure DevOps service connection'
                Target = "$ProjectName/$environmentName"
                Details = "The selected existing service connection '$environmentName' was not found. Setup will not create or replace it; verify the connection and authorize its pipelines."
            }
        }
        return [pscustomobject]@{
            Endpoint = $existingEndpoint
            Change = $change
            WillChange = $false
        }
    }

    $action = 'Create'
    $details = "Create the $authType service connection '$environmentName' for Dataverse URL '$environmentUrl' using Entra application '$applicationId'."
    if ($existingEndpoint) {
        $existingAuthorization = Get-OptionalObjectPropertyValue -InputObject $existingEndpoint -PropertyName 'authorization'
        $existingParameters = Get-OptionalObjectPropertyValue -InputObject $existingAuthorization -PropertyName 'parameters'
        $existingApplicationId = [string](Get-OptionalObjectPropertyValue -InputObject $existingParameters -PropertyName 'applicationId')
        if ([string]::IsNullOrWhiteSpace($existingApplicationId)) {
            $existingApplicationId = [string](Get-OptionalObjectPropertyValue -InputObject $existingParameters -PropertyName 'serviceprincipalid')
        }
        $existingAuthType = if ([string](Get-OptionalObjectPropertyValue -InputObject $existingAuthorization -PropertyName 'scheme') -eq 'WorkloadIdentityFederation') {
            'WIF'
        }
        else {
            'Secret'
        }
        $existingUrl = [string](Get-OptionalObjectPropertyValue -InputObject $existingEndpoint -PropertyName 'url')
        $bindingChanged = (
            (ConvertTo-NormalizedEnvironmentUrl -Url $existingUrl) -ne
            (ConvertTo-NormalizedEnvironmentUrl -Url $environmentUrl) -or
            $existingApplicationId -ne $applicationId -or
            $existingAuthType -ne $authType
        )
        $secretWillBeWritten = $authType -eq 'Secret' -and (
            -not [string]::IsNullOrWhiteSpace($clientSecret) -or $rotateSecret
        )
        if (-not $bindingChanged -and -not $secretWillBeWritten) {
            return [pscustomobject]@{
                Endpoint = $existingEndpoint
                Change = $null
                WillChange = $false
            }
        }

        $action = 'Update'
        $details = "Replace service connection '$environmentName' for Dataverse URL '$environmentUrl' using Entra application '$applicationId'. The current connection will be removed before its replacement is created."
    }

    if ($authType -eq 'Secret' -and ($rotateSecret -or -not [string]::IsNullOrWhiteSpace($clientSecret))) {
        $details += ' A client secret will be stored; its value is hidden and cannot be compared with the current secret.'
    }
    $change = [pscustomobject]@{
        Action = $action
        Resource = 'Azure DevOps service connection'
        Target = "$ProjectName/$environmentName"
        Details = $details
    }
    return [pscustomobject]@{
        Endpoint = $existingEndpoint
        Change = $change
        WillChange = $true
    }
}

function Get-AzDoSetupResourcePipelinePermissionChanges {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns resource access changes for multiple pipeline definitions.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][ValidateSet('endpoint', 'environment', 'variablegroup')][string]$ResourceType,
        [Parameter(Mandatory)][string]$ResourceName,
        [Parameter(Mandatory)][string]$Target,
        [Parameter()][AllowEmptyString()][string]$ResourceId,
        [Parameter()][bool]$ForceAuthorize = $false,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$PipelineDefinitions
    )

    $changes = [System.Collections.Generic.List[object]]::new()
    foreach ($pipeline in $PipelineDefinitions) {
        $pipelineName = [string](Get-OptionalObjectPropertyValue -InputObject $pipeline -PropertyName 'Name')
        $pipelineId = [int](Get-OptionalObjectPropertyValue -InputObject $pipeline -PropertyName 'Id')
        $authorized = $false
        if (-not $ForceAuthorize -and $pipelineId -gt 0 -and -not [string]::IsNullOrWhiteSpace($ResourceId)) {
            $authorized = Test-AzDoPipelinePermissionAuthorized `
                -Organization $OrganizationName `
                -Project $SelectedProject.Name `
                -ResourceType $ResourceType `
                -ResourceId $ResourceId `
                -PipelineId $pipelineId
        }
        if (-not $authorized) {
            $changes.Add([pscustomobject]@{
                    Action = 'Authorize'
                    Resource = "Azure DevOps pipeline $ResourceName permission"
                    Target = "$Target/$pipelineName"
                    Details = "Authorize pipeline '$pipelineName' to use $ResourceName '$Target'."
                })
        }
    }
    return $changes.ToArray()
}

function Get-AzDoSetupResourceChange {
    <#
    .SYNOPSIS
    Describes Azure DevOps and Dataverse changes deferred until setup is applied.
    .DESCRIPTION
    The plan contains resource names and settings only; credential values are omitted.
    When SharedRepositoryState is supplied, shared-repository creation, the pending
    history update and backup choice deferred until Apply, and early operations that
    already ran before preview are disclosed.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$BranchStates,
        [Parameter(Mandatory)][string]$OrganizationName,
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter()][System.Collections.IDictionary]$SharedRepositoryState,
        [Parameter()][AllowEmptyCollection()][string[]]$InstalledExtensionsDuringSetup = @(),
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$RuntimeValueRequirements,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$PlaywrightConfiguration,
        [Parameter()][AllowEmptyCollection()][string[]]$PlaywrightAccounts = @(),
        [Parameter()][bool]$IsNewRepository = $false
    )

    $changes = [System.Collections.Generic.List[object]]::new()
    foreach ($extension in $InstalledExtensionsDuringSetup | Select-Object -Unique) {
        $changes.Add([pscustomobject]@{
                Action   = 'Already applied'
                Resource = 'Azure DevOps organization extension'
                Target   = $extension
                Details  = 'Installed during setup before preview; the extension remains if setup is stopped.'
            })
    }

    if ([bool](Get-OptionalObjectPropertyValue -InputObject $SelectedProject -PropertyName 'CreatedDuringSetup')) {
        $changes.Add([pscustomobject]@{
                Action   = 'Already applied'
                Resource = 'Azure DevOps project'
                Target   = $SelectedProject.Name
                Details  = 'Created during project selection before preview; the selected process template and visibility are not changed by Apply.'
            })
    }
    if ($IsNewRepository) {
        $changes.Add([pscustomobject]@{
                Action   = 'Already applied'
                Resource = 'Azure Repos application repository'
                Target   = "$($SelectedProject.Name)/$($MainRepo.Name)"
                Details  = 'Created during repository selection before preview; Apply publishes the reviewed setup files to this repository.'
            })
    }
    if ($SharedRepositoryState) {
        $sharedName = if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Name'))) {
            $SharedRepositoryName
        }
        else {
            [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Name')
        }
        $sharedReference = [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Reference')
        if ([string]::IsNullOrWhiteSpace($sharedReference)) {
            $sharedReference = [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Ref')
        }
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'CreatedDuringSetup')) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Shared repository'
                    Target   = $sharedName
                    Details  = 'Created during setup before preview; Apply reuses it and does not create another.'
                })
        }
        $versionUpdatedDuringSetup = [bool](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'VersionUpdatedDuringSetup')
        $pendingUpdate = [bool](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'PendingUpdate')
        $updateStatus = [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'UpdateStatus')
        $updateStrategy = [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'UpdateStrategy')
        if ($versionUpdatedDuringSetup) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Shared repository history'
                    Target   = $sharedName
                    Details  = "Updated during setup using strategy '$updateStrategy' ($updateStatus); Apply uses the updated template source."
                })
        }
        elseif ($pendingUpdate) {
            $strategyDetails = switch ($updateStrategy) {
                'Seed' { [pscustomobject]@{ Action = 'Seed'; Details = "During Apply, seed the empty shared repository from '$sharedReference'." } }
                'FastForward' { [pscustomobject]@{ Action = 'Fast-forward'; Details = "During Apply, fast-forward the shared repository to '$sharedReference'." } }
                'Rebase' { [pscustomobject]@{ Action = 'Rebase'; Details = "During Apply, rebase the shared repository onto '$sharedReference'." } }
                'Reset' { [pscustomobject]@{ Action = 'Reset'; Details = "During Apply, reset the shared repository to '$sharedReference' (force push)." } }
                'LeaveUnchanged' { $null }
                'None' { $null }
                default {
                    [pscustomobject]@{
                        Action  = 'Review'
                        Details = "$updateStatus Choose the update strategy in the guided menu."
                    }
                }
            }
            if ($strategyDetails) {
                $changes.Add([pscustomobject]@{
                        Action   = $strategyDetails.Action
                        Resource = 'Shared repository history'
                        Target   = "$sharedName@$sharedReference"
                        Details  = $strategyDetails.Details
                    })
                if (
                    $updateStrategy -in @('Rebase', 'Reset') -and
                    [bool](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'CreateBackupBeforeUpdate')
                ) {
                    $changes.Add([pscustomobject]@{
                            Action   = 'Create'
                            Resource = 'Shared repository backup branch'
                            Target   = $sharedName
                            Details  = "During Apply, create a backup branch from the current default branch immediately before the $updateStrategy rewrite. The backup preserves only this shared repository's history."
                        })
                }
            }
        }
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'BackupBranchCreatedDuringSetup')) {
            $backupBranch = [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'BackupBranchName')
            $backupSourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'BackupSourceBranch')
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Shared repository backup branch'
                    Target   = "$sharedName/$backupBranch"
                    Details  = "Created during Apply from shared repository branch '$backupSourceBranch' before the history rewrite."
                })
        }
    }
    $yamlFiles = @(
        'pipelines/BUILD.yml',
        'pipelines/EXPORT.yml',
        'pipelines/IMPORT.yml'
    )
    $yamlFiles += @($BranchStates |
        Where-Object { @($_.DeploymentEnvironments).Count -gt 0 } |
        ForEach-Object { "pipelines/DEPLOY-$($_.BranchName).yml" })
    if (@($BranchStates | Where-Object { @($_.DeploymentEnvironments).Count -gt 0 }).Count -gt 0) {
        $yamlFiles += 'pipelines/COMPARE.yml'
    }
    $pipelineNames = @($yamlFiles | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_) } | Select-Object -Unique)

    $pipelineDefaultBranch = [string](Get-OptionalObjectPropertyValue -InputObject $MainRepo -PropertyName 'defaultBranch')
    if ([string]::IsNullOrWhiteSpace($pipelineDefaultBranch)) {
        $pipelineDefaultBranch = 'main'
    }

    $pipelinePlan = Get-AzDoSetupPipelineDefinitionPlan `
        -ProjectName $SelectedProject.Name `
        -Repository $MainRepo `
        -YamlFiles $yamlFiles `
        -DefaultBranch $pipelineDefaultBranch
    foreach ($pipelineChange in $pipelinePlan.Changes) {
        $changes.Add($pipelineChange)
    }
    $buildServicePermissionChange = Get-AzDoSetupBuildServicePermissionChange -SelectedProject $SelectedProject -Repository $MainRepo
    if ($buildServicePermissionChange) {
        $changes.Add($buildServicePermissionChange)
    }

    $sharedRepositoryObject = Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Repository'
    $sharedRepositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Id')
    if ([string]::IsNullOrWhiteSpace($sharedRepositoryId)) {
        $sharedRepositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $sharedRepositoryObject -PropertyName 'Id')
    }
    if ([string]::IsNullOrWhiteSpace($sharedRepositoryId)) {
        $sharedRepositoryObject = @(Get-VSTeamGitRepository -ProjectName $SelectedProject.Name -ErrorAction Stop |
                Where-Object { $_.Name -eq $SharedRepositoryName } |
                Select-Object -First 1)
        if ($sharedRepositoryObject.Count -gt 0) {
            $sharedRepositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $sharedRepositoryObject[0] -PropertyName 'Id')
        }
    }
    if ([string]::IsNullOrWhiteSpace($sharedRepositoryId)) {
        throw "Could not determine the Azure DevOps shared repository ID for '$SharedRepositoryName' in project '$($SelectedProject.Name)'."
    }
    $repositoryPermissionTargets = @(
        $MainRepo
        [pscustomobject]@{ Name = $SharedRepositoryName; Id = $sharedRepositoryId }
    )
    $repositoryPermissionChanges = @(Get-AzDoSetupPipelinePermissionChanges `
            -OrganizationName $OrganizationName `
            -SelectedProject $SelectedProject `
            -PipelineDefinitions @($pipelinePlan.Definitions) `
            -Repositories $repositoryPermissionTargets)
    foreach ($permissionChange in $repositoryPermissionChanges) {
        $changes.Add($permissionChange)
    }

    $environmentTargets = [System.Collections.Generic.List[object]]::new()
    foreach ($branchState in $BranchStates) {
        $existingDevEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingDevEnvironment'
        if ($branchState.DevEnvironmentConfiguration) {
            $environmentTargets.Add([pscustomobject]@{
                    Role                     = 'DEV'
                    EnvironmentConfiguration = $branchState.DevEnvironmentConfiguration
                    ExistingConfiguration    = $existingDevEnvironment
                    PipelineName             = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'EXPORT'
                    IsDevelopmentEnvironment = $true
                    IsBuildValidationEnvironment = $false
                    RequireDeploymentApproval = $false
                })
        }

        if ($branchState.BuildValidationEnabled -and $branchState.BuildValidationEnvironmentConfiguration) {
            $existingBuildEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingBuildValidationEnvironment'
            $environmentTargets.Add([pscustomobject]@{
                    Role                     = 'BUILD validation'
                    EnvironmentConfiguration = $branchState.BuildValidationEnvironmentConfiguration
                    ExistingConfiguration    = $existingBuildEnvironment
                    PipelineName             = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'BUILD'
                    IsDevelopmentEnvironment = $false
                    IsBuildValidationEnvironment = $true
                    RequireDeploymentApproval = $false
                })
        }

        foreach ($environment in @($branchState.DeploymentEnvironments)) {
            $existingDeploymentEnvironment = @(
                (Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingDeploymentEnvironments') |
                    Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') -ieq
                        [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
                    }
            ) | Select-Object -First 1
            $environmentTargets.Add([pscustomobject]@{
                    Role                     = 'Deployment'
                    EnvironmentConfiguration = $environment
                    ExistingConfiguration    = $existingDeploymentEnvironment
                    PipelineName             = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName "DEPLOY-$($branchState.BranchName)"
                    IsDevelopmentEnvironment = $false
                    IsBuildValidationEnvironment = $false
                    RequireDeploymentApproval = $true
                })
        }
    }

    $annotatedImmediateEntraWrites = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($environment in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates $BranchStates)) {
        $credentials = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Credentials'
        if (-not $credentials) {
            continue
        }

        $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ApplicationId')
        $applicationName = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'Name')
        $tenantId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'TenantId')
        $credentialTarget = "$applicationName ($applicationId)"
        $identityKey = "$tenantId|$applicationId"
        if (
            [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'CreatedDuringSetup') -and
            $annotatedImmediateEntraWrites.Add("application|$identityKey")
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Entra app registration'
                    Target   = $credentialTarget
                    Details  = "Created in tenant '$tenantId' during credential selection before preview; Apply reuses it."
                })
        }
        if (
            [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ServicePrincipalCreatedDuringSetup') -and
            $annotatedImmediateEntraWrites.Add("service-principal|$identityKey")
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Entra service principal'
                    Target   = $credentialTarget
                    Details  = "Created in tenant '$tenantId' during credential selection before preview; it remains if setup is stopped."
                })
        }
        if (
            [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'SecretCreatedDuringSetup') -and
            $annotatedImmediateEntraWrites.Add("secret|$identityKey")
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Entra client secret'
                    Target   = $credentialTarget
                    Details  = "Generated for this application in tenant '$tenantId' before preview. Its value cannot be read back or backed up; any previous secret remains."
                })
        }
    }

    foreach ($environmentTarget in $environmentTargets) {
        $environment = $environmentTarget.EnvironmentConfiguration
        $environmentName = [string]$environment.ShortName
        $credentials = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Credentials'
        if (-not $credentials) {
            throw "No credentials were captured for Azure DevOps environment '$environmentName'."
        }

        $authType = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'AuthType')
        $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ApplicationId')
        $applicationName = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'Name')
        $tenantId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'TenantId')
        $serviceAccountUPN = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountUPN')
        $serviceAccountBusinessUnit = ([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountBusinessUnit')).Trim()
        $powerPlatformEnvironmentId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PowerPlatformEnvironmentId'))
        if (-not $RequiresDataverse) {
            if (-not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId $powerPlatformEnvironmentId)) {
                throw "No valid Power Platform environment ID was captured for Azure DevOps environment '$environmentName'."
            }
            if ($authType -ne 'Secret') {
                throw "Dataverse-independent Azure DevOps environment '$environmentName' requires client-secret authentication."
            }
        }
        $serviceEndpointPlan = $null
        if ($RequiresDataverse) {
            $serviceEndpointPlan = Get-AzDoSetupServiceEndpointPlan `
                -ProjectName $SelectedProject.Name `
                -EnvironmentConfiguration $environment
            if ($serviceEndpointPlan.Change) {
                $changes.Add($serviceEndpointPlan.Change)
            }

            if (
                -not [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'IsExistingServiceConnection') -and
                $authType -eq 'WIF' -and
                (
                    [bool]$serviceEndpointPlan.WillChange -or
                    (Test-SetupFederationChanged -Configuration $environment -ExistingConfiguration $environmentTarget.ExistingConfiguration)
                )
            ) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Create'
                        Resource = 'Entra federated identity credential'
                        Target   = "$($SelectedProject.Name)/$environmentName"
                        Details  = "Configure Entra app '$applicationName' (client ID $applicationId, tenant $tenantId) for service connection '$environmentName' and Dataverse URL '$($environment.Url)'. Azure DevOps generates the issuer and subject when the service connection is created."
                    })
            }
        }

        $permissionPipelineNames = @($environmentTarget.PipelineName)
        if ($environmentTarget.IsDevelopmentEnvironment -and $pipelineNames -contains 'IMPORT') {
            $permissionPipelineNames += Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'IMPORT'
        }
        if ($pipelineNames -contains 'COMPARE') {
            $permissionPipelineNames += Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'COMPARE'
        }
        $permissionPipelineNames = @($permissionPipelineNames | Select-Object -Unique)
        $permissionPipelines = @($pipelinePlan.Definitions |
            Where-Object { $permissionPipelineNames -contains [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Name') })
        if ($RequiresDataverse) {
            $serviceEndpointId = [string](Get-OptionalObjectPropertyValue -InputObject $serviceEndpointPlan.Endpoint -PropertyName 'id')
            $isMissingSelectedEndpoint = (
                $serviceEndpointPlan.Change -and
                [string](Get-OptionalObjectPropertyValue -InputObject $serviceEndpointPlan.Change -PropertyName 'Action') -eq 'Review'
            )
            $endpointPermissionChanges = if ($isMissingSelectedEndpoint) {
                @()
            }
            else {
                @(Get-AzDoSetupResourcePipelinePermissionChanges `
                        -OrganizationName $OrganizationName `
                        -SelectedProject $SelectedProject `
                        -ResourceType 'endpoint' `
                        -ResourceName 'service connection' `
                        -Target "$($SelectedProject.Name)/$environmentName" `
                        -ResourceId $serviceEndpointId `
                        -ForceAuthorize ([bool]$serviceEndpointPlan.WillChange) `
                        -PipelineDefinitions $permissionPipelines)
            }
            foreach ($permissionChange in $endpointPermissionChanges) {
                $changes.Add($permissionChange)
            }
        }

        if (-not $environmentTarget.IsDevelopmentEnvironment) {
            $existingPipelineEnvironment = @(Get-AzDoEnvironmentByName `
                    -Organization $OrganizationName `
                    -Project $SelectedProject.Name `
                    -EnvironmentName $environmentName | Select-Object -First 1)
            if ($existingPipelineEnvironment.Count -eq 0) {
                $changes.Add([pscustomobject]@{
                    Action   = 'Create'
                    Resource = 'Azure DevOps environment'
                    Target   = "$($SelectedProject.Name)/$environmentName"
                    Details  = "Create the environment and authorize pipeline '$($environmentTarget.PipelineName)' when available."
                })
            }
            $environmentId = ''
            if ($existingPipelineEnvironment.Count -gt 0) {
                $environmentId = [string](Get-OptionalObjectPropertyValue -InputObject $existingPipelineEnvironment[0] -PropertyName 'id')
            }
            $environmentPermissionChanges = @(Get-AzDoSetupResourcePipelinePermissionChanges `
                    -OrganizationName $OrganizationName `
                    -SelectedProject $SelectedProject `
                    -ResourceType 'environment' `
                    -ResourceName 'environment' `
                    -Target "$($SelectedProject.Name)/$environmentName" `
                    -ResourceId $environmentId `
                    -ForceAuthorize ($existingPipelineEnvironment.Count -eq 0) `
                    -PipelineDefinitions $permissionPipelines)
            foreach ($permissionChange in $environmentPermissionChanges) {
                $changes.Add($permissionChange)
            }
        }

        $variableGroupName = "Environment-$environmentName"
        $runtimeValueWriteSetParameters = @{ EnvironmentConfiguration = $environment }
        if ($PSBoundParameters.ContainsKey('RuntimeValueRequirements')) {
            $runtimeValueWriteSetParameters.RuntimeValueRequirements = $RuntimeValueRequirements
        }
        if (@($PlaywrightAccounts).Count -gt 0 -and
            (Test-SetupPlaywrightEnvironmentSelected -Configuration $PlaywrightConfiguration -EnvironmentName $environmentName)) {
            $runtimeValueWriteSetParameters.PlaywrightAccounts = @($PlaywrightAccounts)
            $runtimeValueWriteSetParameters.PlaywrightAuthentication = Get-SetupPlaywrightAuthentication -Configuration $PlaywrightConfiguration
        }
        $runtimeValueWriteSet = Get-SetupDataverseRuntimeValueWriteSet @runtimeValueWriteSetParameters
        $runtimeVariableNames = @($runtimeValueWriteSet.Variables.Keys | ForEach-Object { [string]$_ } | Sort-Object -Unique)
        $runtimeSecretNames = @($runtimeValueWriteSet.SecretVariables.Keys | ForEach-Object { [string]$_ } | Sort-Object -Unique)
        $runtimeDeleteNames = @($runtimeValueWriteSet.VariablesToDelete | ForEach-Object { [string]$_ } | Sort-Object -Unique)
        $existingVariableGroup = @(Get-AzDoVariableGroupByName -ProjectName $SelectedProject.Name -GroupName $variableGroupName -ErrorAction Stop | Select-Object -First 1)
        if ($existingVariableGroup.Count -eq 0) {
            $seedVariables = if ($RequiresDataverse) {
                Get-AzDoDataverseVariableGroupSeedVariables `
                    -ServiceAccountUPN ([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountUPN')) `
                    -ServiceAccountBusinessUnit $serviceAccountBusinessUnit
            }
            else {
                @{
                    'POWER_PLATFORM_ENVIRONMENT_ID' = $powerPlatformEnvironmentId
                    'AZURE_CLIENT_ID'               = $applicationId
                    'AZURE_TENANT_ID'               = $tenantId
                }
            }
            $seedValuesDisplay = ($seedVariables.Keys | Sort-Object | ForEach-Object {
                    $valueDisplay = ConvertTo-Json -InputObject ([string]$seedVariables[$_]) -Compress
                    "'$_' = $valueDisplay"
                }) -join '; '
            $changes.Add([pscustomobject]@{
                    Action   = 'Create'
                    Resource = 'Azure DevOps variable group'
                    Target   = "$($SelectedProject.Name)/$variableGroupName"
                    Details  = "Create variable group '$variableGroupName' with seed values: $seedValuesDisplay. Runtime variable and secret changes are listed separately."
                })
        }
        elseif ($RequiresDataverse) {
            $existingBusinessUnitVariable = Get-AzDoVariableGroupVariable -VariableGroup $existingVariableGroup[0] -VariableName 'DataverseServiceAccountBusinessUnit'
            $existingBusinessUnitValue = Get-OptionalObjectPropertyValue -InputObject $existingBusinessUnitVariable -PropertyName 'value'
            $existingBusinessUnitIsSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $existingBusinessUnitVariable -PropertyName 'isSecret')
            if (-not [string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                $businessUnitVariableChanged = if ($null -eq $existingBusinessUnitVariable) {
                    $true
                }
                else {
                    $existingBusinessUnitIsSecret -or
                    -not [string]::Equals([string]$existingBusinessUnitValue, $serviceAccountBusinessUnit, [System.StringComparison]::Ordinal)
                }
                if ($businessUnitVariableChanged) {
                    $valueDisplay = ConvertTo-Json -InputObject ([string]$serviceAccountBusinessUnit) -Compress
                    $changes.Add([pscustomobject]@{
                            Action   = if ($null -eq $existingBusinessUnitVariable) { 'Create' } else { 'Update' }
                            Resource = 'Azure DevOps variable group variable'
                            Target   = "$($SelectedProject.Name)/$variableGroupName"
                            Details  = "Set variable 'DataverseServiceAccountBusinessUnit' to $valueDisplay."
                        })
                }
            }
            elseif (
                $null -ne $existingBusinessUnitVariable -and
                ($existingBusinessUnitIsSecret -or -not [string]::IsNullOrWhiteSpace([string]$existingBusinessUnitValue))
            ) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Remove'
                        Resource = 'Azure DevOps variable group variable'
                        Target   = "$($SelectedProject.Name)/$variableGroupName"
                        Details  = "Remove variable 'DataverseServiceAccountBusinessUnit' so the service account uses the root business unit."
                    })
            }
        }
        if (-not $RequiresDataverse) {
            $identityVariables = [ordered]@{
                'POWER_PLATFORM_ENVIRONMENT_ID' = $powerPlatformEnvironmentId
                'AZURE_CLIENT_ID'               = $applicationId
                'AZURE_TENANT_ID'               = $tenantId
            }
            foreach ($identityVariableName in $identityVariables.Keys) {
                $existingIdentityVariable = if ($existingVariableGroup.Count -gt 0) {
                    Get-AzDoVariableGroupVariable -VariableGroup $existingVariableGroup[0] -VariableName $identityVariableName
                }
                else {
                    $null
                }
                $existingIdentityValue = Get-OptionalObjectPropertyValue -InputObject $existingIdentityVariable -PropertyName 'value'
                $existingIdentityIsSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $existingIdentityVariable -PropertyName 'isSecret')
                if (
                    $null -eq $existingIdentityVariable -or
                    $existingIdentityIsSecret -or
                    -not [string]::Equals([string]$existingIdentityValue, [string]$identityVariables[$identityVariableName], [System.StringComparison]::Ordinal)
                ) {
                    $valueDisplay = ConvertTo-Json -InputObject ([string]$identityVariables[$identityVariableName]) -Compress
                    $changes.Add([pscustomobject]@{
                            Action   = if ($null -eq $existingIdentityVariable) { 'Create' } else { 'Update' }
                            Resource = 'Azure DevOps variable group variable'
                            Target   = "$($SelectedProject.Name)/$variableGroupName"
                            Details  = "Set variable '$identityVariableName' to $valueDisplay for Power Platform environment '$powerPlatformEnvironmentId'."
                        })
                }
            }
            $hasClientSecret = -not [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ClientSecret'))
            $rotateSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'RotateSecret')
            if ($hasClientSecret -or $rotateSecret) {
                $existingSecretVariable = if ($existingVariableGroup.Count -gt 0) {
                    Get-AzDoVariableGroupVariable -VariableGroup $existingVariableGroup[0] -VariableName 'AZURE_CLIENT_SECRET'
                }
                else {
                    $null
                }
                $changes.Add([pscustomobject]@{
                        Action   = if ($null -eq $existingSecretVariable) { 'Create' } else { 'Update' }
                        Resource = 'Azure DevOps variable group secret'
                        Target   = "$($SelectedProject.Name)/$variableGroupName"
                        Details  = "Set secret 'AZURE_CLIENT_SECRET' for Entra application '$applicationId'; its value is hidden and cannot be compared with the existing value."
                    })
            }
        }
        foreach ($runtimeVariableName in $runtimeVariableNames) {
            $existingVariable = if ($existingVariableGroup.Count -gt 0) {
                Get-AzDoVariableGroupVariable -VariableGroup $existingVariableGroup[0] -VariableName $runtimeVariableName
            } else {
                $null
            }
            $existingValue = Get-OptionalObjectPropertyValue -InputObject $existingVariable -PropertyName 'value'
            $existingIsSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $existingVariable -PropertyName 'isSecret')
            if (
                $null -eq $existingVariable -or
                $existingIsSecret -or
                -not [string]::Equals([string]$existingValue, [string]$runtimeValueWriteSet.Variables[$runtimeVariableName], [System.StringComparison]::Ordinal)
            ) {
                $valueDisplay = ConvertTo-Json -InputObject ([string]$runtimeValueWriteSet.Variables[$runtimeVariableName]) -Compress
                $environmentLabel = if ($RequiresDataverse) { "Dataverse URL '$($environment.Url)'" } else { "Power Platform environment '$powerPlatformEnvironmentId'" }
                $changes.Add([pscustomobject]@{
                        Action   = if ($null -eq $existingVariable) { 'Create' } else { 'Update' }
                        Resource = 'Azure DevOps variable group variable'
                        Target   = "$($SelectedProject.Name)/$variableGroupName"
                        Details  = "Set runtime variable '$runtimeVariableName' to $valueDisplay for $environmentLabel."
                    })
            }
        }

        foreach ($runtimeVariableName in $runtimeSecretNames) {
            $existingVariable = if ($existingVariableGroup.Count -gt 0) {
                Get-AzDoVariableGroupVariable -VariableGroup $existingVariableGroup[0] -VariableName $runtimeVariableName
            } else {
                $null
            }
            $changes.Add([pscustomobject]@{
                    Action   = if ($null -eq $existingVariable) { 'Create' } else { 'Update' }
                    Resource = 'Azure DevOps variable group secret'
                    Target   = "$($SelectedProject.Name)/$variableGroupName"
                    Details  = "Set runtime secret '$runtimeVariableName'; its value is hidden and cannot be compared with the existing value."
                })
        }

        foreach ($runtimeVariableName in $runtimeDeleteNames) {
            $existingVariable = if ($existingVariableGroup.Count -gt 0) {
                Get-AzDoVariableGroupVariable -VariableGroup $existingVariableGroup[0] -VariableName $runtimeVariableName
            } else {
                $null
            }
            if ($null -ne $existingVariable) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Remove'
                        Resource = if ([bool](Get-OptionalObjectPropertyValue -InputObject $existingVariable -PropertyName 'isSecret')) { 'Azure DevOps variable group secret' } else { 'Azure DevOps variable group variable' }
                        Target   = "$($SelectedProject.Name)/$variableGroupName"
                        Details  = "Remove obsolete runtime value '$runtimeVariableName'."
                    })
            }
        }

        if ($existingVariableGroup.Count -gt 0) {
            $groupId = [string](Get-OptionalObjectPropertyValue -InputObject $existingVariableGroup[0] -PropertyName 'id')
            $existingChecks = @(Get-AzDoVariableGroupChecks `
                    -Organization $OrganizationName `
                    -Project $SelectedProject.Name `
                    -VariableGroupId $groupId)
        }
        else {
            $existingChecks = @()
        }
        $hasExclusiveLock = @($existingChecks | Where-Object { $_.type.name -eq 'ExclusiveLock' }).Count -gt 0
        if (-not $hasExclusiveLock) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Create'
                    Resource = 'Azure DevOps ExclusiveLock check'
                    Target   = "$($SelectedProject.Name)/$variableGroupName"
                    Details  = 'Add an ExclusiveLock check to serialize use of the environment variable group.'
                })
        }
        $hasApproval = @($existingChecks | Where-Object { $_.type.name -eq 'Approval' }).Count -gt 0
        if ($environmentTarget.RequireDeploymentApproval -and -not $hasApproval) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Create'
                    Resource = 'Azure DevOps approval check'
                    Target   = "$($SelectedProject.Name)/$variableGroupName"
                    Details  = "Create the deployment-approver team if missing, add the signed-in user, and add an Approval check for pipeline '$($environmentTarget.PipelineName)'."
                })
        }
        $variableGroupId = if ($existingVariableGroup.Count -gt 0) {
            [string](Get-OptionalObjectPropertyValue -InputObject $existingVariableGroup[0] -PropertyName 'id')
        }
        else {
            ''
        }
        $variableGroupPermissionChanges = @(Get-AzDoSetupResourcePipelinePermissionChanges `
                -OrganizationName $OrganizationName `
                -SelectedProject $SelectedProject `
                -ResourceType 'variablegroup' `
                -ResourceName 'variable group' `
                -Target "$($SelectedProject.Name)/$variableGroupName" `
                -ResourceId $variableGroupId `
                -ForceAuthorize ($existingVariableGroup.Count -eq 0) `
                -PipelineDefinitions $permissionPipelines)
        foreach ($permissionChange in $variableGroupPermissionChanges) {
            $changes.Add($permissionChange)
        }
        if ($RequiresDataverse) {
            $principalChanges = @(Get-SetupDataversePrincipalChangePlan `
                    -EnvironmentUrl ([string]$environment.Url) `
                    -EnvironmentName $environmentName `
                    -ApplicationId $applicationId `
                    -ServiceAccountUPN $serviceAccountUPN `
                    -ServiceAccountBusinessUnit $serviceAccountBusinessUnit `
                    -TenantId $tenantId)
            foreach ($principalChange in $principalChanges) {
                $changes.Add($principalChange)
            }
        }
    }

    return @($changes.ToArray())
}

function Invoke-AzDoSetupPostApply {
    <#
    .SYNOPSIS
    Registers pipelines, grants resource permissions, and applies environment settings.
    .DESCRIPTION
    Runs as part of the guided Apply action so non-skipped failures return to the menu.
    Existing pipeline and environment helpers reconcile resources when Apply is retried.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'SharedRepository', Justification = 'Captured by nested pipeline-permission callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'OrganizationName', Justification = 'Captured by nested pipeline-permission and environment callbacks.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$SetupResult,
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][object]$SharedRepository,
        [Parameter(Mandatory)][string]$OrganizationName
    )

    $branchStates = @($SetupResult.BranchStates)
    $environmentValueSources = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'EnvironmentValueSources'
    $warningSuppressions = @(Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'WarningSuppressions')
    $publishResults = @(Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'PublishResults')
    $publishBranch = if ($publishResults.Count -gt 0) { [string](Get-OptionalObjectPropertyValue -InputObject $publishResults[0] -PropertyName 'BranchName') } else { '' }
    if ([string]::IsNullOrWhiteSpace($publishBranch) -and $publishResults.Count -gt 0) {
        $publishBranch = [string](Get-OptionalObjectPropertyValue -InputObject $publishResults[0] -PropertyName 'ConfiguredBranch')
    }
    $preserveProviderValues = $publishResults.Count -gt 0 -and [string](Get-OptionalObjectPropertyValue -InputObject $publishResults[0] -PropertyName 'Mode') -eq 'PullRequest'
    $requiresDataverseValue = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'RequiresDataverse'
    $requiresDataverse = if ($null -eq $requiresDataverseValue) { $true } else { [bool]$requiresDataverseValue }
    $solutionData = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'SolutionData'
    $runtimeValueRequirements = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'RuntimeValueRequirements'
    if ($null -eq $runtimeValueRequirements) {
        $runtimeValueRequirements = Get-OptionalObjectPropertyValue -InputObject $solutionData -PropertyName 'RuntimeValueRequirements'
    }
    $playwrightConfiguration = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'Playwright'
    $playwrightAccounts = @(Get-OptionalObjectPropertyValue -InputObject $playwrightConfiguration -PropertyName 'accounts')
    $buildValidationEnabled = @($branchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0
    $script:yamlFiles = @(
        'pipelines/BUILD.yml',
        'pipelines/EXPORT.yml',
        'pipelines/IMPORT.yml'
    )
    if ($null -ne $playwrightConfiguration -and [bool](Get-OptionalObjectPropertyValue -InputObject $playwrightConfiguration -PropertyName 'enabled') -and
        [bool](Get-OptionalObjectPropertyValue -InputObject $playwrightConfiguration -PropertyName 'devWorkflow') -and
        $playwrightAccounts.Count -gt 0) {
        $script:yamlFiles += 'pipelines/TEST.yml'
    }
    $analysisConfigured = @($branchStates | Where-Object { @($_.DeploymentEnvironments).Count -gt 0 }).Count -gt 0
    if ($analysisConfigured) {
        $script:yamlFiles += 'pipelines/COMPARE.yml'
    }
    $script:yamlFiles += @($branchStates | Where-Object { @($_.DeploymentEnvironments).Count -gt 0 } | ForEach-Object { "pipelines/DEPLOY-$($_.BranchName).yml" })

    Write-Section -Message 'Ensuring Build Service has Contribute on main repo'
    Invoke-WithErrorHandling `
        -OperationName 'Setting Up Build Service Permissions' `
        -StatusMessage 'Granting build service permissions for the main repository...' `
        -CaptureOutputInPanel `
        -ScriptBlock {
            Initialize-AzDoBuildServiceRepositoryPermission `
                -ProjectName $SelectedProject.Name `
                -ProjectId $SelectedProject.Id `
                -RepositoryId $MainRepo.Id
        } | Out-Null

    Invoke-WithErrorHandling `
        -OperationName 'Creating Pipeline Definitions' `
        -StatusMessage 'Creating Azure DevOps pipeline definitions...' `
        -CaptureOutputInPanel `
        -ScriptBlock {
            Initialize-AzDoMainRepositoryPipeline `
                -Project $SelectedProject.Name `
                -Repository $MainRepo `
                -YamlFiles $script:yamlFiles `
                -FolderPath "\$($MainRepo.Name)"
        } | Out-Null

    Write-Section -Message 'Authorizing pipelines for repositories'
    Invoke-WithErrorHandling `
        -OperationName 'Authorizing Pipelines for Repositories' `
        -AllowSkip `
        -StatusMessage 'Authorizing pipelines to access the required repositories...' `
        -CaptureOutputInPanel `
        -ScriptBlock {
            $pipelineNames = @($script:yamlFiles | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_) } | Select-Object -Unique)
            $allPipelines = Get-VSTeamBuildDefinition -ProjectName $SelectedProject.Name
            $pipelineFolder = "\$($MainRepo.Name)"

            foreach ($name in $pipelineNames) {
                # Pipeline definitions are repository-qualified; authorize the same
                # names that Initialize-AzDoMainRepositoryPipeline created.
                $definitionName = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName $name
                $pipeline = $allPipelines | Where-Object { $_.name -eq $definitionName -and $_.path -eq $pipelineFolder } | Select-Object -First 1
                if ($pipeline) {
                    $mainRepoResourceId = "$($SelectedProject.Id).$($MainRepo.Id)"
                    Initialize-AzDoPipelinePermission -Organization $OrganizationName -Project $SelectedProject.Name -ResourceType 'repository' -ResourceId $mainRepoResourceId -PipelineId $pipeline.id

                    $sharedRepoResourceId = "$($SelectedProject.Id).$($SharedRepository.Id)"
                    Initialize-AzDoPipelinePermission -Organization $OrganizationName -Project $SelectedProject.Name -ResourceType 'repository' -ResourceId $sharedRepoResourceId -PipelineId $pipeline.id
                }
            }
        } | Out-Null

    $pipelineFolder = "\$($MainRepo.Name)"
    $allPipelines = Get-VSTeamBuildDefinition -ProjectName $SelectedProject.Name
    $buildPipelineName = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'BUILD'
    $exportPipelineName = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'EXPORT'
    $importPipelineName = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'IMPORT'
    $analysisPipelineName = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'COMPARE'
    $buildPipeline = $allPipelines | Where-Object { $_.name -eq $buildPipelineName -and $_.path -eq $pipelineFolder } | Select-Object -First 1
    $exportPipeline = $allPipelines | Where-Object { $_.name -eq $exportPipelineName -and $_.path -eq $pipelineFolder } | Select-Object -First 1
    $importPipeline = $allPipelines | Where-Object { $_.name -eq $importPipelineName -and $_.path -eq $pipelineFolder } | Select-Object -First 1
    $analysisPipeline = $allPipelines | Where-Object { $_.name -eq $analysisPipelineName -and $_.path -eq $pipelineFolder } | Select-Object -First 1
    $deployPipelinesByBranch = @{}
    foreach ($branchState in $branchStates) {
        $deployPipelineName = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName "DEPLOY-$($branchState.BranchName)"
        $deployPipeline = $allPipelines | Where-Object { $_.name -eq $deployPipelineName -and $_.path -eq $pipelineFolder } | Select-Object -First 1
        if ($deployPipeline) {
            $deployPipelinesByBranch[$branchState.BranchName] = $deployPipeline
        }
        elseif (@($branchState.DeploymentEnvironments).Count -gt 0) {
            Write-Warning "$deployPipelineName pipeline not found. Skipping some deployment authorizations for branch '$($branchState.BranchName)'."
        }
    }

    if (-not $exportPipeline) { Write-Warning 'EXPORT pipeline not found. Skipping some DEV authorizations.' }
    if (-not $importPipeline) { Write-Warning 'IMPORT pipeline not found. Skipping some DEV authorizations.' }
    if ($buildValidationEnabled -and -not $buildPipeline) { Write-Warning 'BUILD pipeline not found. Skipping some BUILD validation authorizations.' }
    if ($analysisConfigured -and -not $analysisPipeline) { Write-Warning 'COMPARE pipeline not found. Skipping some analysis authorizations.' }

    Write-Section -Message 'Configure DEV environments'
    $devBranchStates = @($branchStates | Where-Object { $_.DevEnvironmentConfiguration })
    if ($devBranchStates.Count -eq 0) {
        Write-Host 'No DEV environment configuration was captured in the wizard, so this step will be skipped.' -ForegroundColor Yellow
    }
    else {
        foreach ($branchState in $devBranchStates) {
            $deployPipeline = if ($deployPipelinesByBranch.ContainsKey($branchState.BranchName)) { $deployPipelinesByBranch[$branchState.BranchName] } else { $null }
            Invoke-WithErrorHandling `
                -OperationName "Applying DEV environment configuration for branch '$($branchState.BranchName)'" `
                -AllowSkip `
                -StatusMessage "Applying DEV environment configuration for branch '$($branchState.BranchName)'..." `
                -CaptureOutputInPanel `
                -ScriptBlock {
                    Set-AzDoEnvironmentConfiguration `
                        -EnvironmentConfiguration $branchState.DevEnvironmentConfiguration `
                        -OrganizationName $OrganizationName `
                        -ProjectName $SelectedProject.Name `
                        -ExportPipeline $exportPipeline `
                        -ImportPipeline $importPipeline `
                        -DeployPipeline $deployPipeline `
                        -AnalysisPipeline $analysisPipeline `
                        -RequiresDataverse $requiresDataverse `
                        -RuntimeValueRequirements $runtimeValueRequirements `
                        -PlaywrightAccounts $(if (Test-SetupPlaywrightEnvironmentSelected -Configuration $playwrightConfiguration -EnvironmentName $branchState.DevEnvironmentConfiguration.ShortName) { $playwrightAccounts } else { @() }) `
                        -PlaywrightAuthentication (Get-SetupPlaywrightAuthentication -Configuration $playwrightConfiguration) `
                        -EnvironmentValueSources $environmentValueSources `
                        -Suppressions $warningSuppressions `
                        -PublishBranch $publishBranch `
                        -PreserveProviderValues:$preserveProviderValues
                } | Out-Null
        }
    }

    Write-Section -Message 'Configure branch BUILD validation environments'
    $enabledBuildBranchStates = @($branchStates | Where-Object { $_.BuildValidationEnabled })
    $buildBranchesWithoutEnvironment = @($enabledBuildBranchStates | Where-Object { -not $_.BuildValidationEnvironmentConfiguration })
    if ($buildBranchesWithoutEnvironment.Count -gt 0) {
        $branchNames = @($buildBranchesWithoutEnvironment | ForEach-Object { [string]$_.BranchName }) -join ', '
        throw "BUILD validation is enabled for branch(es) '$branchNames', but no environment configuration was returned."
    }
    if ($enabledBuildBranchStates.Count -eq 0) {
        Write-Host 'BUILD validation is disabled for every branch, so BUILD environment configuration will be skipped.' -ForegroundColor Yellow
    }
    elseif (-not $buildPipeline) {
        Write-Host 'BUILD pipeline was not found, so BUILD validation environment configuration could not be applied.' -ForegroundColor Yellow
    }
    else {
        $configuredBuildEnvironmentNames = @()
        foreach ($branchState in $enabledBuildBranchStates) {
            $environmentConfiguration = $branchState.BuildValidationEnvironmentConfiguration
            $environmentName = [string]$environmentConfiguration.ShortName
            if ($configuredBuildEnvironmentNames -contains $environmentName) {
                continue
            }
            $configuredBuildEnvironmentNames += $environmentName

            Invoke-WithErrorHandling `
                -OperationName "Applying BUILD validation environment configuration for branch '$($branchState.BranchName)'" `
                -AllowSkip `
                -StatusMessage "Applying BUILD validation environment '$environmentName'..." `
                -CaptureOutputInPanel `
                -ScriptBlock {
                    Set-AzDoEnvironmentConfiguration `
                        -EnvironmentConfiguration $environmentConfiguration `
                        -OrganizationName $OrganizationName `
                        -ProjectName $SelectedProject.Name `
                        -ExportPipeline $null `
                        -DeployPipeline $buildPipeline `
                        -RequiresDataverse $requiresDataverse `
                        -RuntimeValueRequirements $runtimeValueRequirements `
                        -PlaywrightAccounts $(if (Test-SetupPlaywrightEnvironmentSelected -Configuration $playwrightConfiguration -EnvironmentName $environmentConfiguration.ShortName) { $playwrightAccounts } else { @() }) `
                        -PlaywrightAuthentication (Get-SetupPlaywrightAuthentication -Configuration $playwrightConfiguration) `
                        -EnvironmentValueSources $environmentValueSources `
                        -Suppressions $warningSuppressions `
                        -PublishBranch $publishBranch `
                        -PreserveProviderValues:$preserveProviderValues
                } | Out-Null
        }
    }

    Write-Section -Message 'Configure deployment environments'
    $deploymentBranchStates = @($branchStates | Where-Object { @($_.DeploymentEnvironments).Count -gt 0 })
    if ($deploymentBranchStates.Count -eq 0) {
        Write-Host 'No deployment environments were configured in the wizard, so this step will be skipped.' -ForegroundColor Yellow
    }
    else {
        foreach ($branchState in $deploymentBranchStates) {
            $deployPipeline = if ($deployPipelinesByBranch.ContainsKey($branchState.BranchName)) { $deployPipelinesByBranch[$branchState.BranchName] } else { $null }
            foreach ($deploymentEnvironment in @($branchState.DeploymentEnvironments)) {
                Write-Section -Message "Applying environment configuration for '$($deploymentEnvironment.ShortName)' on branch '$($branchState.BranchName)'"
                Invoke-WithErrorHandling `
                    -OperationName "Applying environment configuration for '$($deploymentEnvironment.ShortName)' on branch '$($branchState.BranchName)'" `
                    -AllowSkip `
                    -StatusMessage "Applying configuration for '$($deploymentEnvironment.ShortName)' on branch '$($branchState.BranchName)'..." `
                    -CaptureOutputInPanel `
                    -ScriptBlock {
                        Set-AzDoEnvironmentConfiguration `
                            -EnvironmentConfiguration $deploymentEnvironment `
                            -OrganizationName $OrganizationName `
                            -ProjectName $SelectedProject.Name `
                            -ExportPipeline $exportPipeline `
                            -DeployPipeline $deployPipeline `
                            -AnalysisPipeline $analysisPipeline `
                            -RequiresDataverse $requiresDataverse `
                            -RuntimeValueRequirements $runtimeValueRequirements `
                            -PlaywrightAccounts $(if (Test-SetupPlaywrightEnvironmentSelected -Configuration $playwrightConfiguration -EnvironmentName $deploymentEnvironment.ShortName) { $playwrightAccounts } else { @() }) `
                            -PlaywrightAuthentication (Get-SetupPlaywrightAuthentication -Configuration $playwrightConfiguration) `
                            -EnvironmentValueSources $environmentValueSources `
                        -Suppressions $warningSuppressions `
                            -PublishBranch $publishBranch `
                            -PreserveProviderValues:$preserveProviderValues
                    } | Out-Null
            }
        }
    }
}
