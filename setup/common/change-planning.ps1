function Copy-ApplyConfigArtifactFile {
    <#
    .SYNOPSIS
        Copies generated repository files into the apply-config artifact folder.
    .DESCRIPTION
        Acts only when APPLY_CONFIG_ARTIFACT_DIR is set, which the apply-config workflows
        set and upload as a run artifact. Each path keeps its repository-relative location
        under the folder so users can copy the files back in place. Returns the folder, or
        $null when none is configured. Paths must name existing files under RepoRoot.
    .PARAMETER RepoRoot
        Repository root that RelativePaths are resolved against.
    .PARAMETER RelativePaths
        Repository-relative file paths to copy.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter()][AllowEmptyCollection()][string[]]$RelativePaths
    )

    $artifactDirectory = $env:APPLY_CONFIG_ARTIFACT_DIR
    if ([string]::IsNullOrWhiteSpace($artifactDirectory)) {
        return $null
    }

    foreach ($relativePath in @($RelativePaths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        $destination = Join-Path $artifactDirectory $relativePath
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $RepoRoot $relativePath) -Destination $destination -Force
    }

    return $artifactDirectory
}

function Copy-SetupEnvironmentConfiguration {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()][object]$Configuration
    )

    if ($null -eq $Configuration) {
        return $null
    }

    $copy = [ordered]@{}
    foreach ($property in $Configuration.PSObject.Properties) {
        if ($property.Name -eq 'Credentials' -and $null -ne $property.Value) {
            $credentials = [ordered]@{}
            foreach ($credentialProperty in $property.Value.PSObject.Properties) {
                $credentials[$credentialProperty.Name] = $credentialProperty.Value
            }
            $copy[$property.Name] = [pscustomobject]$credentials
        }
        else {
            $copy[$property.Name] = $property.Value
        }
    }

    return [pscustomobject]$copy
}

function Get-DefaultSetupBranchName {
    # Sanitization can erase a name, so use setup/main fallbacks. UTC seconds make
    # readable suggestions, not collision-proof branch reservations.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$BaseBranch,
        [Parameter()][string]$Context = 'setup'
    )

    $safeContext = ConvertTo-UrlSafeName -Name $Context
    if ([string]::IsNullOrWhiteSpace($safeContext)) {
        $safeContext = 'setup'
    }

    $safeBaseBranch = ConvertTo-UrlSafeName -Name $BaseBranch
    if ([string]::IsNullOrWhiteSpace($safeBaseBranch)) {
        $safeBaseBranch = 'main'
    }

    $timestamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddHHmmss')
    return "alm4dataverse/$safeContext-$safeBaseBranch-$timestamp"
}

