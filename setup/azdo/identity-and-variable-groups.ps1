function Get-PowerPlatformSCCredential {
    <#
    .SYNOPSIS
    Interactively selects, creates or reuses deployment credentials for an environment.
    .NOTES
    Returns credential metadata, not necessarily a secret: existing endpoints can be
    represented by IsExistingServiceConnection with a null ClientSecret. Explicit
    rotation marks the credential for generation at Apply and clears that marker.
    Cached objects are reused; an existing environment credential is copied before
    rotation. Disabling extension mode limits new/manual choices to secret auth.
    An existing service connection's exact WIF issuer and subject validate a federated credential.
    Actions that need Entra app-registration write access are dimmed and rejected when
    the signed-in account's detected directory access cannot perform them; unknown
    detection leaves them available. WIF is likewise dimmed when continuing an app
    without a usable WIF credential if the account definitively cannot manage it.
    Cancellation throws.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][array]$ExistingCredentials,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$ProjectName,
        [Parameter()][string]$EnvironmentName,
        [Parameter()][bool]$UseAlm4DataverseExtension = $true,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][object]$ExistingCredential
    )

    $allowWif = $UseAlm4DataverseExtension -and $RequiresDataverse

    # 1. Try to find existing Service Connection to see if we can reuse its App ID
    $existingEndpoint = $null
    $existingScAppId = $null
    $existingWifIssuer = $null
    $existingWifSubject = $null
    if ($RequiresDataverse) {
    try {
        $endpoints = @(Get-VSTeamServiceEndpoint -ProjectName $ProjectName -ErrorAction Stop)
        $existingEndpoint = $endpoints |
            Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') -eq $EnvironmentName } |
            Select-Object -First 1
        if ($existingEndpoint -and $existingEndpoint.authorization -and $existingEndpoint.authorization.parameters) {
            $endpointParameters = $existingEndpoint.authorization.parameters
            if ($endpointParameters.PSObject.Properties.Name -contains 'applicationId') {
                $existingScAppId = $endpointParameters.applicationId
            }
            elseif ($endpointParameters.PSObject.Properties.Name -contains 'serviceprincipalid') {
                $existingScAppId = $endpointParameters.serviceprincipalid
            }
            if ($endpointParameters.PSObject.Properties.Name -contains 'workloadIdentityFederationIssuer') {
                $existingWifIssuer = [string]$endpointParameters.workloadIdentityFederationIssuer
            }
            if ($endpointParameters.PSObject.Properties.Name -contains 'workloadIdentityFederationSubject') {
                $existingWifSubject = [string]$endpointParameters.workloadIdentityFederationSubject
            }
        }
    }
    catch {
        if (Test-SetupResourceNotFound -ErrorRecord $_) {
            Write-Verbose 'No service connection was found; continuing credential selection.'
        }
        elseif (Test-SetupPermissionDenied -ErrorRecord $_) {
            Write-Warning "Could not inspect service connection '$EnvironmentName' with the current Azure DevOps permissions. Existing credentials already supplied to setup remain available; otherwise choose manual credentials or request service-connection read access."
        }
        else {
            throw
        }
    }
    }

    if (-not $ExistingCredential -and $existingEndpoint -and -not [string]::IsNullOrWhiteSpace($existingScAppId)) {
        $existingAuthType = if ($existingEndpoint.authorization -and $existingEndpoint.authorization.scheme -eq 'WorkloadIdentityFederation') { 'WIF' } else { 'Secret' }
        $existingTenantId = $TenantId
        if ($existingEndpoint.authorization -and $existingEndpoint.authorization.parameters) {
            if ($existingEndpoint.authorization.parameters.PSObject.Properties.Name -contains 'tenantId' -and -not [string]::IsNullOrWhiteSpace($existingEndpoint.authorization.parameters.tenantId)) {
                $existingTenantId = $existingEndpoint.authorization.parameters.tenantId
            }
            elseif ($existingEndpoint.authorization.parameters.PSObject.Properties.Name -contains 'tenantid' -and -not [string]::IsNullOrWhiteSpace($existingEndpoint.authorization.parameters.tenantid)) {
                $existingTenantId = $existingEndpoint.authorization.parameters.tenantid
            }
        }

        $existingApplication = Resolve-EntraIdApplicationByAppId -ApplicationId $existingScAppId -TenantId $existingTenantId
        $ExistingCredential = [pscustomobject]@{
            Name                        = $(if ($existingApplication -and -not [string]::IsNullOrWhiteSpace($existingApplication.displayName)) { $existingApplication.displayName } else { "Existing-$EnvironmentName" })
            ApplicationId               = $existingScAppId
            ApplicationObjectId         = $(if ($existingApplication) { $existingApplication.id } else { $null })
            ClientSecret                = $null
            TenantId                    = $existingTenantId
            AuthType                    = $existingAuthType
            IsExistingServiceConnection = $true
            HasExistingSecret           = ($existingAuthType -eq 'Secret')
        }
    }

    # 2. Search Entra ID for relevant applications
    $foundApps = @()
    try {
        $graphToken = Get-AuthToken -ResourceUrl (Get-SetupGraphApiUrl) -TenantId $TenantId
        $headers = @{ Authorization = "Bearer $($graphToken.AccessToken)" }

        # If we have an existing SC App ID, ensure it's in the list
        if ($existingScAppId) {
            $alreadyFound = $foundApps | Where-Object { $_.appId -eq $existingScAppId }
            if (-not $alreadyFound) {
                $filter = "appId eq '$existingScAppId'"
                $uri = "$(Get-SetupGraphApiBaseUrl)/applications?`$filter=$filter&`$select=appId,displayName,id"
                $response = Invoke-RestMethod -Uri $uri -Headers $headers -Method Get
                if ($response.value) {
                    $foundApps += $response.value
                }
            }
        }
    }
    catch {
        Write-Warning "Failed to list applications from Entra ID: $($_.Exception.Message)"
    }

    # Detection failures return null capabilities, so the menu stays available when
    # Graph cannot answer; only a definite denial dims an action.
    $entraState = Get-EntraIdApplicationManagementState -TenantId $TenantId
    $menuItems = @()
    $menuActions = @() # To track what each item does
    $dimMenuItems = @()

    if (
        $ExistingCredential -and
        -not [string]::IsNullOrWhiteSpace($ExistingCredential.ApplicationId) -and
        ($allowWif -or $ExistingCredential.AuthType -eq 'Secret')
    ) {
        $existingLabel = "Use existing: $($ExistingCredential.Name) ($($ExistingCredential.ApplicationId))"
        if ($ExistingCredential.AuthType -eq 'Secret' -and $ExistingCredential.HasExistingSecret) {
            $existingLabel += ' [secret already configured]'
        }
        elseif ($ExistingCredential.AuthType -eq 'WIF') {
            $existingLabel += ' [workload identity federation]'
        }

        $menuItems += $existingLabel
        $menuActions += @{ Type = 'Existing'; Creds = $ExistingCredential }
    }

    # Recommend the application already bound to the existing service connection.
    $recommendedApp = $null

    if ($existingScAppId) {
        $recommendedApp = $foundApps | Where-Object { $_.appId -eq $existingScAppId } | Select-Object -First 1
    }

    if ($allowWif -and $recommendedApp) {
        $menuItems += "Use existing: $($recommendedApp.displayName) ($($recommendedApp.appId))"
        $menuActions += @{ Type = 'ExistingSCApp'; App = $recommendedApp }

        # Remove from foundApps to avoid duplicate listing
        $foundApps = $foundApps | Where-Object { $_.appId -ne $recommendedApp.appId }
    }

    # Standard Options
    $createNewLabel = "Create new App Registration (Entra ID)"
    if ($entraState.CanCreateApplications -eq $false) {
        $createNewLabel += ' [requires Entra ID permissions]'
        $dimMenuItems += $createNewLabel
    }
    $menuItems += $createNewLabel
    $menuActions += @{ Type = 'CreateNew' }

    $menuItems += "Enter existing Service Principal details"
    $menuActions += @{ Type = 'Manual' }

    $menuItems += "Create a new application manually (with instructions)"
    $menuActions += @{ Type = 'ManualWithInstructions' }

    $searchLabel = "Search for an existing application by name"
    if ((Get-OptionalObjectPropertyValue -InputObject $entraState -PropertyName 'CanReadApplications') -eq $false) {
        $searchLabel += ' [requires Entra ID permissions]'
        $dimMenuItems += $searchLabel
    }
    $menuItems += $searchLabel
    $menuActions += @{ Type = 'Search' }

    # Cached Credentials
    foreach ($c in $ExistingCredentials) {
        $cachedLabel = "Reuse: $($c.Name) ($($c.ApplicationId))"
        # A reused WIF credential needs a new federated identity credential for this
        # environment's service connection, which requires ownership or an admin role.
        $cachedAuthType = [string](Get-OptionalObjectPropertyValue -InputObject $c -PropertyName 'AuthType')
        if (-not $allowWif -and $cachedAuthType -eq 'WIF') {
            continue
        }
        if ($allowWif -and $cachedAuthType -eq 'WIF') {
            $cachedTenantId = [string](Get-OptionalObjectPropertyValue -InputObject $c -PropertyName 'TenantId')
            if ([string]::IsNullOrWhiteSpace($cachedTenantId)) {
                $cachedTenantId = $TenantId
            }
            $canManageCached = Test-EntraIdApplicationManagement `
                -TenantId $cachedTenantId `
                -ApplicationObjectId ([string](Get-OptionalObjectPropertyValue -InputObject $c -PropertyName 'ApplicationObjectId')) `
                -ApplicationId ([string](Get-OptionalObjectPropertyValue -InputObject $c -PropertyName 'ApplicationId')) `
                -State $(if ($cachedTenantId -ieq $TenantId) { $entraState } else { $null })
            if ($canManageCached -eq $false) {
                $cachedLabel += ' [requires Entra ID permissions]'
                $dimMenuItems += $cachedLabel
            }
        }
        $menuItems += $cachedLabel
        $menuActions += @{ Type = 'Cached'; Creds = $c }
    }

    $guidanceLines = if ($RequiresDataverse) {
        @(
            'Service Principal credentials authenticate the pipeline to Dataverse.',
            'Use a separate App Registration per environment and prefer Workload Identity Federation when extension mode is enabled.',
            'Select existing credentials or create new Service Principal credentials for this environment.',
            'Prefer workload identity federation when available to reduce client secret management.'
        )
    }
    else {
        @(
            'Service Principal credentials authenticate the pipeline to the Power Platform environment.',
            'Dataverse-independent environments require client-secret authentication because they do not use a Power Platform service connection.',
            'Select existing credentials or create new Service Principal credentials for this environment.'
        )
    }
    if ($dimMenuItems.Count -gt 0) {
        $guidanceLines += 'Dimmed actions need Entra ID app-registration permissions that the signed-in account does not have. Ask an Entra administrator or choose another option.'
    }

    $promptNotice = $null
    while ($true) {
        $selection = $null
        while ($null -eq $selection) {
            $currentGuidanceLines = @($guidanceLines)
            if ($promptNotice) {
                $currentGuidanceLines = @($promptNotice) + $currentGuidanceLines
            }
            $selection = Select-FromMenu `
                -Title "Select Service Principal credentials for '$EnvironmentName'" `
                -Items $menuItems `
                -DimItems $dimMenuItems `
                -PromptGuidanceLines $currentGuidanceLines `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $ALM4DataverseRef
            if ($null -eq $selection) { throw "No credential selected." }
            if ($dimMenuItems -contains $menuItems[$selection]) {
                $promptNotice = 'The selected action is unavailable because the signed-in account does not have the required Entra ID permissions. Choose another option or ask an Entra administrator.'
                $selection = $null
            }
        }

        $action = $menuActions[$selection]

        if ($action.Type -eq 'Existing') {
            $selectedCredential = $action.Creds.PSObject.Copy()

            if ($selectedCredential.AuthType -eq 'Secret' -and $selectedCredential.HasExistingSecret) {
                $credentialTenantId = [string](Get-OptionalObjectPropertyValue -InputObject $selectedCredential -PropertyName 'TenantId')
                if ([string]::IsNullOrWhiteSpace($credentialTenantId)) {
                    $credentialTenantId = $TenantId
                }
                $canRotateExistingSecret = Test-EntraIdApplicationManagement `
                    -TenantId $credentialTenantId `
                    -ApplicationObjectId ([string](Get-OptionalObjectPropertyValue -InputObject $selectedCredential -PropertyName 'ApplicationObjectId')) `
                    -ApplicationId ([string](Get-OptionalObjectPropertyValue -InputObject $selectedCredential -PropertyName 'ApplicationId')) `
                    -State $(if ($credentialTenantId -ieq $TenantId) { $entraState } else { $null })

                $secretHandlingItems = @(
                    'Keep the existing client secret',
                    'Generate a new client secret when changes are applied'
                )
                $secretDimItems = @()
                if ($canRotateExistingSecret -eq $false) {
                    $secretHandlingItems[1] += ' [requires Entra ID permissions]'
                    $secretDimItems += $secretHandlingItems[1]
                }

                $secretHandlingSelection = $null
                $secretPromptNotice = $null
                while ($null -eq $secretHandlingSelection) {
                    $secretGuidanceLines = @(
                        'Choose whether to keep the existing secret or generate a new one when changes are applied.',
                        'Rotation is deferred until Apply so the preview can list it before any credential changes.',
                        'Rotate when policy requires renewal or when the existing secret is no longer trusted.'
                    )
                    if ($secretDimItems.Count -gt 0) {
                        $secretGuidanceLines += 'Rotation is unavailable because the signed-in account cannot manage credentials on this App Registration. Ask an Entra administrator or keep the existing secret.'
                    }
                    if ($secretPromptNotice) {
                        $secretGuidanceLines = @($secretPromptNotice) + $secretGuidanceLines
                    }
                    $secretHandlingSelection = Select-FromMenu `
                        -Title "How should setup handle the existing client secret for '$EnvironmentName'?" `
                        -Items $secretHandlingItems `
                        -DimItems $secretDimItems `
                        -PromptGuidanceLines $secretGuidanceLines `
                        -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                        -PromptGuidanceRef $ALM4DataverseRef
                    if ($null -eq $secretHandlingSelection) {
                        throw 'No client secret handling option selected.'
                    }
                    if ($secretDimItems -contains $secretHandlingItems[$secretHandlingSelection]) {
                        $secretPromptNotice = 'That action is unavailable because the signed-in account cannot manage credentials on this App Registration. Choose to keep the existing secret or ask an Entra administrator.'
                        $secretHandlingSelection = $null
                    }
                }

                if ($secretHandlingSelection -eq 1) {
                    if ([string]::IsNullOrWhiteSpace($selectedCredential.ApplicationObjectId)) {
                        $resolvedApplication = Resolve-EntraIdApplicationByAppId -ApplicationId $selectedCredential.ApplicationId -TenantId $selectedCredential.TenantId
                        if ($resolvedApplication) {
                            $selectedCredential.ApplicationObjectId = $resolvedApplication.id
                            if ([string]::IsNullOrWhiteSpace($selectedCredential.Name) -and -not [string]::IsNullOrWhiteSpace($resolvedApplication.displayName)) {
                                $selectedCredential.Name = $resolvedApplication.displayName
                            }
                        }
                    }

                    if ([string]::IsNullOrWhiteSpace($selectedCredential.ApplicationObjectId)) {
                        throw "Cannot generate a new client secret for '$($selectedCredential.ApplicationId)' because the App Registration object id could not be resolved."
                    }

                    # Defer the write to Apply so preview can list it and the user can
                    # still change their mind before any credential is rotated.
                    $selectedCredential | Add-Member -NotePropertyName RotateSecret -NotePropertyValue $true -Force
                    Write-Host 'A new client secret will be generated when changes are applied.' -ForegroundColor Yellow
                    $selectedCredential.IsExistingServiceConnection = $false
                }
                else {
                    # Revisiting the step copies the previous credential, so clear any
                    # rotation request the user has now declined.
                    $selectedCredential | Add-Member -NotePropertyName RotateSecret -NotePropertyValue $false -Force
                }

                return $selectedCredential
            }

            return $selectedCredential
        }
        elseif ($action.Type -eq 'Cached') {
            return $action.Creds
        }
        elseif ($action.Type -eq 'CreateNew') {
            $authType = 'Secret'
            if ($allowWif) {
                # Prompt for authentication type
                Write-Host ""
                $authTypeItems = @(
                    "Workload Identity Federation (recommended, no secrets)",
                    "Service Principal with Secret (traditional)"
                )
                $authTypeSelection = Select-FromMenu -Title "Select authentication type for the new service connection" -Items $authTypeItems -PromptGuidanceLines @(
                    'A service connection is the identity that pipelines use to sign in to your Dataverse environments.',
                    'Workload identity federation (WIF) is strongly recommended. Pipelines prove who they are without a password, so there is no secret to leak or expire.'
                ) -ItemHelp @{
                    $authTypeItems[0] = 'Recommended. No password to store, rotate or leak.'
                    $authTypeItems[1] = 'Uses a password (client secret) that expires and must be stored safely. Choose this only if WIF is not possible.'
                } -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' -PromptGuidanceRef $ALM4DataverseRef
                if ($null -eq $authTypeSelection) { throw "No authentication type selected." }

                $authType = if ($authTypeSelection -eq 1) { 'Secret' } else { 'WIF' }
            }
            else {
                Write-Host $(if ($RequiresDataverse) { 'Using Service Principal with Secret authentication because ALM4Dataverse extension mode is disabled.' } else { 'Using Service Principal with Secret authentication because Dataverse-independent environments do not use a Power Platform service connection.' }) -ForegroundColor Yellow
            }

            $appName = "$ProjectName - $EnvironmentName - deployment"

            if ($authType -eq 'WIF') {
                return New-EntraIdApplication `
                    -DisplayName $appName `
                    -TenantId $TenantId `
                    -AuthType 'WIF' `
                    -CreateNew `
                    -Provider AzureDevOps
            }
            else {
                return New-EntraIdApplication `
                    -DisplayName $appName `
                    -TenantId $TenantId `
                    -AuthType 'Secret' `
                    -CreateNew `
                    -Provider AzureDevOps
            }
        }
        elseif ($action.Type -eq 'ExistingSCApp') {
            if (-not $allowWif) {
                throw "Reusing existing service connection credentials requires ALM4Dataverse extension mode and a Dataverse-required environment. Enable extension mode or enter Service Principal details manually."
            }
            $app = $action.App
            Write-Host "Using existing service connection with App: $($app.displayName) ($($app.appId))" -ForegroundColor Cyan

            # Since the service connection already exists, we just return a marker object
            # The credentials are already configured in the existing service connection
            return [pscustomobject]@{
                Name = $app.displayName
                ApplicationId = $app.appId
                ApplicationObjectId = $app.id
                ClientSecret = $null
                TenantId = $TenantId
                AuthType = 'Unknown' # Existing SC, auth type already configured
                IsExistingServiceConnection = $true
            }
        }
        elseif ($action.Type -eq 'Manual') {
            Write-Host "Enter Service Principal details:" -ForegroundColor Cyan
            $name = Read-TextWithDefault -Prompt 'Credential name (for reuse reference)' -AllowEmpty
            if ([string]::IsNullOrWhiteSpace($name)) { $name = "Credential-" + (Get-Date -Format "HHmm") }

            $credential = Read-SetupEntraIdApplicationCredential `
                -TenantId $TenantId `
                -ProviderName 'AzureDevOps' `
                -Name $name `
                -ApplicationManagementState $entraState `
                -WorkloadIdentityFederationIssuer $existingWifIssuer `
                -WorkloadIdentityFederationSubject $existingWifSubject `
                -DisableWorkloadIdentityFederation:(-not $allowWif) `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $ALM4DataverseRef

            if ((Get-OptionalObjectPropertyValue -InputObject $credential -PropertyName 'BackRequested') -eq $true) {
                $promptNotice = 'Returned to credential selection. Choose an existing credential, enter another application, or try again.'
                continue
            }
            Initialize-EntraIdServicePrincipalForSetupCredential `
                -SetupResult $credential `
                -TenantId $TenantId `
                -ApplicationManagementState $entraState `
                -Provider AzureDevOps
            return $credential
        }
        elseif ($action.Type -eq 'ManualWithInstructions') {
            Write-Host "Create a new application manually (with instructions)" -ForegroundColor Cyan
            $credential = Read-SetupEntraIdApplicationCredential `
                -TenantId $TenantId `
                -ProviderName 'AzureDevOps' `
                -ShowCreationInstructions `
                -ApplicationManagementState $entraState `
                -WorkloadIdentityFederationIssuer $existingWifIssuer `
                -WorkloadIdentityFederationSubject $existingWifSubject `
                -DisableWorkloadIdentityFederation:(-not $allowWif) `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $ALM4DataverseRef

            if ((Get-OptionalObjectPropertyValue -InputObject $credential -PropertyName 'BackRequested') -eq $true) {
                $promptNotice = 'Returned to credential selection. Choose an existing credential, enter another application, or try again.'
                continue
            }
            Initialize-EntraIdServicePrincipalForSetupCredential `
                -SetupResult $credential `
                -TenantId $TenantId `
                -ApplicationManagementState $entraState `
                -Provider AzureDevOps
            return $credential
        }
        elseif ($action.Type -eq 'Search') {
            $searchedApplication = Select-EntraIdApplicationBySearch `
                -TenantId $TenantId `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $ALM4DataverseRef
            if ($null -eq $searchedApplication) {
                $promptNotice = 'No application was selected from search. Choose another credential option or search again.'
                continue
            }

            $credential = Read-SetupEntraIdApplicationCredential `
                -TenantId $TenantId `
                -ProviderName 'AzureDevOps' `
                -ApplicationId ([string]$searchedApplication.appId) `
                -ApplicationManagementState $entraState `
                -WorkloadIdentityFederationIssuer $existingWifIssuer `
                -WorkloadIdentityFederationSubject $existingWifSubject `
                -DisableWorkloadIdentityFederation:(-not $allowWif) `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $ALM4DataverseRef

            if ((Get-OptionalObjectPropertyValue -InputObject $credential -PropertyName 'BackRequested') -eq $true) {
                $promptNotice = 'Returned to credential selection. Choose an existing credential, enter another application, or try again.'
                continue
            }
            Initialize-EntraIdServicePrincipalForSetupCredential `
                -SetupResult $credential `
                -TenantId $TenantId `
                -ApplicationManagementState $entraState `
                -Provider AzureDevOps
            return $credential
        }
    }
}

