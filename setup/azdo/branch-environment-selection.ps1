function Get-AzDoInitialBranchMapping {
    # Adapt config-backed states to the branch editor's BranchName/Environments contract.
    # Null targets are removed; no usable states gives one empty DefaultBranch mapping for
    # an existing repository. A new repository starts empty so the branching strategy is
    # chosen before any branch appears in the guided menu.
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter(Mandatory)][object]$ExistingSetupState,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter()][switch]$NewRepository
    )

    $branchMappings = @()
    $existingConfiguration = Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'ExistingConfiguration'
    $legacyBuildValidation = Get-OptionalObjectPropertyValue -InputObject $existingConfiguration -PropertyName 'buildValidation'
    $legacyBaselineRelease = [string](Get-OptionalObjectPropertyValue -InputObject $legacyBuildValidation -PropertyName 'baselineRelease')
    foreach ($branchState in @($ExistingSetupState.BranchStates)) {
        if ($null -eq $branchState -or [string]::IsNullOrWhiteSpace([string]$branchState.BranchName)) {
            continue
        }

        $branchProperties = @($branchState.PSObject.Properties.Name)
        $validationEnvironmentName = if ($branchProperties -contains 'BuildValidationEnvironmentName') {
            [string]$branchState.BuildValidationEnvironmentName
        }
        else {
            [string](Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'BuildValidationEnvironmentName')
        }
        $validationEnvironment = if ($branchProperties -contains 'ExistingBuildValidationEnvironment') {
            $branchState.ExistingBuildValidationEnvironment
        }
        else {
            Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'ExistingBuildValidationEnvironment'
        }
        $baselineRelease = if ($branchProperties -contains 'BuildValidationBaselineRelease') {
            [string]$branchState.BuildValidationBaselineRelease
        }
        else {
            $legacyBaselineRelease
        }

        $branchMappings += [pscustomobject]@{
            BranchName                         = [string]$branchState.BranchName
            Environments                       = @($branchState.DeploymentEnvironments | Where-Object { $null -ne $_ })
            ExistingDevEnvironment             = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingDevEnvironment'
            ExistingBuildValidationEnvironment = $validationEnvironment
            BuildValidationEnvironmentName     = $validationEnvironmentName
            BuildValidationBaselineRelease     = $baselineRelease
        }
    }

    if ($branchMappings.Count -eq 0 -and -not $NewRepository) {
        $branchMappings = @(
            [pscustomobject]@{
                BranchName                         = $DefaultBranch
                Environments                       = @()
                ExistingDevEnvironment             = $null
                ExistingBuildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'ExistingBuildValidationEnvironment'
                BuildValidationEnvironmentName     = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingSetupState -PropertyName 'BuildValidationEnvironmentName')
                BuildValidationBaselineRelease     = $legacyBaselineRelease
            }
        )
    }

    return @($branchMappings | Sort-Object BranchName -Unique)
}

function New-AzDoBranchSetupState {
    # Discovered DEV starts as the current configuration so revisit prompts retain known
    # values. Publication remains a separate wizard choice. Drop null deployment entries
    # but preserve the supplied environment objects and order.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$BranchName,
        [Parameter()][object]$ExistingDevEnvironment,
        [Parameter()][array]$DeploymentEnvironments,
        [Parameter()][object]$PublishPlan,
        [Parameter()][object]$ExistingBuildValidationEnvironment,
        [Parameter()][AllowEmptyString()][string]$BuildValidationEnvironmentName = '',
        [Parameter()][AllowEmptyString()][string]$BuildValidationBaselineRelease = ''
    )

    $normalizedDeploymentEnvironments = @($DeploymentEnvironments | Where-Object { $null -ne $_ })
    $existingDeploymentEnvironments = @($normalizedDeploymentEnvironments | ForEach-Object { Copy-SetupEnvironmentConfiguration -Configuration $_ })
    $existingDevEnvironment = Copy-SetupEnvironmentConfiguration -Configuration $ExistingDevEnvironment
    $existingBuildEnvironment = Copy-SetupEnvironmentConfiguration -Configuration $ExistingBuildValidationEnvironment

    return [pscustomobject]@{
        BranchName                  = $BranchName
        ExistingDevEnvironment      = $existingDevEnvironment
        DevEnvironmentConfiguration = Copy-SetupEnvironmentConfiguration -Configuration $existingDevEnvironment
        ExistingDeploymentEnvironments = $existingDeploymentEnvironments
        DeploymentEnvironments      = @($normalizedDeploymentEnvironments | ForEach-Object { Copy-SetupEnvironmentConfiguration -Configuration $_ })
        ExistingBuildValidationEnvironment = $existingBuildEnvironment
        BuildValidationEnvironmentName = $BuildValidationEnvironmentName
        BuildValidationEnvironmentConfiguration = Copy-SetupEnvironmentConfiguration -Configuration $existingBuildEnvironment
        BuildValidationBaselineRelease = $BuildValidationBaselineRelease
        BuildValidationEnabled = -not [string]::IsNullOrWhiteSpace($BuildValidationEnvironmentName)
        PublishPlan                 = $PublishPlan
    }
}