function Test-SetupEnvironmentConfigurationChanged {
    <#
    .SYNOPSIS
        Checks whether a selected environment differs from discovered provider state.
    .DESCRIPTION
        Provider state normally omits secret values. When an in-memory baseline does
        include one, compare it without exposing either value in the change plan.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object]$Configuration,
        [Parameter()][AllowNull()][object]$ExistingConfiguration
    )

    if ($null -eq $Configuration) {
        return $false
    }
    if ($null -eq $ExistingConfiguration) {
        return $true
    }

    foreach ($propertyName in @('ShortName', 'Url', 'ServiceAccountUPN', 'ServiceAccountBusinessUnit')) {
        $selectedValue = [string](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName $propertyName)
        $existingValue = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingConfiguration -PropertyName $propertyName)
        if (-not [string]::Equals($selectedValue.TrimEnd('/'), $existingValue.TrimEnd('/'), [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    return Test-SetupEnvironmentCredentialsChanged `
        -SelectedAuthConfig (Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Credentials') `
        -ExistingAuthConfig (Get-OptionalObjectPropertyValue -InputObject $ExistingConfiguration -PropertyName 'Credentials')
}

function Test-SetupEnvironmentCredentialsChanged {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object]$SelectedAuthConfig,
        [Parameter()][AllowNull()][object]$ExistingAuthConfig
    )

    if ($null -eq $SelectedAuthConfig -or $null -eq $ExistingAuthConfig) {
        return ($null -ne $SelectedAuthConfig) -or ($null -ne $ExistingAuthConfig)
    }

    foreach ($propertyName in @('ApplicationId', 'TenantId', 'AuthType', 'IsExistingServiceConnection')) {
        $selectedValue = [string](Get-OptionalObjectPropertyValue -InputObject $SelectedAuthConfig -PropertyName $propertyName)
        $existingValue = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingAuthConfig -PropertyName $propertyName)
        if (-not [string]::Equals($selectedValue, $existingValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    $selectedSecret = [string](Get-OptionalObjectPropertyValue -InputObject $SelectedAuthConfig -PropertyName 'ClientSecret')
    $existingSecret = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingAuthConfig -PropertyName 'ClientSecret')
    return (
        (-not [string]::IsNullOrWhiteSpace($selectedSecret) -and
            -not [string]::Equals($selectedSecret, $existingSecret, [System.StringComparison]::Ordinal)) -or
        [bool](Get-OptionalObjectPropertyValue -InputObject $SelectedAuthConfig -PropertyName 'RotateSecret')
    )
}

function Test-SetupFederationChanged {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object]$Configuration,
        [Parameter()][AllowNull()][object]$ExistingConfiguration
    )

    if ($null -eq $Configuration) {
        return $false
    }
    if ($null -eq $ExistingConfiguration) {
        return $true
    }

    $credentials = Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Credentials'
    $existingCredentials = Get-OptionalObjectPropertyValue -InputObject $ExistingConfiguration -PropertyName 'Credentials'
    foreach ($propertyName in @('ShortName', 'ApplicationId', 'AuthType')) {
        $selectedValue = if ($propertyName -eq 'ShortName') {
            Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName $propertyName
        }
        else {
            Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName $propertyName
        }
        $existingValue = if ($propertyName -eq 'ShortName') {
            Get-OptionalObjectPropertyValue -InputObject $ExistingConfiguration -PropertyName $propertyName
        }
        else {
            Get-OptionalObjectPropertyValue -InputObject $existingCredentials -PropertyName $propertyName
        }
        if (-not [string]::Equals([string]$selectedValue, [string]$existingValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    return $false
}

function Test-SetupDataversePrincipalsChanged {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object]$Configuration,
        [Parameter()][AllowNull()][object]$ExistingConfiguration
    )

    if ($null -eq $Configuration) {
        return $false
    }
    if ($null -eq $ExistingConfiguration) {
        return $true
    }

    $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'Credentials') -PropertyName 'ApplicationId')
    $existingApplicationId = [string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $ExistingConfiguration -PropertyName 'Credentials') -PropertyName 'ApplicationId')
    $serviceAccount = [string](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'ServiceAccountUPN')
    $existingServiceAccount = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingConfiguration -PropertyName 'ServiceAccountUPN')
    $serviceAccountBusinessUnit = ([string](Get-OptionalObjectPropertyValue -InputObject $Configuration -PropertyName 'ServiceAccountBusinessUnit')).Trim()
    $existingServiceAccountBusinessUnit = ([string](Get-OptionalObjectPropertyValue -InputObject $ExistingConfiguration -PropertyName 'ServiceAccountBusinessUnit')).Trim()

    return (
        -not [string]::Equals($applicationId, $existingApplicationId, [System.StringComparison]::OrdinalIgnoreCase) -or
        -not [string]::Equals($serviceAccount, $existingServiceAccount, [System.StringComparison]::OrdinalIgnoreCase) -or
        -not [string]::Equals($serviceAccountBusinessUnit, $existingServiceAccountBusinessUnit, [System.StringComparison]::OrdinalIgnoreCase)
    )
}

