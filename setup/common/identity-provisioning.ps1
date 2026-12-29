function Get-SetupFederatedCredentialSetupWarning {
    <#
    .SYNOPSIS
        Returns shared warning text for an Entra federated credential setup problem.
    .DESCRIPTION
        Delegates the live-only federated credential provisioning advisories to the
        shared diagnostics catalogue so setup displays the same warning identity and
        documentation link that later setup and BUILD reporting use.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Message,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    if ([string]::IsNullOrWhiteSpace($Message)) { return @() }
    $configuration = [ordered]@{ warningSuppressions = @($Suppressions) }
    $facts = @{ FederatedCredentialSetupIssues = @($Message) }
    return @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot '.' -Facts $facts |
            Where-Object { $_.Code -eq 'ALM-038' } |
            ForEach-Object { "[$($_.Code)] $([string]$_.Message)" })
}

function Initialize-EntraIdServicePrincipal {
    <#
    .SYNOPSIS
        Returns the tenant's first service principal for ApplicationId, creating it if absent.
    .DESCRIPTION
        Acquires a Graph token for TenantId and queries by the application's client ID,
        not its application-object ID. When CreateIfMissing is false and the enterprise
        application is absent, throws with remediation guidance instead of attempting a
        write the account is known not to be allowed to make. Provider controls the
        documented provider differences: GitHub propagates lookup and creation failures
        with its setup-github wording, while Azure DevOps warns when the lookup fails,
        retries creation, waits for the new enterprise application to become available
        and reports creation through Write-Error before rethrowing. This remote mutation
        has no ShouldProcess guard.
    .PARAMETER CreateIfMissing
        Creates the service principal when it is absent. False is used after setup
        detects that the signed-in user cannot create applications or service
        principals.
    .PARAMETER SkipConfirmation
        Skips the interactive confirmation when the caller already confirmed a related
        write, such as application or secret creation.
    .PARAMETER Provider
        GitHub (the default) or Azure DevOps. Selects the provider's existing lookup
        failure, availability wait and error-reporting behavior.
    .OUTPUTS
        The existing or newly created service principal, with CreatedDuringSetup set on
        a service principal created by this call.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ApplicationId,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter()][bool]$CreateIfMissing = $true,
        [Parameter()][bool]$SkipConfirmation = $false,
        [Parameter()][ValidateSet('GitHub', 'AzureDevOps', 'GitLab')][string]$Provider = 'GitHub'
    )

    $graphToken = Get-AuthToken -ResourceUrl (Get-SetupGraphApiUrl) -TenantId $TenantId
    $headers = @{
        Authorization  = "Bearer $($graphToken.AccessToken)"
        "Content-Type" = "application/json"
    }

    $uri = "$(Get-SetupGraphApiBaseUrl)/servicePrincipals?`$filter=appId eq '$ApplicationId'"
    if ($Provider -eq 'AzureDevOps') {
        # Azure DevOps historically warned on lookup failure and still attempted creation.
        try {
            $existing = Invoke-RestMethod -Uri $uri -Headers $headers -Method Get
            if ($existing.value.Count -gt 0) {
                Write-Host "Service Principal for App '$ApplicationId' already exists."
                return $existing.value[0]
            }
        }
        catch {
            Write-Warning "Failed to check for existing Service Principal: $($_.Exception.Message)"
        }
    }
    else {
        $existing = Invoke-RestMethod -Uri $uri -Headers $headers -Method Get
        if ($existing.value.Count -gt 0) {
            Write-Host "Service Principal for App '$ApplicationId' already exists."
            return $existing.value[0]
        }
    }

    if (-not $CreateIfMissing) {
        throw "Service Principal for App '$ApplicationId' does not exist and the signed-in account cannot create one. Ask an Entra administrator to create the enterprise application, then run setup again."
    }

    if (-not $SkipConfirmation -and -not (Read-YesNo `
                -Prompt "Create Entra service principal for application '$ApplicationId' in tenant '$TenantId' now?" `
                -PromptGuidanceLines @(
                    'This creates an enterprise application (service principal) immediately, before preview.',
                    'The service principal remains if setup is later stopped.'
                ) `
                -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                -PromptGuidanceRef $ALM4DataverseRef `
                -DefaultNo)) {
        throw "Creation of the Entra service principal for '$ApplicationId' was not confirmed."
    }

    Write-Host "Creating Service Principal for App '$ApplicationId'..." -ForegroundColor Yellow
    $body = @{ appId = $ApplicationId }
    if ($Provider -eq 'AzureDevOps') {
        try {
            $sp = Invoke-RestMethod -Uri "$(Get-SetupGraphApiBaseUrl)/servicePrincipals" -Headers $headers -Method Post -Body ($body | ConvertTo-Json)
            Write-Host "Created Service Principal ($($sp.id))."
            $sp | Add-Member -NotePropertyName CreatedDuringSetup -NotePropertyValue $true -Force
            # Azure DevOps service connections can query the new enterprise application
            # immediately after creation, so keep the provider's original availability wait.
            Start-Sleep -Seconds 10
            return $sp
        }
        catch {
            Write-Error "Failed to create Service Principal: $($_.Exception.Message) Ensure the signed-in account is allowed to create applications and service principals."
            throw
        }
    }

    try {
        $sp = Invoke-RestMethod -Uri "$(Get-SetupGraphApiBaseUrl)/servicePrincipals" -Headers $headers -Method Post -Body ($body | ConvertTo-Json)
    }
    catch {
        throw "Failed to create the service principal for App '$ApplicationId'. The signed-in account must be allowed to create applications and service principals. $($_.Exception.Message)"
    }
    $sp | Add-Member -NotePropertyName CreatedDuringSetup -NotePropertyValue $true -Force
    Write-Host "Created Service Principal."
    return $sp
}

