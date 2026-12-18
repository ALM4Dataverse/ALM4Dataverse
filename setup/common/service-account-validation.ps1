function Invoke-ServiceAccountGraphGet {
    # Thin GET wrapper (Graph or BAP) so the validation below can be tested without a network.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$AccessToken
    )

    return Invoke-RestMethod -Uri $Uri -Headers @{ Authorization = "Bearer $AccessToken" } -Method Get
}

function Get-ServiceAccountAccessToken {
    # Returns the access token string for a resource, or throws when none is available.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$ResourceUrl,
        [Parameter()][string]$TenantId
    )

    $authResult = Get-AuthToken -ResourceUrl $ResourceUrl -TenantId $TenantId
    if (-not $authResult -or [string]::IsNullOrWhiteSpace([string]$authResult.AccessToken)) {
        throw "No access token was returned for $ResourceUrl."
    }

    return [string]$authResult.AccessToken
}

function Get-ServiceAccountValidationIssue {
    <#
    .SYNOPSIS
        Lists reasons a UPN may not work as the Dataverse service account.
    .DESCRIPTION
        Applies the Microsoft Learn criteria for enabling a user in a Dataverse
        environment (https://learn.microsoft.com/power-platform/admin/create-users):
        the account must exist as an enabled Entra ID user, hold an eligible Dynamics
        365 / Power Platform licence, and, when the environment has a security group,
        be a direct member of it (nested groups are ignored by Dataverse). Global and
        Power Platform administrators are exempt from the licence and group rules.

        Findings are advisory. Anything that cannot be determined (no Graph access,
        no matching environment) is reported as "Could not verify" rather than as a
        failure, because the caller lets the user continue regardless. The licence
        check matches service plan names heuristically and cannot see per-app plan
        allocations on an environment, so a licence finding is a warning only.
        Returns an empty array when nothing is wrong.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$UserPrincipalName,
        [Parameter()][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId
    )

    $issues = [System.Collections.Generic.List[string]]::new()
    $upn = $UserPrincipalName.Trim()

    if (-not (Test-IsValidUserPrincipalName -UserPrincipalName $upn)) {
        return @("'$upn' does not look like a valid UPN (expected user@domain.tld).")
    }

    $cloud = Get-SetupCloudConfiguration
    try {
        $graphToken = Get-ServiceAccountAccessToken -ResourceUrl $cloud.GraphApiUrl -TenantId $TenantId
    }
    catch {
        return @("Could not verify the account against Microsoft Entra ID: $($_.Exception.Message)")
    }

    $graph = $cloud.GraphApiBaseUrl
    $escapedUpn = $upn.Replace("'", "''")
    $user = $null
    try {
        $userResponse = Invoke-ServiceAccountGraphGet -AccessToken $graphToken `
            -Uri ("$graph/users?`$filter=" + [Uri]::EscapeDataString("userPrincipalName eq '$escapedUpn'") + '&$select=id,userPrincipalName,accountEnabled,userType')
        $user = @($userResponse.value) | Select-Object -First 1
    }
    catch {
        return @("Could not verify the account against Microsoft Entra ID: $($_.Exception.Message)")
    }

    if (-not $user) {
        return @("No user with UPN '$upn' was found in the tenant. A service account must be a user account, not an application or group.")
    }

    if ((Get-OptionalObjectPropertyValue -InputObject $user -PropertyName 'accountEnabled') -eq $false) {
        $issues.Add("The account '$upn' is disabled (sign-in is blocked), so it cannot be enabled in the environment.")
    }

    # Global and Power Platform administrators need neither a licence nor group membership.
    $exemptRoleTemplateIds = @(
        '62e90394-69f5-4237-9190-012177145e10' # Global Administrator
        '11648597-926c-4cf3-9c36-bcebb0ba8dcc' # Power Platform Administrator
    )
    $isExempt = $false
    try {
        $rolesResponse = Invoke-ServiceAccountGraphGet -AccessToken $graphToken `
            -Uri "$graph/users/$($user.id)/transitiveMemberOf/microsoft.graph.directoryRole?`$select=roleTemplateId"
        $isExempt = [bool](@($rolesResponse.value) | Where-Object { (Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'roleTemplateId') -in $exemptRoleTemplateIds })
    }
    catch {
        Write-Verbose "Could not read directory roles for '$upn': $($_.Exception.Message)"
    }

    if (-not $isExempt) {
        try {
            $licenseResponse = Invoke-ServiceAccountGraphGet -AccessToken $graphToken `
                -Uri "$graph/users/$($user.id)/licenseDetails?`$select=skuPartNumber,servicePlans"
            $planNames = @(
                @($licenseResponse.value) |
                    ForEach-Object { @(Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'servicePlans') } |
                    Where-Object { $_ -and (Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'provisioningStatus') -eq 'Success' } |
                    ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'servicePlanName') }
            )
            # Seeded Microsoft 365 / Dataverse for Teams plans do not make a user eligible for a standard environment.
            $eligiblePlans = @($planNames | Where-Object {
                $_ -match '^(DYN365_(?!CDS_)|D365_|POWERAPPS_PER_USER|POWERAPPS_PER_APP|FLOW_PER_USER|FLOW_PER_APP|CDS_PER_APP|CDS_PER_USER|DATAVERSE_)' -and
                $_ -notmatch '_O365_|_VIRAL'
            })
            if ($eligiblePlans.Count -eq 0) {
                $issues.Add("No eligible Dynamics 365 or Power Platform licence was found on '$upn'. Without one the user cannot be enabled in the environment, unless a Power Apps per-app plan is allocated to it.")
            }
        }
        catch {
            $issues.Add("Could not verify the licences assigned to '$upn': $($_.Exception.Message)")
        }

        if (-not [string]::IsNullOrWhiteSpace($EnvironmentUrl)) {
            $securityGroupId = $null
            try {
                $cloud = Get-SetupCloudConfiguration
                $bapToken = Get-ServiceAccountAccessToken -ResourceUrl $cloud.BapApiUrl -TenantId $TenantId
                $environments = Invoke-ServiceAccountGraphGet -AccessToken $bapToken `
                    -Uri "$($cloud.BapApiUrl)/providers/Microsoft.BusinessAppPlatform/environments?api-version=2021-04-01&`$expand=properties.linkedEnvironmentMetadata"
                $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl
                $environment = @($environments.value) | Where-Object {
                    $metadata = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'properties') -PropertyName 'linkedEnvironmentMetadata'
                    $instanceUrl = [string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'instanceUrl')
                    $instanceUrl -and (ConvertTo-NormalizedEnvironmentUrl -Url $instanceUrl) -eq $normalizedUrl
                } | Select-Object -First 1
                if ($environment) {
                    $metadata = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'properties') -PropertyName 'linkedEnvironmentMetadata'
                    $securityGroupId = [string](Get-OptionalObjectPropertyValue -InputObject $metadata -PropertyName 'securityGroupId')
                }
                else {
                    $issues.Add("Could not verify the environment security group: environment '$EnvironmentUrl' was not found for the signed-in account.")
                }
            }
            catch {
                $issues.Add("Could not verify the environment security group: $($_.Exception.Message)")
            }

            if (-not [string]::IsNullOrWhiteSpace($securityGroupId)) {
                try {
                    $groupIds = [System.Collections.Generic.List[string]]::new()
                    $membershipUri = "$graph/users/$($user.id)/memberOf?`$select=id&`$top=999"
                    while ($membershipUri) {
                        $page = Invoke-ServiceAccountGraphGet -AccessToken $graphToken -Uri $membershipUri
                        foreach ($group in @($page.value)) { $groupIds.Add([string](Get-OptionalObjectPropertyValue -InputObject $group -PropertyName 'id')) }
                        $membershipUri = [string](Get-OptionalObjectPropertyValue -InputObject $page -PropertyName '@odata.nextLink')
                    }
                    if ($groupIds -notcontains $securityGroupId) {
                        $issues.Add("'$upn' is not a direct member of the environment's security group ($securityGroupId), so it will be disabled in the environment. Nested group membership is ignored by Dataverse.")
                    }
                }
                catch {
                    $issues.Add("Could not verify membership of the environment security group: $($_.Exception.Message)")
                }
            }
        }
    }

    return $issues.ToArray()
}

