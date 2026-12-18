function Assert-SetupD365AppVersion {
    <#
    .SYNOPSIS
        Validates a Dynamics 365 app version entered in guided setup.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Version
    )

    $parsedVersion = $null
    if ($Version -notmatch '^\d+(?:\.\d+){1,3}$' -or
        -not [version]::TryParse($Version, [ref]$parsedVersion)) {
        throw "Version '$Version' is invalid. Enter two to four numeric parts, for example '1.0.0.4'."
    }
}

function Get-SetupD365AppConfiguration {
    <#
    .SYNOPSIS
        Reads configured Dynamics 365 app packages for the guided editor.
    .DESCRIPTION
        Copies entries so edits do not mutate imported configuration. Unknown
        properties are retained for ownership reporting and future compatibility.
    .PARAMETER Configuration
        Imported alm-config.psd1 data.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration
    )

    if ($null -eq $Configuration -or -not $Configuration.Contains('d365Apps') -or $null -eq $Configuration['d365Apps']) {
        return @()
    }

    $value = $Configuration['d365Apps']
    if ($value -is [System.Collections.IDictionary] -or
        $value -is [string] -or
        $value -isnot [System.Collections.IEnumerable]) {
        throw 'd365Apps must be an array of hashtables.'
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $applications = [System.Collections.Generic.List[object]]::new()
    $index = 0
    foreach ($entry in $value) {
        $index++
        if ($entry -isnot [System.Collections.IDictionary]) {
            throw "d365Apps entry $index must be a hashtable."
        }

        $uniqueName = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'uniqueName')
        if ([string]::IsNullOrWhiteSpace($uniqueName) -or $uniqueName -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]*$') {
            throw "d365Apps entry $index must have a package uniqueName containing only letters, numbers, '.', '_' or '-'."
        }
        if (-not $seen.Add($uniqueName)) {
            throw "d365Apps contains duplicate package uniqueName '$uniqueName'."
        }

        $minimumVersion = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'minimumVersion')
        if (-not [string]::IsNullOrWhiteSpace($minimumVersion)) {
            Assert-SetupD365AppVersion -Version $minimumVersion.Trim()
        }

        $applications.Add((Copy-SetupDataValue -Value $entry))
    }

    return @($applications.ToArray())
}

function Get-SetupConfigurationWriteSetting {
    <#
    .SYNOPSIS
        Adds changed Dynamics 365 app configuration to setup's root settings.
    .DESCRIPTION
        The environment-settings editor owns a fixed set of maps. Keep app
        configuration separate there. A non-empty list is always written so an
        unrelated setup change cannot drop configured app requirements, and the
        switch additionally writes an empty list after the user clears it.
    .PARAMETER Settings
        Existing setup settings to copy.
    .PARAMETER D365Apps
        Selected app package entries.
    .PARAMETER PersistD365Apps
        Writes d365Apps even when the selected list is empty.
    .PARAMETER SecurityAssignments
        Edited securityAssignments value, or null when unchanged.
    .PARAMETER PersistSecurityAssignments
        Writes securityAssignments even when every rule was cleared.
    .PARAMETER Playwright
        Serialized UI test settings to write, or null to leave the section alone.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][System.Collections.IDictionary]$Settings = [ordered]@{},
        [Parameter()][AllowEmptyCollection()][object[]]$D365Apps = @(),
        [Parameter()][switch]$PersistD365Apps,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SecurityAssignments,
        [Parameter()][switch]$PersistSecurityAssignments,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Playwright
    )

    $result = [ordered]@{}
    foreach ($setting in $Settings.GetEnumerator()) {
        $result[[string]$setting.Key] = $setting.Value
    }
    if ($PersistD365Apps -or @($D365Apps).Count -gt 0) {
        $result['d365Apps'] = @($D365Apps)
    }
    if ($PersistSecurityAssignments -or $null -ne $SecurityAssignments) {
        $result['securityAssignments'] = if ($null -ne $SecurityAssignments) { $SecurityAssignments } else { [ordered]@{} }
    }
    if ($null -ne $Playwright) {
        $result['playwright'] = $Playwright
    }
    return $result
}

