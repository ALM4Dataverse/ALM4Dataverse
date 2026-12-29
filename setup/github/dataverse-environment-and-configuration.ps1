function Get-GitHubExistingEnvironmentSelectionSummary {
    # Display metadata only, never the stored client secret. Partial discovery
    # records return null when neither credential nor service-account text is available.
    [CmdletBinding()]
    param(
        [Parameter()][object]$ExistingEnvironment
    )

    if (-not $ExistingEnvironment) {
        return $null
    }

    $summaryParts = @()
    if ($ExistingEnvironment.PSObject.Properties.Name -contains 'Credentials' -and $ExistingEnvironment.Credentials) {
        $summaryParts += (Get-CredentialSummaryText -Credentials $ExistingEnvironment.Credentials)
    }
    if ($ExistingEnvironment.PSObject.Properties.Name -contains 'ServiceAccountUPN' -and -not [string]::IsNullOrWhiteSpace($ExistingEnvironment.ServiceAccountUPN)) {
        $serviceAccountSummary = "Service account: $($ExistingEnvironment.ServiceAccountUPN)"
        $businessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $ExistingEnvironment -PropertyName 'ServiceAccountBusinessUnit')
        if (-not [string]::IsNullOrWhiteSpace($businessUnit)) {
            $serviceAccountSummary += " (BU: $($businessUnit.Trim()))"
        }
        $summaryParts += $serviceAccountSummary
    }

    if ($summaryParts.Count -eq 0) {
        return $null
    }

    return ($summaryParts -join ' | ')
}

function Get-DataverseEnvironmentCatalog {
    <#
    .SYNOPSIS
        Returns the script-scoped Dataverse discovery cache, optionally refreshing it.
    .DESCRIPTION
        Uses the enclosing TenantId to acquire a Global Discovery token before calling
        the discovery cmdlet. Its token callback runs on a worker task and only returns
        the acquired token. ForceRefresh bypasses the cache; ShowStatus affects
        presentation only. A fresh empty result throws; failures propagate.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter()][switch]$ForceRefresh,
        [Parameter()][switch]$ShowStatus
    )

    $hasCachedCatalog = ($null -ne (Get-Variable -Name 'dataverseEnvironmentCatalog' -Scope Script -ErrorAction SilentlyContinue)) -and $null -ne $script:dataverseEnvironmentCatalog
    if (-not $ForceRefresh -and $hasCachedCatalog) {
        return @($script:dataverseEnvironmentCatalog)
    }

    $cloud = Get-SetupCloudConfiguration
    $discoveryResource = $cloud.DiscoveryServiceUrl
    if ($ShowStatus) {
        Write-Host 'Authenticating to retrieve Dataverse environments...' -ForegroundColor DarkGray
    }

    $discoveryAccessToken = Get-SetupAccessToken -ResourceUrl $discoveryResource -TenantId $TenantId
    $accessTokenProvider = {
        param($resource)
        if (-not [string]::IsNullOrWhiteSpace($resource)) {
            try {
                $resourceAuthority = ([System.Uri]$resource).GetLeftPart([System.UriPartial]::Authority)
            }
            catch {
                throw 'Dataverse environment discovery requested an invalid authentication resource.'
            }

            if ($resourceAuthority -ne $discoveryResource) {
                throw 'Dataverse environment discovery requested a token for an unexpected resource.'
            }
        }

        return $discoveryAccessToken
    }.GetNewClosure()

    $fetchCatalog = {
        @(Get-SetupDataverseEnvironmentDiscovery -AccessToken $accessTokenProvider -Cloud $cloud)
    }

    if ($ShowStatus) {
        $script:dataverseEnvironmentCatalog = @(Invoke-WithSpectreStatus -Status 'Retrieving Dataverse environments...' -ScriptBlock $fetchCatalog)
    }
    else {
        $script:dataverseEnvironmentCatalog = @(& $fetchCatalog)
    }

    if (-not $script:dataverseEnvironmentCatalog -or $script:dataverseEnvironmentCatalog.Count -eq 0) {
        throw 'No Dataverse environments found. Ensure the account has access to at least one environment.'
    }

    return @($script:dataverseEnvironmentCatalog)
}