function Get-DataverseServiceAccountUPN {
    # Returns an existing/cached or manually entered ownership UPN; cancellation throws.
    # An existing value is returned as is. Cached and new values are checked by
    # Confirm-ServiceAccountUPN (Entra user, licence, environment security group for
    # EnvironmentUrl); on findings the user can edit, returning to the menu, or continue.
    [CmdletBinding()]
    param(
        [Parameter()][array]$ExistingServiceAccounts,
        [Parameter()][string]$EnvironmentName,
        [Parameter()][string]$ExistingValue,
        [Parameter()][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $menuItems = @()
    $menuActions = @() # To track what each item does

    # Priority 1: Existing value from variable group (if provided)
    if (-not [string]::IsNullOrWhiteSpace($ExistingValue)) {
        $menuItems += "Use existing: $ExistingValue"
        $menuActions += @{ Type = 'Existing'; UPN = $ExistingValue }
    }

    # Standard Options
    $menuItems += "Enter a new service account UPN"
    $menuActions += @{ Type = 'Manual' }

    # Cached Service Accounts (exclude the existing value to avoid duplication)
    foreach ($sa in $ExistingServiceAccounts) {
        if ($sa -ne $ExistingValue) {
            $menuItems += "Reuse: $sa"
            $menuActions += @{ Type = 'Cached'; UPN = $sa }
        }
    }

    while ($true) {
        $selection = Select-FromMenu `
            -Title "Select Dataverse Service Account for '$EnvironmentName'" `
            -Items $menuItems `
            -PromptGuidanceLines @(
                'The service account owns flow activation and needs a license plus the System Administrator role.',
                'Keep it separate from a personal admin account so automation ownership stays stable.',
                "Choose the service account UPN that will own flow activation and runtime ownership for '$EnvironmentName'.",
                'Reusing an existing service account keeps ownership consistent across runs; entering a new one changes who owns activated processes. Best practice is a different service account for each environment.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#service-account' `
            -PromptGuidanceRef $ALM4DataverseRef
        if ($null -eq $selection) { throw "No service account selected." }

        $action = $menuActions[$selection]

        if ($action.Type -eq 'Existing') {
            return $action.UPN
        }

        if ($action.Type -eq 'Cached') {
            $upn = $action.UPN
        }
        else { # Manual
            Write-Host ""
            Write-Host "IMPORTANT: The service account must be licenced with an appropriate D365/PowerApps/etc licence for your use-case." -ForegroundColor Yellow
            Write-Host ""

            $upn = Read-ServiceAccountUPN
        }

        if (Confirm-ServiceAccountUPN -UserPrincipalName $upn -EnvironmentUrl $EnvironmentUrl -TenantId $TenantId -Suppressions $Suppressions) {
            return $upn
        }
    }
}

function Get-AzDoVariableGroupByName {
    <#
    .SYNOPSIS
    Retrieves a variable group by name without applying VSTeam's user type decoration.
    .DESCRIPTION
    VSTeam 7.15.2 dereferences createdBy and modifiedBy while decorating results, but
    Azure DevOps can return either field as null. The raw request keeps the same lookup
    and error behavior without depending on optional user metadata.
    .PARAMETER ProjectName
    Azure DevOps project containing the variable group.
    .PARAMETER GroupName
    Name of the variable group to retrieve.
    .OUTPUTS
    The raw variable group object, or no output when no group matches.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$GroupName
    )

    $response = Invoke-VSTeamRequest `
        -Method GET `
        -ProjectName $ProjectName `
        -Area 'distributedtask' `
        -Resource 'variablegroups' `
        -Version '5.1-preview.1' `
        -QueryString @{ groupName = $GroupName } `
        -ErrorAction Stop

    return $response.value
}

function Get-AzDoVariableGroupVariable {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()][object]$VariableGroup,
        [Parameter(Mandatory)][string]$VariableName
    )

    $variables = Get-OptionalObjectPropertyValue -InputObject $VariableGroup -PropertyName 'variables'
    if ($variables -is [System.Collections.IDictionary]) {
        foreach ($key in $variables.Keys) {
            if ([string]$key -ieq $VariableName) {
                return $variables[$key]
            }
        }
        return $null
    }

    $variableProperty = $variables.PSObject.Properties |
        Where-Object { $_.Name -ieq $VariableName } |
        Select-Object -First 1
    if ($variableProperty) {
        return $variableProperty.Value
    }

    return $null
}

function Get-AzDoVariableGroupChecks {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the checks configured for a variable group.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$VariableGroupId
    )

    $uri = "https://dev.azure.com/$Organization/$Project/_apis/pipelines/checks/configurations?resourceType=variablegroup&resourceId=$VariableGroupId&api-version=7.1-preview.1"
    $headers = @{ Authorization = "Bearer $($adoAccessToken.Token)" }
    $response = Invoke-RestMethod -Uri $uri -Method Get -Headers $headers
    return @($response.value)
}

function Initialize-AzDoDataverseRuntimeValueState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter()][AllowEmptyCollection()][object[]]$Requirements = @(),
        [Parameter(Mandatory)][string]$ProjectName
    )

    $requirementsToLoad = @($Requirements | Where-Object {
            $runtimeName = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'RuntimeName')
            -not [string]::IsNullOrWhiteSpace($runtimeName) -and
            $null -eq (Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $runtimeName)
        })
    if ($requirementsToLoad.Count -eq 0) {
        return
    }

    $groupName = "Environment-$($EnvironmentConfiguration.ShortName)"
    $group = @(Get-AzDoVariableGroupByName -ProjectName $ProjectName -GroupName $groupName -ErrorAction Stop | Select-Object -First 1)
    $variables = if ($group.Count -gt 0) { Get-OptionalObjectPropertyValue -InputObject $group[0] -PropertyName 'variables' } else { $null }

    foreach ($requirement in $requirementsToLoad) {
        $runtimeName = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'RuntimeName')
        if ([string]::IsNullOrWhiteSpace($runtimeName)) {
            continue
        }

        $variable = $null
        if ($variables -is [System.Collections.IDictionary]) {
            foreach ($key in $variables.Keys) {
                if ([string]$key -ieq $runtimeName) {
                    $variable = $variables[$key]
                    break
                }
            }
        }
        elseif ($null -ne $variables) {
            $variableProperty = $variables.PSObject.Properties |
                Where-Object { $_.Name -ieq $runtimeName } |
                Select-Object -First 1
            if ($variableProperty) {
                $variable = $variableProperty.Value
            }
        }

        $isSensitive = [bool](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'IsSensitive')
        $allowSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'AllowSecret')
        $isConfigured = $false
        $value = $null
        if ($null -ne $variable) {
            $storedValue = Get-OptionalObjectPropertyValue -InputObject $variable -PropertyName 'value'
            $storedAsSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $variable -PropertyName 'isSecret')
            if ($isSensitive -or ($allowSecret -and $storedAsSecret)) {
                $isConfigured = if ($isSensitive) { $storedAsSecret } else { $true }
                $isSensitive = $true
            }
            else {
                $value = $storedValue
                $isConfigured = -not [string]::IsNullOrWhiteSpace([string]$storedValue)
            }
        }

        Update-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $EnvironmentConfiguration `
            -RuntimeName $runtimeName `
            -Value $value `
            -IsConfigured:$isConfigured `
            -IsSensitive:$isSensitive
    }
}

function Get-AzDoDataverseVariableGroupSeedVariables {
    # ServiceAccountBusinessUnit is omitted when empty because setup treats an
    # empty value as the root business unit and must not write the variable.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the variable map used to seed a new group.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][string]$ServiceAccountUPN,
        [Parameter()][AllowEmptyString()][string]$ServiceAccountBusinessUnit = ''
    )

    $variables = @{
        'DATAVERSECONNREF_example_uniquename' = 'connectionid'
        'DATAVERSEENVVAR_example_uniquename'  = 'value'
        'DataverseServiceAccountUPN'          = $ServiceAccountUPN
    }
    if (-not [string]::IsNullOrWhiteSpace($ServiceAccountBusinessUnit)) {
        $variables['DataverseServiceAccountBusinessUnit'] = $ServiceAccountBusinessUnit
    }
    return $variables
}

function Initialize-AzDoVariableGroup {
    <#
    .SYNOPSIS
    Returns or creates a variable group and ensures locking plus optional deployment approval.
    .NOTES
    Variables seed new groups only; updates are handled separately. Only not-found
    lookup failures permit creation. Existing approval checks are not removed when
    RequireDeploymentApproval is false.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Organization,
        [Parameter(Mandatory)][string]$Project,
        [Parameter(Mandatory)][string]$GroupName,
        [Parameter(Mandatory)][hashtable]$Variables,
        [Parameter()][bool]$RequireDeploymentApproval = $true
    )

    $group = $null

    # Query the raw REST response because VSTeam's typed getter assumes user metadata is present.
    try {
        $existing = Get-AzDoVariableGroupByName -ProjectName $Project -GroupName $GroupName -ErrorAction Stop
        if ($existing) {
            Write-Host "Variable group '$GroupName' already exists (id: $($existing.id))."
            $group = $existing
        }
    }
    catch {
        if (-not (Test-SetupResourceNotFound -ErrorRecord $_)) { throw }
        Write-Verbose 'No variable group was found; continuing with creation.'
    }

    if (-not $group) {
        Write-Host "Creating variable group '$GroupName'..." -ForegroundColor Yellow

        $variablesPayload = @{}
        foreach ($k in $Variables.Keys) {
            $variablesPayload[$k] = @{ value = [string]$Variables[$k] }
        }

        $description = 'ALM4Dataverse environment variable group (created by setup-azdo.ps1)'
        $createPayload = @{
            name        = $GroupName
            description = $description
            type        = 'Vsts'
            variables   = $variablesPayload
        } | ConvertTo-Json -Depth 100

        # VSTeam's add command follows the POST with a typed GET that assumes user metadata exists.
        $created = Invoke-VSTeamRequest `
            -Method POST `
            -ProjectName $Project `
            -Area 'distributedtask' `
            -Resource 'variablegroups' `
            -Body $createPayload `
            -ContentType 'application/json' `
            -Version '5.1-preview.1' `
            -ErrorAction Stop

        if ($created -and $created.id) {
            $group = Get-AzDoVariableGroupByName -ProjectName $Project -GroupName $GroupName -ErrorAction Stop
            if (-not $group) {
                throw "Variable group '$GroupName' was created but could not be retrieved."
            }

            Write-Host "Created variable group '$GroupName' (id: $($created.id))."
        }
        else {
            throw "Azure DevOps did not return an ID when creating variable group '$GroupName'."
        }
    }

    if ($group -and $group.id) {
        Initialize-AzDoVariableGroupExclusiveLock -Organization $Organization -Project $Project -VariableGroupId $group.id -VariableGroupName $GroupName

        if ($RequireDeploymentApproval) {
            $envName = $GroupName -replace '^Environment-', ''
            $team = Initialize-AzDoDeploymentApproverTeam -ProjectName $Project -EnvironmentName $envName
            Initialize-AzDoVariableGroupApproval -Organization $Organization -Project $Project -VariableGroupId $group.id -VariableGroupName $GroupName -ApproverTeam $team

        }
    }

    return $group
}

function Update-AzDoVariableGroup {
    <#
    .SYNOPSIS
    Merges supplied string values over the existing group's values and submits an update.
    .NOTES
    Returns the pre-update group object on success, null on missing group or failure.
    Existing secret markers are retained without copying their unreadable values.
    Supplied SecretVariables are written as secrets. WhatIf skips lookup and mutation.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$ProjectName,
        [Parameter(Mandatory)][string]$GroupName,
        [Parameter(Mandatory)][hashtable]$Variables,
        [Parameter()][hashtable]$SecretVariables = @{},
        [Parameter()][AllowEmptyCollection()][string[]]$VariablesToDelete = @()
    )

    if (-not $PSCmdlet.ShouldProcess("$ProjectName/$GroupName", 'Update Azure DevOps variable group')) { return }

    try {
        $group = Get-AzDoVariableGroupByName -ProjectName $ProjectName -GroupName $GroupName -ErrorAction SilentlyContinue
        if (-not $group) {
            Write-Warning "Variable group '$GroupName' not found. Cannot update."
            return $null
        }

        $hasChanges = $false
        foreach ($variableName in $VariablesToDelete) {
            if ($null -ne (Get-AzDoVariableGroupVariable -VariableGroup $group -VariableName $variableName)) {
                $hasChanges = $true
                break
            }
        }
        if (-not $hasChanges) {
            foreach ($variableName in $Variables.Keys) {
                $existingVariable = Get-AzDoVariableGroupVariable -VariableGroup $group -VariableName ([string]$variableName)
                $existingIsSecret = [bool](Get-OptionalObjectPropertyValue -InputObject $existingVariable -PropertyName 'isSecret')
                $existingValue = Get-OptionalObjectPropertyValue -InputObject $existingVariable -PropertyName 'value'
                if (
                    $null -eq $existingVariable -or
                    $existingIsSecret -or
                    -not [string]::Equals([string]$existingValue, [string]$Variables[$variableName], [System.StringComparison]::Ordinal)
                ) {
                    $hasChanges = $true
                    break
                }
            }
        }
        if ($SecretVariables.Count -gt 0) {
            $hasChanges = $true
        }
        if (-not $hasChanges) {
            Write-Host "Variable group '$GroupName' already has the requested values; no update is needed."
            return $group
        }

        Write-Host "Updating variable group '$GroupName'..." -ForegroundColor DarkGray

        $variablesPayload = @{}

        # First, copy existing variables if the group has any
        if ($group.variables) {
            foreach ($key in $group.variables.PSObject.Properties.Name) {
                if ($VariablesToDelete -contains $key) {
                    continue
                }
                $existingVariable = $group.variables.$key
                if ([bool](Get-OptionalObjectPropertyValue -InputObject $existingVariable -PropertyName 'isSecret')) {
                    $variablesPayload[$key] = @{ value = $null; isSecret = $true }
                }
                else {
                    $variablesPayload[$key] = @{ value = $existingVariable.value }
                }
            }
        }

        # Then add/update with new variables
        foreach ($k in $Variables.Keys) {
            $variablesPayload[$k] = @{ value = [string]$Variables[$k] }
        }
        foreach ($k in $SecretVariables.Keys) {
            $variablesPayload[$k] = @{ value = [string]$SecretVariables[$k]; isSecret = $true }
        }

        $updatePayload = @{
            name        = $GroupName
            description = $group.description
            type        = 'Vsts'
            variables   = $variablesPayload
        } | ConvertTo-Json -Depth 100

        # VSTeam's update command also re-fetches and decorates the group after its PUT.
        Invoke-VSTeamRequest `
            -Method PUT `
            -ProjectName $ProjectName `
            -Area 'distributedtask' `
            -Resource 'variablegroups' `
            -Id ([string]$group.id) `
            -Body $updatePayload `
            -ContentType 'application/json' `
            -Version '5.1-preview.1' `
            -ErrorAction Stop | Out-Null

        Write-Host "Variable group '$GroupName' updated successfully."
        return $group
    }
    catch {
        Write-Warning "Failed to update variable group '$GroupName': $($_.Exception.Message)"
        return $null
    }
}