function Resolve-SetupD365AppEnvironmentId {
    <#
    .SYNOPSIS
        Resolves the Power Platform environment ID for a setup DEV environment.
    .DESCRIPTION
        Queries the Power Platform admin API first because the delegated setup token
        can read that environment list. The tenant-scoped Power Platform environment
        list needs a delegated permission the setup client does not hold, so it is
        only a fallback. Both lookups and their token resources use the admin and
        Power Platform API endpoints of the configured cloud. The admin API match
        prefers the Dataverse organization ID and then the environment host, because
        both are stable for the selected DEV URL.
    .PARAMETER EnvironmentUrl
        Selected DEV Dataverse URL.
    .PARAMETER OrganizationId
        Dataverse organization ID returned by WhoAmI.
    .PARAMETER PowerPlatformAccessToken
        Bearer token for the Power Platform API fallback.
    .PARAMETER TenantId
        Optional tenant used by setup authentication.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter(Mandatory)][string]$OrganizationId,
        [Parameter(Mandatory)][string]$PowerPlatformAccessToken,
        [Parameter()][string]$TenantId
    )

    $cloud = Get-SetupCloudConfiguration
    $adminApiError = $null
    try {
        $adminAuthentication = @{ ResourceUrl = $cloud.BapApiUrl }
        if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
            $adminAuthentication.TenantId = $TenantId
        }
        $adminAccessTokenCallback = Get-SetupAccessTokenCallback @adminAuthentication
        $adminAccessToken = & $adminAccessTokenCallback $cloud.BapApiUrl
        $adminResponse = Invoke-RestMethod `
            -Uri "$($cloud.BapApiUrl)/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments?api-version=2020-10-01" `
            -Method Get `
            -Headers @{ Authorization = "Bearer $adminAccessToken" } `
            -ErrorAction Stop
        $adminEnvironments = @(Get-OptionalObjectPropertyValue -InputObject $adminResponse -PropertyName 'value')
        if ($adminEnvironments.Count -eq 0) {
            throw 'The Power Platform admin API returned no environment list.'
        }

        $matchingEnvironments = @(
            $adminEnvironments | Where-Object {
                $linkedEnvironment = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'properties') -PropertyName 'linkedEnvironmentMetadata'
                [string](Get-OptionalObjectPropertyValue -InputObject $linkedEnvironment -PropertyName 'resourceId') -ieq $OrganizationId
            }
        )
        if ($matchingEnvironments.Count -eq 0) {
            $environmentHost = ([uri]$EnvironmentUrl).Host
            $matchingEnvironments = @(
                $adminEnvironments | Where-Object {
                    $linkedEnvironment = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'properties') -PropertyName 'linkedEnvironmentMetadata'
                    $instanceUrl = [string](Get-OptionalObjectPropertyValue -InputObject $linkedEnvironment -PropertyName 'instanceUrl')
                    if ([string]::IsNullOrWhiteSpace($instanceUrl)) {
                        return $false
                    }
                    try {
                        return ([uri]$instanceUrl).Host -ieq $environmentHost
                    }
                    catch {
                        return $false
                    }
                }
            )
        }
        if ($matchingEnvironments.Count -ne 1) {
            throw "Expected one Power Platform environment for Dataverse organization '$OrganizationId'; found $($matchingEnvironments.Count)."
        }
        $environmentId = [string](Get-OptionalObjectPropertyValue -InputObject $matchingEnvironments[0] -PropertyName 'name')
        if ([string]::IsNullOrWhiteSpace($environmentId)) {
            throw 'The Power Platform admin API returned no environment ID.'
        }
        return $environmentId
    }
    catch {
        $adminApiError = $_.Exception.Message
        Write-Verbose "Power Platform admin API environment lookup failed: $adminApiError. Trying the Power Platform environment list."
    }

    try {
        $encodedFilter = [System.Uri]::EscapeDataString("dataverseId eq '$OrganizationId'")
        $environmentResponse = Invoke-RestMethod `
            -Uri "$($cloud.PowerPlatformApiUrl)/environmentmanagement/environments?%24filter=$encodedFilter&%24select=id,dataverseId&%24top=2&api-version=2024-10-01" `
            -Method Get `
            -Headers @{ Authorization = "Bearer $PowerPlatformAccessToken" } `
            -ErrorAction Stop
        $environment = @(
            Get-OptionalObjectPropertyValue -InputObject $environmentResponse -PropertyName 'value' |
                Where-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'dataverseId') -ieq $OrganizationId }
        )
        if ($environment.Count -ne 1) {
            throw "Expected one Power Platform environment for Dataverse organization '$OrganizationId'; found $($environment.Count)."
        }
        $environmentId = [string](Get-OptionalObjectPropertyValue -InputObject $environment[0] -PropertyName 'id')
        if ([string]::IsNullOrWhiteSpace($environmentId)) {
            throw 'The Power Platform API returned no environment ID.'
        }
        return $environmentId
    }
    catch {
        throw "Unable to resolve a Power Platform environment for '$EnvironmentUrl'. Admin API: $adminApiError. Power Platform API: $($_.Exception.Message)"
    }
}