function Select-DataverseEnvironment {
    <#
    .SYNOPSIS
        Selects a discovered environment or enters an environment URL manually.
    .DESCRIPTION
        Exclusion applies before preference. The preferred shortcut returns an
        environment-shaped object with UseExistingConfiguration true; ordinary rows
        return discovery objects. KeepPreferredInList retains an ordinary row too,
        allowing reconfiguration of the same target. When discovery fails or omits
        the target, the user can use the saved preferred URL or enter another URL
        that does not require discovery access. Menu cancellation returns null.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string]$ExcludeUrl,
        [Parameter()][string]$PreferredUrl,
        [Parameter()][string]$PreferredSelectionSummary,
        [Parameter()][switch]$KeepPreferredInList,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef
    )

    Write-Host ""

    $environments = @()
    try {
        $environments = @(Get-DataverseEnvironmentCatalog -ShowStatus)
    }
    catch {
        if ((Test-IsSetupWizardBackException -Exception $_.Exception) -or (Test-IsUserInterruptException -Exception $_.Exception)) {
            throw
        }
        Write-Host "Could not retrieve Dataverse environments: $($_.Exception.Message)" -ForegroundColor Yellow
        Write-Host 'You can still enter an environment URL manually.' -ForegroundColor Yellow
    }

    $normalizedExcludeUrl = ConvertTo-NormalizedEnvironmentUrl -Url $ExcludeUrl
    $normalizedPreferredUrl = ConvertTo-NormalizedEnvironmentUrl -Url $PreferredUrl

    if (-not [string]::IsNullOrWhiteSpace($ExcludeUrl)) {
        $environments = @($environments | Where-Object {
            (ConvertTo-NormalizedEnvironmentUrl -Url $_.Endpoints["WebApplication"]) -ne $normalizedExcludeUrl
        })
    }

    $menuItems = @()
    $menuActions = @()

    if (
        -not [string]::IsNullOrWhiteSpace($normalizedPreferredUrl) -and
        (
            [string]::IsNullOrWhiteSpace($normalizedExcludeUrl) -or
            $normalizedPreferredUrl -ne $normalizedExcludeUrl
        )
    ) {
        $preferredEnvironment = $environments | Where-Object {
            (ConvertTo-NormalizedEnvironmentUrl -Url $_.Endpoints['WebApplication']) -eq $normalizedPreferredUrl
        } | Select-Object -First 1

        if ($preferredEnvironment) {
            $preferredMenuItem = "Use existing environment: $($preferredEnvironment.FriendlyName) ($($preferredEnvironment.Endpoints['WebApplication']))"
            if (-not [string]::IsNullOrWhiteSpace($PreferredSelectionSummary)) {
                $preferredMenuItem += " | $PreferredSelectionSummary"
            }

            $menuItems += $preferredMenuItem
            $menuActions += [pscustomobject]@{
                Environment = [pscustomobject]@{
                    FriendlyName             = $preferredEnvironment.FriendlyName
                    UniqueName               = $preferredEnvironment.UniqueName
                    Endpoints                = $preferredEnvironment.Endpoints
                    UseExistingConfiguration = $true
                }
            }

            if (-not $KeepPreferredInList) {
                $environments = @($environments | Where-Object {
                    (ConvertTo-NormalizedEnvironmentUrl -Url $_.Endpoints['WebApplication']) -ne $normalizedPreferredUrl
                })
            }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($normalizedPreferredUrl)) {
            $preferredMenuItem = "Use existing environment: $normalizedPreferredUrl"
            if (-not [string]::IsNullOrWhiteSpace($PreferredSelectionSummary)) {
                $preferredMenuItem += " | $PreferredSelectionSummary"
            }
            $preferredUri = $null
            $preferredName = if ([System.Uri]::TryCreate($normalizedPreferredUrl, [System.UriKind]::Absolute, [ref]$preferredUri)) {
                $preferredUri.Host
            }
            else {
                $normalizedPreferredUrl
            }

            $menuItems += $preferredMenuItem
            $menuActions += [pscustomobject]@{
                Environment = [pscustomobject]@{
                    FriendlyName             = $preferredName
                    UniqueName               = $preferredName
                    Endpoints                = @{ WebApplication = $normalizedPreferredUrl }
                    UseExistingConfiguration = $true
                }
            }
        }
    }

    foreach ($environment in $environments) {
        $menuItems += "$($environment.FriendlyName) ($($environment.Endpoints['WebApplication']))"
        $menuActions += [pscustomobject]@{ Environment = $environment }
    }

    $manualEntryIndex = $menuItems.Count
    $menuItems += 'Enter an environment URL'
    $index = Select-FromMenu `
        -Title $Prompt `
        -Items $menuItems `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef
    if ($null -eq $index) { return $null }
    if ($index -eq $manualEntryIndex) {
        $manualGuidanceLines = @(
            'Enter the URL of a Dataverse environment even when it is not listed or your account cannot access it.'
            'Use the full URL including https://, for example https://contoso.crm.dynamics.com.'
        )
        while ($true) {
            $manualUrl = Read-SetupDataverseEnvironmentUrl `
                -PromptGuidanceLines $manualGuidanceLines `
                -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
                -PromptGuidanceRef $PromptGuidanceRef
            if (
                [string]::IsNullOrWhiteSpace($normalizedExcludeUrl) -or
                -not [string]::Equals($manualUrl, $normalizedExcludeUrl, [System.StringComparison]::OrdinalIgnoreCase)
            ) {
                break
            }
            $manualGuidanceLines = @(
                "The URL '$manualUrl' is excluded for this target. Enter a different environment URL."
                'Enter the URL of a Dataverse environment even when it is not listed or your account cannot access it.'
                'Use the full URL including https://, for example https://contoso.crm.dynamics.com.'
            )
        }
        $manualUri = $null
        $manualName = if ([System.Uri]::TryCreate($manualUrl, [System.UriKind]::Absolute, [ref]$manualUri)) {
            $manualUri.Host
        }
        else {
            $manualUrl
        }
        return [pscustomobject]@{
            FriendlyName = $manualName
            UniqueName   = $manualName
            Endpoints    = @{ WebApplication = $manualUrl }
        }
    }

    return $menuActions[$index].Environment
}

function Initialize-DataverseApplicationUser {
    <#
    .SYNOPSIS
        Ensures an application user and its root-business-unit administrator/customizer roles.
    .DESCRIPTION
        Connects using delegated authentication for TenantId, finds the root business
        unit and its System Administrator and System Customizer roles, then creates
        only missing user/role associations. Existing users are not moved between
        business units. Missing connection, business unit or role throws; these
        writes have no ShouldProcess guard here.
    #>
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

    $rootBu = Get-DataverseRecord -Connection $conn -TableName "businessunit" -FilterValues @{ parentbusinessunitid = $null } -Columns "businessunitid" | Select-Object -First 1
    if (-not $rootBu) { throw "Could not find root business unit." }
    $rootBuId = $rootBu.businessunitid

    $roles = @(
        foreach ($roleName in @('System Administrator', 'System Customizer')) {
            $role = Get-DataverseRecord -Connection $conn -TableName "role" -FilterValues @{ name = $roleName; businessunitid = $rootBuId } -Columns "roleid" | Select-Object -First 1
            if (-not $role) { throw "Could not find '$roleName' role in root business unit." }
            [pscustomobject]@{ Name = $roleName; Id = $role.roleid }
        }
    )

    $user = Get-DataverseRecord -Connection $conn -TableName "systemuser" -FilterValues @{ applicationid = $ApplicationId } -Columns "systemuserid" | Select-Object -First 1
    $userId = $null

    if ($user) {
        Write-Host "User already exists. ID: $($user.systemuserid)"
        $userId = $user.systemuserid
    }
    else {
        Write-Host "Creating application user..."
        $userAttributes = @{
            "applicationid"  = $ApplicationId
            "businessunitid" = $rootBuId
        }
        $createdUser = $userAttributes | Set-DataverseRecord -Connection $conn -TableName "systemuser" -CreateOnly -PassThru
        $userId = $createdUser.Id
        Write-Host "User created. ID: $userId"
    }

    # Role IDs are business-unit-specific, so resolve each from the root BU.
    foreach ($role in $roles) {
        $existingAssociation = Get-DataverseRecord -Connection $conn -TableName "systemuserroles" -FilterValues @{ systemuserid = $userId; roleid = $role.Id } -Top 1
        if (-not $existingAssociation) {
            Write-Host "Associating user with '$($role.Name)' role..."
            @{
                systemuserid = $userId
                roleid       = $role.Id
            } | Set-DataverseRecord -Connection $conn -TableName "systemuserroles" -CreateOnly
            Write-Host "Association successful."
        }
        else {
            Write-Host "User is already associated with '$($role.Name)' role."
        }
    }
}

function Initialize-DataverseServiceAccountUser {
    <#
    .SYNOPSIS
        Ensures a service-account system user and System Administrator association in its business unit.
    .DESCRIPTION
        An empty or whitespace BusinessUnitName targets the root business unit; a named
        value resolves that Dataverse business unit by name and fails when missing or
        ambiguous. Looks up the user by domainname, creates a missing user in the target
        business unit, moves an existing user whose businessunitid differs, and adds the
        target business unit's System Administrator role only if not already associated.
        Does not validate or assign licensing. Connection, lookup and write failures
        propagate; mutations are not guarded by ShouldProcess within this helper.
    #>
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

    if (-not $conn) { throw "Failed to connect to Dataverse." }

    $targetBusinessUnit = Resolve-SetupDataverseBusinessUnit -Connection $conn -BusinessUnitName $BusinessUnitName
    $targetBusinessUnitId = $targetBusinessUnit.Id

    # Role IDs are business-unit-specific, so resolve the role from the target BU.
    $roleName = "System Administrator"
    $role = Get-DataverseRecord -Connection $conn -TableName "role" -FilterValues @{ name = $roleName; businessunitid = $targetBusinessUnitId } -Columns "roleid" | Select-Object -First 1
    if (-not $role) { throw "Could not find '$roleName' role in $($targetBusinessUnit.DisplayName)." }
    $roleId = $role.roleid

    $user = Get-DataverseRecord -Connection $conn -TableName "systemuser" -FilterValues @{ domainname = $ServiceAccountUPN } -Columns "systemuserid","fullname","businessunitid" | Select-Object -First 1
    $userId = $null

    if ($user) {
        $userId = $user.systemuserid
        Write-Host "Found service account: $($user.fullname) (ID: $userId)"
        if (-not [string]::Equals((Get-SetupSecurityLookupId $user.businessunitid), [string]$targetBusinessUnitId, [System.StringComparison]::OrdinalIgnoreCase)) {
            Write-Host "Moving service account '$ServiceAccountUPN' to $($targetBusinessUnit.DisplayName)..." -ForegroundColor Yellow
            Move-SetupDataverseSystemUser -Connection $conn -UserId $userId -BusinessUnitId $targetBusinessUnitId
        }
    }
    else {
        Write-Host "Service account '$ServiceAccountUPN' not found. Creating..." -ForegroundColor Yellow
        $userAttributes = @{
            "domainname"           = $ServiceAccountUPN
            "businessunitid"       = $targetBusinessUnitId
            "internalemailaddress" = $ServiceAccountUPN
            "firstname"            = "Service"
            "lastname"             = "Account"
        }
        $createdUser = $userAttributes | Set-DataverseRecord -Connection $conn -TableName "systemuser" -CreateOnly -PassThru
        $userId = $createdUser.Id
        Write-Host "Service account created. ID: $userId"
    }

    $existingAssociation = Get-DataverseRecord -Connection $conn -TableName "systemuserroles" -FilterValues @{ systemuserid = $userId; roleid = $roleId } -Top 1
    if (-not $existingAssociation) {
        Write-Host "Associating service account with '$roleName' role..."
        @{
            systemuserid = $userId
            roleid       = $roleId
        } | Set-DataverseRecord -Connection $conn -TableName "systemuserroles" -CreateOnly
        Write-Host "Association successful."
    }
    else {
        Write-Host "Service account is already associated with '$roleName' role."
    }
}

function Get-DataverseServiceAccountUPN {
    <#
    .SYNOPSIS
        Selects an existing/cached service account or prompts for a UPN.
    .DESCRIPTION
        An existing value is returned as is. A cached or newly entered UPN is checked
        by Confirm-ServiceAccountUPN (Entra user, licence, environment security group
        for EnvironmentUrl); on findings the user can edit, which returns to the menu,
        or continue. Cancelling the menu throws.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][array]$ExistingServiceAccounts,
        [Parameter()][string]$EnvironmentName,
        [Parameter()][string]$ExistingValue,
        [Parameter()][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $menuItems  = @()
    $menuActions = @()

    if (-not [string]::IsNullOrWhiteSpace($ExistingValue)) {
        $menuItems  += "Use existing: $ExistingValue"
        $menuActions += @{ Type = 'Existing'; UPN = $ExistingValue }
    }

    $menuItems  += "Enter a new service account UPN"
    $menuActions += @{ Type = 'Manual' }

    foreach ($sa in $ExistingServiceAccounts) {
        if ($sa -ne $ExistingValue) {
            $menuItems  += "Reuse: $sa"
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
                "Choose the service account UPN that should own flow activation and runtime ownership in '$EnvironmentName'.",
                'Reusing an existing service account keeps ownership consistent; entering a new one changes who owns activated processes. Best practice is a different service account for each environment.'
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
            Write-Host "IMPORTANT: The service account must be licensed with an appropriate D365/PowerApps/etc licence." -ForegroundColor Yellow
            Write-Host ""

            $upn = Read-ServiceAccountUPN
        }

        if (Confirm-ServiceAccountUPN -UserPrincipalName $upn -EnvironmentUrl $EnvironmentUrl -TenantId $TenantId -Suppressions $Suppressions) {
            return $upn
        }
    }
}

function Get-DataverseSolutionsSelection {
    <#
    .SYNOPSIS
        Discovers and orders user-created unmanaged solutions from a selected DEV environment.
    .DESCRIPTION
        ExistingConfigPath preselects still-available names in configured order.
        UseConfiguredEnvironment bypasses interactive discovery for a branch DEV URL.
        DiscoveryOnly returns the eligible list and connection without opening the picker;
        AvailableSolutions and DiscoveredConnection reuse that discovery for selection.
        InitialAction can start at the add action so a solution step subitem opens
        the add picker directly. InitialSolutionName opens one selected solution's
        move, remove and advanced settings actions; RepositoryRoot enables Code App
        validation in those settings. Returns Solutions entries with
        name/deployUnmanaged=false, EnvironmentUrl and ReuseExistingConfiguration;
        normal selections also include EnvironmentFriendlyName. No eligible solutions
        returns an empty list, not a cancelled selection. Uses the enclosing TenantId;
        environment cancellation or connection failure throws.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][string]$ExistingConfigPath,
        [Parameter()][string]$ExistingEnvironmentUrl,
        [Parameter()][object]$ExistingEnvironmentConfiguration,
        [Parameter()][switch]$UseConfiguredEnvironment,
        [Parameter()][switch]$DiscoveryOnly,
        [Parameter()][AllowEmptyCollection()][object[]]$AvailableSolutions,
        [Parameter()][AllowNull()][object]$DiscoveredConnection,
        [Parameter()][ValidateSet('', 'Add')][string]$InitialAction = '',
        [Parameter()][string]$InitialSolutionName,
        [Parameter()][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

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
            FriendlyName             = $friendlyName
            Endpoints                = @{ WebApplication = $devEnvUrl }
            UseExistingConfiguration = $true
        }
    }
    else {
        $existingEnvironmentSummary = Get-GitHubExistingEnvironmentSelectionSummary -ExistingEnvironment $ExistingEnvironmentConfiguration
        $selectedEnv = Select-DataverseEnvironment `
            -Prompt "Select your DEV environment" `
            -PreferredUrl $ExistingEnvironmentUrl `
            -PreferredSelectionSummary $existingEnvironmentSummary `
            -PromptGuidanceLines @(
                'Choose the DEV environment that contains the unmanaged solutions to export and build from source control.',
                'Use the environment that reflects the customization baseline your team wants to manage.',
                'Solutions are later stored in dependency order in alm-config.psd1.',
                'Choose the DEV Dataverse environment used to discover unmanaged solutions for alm-config.psd1.',
                'Pick the environment that currently reflects the source-controlled customization baseline.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md#3-choose-solutions' `
            -PromptGuidanceRef $ALM4DataverseRef
        if (-not $selectedEnv) { throw "No environment selected." }

        $devEnvUrl = ConvertTo-NormalizedEnvironmentUrl -Url $selectedEnv.Endpoints["WebApplication"]
    }

    $normalizedExistingEnvironmentUrl = ConvertTo-NormalizedEnvironmentUrl -Url $ExistingEnvironmentUrl
    $reuseExistingConfiguration = (
        $UseConfiguredEnvironment -or
        ($selectedEnv.PSObject.Properties.Name -contains 'UseExistingConfiguration' -and $selectedEnv.UseExistingConfiguration) -or
        (
            -not [string]::IsNullOrWhiteSpace($normalizedExistingEnvironmentUrl) -and
            $devEnvUrl -ieq $normalizedExistingEnvironmentUrl
        )
    )

    Write-Host "Selected: $($selectedEnv.FriendlyName) ($devEnvUrl)" -ForegroundColor Cyan

    Write-Host 'Authenticating to the selected DEV environment...' -ForegroundColor DarkGray
    $connection = $DiscoveredConnection
    if ($null -eq $connection) {
        $devAccessTokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $devEnvUrl -TenantId $TenantId
        $connection = Invoke-WithSpectreStatus -Status 'Connecting to the selected DEV environment...' -ScriptBlock {
            Get-DataverseConnection -Url $devEnvUrl -AccessToken $devAccessTokenCallback
        }
    }

    if (-not $connection) { throw "Failed to connect to Dataverse environment." }

    Write-Host "Connected to: $($connection.ConnectedOrgFriendlyName)"

    if ($PSBoundParameters.ContainsKey('AvailableSolutions')) {
        $userSolutions = @($AvailableSolutions)
    }
    else {
        $allSolutions = Invoke-WithSpectreStatus -Status 'Retrieving unmanaged solutions from Dataverse...' -ScriptBlock {
            Get-DataverseRecord -Connection $connection -TableName 'solution' -Columns @('solutionid','uniquename','friendlyname','version','ismanaged') -FilterValues @{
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
            ReuseExistingConfiguration = $reuseExistingConfiguration
        }
    }

    if ($userSolutions.Count -eq 0) {
        Write-Host "No user-created solutions found." -ForegroundColor Yellow
        return [pscustomobject]@{
            HasEligibleSolutions = $false
            Solutions = @()
            SolutionRecords = @()
            EnvironmentUrl = $devEnvUrl
            ReuseExistingConfiguration = $reuseExistingConfiguration
        }
    }

    # Pre-populate from existing alm-config.psd1 if available
    $selectedSolutions = @()
    $solutionSettings = @{}
    if ($ExistingConfigPath -and (Test-Path -LiteralPath $ExistingConfigPath)) {
        try {
            $existingConfig = Import-PowerShellDataFile -Path $ExistingConfigPath
            if ($existingConfig.solutions) {
                foreach ($existing in @($existingConfig.solutions)) {
                    if ($null -eq $existing) { continue }
                    $existingName = [string](Get-OptionalObjectPropertyValue -InputObject $existing -PropertyName 'name')
                    if (-not [string]::IsNullOrWhiteSpace($existingName) -and -not $solutionSettings.Contains($existingName)) {
                        $solutionSettings[$existingName] = Copy-SetupDataValue -Value $existing
                    }
                    $match = $userSolutions | Where-Object { $_.uniquename -eq $existingName } | Select-Object -First 1
                    if ($match) { $selectedSolutions += $match }
                }
                if ($selectedSolutions.Count -gt 0) {
                    Write-Host "Pre-selected $($selectedSolutions.Count) solution(s) from existing configuration." -ForegroundColor Green
                    Start-Sleep -Seconds 2
                }
            }
        }
        catch { Write-Verbose 'Could not preselect solutions from the existing configuration; continuing with manual selection.' }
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

    $runtimeValueRequirements = @(Get-SetupDataverseRuntimeValueRequirement `
            -Connection $connection `
            -SolutionRecords $selectedSolutions)

    # Convert to alm-config.psd1 format, retaining advanced settings edited in the
    # solution action menu and the transient IDs used by component discovery.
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
        ReuseExistingConfiguration = $reuseExistingConfiguration
    }
}