function Get-SetupDataversePrincipalChanges {
    <#
    .SYNOPSIS
        Plans Dataverse application and service-account user and role changes.
    .DESCRIPTION
        Always targets the root business unit for the application user and checks both
        its System Administrator and System Customizer role assignments. The service
        account targets ServiceAccountBusinessUnit when supplied, otherwise the root
        business unit, and checks its System Administrator role there. Existing
        service-account users in another business unit plan a move before the target
        business unit role association is checked. Missing or ambiguous business units
        and missing roles throw rather than guessing.
    .PARAMETER SilentOnly
        Uses only a cached Dataverse token instead of prompting for interactive sign-in.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the pending principal and role changes for one environment.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$ApplicationId,
        [Parameter(Mandatory)][string]$ServiceAccountUPN,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter()][AllowEmptyString()][string]$ServiceAccountBusinessUnit = '',
        [Parameter()][switch]$SilentOnly
    )

    $tokenParameters = @{
        ResourceUrl = $EnvironmentUrl
        TenantId    = $TenantId
    }
    if ($SilentOnly) {
        $tokenParameters.SilentOnly = $true
    }
    $connection = Get-DataverseConnection `
        -Url $EnvironmentUrl `
        -AccessToken (Get-SetupAccessTokenCallback @tokenParameters)
    if (-not $connection) {
        throw "Could not inspect Dataverse users and roles in '$EnvironmentName' ($EnvironmentUrl); the review cannot determine the changes."
    }

    $inspectionPrefix = "Could not inspect Dataverse users and roles in '$EnvironmentName'"
    try {
        $rootBusinessUnit = Resolve-SetupDataverseBusinessUnit -Connection $connection -BusinessUnitName ''
    }
    catch {
        throw "${inspectionPrefix}: $($_.Exception.Message)"
    }

    $serviceBusinessUnit = $rootBusinessUnit
    if (-not [string]::IsNullOrWhiteSpace($ServiceAccountBusinessUnit)) {
        try {
            $serviceBusinessUnit = Resolve-SetupDataverseBusinessUnit -Connection $connection -BusinessUnitName $ServiceAccountBusinessUnit
        }
        catch {
            throw "${inspectionPrefix}: $($_.Exception.Message)"
        }
    }

    $rootRoles = @{}
    foreach ($rootRoleName in @('System Administrator', 'System Customizer')) {
        $rootRole = Get-DataverseRecord `
            -Connection $connection `
            -TableName 'role' `
            -FilterValues @{ name = $rootRoleName; businessunitid = $rootBusinessUnit.Id } `
            -Columns 'roleid' |
            Select-Object -First 1
        if (-not $rootRole) {
            throw "${inspectionPrefix}: the root business unit $rootRoleName role was not found."
        }
        $rootRoles[$rootRoleName] = $rootRole
    }

    $serviceRole = $rootRoles['System Administrator']
    if (-not [string]::Equals($serviceBusinessUnit.Id, $rootBusinessUnit.Id, [System.StringComparison]::OrdinalIgnoreCase)) {
        $serviceRole = Get-DataverseRecord `
            -Connection $connection `
            -TableName 'role' `
            -FilterValues @{ name = 'System Administrator'; businessunitid = $serviceBusinessUnit.Id } `
            -Columns 'roleid' |
            Select-Object -First 1
        if (-not $serviceRole) {
            throw "${inspectionPrefix}: the System Administrator role for $($serviceBusinessUnit.DisplayName) was not found."
        }
    }

    $changes = [System.Collections.Generic.List[object]]::new()
    $target = "$EnvironmentName ($EnvironmentUrl)"
    $principals = @(
        [pscustomobject]@{
            Label            = 'application user'
            Identifier       = $ApplicationId
            Filter           = @{ applicationid = $ApplicationId }
            TargetUnit       = $rootBusinessUnit
            Roles            = @(
                [pscustomobject]@{ Name = 'System Administrator'; Record = $rootRoles['System Administrator'] }
                [pscustomobject]@{ Name = 'System Customizer'; Record = $rootRoles['System Customizer'] }
            )
            IsServiceAccount = $false
        }
        [pscustomobject]@{
            Label            = 'service-account user'
            Identifier       = $ServiceAccountUPN
            Filter           = @{ domainname = $ServiceAccountUPN }
            TargetUnit       = $serviceBusinessUnit
            Roles            = @(
                [pscustomobject]@{ Name = 'System Administrator'; Record = $serviceRole }
            )
            IsServiceAccount = $true
        }
    )

    foreach ($principal in $principals) {
        $targetUnit = $principal.TargetUnit
        $user = Get-DataverseRecord `
            -Connection $connection `
            -TableName 'systemuser' `
            -FilterValues $principal.Filter `
            -Columns 'systemuserid', 'businessunitid' |
            Select-Object -First 1
        $userExists = $null -ne $user

        if (-not $userExists) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Create'
                    Resource = "Dataverse $($principal.Label)"
                    Target   = $target
                    Details  = "Create $($principal.Label) '$($principal.Identifier)' in $($targetUnit.DisplayName)."
                })
        }
        elseif (
            $principal.IsServiceAccount -and
            -not [string]::Equals((Get-SetupSecurityLookupId $user.businessunitid), [string]$targetUnit.Id, [System.StringComparison]::OrdinalIgnoreCase)
        ) {
            $changes.Add([pscustomobject]@{
                    Action   = 'Update'
                    Resource = 'Dataverse service-account user'
                    Target   = $target
                    Details  = "Move existing service-account user '$($principal.Identifier)' to $($targetUnit.DisplayName)."
                })
        }

        foreach ($requiredRole in @($principal.Roles)) {
            $roleName = [string]$requiredRole.Name
            $roleDescription = if ($targetUnit.IsRoot) {
                "the root-business-unit $roleName role"
            }
            else {
                "the $roleName role in $($targetUnit.DisplayName)"
            }

            if (-not $userExists) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Grant'
                        Resource = "Dataverse $roleName role"
                        Target   = $target
                        Details  = "Assign $roleDescription to the new $($principal.Label) '$($principal.Identifier)'."
                    })
                continue
            }

            $association = Get-DataverseRecord `
                -Connection $connection `
                -TableName 'systemuserroles' `
                -FilterValues @{ systemuserid = $user.systemuserid; roleid = $requiredRole.Record.roleid } `
                -Top 1
            if (-not $association) {
                $changes.Add([pscustomobject]@{
                        Action   = 'Grant'
                        Resource = "Dataverse $roleName role"
                        Target   = $target
                        Details  = "Assign $roleDescription to existing $($principal.Label) '$($principal.Identifier)'."
                    })
            }
        }
    }

    return @($changes.ToArray())
}