function Get-SetupD365AppInventory {
    <#
    .SYNOPSIS
        Reads installed Dynamics 365 app packages from a DEV environment.
    .DESCRIPTION
        Resolves the environment through Dataverse WhoAmI and the Power Platform
        admin API, then reads installed packages through the Power Platform
        app-management API. Token resources and both API endpoints follow the
        configured cloud. The admin API is used because delegated setup tokens
        cannot list environments through the tenant-scoped Power Platform endpoint.
    .PARAMETER EnvironmentUrl
        Selected DEV Dataverse URL.
    .PARAMETER TenantId
        Optional tenant used by setup authentication.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId
    )

    $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $EnvironmentUrl
    try {
        $dataverseAuthentication = @{ ResourceUrl = $normalizedUrl }
        if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
            $dataverseAuthentication.TenantId = $TenantId
        }
        $dataverseAccessTokenCallback = Get-SetupAccessTokenCallback @dataverseAuthentication
        $connection = Invoke-WithSpectreStatus -Status 'Connecting to the selected DEV environment...' -ScriptBlock {
            Get-DataverseConnection -Url $normalizedUrl -AccessToken $dataverseAccessTokenCallback
        }
        if ($null -eq $connection) {
            throw 'The Dataverse connection could not be created.'
        }

        $whoAmI = Get-DataverseWhoAmI -Connection $connection
        $organizationId = [string](Get-OptionalObjectPropertyValue -InputObject $whoAmI -PropertyName 'OrganizationId')
        if ([string]::IsNullOrWhiteSpace($organizationId)) {
            throw 'Dataverse WhoAmI returned no organization ID.'
        }

        $cloud = Get-SetupCloudConfiguration
        $powerPlatformAuthentication = @{ ResourceUrl = $cloud.PowerPlatformApiUrl }
        if (-not [string]::IsNullOrWhiteSpace($TenantId)) {
            $powerPlatformAuthentication.TenantId = $TenantId
        }
        $powerPlatformAccessTokenCallback = Get-SetupAccessTokenCallback @powerPlatformAuthentication
        $powerPlatformAccessToken = & $powerPlatformAccessTokenCallback $cloud.PowerPlatformApiUrl

        $environmentId = Resolve-SetupD365AppEnvironmentId `
            -EnvironmentUrl $normalizedUrl `
            -OrganizationId $organizationId `
            -PowerPlatformAccessToken $powerPlatformAccessToken `
            -TenantId $TenantId

        $escapedEnvironmentId = [System.Uri]::EscapeDataString($environmentId)
        $packageResponse = Invoke-RestMethod `
            -Uri "$($cloud.PowerPlatformApiUrl)/appmanagement/environments/$escapedEnvironmentId/applicationPackages?appInstallState=Installed&api-version=2024-10-01" `
            -Method Get `
            -Headers @{ Authorization = "Bearer $powerPlatformAccessToken" } `
            -ErrorAction Stop
        $packageRows = Get-OptionalObjectPropertyValue -InputObject $packageResponse -PropertyName 'value'
        if ($null -eq $packageRows) {
            throw "The app-management API returned no installed package list for '$normalizedUrl'."
        }

        $packages = [System.Collections.Generic.List[object]]::new()
        foreach ($row in @($packageRows)) {
            $uniqueName = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'uniqueName')
            if ([string]::IsNullOrWhiteSpace($uniqueName)) {
                Write-Warning 'Ignoring an installed Dynamics 365 app package without a unique name.'
                continue
            }
            if ($uniqueName -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]*$') {
                Write-Warning "Ignoring installed Dynamics 365 app package '$uniqueName' because its unique name is not supported by d365Apps."
                continue
            }

            $displayName = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'displayName')
            if ([string]::IsNullOrWhiteSpace($displayName)) {
                $displayName = $uniqueName
            }
            $version = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'version')
            if ([string]::IsNullOrWhiteSpace($version)) {
                $version = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'packageVersion')
            }
            $packages.Add([pscustomobject]@{
                    UniqueName  = $uniqueName
                    DisplayName = $displayName
                    Version     = $version
                })
        }

        return [pscustomobject]@{
            EnvironmentId = $environmentId
            Packages      = @($packages.ToArray() | Sort-Object UniqueName)
        }
    }
    catch {
        throw "Could not read Dynamics 365 app packages from DEV environment '$normalizedUrl'. $($_.Exception.Message)"
    }
}