function Get-GitHubEnvironmentConfiguration {
    <#
    .SYNOPSIS
        Collects a normalized environment record with selected credentials and service account.
    .DESCRIPTION
        Returns ShortName, FriendlyName (falling back to EnvironmentName), Url,
        Credentials, ServiceAccountUPN, and ServiceAccountBusinessUnit. An empty
        business unit means the root business unit. Does not apply GitHub/Dataverse
        environment settings, but credential selection may already create an app or
        rotate a secret.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter()][string]$FriendlyName,
        [Parameter()][array]$ExistingCredentials,
        [Parameter()][array]$ExistingServiceAccounts,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$RepoName,
        [Parameter()][object]$ExistingCredential,
        [Parameter()][string]$ExistingServiceAccountUPN,
        [Parameter()][AllowEmptyString()][string]$ExistingServiceAccountBusinessUnit = '',
        [Parameter()][AllowEmptyString()][string]$RepoOwner,
        [Parameter()][AllowEmptyString()][string]$RepoFullName,
        [Parameter()][long]$RepoOwnerId,
        [Parameter()][long]$RepoId,
        [Parameter()][bool]$UseImmutableWifSubject,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    $creds = Get-GitHubCredentialsForEnvironment `
        -ExistingCredentials $ExistingCredentials `
        -TenantId $TenantId `
        -RepoName $RepoName `
        -EnvironmentName $EnvironmentName `
        -ExistingCredential $ExistingCredential `
        -RepoOwner $RepoOwner `
        -RepoFullName $RepoFullName `
        -RepoOwnerId $RepoOwnerId `
        -RepoId $RepoId `
        -UseImmutableWifSubject $UseImmutableWifSubject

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

    return [pscustomobject]@{
        ShortName                 = $EnvironmentName
        FriendlyName              = $(if ([string]::IsNullOrWhiteSpace($FriendlyName)) { $EnvironmentName } else { $FriendlyName })
        Url                       = (ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl)
        Credentials               = $creds
        ServiceAccountUPN         = $serviceAccountUPN
        ServiceAccountBusinessUnit = $serviceAccountBusinessUnit
    }
}