function Get-AlmGitLabFederatedSubject {
    <#
    .SYNOPSIS
        Builds the branch-scoped GitLab OIDC subject claim for a project branch.
    .DESCRIPTION
        GitLab ID tokens always use project_path:<group/project>:ref_type:branch:ref:<branch>
        as the default sub claim, even when the job specifies an environment. The
        environment is a separate token claim, so federated credentials must match the
        branch subject while environment-scoped project variables select the identity.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$ProjectPath,
        [Parameter(Mandatory)][AllowEmptyString()][string]$BranchName
    )

    $project = $ProjectPath.Trim().Trim('/')
    if ([string]::IsNullOrWhiteSpace($project)) {
        throw 'A GitLab project path is required to build a federated identity subject.'
    }
    if ([string]::IsNullOrWhiteSpace($BranchName)) {
        throw 'A GitLab branch name is required to build a federated identity subject.'
    }
    return "project_path:${project}:ref_type:branch:ref:$($BranchName.Trim())"
}

function Get-AlmGitLabFederatedCredentialName {
    <#
    .SYNOPSIS
        Names the Entra ID federated credential for one GitLab project, environment and branch.
    .DESCRIPTION
        Guided setup and the alm4d CLI share this name so either can recognize a credential
        the other created. It includes the project because projects can share an application.
        Entra ID allows 120 characters; longer names are shortened with a hash.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ProjectPath,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$BranchName
    )

    $source = "gitlab-$($ProjectPath.Trim().Trim('/'))-$EnvironmentName-$BranchName"
    return Get-BoundedSetupIdentifier -Value ($source.Replace('/', '__') -replace '[^A-Za-z0-9_-]', '-') -HashSource $source -MaxLength 120 -Separator '-'
}