function Get-SetupD365AppIdentity {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$Application
    )

    return [string](Get-OptionalObjectPropertyValue -InputObject $Application -PropertyName 'uniqueName')
}

function Get-SetupD365AppConfigurationSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Applications = @(),
        [Parameter()][string]$SourceBranch
    )

    $applicationNames = @(
        foreach ($application in $Applications) {
            $uniqueName = Get-SetupD365AppIdentity -Application $application
            if (-not [string]::IsNullOrWhiteSpace($uniqueName)) {
                $uniqueName
            }
        }
    )
    $summary = if ($applicationNames.Count -eq 0) {
        'No apps selected'
    }
    else {
        $visibleNames = @($applicationNames | Select-Object -First 3)
        if ($applicationNames.Count -gt $visibleNames.Count) {
            $visibleNames += "+$($applicationNames.Count - $visibleNames.Count)"
        }
        $visibleNames -join ', '
    }
    if (-not [string]::IsNullOrWhiteSpace($SourceBranch)) {
        $summary = "$SourceBranch`: $summary"
    }
    if ($summary.Length -gt 100) {
        $summary = $summary.Substring(0, 97).TrimEnd() + '...'
    }
    return $summary
}

function Get-SetupD365AppMenuItem {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns selectable menu items for the configured app collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Applications = @()
    )

    $menuItems = @(
        foreach ($application in $Applications) {
            $uniqueName = Get-SetupD365AppIdentity -Application $application
            if ([string]::IsNullOrWhiteSpace($uniqueName)) {
                continue
            }
            $minimumVersion = [string](Get-OptionalObjectPropertyValue -InputObject $application -PropertyName 'minimumVersion')
            $versionSummary = if ([string]::IsNullOrWhiteSpace($minimumVersion)) {
                'DEV version at EXPORT'
            }
            else {
                "minimum $minimumVersion"
            }
            [pscustomobject]@{
                Label  = "$uniqueName - $versionSummary"
                Depth  = 1
                Icon   = 'solution'
                Target = [pscustomobject]@{
                    Kind       = 'D365App'
                    UniqueName = $uniqueName
                }
            }
        }
    )
    $menuItems += [pscustomobject]@{
        Label  = 'Add an app'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{
            Kind = 'AddD365App'
        }
    }
    return @($menuItems)
}

function Get-SetupD365AppEnvironmentUrl {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$BranchState
    )

    $environment = Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'DevEnvironmentConfiguration'
    $environmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Url')
    if ([string]::IsNullOrWhiteSpace($environmentUrl)) {
        $endpoints = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Endpoints'
        $environmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $endpoints -PropertyName 'WebApplication')
    }
    return $environmentUrl
}