function Get-AzDoSharedRepositoryRefName {
    <#
    .SYNOPSIS
        Lists the branch and tag refs in the shared repository.
    .DESCRIPTION
        Returns an empty list for a new repository that setup has yet to seed.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$Repository,
        [Parameter(Mandatory)][string]$AccessToken
    )

    $remoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $Repository -PropertyName 'remoteUrl')
    if ([string]::IsNullOrWhiteSpace($remoteUrl)) { return @() }
    $lines = @(& git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" ls-remote --heads --tags --refs $remoteUrl 2>$null)
    if ($LASTEXITCODE -ne 0) { throw "Could not list the branches and tags in the shared repository (git exit code $LASTEXITCODE)." }
    return @($lines | ForEach-Object { ([string]$_ -split '\s+', 2)[1] } | Where-Object { $_ })
}

function Assert-AzDoSharedRepositoryTag {
    <#
    .SYNOPSIS
        Stops when the shared repository doesn't have the chosen release tag.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$RefNames,
        [Parameter(Mandatory)][string]$Ref,
        [Parameter()][string]$RepositoryName = ''
    )

    # Setup seeds an empty repository with the chosen release and its tag at Apply.
    if ($Ref -notlike 'refs/tags/*' -or $RefNames.Count -eq 0 -or $RefNames -ccontains $Ref) { return }
    $tag = $Ref -replace '^refs/tags/', ''
    throw "Shared repository '$RepositoryName' has no tag '$tag'. Update the shared repository to that release and push its tag, then run setup again. The application's version was not changed."
}