function Confirm-ServiceAccountUPN {
    <#
    .SYNOPSIS
        Validates a service account UPN and lets the user edit or continue on findings.
    .DESCRIPTION
        Returns $true to accept the UPN (valid, or the user chose to continue) and
        $false when the user chose to edit it, so the caller should ask again.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$UserPrincipalName,
        [Parameter()][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId
    )

    Write-Host "Checking service account '$UserPrincipalName'..." -ForegroundColor DarkGray
    $issues = @(Get-ServiceAccountValidationIssue -UserPrincipalName $UserPrincipalName -EnvironmentUrl $EnvironmentUrl -TenantId $TenantId)
    if ($issues.Count -eq 0) {
        return $true
    }

    foreach ($issue in $issues) {
        Write-Warning $issue
    }

    $choice = Select-FromMenu `
        -Title "Service account '$UserPrincipalName' may not work" `
        -Items @('Edit the service account', 'Continue with this service account anyway') `
        -PromptGuidanceLines @(
            'Setup could not confirm that this account can be enabled in the environment.',
            'Continuing is safe if the findings do not apply, for example a per-app plan is allocated to the environment.'
        )

    return ($choice -eq 1)
}

function Get-EnvironmentIdentityReuseWarning {
    <#
    .SYNOPSIS
        Finds deployment identity practices that go against best practice.
    .DESCRIPTION
        Best practice is a separate deployment service principal and a separate service
        account for every environment, so a compromise or licence change in one cannot
        affect another, and workload identity federation (WIF) rather than a client secret.
        Environments are distinct by normalised URL (short name when no
        URL is set yet). Service principals match on application ID plus tenant ID and
        service accounts match on UPN, case-insensitively. Returns one advisory string
        per shared identity and per client-secret service principal; setup never blocks
        on these.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object[]]$EnvironmentConfigurations
    )

    $identities = @{}
    $secretPrincipals = @{}
    foreach ($environment in @($EnvironmentConfigurations)) {
        if ($null -eq $environment) { continue }
        $url = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Url')
        $environmentId = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PowerPlatformEnvironmentId')
        $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
        $key = if (-not [string]::IsNullOrWhiteSpace($url)) { $url.Trim().TrimEnd('/').ToLowerInvariant() } elseif (-not [string]::IsNullOrWhiteSpace($environmentId)) { $environmentId.Trim().ToLowerInvariant() } else { $shortName.ToLowerInvariant() }
        if ([string]::IsNullOrWhiteSpace($key)) { continue }
        $label = if (-not [string]::IsNullOrWhiteSpace($shortName)) { $shortName } else { $url }

        $credentials = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Credentials'
        $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'ApplicationId')
        $tenantId = [string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'TenantId')
        $upn = ([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountUPN')).Trim()

        $candidates = @()
        if (-not [string]::IsNullOrWhiteSpace($applicationId)) {
            $candidates += [pscustomobject]@{ Id = "sp|$($applicationId.ToLowerInvariant())|$($tenantId.ToLowerInvariant())"; Text = "deployment service principal $applicationId" }
            if ([string](Get-OptionalObjectPropertyValue -InputObject $credentials -PropertyName 'AuthType') -eq 'Secret') {
                $secretKey = "$($applicationId.ToLowerInvariant())|$($tenantId.ToLowerInvariant())"
                if (-not $secretPrincipals.ContainsKey($secretKey)) {
                    $secretPrincipals[$secretKey] = [pscustomobject]@{ ApplicationId = $applicationId; Environments = [ordered]@{} }
                }
                $secretPrincipals[$secretKey].Environments[$key] = $label
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($upn)) {
            $candidates += [pscustomobject]@{ Id = "sa|$($upn.ToLowerInvariant())"; Text = "service account $upn" }
        }
        foreach ($candidate in $candidates) {
            if (-not $identities.ContainsKey($candidate.Id)) {
                $identities[$candidate.Id] = [pscustomobject]@{ Text = $candidate.Text; Environments = [ordered]@{} }
            }
            $identities[$candidate.Id].Environments[$key] = $label
        }
    }

    $warnings = @(foreach ($identity in ($identities.Values | Sort-Object Text)) {
            if ($identity.Environments.Count -gt 1) {
                "The $($identity.Text) is shared by environments $(@($identity.Environments.Values) -join ', '). Best practice is a different deployment service principal and a different service account for each environment."
            }
        })
    $warnings += foreach ($principal in ($secretPrincipals.Values | Sort-Object ApplicationId)) {
        "The deployment service principal $($principal.ApplicationId) authenticates with a client secret for environments $(@($principal.Environments.Values) -join ', '). Workload identity federation (WIF) is strongly recommended because it avoids storing a secret that can leak or expire."
    }
    return @($warnings)
}

function Get-SetupBranchStateEnvironmentConfiguration {
    # Flattens DEV, BUILD validation and deployment environments of every branch state.
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object[]]$BranchStates
    )

    $environments = @()
    foreach ($branchState in @($BranchStates)) {
        if ($null -eq $branchState) { continue }
        $environments += Get-BranchSetupDevEnvironment -BranchState $branchState
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnabled')) {
            $environments += Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentConfiguration'
        }
        $deployment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments'
        if ($null -eq $deployment) {
            $deployment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'Environments'
        }
        $environments += @($deployment)
    }
    return @($environments | Where-Object { $null -ne $_ })
}

function Set-SetupEnvironmentPeerProvider {
    # Registers a scriptblock returning every environment configured so far, so the
    # per-environment wizard can warn immediately about identities shared with others.
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter()][AllowNull()][scriptblock]$Provider)

    if ($PSCmdlet.ShouldProcess('setup', 'Set environment peer provider')) {
        $script:SetupEnvironmentPeerProvider = $Provider
    }
}

function Confirm-EnvironmentIdentityReuse {
    <#
    .SYNOPSIS
        Warns when an environment's identities are shared with other environments.
    .DESCRIPTION
        Compares EnvironmentState with the registered peers, ignoring peers with the same
        URL (the environment's own saved copy). Returns $true to keep the selection (no
        sharing, or the user chose to continue) and $false when the user chose to pick
        again.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][object]$EnvironmentState
    )

    $provider = Get-Variable -Name SetupEnvironmentPeerProvider -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -eq $provider) { return $true }

    $ownUrl = ([string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentState -PropertyName 'Url')).Trim().TrimEnd('/')
    $ownEnvironmentId = ([string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentState -PropertyName 'PowerPlatformEnvironmentId')).Trim()
    $peers = @(& $provider | Where-Object {
            $peerUrl = ([string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'Url')).Trim().TrimEnd('/')
            $peerEnvironmentId = ([string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'PowerPlatformEnvironmentId')).Trim()
            if (-not [string]::IsNullOrWhiteSpace($ownUrl)) {
                $peerUrl -ine $ownUrl
            }
            elseif (-not [string]::IsNullOrWhiteSpace($ownEnvironmentId)) {
                $peerEnvironmentId -ine $ownEnvironmentId
            }
            else {
                $true
            }
        })

    # Only findings that involve this environment are relevant here.
    $warnings = @(Get-EnvironmentIdentityReuseWarning -EnvironmentConfigurations (@($EnvironmentState) + $peers) |
            Where-Object { $_ -match [regex]::Escape([string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentState -PropertyName 'ShortName')) })
    if ($warnings.Count -eq 0) { return $true }

    foreach ($warning in $warnings) { Write-Warning $warning }
    $choice = Select-FromMenu `
        -Title 'Identity does not follow best practice' `
        -Items @('Choose a different one', 'Keep it anyway') `
        -PromptGuidanceLines @('Sharing an identity across environments widens the impact of a compromise or change. Workload identity federation (WIF) is strongly recommended over a client secret.')
    return ($choice -eq 1)
}