function Get-SetupD365AppSourceBranch {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$BranchStates,
        [Parameter()][string]$SourceBranch,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/d365-apps.md',
        [Parameter()][string]$HelpRef
    )

    $availableBranches = @(
        foreach ($branchState in $BranchStates) {
            $environmentUrl = Get-SetupD365AppEnvironmentUrl -BranchState $branchState
            if (-not [string]::IsNullOrWhiteSpace($environmentUrl)) {
                [pscustomobject]@{
                    BranchState     = $branchState
                    BranchName      = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
                    EnvironmentUrl  = $environmentUrl
                    FriendlyName    = [string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DevEnvironmentConfiguration') -PropertyName 'FriendlyName')
                }
            }
        }
    )
    if ($availableBranches.Count -eq 0) {
        return $null
    }

    if (-not [string]::IsNullOrWhiteSpace($SourceBranch)) {
        $existing = @($availableBranches | Where-Object { $_.BranchName -ieq $SourceBranch } | Select-Object -First 1)
        if ($existing.Count -gt 0) {
            return $existing[0]
        }
    }
    if ($availableBranches.Count -eq 1) {
        return $availableBranches[0]
    }

    $items = @(
        foreach ($branch in $availableBranches) {
            $environmentName = if ([string]::IsNullOrWhiteSpace($branch.FriendlyName)) { $branch.EnvironmentUrl } else { $branch.FriendlyName }
            "$($branch.BranchName) - $environmentName"
        }
    )
    Write-Section `
        -Message 'Select a DEV branch for Dynamics 365 app discovery' `
        -GuidanceLines @(
            'Choose the branch whose DEV environment contains the apps you want to manage.'
            'The selected apps and minimum versions are stored in the shared d365Apps configuration.'
        ) `
        -GuidanceDocRelativePath $HelpDocRelativePath `
        -GuidanceRef $HelpRef
    $selection = Select-FromMenu `
        -Title 'Select a DEV branch for Dynamics 365 app discovery' `
        -Items $items `
        -PromptGuidanceLines @('Choose the DEV environment used to list installed Dynamics 365 apps.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection -or $selection -ge $availableBranches.Count) {
        return $null
    }
    return $availableBranches[$selection]
}

function Get-SetupD365AppVersionForEntry {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][object]$Application,
        [Parameter()][AllowEmptyCollection()][object[]]$Packages = @()
    )

    $uniqueName = Get-SetupD365AppIdentity -Application $Application
    $package = @($Packages | Where-Object { $_.UniqueName -ieq $uniqueName } | Select-Object -First 1)
    if ($package.Count -eq 0 -or [string]::IsNullOrWhiteSpace([string]$package[0].Version)) {
        return 'Not installed in selected DEV'
    }
    return [string]$package[0].Version
}

function Invoke-SetupD365AppEntryAction {
    <#
    .SYNOPSIS
        Edits or removes one configured Dynamics 365 app.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.Generic.List[object]]$Applications,
        [Parameter(Mandatory)][int]$ApplicationIndex,
        [Parameter()][AllowEmptyCollection()][object[]]$Packages = @(),
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/d365-apps.md',
        [Parameter()][string]$HelpRef
    )

    $application = $Applications[$ApplicationIndex]
    $appName = Get-SetupD365AppIdentity -Application $application
    $devVersion = [string](Get-SetupD365AppVersionForEntry -Application $application -Packages $Packages)
    $currentMinimum = [string](Get-OptionalObjectPropertyValue -InputObject $application -PropertyName 'minimumVersion')
    $minimumDisplay = if ([string]::IsNullOrWhiteSpace($currentMinimum)) {
        'DEV version at EXPORT'
    }
    else {
        $currentMinimum
    }
    $menuItems = @(
        "Minimum required version: $minimumDisplay"
        "Installed in selected DEV: $devVersion"
    )
    $formRows = @(
        [pscustomobject]@{
            Cells = @('Minimum required version', $minimumDisplay)
            CanEdit = $true
        }
        [pscustomobject]@{
            Cells = @('Installed in selected DEV', $devVersion)
            CanEdit = $false
        }
    )
    $menuSections = [System.Collections.Generic.List[object]]::new()
    $menuSections.Add([pscustomobject]@{
            Title = 'App package'
            StartIndex = 0
            ItemCount = $formRows.Count
            Layout = 'Form'
            Columns = @('Setting', 'Value')
            Rows = $formRows
        })
    $moreOptionsStartIndex = $menuItems.Count
    if (-not [string]::IsNullOrWhiteSpace($currentMinimum)) {
        $menuItems += 'Use DEV version at EXPORT'
    }
    $menuItems += @('Remove app', 'Done')
    $menuSections.Add([pscustomobject]@{
            Title = 'More options'
            StartIndex = $moreOptionsStartIndex
            ItemCount = $menuItems.Count - $moreOptionsStartIndex
            IsAction = $true
        })
    $selection = Select-FromMenu `
        -Title "Manage app '$appName'" `
        -Items $menuItems `
        -MenuSections $menuSections.ToArray() `
        -PromptGuidanceLines @(
            'Select the minimum required version to edit it.'
            'The installed DEV version is shown for reference and cannot be edited here.'
            'An unset minimum is recorded from DEV during EXPORT.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    if ($null -eq $selection) {
        return $false
    }

    if ($selection -eq 0) {
            $defaultVersion = if ([string]::IsNullOrWhiteSpace($currentMinimum) -and $devVersion -ne 'Not installed in selected DEV') {
                $devVersion
            }
            elseif (-not [string]::IsNullOrWhiteSpace($currentMinimum)) {
                $currentMinimum
            }
            else {
                $null
            }
            while ($true) {
                $promptParameters = @{
                    Prompt = "Minimum required version for '$appName'"
                    PromptGuidanceLines = @(
                        'Enter two to four numeric version parts.'
                        'Choose Use DEV version at EXPORT instead to remove the explicit minimum.'
                    )
                    PromptGuidanceDocRelativePath = $HelpDocRelativePath
                    PromptGuidanceRef = $HelpRef
                }
                if (-not [string]::IsNullOrWhiteSpace($defaultVersion)) {
                    $promptParameters.DefaultValue = $defaultVersion
                }
                $minimumVersion = Read-TextWithDefault @promptParameters
                try {
                    Assert-SetupD365AppVersion -Version $minimumVersion
                    break
                }
                catch {
                    Write-Host $_.Exception.Message -ForegroundColor Yellow
                }
            }
            $application['minimumVersion'] = $minimumVersion
            return $true
    }

    switch ($menuItems[$selection]) {
        'Use DEV version at EXPORT' {
            if ($application -is [System.Collections.IDictionary] -and
                $application.Contains('minimumVersion')) {
                [void]$application.Remove('minimumVersion')
                return $true
            }
            return $false
        }
        'Remove app' {
            if (Read-YesNo -Prompt "Remove Dynamics 365 app '$appName'?" -DefaultNo) {
                $Applications.RemoveAt($ApplicationIndex)
                return $true
            }
            return $false
        }
        default {
            return $false
        }
    }
}

function Invoke-SetupD365AppConfigurationEditor {
    <#
    .SYNOPSIS
        Selects installed Dynamics 365 apps and edits their minimum versions.
    .DESCRIPTION
        Uses one-choice menus like the solution editor. Existing entries stay
        editable when no DEV environment is configured; adding an app requires a
        configured DEV environment and read access to the Power Platform API.
    .PARAMETER InitialApps
        Current d365Apps entries.
    .PARAMETER BranchStates
        Configured branches used to select a DEV environment for app discovery.
    .PARAMETER SourceBranch
        Previously selected branch, when the editor is reopened.
    .PARAMETER InitialAction
        Opens directly at the Add action when the wizard subitem requested it.
    .PARAMETER InitialAppName
        Opens the selected app's action menu when a wizard subitem requested it.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$InitialApps = @(),
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$BranchStates,
        [Parameter()][string]$SourceBranch,
        [Parameter()][ValidateSet('', 'Add')][string]$InitialAction = '',
        [Parameter()][string]$InitialAppName,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/d365-apps.md',
        [Parameter()][string]$HelpRef
    )

    $applications = [System.Collections.Generic.List[object]]::new()
    foreach ($application in $InitialApps) {
        $applications.Add((Copy-SetupDataValue -Value $application))
    }
    $changed = $false

    $source = Get-SetupD365AppSourceBranch `
        -BranchStates $BranchStates `
        -SourceBranch $SourceBranch `
        -HelpDocRelativePath $HelpDocRelativePath `
        -HelpRef $HelpRef
    $packages = @()
    if ($null -ne $source) {
        $inventory = Get-SetupD365AppInventory -EnvironmentUrl $source.EnvironmentUrl -TenantId $TenantId
        $packages = @($inventory.Packages)
        Write-Host "Using DEV environment '$($source.FriendlyName)' from branch '$($source.BranchName)' for app discovery." -ForegroundColor Cyan
    }
    elseif ($null -eq $source) {
        Write-Host 'No branch DEV environment is configured. Configure one before adding or inspecting app versions; existing app settings can still be edited.' -ForegroundColor Yellow
    }

    if ($InitialAction -eq 'Add') {
        $availablePackages = @($packages | Where-Object {
            $packageName = [string]$_.UniqueName
            -not ($applications | Where-Object { (Get-SetupD365AppIdentity -Application $_) -ieq $packageName })
        })
        if ($availablePackages.Count -eq 0) {
            $message = if ($null -eq $source) {
                'Cannot add Dynamics 365 apps until a branch DEV environment is configured.'
            }
            else {
                'No additional installed Dynamics 365 apps are available in the selected DEV environment.'
            }
            Write-Host $message -ForegroundColor Yellow
        }
        else {
            $packageLabels = @($availablePackages | ForEach-Object {
                $label = if ($_.DisplayName -ieq $_.UniqueName) { $_.UniqueName } else { "$($_.DisplayName) ($($_.UniqueName))" }
                if (-not [string]::IsNullOrWhiteSpace($_.Version)) { "$label - DEV $($_.Version)" } else { $label }
            })
            $packageRows = @(
                for ($packageIndex = 0; $packageIndex -lt $availablePackages.Count; $packageIndex++) {
                    $package = $availablePackages[$packageIndex]
                    $displayName = if ([string]::IsNullOrWhiteSpace([string]$package.DisplayName)) {
                        [string]$package.UniqueName
                    }
                    else {
                        [string]$package.DisplayName
                    }
                    [pscustomobject]@{
                        Cells = @($displayName, [string]$package.UniqueName, [string]$package.Version)
                    }
                }
            )
            Write-Section `
                -Message 'Add a Dynamics 365 app' `
                -GuidanceLines @('Choose one app installed in the selected DEV environment. The app is added without a pinned minimum; EXPORT captures its DEV version.') `
                -GuidanceDocRelativePath $HelpDocRelativePath `
                -GuidanceRef $HelpRef
            $selection = Select-FromMenu `
                -Title 'Select an app to add' `
                -Items $packageLabels `
                -MenuSections @(
                    [pscustomobject]@{
                        Title = 'Installed app packages in selected DEV'
                        StartIndex = 0
                        ItemCount = $packageRows.Count
                        Columns = @('Display name', 'Unique name', 'DEV version')
                        Rows = $packageRows
                    }
                ) `
                -PromptGuidanceLines @('Choose one installed app package to add to d365Apps.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            if ($null -ne $selection -and $selection -lt $availablePackages.Count) {
                $applications.Add([ordered]@{ uniqueName = [string]$availablePackages[$selection].UniqueName })
                $changed = $true
            }
        }
        return [pscustomobject]@{
            Applications = @($applications.ToArray())
            SourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $source -PropertyName 'BranchName')
            Changed      = $changed
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($InitialAppName)) {
        $appIndex = -1
        for ($index = 0; $index -lt $applications.Count; $index++) {
            if ((Get-SetupD365AppIdentity -Application $applications[$index]) -ieq $InitialAppName) {
                $appIndex = $index
                break
            }
        }
        if ($appIndex -lt 0) {
            Write-Host "Dynamics 365 app '$InitialAppName' is no longer selected. Choose it from the list or add it again." -ForegroundColor Yellow
            return [pscustomobject]@{
                Applications = @($applications.ToArray())
                SourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $source -PropertyName 'BranchName')
                Changed      = $false
            }
        }

        if (Invoke-SetupD365AppEntryAction `
                -Applications $applications `
                -ApplicationIndex $appIndex `
                -Packages $packages `
                -HelpDocRelativePath $HelpDocRelativePath `
                -HelpRef $HelpRef) {
            $changed = $true
        }
        return [pscustomobject]@{
            Applications = @($applications.ToArray())
            SourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $source -PropertyName 'BranchName')
            Changed      = $changed
        }
    }

    while ($true) {
        Write-Section `
            -Message 'Configure Dynamics 365 apps' `
            -GuidanceLines @(
                'Choose apps installed in this branch''s DEV environment that deployments should keep at a minimum version.'
                'Set a minimum version only when you want to pin a value; otherwise EXPORT records the DEV version.'
            ) `
            -GuidanceDocRelativePath $HelpDocRelativePath `
            -GuidanceRef $HelpRef
        $menuItems = [System.Collections.Generic.List[string]]::new()
        $menuActions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $appRows = [System.Collections.Generic.List[object]]::new()
        $menuItems.Add('Add an app')
        $menuActions.Add([pscustomobject]@{ Kind = 'Add' })
        $menuSections.Add([pscustomobject]@{
                Title = 'Add'
                StartIndex = 0
                ItemCount = 1
                IsAction = $true
            })
        $appStartIndex = $menuItems.Count
        foreach ($application in $applications) {
            $appName = Get-SetupD365AppIdentity -Application $application
            $devVersion = Get-SetupD365AppVersionForEntry -Application $application -Packages $packages
            $minimumVersion = [string](Get-OptionalObjectPropertyValue -InputObject $application -PropertyName 'minimumVersion')
            $minimumDisplay = if ([string]::IsNullOrWhiteSpace($minimumVersion)) {
                'DEV version at EXPORT'
            }
            else {
                $minimumVersion
            }
            $menuItems.Add("$appName | DEV: $devVersion | Minimum: $minimumDisplay")
            $menuActions.Add([pscustomobject]@{ Kind = 'App'; Index = $appRows.Count })
            $appRows.Add([pscustomobject]@{
                    Cells = @($appName, $devVersion, $minimumDisplay)
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($appRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title = 'Configured apps'
                    StartIndex = $appStartIndex
                    ItemCount = $appRows.Count
                    Columns = @('App package', 'DEV version', 'Minimum required')
                    Rows = $appRows.ToArray()
                })
        }
        $moreOptionsStartIndex = $menuItems.Count
        if ($applications.Count -gt 0) {
            $menuItems.Add('Clear list')
            $menuActions.Add([pscustomobject]@{ Kind = 'Clear' })
        }
        $menuItems.Add('Done')
        $menuActions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount = $menuItems.Count - $moreOptionsStartIndex
                IsAction = $true
            })

        $selection = Select-FromMenu `
            -Title 'Manage Dynamics 365 apps' `
            -Items $menuItems.ToArray() `
            -MenuSections $menuSections.ToArray() `
            -PromptGuidanceLines @('Select an app to set its minimum version or remove it.') `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef `
            -PreserveExistingContent `
            -SkipPromptGuidance
        if ($null -eq $selection) {
            break
        }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $selectedAction = $menuActions[$rowAction.Index]
            if ($selectedAction.Kind -ne 'App' -or $rowAction.Action -ne 'Remove') {
                throw 'A Dynamics 365 app table action did not target a configured app.'
            }
            $selectedAppIndex = [int]$selectedAction.Index
            $appName = Get-SetupD365AppIdentity -Application $applications[$selectedAppIndex]
            if (Read-YesNo -Prompt "Remove Dynamics 365 app '$appName'?" -DefaultNo) {
                $applications.RemoveAt($selectedAppIndex)
                $changed = $true
            }
            continue
        }

        $selectedAction = $menuActions[$selection]
        if ($selectedAction.Kind -eq 'App') {
            $selectedAppIndex = [int]$selectedAction.Index
            if (Invoke-SetupD365AppEntryAction `
                    -Applications $applications `
                    -ApplicationIndex $selectedAppIndex `
                    -Packages $packages `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef) {
                $changed = $true
            }
            continue
        }

        switch ($selectedAction.Kind) {
            'Add' {
                $availablePackages = @($packages | Where-Object {
                    $packageName = [string]$_.UniqueName
                    -not ($applications | Where-Object { (Get-SetupD365AppIdentity -Application $_) -ieq $packageName })
                })
                if ($availablePackages.Count -eq 0) {
                    $message = if ($null -eq $source) {
                        'Cannot add Dynamics 365 apps until a branch DEV environment is configured.'
                    }
                    else {
                        'No additional installed Dynamics 365 apps are available in the selected DEV environment.'
                    }
                    Write-Host $message -ForegroundColor Yellow
                    continue
                }

                $packageLabels = @($availablePackages | ForEach-Object {
                    $label = if ($_.DisplayName -ieq $_.UniqueName) { $_.UniqueName } else { "$($_.DisplayName) ($($_.UniqueName))" }
                    if (-not [string]::IsNullOrWhiteSpace($_.Version)) { "$label - DEV $($_.Version)" } else { $label }
                })
                $packageRows = @(
                    for ($packageIndex = 0; $packageIndex -lt $availablePackages.Count; $packageIndex++) {
                        $package = $availablePackages[$packageIndex]
                        $displayName = if ([string]::IsNullOrWhiteSpace([string]$package.DisplayName)) {
                            [string]$package.UniqueName
                        }
                        else {
                            [string]$package.DisplayName
                        }
                        [pscustomobject]@{
                            Cells = @($displayName, [string]$package.UniqueName, [string]$package.Version)
                        }
                    }
                )
                $packageSelection = Select-FromMenu `
                    -Title 'Select an app to add' `
                    -Items $packageLabels `
                    -MenuSections @(
                        [pscustomobject]@{
                            Title = 'Installed app packages in selected DEV'
                            StartIndex = 0
                            ItemCount = $packageRows.Count
                            Columns = @('Display name', 'Unique name', 'DEV version')
                            Rows = $packageRows
                        }
                    ) `
                    -PromptGuidanceLines @('Choose one installed app package to add to d365Apps.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $packageSelection -and $packageSelection -lt $availablePackages.Count) {
                    $applications.Add([ordered]@{ uniqueName = [string]$availablePackages[$packageSelection].UniqueName })
                    $changed = $true
                }
            }
            'Clear' {
                if ($applications.Count -gt 0) {
                    $applications.Clear()
                    $changed = $true
                    Write-Host 'Dynamics 365 app list cleared.' -ForegroundColor Yellow
                }
            }
            'Done' {
                break
            }
        }
        if ($selectedAction.Kind -eq 'Done') {
            break
        }
    }

    return [pscustomobject]@{
        Applications = @($applications.ToArray())
        SourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $source -PropertyName 'BranchName')
        Changed      = $changed
    }
}