function Get-SetupDataversePrincipalChangePlan {
    <#
    .SYNOPSIS
        Plans Dataverse user and role changes, warning when a target environment cannot be inspected.
    .DESCRIPTION
        Calls Get-SetupDataversePrincipalChanges for one environment on every call; results
        are not cached. The first attempt uses a cached Dataverse token; choosing Retry allows
        interactive sign-in when no cached token exists. On any inspection error the user sees
        the access and target-environment requirements and can retry or continue. Continuing
        returns a Review resource change so Preview and Apply still disclose the unassessed
        environment. Headless runs record the warning and continue without prompting.
    .PARAMETER EnvironmentUrl
        Dataverse environment URL to inspect.
    .PARAMETER EnvironmentName
        Short environment name used in warnings and the resource target.
    .PARAMETER ApplicationId
        Entra application ID planned as a Dataverse application user.
    .PARAMETER ServiceAccountUPN
        Service account UPN planned as a Dataverse user.
    .PARAMETER ServiceAccountBusinessUnit
        Optional business unit for the service account. Empty uses the root business unit.
    .PARAMETER TenantId
        Entra tenant used by setup authentication.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$ApplicationId,
        [Parameter(Mandatory)][string]$ServiceAccountUPN,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter()][AllowEmptyString()][string]$ServiceAccountBusinessUnit = ''
    )

    $requirementLines = @(
        "The signed-in setup user needs access to '$EnvironmentName' ($EnvironmentUrl)."
        'To assess changes, the user needs read access to business units, security roles, users and role assignments (System Administrator or equivalent).'
        'To apply changes, the user needs permission to manage application users and assign the System Administrator and System Customizer roles.'
        'In the target environment, the deployment application user (service principal) must exist or be creatable, with the System Administrator and System Customizer roles.'
        'In the target environment, the service account must be an enabled licensed user that exists or can be created, with the System Administrator role in its target business unit.'
    )
    $requirementText = $requirementLines -join ' '
    $silentOnly = $true
    while ($true) {
        $parameters = @{
            EnvironmentUrl             = $EnvironmentUrl
            EnvironmentName            = $EnvironmentName
            ApplicationId              = $ApplicationId
            ServiceAccountUPN          = $ServiceAccountUPN
            ServiceAccountBusinessUnit = $ServiceAccountBusinessUnit
            TenantId                   = $TenantId
            SilentOnly                 = $silentOnly
        }
        try {
            return @(Get-SetupDataversePrincipalChanges @parameters)
        }
        catch {
            if ((Test-IsSetupWizardBackException -Exception $_.Exception) -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                throw
            }

            $failure = "Could not inspect Dataverse users and roles in '$EnvironmentName' ($EnvironmentUrl): $($_.Exception.Message)"
            $guidanceLines = @($failure) + $requirementLines
            $headlessMode = [bool](Get-Variable -Name 'headlessMode' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
            if ($headlessMode) {
                Write-Host "Warning: $failure Continuing without checking this environment." -ForegroundColor Yellow
            }
            else {
                Write-Host "Warning: $failure" -ForegroundColor Yellow
                $choice = Select-FromMenu `
                    -Title "Warning: could not check Dataverse access for '$EnvironmentName'" `
                    -Items @('Retry', 'Continue without checking') `
                    -PromptGuidanceLines $guidanceLines `
                    -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md' `
                    -PromptGuidanceRef (Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue) `
                    -PreserveExistingContent
                if ($null -eq $choice) {
                    throw "Dataverse access check for '$EnvironmentName' was cancelled."
                }
                if ($choice -eq 0) {
                    $silentOnly = $false
                    continue
                }
                if ($choice -ne 1) {
                    throw "Unrecognized Dataverse access warning choice: $choice"
                }
            }

            return @([pscustomobject]@{
                    Action   = 'Review'
                    Resource = 'Dataverse environment access'
                    Target   = "$EnvironmentName ($EnvironmentUrl)"
                    Details  = "$failure $requirementText Setup will still attempt to create application and service-account users and assign roles when you apply. Grant access and preview again to include the exact Dataverse user and role changes in this plan."
                })
        }
    }
}

function Get-RepoChangePublishPlan {
    <#
    .SYNOPSIS
        Collects a provider-neutral repository publication decision without publishing.
    .DESCRIPTION
        Returns Mode, BranchName, TargetBranch, CommitMessage, PullRequestTitle and
        PullRequestDescription. Direct mode can target BaseBranch or another entered
        branch and has null PR fields; PullRequest mode always targets BaseBranch.
        A cancelled menu throws. Branch existence/protection is not checked here.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ProviderName,
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$BaseBranch,
        [Parameter(Mandatory)][string]$DefaultCommitMessage,
        [Parameter(Mandatory)][string]$DefaultPullRequestTitle,
        [Parameter()][string]$DefaultPullRequestDescription,
        [Parameter()][string[]]$GuidanceLines,
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref
    )

    $defaultGuidance = @(
        "Choose how setup should publish generated updates to '$RepositoryName'.",
        "Direct commit applies changes immediately and is best when fast activation matters more than review.",
        "Branch + pull request adds review/check gates and is best when governance or branch protection is required."
    )

    $menuItems = @(
        "Commit directly to '$BaseBranch'",
        'Commit directly to another branch',
        "Push a branch and open a pull request into '$BaseBranch'"
    )

    $selection = Select-FromMenu `
        -Title "How should the $ProviderName repository changes be published?" `
        -Items $menuItems `
        -PromptGuidanceLines @($defaultGuidance + @($GuidanceLines) + @(
                "Choose whether to apply $ProviderName repository changes directly or through a pull request.",
                'Use direct commit for immediate activation, or branch + PR when review/approval is required.'
            )) `
        -PromptGuidanceDocRelativePath $DocRelativePath `
        -PromptGuidanceRef $Ref
    if ($null -eq $selection) {
        throw "No repository publish option selected."
    }

    switch ($selection) {
        0 {
            return [pscustomobject]@{
                Mode                   = 'Direct'
                BranchName             = $BaseBranch
                TargetBranch           = $BaseBranch
                CommitMessage          = $DefaultCommitMessage
                PullRequestTitle       = $null
                PullRequestDescription = $null
            }
        }
        1 {
            $directBranch = Read-TextWithDefault -Prompt 'Branch to commit to' -DefaultValue $BaseBranch
            return [pscustomobject]@{
                Mode                   = 'Direct'
                BranchName             = $directBranch
                TargetBranch           = $directBranch
                CommitMessage          = $DefaultCommitMessage
                PullRequestTitle       = $null
                PullRequestDescription = $null
            }
        }
        2 {
            $defaultBranchName = Get-DefaultSetupBranchName -BaseBranch $BaseBranch -Context $RepositoryName
            $sourceBranch = Read-TextWithDefault -Prompt 'Branch to push for the pull request' -DefaultValue $defaultBranchName
            $prTitle = Read-TextWithDefault -Prompt 'Pull request title' -DefaultValue $DefaultPullRequestTitle

            return [pscustomobject]@{
                Mode                   = 'PullRequest'
                BranchName             = $sourceBranch
                TargetBranch           = $BaseBranch
                CommitMessage          = $DefaultCommitMessage
                PullRequestTitle       = $prTitle
                PullRequestDescription = $DefaultPullRequestDescription
            }
        }
    }
}

function Get-BranchTargetedRepoChangePublishPlan {
    <#
    .SYNOPSIS
        Collects a direct-commit or PR plan for one fixed target branch.
    .DESCRIPTION
        Returns the publication fields used by Get-RepoChangePublishPlan, but never
        offers another target: TargetBranch stays fixed in both modes. BranchName
        is the direct target or the entered PR source. When ExistingPlan supplies a
        current mode, that choice is listed first and marked current while its branch
        and title values seed the editable defaults. Cancellation throws; this helper
        prompts only and does not contact the provider or validate branches.
    .PARAMETER ExistingPlan
        A previously selected publication plan, or null when no choice has been made.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProviderName,
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$TargetBranch,
        [Parameter(Mandatory)][string]$DefaultCommitMessage,
        [Parameter(Mandatory)][string]$DefaultPullRequestTitle,
        [Parameter()][string]$DefaultPullRequestDescription,
        [Parameter()][AllowNull()][object]$ExistingPlan,
        [Parameter()][string[]]$GuidanceLines,
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref
    )

    $defaultGuidance = @(
        "Choose how setup should publish branch-specific updates for '$TargetBranch' in '$RepositoryName'.",
        "Direct commit updates '$TargetBranch' immediately and is best when instant activation is intended.",
        "Branch + pull request adds review/check gates and is best when '$TargetBranch' must be controlled before changes land."
    )

    $existingMode = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingPlan -PropertyName 'Mode')
    $existingBranchName = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingPlan -PropertyName 'BranchName')
    $existingCommitMessage = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingPlan -PropertyName 'CommitMessage')
    $existingPullRequestTitle = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingPlan -PropertyName 'PullRequestTitle')
    $existingPullRequestDescription = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingPlan -PropertyName 'PullRequestDescription')

    $effectiveCommitMessage = if ([string]::IsNullOrWhiteSpace($existingCommitMessage)) { $DefaultCommitMessage } else { $existingCommitMessage }
    $directLabel = "Commit directly to '$TargetBranch'"
    $pullRequestLabel = "Push a branch and open a pull request into '$TargetBranch'"

    # SelectionPrompt has no default-index API, so the current mode is placed first
    # and labeled instead. Steps without an existing plan keep the original order.
    $modeOptions = if ($existingMode -eq 'PullRequest') {
        @(
            [pscustomobject]@{ Mode = 'PullRequest'; Label = "$pullRequestLabel (current)" }
            [pscustomobject]@{ Mode = 'Direct'; Label = $directLabel }
        )
    }
    else {
        @(
            [pscustomobject]@{ Mode = 'Direct'; Label = $(if ($existingMode -eq 'Direct') { "$directLabel (current)" } else { $directLabel }) }
            [pscustomobject]@{ Mode = 'PullRequest'; Label = $pullRequestLabel }
        )
    }

    $selection = Select-FromMenu `
        -Title "How should the $ProviderName changes for branch '$TargetBranch' be published?" `
        -Items @($modeOptions.Label) `
        -PromptGuidanceLines @($defaultGuidance + @($GuidanceLines) + @(
                "Choose whether branch '$TargetBranch' updates should be applied directly or via a pull request.",
                'Use direct commit for immediate branch updates, or branch + PR when checks and review gates are needed.'
            )) `
        -PromptGuidanceDocRelativePath $DocRelativePath `
        -PromptGuidanceRef $Ref
    if ($null -eq $selection) {
        throw "No repository publish option selected for branch '$TargetBranch'."
    }

    $selectedMode = $modeOptions[$selection].Mode
    if ($selectedMode -eq 'Direct') {
        return [pscustomobject]@{
            Mode                   = 'Direct'
            BranchName             = $TargetBranch
            TargetBranch           = $TargetBranch
            CommitMessage          = $effectiveCommitMessage
            PullRequestTitle       = $null
            PullRequestDescription = $null
        }
    }

    $defaultBranchName = if ($existingMode -eq 'PullRequest' -and -not [string]::IsNullOrWhiteSpace($existingBranchName)) {
        $existingBranchName
    }
    else {
        Get-DefaultSetupBranchName -BaseBranch $TargetBranch -Context $RepositoryName
    }
    $defaultPullRequestTitle = if ($existingMode -eq 'PullRequest' -and -not [string]::IsNullOrWhiteSpace($existingPullRequestTitle)) {
        $existingPullRequestTitle
    }
    else {
        $DefaultPullRequestTitle
    }
    $defaultPullRequestDescription = if ($existingMode -eq 'PullRequest' -and -not [string]::IsNullOrWhiteSpace($existingPullRequestDescription)) {
        $existingPullRequestDescription
    }
    else {
        $DefaultPullRequestDescription
    }

    $sourceBranch = Read-TextWithDefault -Prompt 'Branch to push for the pull request' -DefaultValue $defaultBranchName
    $prTitle = Read-TextWithDefault -Prompt 'Pull request title' -DefaultValue $defaultPullRequestTitle

    return [pscustomobject]@{
        Mode                   = 'PullRequest'
        BranchName             = $sourceBranch
        TargetBranch           = $TargetBranch
        CommitMessage          = $effectiveCommitMessage
        PullRequestTitle       = $prTitle
        PullRequestDescription = $defaultPullRequestDescription
    }
}

function Get-CredentialSummaryText {
    # Only identity/type fields are read, never secret values. Name wins over
    # ApplicationId; existing connections have their own label; null returns empty.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]$Credentials
    )

    if ($null -eq $Credentials) {
        return ''
    }

    $name = ''
    if ($null -ne $Credentials.PSObject.Properties['Name'] -and -not [string]::IsNullOrWhiteSpace($Credentials.Name)) {
        $name = [string]$Credentials.Name
    }
    elseif ($null -ne $Credentials.PSObject.Properties['ApplicationId'] -and -not [string]::IsNullOrWhiteSpace($Credentials.ApplicationId)) {
        $name = [string]$Credentials.ApplicationId
    }

    if ($null -ne $Credentials.PSObject.Properties['IsExistingServiceConnection'] -and $Credentials.IsExistingServiceConnection) {
        if (-not [string]::IsNullOrWhiteSpace($name)) {
            return "Existing service connection - $name"
        }
        return 'Existing service connection'
    }

    $authType = 'Credential'
    if ($null -ne $Credentials.PSObject.Properties['AuthType'] -and -not [string]::IsNullOrWhiteSpace($Credentials.AuthType)) {
        $authType = [string]$Credentials.AuthType
    }

    if (-not [string]::IsNullOrWhiteSpace($name)) {
        return "$authType - $name"
    }

    return $authType
}

function Show-EnvironmentConfigurationTable {
    # Expected rows have ShortName, FriendlyName, Url and Credentials; only the
    # ServiceAccountUPN and ServiceAccountBusinessUnit fields are optional here.
    # Credential summaries omit secrets; an empty business unit displays as root.
    [CmdletBinding()]
    param(
        [Parameter()][array]$EnvironmentConfigurations,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    Initialize-SpectreConsole

    $items = @($EnvironmentConfigurations)
    if ($items.Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[grey]No environments selected yet.[/]')
        return
    }

    [Spectre.Console.AnsiConsole]::MarkupLine('[bold yellow]Environment plan[/]')
    $table = New-SpectreTable -Columns @('Short name', 'Friendly name', 'Environment', 'Credential', 'Service account', 'Service account BU')
    foreach ($env in $items) {
        $serviceAccountUPN = ''
        if ($env.PSObject.Properties.Name -contains 'ServiceAccountUPN' -and -not [string]::IsNullOrWhiteSpace($env.ServiceAccountUPN)) {
            $serviceAccountUPN = [string]$env.ServiceAccountUPN
        }
        $serviceAccountBusinessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $env -PropertyName 'ServiceAccountBusinessUnit')
        if ([string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
            $serviceAccountBusinessUnit = 'Root (default)'
        }
        $environmentTarget = [string]$env.Url
        if ([string]::IsNullOrWhiteSpace($environmentTarget)) {
            $environmentTarget = [string](Get-OptionalObjectPropertyValue -InputObject $env -PropertyName 'PowerPlatformEnvironmentId')
        }

        Add-SpectreTableRow -Table $table -Cells @(
            [string]$env.ShortName,
            [string]$env.FriendlyName,
            $environmentTarget,
            (Get-CredentialSummaryText -Credentials $env.Credentials),
            $serviceAccountUPN,
            $serviceAccountBusinessUnit
        )
    }

    [Spectre.Console.AnsiConsole]::Write($table)

    # Keep the best-practice warning visible in the final plan, not only while editing.
    foreach ($warning in @(Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations $items -Suppressions $Suppressions)) {
        [Spectre.Console.AnsiConsole]::MarkupLine("[yellow]Warning: $([Spectre.Console.Markup]::Escape($warning))[/]")
    }
}

function Get-SetupSingleBranchPublishPlan {
    <#
    .SYNOPSIS
        Collects one publication plan: a target branch plus direct-commit or PR mode.
    .DESCRIPTION
        Setup publishes the generated files for every configured branch in a single
        change on the selected target branch. The default branch is offered first;
        branch choice and mode each prompt once, so guided setup no longer plans a
        separate publication per branch. When no branches are configured yet, the
        default branch is used without a branch prompt because guided setup asks for
        the publication method before a new repository has chosen its branches.
        ExistingPlan seeds the mode choice and editable defaults. Cancellation throws;
        this helper prompts only.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ProviderName,
        [Parameter(Mandatory)][string]$RepositoryName,
        [Parameter(Mandatory)][string]$DefaultBranch,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$BranchStates,
        [Parameter(Mandatory)][string]$DefaultCommitMessage,
        [Parameter(Mandatory)][string]$DefaultPullRequestDescription,
        [Parameter()][AllowNull()][object]$ExistingPlan,
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref
    )

    $configuredBranchNames = @($BranchStates |
            ForEach-Object { [string]$_.BranchName } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Select-Object -Unique)
    if ($configuredBranchNames.Count -eq 0) {
        $configuredBranchNames = @($DefaultBranch)
    }

    $orderedBranchNames = @([string]$DefaultBranch) + @($configuredBranchNames | Where-Object { $_ -ine $DefaultBranch })
    $targetBranch = [string]$orderedBranchNames[0]
    if ($orderedBranchNames.Count -gt 1) {
        $branchMenuItems = @($orderedBranchNames | ForEach-Object {
            if ($_ -ieq $DefaultBranch) { "Commit to '$_' (default branch)" } else { "Commit to '$_'" }
        })
        $branchSelection = Select-FromMenu `
            -Title "Which branch should receive the $ProviderName changes?" `
            -Items $branchMenuItems `
            -PromptGuidanceLines @(
                'Generated caller files for every configured branch are committed to the selected branch in a single change.',
                'Use a pull request when the selected branch is protected or review is required.'
            ) `
            -PromptGuidanceDocRelativePath $DocRelativePath `
            -PromptGuidanceRef $Ref
        if ($null -eq $branchSelection) {
            throw 'No publication branch selected.'
        }

        $targetBranch = [string]$orderedBranchNames[$branchSelection]
    }
    return Get-BranchTargetedRepoChangePublishPlan `
        -ProviderName $ProviderName `
        -RepositoryName $RepositoryName `
        -TargetBranch $targetBranch `
        -DefaultCommitMessage $DefaultCommitMessage `
        -DefaultPullRequestTitle $DefaultCommitMessage `
        -DefaultPullRequestDescription $DefaultPullRequestDescription `
        -ExistingPlan $ExistingPlan `
        -GuidanceLines @(
            "The generated files for every configured branch are published to '$targetBranch' in a single change.",
            'Direct commit updates the target branch immediately; the pull-request path adds review before the change lands.'
        ) `
        -DocRelativePath $DocRelativePath `
        -Ref $Ref
}