function Resolve-AzDoRecordedReleaseRef {
    <#
    .SYNOPSIS
        Returns the refs/tags/ form of a release recorded without it.
    .DESCRIPTION
        Earlier versions of setup and the CLI recorded a bare release, which Azure DevOps
        reads as a branch. The value stays unchanged if a branch with that name exists or
        the tag doesn't.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$RefNames,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Ref
    )

    $tagRef = ConvertTo-AlmSharedVersionRef -Provider azDO -Ref $Ref
    if ($tagRef -cne $Ref -and $RefNames -ccontains $tagRef -and $RefNames -cnotcontains "refs/heads/$Ref") { return $tagRef }
    return $Ref
}

function Switch-AzDoSharedRepositoryCloneToTag {
    <#
    .SYNOPSIS
        Switches the temporary shared repository clone to a newly chosen release tag.
    .DESCRIPTION
        Setup copies template files from this clone. When the user chooses another version,
        the clone must move to it, or old template files would be published with the new
        version.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ClonePath,
        [Parameter(Mandatory)][string]$TagRef
    )

    & git -C $ClonePath checkout --quiet --detach $TagRef 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not check out '$TagRef' in the shared repository clone (git exit code $LASTEXITCODE)." }
}

function Set-AzDoSharedRepositoryState {
    <#
    .SYNOPSIS
    Updates the selected shared repository and template source used by preview and apply.
    .DESCRIPTION
    Reuses the local scaffold when available; otherwise clones the selected repository
    and checks out its selected ref before reading templates. An unavailable configured
    repository also uses the upstream scaffold so setup can reach the menu and let the
    user select a replacement.     An empty newly selected repository uses the selected template
    scaffold until it is seeded; repositories created during setup default to this seed
    without asking for an update strategy. The CreatedDuringSetup marker survives
    refreshes of the same repository and is cleared when the selection changes.
    Selecting a different repository also clears pending update strategy and backup
    choices so a later Preview cannot reuse a decision made for another repository.
    Replaced temporary clones are removed after the new source is ready. Cloning and
    replacing the template source are gated by ShouldProcess.
    .PARAMETER RepositoryState
    Mutable selected repository and template-source state used by setup previews and apply.
    .PARAMETER Initialization
    Repository context returned by Initialize-AzDoProjectAndRepository.
    .PARAMETER AccessToken
    Bearer token used to authenticate shared and upstream repository clones.
    .PARAMETER UpstreamGitSource
    Git source used to seed template files when the selected repository is empty.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Captured by the nested shared-repository clone script block.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UpstreamGitSource', Justification = 'Captured by the nested upstream-template clone script block.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$RepositoryState,
        [Parameter(Mandatory)][object]$Initialization,
        [Parameter(Mandatory)][string]$AccessToken,
        [Parameter(Mandatory)][string]$UpstreamGitSource,
        [Parameter()][ValidateSet('GitHub', 'AzureDevOps')][string]$SharedSourceProvider = 'AzureDevOps',
        [Parameter()][string]$SharedSourceRepository,
        [Parameter()][string]$SharedSourceRef
    )

    $selectedSharedRepository = Get-OptionalObjectPropertyValue -InputObject $Initialization -PropertyName 'SharedRepo'
    $selectedSharedRepositoryName = [string](Get-OptionalObjectPropertyValue -InputObject $Initialization -PropertyName 'SharedRepoName')
    $selectionError = [string](Get-OptionalObjectPropertyValue -InputObject $Initialization -PropertyName 'SharedRepositorySelectionError')
    if ($selectedSharedRepository -and [string]::IsNullOrWhiteSpace($selectedSharedRepositoryName)) {
        throw 'Shared repository initialization did not return a valid repository.'
    }
    if (-not $selectedSharedRepository -and [string]::IsNullOrWhiteSpace($selectionError)) {
        throw 'Shared repository initialization did not return a valid repository.'
    }
    if (-not $selectedSharedRepository -and [string]::IsNullOrWhiteSpace($selectedSharedRepositoryName)) {
        $selectedSharedRepositoryName = [string]$RepositoryState.Name
    }
    $preparationTarget = if ([string]::IsNullOrWhiteSpace($selectedSharedRepositoryName)) {
        'upstream templates'
    }
    else {
        $selectedSharedRepositoryName
    }
    if (-not $PSCmdlet.ShouldProcess($preparationTarget, 'Prepare shared-repository template source')) {
        return $RepositoryState
    }

    $newClonePath = $null
    $newCopyRoot = [string]$RepositoryState.CopyRoot
    if ($SharedSourceProvider -eq 'GitHub') {
        if (
            $SharedSourceRepository -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' -or
            [string]::IsNullOrWhiteSpace($SharedSourceRef)
        ) {
            throw 'GitHub shared sources require a valid owner/repository and ref.'
        }

        $githubSourceUrl = "https://github.com/$SharedSourceRepository.git"
        $newClonePath = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-GitHubSharedSource-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $newClonePath -Force | Out-Null
        try {
            Invoke-WithErrorHandling -OperationName 'Cloning GitHub shared-source templates' -StatusMessage "Cloning $SharedSourceRepository at '$SharedSourceRef'..." -CaptureOutputInPanel -ScriptBlock {
                & git clone $githubSourceUrl $newClonePath
                if ($LASTEXITCODE -ne 0) {
                    throw "Git clone of GitHub shared source failed with exit code $LASTEXITCODE."
                }
                $checkoutRef = $SharedSourceRef
                if ($SharedSourceRef.StartsWith('refs/heads/', [StringComparison]::Ordinal)) {
                    $checkoutRef = "refs/remotes/origin/$($SharedSourceRef.Substring('refs/heads/'.Length))"
                }
                elseif (-not $SharedSourceRef.StartsWith('refs/', [StringComparison]::Ordinal)) {
                    $checkoutRef = "refs/remotes/origin/$SharedSourceRef"
                }

                if ($checkoutRef -cne $SharedSourceRef) {
                    # git checkout --detach does not resolve an unqualified remote branch name.
                    & git -C $newClonePath show-ref --verify --quiet $checkoutRef
                    if ($LASTEXITCODE -eq 1) {
                        $checkoutRef = $SharedSourceRef
                    }
                    elseif ($LASTEXITCODE -ne 0) {
                        throw "Could not resolve GitHub shared-source ref '$SharedSourceRef'."
                    }
                }

                & git -C $newClonePath checkout --detach $checkoutRef
                if ($LASTEXITCODE -ne 0) {
                    throw "Could not check out GitHub shared-source ref '$SharedSourceRef'."
                }
            } | Out-Null

            $newCopyRoot = Join-Path $newClonePath 'copy-to-your-repo'
            if (-not (Test-Path -LiteralPath $newCopyRoot -PathType Container)) {
                throw "GitHub shared repository '$SharedSourceRepository' does not contain a copy-to-your-repo template directory at ref '$SharedSourceRef'."
            }
        }
        catch {
            if ($newClonePath -and (Test-Path -LiteralPath $newClonePath)) {
                try {
                    Remove-Item -LiteralPath $newClonePath -Recurse -Force -ErrorAction Stop
                }
                catch {
                    Write-Verbose 'Could not remove the failed GitHub shared-source clone; continuing cleanup.'
                }
            }
            throw
        }
    }
    elseif ([bool]$RepositoryState.UsesLocalCopyRoot) {
        if (-not (Test-Path -LiteralPath $newCopyRoot -PathType Container)) {
            throw "Local shared-repository template source was not found: $newCopyRoot"
        }
    }
    elseif (-not $selectedSharedRepository) {
        $newClonePath = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-UpstreamTemplates-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $newClonePath -Force | Out-Null
        try {
            Invoke-WithErrorHandling -OperationName 'Cloning upstream templates for shared repository selection' -StatusMessage 'Cloning upstream templates because the configured shared repository is unavailable...' -CaptureOutputInPanel -ScriptBlock {
                & git clone $UpstreamGitSource $newClonePath
                if ($LASTEXITCODE -ne 0) {
                    throw "Git clone of upstream templates failed with exit code $LASTEXITCODE"
                }
            } | Out-Null

            $newCopyRoot = Join-Path $newClonePath 'copy-to-your-repo'
            if (-not (Test-Path -LiteralPath $newCopyRoot -PathType Container)) {
                throw 'Upstream repository does not contain a copy-to-your-repo template directory.'
            }
        }
        catch {
            if ($newClonePath -and (Test-Path -LiteralPath $newClonePath)) {
                try {
                    Remove-Item -LiteralPath $newClonePath -Recurse -Force -ErrorAction Stop
                }
                catch {
                    Write-Verbose 'Could not remove the failed upstream template clone; continuing cleanup.'
                }
            }
            throw
        }
    }
    else {
        $repositoryRemoteUrl = [string](Get-OptionalObjectPropertyValue -InputObject $selectedSharedRepository -PropertyName 'remoteUrl')
        if ([string]::IsNullOrWhiteSpace($repositoryRemoteUrl)) {
            throw "Could not determine remoteUrl for repository '$selectedSharedRepositoryName'."
        }

        $selectedSharedRepositoryRef = [string](Get-OptionalObjectPropertyValue -InputObject $Initialization -PropertyName 'SharedRepositoryRef')
        $repositoryCheckoutRef = ConvertTo-AzDoRepositoryCheckoutRef -Ref $selectedSharedRepositoryRef
        $newClonePath = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-SharedRepo-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $newClonePath -Force | Out-Null
        try {
            Invoke-WithErrorHandling -OperationName 'Cloning shared repository templates' -StatusMessage 'Cloning the shared repository to get template files...' -CaptureOutputInPanel -ScriptBlock {
                & git -c "http.extraheader=AUTHORIZATION: bearer $AccessToken" clone $repositoryRemoteUrl $newClonePath
                if ($LASTEXITCODE -ne 0) {
                    throw "Git clone of shared repository failed with exit code $LASTEXITCODE"
                }
            } | Out-Null

            $repositoryRefs = @(& git -C $newClonePath for-each-ref '--format=%(refname)' refs/remotes/origin refs/tags 2>$null)
            if ($LASTEXITCODE -ne 0) {
                throw "Could not list refs for shared repository '$selectedSharedRepositoryName' (git exit code $LASTEXITCODE)."
            }
            if ($repositoryRefs.Count -eq 0) {
                Remove-Item -LiteralPath $newClonePath -Recurse -Force -ErrorAction Stop
                $newClonePath = Join-Path ([System.IO.Path]::GetTempPath()) ("ALM4Dataverse-UpstreamTemplates-" + [guid]::NewGuid().ToString('n'))
                New-Item -ItemType Directory -Path $newClonePath -Force | Out-Null
                Invoke-WithErrorHandling -OperationName 'Cloning upstream templates' -StatusMessage 'Cloning upstream templates for the new shared repository...' -CaptureOutputInPanel -ScriptBlock {
                    & git clone $UpstreamGitSource $newClonePath
                    if ($LASTEXITCODE -ne 0) {
                        throw "Git clone of upstream templates failed with exit code $LASTEXITCODE"
                    }
                } | Out-Null

                $newCopyRoot = Join-Path $newClonePath 'copy-to-your-repo'
                if (-not (Test-Path -LiteralPath $newCopyRoot -PathType Container)) {
                    throw "Upstream repository does not contain a copy-to-your-repo template directory."
                }
            }
            else {
                # Earlier versions of setup wrote a release without refs/tags/. Accept it here;
                # setup corrects the recorded value afterward.
                $releaseTagRef = ConvertTo-AlmSharedVersionRef -Provider azDO -Ref $selectedSharedRepositoryRef
                if ($repositoryRefs -notcontains $repositoryCheckoutRef -and $releaseTagRef -like 'refs/tags/*' -and $repositoryRefs -contains $releaseTagRef) {
                    $repositoryCheckoutRef = $releaseTagRef
                }
                Invoke-WithErrorHandling -OperationName 'Checking out selected shared repository ref' -StatusMessage "Checking out shared repository ref '$selectedSharedRepositoryRef'..." -CaptureOutputInPanel -ScriptBlock {
                    & git -C $newClonePath checkout --detach $repositoryCheckoutRef
                    if ($LASTEXITCODE -ne 0) {
                        throw "Git checkout of shared repository ref '$selectedSharedRepositoryRef' failed with exit code $LASTEXITCODE."
                    }
                } | Out-Null

                $newCopyRoot = Join-Path $newClonePath 'copy-to-your-repo'
                if (-not (Test-Path -LiteralPath $newCopyRoot -PathType Container)) {
                    throw "Shared repository '$selectedSharedRepositoryName' does not contain a copy-to-your-repo template directory at ref '$selectedSharedRepositoryRef'."
                }
            }
        }
        catch {
            if ($newClonePath -and (Test-Path -LiteralPath $newClonePath)) {
                try {
                    Remove-Item -LiteralPath $newClonePath -Recurse -Force -ErrorAction Stop
                }
                catch {
                    Write-Verbose 'Could not remove the failed shared repository clone; continuing cleanup.'
                }
            }
            throw
        }
    }

    $previousClonePath = [string]$RepositoryState.ClonePath
    $previousRepositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'Id')
    $selectedRepositoryId = [string](Get-OptionalObjectPropertyValue -InputObject $selectedSharedRepository -PropertyName 'Id')
    $previousRepositoryName = [string](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'Name')
    $sameRepository = if (
        -not [string]::IsNullOrWhiteSpace($previousRepositoryId) -and
        -not [string]::IsNullOrWhiteSpace($selectedRepositoryId)
    ) {
        $selectedRepositoryId -eq $previousRepositoryId
    }
    else {
        $selectedSharedRepositoryName -ieq $previousRepositoryName
    }
    $selectedRepositoryProperties = if ($selectedSharedRepository) {
        @($selectedSharedRepository.PSObject.Properties.Name)
    }
    else {
        @()
    }
    $createdDuringSetup = if ($selectedRepositoryProperties -contains 'CreatedDuringSetup') {
        [bool]$selectedSharedRepository.CreatedDuringSetup
    }
    elseif (
        $selectedSharedRepository -and
        -not [string]::IsNullOrWhiteSpace($selectedRepositoryId) -and
        $selectedRepositoryId -eq $previousRepositoryId
    ) {
        [bool](Get-OptionalObjectPropertyValue -InputObject $RepositoryState -PropertyName 'CreatedDuringSetup')
    }
    else {
        $false
    }
    $RepositoryState.Repository = $selectedSharedRepository
    $RepositoryState.Name = $selectedSharedRepositoryName
    $RepositoryState.Id = $selectedRepositoryId
    $RepositoryState.CreatedDuringSetup = $createdDuringSetup
    $RepositoryState.Ref = [string]$Initialization.SharedRepositoryRef
    $RepositoryState.CopyRoot = $newCopyRoot
    $RepositoryState.ClonePath = $newClonePath
    if ($selectedSharedRepository) {
        $RepositoryState.ValidationError = ''
    }
    else {
        $RepositoryState.ValidationError = $selectionError
    }
    $seedState = Get-OptionalObjectPropertyValue -InputObject $Initialization -PropertyName 'SharedRepositorySeedState'
    if ($seedState) {
        $RepositoryState.UpdateKind = [string](Get-OptionalObjectPropertyValue -InputObject $seedState -PropertyName 'UpdateKind')
        $RepositoryState.PendingUpdate = [bool](Get-OptionalObjectPropertyValue -InputObject $seedState -PropertyName 'PendingUpdate')
        $RepositoryState.UpdateStatus = [string](Get-OptionalObjectPropertyValue -InputObject $seedState -PropertyName 'UpdateStatus')
        $RepositoryState.CanFastForward = [bool](Get-OptionalObjectPropertyValue -InputObject $seedState -PropertyName 'CanFastForward')
        $RepositoryState.IsAhead = [bool](Get-OptionalObjectPropertyValue -InputObject $seedState -PropertyName 'IsAhead')
        $RepositoryState.UpdateStrategy = 'Seed'
        $RepositoryState.VersionUpdatedDuringSetup = [bool](Get-OptionalObjectPropertyValue -InputObject $seedState -PropertyName 'Changed')
        $RepositoryState.CreateBackupBeforeUpdate = $false
        $RepositoryState.BackupChoiceConfirmed = $false
        $RepositoryState.BackupBranchCreatedDuringSetup = $false
        $RepositoryState.BackupBranchName = ''
        $RepositoryState.BackupSourceBranch = ''
    }
    elseif (-not $sameRepository) {
        $RepositoryState.UpdateKind = 'Unknown'
        $RepositoryState.PendingUpdate = $false
        $RepositoryState.UpdateStatus = ''
        $RepositoryState.CanFastForward = $false
        $RepositoryState.IsAhead = $false
        $RepositoryState.UpdateStrategy = ''
        $RepositoryState.VersionUpdatedDuringSetup = $false
        $RepositoryState.CreateBackupBeforeUpdate = $false
        $RepositoryState.BackupChoiceConfirmed = $false
        $RepositoryState.BackupBranchCreatedDuringSetup = $false
        $RepositoryState.BackupBranchName = ''
        $RepositoryState.BackupSourceBranch = ''
    }
    $script:repo = $selectedSharedRepository
    $script:sharedRepoName = $selectedSharedRepositoryName
    $script:sharedRepositoryRef = [string]$Initialization.SharedRepositoryRef
    $script:copyRoot = $newCopyRoot
    $script:sharedRepoClone = $newClonePath

    if (
        -not [string]::IsNullOrWhiteSpace($previousClonePath) -and
        $previousClonePath -ne $newClonePath -and
        (Test-Path -LiteralPath $previousClonePath)
    ) {
        try {
            Remove-Item -LiteralPath $previousClonePath -Recurse -Force -ErrorAction Stop
        }
        catch {
            Write-Verbose 'Could not remove the previous shared repository clone; continuing cleanup.'
        }
    }

    return $RepositoryState
}