function Add-EntraIdFederatedCredential {
    <#
    .SYNOPSIS
        Adds or reuses a federated identity credential on an Entra ID application.
    .DESCRIPTION
        Reconciles a federated identity credential through Graph beta using the
        AzureADTokenExchange audience. GitHub (the default) and GitLab reconcile a named
        credential: a same-name record is returned if current or patched if issuer,
        subject or audience differ, and an empty PATCH response is re-read. Azure DevOps
        uses the supplied Issuer and reuses the first issuer/subject match regardless of
        credential name. All providers reuse an existing issuer/subject match when no
        named record is matched, warn when listing fails but still permit creation, and
        propagate write failures after Write-Error. No ShouldProcess guard is provided.
    .PARAMETER ApplicationObjectId
        App registration object ID, not the client ID or enterprise application ID.
    .PARAMETER Subject
        Exact subject constructed for the repository or service connection.
    .PARAMETER CredentialName
        Federated identity credential display name.
    .PARAMETER Issuer
        Token issuer. Defaults to GitHub's issuer; Azure DevOps callers pass their
        service connection issuer.
    .PARAMETER Description
        Credential description. Defaults to the provider's historical description.
    .PARAMETER Provider
        GitHub (the default) or Azure DevOps. Selects the historical reconciliation and
        default description behavior.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ApplicationObjectId,
        [Parameter()][string]$TenantId,
        [Parameter(Mandatory)][string]$Subject,
        [Parameter(Mandatory)][string]$CredentialName,
        [Parameter()][string]$Issuer,
        [Parameter()][string]$Description,
        [Parameter()][ValidateSet('GitHub', 'AzureDevOps', 'GitLab')][string]$Provider = 'GitHub',
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    if ([string]::IsNullOrWhiteSpace($Issuer)) {
        if ($Provider -eq 'AzureDevOps') {
            throw "An issuer is required to add an Azure DevOps federated identity credential."
        }
        if ($Provider -eq 'GitLab') {
            throw "An issuer is required to add a GitLab federated identity credential. Use the GitLab instance URL, for example https://gitlab.com."
        }
        $Issuer = 'https://token.actions.githubusercontent.com'
    }
    if ([string]::IsNullOrWhiteSpace($Description)) {
        $Description = if ($Provider -eq 'AzureDevOps') {
            'Workload Identity Federation for Azure DevOps service connection'
        }
        elseif ($Provider -eq 'GitLab') {
            'GitLab CI WIF credential (created by setup-gitlab.ps1)'
        }
        else {
            'GitHub Actions WIF credential (created by setup-github.ps1)'
        }
    }

    $graphToken = Get-AuthToken -ResourceUrl (Get-SetupGraphApiUrl) -TenantId $TenantId
    $headers = @{
        Authorization  = "Bearer $($graphToken.AccessToken)"
        "Content-Type" = "application/json"
    }

    Write-Host "Adding federated identity credential '$CredentialName'..." -ForegroundColor Yellow

    $listUri = "$(Get-SetupGraphApiUrl)/beta/applications/$ApplicationObjectId/federatedIdentityCredentials"
    $issuer = $Issuer
    $audience = 'api://AzureADTokenExchange'
    $body = @{
        name        = $CredentialName
        issuer      = $issuer
        subject     = $Subject
        audiences   = @($audience)
        description = $Description
    }

    $existing = $null
    try {
        $existing = Invoke-RestMethod -Uri $listUri -Headers $headers -Method Get
    }
    catch {
        foreach ($warning in @(Get-SetupFederatedCredentialSetupWarning -Message "Failed to check for existing federated credentials: $($_.Exception.Message)" -Suppressions $Suppressions)) { Write-Warning $warning }
    }

    $existingCredentials = if ($existing -and $existing.PSObject.Properties.Name -contains 'value') {
        @($existing.value)
    }
    else {
        @()
    }

    if ($Provider -in @('GitHub', 'GitLab')) {
        $match = @($existingCredentials | Where-Object { $_.name -eq $CredentialName }) | Select-Object -First 1
        if ($match) {
            $existingAudiences = @($match.audiences | ForEach-Object { [string]$_ })
            $isCurrent = (
                [string]$match.issuer -eq $issuer -and
                [string]$match.subject -eq $Subject -and
                $existingAudiences.Count -eq 1 -and
                $existingAudiences[0] -eq $audience
            )

            if ($isCurrent) {
                Write-Host "Federated credential '$CredentialName' already exists."
                return $match
            }

            if ([string]::IsNullOrWhiteSpace([string]$match.id)) {
                throw "Federated credential '$CredentialName' exists but its ID could not be determined for update."
            }

            Write-Host "Federated credential '$CredentialName' exists with outdated WIF settings; updating it..." -ForegroundColor Yellow
            $credentialUri = "$listUri/$([Uri]::EscapeDataString([string]$match.id))"
            $updateBody = @{
                issuer      = $issuer
                subject     = $Subject
                audiences   = @($audience)
                description = $Description
            }
            try {
                $updated = Invoke-RestMethod `
                    -Uri $credentialUri `
                    -Headers $headers `
                    -Method Patch `
                    -Body ($updateBody | ConvertTo-Json -Depth 10)

                Write-Host "Updated federated identity credential successfully."
                if ($updated) {
                    return $updated
                }

                return Invoke-RestMethod -Uri $credentialUri -Headers $headers -Method Get
            }
            catch {
                Write-Error "Failed to update federated identity credential: $($_.Exception.Message) Ensure the signed-in account owns the App Registration or has an Entra application administrator role."
                throw
            }
        }
    }

    $subjectMatch = @($existingCredentials | Where-Object {
        [string]$_.issuer -eq $issuer -and [string]$_.subject -eq $Subject
    }) | Select-Object -First 1
    if ($subjectMatch) {
        if ($Provider -eq 'AzureDevOps') {
            Write-Host "Federated identity credential already exists for this issuer and subject."
        }
        else {
            Write-Host "Federated credential for this issuer and subject already exists as '$($subjectMatch.name)'."
        }
        return $subjectMatch
    }

    try {
        $result = Invoke-RestMethod -Uri $listUri -Headers $headers -Method Post -Body ($body | ConvertTo-Json)
        Write-Host "Created federated identity credential successfully."
        return $result
    }
    catch {
        Write-Error "Failed to create federated identity credential: $($_.Exception.Message) Ensure the signed-in account owns the App Registration or has an Entra application administrator role."
        throw
    }
}