function Get-BoundedSetupIdentifier {
    <#
    .SYNOPSIS
        Returns a deterministic identifier within a maximum length.
    .DESCRIPTION
        Adds Disambiguator to Value when the result fits. Longer values keep a prefix
        and append Separator plus the first eight hex characters of SHA256(HashSource
        plus Disambiguator), preserving uniqueness while staying within MaxLength.
        Callers supply sanitized values using only characters valid for Separator.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory)][ValidateRange(10, 512)][int]$MaxLength,
        [Parameter()][AllowEmptyString()][string]$HashSource = '',
        [Parameter()][AllowEmptyString()][string]$Disambiguator = '',
        [Parameter()][ValidateSet('_', '-')][string]$Separator = '_'
    )

    $candidate = "$Value$Disambiguator"
    if ($candidate.Length -le $MaxLength) {
        return $candidate
    }

    $hashText = if ([string]::IsNullOrEmpty($HashSource)) { $Value } else { $HashSource }
    $hashInput = "$hashText$Disambiguator"
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($hashInput))
    }
    finally {
        $sha.Dispose()
    }
    $hash = ([System.BitConverter]::ToString($bytes) -replace '-', '').Substring(0, 8).ToLowerInvariant()
    $suffix = "$Separator$hash"
    $prefixLength = $MaxLength - $suffix.Length
    $prefix = if ($Value.Length -gt $prefixLength) { $Value.Substring(0, $prefixLength) } else { $Value }
    $prefix = $prefix.TrimEnd('_', '-', '.')
    if ([string]::IsNullOrEmpty($prefix)) {
        $prefix = 'x'
    }
    return "$prefix$suffix"
}