function Initialize-AzDoAuthentication {
    <#
    .SYNOPSIS
        Authenticates Azure and returns the Azure DevOps access token.
    .DESCRIPTION
        Signs in with a browser when the host can open one and with a device code
        otherwise. HeadlessAccessToken skips all prompts and adapts a caller-supplied
        token to the standard result contract.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][string]$TenantId,
        [Parameter()][string]$PreferredUsername,
        [Parameter()][string]$HeadlessAccessToken
    )

    if (-not [string]::IsNullOrWhiteSpace($HeadlessAccessToken)) {
        $adoAccessToken = [pscustomobject]@{ Token = $HeadlessAccessToken }
        return [pscustomobject]@{
            AuthResult  = [pscustomobject]@{ AccessToken = $HeadlessAccessToken; TenantId = $TenantId }
            AccessToken = $adoAccessToken
            SecureToken = ConvertTo-SecureString -String $HeadlessAccessToken -AsPlainText -Force
        }
    }

    Write-Section -Message 'Authenticating'

    Write-Host "To enable automated setup setup, we need to authenticate with the necessary services." -ForegroundColor Green
    Write-Host ""
    Write-Host "When prompted, please log in with an account that has access to:" -ForegroundColor Green
    Write-Host "- Your Azure DevOps organization/project (PROJECT administrator role for existing project, ORGANISATION OWNER role if you want to create a new project)" -ForegroundColor Green
    Write-Host "- Your Dataverse DEV environment (SYSTEM ADMINISTRATOR role)" -ForegroundColor Green
    Write-Host ""

    $adoResourceUrl = '499b84ac-1321-427f-aa17-267ca6975798'
    $cachedAzureAccounts = @(Get-AuthToken -ResourceUrl $adoResourceUrl -TenantId $TenantId -ListAccountsOnly)
    $preferredAzureUsername = $null
    $forceAzureInteractive = $false

    if (-not [string]::IsNullOrWhiteSpace($PreferredUsername)) {
        $preferredAzureUsername = $cachedAzureAccounts |
            Where-Object { $_ -ieq $PreferredUsername } |
            Select-Object -First 1
        if ([string]::IsNullOrWhiteSpace($preferredAzureUsername)) {
            throw "The selected Azure account '$PreferredUsername' is no longer available. Switch accounts and try again."
        }
    }
    elseif ($cachedAzureAccounts.Count -gt 0) {
        $azureAuthMenuItems = @($cachedAzureAccounts | ForEach-Object { "Use existing Azure login: $_" })
        $azureAuthMenuItems += "Sign in with a different Azure account"

        $azureAuthChoice = Select-FromMenu `
            -Title "Azure authentication" `
            -Items $azureAuthMenuItems `
            -PromptGuidanceLines @(
                'Choose whether to reuse an existing Azure login context or authenticate with a different identity.',
                'Use an identity with permissions to administer Azure DevOps resources and Dataverse setup prerequisites.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#before-you-start' `
            -PromptGuidanceRef $ALM4DataverseRef
        if ($null -eq $azureAuthChoice) {
            throw "No Azure authentication option selected."
        }

        if ($azureAuthChoice -lt $cachedAzureAccounts.Count) {
            $preferredAzureUsername = $cachedAzureAccounts[$azureAuthChoice]
        }
        else {
            $forceAzureInteractive = $true
            Wait-ForUserAcknowledgement -Message 'Open the browser for Azure authentication when you are ready.' -ContinueLabel 'Open browser'
        }
    }
    else {
        Wait-ForUserAcknowledgement -Message 'Open the browser for Azure authentication when you are ready.' -ContinueLabel 'Open browser'
    }

    $authResult = Invoke-WithErrorHandling -OperationName "Authentication" -ScriptBlock {
        $result = Get-AuthToken -ResourceUrl $adoResourceUrl -TenantId $TenantId -PreferredUsername $preferredAzureUsername -ForceInteractive:$forceAzureInteractive

        if (-not $result -or -not $result.AccessToken) {
            throw "Failed to acquire an Azure DevOps access token."
        }

        return $result
    }

    $adoAccessToken = [pscustomobject]@{ Token = $authResult.AccessToken }
    return [pscustomobject]@{
        AuthResult = $authResult
        AccessToken = $adoAccessToken
        SecureToken = ConvertTo-SecureString -String $adoAccessToken.Token -AsPlainText -Force
    }
}