function New-EntraIdApplication {
    <#
    .SYNOPSIS
        Reuses or creates a tenant app registration and ensures its service principal.
    .DESCRIPTION
        Reuses the first exact display-name query result unless CreateNew is specified.
        Returns Name, ApplicationId, ApplicationObjectId, TenantId, AuthType, ClientSecret,
        CreatedDuringSetup, ServicePrincipalCreatedDuringSetup and SecretCreatedDuringSetup.
        The Azure DevOps provider also sets IsExistingServiceConnection to false for its
        service-connection flow. AuthType Secret creates a fresh secret even for a reused
        application; other values leave ClientSecret null. CreatedDuringSetup is true only
        when this call created the application. When AuthType is omitted, GitHub
        defaults to WIF and Azure DevOps defaults to Secret. ShouldProcess guards the
        entire operation.
    .PARAMETER AuthType
        Workload identity federation (WIF) or client-secret (Secret) authentication.
        Omitted values use the provider-specific default.
    .PARAMETER Provider
        GitHub (the default) or Azure DevOps. Selects the historical output shape,
        default AuthType and service-principal handling. Callers that require Azure
        DevOps behavior pass AzureDevOps explicitly.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$DisplayName,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter()][string]$AuthType,
        [Parameter()][switch]$CreateNew,
        [Parameter()][ValidateSet('GitHub', 'AzureDevOps', 'GitLab')][string]$Provider = 'GitHub'
    )

    if (-not $PSBoundParameters.ContainsKey('AuthType')) {
        $AuthType = if ($Provider -eq 'AzureDevOps') { 'Secret' } else { 'WIF' }
    }

    if (-not $PSCmdlet.ShouldProcess($DisplayName, 'Create or configure Entra application')) { return }

    $graphToken = Get-AuthToken -ResourceUrl (Get-SetupGraphApiUrl) -TenantId $TenantId
    $headers = @{
        Authorization  = "Bearer $($graphToken.AccessToken)"
        "Content-Type" = "application/json"
    }

    $escapedDisplayName = $DisplayName.Replace("'", "''")
    $filter = [Uri]::EscapeDataString("displayName eq '$escapedDisplayName'")
    $uri = "$(Get-SetupGraphApiBaseUrl)/applications?`$filter=$filter"

    $existing = Invoke-RestMethod -Uri $uri -Headers $headers -Method Get

    if ($CreateNew -and $existing.value.Count -gt 0) {
        $originalDisplayName = $DisplayName
        $DisplayName = Get-UniqueEntraIdApplicationDisplayName -DisplayName $DisplayName -Headers $headers
        Write-Host "An App Registration named '$originalDisplayName' already exists. Creating a new one as '$DisplayName'." -ForegroundColor Yellow
        $existing = [pscustomobject]@{ value = @() }
    }

    $app = $null
    $createdApplication = $false
    $applicationWriteConfirmed = $false
    if ($existing.value.Count -gt 0) {
        $app = $existing.value[0]
        Write-Host "Found existing App Registration '$DisplayName' ($($app.appId))."
    }
    else {
        $secretWillBeCreated = $AuthType -ne 'WIF'
        $operationDescription = if ($secretWillBeCreated) {
            "Create Entra app registration '$DisplayName', its service principal, and a client secret"
        }
        else {
            "Create Entra app registration '$DisplayName' and its service principal"
        }
        $guidance = @(
            "Tenant: $TenantId.",
            'These Entra resources are created immediately, before preview, and remain if setup is later stopped.'
        )
        if ($secretWillBeCreated) {
            $guidance += 'A client secret will be generated; its value cannot be read back or backed up.'
        }
        if (-not (Read-YesNo `
                    -Prompt "$operationDescription now?" `
                    -PromptGuidanceLines $guidance `
                    -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                    -PromptGuidanceRef $ALM4DataverseRef `
                    -DefaultNo)) {
            throw "Creation of Entra application '$DisplayName' was not confirmed."
        }
        $applicationWriteConfirmed = $true

        Write-Host "Creating App Registration '$DisplayName'..." -ForegroundColor Yellow
        # Request the Dataverse delegated scope used by the deployment token; an Entra
        # administrator must still grant consent for the tenant.
        $body = @{
            displayName    = $DisplayName
            signInAudience = "AzureADMyOrg"
            requiredResourceAccess = @(
                @{
                    resourceAppId = '00000007-0000-0000-c000-000000000000'
                    resourceAccess = @(
                        @{
                            id = '78ce3f0f-a1ce-49c2-8cde-64b5c0896db4'
                            type = 'Scope'
                        }
                    )
                }
            )
        }
        $app = Invoke-RestMethod -Uri "$(Get-SetupGraphApiBaseUrl)/applications" -Headers $headers -Method Post -Body ($body | ConvertTo-Json -Depth 5)
        $createdApplication = $true
        Write-Host "Created App Registration '$DisplayName' ($($app.appId))."
    }

    $secretWillBeCreated = $AuthType -ne 'WIF'
    if (-not $createdApplication -and $secretWillBeCreated) {
        if (-not (Read-YesNo `
                    -Prompt "Create a new client secret for Entra application '$DisplayName' ($($app.appId)) in tenant '$TenantId' now?" `
                    -PromptGuidanceLines @(
                        'If absent, the enterprise application (service principal) is also created. The new secret is generated immediately, before preview; the previous secret is not removed.',
                        'Its value cannot be read back or backed up, and the secret remains if setup is later stopped.'
                    ) `
                    -PromptGuidanceDocRelativePath 'docs/setup/authentication-options.md#application-identity' `
                    -PromptGuidanceRef $ALM4DataverseRef `
                    -DefaultNo)) {
            throw "Client-secret creation for Entra application '$DisplayName' was not confirmed."
        }
        $applicationWriteConfirmed = $true
    }

    $servicePrincipal = Initialize-EntraIdServicePrincipal `
        -ApplicationId $app.appId `
        -TenantId $TenantId `
        -SkipConfirmation:$applicationWriteConfirmed `
        -Provider $Provider

    $result = [pscustomobject]@{
        Name                = $DisplayName
        ApplicationId       = $app.appId
        ApplicationObjectId = $app.id
        ClientSecret        = $null
        TenantId            = $TenantId
        AuthType            = $AuthType
        CreatedDuringSetup  = $createdApplication
        ServicePrincipalCreatedDuringSetup = [bool](Get-OptionalObjectPropertyValue -InputObject $servicePrincipal -PropertyName 'CreatedDuringSetup')
        SecretCreatedDuringSetup = $false
    }
    if ($Provider -eq 'AzureDevOps') {
        $result | Add-Member -NotePropertyName IsExistingServiceConnection -NotePropertyValue $false -Force
    }

    if ($secretWillBeCreated) {
        # Create secret for traditional authentication
        Write-Host "Creating client secret..." -ForegroundColor Yellow
        $result.ClientSecret = New-EntraIdApplicationSecret -ApplicationObjectId $app.id -TenantId $TenantId
        $result.SecretCreatedDuringSetup = $true
    }

    return $result
}