function Invoke-GitHubEnvironmentConfigurationWizard {
    <#
    .SYNOPSIS
        Edits a GitHub Dataverse target through the shared detail menu.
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
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PreferredSelectionSummary', Justification = 'Captured by the nested environment-selection callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ExistingCredentials', Justification = 'Captured by the nested credential callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ExistingServiceAccounts', Justification = 'Captured by the nested service-account callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TenantId', Justification = 'Captured by nested configuration callbacks.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoName', Justification = 'Captured by the nested credential callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoOwner', Justification = 'Captured by the nested credential callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoFullName', Justification = 'Captured by the nested credential callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoOwnerId', Justification = 'Captured by the nested credential callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RepoId', Justification = 'Captured by the nested credential callback.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UseImmutableWifSubject', Justification = 'Captured by the nested credential callback.')]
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
        [Parameter()][AllowEmptyString()][string]$PreferredSelectionSummary = '',
        [Parameter()][array]$ExistingCredentials,
        [Parameter()][array]$ExistingServiceAccounts,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$RepoName,
        [Parameter()][AllowEmptyString()][string]$RepoOwner,
        [Parameter()][AllowEmptyString()][string]$RepoFullName,
        [Parameter()][long]$RepoOwnerId,
        [Parameter()][long]$RepoId,
        [Parameter()][bool]$UseImmutableWifSubject,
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
    $selectCredentialsCommand = Get-SetupCommandBinding -Name Get-GitHubCredentialsForEnvironment
    $selectServiceAccountCommand = Get-SetupCommandBinding -Name Get-DataverseServiceAccountUPN
    $selectServiceAccountBusinessUnitCommand = Get-SetupCommandBinding -Name Read-ServiceAccountBusinessUnit

    $selectDataverseEnvironment = {
        param($environmentState)
        $selectedEnvironment = & $selectDataverseEnvironmentCommand `
            -Prompt $DataverseEnvironmentPrompt `
            -ExcludeUrl $ExcludedUrl `
            -PreferredUrl $environmentState.Url `
            -PreferredSelectionSummary $PreferredSelectionSummary `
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
            -PreferredSelectionSummary $PreferredSelectionSummary `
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
            -RepoName $RepoName `
            -EnvironmentName $environmentState.ShortName `
            -ExistingCredential $environmentState.Credentials `
            -RepoOwner $RepoOwner `
            -RepoFullName $RepoFullName `
            -RepoOwnerId $RepoOwnerId `
            -RepoId $RepoId `
            -UseImmutableWifSubject $UseImmutableWifSubject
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
        SelectServiceAccountAction        = $selectServiceAccount
        SelectServiceAccountBusinessUnitAction = $selectServiceAccountBusinessUnit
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
        ConfigurationPending = $false
    }
    if ($SelectBaselineAction) {
        $result | Add-Member -NotePropertyName BaselineRelease -NotePropertyValue ([string]$environmentConfiguration.BaselineRelease)
    }

    return $result
}

function Set-GitHubEnvironmentConfiguration {
    <#
    .SYNOPSIS
        Applies one environment's trust, GitHub credentials and Dataverse user permissions.
    .DESCRIPTION
        After ShouldProcess, configures WIF when an application-object ID is available,
        writes either environment variables or repository variables, then ensures
        both Dataverse identities when RequiresDataverse is true. When it is false,
        writes POWER_PLATFORM_ENVIRONMENT_ID instead of DATAVERSE_URL, skips service
        account variables and skips Dataverse user/role provisioning.
        UseImmutableWifSubject must match GitHub's effective
        setting. Missing active secret values preserve existing secrets; deselected
        runtime secrets are removed. A rotation requested during environment
        configuration is generated here, during Apply, before the secret is stored.
        Repository-variable mode can still create an environment for a secret. Writes
        are ordered but not transactional; a later failure leaves earlier changes.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter(Mandatory)][string]$TenantId,
        [Parameter(Mandatory)][string]$RepoOwner,
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$RepoFullName,
        [Parameter(Mandatory)][long]$RepoOwnerId,
        [Parameter(Mandatory)][long]$RepoId,
        [Parameter(Mandatory)][bool]$UseImmutableWifSubject,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][bool]$UseGitHubEnvironments = $true,
        [Parameter()][bool]$UseRepositoryVariablePrefix = $true,
        [Parameter()][bool]$EnableApprovals = $false,
        [Parameter()][array]$RequiredReviewerIds = @(),
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$RuntimeValueRequirements,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$EnvironmentValueSources,
        [Parameter()][AllowEmptyString()][string]$PublishBranch = '',
        [Parameter()][AllowEmptyCollection()][string[]]$PlaywrightAccounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$PlaywrightAuthentication = 'Password',
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][switch]$PreserveProviderValues
    )

    if (-not $PSCmdlet.ShouldProcess("$RepoOwner/$RepoName", 'Configure GitHub deployment environment')) { return }

    $creds = $EnvironmentConfiguration.Credentials
    $serviceAccountUPN = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'ServiceAccountUPN')
    $serviceAccountBusinessUnit = ([string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'ServiceAccountBusinessUnit')).Trim()
    $powerPlatformEnvironmentId = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'PowerPlatformEnvironmentId'))
    if (-not $RequiresDataverse -and -not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId $powerPlatformEnvironmentId)) {
        throw "Environment '$($EnvironmentConfiguration.ShortName)' has no valid Power Platform environment ID. Select or enter one before applying."
    }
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
        $disabledVaultSecretNames = @(Get-SetupEnvironmentKeyVaultDisabledRuntimeName -KeyVault $keyVaultDefinition)
        $vaultSecretValues = @{}
        foreach ($vaultSecretCandidate in $vaultSecretCandidates) {
            $vaultSecretValues[[string]$vaultSecretCandidate] = $runtimeValueWriteSet.SecretVariables[$vaultSecretCandidate]
        }
        Set-SetupEnvironmentKeyVaultSecrets `
            -KeyVault $keyVaultDefinition `
            -Secrets $vaultSecretValues `
            -EnvironmentName ([string]$EnvironmentConfiguration.ShortName) `
            -TenantId $TenantId `
            -Confirm:$false
        if (-not $PreserveProviderValues) {
            $vaultSecretNames = @($vaultSecretCandidates | Where-Object { $disabledVaultSecretNames -notcontains [string]$_ })
            foreach ($vaultSecretName in $vaultSecretNames) { $runtimeValueWriteSet.SecretVariables.Remove($vaultSecretName) }
            $runtimeValueWriteSet.SecretsToDelete = @(@($runtimeValueWriteSet.SecretsToDelete) + $vaultSecretNames | Sort-Object -Unique)
        }
    }
    $hasRuntimeValueSecrets = (
        @($runtimeValueWriteSet.SecretVariables.Keys).Count -gt 0 -or
        @($runtimeValueWriteSet.SecretsToDelete).Count -gt 0
    )
    if ($PreserveProviderValues -or $variablesFileBranchMismatch) {
        $runtimeValueWriteSet.VariablesToDelete = @()
        $runtimeValueWriteSet.SecretsToDelete = @()
        $hasRuntimeValueSecrets = (@($runtimeValueWriteSet.SecretVariables.Keys).Count -gt 0)
    }

    if ($creds.AuthType -eq 'WIF') {
        $applicationObjectId = [string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'ApplicationObjectId')
        if ([string]::IsNullOrWhiteSpace($applicationObjectId)) {
            $application = Resolve-EntraIdApplicationByAppId `
                -ApplicationId ([string](Get-OptionalObjectPropertyValue -InputObject $creds -PropertyName 'ApplicationId')) `
                -TenantId $TenantId
            $applicationObjectId = [string](Get-OptionalObjectPropertyValue -InputObject $application -PropertyName 'id')
        }

        if (-not [string]::IsNullOrWhiteSpace($applicationObjectId)) {
            $credName = ConvertTo-UrlSafeName -Name "gha-$RepoName-env-$($EnvironmentConfiguration.ShortName)"
            $wifSubject = New-GitHubEnvironmentWifSubject `
                -RepoOwner $RepoOwner `
                -RepoName $RepoName `
                -RepoFullName $RepoFullName `
                -RepoOwnerId $RepoOwnerId `
                -RepoId $RepoId `
                -EnvironmentName $EnvironmentConfiguration.ShortName `
                -UseImmutableSubject $UseImmutableWifSubject
            [void](Add-EntraIdFederatedCredential `
                -ApplicationObjectId $applicationObjectId `
                -TenantId $TenantId `
                -Subject $wifSubject `
                -CredentialName $credName `
                -Provider GitHub `
                -Suppressions $Suppressions)
        }
        else {
            foreach ($warning in @(Get-SetupFederatedCredentialSetupWarning -Message "Could not resolve the Entra application object ID for '$($creds.ApplicationId)'. The GitHub federated credential was not added; verify it exists for this repository and environment, or ask an Entra administrator to add it." -Suppressions $Suppressions)) { Write-Warning $warning }
        }
    }

    if ($UseGitHubEnvironments -or $hasRuntimeValueSecrets) {
        [void](Initialize-GitHubEnvironment `
            -Owner $RepoOwner `
            -Repo $RepoName `
            -EnvironmentName $EnvironmentConfiguration.ShortName `
            -EnableApprovals:$EnableApprovals `
            -RequiredReviewerIds $RequiredReviewerIds)
    }

    $environmentPrefix = Get-GitHubEnvironmentPrefix -EnvironmentName $EnvironmentConfiguration.ShortName
    if ($UseGitHubEnvironments) {
        Set-GitHubEnvironmentVariable -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName `
            -VariableName 'AZURE_CLIENT_ID' -VariableValue $creds.ApplicationId
        Set-GitHubEnvironmentVariable -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName `
            -VariableName 'AZURE_TENANT_ID' -VariableValue $creds.TenantId

        $clientSecret = Get-GitHubCredentialSecretForApply -Credentials $creds
        if ($creds.AuthType -eq 'Secret' -and $clientSecret) {
            Set-GitHubEnvironmentSecret -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName `
                -SecretName 'AZURE_CLIENT_SECRET' -SecretValue $clientSecret
        }

        if ($RequiresDataverse) {
            Set-GitHubEnvironmentVariable -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName `
                -VariableName 'DATAVERSE_URL' -VariableValue $EnvironmentConfiguration.Url

            Set-GitHubEnvironmentVariable -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName `
                -VariableName 'DATAVERSESERVICEACCOUNTUPN' -VariableValue $serviceAccountUPN
            # GitHub rejects empty variable values. Empty means the root business unit,
            # so remove stale scoped and fallback variables instead of trying to store
            # an empty value. Non-empty values also remove inactive storage scopes.
            $businessUnitRemovalTargets = @(
                [pscustomobject]@{ Scope = 'Repository'; Name = "${environmentPrefix}DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT" }
                [pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' }
                [pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
            )
            if (-not [string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                Set-GitHubEnvironmentVariable -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName `
                    -VariableName 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' -VariableValue $serviceAccountBusinessUnit
            }
            else {
                $businessUnitRemovalTargets = @([pscustomobject]@{ Scope = 'Environment'; Name = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }) + $businessUnitRemovalTargets
            }
            $removedBusinessUnitTargets = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($removalTarget in $businessUnitRemovalTargets) {
                if (-not $removedBusinessUnitTargets.Add("$($removalTarget.Scope)|$($removalTarget.Name)")) {
                    continue
                }
                if ($removalTarget.Scope -eq 'Environment') {
                    Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName -VariableName ([string]$removalTarget.Name)
                }
                else {
                    Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -VariableName ([string]$removalTarget.Name)
                }
            }
        }
        else {
            Set-GitHubEnvironmentVariable -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName `
                -VariableName 'POWER_PLATFORM_ENVIRONMENT_ID' -VariableValue $powerPlatformEnvironmentId
        }
    }
    else {
        Set-GitHubPrefixedEnvironmentCredential `
            -Owner $RepoOwner `
            -Repo $RepoName `
            -EnvironmentName $EnvironmentConfiguration.ShortName `
            -Credentials $creds `
            -DataverseUrl $(if ($RequiresDataverse) { $EnvironmentConfiguration.Url } else { '' }) `
            -PowerPlatformEnvironmentId $(if ($RequiresDataverse) { '' } else { $powerPlatformEnvironmentId }) `
            -RequiresDataverse $RequiresDataverse `
            -ServiceAccountUPN $serviceAccountUPN `
            -ServiceAccountBusinessUnit $serviceAccountBusinessUnit `
            -UseEnvironmentPrefix $UseRepositoryVariablePrefix
        # Set-GitHubPrefixedEnvironmentCredential writes or removes the active
        # repository variable. Also remove stale variables from the other storage
        # scopes so discovery cannot prefer an older non-root override.
        if ($RequiresDataverse) {
            $staleBusinessUnitVariables = @(
                [pscustomobject]@{ Scope = 'Environment'; Name = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
                [pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSESERVICEACCOUNTBUSINESSUNIT' }
            )
            if ($UseRepositoryVariablePrefix) {
                $staleBusinessUnitVariables += [pscustomobject]@{ Scope = 'Repository'; Name = 'DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT' }
            }
            else {
                $staleBusinessUnitVariables += [pscustomobject]@{ Scope = 'Repository'; Name = "${environmentPrefix}DATAVERSE_SERVICE_ACCOUNT_BUSINESS_UNIT" }
            }
            foreach ($removalTarget in $staleBusinessUnitVariables) {
                if ($removalTarget.Scope -eq 'Environment') {
                    Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -EnvironmentName $EnvironmentConfiguration.ShortName -VariableName ([string]$removalTarget.Name)
                }
                else {
                    Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -VariableName ([string]$removalTarget.Name)
                }
            }
        }
    }

    if (-not $PreserveProviderValues -and -not $variablesFileBranchMismatch) {
        foreach ($runtimeName in $runtimeValueWriteSet.SensitiveVariableNames) {
            Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -VariableName ([string]$runtimeName) -EnvironmentName $EnvironmentConfiguration.ShortName
            Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -VariableName ([string]$runtimeName)
            Remove-GitHubActionsVariable `
                -Owner $RepoOwner `
                -Repo $RepoName `
                -VariableName "$(Get-GitHubEnvironmentPrefix -EnvironmentName $EnvironmentConfiguration.ShortName)$runtimeName"
        }
    }

    foreach ($runtimeName in $runtimeValueWriteSet.SecretsToDelete) {
        Remove-GitHubActionsSecret `
            -Owner $RepoOwner `
            -Repo $RepoName `
            -EnvironmentName $EnvironmentConfiguration.ShortName `
            -SecretName ([string]$runtimeName)
    }

    foreach ($runtimeName in $runtimeValueWriteSet.Variables.Keys) {
        if ($UseGitHubEnvironments) {
            Set-GitHubEnvironmentVariable `
                -Owner $RepoOwner `
                -Repo $RepoName `
                -EnvironmentName $EnvironmentConfiguration.ShortName `
                -VariableName ([string]$runtimeName) `
                -VariableValue ([string]$runtimeValueWriteSet.Variables[$runtimeName])
        }
        else {
            $environmentPrefixedVariableName = "$(Get-GitHubEnvironmentPrefix -EnvironmentName $EnvironmentConfiguration.ShortName)$runtimeName"
            $variableName = if ($UseRepositoryVariablePrefix) { $environmentPrefixedVariableName } else { [string]$runtimeName }
            Set-GitHubRepoVariable `
                -Owner $RepoOwner `
                -Repo $RepoName `
                -VariableName $variableName `
                -VariableValue ([string]$runtimeValueWriteSet.Variables[$runtimeName])
            if ($UseRepositoryVariablePrefix) {
                Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -VariableName ([string]$runtimeName)
            }
            else {
                Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -VariableName $environmentPrefixedVariableName
            }
        }
    }

    foreach ($runtimeName in $runtimeValueWriteSet.VariablesToDelete) {
        if ($runtimeValueWriteSet.SensitiveVariableNames -contains [string]$runtimeName) {
            continue
        }
        if ($UseGitHubEnvironments) {
            Remove-GitHubActionsVariable `
                -Owner $RepoOwner `
                -Repo $RepoName `
                -VariableName ([string]$runtimeName) `
                -EnvironmentName $EnvironmentConfiguration.ShortName
            Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -VariableName ([string]$runtimeName)
        }
        else {
            Remove-GitHubActionsVariable `
                -Owner $RepoOwner `
                -Repo $RepoName `
                -VariableName "$(Get-GitHubEnvironmentPrefix -EnvironmentName $EnvironmentConfiguration.ShortName)$runtimeName"
            Remove-GitHubActionsVariable -Owner $RepoOwner -Repo $RepoName -VariableName ([string]$runtimeName)
        }
    }

    foreach ($runtimeName in $runtimeValueWriteSet.SecretVariables.Keys) {
        Set-GitHubEnvironmentSecret `
            -Owner $RepoOwner `
            -Repo $RepoName `
            -EnvironmentName $EnvironmentConfiguration.ShortName `
            -SecretName ([string]$runtimeName) `
            -SecretValue ([string]$runtimeValueWriteSet.SecretVariables[$runtimeName])
    }

    if ($RequiresDataverse) {
        Initialize-DataverseApplicationUser -EnvironmentUrl $EnvironmentConfiguration.Url -ApplicationId $creds.ApplicationId -TenantId $TenantId
        Initialize-DataverseServiceAccountUser -EnvironmentUrl $EnvironmentConfiguration.Url -ServiceAccountUPN $serviceAccountUPN -TenantId $TenantId -BusinessUnitName $serviceAccountBusinessUnit
    }
}

function Get-SecretJsonInputBlock {
    <#
    .SYNOPSIS
        Locates secrets-json inputs without evaluating their GitHub expressions.
    .DESCRIPTION
        Returns zero-based inclusive StartLine/EndLine, KeyIndent and the nearest
        preceding environment-name and branch-name within the same job. Block scalars
        end at the next nonblank line of equal/lower indentation. This recognizes
        generated workflow layout, not arbitrary YAML structure; no matching inputs
        produces no records.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines)

    $blocks = New-Object System.Collections.Generic.List[object]
    for ($lineIndex = 0; $lineIndex -lt $Lines.Count; $lineIndex++) {
        $keyMatch = [regex]::Match($Lines[$lineIndex], '^(?<indent>[\t ]*)secrets-json:(?<tail>.*)$')
        if (-not $keyMatch.Success) {
            continue
        }

        $keyIndent = $keyMatch.Groups['indent'].Value.Length
        $endLine = $lineIndex
        $tail = $keyMatch.Groups['tail'].Value
        $isBlockScalar = [string]::IsNullOrWhiteSpace($tail) -or $tail -match '^\s*[>|](?:[1-9])?[-+]?\s*(?:#.*)?$'
        if ($isBlockScalar) {
            for ($candidateIndex = $lineIndex + 1; $candidateIndex -lt $Lines.Count; $candidateIndex++) {
                if ([string]::IsNullOrWhiteSpace($Lines[$candidateIndex])) {
                    $endLine = $candidateIndex
                    continue
                }

                $contentIndent = [regex]::Match($Lines[$candidateIndex], '^[\t ]*').Length
                if ($contentIndent -le $keyIndent) {
                    break
                }

                $endLine = $candidateIndex
            }
        }

        $environmentName = ''
        $branchName = ''
        $environmentNameFound = $false
        $branchNameFound = $false
        $jobIndent = -1
        for ($searchIndex = $lineIndex - 1; $searchIndex -ge 0; $searchIndex--) {
            if ($Lines[$searchIndex] -match '^[\t ]*jobs:[\t ]*(?:#.*)?$') {
                $jobsIndent = [regex]::Match($Lines[$searchIndex], '^[\t ]*').Length
                for ($candidateIndex = $searchIndex + 1; $candidateIndex -lt $lineIndex; $candidateIndex++) {
                    if ([string]::IsNullOrWhiteSpace($Lines[$candidateIndex]) -or $Lines[$candidateIndex].TrimStart().StartsWith('#')) {
                        continue
                    }
                    $candidateIndent = [regex]::Match($Lines[$candidateIndex], '^[\t ]*').Length
                    if ($candidateIndent -le $jobsIndent) { continue }
                    if ($Lines[$candidateIndex].TrimStart() -match '^[^ \t#][^:]*:\s*(?:#.*)?$') {
                        $jobIndent = $candidateIndent
                        break
                    }
                }
                break
            }
        }
        $unquoteWorkflowValue = {
            param([string]$Value)
            $Value = $Value.Trim()
            if ($Value.Length -ge 2 -and $Value[0] -eq "'" -and $Value[-1] -eq "'") {
                return $Value.Substring(1, $Value.Length - 2).Replace("''", "'")
            }
            if ($Value.Length -ge 2 -and $Value[0] -eq '"' -and $Value[-1] -eq '"') {
                return $Value.Substring(1, $Value.Length - 2)
            }
            return $Value
        }
        for ($previousIndex = $lineIndex - 1; $previousIndex -ge 0; $previousIndex--) {
            $environmentMatch = [regex]::Match($Lines[$previousIndex], '^[\t ]*environment-name:[\t ]*(?<value>.*?)\s*$')
            if ($environmentMatch.Success -and -not $environmentNameFound) {
                $environmentName = & $unquoteWorkflowValue $environmentMatch.Groups['value'].Value
                $environmentNameFound = $true
            }
            $branchMatch = [regex]::Match($Lines[$previousIndex], '^[\t ]*branch-name:[\t ]*(?<value>.*?)\s*$')
            if ($branchMatch.Success -and -not $branchNameFound) {
                $branchName = & $unquoteWorkflowValue $branchMatch.Groups['value'].Value
                $branchNameFound = $true
            }
            $previousIndent = [regex]::Match($Lines[$previousIndex], '^[\t ]*').Length
            $isJobBoundary = if ($jobIndent -ge 0) {
                $previousIndent -eq $jobIndent -and $Lines[$previousIndex].TrimStart() -match '^[^ \t#][^:]*:\s*(?:#.*)?$'
            }
            else {
                $Lines[$previousIndex] -match '^ {2}[^ \t#][^:]*:\s*(?:#.*)?$'
            }
            if ($isJobBoundary) { break }
        }

        $blocks.Add([pscustomobject]@{
            StartLine       = $lineIndex
            EndLine         = $endLine
            KeyIndent       = $keyIndent
            EnvironmentName = $environmentName
            BranchName      = $branchName
            HasBranchName   = $branchNameFound
        })
        $lineIndex = $endLine
    }

    return $blocks.ToArray()
}

function Get-SecretJsonBlockContent {
    <#
    .SYNOPSIS
        Reads keys from a secrets-json block without evaluating its expressions.
    .DESCRIPTION
        Returns the zero-based brace-line indexes relative to the block lines and
        one record per single-line key between the braces. HasBody is false for
        flow scalars, single-line JSON bodies and missing braces; Clean is false
        when a body line did not parse as a key, so callers can fall back to
        verbatim replacement instead of misreading customized content.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Lines
    )

    $bodyStart = -1
    $bodyEnd = -1
    for ($lineIndex = 0; $lineIndex -lt $Lines.Count; $lineIndex++) {
        $line = $Lines[$lineIndex]
        if ($bodyStart -lt 0) {
            if ($line.Trim() -match '^\{') {
                $bodyStart = $lineIndex
            }
            continue
        }
        if ($line.Trim() -match '^\}') {
            $bodyEnd = $lineIndex
            break
        }
    }

    if ($bodyStart -lt 0 -or $bodyEnd -le $bodyStart) {
        return [pscustomobject]@{ HasBody = $false; Clean = $false; BodyStart = -1; BodyEnd = -1; Entries = @() }
    }

    $entries = New-Object System.Collections.Generic.List[object]
    $clean = $true
    for ($lineIndex = $bodyStart + 1; $lineIndex -lt $bodyEnd; $lineIndex++) {
        $line = $Lines[$lineIndex]
        if ([string]::IsNullOrWhiteSpace($line)) {
            continue
        }

        $entryMatch = [regex]::Match($line, '^(?<indent>[\t ]*)"(?<key>[^"]+)"\s*:\s*(?<value>.*?)\s*(?<comma>,)?\s*$')
        if (-not $entryMatch.Success) {
            $clean = $false
            continue
        }

        $entries.Add([pscustomobject]@{
            Key    = $entryMatch.Groups['key'].Value
            Indent = $entryMatch.Groups['indent'].Value.Length
            Text   = $entryMatch.Groups['indent'].Value + '"' + $entryMatch.Groups['key'].Value + '": ' + $entryMatch.Groups['value'].Value + $entryMatch.Groups['comma'].Value
        })
    }

    return [pscustomobject]@{
        HasBody   = $true
        Clean     = $clean
        BodyStart = $bodyStart
        BodyEnd   = $bodyEnd
        Entries   = @($entries.ToArray())
    }
}

function Merge-SecretJsonInput {
    <#
    .SYNOPSIS
        Carries existing secrets-json inputs into regenerated workflow text.
    .DESCRIPTION
        COMPARE inputs require an exact branch-name and environment-name match and
        never use positional or split fallbacks. Other generated workflows match
        environment names first, then eligible positional fallbacks. A single
        existing block in a multi-block generated layout is the pre-split BUILD job,
        so its custom entries are replicated into every generated job. Regenerated
        keys always win; existing-only entries are appended at key level without
        parsing JSON, so GitHub expressions survive. Unreadable existing blocks fall
        back to verbatim replacement, except during split replication where they are
        skipped rather than duplicated. Indentation and newlines are normalized.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$ExistingContent,
        [Parameter(Mandatory)][string]$GeneratedContent
    )

    $GeneratedContent = [regex]::Replace($GeneratedContent, "`r`n|`n|`r", [Environment]::NewLine)
    if ([string]::IsNullOrEmpty($ExistingContent)) {
        return $GeneratedContent
    }

    $existingLines = [regex]::Split($ExistingContent, "`r`n|`n|`r")
    $generatedLines = [regex]::Split($GeneratedContent, "`r`n|`n|`r")
    $existingBlocks = @(Get-SecretJsonInputBlock -Lines $existingLines)
    $generatedBlocks = @(Get-SecretJsonInputBlock -Lines $generatedLines)
    if ($existingBlocks.Count -eq 0 -or $generatedBlocks.Count -eq 0) {
        return $GeneratedContent
    }
    $hasBranchScopedBlocks = @(
        $existingBlocks | Where-Object HasBranchName
        $generatedBlocks | Where-Object HasBranchName
    ).Count -gt 0

    $replacements = New-Object System.Collections.Generic.List[object]
    $allGeneratedKeys = @()
    foreach ($candidate in $generatedBlocks) {
        $candidateLines = @($generatedLines[$candidate.StartLine..$candidate.EndLine])
        $candidateEntries = Get-SecretJsonBlockContent -Lines $candidateLines
        if ($candidateEntries.HasBody) {
            $allGeneratedKeys += @($candidateEntries.Entries | ForEach-Object Key)
        }
    }

    for ($blockIndex = 0; $blockIndex -lt $generatedBlocks.Count; $blockIndex++) {
        $generatedBlock = $generatedBlocks[$blockIndex]
        $existingBlock = $null
        $splitReplication = $false

        if ($generatedBlock.HasBranchName) {
            if (-not [string]::IsNullOrWhiteSpace($generatedBlock.BranchName) -and
                -not [string]::IsNullOrWhiteSpace($generatedBlock.EnvironmentName)) {
                foreach ($candidate in $existingBlocks) {
                    if ($candidate.HasBranchName -and
                        $candidate.BranchName -ceq $generatedBlock.BranchName -and
                        $candidate.EnvironmentName -ieq $generatedBlock.EnvironmentName) {
                        $existingBlock = $candidate
                        break
                    }
                }
            }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($generatedBlock.EnvironmentName)) {
            foreach ($candidate in $existingBlocks) {
                if (-not $candidate.HasBranchName -and
                    $candidate.EnvironmentName -ieq $generatedBlock.EnvironmentName) {
                    $existingBlock = $candidate
                    break
                }
            }
        }

        if ($null -eq $existingBlock -and -not $hasBranchScopedBlocks) {
            if ($existingBlocks.Count -eq $generatedBlocks.Count) {
                $existingBlock = $existingBlocks[$blockIndex]
            }
            elseif ([string]::IsNullOrWhiteSpace($generatedBlock.EnvironmentName) -and $blockIndex -lt $existingBlocks.Count) {
                $existingBlock = $existingBlocks[$blockIndex]
            }
            elseif ($existingBlocks.Count -eq 1 -and $generatedBlocks.Count -gt 1) {
                # A single existing block predates the branch-aware BUILD split: its
                # custom entries belong to every generated job.
                $existingBlock = $existingBlocks[0]
                $splitReplication = $true
            }
        }

        if ($null -eq $existingBlock) {
            continue
        }

        $generatedKeyMatch = [regex]::Match($generatedLines[$generatedBlock.StartLine], '^(?<indent>[\t ]*)(?<key>secrets-json:)(?<tail>.*)$')
        $existingKeyMatch = [regex]::Match($existingLines[$existingBlock.StartLine], '^(?<indent>[\t ]*)(?<key>secrets-json:)(?<tail>.*)$')
        $generatedBlockLines = @($generatedLines[$generatedBlock.StartLine..$generatedBlock.EndLine])
        $existingBlockLines = @($existingLines[$existingBlock.StartLine..$existingBlock.EndLine])
        $generatedEntries = Get-SecretJsonBlockContent -Lines $generatedBlockLines
        $existingEntries = Get-SecretJsonBlockContent -Lines $existingBlockLines

        $excludedKeys = if ($splitReplication) {
            @($allGeneratedKeys | Select-Object -Unique)
        }
        else {
            @($generatedEntries.Entries | ForEach-Object Key)
        }
        $carriedEntries = @($existingEntries.Entries | Where-Object { $excludedKeys -notcontains $_.Key })

        $replacementLines = $null
        if ($existingEntries.HasBody -and $existingEntries.Clean -and $generatedEntries.HasBody -and $carriedEntries.Count -gt 0) {
            $newBodyLines = New-Object System.Collections.Generic.List[string]
            for ($lineIndex = 1; $lineIndex -lt $generatedEntries.BodyStart; $lineIndex++) {
                # Preserve any custom lines between the key and the opening brace;
                # line zero is the secrets-json key itself and is added separately.
                $newBodyLines.Add($generatedBlockLines[$lineIndex])
            }
            for ($lineIndex = $generatedEntries.BodyStart; $lineIndex -lt $generatedEntries.BodyEnd; $lineIndex++) {
                $bodyLine = $generatedBlockLines[$lineIndex]
                if ($lineIndex -eq $generatedEntries.BodyEnd - 1 -and $bodyLine.Trim() -ne '{' -and $bodyLine -notmatch ',\s*$') {
                    # The last generated entry precedes the carried entries and must
                    # keep the object's comma separation.
                    $bodyLine = $bodyLine + ','
                }
                $newBodyLines.Add($bodyLine)
            }
            for ($entryIndex = 0; $entryIndex -lt $carriedEntries.Count; $entryIndex++) {
                $entryText = $carriedEntries[$entryIndex].Text.TrimStart()
                if ($entryIndex -lt $carriedEntries.Count - 1) {
                    if ($entryText -notmatch ',\s*$') { $entryText = $entryText + ',' }
                }
                elseif ($entryText -match ',\s*$') {
                    $entryText = $entryText.TrimEnd().TrimEnd(',')
                }
                $relativeIndent = [Math]::Max(0, $carriedEntries[$entryIndex].Indent - $existingBlock.KeyIndent)
                $newBodyLines.Add($generatedKeyMatch.Groups['indent'].Value + (' ' * $relativeIndent) + $entryText)
            }
            $newBodyLines.Add($generatedBlockLines[$generatedEntries.BodyEnd])

            $replacementLines = New-Object System.Collections.Generic.List[string]
            $replacementLines.Add($generatedKeyMatch.Groups['indent'].Value + $generatedKeyMatch.Groups['key'].Value + $generatedKeyMatch.Groups['tail'].Value)
            foreach ($bodyLine in $newBodyLines) {
                $replacementLines.Add($bodyLine)
            }
        }

        if ($null -eq $replacementLines -and $splitReplication) {
            # Unreadable existing JSON cannot be attributed to individual generated
            # jobs; leave the generated blocks untouched rather than duplicating the
            # single existing block into every job.
            continue
        }

        if ($null -eq $replacementLines) {
            $replacementLines = New-Object System.Collections.Generic.List[string]
            $replacementLines.Add($generatedKeyMatch.Groups['indent'].Value + $generatedKeyMatch.Groups['key'].Value + $existingKeyMatch.Groups['tail'].Value)

            for ($oldLineIndex = $existingBlock.StartLine + 1; $oldLineIndex -le $existingBlock.EndLine; $oldLineIndex++) {
                $oldLine = $existingLines[$oldLineIndex]
                if ([string]::IsNullOrWhiteSpace($oldLine)) {
                    $replacementLines.Add('')
                    continue
                }

                $oldIndent = [regex]::Match($oldLine, '^[\t ]*').Length
                $relativeIndent = [Math]::Max(0, $oldIndent - $existingBlock.KeyIndent)
                $replacementLines.Add($generatedKeyMatch.Groups['indent'].Value + (' ' * $relativeIndent) + $oldLine.Substring($oldIndent))
            }
        }

        $replacements.Add([pscustomobject]@{
            StartLine = $generatedBlock.StartLine
            EndLine   = $generatedBlock.EndLine
            Lines     = $replacementLines.ToArray()
        })
    }

    # Replace from the bottom so a changed block length cannot invalidate the
    # zero-based locations of blocks that still need to be replaced.
    foreach ($replacement in ($replacements | Sort-Object -Property StartLine -Descending)) {
        $beforeLines = @()
        $afterLines = @()
        if ($replacement.StartLine -gt 0) {
            $beforeLines = @($generatedLines[0..($replacement.StartLine - 1)])
        }
        if ($replacement.EndLine + 1 -lt $generatedLines.Count) {
            $afterLines = @($generatedLines[($replacement.EndLine + 1)..($generatedLines.Count - 1)])
        }

        $generatedLines = @($beforeLines) + @($replacement.Lines) + @($afterLines)
    }

    $newline = if ($GeneratedContent.Contains("`r`n")) { "`r`n" } else { "`n" }
    return ($generatedLines -join $newline)
}
