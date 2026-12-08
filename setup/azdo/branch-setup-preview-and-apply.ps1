function Set-AzDoEnvironmentConfiguration {
    <#
    .SYNOPSIS
    Applies selected credentials, Dataverse roles, variable-group checks and pipeline access.
    .DESCRIPTION
    Runtime values no longer required by the selected solutions are removed when
    RuntimeValueRequirements is supplied.
    .NOTES
    DEV authorizes EXPORT; other roles use DeployPipeline (BUILD is passed there for
    validation) and AnalysisPipeline for read-only comparisons. Existing-connection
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
        [Parameter()][object]$DeployPipeline,
        [Parameter()][object]$AnalysisPipeline,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$RuntimeValueRequirements
    )

    if (-not $PSCmdlet.ShouldProcess("$OrganizationName/$ProjectName", 'Configure Azure DevOps deployment environment')) { return }

    $creds = $EnvironmentConfiguration.Credentials
    $serviceAccountUPN = $EnvironmentConfiguration.ServiceAccountUPN
    $isDevelopmentEnvironment = $false
    if ($EnvironmentConfiguration.PSObject.Properties.Name -contains 'IsDevelopmentEnvironment') {
        $isDevelopmentEnvironment = [bool]$EnvironmentConfiguration.IsDevelopmentEnvironment
    }
    $isBuildValidationEnvironment = $false
    if ($EnvironmentConfiguration.PSObject.Properties.Name -contains 'IsBuildValidationEnvironment') {
        $isBuildValidationEnvironment = [bool]$EnvironmentConfiguration.IsBuildValidationEnvironment
    }

    $pipelineForPermissions = if ($isDevelopmentEnvironment) { $ExportPipeline } else { $DeployPipeline }
    $authorizedPipelines = [System.Collections.Generic.List[object]]::new()
    $authorizedPipelineIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($pipeline in @($pipelineForPermissions, $AnalysisPipeline)) {
        $pipelineId = [string](Get-OptionalObjectPropertyValue -InputObject $pipeline -PropertyName 'id')
        if ($null -ne $pipeline -and -not [string]::IsNullOrWhiteSpace($pipelineId) -and $authorizedPipelineIds.Add($pipelineId)) {
            $authorizedPipelines.Add($pipeline)
        }
    }

    $endpoint = $null
    $endpointInspectionWarningIssued = $false
    if (-not $creds.IsExistingServiceConnection) {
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

        $endpoint = Initialize-AzDoServiceEndpoint @endpointParams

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
                        -CredentialName "AzDO-$safeOrgName-$safeProjectName-$safeSCName")
                }
                else {
                    Write-Warning 'Could not determine Application Object ID. Federated credential not added - add it manually in Entra ID.'
                }
            }
            else {
                Write-Warning 'Service connection does not expose WIF issuer/subject properties. Federated credential not added - add it manually in Entra ID.'
            }
        }
    }
    else {
        try {
            $endpoints = @(Get-VSTeamServiceEndpoint -ProjectName $ProjectName -ErrorAction Stop)
            $endpoint = $endpoints | Where-Object { $_.name -eq $EnvironmentConfiguration.ShortName } | Select-Object -First 1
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

    Initialize-DataverseApplicationUser -EnvironmentUrl $EnvironmentConfiguration.Url -ApplicationId $creds.ApplicationId -TenantId $creds.TenantId
    Initialize-DataverseServiceAccountUser -EnvironmentUrl $EnvironmentConfiguration.Url -ServiceAccountUPN $serviceAccountUPN -TenantId $creds.TenantId

    $groupName = "Environment-$($EnvironmentConfiguration.ShortName)"
    $variables = @{
        'DATAVERSECONNREF_example_uniquename' = 'connectionid'
        'DATAVERSEENVVAR_example_uniquename'  = 'value'
        'DataverseServiceAccountUPN' = $serviceAccountUPN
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
    $runtimeValueWriteSet = Get-SetupDataverseRuntimeValueWriteSet @runtimeValueWriteSetParameters
    if (
        $runtimeValueWriteSet.Variables.Count -gt 0 -or
        $runtimeValueWriteSet.SecretVariables.Count -gt 0 -or
        $runtimeValueWriteSet.VariablesToDelete.Count -gt 0 -or
        $runtimeValueWriteSet.SecretsToDelete.Count -gt 0
    ) {
        $updatedVariableGroup = Update-AzDoVariableGroup `
            -ProjectName $ProjectName `
            -GroupName $groupName `
            -Variables $runtimeValueWriteSet.Variables `
            -SecretVariables $runtimeValueWriteSet.SecretVariables `
            -VariablesToDelete $runtimeValueWriteSet.VariablesToDelete `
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
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencies,
        [Parameter()][AllowNull()][pscustomobject]$RuntimeDependencyDefaults,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$BuildExportTuning,
        [Parameter()][AllowNull()][pscustomobject]$Modules,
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
    $dataverseRuntimeSecretNames = @(Get-SetupDataverseSecretVariableName -Requirements @(
            Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'RuntimeValueRequirements'
        ))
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
    $dataverseRuntimeSecretNames = @(Get-SetupDataverseSecretVariableName -Requirements @(
            Get-OptionalObjectPropertyValue -InputObject $WizardState.SolutionData -PropertyName 'RuntimeValueRequirements'
        ))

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
        SolutionData                              = $WizardState.SolutionData
        SolutionSourceBranch                      = $WizardState.SolutionSourceBranch
        BuildValidationEnabled                    = $buildValidationEnabled
        BuildValidationEnvironmentName            = $buildValidationEnvironmentName
        BuildValidationBaselineRelease            = $(if ($enabledBuildBranches.Count -eq 1) { [string]$enabledBuildBranches[0].BuildValidationBaselineRelease } else { '' })
        BuildValidationEnvironmentConfiguration   = $(if ($enabledBuildBranches.Count -eq 1) { $enabledBuildBranches[0].BuildValidationEnvironmentConfiguration } else { $null })
        BuildValidationEnvironmentConfigurations   = @($enabledBuildBranches | ForEach-Object { $_.BuildValidationEnvironmentConfiguration })
        PublishResults                            = @($publishResults)
    }
}

function Get-AzDoSetupResourceChange {
    <#
    .SYNOPSIS
    Describes Azure DevOps and Dataverse changes deferred until setup is applied.
    .DESCRIPTION
    The plan contains resource names and settings only; credential values are omitted.
    When SharedRepositoryState is supplied, shared-repository creation, version
    reconciliation, and a deliberately unchanged history are disclosed.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$BranchStates,
        [Parameter(Mandatory)][object]$SelectedProject,
        [Parameter(Mandatory)][object]$MainRepo,
        [Parameter(Mandatory)][string]$SharedRepositoryName,
        [Parameter()][System.Collections.IDictionary]$SharedRepositoryState,
        [Parameter()][bool]$PipelineConfigurationChanged = $true
    )

    $changes = [System.Collections.Generic.List[object]]::new()
    if ($SharedRepositoryState) {
        $sharedName = if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Name'))) {
            $SharedRepositoryName
        }
        else {
            [string](Get-OptionalObjectPropertyValue -InputObject $SharedRepositoryState -PropertyName 'Name')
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
        if ($versionUpdatedDuringSetup) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Already applied'
                    Resource = 'Shared repository history'
                    Target   = $sharedName
                    Details  = 'Checked and reconciled during setup before preview; Apply uses the updated template source.'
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
    $pipelineNames = @($yamlFiles | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_) } | Select-Object -Unique)

    $projectRepositoryTarget = "$($SelectedProject.Name)/$($MainRepo.Name)"
    if ($PipelineConfigurationChanged) {
        $changes.Add([pscustomobject]@{
                Action   = 'Create or retarget'
                Resource = 'Azure DevOps YAML pipelines'
                Target   = $projectRepositoryTarget
                Details  = "Register $($pipelineNames -join ', ') from the generated YAML files."
            })
        $changes.Add([pscustomobject]@{
                Action   = 'Ensure'
                Resource = 'Azure DevOps Build Service permission'
                Target   = $projectRepositoryTarget
                Details  = "Grant the project's Build Service Contribute permission on the main repository."
            })
        $changes.Add([pscustomobject]@{
                Action   = 'Authorize'
                Resource = 'Azure DevOps pipeline repository permissions'
                Target   = "$($MainRepo.Name) and $SharedRepositoryName"
                Details  = "Allow the generated pipelines ($($pipelineNames -join ', ')) to access both repositories."
            })
    }

    $environmentTargets = [System.Collections.Generic.List[object]]::new()
    foreach ($branchState in $BranchStates) {
        $existingDevEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingDevEnvironment'
        if (
            $branchState.DevEnvironmentConfiguration -and
            (Test-SetupEnvironmentConfigurationChanged `
                -Configuration $branchState.DevEnvironmentConfiguration `
                -ExistingConfiguration $existingDevEnvironment)
        ) {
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
            if (Test-SetupEnvironmentConfigurationChanged `
                    -Configuration $branchState.BuildValidationEnvironmentConfiguration `
                    -ExistingConfiguration $existingBuildEnvironment) {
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
        }

        foreach ($environment in @($branchState.DeploymentEnvironments)) {
            $existingDeploymentEnvironment = @(
                (Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingDeploymentEnvironments') |
                    Where-Object {
                        [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'ShortName') -ieq
                        [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
                    }
            ) | Select-Object -First 1
            if (Test-SetupEnvironmentConfigurationChanged -Configuration $environment -ExistingConfiguration $existingDeploymentEnvironment) {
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
    }

    $annotatedCredentialTargets = @{}
    foreach ($environmentTarget in $environmentTargets) {
        $environment = $environmentTarget.EnvironmentConfiguration
        $environmentName = [string]$environment.ShortName
        $credentials = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Credentials'
        if (-not $credentials) {
            throw "No credentials were captured for Azure DevOps environment '$environmentName'."
        }

        $isExistingServiceConnection = [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'IsExistingServiceConnection')
        $authType = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'AuthType')
        $rotateSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'RotateSecret')
        $createdDuringSetup = [bool](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'CreatedDuringSetup')
        if ($createdDuringSetup) {
            $credentialTarget = "$($credentials.Name) ($($credentials.ApplicationId))"
            if (-not $annotatedCredentialTargets.ContainsKey($credentialTarget)) {
                $annotatedCredentialTargets[$credentialTarget] = $true
                $changes.Add([pscustomobject]@{
                        Action   = 'Already applied'
                        Resource = 'Entra application'
                        Target   = $credentialTarget
                        Details  = 'Created during setup before preview; Apply reuses it and does not create another.'
                    })
            }
        }
        $credentialsChanged = Test-SetupEnvironmentCredentialsChanged `
            -SelectedAuthConfig $credentials `
            -ExistingAuthConfig (Get-OptionalObjectPropertyValue -InputObject $environmentTarget.ExistingConfiguration -PropertyName 'Credentials')
        if ($credentialsChanged -and -not $isExistingServiceConnection) {
            $connectionDetails = "Create or reconcile the Power Platform service connection using $authType authentication."
            if ($authType -eq 'Secret') {
                if ($rotateSecret) {
                    $connectionDetails += ' Generate and store a new client secret when you apply; its value is hidden.'
                }
                else {
                    $connectionDetails += ' The client-secret value is hidden.'
                }
            }
            $connectionAction = 'Create or reconcile'
            $connectionDetails += " Authorize pipeline '$($environmentTarget.PipelineName)' to use it when that pipeline exists."
            $changes.Add([pscustomobject]@{
                    Action   = $connectionAction
                    Resource = 'Azure DevOps service connection'
                    Target   = "$($SelectedProject.Name)/$environmentName"
                    Details  = $connectionDetails
                })
        }

        if (
            -not $isExistingServiceConnection -and
            $authType -eq 'WIF' -and
            (Test-SetupFederationChanged -Configuration $environment -ExistingConfiguration $environmentTarget.ExistingConfiguration)
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Create or update'
                    Resource = 'Entra federated identity credential'
                    Target   = "$($SelectedProject.Name)/$environmentName"
                    Details  = 'Use the issuer and subject returned by the Azure DevOps workload-identity service connection.'
                })
        }

        if ($null -eq $environmentTarget.ExistingConfiguration -and -not $environmentTarget.IsDevelopmentEnvironment) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Ensure'
                    Resource = 'Azure DevOps environment'
                    Target   = "$($SelectedProject.Name)/$environmentName"
                    Details  = "Create the environment if missing and authorize pipeline '$($environmentTarget.PipelineName)' when available."
                })
        }

        $variableGroupName = "Environment-$environmentName"
        $variableGroupDetails = 'Create the variable group if missing with the scaffold connection/environment variables and service-account UPN; existing variable values are not overwritten. Ensure an exclusive lock and authorize the relevant pipeline.'
        if ($environmentTarget.RequireDeploymentApproval) {
            $variableGroupDetails += ' Ensure the deployment-approver team and approval check.'
        }
        else {
            $variableGroupDetails += ' Existing approval checks are retained; do not add a new deployment-approval check.'
        }
        $changes.Add([pscustomobject]@{
                Action   = 'Ensure'
                Resource = 'Azure DevOps variable group and checks'
                Target   = "$($SelectedProject.Name)/$variableGroupName"
                Details  = $variableGroupDetails
            })
        if (Test-SetupDataversePrincipalsChanged -Configuration $environment -ExistingConfiguration $environmentTarget.ExistingConfiguration) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Ensure'
                    Resource = 'Dataverse application and service-account users'
                    Target   = $environmentName
                    Details  = 'Ensure both configured users have the System Administrator role.'
                })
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
    $solutionData = Get-OptionalObjectPropertyValue -InputObject $SetupResult -PropertyName 'SolutionData'
    $runtimeValueRequirements = Get-OptionalObjectPropertyValue -InputObject $solutionData -PropertyName 'RuntimeValueRequirements'
    $buildValidationEnabled = @($branchStates | Where-Object { $_.BuildValidationEnabled }).Count -gt 0
    $script:yamlFiles = @(
        'pipelines/BUILD.yml',
        'pipelines/EXPORT.yml',
        'pipelines/IMPORT.yml'
    )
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
    $analysisPipelineName = Get-AzDoPipelineDefinitionName -RepositoryName $MainRepo.Name -PipelineName 'COMPARE'
    $buildPipeline = $allPipelines | Where-Object { $_.name -eq $buildPipelineName -and $_.path -eq $pipelineFolder } | Select-Object -First 1
    $exportPipeline = $allPipelines | Where-Object { $_.name -eq $exportPipelineName -and $_.path -eq $pipelineFolder } | Select-Object -First 1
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
                        -DeployPipeline $deployPipeline `
                        -RuntimeValueRequirements $runtimeValueRequirements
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
                        -RuntimeValueRequirements $runtimeValueRequirements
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
                            -RuntimeValueRequirements $runtimeValueRequirements
                    } | Out-Null
            }
        }
    }
}