function Get-AzDoEnvironmentConfiguration {
    # Collect credentials/ownership, normalize URL and return setup metadata with DEV/BUILD
    # role flags. The service account business unit is optional and empty means root; this
    # prompts (and may create credentials), but does not provision Dataverse roles.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter()][AllowEmptyString()][string]$EnvironmentUrl = '',
        [Parameter()][AllowEmptyString()][string]$PowerPlatformEnvironmentId = '',
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][string]$FriendlyName,
        [Parameter()][array]$ExistingCredentials,
        [Parameter()][array]$ExistingServiceAccounts,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$ProjectName,
        [Parameter()][bool]$UseAlm4DataverseExtension = $true,
        [Parameter()][object]$ExistingCredential,
        [Parameter()][string]$ExistingServiceAccountUPN,
        [Parameter()][AllowEmptyString()][string]$ExistingServiceAccountBusinessUnit = '',
        [Parameter()][bool]$IsDevelopmentEnvironment = $false,
        [Parameter()][bool]$IsBuildValidationEnvironment = $false,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $creds = Get-PowerPlatformSCCredential `
        -ExistingCredentials $ExistingCredentials `
        -TenantId $TenantId `
        -ProjectName $ProjectName `
        -EnvironmentName $EnvironmentName `
        -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
        -ExistingCredential $ExistingCredential

    $serviceAccountUPN = ''
    $serviceAccountBusinessUnit = ''
    if ($RequiresDataverse) {
        $serviceAccountUPN = Get-DataverseServiceAccountUPN `
            -ExistingServiceAccounts $ExistingServiceAccounts `
            -EnvironmentName $EnvironmentName `
            -ExistingValue $ExistingServiceAccountUPN `
            -EnvironmentUrl $EnvironmentUrl `
            -TenantId $TenantId `
            -Suppressions $Suppressions
        $serviceAccountBusinessUnit = Read-ServiceAccountBusinessUnit `
            -EnvironmentName $EnvironmentName `
            -ExistingValue $ExistingServiceAccountBusinessUnit
    }

    return [pscustomobject]@{
        ShortName                    = $EnvironmentName
        FriendlyName                 = $(if ([string]::IsNullOrWhiteSpace($FriendlyName)) { $EnvironmentName } else { $FriendlyName })
        Url                          = $(if ($RequiresDataverse) { ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl } else { '' })
        PowerPlatformEnvironmentId   = $(if ($RequiresDataverse) { '' } else { ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $PowerPlatformEnvironmentId })
        Credentials                  = $creds
        ServiceAccountUPN            = $serviceAccountUPN
        ServiceAccountBusinessUnit   = $serviceAccountBusinessUnit
        IsDevelopmentEnvironment     = $IsDevelopmentEnvironment
        IsBuildValidationEnvironment = $IsBuildValidationEnvironment
    }
}

function Invoke-AzDoEnvironmentConfigurationWizard {
    <#
    .SYNOPSIS
        Edits an Azure DevOps Dataverse target through the shared detail menu.
    .DESCRIPTION
        Dataverse selection, editable target names, credentials, service-account
        ownership, an optional service-account business unit, and an optional BUILD
        baseline are separate sequential steps. Changing the Dataverse environment
        invalidates credentials and ownership selected for a different URL.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DataverseEnvironmentPrompt', Justification = 'Captured by the nested Dataverse-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PowerPlatformEnvironmentPrompt', Justification = 'Captured by the nested Power Platform environment-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ExcludedUrl', Justification = 'Captured by the nested Dataverse-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ExcludedPowerPlatformEnvironmentId', Justification = 'Captured by the nested Power Platform environment-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ExistingCredentials', Justification = 'Captured by the nested credential callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ExistingServiceAccounts', Justification = 'Captured by the nested service-account callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Captured by nested configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ProjectName', Justification = 'Captured by nested configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UseAlm4DataverseExtension', Justification = 'Captured by the nested credential callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceLines', Justification = 'Captured by the nested environment-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceDocRelativePath', Justification = 'Captured by the nested environment-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceRef', Justification = 'Captured by the nested environment-selection callback.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$DataverseEnvironmentPrompt,
        [Parameter()][AllowEmptyString()][string]$PowerPlatformEnvironmentPrompt = '',
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][object]$InitialConfiguration,
        [Parameter()][AllowEmptyString()][string]$InitialTargetName = '',
        [Parameter()][string]$TargetNameStepName = 'Environment name',
        [Parameter()][scriptblock]$SelectTargetNameAction,
        [Parameter()][switch]$TargetNameIsFixed,
        [Parameter()][scriptblock]$SelectBaselineAction,
        [Parameter()][AllowEmptyString()][string]$InitialBaselineRelease = '',
        [Parameter()][switch]$BaselineConfigured,
        [Parameter()][switch]$OptionalConfiguration,
        [Parameter()][AllowEmptyString()][string]$ExcludedUrl = '',
        [Parameter()][AllowEmptyString()][string]$ExcludedPowerPlatformEnvironmentId = '',
        [Parameter()][array]$ExistingCredentials,
        [Parameter()][array]$ExistingServiceAccounts,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$ProjectName,
        [Parameter()][bool]$UseAlm4DataverseExtension = $true,
        [Parameter()][bool]$IsDevelopmentEnvironment = $false,
        [Parameter()][bool]$IsBuildValidationEnvironment = $false,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    # Resolve commands before creating the closures below. A closure created inside
    # this function cannot resolve sibling setup functions at invocation time when
    # the function itself was reached through another closure, so bind the bodies
    # here and invoke those script blocks directly.
    $selectDataverseEnvironmentCommand = Get-SetupCommandBinding -Name Select-DataverseEnvironment
    $selectPowerPlatformEnvironmentCommand = Get-SetupCommandBinding -Name Select-SetupPowerPlatformEnvironment
    $normalizeEnvironmentUrlCommand = Get-SetupCommandBinding -Name ConvertTo-NormalizedEnvironmentUrl
    $normalizeEnvironmentIdCommand = Get-SetupCommandBinding -Name ConvertTo-NormalizedPowerPlatformEnvironmentId
    $selectCredentialsCommand = Get-SetupCommandBinding -Name Get-PowerPlatformSCCredential
    $selectServiceAccountCommand = Get-SetupCommandBinding -Name Get-DataverseServiceAccountUPN
    $selectServiceAccountBusinessUnitCommand = Get-SetupCommandBinding -Name Read-ServiceAccountBusinessUnit

    $selectDataverseEnvironment = {
        param($environmentState)
        $selectedEnvironment = & $selectDataverseEnvironmentCommand `
            -Prompt $DataverseEnvironmentPrompt `
            -ExcludeUrl $ExcludedUrl `
            -PreferredUrl $environmentState.Url `
            -PromptGuidanceLines $PromptGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
        if (-not $selectedEnvironment) {
            return $null
        }

        return [pscustomobject]@{
            FriendlyName = [string]$selectedEnvironment.FriendlyName
            Url = & $normalizeEnvironmentUrlCommand -Url ([string]$selectedEnvironment.Endpoints['WebApplication'])
        }
    }.GetNewClosure()
    $selectPowerPlatformEnvironment = {
        param($environmentState)
        $resolvedPrompt = if ([string]::IsNullOrWhiteSpace($PowerPlatformEnvironmentPrompt)) {
            'Select a Power Platform environment'
        }
        else {
            $PowerPlatformEnvironmentPrompt
        }
        $selectedEnvironment = & $selectPowerPlatformEnvironmentCommand `
            -Prompt $resolvedPrompt `
            -ExcludeEnvironmentId $ExcludedPowerPlatformEnvironmentId `
            -PreferredEnvironmentId $environmentState.PowerPlatformEnvironmentId `
            -PromptGuidanceLines $PromptGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
        if (-not $selectedEnvironment) {
            return $null
        }

        return [pscustomobject]@{
            FriendlyName = [string]$selectedEnvironment.FriendlyName
            PowerPlatformEnvironmentId = & $normalizeEnvironmentIdCommand -EnvironmentId ([string]$selectedEnvironment.PowerPlatformEnvironmentId)
        }
    }.GetNewClosure()
    $selectCredentials = {
        param($environmentState)
        & $selectCredentialsCommand `
            -ExistingCredentials $ExistingCredentials `
            -TenantId $TenantId `
            -ProjectName $ProjectName `
            -EnvironmentName $environmentState.ShortName `
            -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
            -RequiresDataverse $RequiresDataverse `
            -ExistingCredential $environmentState.Credentials
    }.GetNewClosure()
    $selectServiceAccount = {
        param($environmentState)
        & $selectServiceAccountCommand `
            -ExistingServiceAccounts $ExistingServiceAccounts `
            -EnvironmentName $environmentState.ShortName `
            -ExistingValue $environmentState.ServiceAccountUPN `
            -EnvironmentUrl $environmentState.Url `
            -TenantId $TenantId `
            -Suppressions $Suppressions
    }.GetNewClosure()
    $selectServiceAccountBusinessUnit = {
        param($environmentState)
        $existingBusinessUnit = ''
        if ($environmentState.PSObject.Properties.Name -contains 'ServiceAccountBusinessUnit') {
            $existingBusinessUnit = [string]$environmentState.ServiceAccountBusinessUnit
        }
        & $selectServiceAccountBusinessUnitCommand `
            -EnvironmentName $environmentState.ShortName `
            -ExistingValue $existingBusinessUnit
    }.GetNewClosure()

    $wizardParameters = @{
        Title                             = $Title
        SelectDataverseEnvironmentAction  = $selectDataverseEnvironment
        SelectPowerPlatformEnvironmentAction = $selectPowerPlatformEnvironment
        RequiresDataverse                 = $RequiresDataverse
        InitialConfiguration              = $InitialConfiguration
        InitialTargetName                 = $InitialTargetName
        SelectTargetNameAction            = $SelectTargetNameAction
        TargetNameStepName                = $TargetNameStepName
        TargetNameIsFixed                 = $TargetNameIsFixed
        SelectCredentialsAction           = $selectCredentials
        SelectServiceAccountAction        = $(if ($RequiresDataverse) { $selectServiceAccount } else { $null })
        SelectServiceAccountBusinessUnitAction = $(if ($RequiresDataverse) { $selectServiceAccountBusinessUnit } else { $null })
        SelectBaselineAction              = $SelectBaselineAction
        InitialBaselineRelease            = $InitialBaselineRelease
        BaselineConfigured                = $BaselineConfigured
        OptionalConfiguration             = $OptionalConfiguration
        Suppressions                      = $Suppressions
        HelpDocRelativePath               = $HelpDocRelativePath
        HelpRef                           = $HelpRef
    }
    $environmentConfiguration = Invoke-SetupEnvironmentConfigurationWizard @wizardParameters
    if ($null -eq $environmentConfiguration) {
        return $null
    }

    $resolvedFriendlyName = if ([string]::IsNullOrWhiteSpace($environmentConfiguration.FriendlyName)) {
        [string]$environmentConfiguration.ShortName
    }
    else {
        [string]$environmentConfiguration.FriendlyName
    }
    $result = [pscustomobject]@{
        ShortName = [string]$environmentConfiguration.ShortName
        FriendlyName = $resolvedFriendlyName
        Url = [string]$environmentConfiguration.Url
        PowerPlatformEnvironmentId = [string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'PowerPlatformEnvironmentId')
        Credentials = $environmentConfiguration.Credentials
        ServiceAccountUPN = [string]$environmentConfiguration.ServiceAccountUPN
        ServiceAccountBusinessUnit = ([string](Get-OptionalObjectPropertyValue -InputObject $environmentConfiguration -PropertyName 'ServiceAccountBusinessUnit')).Trim()
        IsDevelopmentEnvironment = $IsDevelopmentEnvironment
        IsBuildValidationEnvironment = $IsBuildValidationEnvironment
        ConfigurationPending = $false
    }
    if ($SelectBaselineAction) {
        $result | Add-Member -NotePropertyName BaselineRelease -NotePropertyValue ([string]$environmentConfiguration.BaselineRelease)
    }

    return $result
}

function Get-DataverseEnvironmentsSelection {
    <#
    .SYNOPSIS
    Edits ordered deployment targets and completes missing URL, credential and ownership metadata.
    .NOTES
    InitialEnvironments and branch YAML can seed the editor. Add/edit callbacks receive
    the current selections (edit also receives the target and index); null leaves that
    action unchanged. Duplicate URL/short-name checks exclude the edited row.
    ExcludedUrl protects DEV from deployment selection, including final completion.
    Returns completed targets in promotion order; credentials/accounts become reusable
    within this selection.     Cancelling a required pre-existing environment resolution throws; cancelling a
    new or optional edit leaves the current selection unchanged.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ExcludedUrl = '',
        [Parameter()][AllowEmptyString()][string]$ExcludedPowerPlatformEnvironmentId = '',
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][string]$RepoRoot,
        [Parameter()][string]$Branch,
        [Parameter()][string]$ProjectName,
        [Parameter()][array]$InitialEnvironments,
        [Parameter()][array]$ExistingCredentials,
        [Parameter()][array]$ExistingServiceAccounts,
        [Parameter()][string]$TenantId,
        [Parameter()][bool]$UseAlm4DataverseExtension = $true,
        [Parameter()][string]$InitialEditEnvironmentName,
        [Parameter()][switch]$InitialAddEnvironment,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    # Bind commands now: closures created below cannot resolve sibling setup functions at invocation time.
    $readTextWithDefaultCommand = Get-SetupCommandBinding -Name Read-TextWithDefault
    $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack

    $selectedEnvironments = @($InitialEnvironments | Where-Object { $null -ne $_ })
    $credentialsForReuse = @($ExistingCredentials | Where-Object { $null -ne $_ })
    $serviceAccountsForReuse = @($ExistingServiceAccounts)
    $normalizedExcludedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $ExcludedUrl
    $normalizedExcludedEnvironmentId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId $ExcludedPowerPlatformEnvironmentId

    if (-not [string]::IsNullOrWhiteSpace($RepoRoot) -and -not [string]::IsNullOrWhiteSpace($Branch) -and $ProjectName) {
        $existingNames = @(Get-ExistingEnvironmentsFromWorkingTree -RepoRoot $RepoRoot -Branch $Branch)

        if ($existingNames.Count -gt 0) {
            Write-Host "Found $($existingNames.Count) deployment environment(s) in alm-config.psd1. Pre-populating the deployment environment table..." -ForegroundColor Cyan

            $selectedEnvironments += @(Invoke-WithSpectreStatus -Status 'Inspecting existing deployment environment configuration...' -ScriptBlock {
                $resolvedExistingEnvironments = @()

                foreach ($name in $existingNames) {
                    if ($selectedEnvironments | Where-Object { $_.ShortName -ieq $name }) {
                        continue
                    }

                    $existingEnvironmentState = Get-AzDoExistingEnvironmentState -ProjectName $ProjectName -EnvironmentName $name -TenantId $TenantId

                    $existingEnvironmentUrl = ConvertTo-NormalizedEnvironmentUrl -Url $existingEnvironmentState.Url
                    $existingEnvironmentId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $existingEnvironmentState -PropertyName 'PowerPlatformEnvironmentId'))
                    if ($RequiresDataverse) {
                        if (-not [string]::IsNullOrWhiteSpace($normalizedExcludedUrl) -and $existingEnvironmentUrl -eq $normalizedExcludedUrl) {
                            Write-Warning "Skipping existing deployment stage '$name' because it points at the selected DEV environment URL."
                            continue
                        }
                    }
                    elseif (-not [string]::IsNullOrWhiteSpace($normalizedExcludedEnvironmentId) -and $existingEnvironmentId -eq $normalizedExcludedEnvironmentId) {
                        Write-Warning "Skipping existing deployment stage '$name' because it points at the selected DEV Power Platform environment."
                        continue
                    }

                    $resolvedExistingEnvironments += [pscustomobject]@{
                        ShortName                  = $name
                        FriendlyName               = $(if (-not [string]::IsNullOrWhiteSpace($existingEnvironmentState.FriendlyName)) { $existingEnvironmentState.FriendlyName } else { "$name (Existing)" })
                        Url                        = $existingEnvironmentUrl
                        PowerPlatformEnvironmentId = $existingEnvironmentId
                        Credentials                = $existingEnvironmentState.Credentials
                        ServiceAccountUPN          = $existingEnvironmentState.ServiceAccountUPN
                        ServiceAccountBusinessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $existingEnvironmentState -PropertyName 'ServiceAccountBusinessUnit')
                        IsDevelopmentEnvironment   = $false
                        ConfigurationPending       = $(if ($RequiresDataverse) {
                                (($null -eq $existingEnvironmentState.Credentials) -or [string]::IsNullOrWhiteSpace($existingEnvironmentState.ServiceAccountUPN))
                            }
                            else {
                                (($null -eq $existingEnvironmentState.Credentials) -or -not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId $existingEnvironmentId))
                            })
                    }
                }

                return @($resolvedExistingEnvironments)
            })
        }
    }

    $resolvedHeading = if ([string]::IsNullOrWhiteSpace($Branch)) { 'Target Deployment Environments' } else { "Target Deployment Environments for branch '$Branch'" }

    $selectedEnvironments = @(Select-ConfiguredDeploymentEnvironment `
        -InitialEnvironments $selectedEnvironments `
        -InitialEditEnvironmentName $InitialEditEnvironmentName `
        -InitialAddEnvironment:$InitialAddEnvironment `
        -Heading $resolvedHeading `
        -Title 'Manage deployment environments' `
        -Suppressions $Suppressions `
        -GuidanceLines @(
            'Select each deployment environment together with the credential and service-account ownership that should be used there.',
            'Review URL, auth, and service-account values before continuing because setup applies them to service connections, variable groups, and DEPLOY YAML.',
            'Keep short names stable and the list in promotion order, because that order becomes the generated deployment stage sequence.'
        ) `
        -DocRelativePath 'docs/setup/azdo-manual-setup.md' `
        -Ref $ALM4DataverseRef `
        -AddEnvironmentScriptBlock {
            param($currentSelections)

            # Inner closures can only capture this callback's locals, so resolve the
            # commands and copy values here instead of relying on the enclosing function's variables.
            $readTextWithDefaultCommand = Get-SetupCommandBinding -Name Read-TextWithDefault
            $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack
            $requiresDataverse = [bool]$RequiresDataverse
            $currentCredentials = @($ExistingCredentials)
            $currentCredentials += @($currentSelections | ForEach-Object { $_.Credentials } | Where-Object { $null -ne $_ })
            $currentServiceAccounts = @($ExistingServiceAccounts)
            $currentServiceAccounts += @($currentSelections | ForEach-Object { $_.ServiceAccountUPN } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

            $selectTargetName = {
                param($environmentState)
                $shortName = & $readTextWithDefaultCommand `
                    -Prompt 'Enter a short name for this environment' `
                    -DefaultValue $environmentState.ShortName `
                    -PromptGuidanceLines @(
                        'Use a concise name such as TEST, UAT, or PROD.',
                        'This label appears in setup summaries and must be unique within the branch.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md#branch-and-environment-names' `
                    -PromptGuidanceRef $ALM4DataverseRef
                if ([string]::IsNullOrWhiteSpace($shortName)) {
                    Write-Host 'An environment short name is required.' -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }
                $duplicate = if ($requiresDataverse) {
                    $currentSelections | Where-Object { $_.Url -ieq $environmentState.Url }
                }
                else {
                    $currentSelections | Where-Object {
                        [string]$_.PowerPlatformEnvironmentId -ieq [string]$environmentState.PowerPlatformEnvironmentId
                    }
                }
                if ($duplicate) {
                    Write-Host 'An environment with that target is already selected.' -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }
                if ($currentSelections | Where-Object { $_.ShortName -ieq $shortName }) {
                    Write-Host "An environment with short name '$shortName' is already selected (case-insensitive match)." -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }

                return $shortName
            }.GetNewClosure()

            return Invoke-AzDoEnvironmentConfigurationWizard `
                -Title 'Configure a deployment environment' `
                -Suppressions $Suppressions `
                -RequiresDataverse $requiresDataverse `
                -DataverseEnvironmentPrompt 'Select a deployment environment' `
                -PowerPlatformEnvironmentPrompt 'Select a Power Platform environment for this deployment stage' `
                -InitialTargetName '' `
                -TargetNameStepName 'Short name' `
                -SelectTargetNameAction $selectTargetName `
                -ExistingCredentials $currentCredentials `
                -ExistingServiceAccounts $currentServiceAccounts `
                -TenantId $TenantId `
                -ProjectName $ProjectName `
                -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
                -ExcludedUrl $ExcludedUrl `
                -ExcludedPowerPlatformEnvironmentId $ExcludedPowerPlatformEnvironmentId `
                -PromptGuidanceLines @(
                    $(if ($requiresDataverse) { 'Select the Dataverse environment that this deployment stage should target.' } else { 'Select the Power Platform environment that this deployment stage should target.' }),
                    'The branch DEV environment cannot be selected as a deployment target.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                -PromptGuidanceRef $ALM4DataverseRef `
                -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                -HelpRef $ALM4DataverseRef
        } `
        -EditEnvironmentScriptBlock {
            param($currentSelections, $environmentToEdit, $environmentIndex)

            # Inner closures can only capture this callback's locals, so resolve the
            # commands and copy values here instead of relying on the enclosing function's variables.
            $readTextWithDefaultCommand = Get-SetupCommandBinding -Name Read-TextWithDefault
            $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack
            $requiresDataverse = [bool]$RequiresDataverse
            $otherSelections = @()
            for ($selectionIndex = 0; $selectionIndex -lt $currentSelections.Count; $selectionIndex++) {
                if ($selectionIndex -ne $environmentIndex) {
                    $otherSelections += $currentSelections[$selectionIndex]
                }
            }

            $currentCredentials = @($ExistingCredentials)
            $currentCredentials += @($otherSelections | ForEach-Object { $_.Credentials } | Where-Object { $null -ne $_ })
            $currentServiceAccounts = @($ExistingServiceAccounts)
            $currentServiceAccounts += @($otherSelections | ForEach-Object { $_.ServiceAccountUPN } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

            $selectTargetName = {
                param($environmentState)
                $shortName = & $readTextWithDefaultCommand `
                    -Prompt 'Enter a short name for this environment' `
                    -DefaultValue $environmentState.ShortName `
                    -PromptGuidanceLines @(
                        'Use a concise name such as TEST, UAT, or PROD.',
                        'This label appears in setup summaries and must be unique within the branch.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md#branch-and-environment-names' `
                    -PromptGuidanceRef $ALM4DataverseRef
                if ([string]::IsNullOrWhiteSpace($shortName)) {
                    Write-Host 'An environment short name is required.' -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }
                $duplicate = if ($requiresDataverse) {
                    $otherSelections | Where-Object { $_.Url -ieq $environmentState.Url }
                }
                else {
                    $otherSelections | Where-Object {
                        [string]$_.PowerPlatformEnvironmentId -ieq [string]$environmentState.PowerPlatformEnvironmentId
                    }
                }
                if ($duplicate) {
                    Write-Host 'An environment with that target is already selected.' -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }
                if ($otherSelections | Where-Object { $_.ShortName -ieq $shortName }) {
                    Write-Host "An environment with short name '$shortName' is already selected (case-insensitive match)." -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }

                return $shortName
            }.GetNewClosure()

            return Invoke-AzDoEnvironmentConfigurationWizard `
                -Title "Configure deployment environment '$($environmentToEdit.ShortName)'" `
                -Suppressions $Suppressions `
                -RequiresDataverse $requiresDataverse `
                -DataverseEnvironmentPrompt "Select the deployment environment for '$($environmentToEdit.ShortName)'" `
                -PowerPlatformEnvironmentPrompt "Select the Power Platform environment for '$($environmentToEdit.ShortName)'" `
                -InitialConfiguration $environmentToEdit `
                -TargetNameStepName 'Short name' `
                -SelectTargetNameAction $selectTargetName `
                -ExistingCredentials $currentCredentials `
                -ExistingServiceAccounts $currentServiceAccounts `
                -TenantId $TenantId `
                -ProjectName $ProjectName `
                -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
                -ExcludedUrl $ExcludedUrl `
                -ExcludedPowerPlatformEnvironmentId $ExcludedPowerPlatformEnvironmentId `
                -PromptGuidanceLines @(
                    $(if ($requiresDataverse) { 'Choose the Dataverse target for this deployment stage.' } else { 'Choose the Power Platform target for this deployment stage.' }),
                    'Changing the target invalidates credentials and service-account ownership selected for the previous environment.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                -PromptGuidanceRef $ALM4DataverseRef `
                -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                -HelpRef $ALM4DataverseRef
        })

    $completedEnvironments = @()
    for ($selectedEnvironmentIndex = 0; $selectedEnvironmentIndex -lt $selectedEnvironments.Count; $selectedEnvironmentIndex++) {
        $selectedEnvironment = $selectedEnvironments[$selectedEnvironmentIndex]
        if ([string]::IsNullOrWhiteSpace($selectedEnvironment.ShortName)) {
            continue
        }

        $resolvedEnvironmentUrl = ConvertTo-NormalizedEnvironmentUrl -Url $selectedEnvironment.Url
        $resolvedPowerPlatformEnvironmentId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $selectedEnvironment -PropertyName 'PowerPlatformEnvironmentId'))
        $resolvedFriendlyName = if ([string]::IsNullOrWhiteSpace($selectedEnvironment.FriendlyName)) { $selectedEnvironment.ShortName } else { $selectedEnvironment.FriendlyName }

        $needsConfiguration = (
            ($selectedEnvironment.PSObject.Properties.Name -contains 'ConfigurationPending' -and $selectedEnvironment.ConfigurationPending) -or
            $(if ($RequiresDataverse) { [string]::IsNullOrWhiteSpace($resolvedEnvironmentUrl) } else { -not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId $resolvedPowerPlatformEnvironmentId) }) -or
            ($null -eq $selectedEnvironment.Credentials) -or
            ($RequiresDataverse -and [string]::IsNullOrWhiteSpace($selectedEnvironment.ServiceAccountUPN))
        )

        if ($needsConfiguration) {
            Write-Host "Completing configuration for existing deployment environment '$($selectedEnvironment.ShortName)'..." -ForegroundColor Yellow
            $otherSelections = @()
            for ($selectionIndex = 0; $selectionIndex -lt $selectedEnvironments.Count; $selectionIndex++) {
                if ($selectionIndex -ne $selectedEnvironmentIndex) {
                    $otherSelections += $selectedEnvironments[$selectionIndex]
                }
            }
            $selectTargetName = {
                param($environmentState)
                $shortName = & $readTextWithDefaultCommand `
                    -Prompt 'Enter a short name for this environment' `
                    -DefaultValue $environmentState.ShortName `
                    -PromptGuidanceLines @(
                        'Use a concise name such as TEST, UAT, or PROD.',
                        'This label appears in setup summaries and must be unique within the branch.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/usage/branching-strategies.md#branch-and-environment-names' `
                    -PromptGuidanceRef $ALM4DataverseRef
                if ([string]::IsNullOrWhiteSpace($shortName)) {
                    Write-Host 'An environment short name is required.' -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }
                $duplicate = if ($requiresDataverse) {
                    $otherSelections | Where-Object { $_.Url -ieq $environmentState.Url }
                }
                else {
                    $otherSelections | Where-Object {
                        [string]$_.PowerPlatformEnvironmentId -ieq [string]$environmentState.PowerPlatformEnvironmentId
                    }
                }
                if ($duplicate) {
                    Write-Host 'An environment with that target is already selected.' -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }
                if ($otherSelections | Where-Object { $_.ShortName -ieq $shortName }) {
                    Write-Host "An environment with short name '$shortName' is already selected (case-insensitive match)." -ForegroundColor Red
                    & $requestSetupWizardBackCommand
                }

                return $shortName
            }.GetNewClosure()
            $completedEnvironment = Invoke-AzDoEnvironmentConfigurationWizard `
                -Title "Configure deployment environment '$($selectedEnvironment.ShortName)'" `
                -Suppressions $Suppressions `
                -RequiresDataverse $RequiresDataverse `
                -DataverseEnvironmentPrompt "Resolve the Dataverse environment for existing deployment stage '$($selectedEnvironment.ShortName)'" `
                -PowerPlatformEnvironmentPrompt "Resolve the Power Platform environment for existing deployment stage '$($selectedEnvironment.ShortName)'" `
                -InitialConfiguration $selectedEnvironment `
                -TargetNameStepName 'Short name' `
                -SelectTargetNameAction $selectTargetName `
                -ExistingCredentials $credentialsForReuse `
                -ExistingServiceAccounts $serviceAccountsForReuse `
                -TenantId $TenantId `
                -ProjectName $ProjectName `
                -UseAlm4DataverseExtension $UseAlm4DataverseExtension `
                -ExcludedUrl $ExcludedUrl `
                -ExcludedPowerPlatformEnvironmentId $ExcludedPowerPlatformEnvironmentId `
                -PromptGuidanceLines @(
                    $(if ($RequiresDataverse) { 'Resolve the Dataverse target for this existing deployment stage.' } else { 'Resolve the Power Platform target for this existing deployment stage.' }),
                    $(if ($RequiresDataverse) { 'Complete credentials and service-account ownership before continuing.' } else { 'Complete credentials before continuing.' })
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                -PromptGuidanceRef $ALM4DataverseRef `
                -HelpDocRelativePath 'docs/setup/automated-setup.md#2-configure-branches-and-environments' `
                -HelpRef $ALM4DataverseRef
            if ($null -eq $completedEnvironment) {
                throw "Configuration for deployment environment '$($selectedEnvironment.ShortName)' is incomplete."
            }
        }
        else {
            $completedEnvironment = [pscustomobject]@{
                ShortName                  = $selectedEnvironment.ShortName
                FriendlyName               = $resolvedFriendlyName
                Url                        = $resolvedEnvironmentUrl
                PowerPlatformEnvironmentId = $resolvedPowerPlatformEnvironmentId
                Credentials                = $selectedEnvironment.Credentials
                ServiceAccountUPN          = $selectedEnvironment.ServiceAccountUPN
                ServiceAccountBusinessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $selectedEnvironment -PropertyName 'ServiceAccountBusinessUnit')
                IsDevelopmentEnvironment   = $false
            }
        }

        $completedEnvironment = Copy-DeploymentEnvironmentWithScheduledAnalysis `
            -Environment $completedEnvironment `
            -ScheduledAnalysisEnabled ([bool](Get-OptionalObjectPropertyValue -InputObject $selectedEnvironment -PropertyName 'ScheduledAnalysisEnabled'))
        $resolvedEnvironmentUrl = ConvertTo-NormalizedEnvironmentUrl -Url $completedEnvironment.Url
        $completedEnvironmentId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $completedEnvironment -PropertyName 'PowerPlatformEnvironmentId'))
        if ($RequiresDataverse) {
            if (-not [string]::IsNullOrWhiteSpace($normalizedExcludedUrl) -and $resolvedEnvironmentUrl -eq $normalizedExcludedUrl) {
                Write-Warning "Skipping deployment environment '$($completedEnvironment.ShortName)' because it points at the selected DEV environment URL."
                continue
            }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($normalizedExcludedEnvironmentId) -and $completedEnvironmentId -eq $normalizedExcludedEnvironmentId) {
            Write-Warning "Skipping deployment environment '$($completedEnvironment.ShortName)' because it points at the selected DEV Power Platform environment."
            continue
        }
        if (
            ($RequiresDataverse -and ([string]::IsNullOrWhiteSpace($resolvedEnvironmentUrl) -or [string]::IsNullOrWhiteSpace($completedEnvironment.ServiceAccountUPN))) -or
            (-not $RequiresDataverse -and -not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId $completedEnvironmentId)) -or
            $null -eq $completedEnvironment.Credentials
        ) {
            if ($RequiresDataverse) {
                throw "Deployment environment '$($completedEnvironment.ShortName)' is missing a Dataverse URL, credential, or service account."
            }
            throw "Deployment environment '$($completedEnvironment.ShortName)' is missing a Power Platform environment ID or credential."
        }


        $completedEnvironments += $completedEnvironment
        if ($completedEnvironment.Credentials -and -not ($credentialsForReuse | Where-Object { $_.ApplicationId -eq $completedEnvironment.Credentials.ApplicationId -and $_.TenantId -eq $completedEnvironment.Credentials.TenantId })) {
            $credentialsForReuse += $completedEnvironment.Credentials
        }
        if (-not [string]::IsNullOrWhiteSpace($completedEnvironment.ServiceAccountUPN) -and $serviceAccountsForReuse -notcontains $completedEnvironment.ServiceAccountUPN) {
            $serviceAccountsForReuse += $completedEnvironment.ServiceAccountUPN
        }
    }

    return @($completedEnvironments)
}
